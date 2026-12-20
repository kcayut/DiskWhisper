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
        // SAFETY: only called once on a handle returned by dw_difference or dw_bucket_new.
        drop(unsafe { Box::from_raw(bucket) });
    }
}

use crate::history::History;

#[no_mangle]
extern "C" fn dw_bucket_new(totals: Totals) -> *mut Bucket {
    Box::into_raw(Box::new(Bucket {
        totals,
        ..Default::default()
    }))
}

#[no_mangle]
unsafe extern "C" fn dw_bucket_put(
    bucket: &mut Bucket,
    grouped: bool,
    name: *const u8,
    len: usize,
    writer: Writer,
) {
    // SAFETY: The Swift adapter borrows the entire UTF-8 buffer until return.
    let bytes = if len == 0 {
        &[]
    } else {
        unsafe { slice::from_raw_parts(name, len) }
    };
    let rows = if grouped {
        bucket.apps.get_or_insert_with(Default::default)
    } else {
        &mut bucket.writers
    };
    rows.insert(String::from_utf8_lossy(bytes).into_owned(), writer);
}

#[no_mangle]
extern "C" fn dw_history_new(balanced: bool, now: i64) -> *mut History {
    Box::into_raw(Box::new(History::new(balanced, now)))
}

#[no_mangle]
unsafe extern "C" fn dw_history_free(history: *mut History) {
    if !history.is_null() {
        // SAFETY: the sole Swift owner drops the handle once in deinit.
        drop(unsafe { Box::from_raw(history) });
    }
}

#[no_mangle]
extern "C" fn dw_history_configure(history: &mut History, balanced: bool, now: i64) {
    history.configure(balanced, now);
}

#[no_mangle]
extern "C" fn dw_history_add(history: &mut History, bucket: &Bucket, now: i64) -> bool {
    history.add(bucket, now)
}

#[no_mangle]
extern "C" fn dw_history_saved(history: &mut History, now: i64, include_memory: bool) {
    history.saved(now, include_memory);
}

#[no_mangle]
extern "C" fn dw_history_buffer_bytes(history: &History) -> usize {
    history.buffer_bytes
}

#[no_mangle]
extern "C" fn dw_history_pending(history: &History) -> bool {
    history.has_pending()
}

#[no_mangle]
extern "C" fn dw_history_truncated(history: &History) -> bool {
    history.truncated
}

type Visit = extern "C" fn(*mut c_void, i64, &Bucket);

#[no_mangle]
extern "C" fn dw_history_live(history: &History, now: i64, ctx: *mut c_void, visit: Visit) {
    history.live(now, |k, b| visit(ctx, k, b));
}

#[no_mangle]
extern "C" fn dw_history_batch(
    history: &History,
    now: i64,
    memory: bool,
    from: i64,
    until: i64,
    ctx: *mut c_void,
    visit: Visit,
) {
    history.batch(now, memory, from, until, |k, b| visit(ctx, k, b));
}

use crate::archive::Report;

#[no_mangle]
extern "C" fn dw_report_buffered(
    report: &mut Report,
    history: &History,
    now: i64,
    from: i64,
    step: i64,
) {
    if step > 0 {
        history.batch(now, true, from, now.saturating_add(1), |time, bucket| {
            report.add(time / step * step, bucket);
        });
    }
}

#[no_mangle]
extern "C" fn dw_report_new() -> *mut Report {
    Box::into_raw(Box::default())
}

#[no_mangle]
unsafe extern "C" fn dw_report_free(report: *mut Report) {
    if !report.is_null() {
        // SAFETY: paired with dw_report_new once by the Swift owner.
        drop(unsafe { Box::from_raw(report) });
    }
}

#[no_mangle]
extern "C" fn dw_report_add(report: &mut Report, key: i64, sample: &Bucket) {
    report.add(key, sample);
}

#[no_mangle]
extern "C" fn dw_report_append(report: &mut Report, file: &Report) -> bool {
    report.append(file)
}

#[no_mangle]
extern "C" fn dw_report_total(report: &Report) -> *const Bucket {
    &report.total
}

#[no_mangle]
extern "C" fn dw_report_bins(report: &Report, ctx: *mut c_void, visit: Visit) {
    for (&key, value) in &report.bins {
        visit(ctx, key, value);
    }
}

#[cfg(target_os = "macos")]
#[no_mangle]
unsafe extern "C" fn dw_lzfse(
    input: *const u8,
    len: usize,
    encode: bool,
    ctx: *mut c_void,
    accept: extern "C" fn(*mut c_void, *const u8, usize),
) -> i32 {
    if input.is_null() || len == 0 {
        return crate::codec::Error::Invalid as i32;
    }
    // SAFETY: the host borrows a Data buffer for this synchronous transform.
    match crate::codec::transform(unsafe { slice::from_raw_parts(input, len) }, encode) {
        Ok(data) => {
            accept(ctx, data.as_ptr(), data.len());
            0
        }
        Err(e) => e as i32,
    }
}
