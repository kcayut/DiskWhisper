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
