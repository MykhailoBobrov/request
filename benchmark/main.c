#include <stdio.h>
#include <stdint.h>
#include <time.h>

#include "block/request/api.h"

#define ITERATIONS 1000000ULL

static inline uint64_t get_time_ns(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (uint64_t)ts.tv_sec * 1000000000ULL + (uint64_t)ts.tv_nsec;
}

int main(void) {
    printf("=== Block Request Performance Benchmark ===\n");
    printf("Iterations per test: %llu\n\n", (unsigned long long)ITERATIONS);

    RequestManager *mgr = request_manager_init(4, 32);

    const uint64_t NAME_WIN   = 1;
    const uint64_t NS_MAIN    = 0;
    const uint64_t OWNER_HOST = 10;

    // Test 1: Push + Lock + Pop int64
    uint64_t start = get_time_ns();
    volatile int64_t sink = 0;
    for (uint64_t i = 0; i < ITERATIONS; i++) {
        RequestHandle *w = request_push_begin(mgr, NAME_WIN, NS_MAIN, 1);
        request_push_int64(w, (int64_t)i);
        request_push_commit(w);

        request_lock(mgr, NAME_WIN, NS_MAIN, OWNER_HOST);
        RequestHandle *r = request_pop_begin(mgr, NAME_WIN, NS_MAIN, OWNER_HOST);
        int64_t val = 0;
        request_pop_int64(r, &val);
        sink = val;
        request_unlock(mgr, NAME_WIN, NS_MAIN, OWNER_HOST);
    }
    uint64_t duration = get_time_ns() - start;
    (void)sink;

    double ns_per_op = (double)duration / (double)ITERATIONS;
    printf("[1] Push + Swap + Pop (int64)          : %8.2f ns/op (%10.0f ops/sec)\n",
           ns_per_op, 1000000000.0 / ns_per_op);

    // Test 2: Double-Buffering Batch Throughput (30 reqs per swap)
    uint64_t batches = ITERATIONS / 30;
    start = get_time_ns();
    for (uint64_t b = 0; b < batches; b++) {
        for (int i = 0; i < 30; i++) {
            RequestHandle *w = request_push_begin(mgr, NAME_WIN, NS_MAIN, 2);
            request_push_int64(w, i);
            request_push_commit(w);
        }
        request_lock(mgr, NAME_WIN, NS_MAIN, OWNER_HOST);
        uint32_t count = request_count(mgr, NAME_WIN, NS_MAIN, OWNER_HOST);
        for (uint32_t i = 0; i < count; i++) {
            RequestHandle *r = request_pop_begin(mgr, NAME_WIN, NS_MAIN, OWNER_HOST);
            int64_t val = 0;
            request_pop_int64(r, &val);
            sink = val;
        }
        request_unlock(mgr, NAME_WIN, NS_MAIN, OWNER_HOST);
    }
    duration = get_time_ns() - start;

    ns_per_op = (double)duration / (double)(batches * 30);
    printf("[2] Batch Double-Buffer (30 reqs/swap) : %8.2f ns/op (%10.0f ops/sec)\n",
           ns_per_op, 1000000000.0 / ns_per_op);

    request_manager_deinit(mgr);

    printf("\n=== Benchmark Completed Successfully ===\n");
    return 0;
}
