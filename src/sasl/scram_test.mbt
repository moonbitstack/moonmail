// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "sasl: SCRAM-SHA-256-PLUS embeds tls-server-end-point channel binding" {
  let mech = @sasl.ScramSha256Plus::new(
    "user",
    "pencil",
    nonce="fyko+d2lbbFgONRv9qkxdawL",
    binding=@sasl.TlsServerEndPoint(b"\x01\x02\x03\x04"),
  )
  assert_eq(@sasl.Mechanism::name(mech), "SCRAM-SHA-256-PLUS")
  let first = @utf8.decode_lossy(@sasl.Mechanism::start(mech).unwrap()[:])
  assert_true(first.has_prefix("p=tls-server-end-point,,n=user,r="))
  let resp = @utf8.decode_lossy(
    @sasl.Mechanism::step(
      mech, b"r=fyko+d2lbbFgONRv9qkxdawL3rfcNHYJY1ZVvWVs7j,s=QSXCR+Q6sek8bf92,i=4096",
    )[:],
  )
  assert_true(resp.has_prefix("c="))
  assert_true(resp.contains(",p="))
}
