// expect: assignment to a const object
struct S{int a;};void f(const struct S *p){p->a++;}
