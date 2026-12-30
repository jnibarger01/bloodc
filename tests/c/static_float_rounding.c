/* An integer converted to float in a constant expression rounds once. Through double it rounds twice, and a
 * static initializer then differs by one unit in the last place from the same conversion at run time. */
#include <stdio.h>
#include <string.h>

#define BIG ((1L << 60) + (1L << 36) + 1)
static float a = BIG;
static float c = 9007199791611905L;
static float g = 18446744073709551615UL;
static float m = 1152921573326323713UL;
static float n = -BIG;
static float array[] = {(float)BIG, BIG, 16777217.0, 0.1f + 0.2f, 1.0f / 3.0f, 0.1 + 0.2f};
static struct { float f; double d; long double ld; } s = {BIG, BIG, (float)BIG};
static float sum = BIG + 0.0f;
static float twice = (double)BIG;
static int equal = (float)BIG == 0x1.000002p60f, less = (float)BIG < 0x1.000002p60f;

static unsigned bits(float f) { unsigned x; memcpy(&x, &f, 4); return x; }

int main(void) {
    static float local = BIG;
    volatile long v = BIG;
    float run = v;
    unsigned long long d;
    memcpy(&d, &s.d, 8);
    printf("%08x %08x %08x %08x %08x %08x %08x\n", bits(a), bits(c), bits(g), bits(m), bits(n), bits(local), bits(run));
    for (unsigned i = 0; i < sizeof array / sizeof *array; i++) printf("%08x ", bits(array[i]));
    printf("\n%08x %llx %.21Lg %08x %08x %d %d\n", bits(s.f), d, s.ld, bits(sum), bits(twice), equal, less);
    return 0;
}
