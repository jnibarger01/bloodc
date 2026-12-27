/* Jumps that leave the scope of a variable-length array, or stay in it. */
int f(int n) { { int a[n]; a[0] = n; again: if (a[0]-- > 3) goto again; if (n > 1) goto out; } n = 7; out: return n; }
int g(int n) { switch (n) { case 1: { int a[n]; a[0] = 4; return a[0]; } default: break; } for (int i = 0; i < n; i++) { int b[i + 1]; b[i] = i; if (b[i] > 3) goto end; } end: return n; }
