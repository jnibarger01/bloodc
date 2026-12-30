/* The size of a pointer does not depend on the array it points to, so the bound in
   sizeof (int (*)[m++][2]) is not evaluated (GCC and Clang agree). */
int main(void) {
    int m = 4;
    unsigned long s = sizeof(int (*)[m++][2]);
    return (s == sizeof(int *) && m == 4) ? 0 : 1;
}
