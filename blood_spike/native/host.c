/* M1: a plain C program that calls the Blood library. */
#include <inttypes.h>
#include <stdio.h>
#include <stdlib.h>
#include "../blood_spike/src/spike.h"

static void trap(void) {
    int32_t code = blood_last_trap_code();
    printf("  trap %d %s\n", code, code ? blood_last_trap_msg() : "");
}

int main(void) {
    printf("spike_add(2, 40) = %" PRId64 "\n", spike_add(2, 40));
    trap();
    printf("spike_add(INT64_MAX, 1) = %" PRId64 "\n", spike_add(INT64_MAX, 1));
    trap();
    int64_t xs[] = {1, -2, 4};
    printf("spike_sum({1, -2, 4}) = %" PRId64 "\n", spike_sum(xs, 3));
    trap();
    printf("spike_sum(NULL, 0) = %" PRId64 "\n", spike_sum(NULL, 0));
    trap();
    printf("spike_sum(NULL, 3) = %" PRId64 "\n", spike_sum(NULL, 3));
    trap();
    uint64_t text = spike_greet((const uint8_t *)"C", 1);
    uint64_t len = spike_string_len(text);
    char *copy = calloc(len + 1, 1);
    if (!copy) return 1;
    spike_string_copy(text, (uint8_t *)copy, len);
    printf("spike_greet(\"C\") = %s\n", copy);
    free(copy);
    bool first = spike_string_free(text);
    bool second = spike_string_free(text);
    printf("free: %d, second free: %d\n", first, second);
    return 0;
}
