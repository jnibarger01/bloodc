#include <string.h>
#include <stdlib.h>
#include <signal.h>
struct s; struct u { int x; };
int *ip; const int *cip; char *cp; unsigned char *ucp; void *vp; const void *cvp; long *lp; int i; struct u *up; int (*fp)(int); int (*fp0)(); int arr[3]; int (*ap)[3]; const char *const *ccpp; char **cpp; volatile int *vip;
int take(int *p); int takec(const char *s); void nothing(void);
int g(void) {
  ip = cip;
  ip = cp;
  cp = ucp;
  ip = vp; vp = ip; cip = ip; cvp = cip;
  vp = cip;
  ip = i;
  i = ip;
  ip = 0; ip = (void *)0; ip = NULL; ip = (int *)i; i = (int)(long)ip;
  take(cip);
  takec(cp); takec("x"); cp = "lit";
  up = ip;
  fp = fp0; fp0 = fp; ap = &arr;
  ccpp = cpp;
  if (ip == cp) i = 1;
  if (ip == i) i = 1;
  if (ip == 0 || ip == vp || cip == ip) i = 2;
  vp = i ? ip : cp;
  ip = i ? ip : 0; signal(1, SIG_IGN);
  int *z = cp;
  struct u q = {5}, *qp[2] = {&q, vip};
  ip = vip;
  lp = (long long *)0;
  _Bool b = ip; free(ip); memcpy(vp, cip, 4); qsort(arr, 3, 4, (int (*)(const void *, const void *))0);
  return cip;
}
int *h(void) { return cp; }
void n(void) { return 5; }
void n2(void) { return nothing(); }
