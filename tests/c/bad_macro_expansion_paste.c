// expect: macro expansion produces too much text
#define p(x) x##x
#define q(x) p(x)
int q(q(q(q(q(q(q(q(q(q(q(q(q(q(q(q(q(q(q(q(q(q(q(q(q(q(q(q(q(q(a))))))))))))))))))))))))))))));
