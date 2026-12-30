// expect: integer constant expression
enum { A = (-2147483647 - 1) / -1 };
int main(void){return A;}
