#!/bin/sh
# Real Rex server, private socket and home, inert stand-in for the Codex TUI.
set -eu
rex_bin=${REX_TEST_BIN:-$(command -v rex)}
src=$(CDPATH='' cd "$(dirname "$0")/.." && pwd)
lab=$(mktemp -d)
lab=$(cd "$lab" && pwd -P)
pid=
cleanup() {
    if [ -n "$pid" ]; then kill "$pid" 2>/dev/null || :; wait "$pid" || :; fi
    rm -rf "$lab"
}
trap cleanup EXIT
mkdir -p "$lab/bin" "$lab/home" "$lab/state" "$lab/project"
cc "$src/tests/fixture.c" -o "$lab/bin/codex"
cp "$lab/bin/codex" "$lab/bin/claude"
cp "${REX_TEST_PLUGIN:-$src/agent-resume.lua}" "$lab/init.lua"
endpoint="unix://$lab/rex.sock"
isolated() {
    env -i HOME="$lab/home" SHELL=/bin/sh PATH="$lab/bin:/usr/bin:/bin" \
        XDG_CONFIG_HOME="$lab/home/config" XDG_STATE_HOME="$lab/home/state" \
        XDG_DATA_HOME="$lab/home/data" REX_SERVER="$endpoint" REX_CONFIG="$lab/init.lua" "$rex_bin" "$@"
}
cli() { isolated --autostart=false "$@"; }
start() {
    env -i HOME="$lab/home" SHELL=/bin/sh PATH="$lab/bin:/usr/bin:/bin" \
        XDG_CONFIG_HOME="$lab/home/config" XDG_STATE_HOME="$lab/home/state" \
        XDG_DATA_HOME="$lab/home/data" "$rex_bin" server run --listen "$endpoint" \
        --config "$lab/init.lua" --state-dir "$lab/state" >>"$lab/server.log" 2>&1 &
    pid=$!
    attempts=0
    until cli whoami --json 2>/dev/null | jq -e --argjson pid "$pid" '.pid == $pid' >/dev/null; do
        attempts=$((attempts + 1))
        [ "$attempts" -lt 60 ] || { tail -10 "$lab/server.log" >&2; exit 1; }
        sleep 0.1
    done
}
stop() {
    kill -TERM "$pid"
    wait "$pid"
    pid=
}
records() { cli block call -s "$session" -b "$1" program_resume_records; }
ready() {
    attempts=0
    until records "$1" | jq -e --arg id "$2" --arg flag "${3:-resume}" \
        'any(.records[]?; .chosen and .trusted and .command[1:] == [$flag, $id])' >/dev/null; do
        attempts=$((attempts + 1))
        if [ "$attempts" -ge 25 ]; then
            echo "Missing chosen record for $1 / $2" >&2
            records "$1" >&2
            cli block call -s "$session" -b "$1" process >&2
            cli config check --json | jq '{diagnostics, codex: [.resume_rules[]|select(.name=="codex")]}' >&2
            exit 1
        fi
        sleep 0.2
    done
}

start
one=12345678-1234-4123-8123-0123456789ab
two=12345678-1234-4123-8123-0123456789ac
new=$(cli new fixture --json -c "$lab/project" --shell=none -- "$lab/bin/codex" resume "$one")
session=$(echo "$new" | jq -er .session_id)
first=$(echo "$new" | jq -er '.initial_windows[0].block_ids[0]')
pane() {
    cli run -s "$session" --json -c "$lab/project" --shell=none -- "$lab/bin/codex" resume "$1" |
        jq -er '.block_ids[0]'
}
second=$(cli run -s "$session" --json -c "$lab/project" --shell=none -- /bin/sh -i |
    jq -er '.block_ids[0]')
cli send -s "$session" -b "$second" --submit "\"\$PWD/../bin/codex\" resume $two"
picker=$(pane --last)
claude=$(cli run -s "$session" --json -c "$lab/project" --shell=none -- "$lab/bin/claude" --resume "$two" |
    jq -er '.block_ids[0]')
ready "$first" "$one"
ready "$second" "$two"
ready "$claude" "$two" --resume
records "$picker" | jq -e 'all(.records[]?; (.chosen and .trusted) | not)' >/dev/null
cli 'do' -s "$session" agent_resume_status --json | jq -e --arg a "$first" --arg b "$picker" --arg id "$one" \
    'any(.panes[]; .block_id==$a and .status=="ready" and .conversation==$id) and
     any(.panes[]; .block_id==$b and .status!="ready")' >/dev/null
inventory() {
    env -i HOME="$lab/home" PATH="$PATH" REX_BIN="$rex_bin" REX_SERVER="$endpoint" "$src/bin/rex-agent-status" "$@"
}
inventory . "$endpoint" > "$lab/status"
awk -F '\t' -v id="$one" '$2=="fixture" && $6=="ready" && $7==id {count++} END {exit count!=2}' "$lab/status"
if inventory "unix://$lab/missing.sock" . > "$lab/status" 2>/dev/null; then
    echo "Missing server should give a nonzero exit" >&2
    exit 1
fi
awk -F '\t' -v id="$one" '$1=="." && $7==id {found=1} END {exit !found}' "$lab/status"
old_pid=$(cli block call -s "$session" -b "$first" process | jq -er '.foreground.pid')
stop
start
ready "$first" "$one"
ready "$second" "$two"
ready "$claude" "$two" --resume
records "$picker" | jq -e 'all(.records[]?; (.chosen and .trusted) | not)' >/dev/null
cli block call -s "$session" -b "$first" process | jq -e --arg path "$lab/bin/codex" --argjson old "$old_pid" \
    '.foreground.path==$path and .foreground.pid!=$old' >/dev/null
cli block call -s "$session" -b "$picker" process | jq -e '.foreground.name!="codex"' >/dev/null
cli capture -s "$session" -b "$second" --trim | grep -F "resume $two" >/dev/null
echo "ok: Codex and Claude restored to their original panes; ambiguous launch excluded"
