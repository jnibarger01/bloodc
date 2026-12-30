/* A bit-field store may rewrite its neighbours in the same run of bit-fields, but no other member (C11 3.14):
 * another thread may be writing that one. */
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

enum { N = 2000000 };

struct wide { int a : 24; _Atomic unsigned char rc; } w;
struct before { _Atomic unsigned char rc; int a : 24; } b;
struct shortrc { int a : 8; _Atomic short rc; } h;
struct split { int a : 8; char : 0; int b : 8; } z;
struct nested { int a : 8; struct { _Atomic char rc; } in; } t;
struct eight { long long a : 40; _Atomic char rc; } e;
struct flex { int a : 8; char data[]; };
struct same { int a : 3, b : 5; signed c : 7; unsigned d : 1; } k;

#define RACE(name, neighbour, field)                                                                              \
    static void *name##_count(void *p) { for (int i = 0; i < N; i++) neighbour; return p; }                        \
    static void *name##_set(void *p) { for (int i = 0; i < N; i++) { field; __asm__ volatile("" ::: "memory"); }   \
        return p; }                                                                                                \
    static void name(void) { pthread_t x, y; pthread_create(&x, 0, name##_count, 0);                               \
        pthread_create(&y, 0, name##_set, 0); pthread_join(x, 0); pthread_join(y, 0); }

RACE(race_wide, w.rc++, w.a++)
RACE(race_before, b.rc++, b.a++)
RACE(race_short, h.rc++, h.a = i)
RACE(race_split, z.b++, z.a = i)
RACE(race_nested, t.in.rc++, t.a = i)
RACE(race_eight, e.rc++, e.a++)

int main(void) {
    race_wide(); race_before(); race_short(); race_split(); race_nested(); race_eight();
    printf("wide %d %d\n", w.rc == (unsigned char)N, (int)w.a);
    printf("before %d %d\n", b.rc == (unsigned char)N, (int)b.a);
    printf("short %d %d\n", h.rc == (short)N, (int)h.a);
    printf("split %d %d\n", (int)z.b, (int)z.a);
    printf("nested %d %d\n", t.in.rc == (char)N, (int)t.a);
    printf("eight %d %lld\n", e.rc == (char)N, (long long)e.a);

    struct flex *f = malloc(sizeof *f + 8);
    memset(f, 0x5a, sizeof *f + 8);
    f->a = -3;
    printf("flex %d %x %x\n", (int)f->a, f->data[0], f->data[3]);
    free(f);

    w.a = -5; w.rc = 200; w.a += 7;
    b.a = -8388608; b.rc = 9; b.a--;
    k.a = 3; k.b = 17; k.c = -60; k.d = 1; k.b++;
    e.a = -123456789012LL; e.rc = 'q';
    printf("%d %d %d %d %d %d %d %d %lld %c\n", (int)w.a, w.rc, (int)b.a, b.rc, (int)k.a, (int)k.b, (int)k.c, (int)k.d,
           (long long)e.a, e.rc);
    return 0;
}
