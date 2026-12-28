// Only an untagged struct or union with no declarator is an anonymous member. A tagged one declares its tag, and a
// typedef name declares nothing (C11 6.7.2.1, without -fms-extensions).
#include <stddef.h>
#include <stdio.h>
typedef struct { long a; } T;
struct U { long u; };
struct S1 { T; int x; };
struct S2 { struct U; int x; };
struct S3 { struct { long a; }; int x; };
struct S4 { struct V { long v; }; int x; };
struct S5 { const union { long a; int b; }; int x; };
struct S6 { struct W { struct { int in; }; int w; } m; struct W n; int x; };
typedef union { T; T; int z; } R;
int main(void) {
    struct V v = {3};
    struct S3 s = {{5}, 6};
    struct S6 t = {{{1}, 2}, {{3}, 4}, 5};
    printf("%zu %zu %zu %zu %zu %zu %zu\n", sizeof(struct S1), sizeof(struct S2), sizeof(struct S3), sizeof(struct S4), sizeof(struct S5), sizeof(struct S6), sizeof(R));
    printf("%zu %zu %ld %ld %d %d %d\n", offsetof(struct S1, x), offsetof(struct S4, x), v.v, s.a, s.x, t.m.in + t.n.in, t.n.w + t.x);
    return 0;
}
