int main(void) {
    return _Generic(0, default: 1, int: 2, char: 3) + _Generic(1.0, int: 10, default: 20);
}
