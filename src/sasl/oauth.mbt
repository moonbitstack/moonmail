// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// XOAUTH2: Google's and Microsoft's bearer-token mechanism, before OAUTHBEARER
/// was standardised. A failure arrives as a JSON challenge, answered with an
/// empty response so the server can finish.
struct XOAuth2 {
  username : String
  token : String
  mut error : String?
}

///|
pub fn XOAuth2::new(username : String, token : String) -> XOAuth2 {
  { username, token, error: None, }
}

///|
/// The JSON the server sent with a failure, if it sent one.
pub fn XOAuth2::error(self : XOAuth2) -> String? {
  self.error
}

///|
pub extend XOAuth2 with Mechanism::{name, start, step, finish}

///|
pub impl Mechanism for XOAuth2 with fn name(_self) {
  "XOAUTH2"
}

///|
pub impl Mechanism for XOAuth2 with fn start(self) {
  Some(
    @utf8.encode(
      "user=" + self.username + "\u{1}auth=Bearer " + self.token + "\u{1}\u{1}",
    ),
  )
}

///|
pub impl Mechanism for XOAuth2 with fn step(self, challenge) {
  self.error = Some(@utf8.decode_lossy(challenge))
  b""
}

///|
/// OAUTHBEARER (RFC 7628): an OAuth 2.0 bearer token with the host and port it
/// is meant for. A failure arrives as a JSON challenge; the answer is the single
/// octet `0x01` the RFC prescribes, after which the server ends the exchange.
struct OAuthBearer {
  username : String?
  token : String
  host : String?
  port : Int32?
  mut error : String?
}

///|
pub fn OAuthBearer::new(
  token : String,
  username? : String,
  host? : String,
  port? : Int32,
) -> OAuthBearer {
  { username, token, host, port, error: None, }
}

///|
/// The JSON the server sent with a failure, if it sent one.
pub fn OAuthBearer::error(self : OAuthBearer) -> String? {
  self.error
}

///|
pub extend OAuthBearer with Mechanism::{name, start, step, finish}

///|
pub impl Mechanism for OAuthBearer with fn name(_self) {
  "OAUTHBEARER"
}

///|
pub impl Mechanism for OAuthBearer with fn start(self) {
  let out = StringBuilder()
  out.write_string("n,")
  if self.username is Some(user) {
    out.write_string("a=" + saslname(user))
  }
  out.write_string(",")
  if self.host is Some(host) {
    out.write_string("\u{1}host=" + host)
  }
  if self.port is Some(port) {
    out.write_string("\u{1}port=" + port.to_string())
  }
  out.write_string("\u{1}auth=Bearer " + self.token + "\u{1}\u{1}")
  Some(@utf8.encode(out.to_string()))
}

///|
pub impl Mechanism for OAuthBearer with fn step(self, challenge) {
  self.error = Some(@utf8.decode_lossy(challenge))
  b"\x01"
}
