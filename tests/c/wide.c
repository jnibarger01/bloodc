#include <stdio.h>
#include <wchar.h>
#include <uchar.h>
#include <string.h>
static wchar_t gw[] = L"h\u00e9llo \U0001F600 é世"; static const wchar_t *gp = L"a" L"b" "c\x41"; static char16_t u16[] = u"x\U0001F600é"; static char32_t u32[4] = U"é世x!"; static const char u8s[] = u8"é\u4e16"; static wchar_t fixed[3] = L"abcdef"; static struct { wchar_t n[4]; int k; } sw = {L"yo", 5};
int main(void) { for (wchar_t *p = gw; *p; p++) printf("%x ", (unsigned)*p); printf("%zu %zu %zu\n", sizeof gw, wcslen(gp), sizeof L"ab"); for (unsigned i = 0; i < sizeof u16 / 2; i++) printf("%x ", u16[i]); for (int i = 0; i < 4; i++) printf("%x ", (unsigned)u32[i]); for (unsigned i = 0; i < sizeof u8s; i++) printf("%02x", (unsigned char)u8s[i]);
  printf("\n%d %d %d %d %x %x\n", L'é' == 0xe9, u'é', (int)U'世', 'ab', '\377', L'\377'); wchar_t lw[] = L"loc"; wchar_t la[6] = {L'q', L"zz"[1]}; printf("%x %x %x %d %d %x\n", lw[2], la[1], la[5], fixed[2] == 'c', sw.k, sw.n[1]); printf("%s %zu\n", "caf\u00e9 naïve", strlen("naïve")); return 0; }
