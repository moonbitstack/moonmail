// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "jmap: StateChange and RFC 8887 WsFrame roundtrip" {
  let sc_json : Json = {
    "@type": "StateChange",
    "changed": { "acct1": { "Email": "s12", "Mailbox": "s3" } },
  }
  let frame = WsFrame::decode(sc_json)
  match frame {
    State(sc) => assert_eq(sc.changed["acct1"]["Email"], "s12")
    _ => fail("expected State frame")
  }
  let encoded = frame.encode()
  assert_eq(WsFrame::decode(encoded), frame)
  let enable = WsFrame::EnablePush(data_types=Some(["Email"]))
  assert_eq(WsFrame::decode(enable.encode()), enable)
  assert_eq(
    WsFrame::decode(WsFrame::DisablePush.encode()),
    WsFrame::DisablePush,
  )
}
