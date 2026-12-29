// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "dkim: BodyHasher matches canonicalized SHA-256 across Simple and Relaxed" {
  let body = b"hello   world\t\r\nsecond line\r\n\r\n\r\n"
  let h1 = @dkim.BodyHasher::new(Simple)
  h1.push_body(body[:])
  let h2 = @dkim.BodyHasher::new(Simple)
  h2.push_line(b"hello   world\t")
  h2.push_line(b"second line")
  h2.push_line(b"")
  assert_eq(h1.finish(), h2.finish())
  let r1 = @dkim.BodyHasher::new(Relaxed)
  r1.push_body(body[:])
  let r2 = @dkim.BodyHasher::new(Relaxed)
  r2.push_line(b"hello world")
  r2.push_line(b"second line")
  assert_eq(r1.finish(), r2.finish())
  let e1 = @dkim.BodyHasher::new(Simple)
  assert_eq(e1.finish().length(), 32)
}
