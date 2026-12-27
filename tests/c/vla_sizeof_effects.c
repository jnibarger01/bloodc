int main(void) {
    int n = 3;
    int a[2][n];
    int (*p)[n] = a;

    (void)sizeof *p++;

    return p == a + 1;
}
