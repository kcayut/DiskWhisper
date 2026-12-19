//! The host owns each Box handle, and serializes access to it. All borrowed
//! buffers and callbacks expire before the call returns. No Swift object is retained.
use crate::sample::{Bucket, Device, Process, Totals, Writer};
use std::ffi::{c_char, c_void, CStr};
use std::{ptr, slice};

#[no_mangle]
unsafe extern "C" fn dw_difference(
    old: *const Process,
    old_count: usize,
    current: *mut Process,
    count: usize,
    before: Device,
    now: Device,
    seconds: f64,
    detailed: bool,
    own: i32,
) -> *mut Bucket {
    if old_count > 8192
        || count > 8192
        || (old_count != 0 && old.is_null())
        || (count != 0 && current.is_null())
    {
        return ptr::null_mut();
    }
    // SAFETY: Swift supplies disjoint, aligned buffers of these lengths. Empty arrays may have null base addresses.
    let old = if old_count == 0 {
        &[]
    } else {
        unsafe { slice::from_raw_parts(old, old_count) }
    };
    let current = if count == 0 {
        &mut []
    } else {
        unsafe { slice::from_raw_parts_mut(current, count) }
    };
    crate::sample::difference(old, current, before, now, seconds, detailed, own)
        .map_or(ptr::null_mut(), |bucket| Box::into_raw(Box::new(bucket)))
}

#[no_mangle]
unsafe extern "C" fn dw_record(
    bucket: &mut Bucket,
    process: *const c_char,
    app: *const c_char,
    bytes: u64,
    stamp: f64,
) {
    // SAFETY: Swift String arguments are NUL-terminated for this call.
    let process = unsafe { CStr::from_ptr(process) }.to_string_lossy();
    let app = unsafe { CStr::from_ptr(app) }.to_string_lossy();
    bucket.record(&process, &app, bytes, stamp);
}

#[no_mangle]
extern "C" fn dw_totals(bucket: &Bucket) -> Totals {
    bucket.totals
}

type Row = extern "C" fn(*mut c_void, bool, *const u8, usize, Writer);

#[no_mangle]
extern "C" fn dw_rows(bucket: &Bucket, context: *mut c_void, visit: Row) {
    for (name, writer) in &bucket.writers {
        visit(context, false, name.as_ptr(), name.len(), *writer);
    }
    if let Some(apps) = &bucket.apps {
        for (name, writer) in apps {
            visit(context, true, name.as_ptr(), name.len(), *writer);
        }
    }
}

#[no_mangle]
extern "C" fn dw_bucket_merge(target: &mut Bucket, source: &Bucket) {
    target.merge(source);
}

#[no_mangle]
unsafe extern "C" fn dw_bucket_free(bucket: *mut Bucket) {
    if !bucket.is_null() {
        // SAFETY: only called once on a handle returned by dw_difference.
        drop(unsafe { Box::from_raw(bucket) });
    }
}
