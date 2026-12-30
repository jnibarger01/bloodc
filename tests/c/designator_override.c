// A later initializer for a subobject replaces it (C11 6.7.9p19): a braced list or a string replaces the whole
// subobject, and a single designated value only what it names. Each case in static and in automatic storage.
#include <stdio.h>
struct P { int a, b; };
struct Q { struct P in; int z; };
struct W { char s[4]; int n; };
union U { int i; char c; };
struct V { union U u; int t; };
static void show(const char *name, const void *p, unsigned long n) {
    const unsigned char *b = p;
    printf("%s:", name);
    for (unsigned long i = 0; i < n; i++) printf(" %d", b[i]);
    printf("\n");
}
static int one = 1, nine = 9;
#define CASE(N, T, ...) \
    static void N(void) { static T s = __VA_ARGS__; T l = __VA_ARGS__; show(#N " static", &s, sizeof s); show(#N " auto", &l, sizeof l); }
typedef int A33[3][3]; typedef struct P AP[4]; typedef char C28[2][8]; typedef struct Q AQ[2];
typedef struct W AW[3]; typedef struct V AV[2]; typedef char C2234[2][2][4]; typedef int *AR[2][2];
CASE(row, A33, { [1] = {1, 2, 3}, [1] = {4} })
CASE(member, struct Q, { .in = {1, 2}, .in = {.b = 9} })
CASE(one_value, struct Q, { .in = {1, 2}, .in.b = 9, .z = 3 })
CASE(range, AP, { [0 ... 3] = {1, 2}, [2] = {3} })
CASE(over_range, AP, { [2] = {5, 6}, [0 ... 3] = {1} })
CASE(string, C28, { "abcdef", [0] = "x" })
CASE(string_brace, C28, { "abcdef", [0] = {'y'} })
CASE(string_one, C28, { "abcdef", [0][1] = 'z' })
CASE(empty, AQ, { {{1, 2}, 3}, [0] = {0} })
CASE(path, AQ, { [0].in = {1, 2}, [0].z = 3, [0].in = {4} })
CASE(path_row, AQ, { [1] = {{1, 2}, 3}, [1].in = {.b = 4} })
CASE(continued, A33, { [1] = {1, 2, 3}, [0][2] = 5, {6} })
CASE(reverse, AP, { [3] = {1, 2}, [2] = {3, 4}, [1] = {5}, [0] = {6}, [3] = {.b = 7} })
CASE(elided, AP, { [0] = {1, 2}, [0] = 7 })
CASE(whole, struct Q, { .in.a = 1, .in = (struct P){7, 8}, .z = 2 })
CASE(after_whole, struct Q, { .in = (struct P){7, 8}, .in.b = 4 })
CASE(chars, struct W, { "ab", 1, .s = {'c'} })
CASE(nested_braces, AW, { [1] = {"abc", 5}, [0] = {"de"}, [1] = {.n = 6} })
CASE(strings_deep, C2234, { {"abc", "def"}, [0] = {"x"} })
CASE(twice, AQ, { [1] = {{1, 2}, 3}, [1] = {{4}}, [1] = {.z = 5} })
CASE(union_switch, union U, { .i = 0x01020304, .c = 9 })
CASE(union_member, struct V, { .u = {0x01020304}, .u = {.c = 9}, 2 })
CASE(self_revisit, AQ, { [0] = {.z = 1}, [0] = { .in = {2, 3}, .in = {.a = 4} } })
static struct P pv = {7, 8};
static void by_value(void) {
    struct Q a = { .in.a = 1, .in = pv, .z = 2 }, b = { .in = pv, .in.b = 4 }, c = { .in = {1, 2}, .in = pv };
    printf("by_value %d %d %d %d %d %d %d\n", a.in.a, a.in.b, a.z, b.in.a, b.in.b, c.in.a, c.in.b);
}
static void addresses(void) {
    static AR s = { {&one, &one}, [0] = {&nine} };
    AR l = { {&one, &one}, [0] = {&nine} };
    printf("addresses %d %d %d %d\n", s[0][0] == &nine, s[0][1] == 0, l[0][0] == &nine, l[0][1] == 0);
}
int main(void) {
    row(); member(); one_value(); range(); over_range(); string(); string_brace(); string_one(); empty(); path();
    path_row(); continued(); reverse(); elided(); whole(); after_whole(); chars(); nested_braces(); strings_deep();
    twice(); union_switch(); union_member(); self_revisit(); by_value(); addresses();
    return 0;
}
