// expect: _Atomic is only supported for scalars
struct S{long a[3];};_Atomic struct S d;
