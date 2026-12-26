// expect: array size is negative
typedef char chk[sizeof(int)==8?1:-1];
