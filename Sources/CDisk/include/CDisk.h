#pragma once
#include <stdint.h>
#include <stdbool.h>

typedef struct {
    int32_t pid;
    uint64_t start;
    uint64_t written;
} DMProcess;

int dm_processes(DMProcess *values, int capacity, int *listed);
int dm_name(int pid, char *name, int capacity);
bool dm_disk0(uint64_t *written, uint64_t *identity);
int dm_executable(int pid, char *path, int capacity);

typedef struct {
    int32_t number;
    uint64_t identity;
    uint64_t written;
} DMDrive;
int dm_drives(DMDrive *drives, int capacity);

typedef struct {
    char path[1024];
    int64_t modified;
    int64_t nanos;
    int64_t size;
} DMFile;
int dm_writable(int pid, uint64_t start, DMFile *out, int capacity);
#include "DiskWhisper.h"
