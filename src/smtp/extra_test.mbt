// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "smtp: REQUIRETLS param and XCLIENT parser" {
  assert_eq(@smtp.requiretls_param(true), " REQUIRETLS")
  assert_eq(@smtp.requiretls_param(false), "")
  let info = @smtp.parse_xclient(
    "NAME=mx.example ADDR=192.0.2.9 PORT=2525 PROTO=ESMTP HELO=client.test LOGIN=[UNAVAILABLE]",
  )
  assert_eq(info.name, Some("mx.example"))
  assert_eq(info.addr, Some("192.0.2.9"))
  assert_eq(info.port, Some(2525))
  assert_eq(info.proto, Some("ESMTP"))
  assert_eq(info.helo, Some("client.test"))
  assert_eq(info.login, None)
}
