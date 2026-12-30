// A value taken from a bit-field promotes by the field's width (C11 6.3.1.1), also when it comes through an
// assignment, `++`, `--` or a comma. `unsigned n : 3` then takes part in arithmetic as `int`, not `unsigned`.
#include <stdio.h>
struct S { unsigned u3 : 3; unsigned u31 : 31; unsigned u32 : 32; int s3 : 3; _Bool b1 : 1; unsigned char c7 : 7; unsigned long l20 : 20; long l7 : 7; };
static struct S s, arr[2], *ps = &s;
static volatile struct S vs;
static int i = 1;
static unsigned t;
static struct S *get(void) { return &s; }

#define KIND(x) _Generic((x) + 0, int: "i", unsigned: "u", long: "l", unsigned long: "ul", default: "?")
// Each use is its own statement: the form may modify the field.
#define SHOW(f, what, e) do { int a, b; long long q, r; printf("%s %s %s", #f, what, KIND(e)); \
    s.f = 1; a = (e) - 3 < 0; s.f = 1; b = -(e) < 0; s.f = 1; q = -7 / ((e) + 2); s.f = 1; r = ~(e) >> 1; \
    printf(" %d %d %lld %lld\n", a, b, q, r); } while (0)
#define FORMS(f) do { arr[1].f = 1; \
    SHOW(f, "member", s.f); SHOW(f, "assign", s.f = 1); SHOW(f, "compound", s.f += 0); SHOW(f, "preinc", ++s.f); \
    SHOW(f, "predec", --s.f); SHOW(f, "postinc", s.f++); SHOW(f, "comma", (i++, s.f)); SHOW(f, "nested", (0, (0, s.f))); \
    SHOW(f, "comma-assign", (0, s.f = 1)); SHOW(f, "assign-comma", s.f = (0, 1)); SHOW(f, "arrow", ps->f = 1); \
    SHOW(f, "element", (0, arr[1].f)); SHOW(f, "chain", t = s.f = 1); SHOW(f, "elvis", s.f ?: 1); \
    SHOW(f, "stmt-expr", __extension__ ({ s.f; })); \
    SHOW(f, "cast", (__typeof__(t))(s.f = 1)); SHOW(f, "cast-comma", (unsigned)(0, s.f)); } while (0)
// The right side of a compound assignment keeps its promotion when it has effects and is evaluated first.
#define RHS(f, T, fmt, op, v, e) do { T x = -10; s.f = v; vs.f = v; x op (e); printf("%s " #op " " #e " " fmt "\n", #f, x); } while (0)
#define RIGHT(f, T, fmt, op, v) do { RHS(f, T, fmt, op, v, vs.f); RHS(f, T, fmt, op, v, (i++, s.f)); \
    RHS(f, T, fmt, op, v, get()->f); RHS(f, T, fmt, op, v, s.f = v); RHS(f, T, fmt, op, v, ++s.f); } while (0)
#define RIGHTS(f, v) do { RIGHT(f, int, "%d", /=, v); RIGHT(f, int, "%d", %=, v); RIGHT(f, long, "%ld", /=, v); \
    RIGHT(f, int, "%d", +=, v); RIGHT(f, int, "%d", -=, v); RIGHT(f, int, "%d", *=, v); RIGHT(f, int, "%d", &=, v); \
    RIGHT(f, int, "%d", |=, v); RIGHT(f, int, "%d", ^=, v); } while (0)

static void forms(void) { FORMS(u3); FORMS(u31); FORMS(u32); FORMS(s3); FORMS(b1); FORMS(c7); FORMS(l20); FORMS(l7); }
static void rights(void) { RIGHTS(u3, 3); RIGHTS(u31, 3); RIGHTS(u32, 3); RIGHTS(b1, 1); RIGHTS(c7, 3); RIGHTS(l20, 3); }
int main(void) { forms(); rights(); return 0; }
