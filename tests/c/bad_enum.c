// expect: an enum wider than 32 bits
enum e { A = -1, B = 3000000000 };
int f(enum e x) { return x == B; }
