#include <stdio.h>
#include <pthread.h>
extern int missing(void) __attribute__((weak));
__attribute__((weak)) int have(void) { return 4; }
static void *th(void *p) { *(int *)p = 9; return p; }
typedef int word __attribute__((mode(DI)));
int main(void) { int v = 0; pthread_t t; pthread_create(&t, 0, th, &v); pthread_join(t, 0); printf("%d %d %d %zu\n", missing != 0, have(), v, sizeof(word)); return 0; }
