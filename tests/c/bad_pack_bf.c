// expect: bit-fields under
#pragma pack(1)
struct s { char c; int x : 5; };
int f(struct s *p) { return p->x; }
