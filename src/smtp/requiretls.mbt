// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Return whether the server advertised RFC 8689 `REQUIRETLS`.
pub fn Client::supports_requiretls(self : Client) -> Bool {
  self.has("REQUIRETLS")
}

///|
/// Format an RFC 8689 `REQUIRETLS` MAIL FROM parameter when requested.
pub fn requiretls_param(enabled : Bool) -> String {
  if enabled {
    " REQUIRETLS"
  } else {
    ""
  }
}
