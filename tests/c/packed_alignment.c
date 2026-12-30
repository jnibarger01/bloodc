/* Objects in packed structs can sit at any address. Claiming their type's alignment for them lets the optimizer use
   instructions that fault. */
#include <stdio.h>
#include <string.h>

typedef __int128 s128;
struct __attribute__((packed)) O { char c; s128 a[4]; };
struct In { s128 x; };
struct __attribute__((packed)) P { char c; struct In in[4]; };
struct S { char c; struct __attribute__((packed)) { s128 x; }; s128 y; };
struct __attribute__((packed)) V { char c; int a[64]; double d[16]; long double e[4]; s128 m[3][2]; };
struct __attribute__((packed)) W { char c; struct In in; };

static void mv(struct O *p, int i) { p->a[i] = p->a[i + 1]; }
static void rec(struct P *p, int i) { p->in[i].x = p->in[i + 1].x; }
static void anon(struct S *p, s128 v) { p->x |= v; p->y += p->x; }
static void loops(struct V *p) {
    for (int i = 0; i < 64; i++) p->a[i] += i;
    for (int i = 0; i < 16; i++) p->d[i] = p->d[i] * 2 + 1;
    for (int i = 0; i < 4; i++) *(p->e + i) += i;
    for (int i = 0; i < 3; i++) { p->m[i][0] = i; p->m[i][1] += p->m[i][0]; (*(p->m + i))[1]++; }
}
static long long pick(struct W *p, struct W *q, int k) { return (long long)(k ? p->in : q->in).x; }

static void (*volatile do_mv)(struct O *, int) = mv;
static void (*volatile do_rec)(struct P *, int) = rec;
static void (*volatile do_anon)(struct S *, s128) = anon;
static void (*volatile do_loops)(struct V *) = loops;
static long long (*volatile do_pick)(struct W *, struct W *, int) = pick;

struct O o;
struct P p;
struct S s;
struct V v;
struct W w, w2;

int main(void) {
    o.a[2] = 7;
    do_mv(&o, 1);
    p.in[3].x = 11;
    do_rec(&p, 2);
    s.x = 40;
    do_anon(&s, 2);
    do_loops(&v);
    w.in.x = 5;
    w2.in.x = 6;
    long long sum = 0;
    for (int i = 0; i < 64; i++) sum += v.a[i];
    printf("%d %d %d %d %lld %d %d %d %lld %lld\n", (int)o.a[1], (int)p.in[2].x, (int)s.x, (int)s.y, sum,
           (int)v.d[15], (int)v.e[3], (int)v.m[2][1], do_pick(&w, &w2, 1), do_pick(&w, &w2, 0));
    return 0;
}
