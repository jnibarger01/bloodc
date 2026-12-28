// expect: vector size is too large
typedef int V __attribute__((vector_size(1ull << 40))); V v;
int main(void) { return 0; }
