// expect: GCC and Clang disagree about where this ms_struct bit-field goes
#pragma pack(1)
struct __attribute__((ms_struct)) s { char c; int x : 5; long : 0; char d; };
