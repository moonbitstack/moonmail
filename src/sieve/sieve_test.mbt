// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "sieve: fileinto, flag, subaddress, and implicit keep" {
  let msg = @moonmail.Message::new(
    from=@moonmail.Mailbox::new("boss+vip@example.com", name="Boss"),
    to=[@moonmail.Mailbox(@moonmail.Mailbox::new("me@example.org"))],
    subject="Urgent quarterly report",
    text="Please review",
  )
  let script = @sieve.parse(
    "require [\"fileinto\", \"subaddress\", \"imap4flags\"];\n" +
    "if allof (address :detail :is \"from\" \"vip\", header :contains \"subject\" \"urgent\") {\n" +
    "  addflag \"\\\\Flagged\";\n" +
    "  fileinto \"VIP\";\n" +
    "  stop;\n" +
    "}\n",
  )
  let sink = @sieve.CollectSink::new()
  @sieve.eval(
    script,
    @sieve.Context::new(msg, envelope_from="boss+vip@example.com"),
    sink,
  )
  assert_eq(sink.actions.length(), 2)
  assert_eq(sink.actions[0], @sieve.AddFlag(["\\Flagged"]))
  assert_eq(sink.actions[1], @sieve.FileInto("VIP"))

  let empty = @sieve.parse("if size :over 10M { discard; }")
  let keep_sink = @sieve.CollectSink::new()
  @sieve.eval(empty, @sieve.Context::new(msg, size=500), keep_sink)
  assert_eq(keep_sink.actions, [@sieve.Keep])
}
