///|
test "moonmail formal laws" {
  assert_eq(@laws.clamp_line_len(20), 76)
  assert_eq(@laws.clamp_line_len(2048), 998)
  assert_eq(@laws.clamp_line_len(78), 78)
  assert_eq(@laws.remaining_rcpt_budget(3, 100), 97)
  assert_true(@laws.valid_smtp_reply(250))
}
