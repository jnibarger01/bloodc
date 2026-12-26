/* Built with -fvisibility=hidden: which of these can the program see or replace? */
#pragma weak absent
extern int absent(void);
extern int from_main(void);
int by_flag(void) { return 1; }
__attribute__((visibility("default"))) int shown(void) { return 2; }
__attribute__((visibility("hidden"))) int hidden(void) { return 3; }
__attribute__((visibility("protected"))) int prot(void) { return 4; }
#pragma GCC visibility push(default)
int pushed(void) { return 5; }
#pragma GCC visibility push(hidden)
int nested(void) { return 6; }
#pragma GCC visibility pop
extern int later(void);
#pragma GCC visibility pop
int later(void) { return 7; }
int var = 8;
__attribute__((visibility("default"))) int shown_var = 9;
int by_flag2(void) { return 1; }
__attribute__((visibility("default"))) int total(void) {
  return by_flag() + shown() * 10 + hidden() * 100 + prot() * 1000 + pushed() * 10000 + nested() * 100000 + var * 1000000 + (absent ? absent() : 0) + from_main();
}
