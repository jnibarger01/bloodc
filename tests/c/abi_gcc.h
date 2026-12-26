/* Fields whose typedef changes their alignment. GCC, and Clang by version 23, decide whether such a
   field is misaligned by the type's own alignment; Clang 18 used the typedef's. So the reference
   here is GCC. */
typedef char C16 __attribute__((aligned(16)));
typedef int I1 __attribute__((aligned(1)));
struct __attribute__((packed)) tdef { int a; C16 b; };          /* registers: a char cannot be misaligned */
struct tdef1 { char a; I1 b; };                                /* memory: the int is */
#pragma pack(push, 2)
struct tdef2 { short a; char b; long c; };                   /* memory: c is */
#pragma pack(pop)
struct tdef t_tdef(int k, struct tdef x, int z);
struct tdef1 t_tdef1(int k, struct tdef1 x, int z);
struct tdef2 t_tdef2(int k, struct tdef2 x, int z);
long t_va(int n, ...);
/* `packed` lowers the alignment of `ms_struct` bit-fields, except in Clang 18. */
struct __attribute__((ms_struct, packed)) msp1 { char c; int x : 5; };
struct __attribute__((ms_struct)) msp2 { char c; int x : 5 __attribute__((packed)); };
struct __attribute__((ms_struct, packed)) msp3 { char c; int x : 5; int y : 20; short z : 3; };
_Static_assert(sizeof(struct msp1) == 5 && sizeof(struct msp2) == 5 && sizeof(struct msp3) == 7, "ms_struct with packed");
