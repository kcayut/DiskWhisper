//! Platform-independent monitoring logic. The C interface is declared in DiskWhisper.h.
#![deny(unsafe_op_in_unsafe_fn)]
mod ffi;
mod sample;
mod watch;
