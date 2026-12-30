// Copies of volatile structs and unions, and of structs with volatile members, keep every access.
// tests/volatile.py counts them in the generated IR; here the values are checked.
#include <stdio.h>
struct S { long a[4]; };
struct R { volatile int r; int x[8]; };
union U { long l[3]; int i; };
struct N { struct { volatile char c; } in; char pad[15]; };
volatile struct S vs, vs2;
volatile union U vu;
struct R r1, r2;
struct N n1, n2;
struct S g;

void assign_twice(struct S t) { vs = t; vs = t; }
void read_init(void) { struct S t = vs; (void)t; }
void read_assign(void) { g = vs; g = vs; }
void through_pointer(volatile struct S *p, struct S t) { *p = t; t.a[0] = 9; *p = t; }
void zero_through(volatile struct S *p) { *p = (struct S){0}; *p = (struct S){0}; }
void union_copy(union U t) { vu = t; vu = t; }
void member_copy(void) { r1 = r2; r1 = r2; }
void nested_member(void) { n1 = n2; n1 = n2; }
void local_init(void) { volatile struct S a = {{1, 2, 3, 4}}; volatile struct S b = {0}; }
void local_elements(int i) { volatile struct S a[2] = {{{i}}, {{i}}}; }
static long sum(struct S t) { return t.a[0] + t.a[1] + t.a[2] + t.a[3]; }
long by_value(void) { return sum(vs) + sum(vs); }
struct S by_return(void) { return vs; }
struct S pick(int c) { struct S t; t = c ? vs : vs2; return t; }
void element(volatile struct S *p, int i) { g = p[i]; g = p[i]; }

int main(void) {
    struct S t = {{1, 2, 3, 4}};
    union U u = {{5, 6, 7}};
    assign_twice(t); read_init(); read_assign();
    printf("%ld %ld\n", sum(g), by_value());
    through_pointer(&vs2, t);
    printf("%ld %ld %ld\n", sum(by_return()), sum(pick(0)), sum(pick(1)));
    zero_through(&vs2); union_copy(u);
    r2.r = 3; r2.x[7] = 4; n2.in.c = 5; member_copy(); nested_member(); local_init(); local_elements(1);
    element(&vs, 0);
    printf("%ld %ld %d %d %d %ld\n", sum(pick(0)), vu.l[2], r1.r, r1.x[7], n1.in.c, sum(g));
    return 0;
}
