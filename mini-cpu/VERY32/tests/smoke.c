// Exercise arithmetic, comparisons, control flow and implicit HALT.
int main(void) {
    int a = 7;
    int b = 5;
    int result = 0;

    result = a * b;
    if (result > 30) {
        result = result / b;
    } else {
        result = 0;
    }

    while (b < 7) {
        b = b + 1;
    }

    return result;
}
