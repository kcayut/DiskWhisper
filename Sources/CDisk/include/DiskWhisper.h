#pragma once
#include <stdint.h>
#include <stdbool.h>

typedef struct {
    uint64_t today;
    double high_seconds;
    bool known, over_budget, sustained, incomplete;
} DWWatch;

DWWatch dw_watch_step(DWWatch state, uint32_t budget_gb, uint32_t rate_mb,
                      double seconds, uint64_t bytes, bool available, bool reset,
                      uint64_t baseline, bool baseline_known, bool incomplete);

#include <stddef.h>
typedef struct {
    int32_t pid;
    uint64_t start;
    uint64_t written;
} DMProcess;

typedef struct DWBucket DWBucket;
typedef struct { uint64_t id, bytes; bool known; } DWDevice;
typedef struct { uint64_t bytes; double peak, peak_time, active; } DWWriter;
typedef struct {
    uint64_t disk, monitor;
    double seconds;
    uint64_t samples, detailed;
    bool has_disk;
} DWTotals;

// On success current[].written contains the delta for each process. The caller
// labels positive changes, then frees the returned bucket exactly once.
DWBucket *dw_difference(const DMProcess *old, size_t old_count, DMProcess *current,
                        size_t count, DWDevice before, DWDevice now, double seconds,
                        bool detailed, int32_t own);
void dw_record(DWBucket *, const char *process, const char *app, uint64_t bytes, double stamp);
DWTotals dw_totals(const DWBucket *);
typedef void (*DWRow)(void *, bool, const uint8_t *, size_t, DWWriter);
void dw_rows(const DWBucket *, void *, DWRow);
void dw_bucket_merge(DWBucket *target, const DWBucket *source);
void dw_bucket_free(DWBucket *);

DWBucket *dw_bucket_new(DWTotals);
void dw_bucket_put(DWBucket *, bool, const uint8_t *, size_t, DWWriter);

typedef struct DWHistory DWHistory;
// The callback borrows each bucket only until return. Do not mutate history in a callback.
typedef void (*DWVisit)(void *, int64_t, const DWBucket *);
DWHistory *dw_history_new(bool balanced, int64_t now);
void dw_history_free(DWHistory *);
void dw_history_configure(DWHistory *, bool balanced, int64_t now);
bool dw_history_add(DWHistory *, const DWBucket *, int64_t now);
void dw_history_saved(DWHistory *, int64_t now, bool include_memory);
size_t dw_history_buffer_bytes(const DWHistory *);
bool dw_history_pending(const DWHistory *);
bool dw_history_truncated(const DWHistory *);
void dw_history_live(const DWHistory *, int64_t now, void *, DWVisit);
void dw_history_batch(const DWHistory *, int64_t now, bool include_memory, int64_t from, int64_t until, void *, DWVisit);

typedef struct DWReport DWReport;
DWReport *dw_report_new(void);
void dw_report_buffered(DWReport *, const DWHistory *, int64_t now, int64_t from, int64_t step);
void dw_report_free(DWReport *);
void dw_report_add(DWReport *, int64_t key, const DWBucket *);
bool dw_report_append(DWReport *, const DWReport *file);
// Borrowed until the report changes or is released.
const DWBucket *dw_report_total(const DWReport *);
void dw_report_bins(const DWReport *, void *, DWVisit);

// The output buffer is borrowed only during the callback. 0 success, 1 invalid, 2 too large.
int32_t dw_lzfse(const uint8_t *, size_t, bool encode, void *, void (*)(void *, const uint8_t *, size_t));
