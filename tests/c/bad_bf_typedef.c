// expect: changed alignment
typedef int A1 __attribute__((aligned(1)));
struct s { char c; A1 x : 5; };
int f(struct s *p) { return p->x; }
