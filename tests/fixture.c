/* Stand in for an interactive agent, without loading any user configuration. */
#include <stdio.h>
#include <unistd.h>

int main(int argc, char **argv) {
    if (argc != 3) return 1;
    printf("%s %s\n", argv[1], argv[2]);
    fflush(stdout);
    for (;;) pause();
}
