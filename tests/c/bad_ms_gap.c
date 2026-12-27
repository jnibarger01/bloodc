// expect: GCC and Clang disagree about where this ms_struct bit-field goes
struct __attribute__((ms_struct)) s { unsigned short a; unsigned b : 28 __attribute__((packed)); unsigned c : 19; unsigned d; };
