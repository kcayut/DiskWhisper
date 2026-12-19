//! macOS codec for the existing binary-plist + LZFSE archive format.
use std::ffi::c_void;
use std::ptr;

pub const ENCODED: usize = 16 * 1024 * 1024;
const DECODED: usize = 2 * ENCODED;
const LZFSE: u32 = 0x801; // COMPRESSION_LZFSE in the macOS SDK's compression.h

#[link(name = "compression")]
extern "C" {
    fn compression_encode_buffer(
        out: *mut u8,
        capacity: usize,
        input: *const u8,
        len: usize,
        scratch: *mut c_void,
        algorithm: u32,
    ) -> usize;
    fn compression_decode_buffer(
        out: *mut u8,
        capacity: usize,
        input: *const u8,
        len: usize,
        scratch: *mut c_void,
        algorithm: u32,
    ) -> usize;
}

#[derive(Debug, PartialEq)]
#[repr(i32)]
pub enum Error {
    Invalid = 1,
    TooLarge = 2,
}

pub fn transform(input: &[u8], encode: bool) -> Result<Vec<u8>, Error> {
    if input.is_empty() {
        return Err(Error::Invalid);
    }
    let (limit, max) = if encode {
        (DECODED, ENCODED)
    } else {
        (ENCODED, DECODED)
    };
    if input.len() > limit {
        return Err(Error::TooLarge);
    }
    // A full decode buffer may indicate truncated output. Probe one extra byte.
    let cap = max + usize::from(!encode);
    let mut size = if encode {
        input.len() + 4096
    } else {
        input.len() * 4
    };
    size = size.clamp(8192, cap);
    loop {
        let mut output = vec![0u8; size];
        let transform = if encode {
            compression_encode_buffer
        } else {
            compression_decode_buffer
        };
        // SAFETY: distinct live allocations with the exact lengths passed to libcompression.
        let n = unsafe {
            transform(
                output.as_mut_ptr(),
                size,
                input.as_ptr(),
                input.len(),
                ptr::null_mut(),
                LZFSE,
            )
        };
        if n == 0 && !encode {
            return Err(Error::Invalid);
        }
        if n > 0 && (encode || n < size) {
            output.truncate(n);
            return Ok(output);
        }
        if size == cap {
            return Err(Error::TooLarge);
        }
        size = (size * 2).min(cap);
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn expansion_and_corruption() {
        let input = vec![42; 200_000];
        let compressed = transform(&input, true).unwrap();
        assert_eq!(transform(&compressed, false).unwrap(), input);
        assert_eq!(transform(&[1, 2, 3], false), Err(Error::Invalid));
        assert_eq!(transform(&[], true), Err(Error::Invalid));
        assert_eq!(
            transform(&vec![0; ENCODED + 1], false),
            Err(Error::TooLarge)
        );
    }
}
