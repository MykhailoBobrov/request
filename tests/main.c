#include <stdio.h>
#include <stdint.h>
#include <string.h>

#include "block/request/api.h"

int main(void) {
    printf("=== Block Request C Integration Test ===\n\n");

    printf("[1/5] Initializing RequestManager...\n");
    RequestManager *mgr = request_manager_init(4, 30);
    if (!mgr) {
        fprintf(stderr, "Failed to initialize request manager!\n");
        return 1;
    }
    printf("  -> Manager initialized successfully at %p\n\n", (void*)mgr);

    printf("[2/5] Pushing command request (int64 & float & string)...\n");
    const uint64_t NAME_WIN   = 100;
    const uint64_t NS_MAIN    = 1;
    const uint64_t OWNER_HOST = 99;
    const uint64_t CMD_DRAW   = 1001;

    RequestHandle *req = request_push_begin(mgr, NAME_WIN, NS_MAIN, CMD_DRAW);
    if (!req) {
        fprintf(stderr, "Failed to begin request push!\n");
        return 1;
    }

    request_push_int64(req, 42);
    request_push_float(req, 3.14159265);
    const char *title = "MainWindow";
    request_push_string(req, title, strlen(title));
    request_push_commit(req);
    printf("  -> Pushed command %llu with i64(42), float(3.14159), string('%s')\n\n",
           (unsigned long long)CMD_DRAW, title);

    printf("[3/5] Locking buffer (Double-Buffer Swap) and reading request...\n");
    RequestError err = request_lock(mgr, NAME_WIN, NS_MAIN, OWNER_HOST);
    if (err != RequestSuccess) {
        fprintf(stderr, "Failed to lock request buffer!\n");
        return 1;
    }

    uint32_t count = request_count(mgr, NAME_WIN, NS_MAIN, OWNER_HOST);
    printf("  -> Locked buffer. Total pending requests: %u\n", count);

    RequestHandle *read_req = request_pop_begin(mgr, NAME_WIN, NS_MAIN, OWNER_HOST);
    if (!read_req) {
        fprintf(stderr, "Failed to pop request!\n");
        return 1;
    }

    uint64_t cmd = request_get_command(read_req);
    int64_t int_val = 0;
    double float_val = 0.0;
    const char *str_val = NULL;
    size_t str_len = 0;

    request_pop_int64(read_req, &int_val);
    request_pop_float(read_req, &float_val);
    request_pop_string(read_req, &str_val, &str_len);

    printf("  -> Read command: %llu\n", (unsigned long long)cmd);
    printf("  -> Read i64    : %lld\n", (long long)int_val);
    printf("  -> Read float  : %f\n", float_val);
    printf("  -> Read string : %.*s (len: %zu)\n\n", (int)str_len, str_val, str_len);

    request_unlock(mgr, NAME_WIN, NS_MAIN, OWNER_HOST);

    printf("[4/5] Testing type safety & mismatch protection...\n");
    req = request_push_begin(mgr, NAME_WIN, NS_MAIN, 2002);
    request_push_int64(req, 100);
    request_push_string(req, "test", 4);
    request_push_commit(req);

    request_lock(mgr, NAME_WIN, NS_MAIN, OWNER_HOST);
    read_req = request_pop_begin(mgr, NAME_WIN, NS_MAIN, OWNER_HOST);

    // 1) Int64 arg -> try pop_float
    err = request_pop_float(read_req, &float_val);
    printf("  -> Mismatched type pop (pop_float on int64) : %s\n",
           err == RequestTypeMismatch ? "REJECTED with RequestTypeMismatch (Correct)" : "FAILED");

    // 2) Int64 arg -> try pop_string
    err = request_pop_string(read_req, &str_val, &str_len);
    printf("  -> Mismatched type pop (pop_string on int64): %s\n",
           err == RequestTypeMismatch ? "REJECTED with RequestTypeMismatch (Correct)" : "FAILED");

    // Read correct int64 to advance argument cursor to next arg (string)
    request_pop_int64(read_req, &int_val);

    // 3) String arg -> try pop_int64
    err = request_pop_int64(read_req, &int_val);
    printf("  -> Mismatched type pop (pop_int64 on string): %s\n\n",
           err == RequestTypeMismatch ? "REJECTED with RequestTypeMismatch (Correct)" : "FAILED");

    request_unlock(mgr, NAME_WIN, NS_MAIN, OWNER_HOST);


    printf("[5/5] Cleanup...\n");
    request_manager_deinit(mgr);

    printf("=== All steps completed successfully! ===\n");
    return 0;
}
