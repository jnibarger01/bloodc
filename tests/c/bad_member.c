// expect: no member named 'z'
struct S{int x;};int f(struct S*s){return s->z;}
