// expect: over-aligned bit-fields
struct s { char c; int x : 5 __attribute__((aligned(16))); };
int f(struct s *p) { return p->x; }
