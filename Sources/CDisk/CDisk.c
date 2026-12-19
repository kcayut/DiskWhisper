#include "CDisk.h"
#include <libproc.h>
#include <sys/resource.h>
#include <IOKit/IOKitLib.h>
#include <IOKit/storage/IOBlockStorageDriver.h>
#include <IOKit/IOBSD.h>

int dm_processes(DMProcess *values, int capacity, int *listed) {
    int pids[8192];
    int count = proc_listallpids(pids, sizeof pids);
    *listed = count;
    int n = 0;
    for (int i = 0; i < count && i < 8192 && n < capacity; ++i) {
        struct rusage_info_v2 info = {0};
        if (proc_pid_rusage(pids[i], RUSAGE_INFO_V2, (rusage_info_t *)&info) == 0) {
            values[n++] = (DMProcess){pids[i], info.ri_proc_start_abstime, info.ri_diskio_byteswritten};
        }
    }
    return n;
}

int dm_name(int pid, char *name, int capacity) {
    return proc_name(pid, name, capacity);
}

static bool dm_statistics(io_registry_entry_t driver, uint64_t *written, uint64_t *identity) {
    CFTypeRef stats = IORegistryEntryCreateCFProperty(driver, CFSTR(kIOBlockStorageDriverStatisticsKey),
                                                     kCFAllocatorDefault, 0);
    bool valid = IORegistryEntryGetRegistryEntryID(driver, identity) == KERN_SUCCESS;
    if (!stats) return false;
    int64_t value = 0;
    CFNumberRef bytes = CFGetTypeID(stats) == CFDictionaryGetTypeID()
        ? CFDictionaryGetValue(stats, CFSTR(kIOBlockStorageDriverStatisticsBytesWrittenKey)) : NULL;
    valid = valid && bytes && CFGetTypeID(bytes) == CFNumberGetTypeID()
            && CFNumberGetValue(bytes, kCFNumberSInt64Type, &value) && value >= 0;
    CFRelease(stats);
    if (valid) *written = (uint64_t)value;
    return valid;
}

// Match the whole device. Do not add partition, APFS and physical counters together.
bool dm_disk0(uint64_t *written, uint64_t *identity) {
    CFMutableDictionaryRef match = IOBSDNameMatching(kIOMainPortDefault, 0, "disk0");
    if (!match) return false;
    io_service_t media = IOServiceGetMatchingService(kIOMainPortDefault, match);
    if (!media) return false;
    io_registry_entry_t driver = IO_OBJECT_NULL;
    kern_return_t result = IORegistryEntryGetParentEntry(media, kIOServicePlane, &driver);
    IOObjectRelease(media);
    if (result != KERN_SUCCESS) return false;
    bool valid = dm_statistics(driver, written, identity);
    IOObjectRelease(driver);
    return valid;
}

int dm_executable(int pid, char *path, int capacity) {
    return proc_pidpath(pid, path, capacity);
}

#include <stdio.h>
#include <IOKit/storage/IOMedia.h>

// Discover only whole media directly backed by a block storage driver.
int dm_drives(DMDrive *drives, int capacity) {
    io_iterator_t iterator;
    if (IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(kIOMediaClass),
                                     &iterator) != KERN_SUCCESS) return 0;
    int count = 0;
    io_registry_entry_t media;
    while (count < capacity && (media = IOIteratorNext(iterator))) {
        CFTypeRef name = IORegistryEntryCreateCFProperty(media, CFSTR("BSD Name"), kCFAllocatorDefault, 0);
        char bsd[64], suffix;
        int number;
        io_registry_entry_t parent;
        if (name && CFGetTypeID(name) == CFStringGetTypeID()
            && CFStringGetCString(name, bsd, sizeof bsd, kCFStringEncodingASCII)
            && sscanf(bsd, "disk%d%c", &number, &suffix) == 1 && number >= 0
            && IORegistryEntryGetParentEntry(media, kIOServicePlane, &parent) == KERN_SUCCESS) {
            DMDrive drive = {.number = number};
            if (IOObjectConformsTo(parent, "IOBlockStorageDriver")
                && dm_statistics(parent, &drive.written, &drive.identity)) drives[count++] = drive;
            IOObjectRelease(parent);
        }
        if (name) CFRelease(name);
        IOObjectRelease(media);
    }
    IOObjectRelease(iterator);
    return count;
}

#include <sys/stat.h>
#include <sys/fcntl.h>
#include <unistd.h>
#include <string.h>

static bool dm_owned(int pid, uint64_t start) {
    struct proc_bsdinfo owner;
    struct rusage_info_v2 info = {0};
    return proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &owner, sizeof owner) == sizeof owner
        && owner.pbi_uid == getuid()
        && proc_pid_rusage(pid, RUSAGE_INFO_V2, (rusage_info_t *)&info) == 0
        && info.ri_proc_start_abstime == start;
}

// User-triggered metadata snapshot only. Never open files or read their contents.
int dm_writable(int pid, uint64_t start, DMFile *out, int capacity) {
    if (!dm_owned(pid, start)) return 0;
    struct proc_fdinfo fds[2048];
    int length = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, fds, sizeof fds);
    int count = 0;
    for (int i = 0; i < length / (int)sizeof(*fds) && count < capacity; i++) {
        if (fds[i].proc_fdtype != PROX_FDTYPE_VNODE) continue;
        struct vnode_fdinfowithpath item = {0};
        if (proc_pidfdinfo(pid, fds[i].proc_fd, PROC_PIDFDVNODEPATHINFO, &item, sizeof item) != sizeof item
            || !(item.pfi.fi_openflags & FWRITE) || !item.pvip.vip_path[0]) continue;
        const struct vinfo_stat *stats = &item.pvip.vip_vi.vi_stat;
        if (!S_ISREG(stats->vst_mode)) continue;
        memcpy(out[count].path, item.pvip.vip_path, sizeof out[count].path);
        out[count].path[sizeof out[count].path - 1] = 0;
        out[count].modified = stats->vst_mtime;
        out[count].nanos = stats->vst_mtimensec;
        out[count].size = stats->vst_size;
        count++;
    }
    return dm_owned(pid, start) ? count : 0;
}
