/* __builtin_trap must stop the program. Lowered to a bare `unreachable` it lets the optimizer delete the check
 * that leads to it. */
#include <stdio.h>
#include <sys/wait.h>
#include <unistd.h>

__attribute__((noinline)) int checked(unsigned i, const int *a) {
    if (i >= 4) __builtin_trap();
    return a[i & 3];
}

__attribute__((noinline)) int in_switch(int k) {
    switch (k) {
    case 1: return 10;
    case 2: return 20;
    default: __builtin_trap();
    }
}

__attribute__((noinline)) void require(int ok) {
    if (!ok) { __builtin_trap(); }
}

static void expect_trap(const char *name, int which, int arg) {
    int a[4] = {1, 2, 3, 4}, status = 0;
    fflush(stdout);
    pid_t p = fork();
    if (p == 0) {
        if (which == 0) checked(arg, a);
        else if (which == 1) in_switch(arg);
        else require(arg);
        _exit(0);
    }
    waitpid(p, &status, 0);
    printf("%s: %s %d\n", name, WIFSIGNALED(status) ? "signal" : "CONTINUED", WIFSIGNALED(status) ? WTERMSIG(status) : 0);
}

int main(void) {
    int a[4] = {1, 2, 3, 4};
    printf("%d %d\n", checked(2, a), in_switch(2));
    require(1);
    expect_trap("out of range", 0, 100);
    expect_trap("switch default", 1, 7);
    expect_trap("requirement", 2, 0);
    return 0;
}
