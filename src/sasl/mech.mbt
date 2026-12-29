// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Why an authentication cannot go on.
#derive(Eq, Debug)
pub(all) suberror Refused {
  /// The character for which SASLprep refuses a string: one it prohibits, one
  /// unassigned in Unicode 3.2, or the one that breaks its bidi rule.
  Prep(Char)
  /// A server message, or a value given to a mechanism, that does not parse.
  Malformed(String)
  /// The server's own refusal: SCRAM's `e=`, OAUTHBEARER's error status.
  Server(String)
  /// The server could not prove it knows the password: SCRAM's `v=` was wrong
  /// or never came.
  Signature
}

///|
pub extend Refused with Eq::{equal, not_equal}

///|
pub extend Refused with Debug::{to_repr}

///|
/// One SASL mechanism on the client side (RFC 4422). Challenges and responses
/// are raw octets; the protocol around it does the base64.
pub(open) trait Mechanism {
  fn name(Self) -> String
  fn start(Self) -> Bytes?
  fn step(Self, BytesView) -> Bytes raise Refused
  fn finish(Self) -> Unit raise Refused = _
}

///|
impl Mechanism with fn finish(_self) {
  ()
}

///|
/// PLAIN (RFC 4616): the identity and the password in one message, so only
/// over TLS.
struct Plain {
  authzid : String
  username : String
  password : String
}

///|
pub fn Plain::new(
  username : String,
  password : String,
  authzid? : String,
) -> Plain {
  { authzid: authzid.unwrap_or(""), username, password, }
}

///|
fn Plain::message(self : Plain) -> Bytes {
  let out = Buffer()
  out.write_bytesview(@utf8.encode(self.authzid))
  out.write_byte(0)
  out.write_bytesview(@utf8.encode(self.username))
  out.write_byte(0)
  out.write_bytesview(@utf8.encode(self.password))
  out.to_bytes()
}

///|
pub extend Plain with Mechanism::{name, start, step, finish}

///|
pub impl Mechanism for Plain with fn name(_self) {
  "PLAIN"
}

///|
pub impl Mechanism for Plain with fn start(self) {
  Some(self.message())
}

///|
pub impl Mechanism for Plain with fn step(self, _challenge) {
  self.message()
}

///|
/// LOGIN: not a standard, but offered almost everywhere. The user name answers
/// the first prompt, the password the second.
struct Login {
  username : String
  password : String
  mut asked : Int32
}

///|
pub fn Login::new(username : String, password : String) -> Login {
  { username, password, asked: 0, }
}

///|
pub extend Login with Mechanism::{name, start, step, finish}

///|
pub impl Mechanism for Login with fn name(_self) {
  "LOGIN"
}

///|
pub impl Mechanism for Login with fn start(_self) {
  None
}

///|
pub impl Mechanism for Login with fn step(self, _challenge) {
  self.asked += 1
  if self.asked == 1 {
    @utf8.encode(self.username)
  } else {
    @utf8.encode(self.password)
  }
}

///|
/// CRAM-MD5 (RFC 2195): the user name and an HMAC-MD5 of the server's challenge
/// keyed with the password. Kept for servers that offer nothing better.
struct CramMd5 {
  username : String
  password : String
}

///|
pub fn CramMd5::new(username : String, password : String) -> CramMd5 {
  { username, password, }
}

///|
pub extend CramMd5 with Mechanism::{name, start, step, finish}

///|
pub impl Mechanism for CramMd5 with fn name(_self) {
  "CRAM-MD5"
}

///|
pub impl Mechanism for CramMd5 with fn start(_self) {
  None
}

///|
pub impl Mechanism for CramMd5 with fn step(self, challenge) {
  let digest = @hmac.mac(@utf8.encode(self.password)[:], challenge, md5)
  @utf8.encode(self.username + " " + hex(digest[:]))
}

///|
/// A user name as SCRAM and OAUTHBEARER carry it: `=` and `,` escaped.
fn saslname(name : String) -> String {
  name.replace_all(old="=", new="=3D").replace_all(old=",", new="=2C")
}

///|
/// Answer a challenge as SMTP, IMAP and POP3 carry it, base64 on a line, with
/// the mechanism's next response, base64 again.
pub fn respond(
  mechanism : &Mechanism,
  challenge : StringView,
) -> String raise Refused {
  let data = @base64.decode(challenge.trim()) catch {
    _ => raise Malformed("the challenge is not base64")
  }
  @base64.encode(mechanism.step(data[:])[:])
}

///|
fn md5() -> &@spec.Hash {
  @md5.Hasher::new()
}

///|
fn sha256() -> &@spec.Hash {
  @sha2.Hasher::new()
}

///|
fn hex(data : BytesView) -> String {
  let digits = "0123456789abcdef"
  let out = StringBuilder()
  for b in data {
    out.write_char(digits[b.to_int() / 16].unsafe_to_char())
    out.write_char(digits[b.to_int() % 16].unsafe_to_char())
  }
  out.to_string()
}
