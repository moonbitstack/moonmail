// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
fn number(text : StringView) -> Int64 raise Refused {
  if text.is_empty() || text.length() > 18 {
    raise Malformed("not a number: " + text.to_owned())
  }
  let mut n = 0L
  for c in text {
    guard c >= '0' && c <= '9' else {
      raise Malformed("not a number: " + text.to_owned())
    }
    n = n * 10 + (c.to_int() - '0'.to_int()).to_int64()
  }
  n
}

///|
/// A command argument: something, and no line break to smuggle a second
/// command in.
fn argument(text : String) -> Unit raise Refused {
  if text.is_empty() || text.iter().any(c => c < ' ' || c == '\u{7F}') {
    raise Malformed("not a command argument")
  }
}

///|
fn hex(data : BytesView) -> String {
  let digits = "0123456789abcdef"
  let out = StringBuilder()
  for b in data {
    out.write_char(digits[b.to_int() / 16].unsafe_to_char())
    out.write_char(digits[b.to_int() % 16].unsafe_to_char())
  }
  out.to_string()
}
