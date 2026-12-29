// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// The pieces of a PLAIN response, which NUL separates.
fn split_nul(data : Bytes) -> Array[Bytes] {
  let parts = []
  let start = Buffer()
  for b in data {
    if b == b'\x00' {
      parts.push(start.to_bytes())
      start.reset()
    } else {
      start.write_byte(b)
    }
  }
  parts.push(start.to_bytes())
  parts
}

///|
/// A name as IMAP writes it when it has to be quoted.
fn as_quoted(name : String) -> String {
  let escaped = name
    .replace_all(old="\\", new="\\\\")
    .replace_all(old="\"", new="\\\"")
  "\"" + escaped + "\""
}
