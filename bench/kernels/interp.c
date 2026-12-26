#include <stdio.h>
/* A bytecode loop: switch dispatch, and locals that must stay in registers. */
enum { PUSH, ADD, SUB, DUP, JNZ, POP, SWAP, HALT };
int main(void) {
  /* sum = 0; n = 40000000; do { sum += n; n -= 1; } while (n); stack: sum n */
  static const int p[] = {PUSH, 0, PUSH, 40000000, DUP, POP, SWAP, ADD, SWAP, PUSH, 1, SUB, DUP, JNZ, 4, HALT};
  long st[16]; int sp = 0, pc = 0; unsigned long acc = 1;
  for (;;) switch (p[pc++]) {
    case PUSH: st[sp++] = p[pc++]; break;
    case ADD: st[sp - 1] += st[sp - 2]; acc = acc * 31 + (unsigned long)st[sp - 1]; break;
    case SUB: sp--; st[sp - 1] -= st[sp]; break;
    case DUP: st[sp] = st[sp - 1]; sp++; break;
    case JNZ: if (st[--sp]) pc = p[pc]; else pc++; break;
    case POP: sp--; break;
    case SWAP: { long t = st[sp - 1]; st[sp - 1] = st[sp - 2]; st[sp - 2] = t; break; }
    case HALT: printf("%lu %ld\n", acc, st[0]); return 0;
  }
}
