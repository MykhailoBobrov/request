#ifndef REQUEST_API_H
#define REQUEST_API_H

#include <stdint.h>
#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef enum {
    RequestSuccess         = 0,
    RequestBufferNotFound  = 1,
    RequestBufferLocked    = 2,
    RequestQueueFull       = 3,
    RequestQueueEmpty      = 4,
    RequestTooManyArgs     = 5,
    RequestPayloadOverflow = 6,
    RequestTypeMismatch    = 7,
    RequestUnknown         = -1,
} RequestError;

/* Opaque structures */
typedef struct RequestManager RequestManager;
typedef struct RequestHandle  RequestHandle;

/* ── Init / Deinit ───────────────────────────────────── */
RequestManager* request_manager_init  (size_t num_buffers, size_t max_slots_per_buffer);
void            request_manager_deinit(RequestManager* mgr);

/* ── Producer ────────────────────────────────────────── */
RequestHandle* request_push_begin  (RequestManager* mgr, uint64_t name, uint64_t ns, uint64_t cmd);
RequestError   request_push_int64  (RequestHandle* req, int64_t val);
RequestError   request_push_uint64 (RequestHandle* req, uint64_t val);
RequestError   request_push_float  (RequestHandle* req, double val);
RequestError   request_push_string (RequestHandle* req, const char* str, size_t len);
RequestError   request_push_bytes  (RequestHandle* req, const uint8_t* data, size_t len);
RequestError   request_push_commit (RequestHandle* req);

/* ── Consumer ────────────────────────────────────────── */
RequestError   request_lock        (RequestManager* mgr, uint64_t name, uint64_t ns, uint64_t owner);
void           request_unlock      (RequestManager* mgr, uint64_t name, uint64_t ns, uint64_t owner);
uint32_t       request_count       (RequestManager* mgr, uint64_t name, uint64_t ns, uint64_t owner);
RequestHandle* request_pop_begin   (RequestManager* mgr, uint64_t name, uint64_t ns, uint64_t owner);
uint64_t       request_get_command (RequestHandle* req);
RequestError   request_pop_int64   (RequestHandle* req, int64_t* out_val);
RequestError   request_pop_uint64  (RequestHandle* req, uint64_t* out_val);
RequestError   request_pop_float   (RequestHandle* req, double* out_val);
RequestError   request_pop_string  (RequestHandle* req, const char** out_ptr, size_t* out_len);
RequestError   request_pop_bytes   (RequestHandle* req, const uint8_t** out_ptr, size_t* out_len);

#ifdef __cplusplus
}
#endif

#endif /* REQUEST_API_H */