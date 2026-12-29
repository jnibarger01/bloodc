// expect: initializer is too large
// Each override clears what the one before stored. The bytes cleared are bounded, so this cannot run on for hours.
static char a[1][200000000] = { [0] = {[199999999] = 1}, [0] = {[199999999] = 1}, [0] = {[199999999] = 1} };
int main(void) { return 0; }
