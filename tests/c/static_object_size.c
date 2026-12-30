/* A static object takes sizeof bytes, also when a packed bit-field is its last member: tables gathered in a section
   are walked by that size. */
#include <stdio.h>

struct __attribute__((packed)) F { char k; int a : 3; };
struct __attribute__((packed)) G { char k; int a : 3; int b : 9; };

static struct F f1 __attribute__((section("tabf"), used)) = {1, 2};
static struct F f2 __attribute__((section("tabf"), used)) = {3, 1};
static struct G g1 __attribute__((section("tabg"), used)) = {1, 1, 100};
static struct G g2 __attribute__((section("tabg"), used)) = {2, 2, -100};

extern char __start_tabf[], __stop_tabf[], __start_tabg[], __stop_tabg[];

int main(void) {
    printf("%zu %td %zu %td:", sizeof f1, __stop_tabf - __start_tabf, sizeof g1, __stop_tabg - __start_tabg);
    int keys = 0, values = 0;
    for (struct F *p = (struct F *)__start_tabf; p < (struct F *)__stop_tabf; p++) { keys += p->k; values += p->a * p->k; }
    for (struct G *p = (struct G *)__start_tabg; p < (struct G *)__stop_tabg; p++) { keys += p->k; values += p->b * p->k; }
    printf(" %d %d\n", keys, values);
    return 0;
}
