-- A program's own report takes precedence over launch-argument detection.
rex.set("resume.trust.codex.detect", true)
rex.set("resume.trust.claude.detect", true)

local terminal = "com.superlogical.terminal"

local function conversation(record)
  local argv = record.command or {}
  local flag = ({ codex = "resume", claude = "--resume" })[record.program]
  if flag and argv[2] == flag and type(argv[3]) == "string" and
      argv[3]:match("^%x%x%x%x%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%x%x%x%x%x%x%x%x$") then
    return argv[3]
  end
end

local function pane_status(window, block)
  local target = { block_id = block.block_id }
  local row = { window = window.label, block_id = block.block_id, status = "no_record" }
  local process = rex.block.call(terminal, "process", target)
  if process and process.foreground then
    row.foreground = process.foreground.name
    row.cwd = process.foreground.cwd
  end

  local result = rex.block.call(terminal, "program_resume_records", target)
  if not result then
    row.status = "unavailable"
    return row
  end
  for _, record in ipairs(result.records or {}) do
    if record.chosen and record.trusted then
      row.status = "ready"
      row.program = record.program
      row.source = record.source or "reported"
      row.conversation = conversation(record)
      row.cwd = record.cwd or row.cwd
      row.reason = nil
      return row
    end
    row.status = "not_selected"
    row.reason = record.untrusted_reason or row.reason
  end
  return row
end

rex.action{
  name = "agent_resume_status",
  title = "Show which terminal panes will resume",
  run = function(ctx)
    local view = assert(rex.session.view{ session_id = ctx.session_id })
    local panes = {}
    for _, window in ipairs(view.windows or {}) do
      for _, layer in ipairs(window.layers or {}) do
        for _, block in ipairs(layer.blocks or {}) do
          if block.creator_name == terminal then
            panes[#panes + 1] = pane_status(window, block)
          end
        end
      end
    end
    return { session = view.label, session_id = view.session_id, panes = panes }
  end,
}
