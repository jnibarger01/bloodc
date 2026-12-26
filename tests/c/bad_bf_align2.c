// expect: over-aligned bit-fields
struct __attribute__((packed)) s { char c; int x : 5 __attribute__((aligned(2))); };
int f(struct s *p) { return p->x; }
