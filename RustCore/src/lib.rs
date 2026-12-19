//! Platform-independent monitoring logic. The C interface is declared in DiskWhisper.h.
#![deny(unsafe_op_in_unsafe_fn)]
mod archive;
#[cfg(target_os = "macos")]
mod codec;
mod ffi;
mod history;
mod sample;
mod watch;
