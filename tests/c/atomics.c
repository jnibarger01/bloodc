#include <stdatomic.h>
#include <pthread.h>
#include <stdio.h>
#include <stdint.h>
static _Atomic int n; static _Atomic(long) l; static atomic_uint u; static _Thread_local int tls = 5; static __thread long tl2; static int plain; static _Atomic(int *) ap; static int arr[4] = {10, 20, 30, 40}; static _Atomic double ad; static _Atomic float af = 1.5f; static atomic_flag fl = ATOMIC_FLAG_INIT; static _Atomic unsigned char small; _Thread_local int ext_tls = 3;
static void *work(void *a) { for (int i = 0; i < 20000; i++) { n++; atomic_fetch_add_explicit(&l, 2, memory_order_relaxed); u += 3; small++; __atomic_add_fetch(&plain, 1, __ATOMIC_SEQ_CST); int e = atomic_load(&n); (void)atomic_compare_exchange_weak(&n, &e, e); } tls += 1; tl2 = tls; *(long *)a = tl2; return 0; }
int main(void) { pthread_t t[4]; long r[4]; for (int i = 0; i < 4; i++) pthread_create(&t[i], 0, work, &r[i]); for (int i = 0; i < 4; i++) pthread_join(t[i], 0);
  printf("%d %ld %u %d %d %d %ld %ld %d\n", n, l, u, small, plain, tls, tl2, r[3], ext_tls); atomic_init(&ap, arr); int *old = atomic_fetch_add(&ap, 2); ap++; printf("%d %d\n", (int)(old - arr), *atomic_load(&ap)); ap = arr + 1; printf("%d %d %d\n", *ap, n--, --n);
  int e = 1; _Bool ok = atomic_compare_exchange_strong(&n, &e, 5); printf("%d %d %d\n", ok, e, atomic_exchange(&n, 9)); printf("%d %d\n", atomic_flag_test_and_set(&fl), atomic_flag_test_and_set(&fl)); atomic_flag_clear(&fl); printf("%d\n", atomic_flag_test_and_set(&fl));
  long v = 7, w = 8, o; static long l; __atomic_store(&l, &v, __ATOMIC_RELEASE); __atomic_load(&l, &o, __ATOMIC_ACQUIRE); printf("%ld ", o); __atomic_exchange(&l, &w, &o, __ATOMIC_SEQ_CST); printf("%ld %ld\n", o, l); int pl = 6; printf("%d %d %d %d\n", __sync_fetch_and_add(&pl, 4), __sync_val_compare_and_swap(&pl, 10, 11), __sync_bool_compare_and_swap(&pl, 10, 12), pl);
  printf("%d %d %d %d\n", __atomic_fetch_or(&pl, 4, 5), __atomic_and_fetch(&pl, 9, 5), __atomic_xor_fetch(&pl, 1, 5), atomic_is_lock_free(&n)); ad = af + 1; af = atomic_load(&ad) * 2; printf("%g %g\n", (double)ad, (double)af); small = 250; small += 10; printf("%d %d\n", small, (small = 300)); return 0; }
