int main(void) {
    int n = 3;
    int a[2][n];
    int (*p)[n] = a;
    int k = 0;
    unsigned long s = sizeof(k++);
    unsigned long t = sizeof(a[k++]);
    (void)sizeof *p++;
    return (p == a + 1) + (k == 1) + 10 * (s == sizeof(int)) + 100 * (t == 3 * sizeof(int));
}
