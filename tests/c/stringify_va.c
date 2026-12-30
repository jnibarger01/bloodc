// `#` keeps no space for an argument that `, ##` removed together with its comma.
#include <stdio.h>
#define S_(...) #__VA_ARGS__
#define S(...) S_(__VA_ARGS__)
#define ADD(a, ...) f(a, ## __VA_ARGS__)
int main(void) {
    puts(S(ADD(0)));
    puts(S(ADD(0,)));
    puts(S(ADD(0, 1)));
    return 0;
}
