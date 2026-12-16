#pragma once

#include <stdbool.h>
#include <stdint.h>

typedef struct {
    uint64_t instructions;
    uint64_t cycles;
    bool available;
} LoomThreadSample;

LoomThreadSample loom_thread_sample(void);
uint64_t loom_process_instructions(void);
