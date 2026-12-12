int main(void) {
    int value = 3;
    int result = 0;
    if (value <= 3) {
        result = 1;
    } else {
        result = 2;
    }
    if (value >= 3) {
        result = result + 4;
    } else {
        result = 0;
    }
    return result;
}
