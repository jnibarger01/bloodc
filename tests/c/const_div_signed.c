enum { A = 6 / -1, B = 7 % -2, C = -128 / -1 };
_Static_assert(-2147483647 / -1 == 2147483647, "int quotient");
_Static_assert(-9223372036854775807L / -1 == 9223372036854775807L, "long quotient");
_Static_assert(-9223372036854775807L % -1 == 0, "long remainder");
int main(void) {
    int a[C == 128 ? 2 : 1];
    switch (-A) { case 6: break; default: return 1; }
    return -A + (B == 1) + (int)(sizeof a / sizeof a[0]) - 2;
}
