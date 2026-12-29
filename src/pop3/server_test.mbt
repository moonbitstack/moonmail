// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "pop3: symmetric Server handles CAPA, dot-stuffing, and QUIT" {
  let srv = @pop3.Server::new(banner="ready")
  assert_eq(srv.state(), @pop3.Authorization)
  let greeting = @utf8.decode_lossy(srv.next_write().unwrap()[:])
  assert_true(greeting.has_prefix("+OK ready\r\n"))
  srv.feed(b"CAPA\r\nUSER alice\r\nQUIT\r\n")
  let out = @utf8.decode_lossy(srv.next_write().unwrap()[:])
  assert_true(out.contains("PIPELINING"))
  assert_true(out.contains("+OK bye"))
  assert_true(srv.closed())
  assert_eq(srv.next(), Some(@pop3.User("alice")))
  assert_eq(srv.next(), Some(@pop3.Quit))
  assert_eq(srv.next(), None)
  srv.write_multiline([".leading-dot", "plain"])
  let multi = @utf8.decode_lossy(srv.next_write().unwrap()[:])
  assert_true(multi.contains("..leading-dot\r\n"))
}
