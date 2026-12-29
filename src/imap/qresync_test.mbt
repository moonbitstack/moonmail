// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "imap: QRESYNC params, VANISHED, and QUOTA parsing" {
  let p = @imap.QresyncParams::new(42U, 100UL, known_uids="1:10")
  assert_eq(p.format(), "(QRESYNC (42 100 1:10))")
  assert_eq(
    @imap.parse_vanished("* VANISHED (EARLIER) 1,3:5"),
    Some((true, "1,3:5")),
  )
  assert_eq(@imap.parse_vanished("* VANISHED 7:9"), Some((false, "7:9")))
  let q = @imap.parse_quota("* QUOTA \"\" (STORAGE 10 512)").unwrap()
  assert_eq(q.length(), 1)
  assert_eq(q[0].name, "STORAGE")
  assert_eq(q[0].usage, 10L)
  assert_eq(q[0].limit, 512L)
}
