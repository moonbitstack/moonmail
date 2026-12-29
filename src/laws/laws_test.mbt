// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "laws: clamp_line_len and budgets" {
  assert_eq(@laws.clamp_line_len(40), 76)
  assert_eq(@laws.clamp_line_len(78), 78)
  assert_eq(@laws.clamp_line_len(1200), 998)
  assert_eq(@laws.remaining_rcpt_budget(3, 100), 97)
  assert_true(@laws.valid_smtp_reply(250))
  assert_eq(@laws.spf_lookup_budget(4), 6)
  assert_eq(@laws.spf_lookup_budget(10), 0)
  assert_true(@laws.valid_arc_instance(1))
  assert_true(@laws.valid_arc_instance(50))
  assert_eq(@laws.next_uid(1), 2)
  assert_eq(@laws.next_uid(41), 42)
  assert_eq(@laws.jmap_batch_budget(5, 16), 11)
}
