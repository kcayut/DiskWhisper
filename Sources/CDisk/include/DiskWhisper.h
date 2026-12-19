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
