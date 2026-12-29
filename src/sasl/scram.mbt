// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// TLS channel binding type for SCRAM-SHA-256-PLUS (RFC 7677 / RFC 9266).
#derive(Eq, Debug)
pub(all) enum ChannelBinding {
  TlsServerEndPoint(Bytes)
  TlsExporter(Bytes)
}

///|
pub extend ChannelBinding with Eq::{equal, not_equal}

///|
pub extend ChannelBinding with Debug::{to_repr}

///|
fn ChannelBinding::name(self : ChannelBinding) -> String {
  match self {
    TlsServerEndPoint(_) => "tls-server-end-point"
    TlsExporter(_) => "tls-exporter"
  }
}

///|
fn ChannelBinding::data(self : ChannelBinding) -> Bytes {
  match self {
    TlsServerEndPoint(b) => b
    TlsExporter(b) => b
  }
}

///|
/// SCRAM-SHA-256 (RFC 7677, over RFC 5802): neither side sends the password,
/// and the server proves it holds the salted key too, which `finish` checks.
struct ScramSha256 {
  first : String
  nonce : String
  password : String
  mut proof : Bytes?
  mut done : Bool
}

///|
pub fn ScramSha256::new(
  username : String,
  password : String,
  nonce~ : String,
) -> ScramSha256 raise Refused {
  if nonce.is_empty() || nonce.iter().any(c => c == ',' || c < '!' || c > '~') {
    raise Malformed("the nonce must be printable ASCII without commas")
  }
  let user = prep(username)
  {
    first: "n=" + saslname(user) + ",r=" + nonce,
    nonce,
    password,
    proof: None,
    done: false,
  }
}

///|
pub extend ScramSha256 with Mechanism::{name, start, step, finish}

///|
pub impl Mechanism for ScramSha256 with fn name(_self) {
  "SCRAM-SHA-256"
}

///|
pub impl Mechanism for ScramSha256 with fn start(self) {
  Some(@utf8.encode("n,," + self.first))
}

///|
pub impl Mechanism for ScramSha256 with fn step(self, challenge) {
  let text = @utf8.decode_lossy(challenge)
  match self.proof {
    None => {
      let (out, expected) = scram_client_final(
        self.first,
        self.nonce,
        self.password,
        text,
        b"n,,",
      )
      self.proof = Some(expected)
      out
    }
    Some(expected) => {
      verify_server_final(text, expected)
      self.done = true
      b""
    }
  }
}

///|
pub impl Mechanism for ScramSha256 with fn finish(self) {
  if !self.done {
    raise Signature
  }
}

///|
/// SCRAM-SHA-256-PLUS (RFC 7677 / RFC 9266) with TLS channel binding
/// (`tls-server-end-point` or TLS 1.3 `tls-exporter`).
struct ScramSha256Plus {
  first : String
  nonce : String
  password : String
  binding : ChannelBinding
  mut proof : Bytes?
  mut done : Bool
}

///|
pub fn ScramSha256Plus::new(
  username : String,
  password : String,
  nonce~ : String,
  binding~ : ChannelBinding,
) -> ScramSha256Plus raise Refused {
  if nonce.is_empty() || nonce.iter().any(c => c == ',' || c < '!' || c > '~') {
    raise Malformed("the nonce must be printable ASCII without commas")
  }
  let user = prep(username)
  {
    first: "n=" + saslname(user) + ",r=" + nonce,
    nonce,
    password,
    binding,
    proof: None,
    done: false,
  }
}

///|
pub extend ScramSha256Plus with Mechanism::{name, start, step, finish}

///|
pub impl Mechanism for ScramSha256Plus with fn name(_self) {
  "SCRAM-SHA-256-PLUS"
}

///|
fn ScramSha256Plus::gs2_header(self : ScramSha256Plus) -> String {
  "p=" + self.binding.name() + ",,"
}

///|
pub impl Mechanism for ScramSha256Plus with fn start(self) {
  Some(@utf8.encode(self.gs2_header() + self.first))
}

///|
pub impl Mechanism for ScramSha256Plus with fn step(self, challenge) {
  let text = @utf8.decode_lossy(challenge)
  match self.proof {
    None => {
      let gs2 = @utf8.encode(self.gs2_header())
      let cb_input = Buffer()
      cb_input.write_bytesview(gs2[:])
      cb_input.write_bytesview(self.binding.data()[:])
      let (out, expected) = scram_client_final(
        self.first,
        self.nonce,
        self.password,
        text,
        cb_input.to_bytes(),
      )
      self.proof = Some(expected)
      out
    }
    Some(expected) => {
      verify_server_final(text, expected)
      self.done = true
      b""
    }
  }
}

///|
pub impl Mechanism for ScramSha256Plus with fn finish(self) {
  if !self.done {
    raise Signature
  }
}

///|
fn scram_client_final(
  first : String,
  client_nonce : String,
  password : String,
  server_first : String,
  cbind : Bytes,
) -> (Bytes, Bytes) raise Refused {
  let fields = attributes(server_first)
  if fields.get('m') is Some(_) {
    raise Malformed("server-first-message asks for an extension")
  }
  guard fields.get('r') is Some(nonce) &&
    nonce.length() > client_nonce.length() &&
    nonce.has_prefix(client_nonce) else {
    raise Malformed("the server's nonce does not extend the client's")
  }
  guard fields.get('s') is Some(salt64) else { raise Malformed("no salt") }
  let salt = @base64.decode(salt64[:]) catch {
    _ => raise Malformed("s= is not base64")
  }
  guard fields.get('i') is Some(count) else {
    raise Malformed("no iteration count")
  }
  let rounds = @string.parse_int(count) catch {
    _ => raise Malformed("i= is not a number")
  }
  if rounds < 1 {
    raise Malformed("i= must be positive")
  }
  let salted = @pbkdf2.key(
    @utf8.encode(prep(password))[:],
    salt[:],
    sha256,
    rounds~,
    len=32,
  )
  let client_key = @hmac.mac(salted[:], b"Client Key", sha256)
  let stored_key = @sha2.hash(client_key[:])
  let without_proof = "c=" + @base64.encode(cbind[:]) + ",r=" + nonce
  let auth = @utf8.encode(first + "," + server_first + "," + without_proof)
  let signature = @hmac.mac(stored_key[:], auth[:], sha256)
  let proof = Bytes::makei(client_key.length(), i => {
    client_key[i] ^ signature[i]
  })
  let server_key = @hmac.mac(salted[:], b"Server Key", sha256)
  let expected = @hmac.mac(server_key[:], auth[:], sha256)
  (@utf8.encode(without_proof + ",p=" + @base64.encode(proof[:])), expected)
}

///|
fn verify_server_final(text : String, expected : Bytes) -> Unit raise Refused {
  let fields = attributes(text)
  if fields.get('e') is Some(message) {
    raise Server(message)
  }
  guard fields.get('v') is Some(v) else {
    raise Malformed("server-final-message carries no v=")
  }
  let got = @base64.decode(v[:]) catch {
    _ => raise Malformed("v= is not base64")
  }
  if got != expected {
    raise Signature
  }
}

///|
/// A SCRAM message's `a=value` attributes by their letter.
fn attributes(text : String) -> Map[Char, String] {
  let out : Map[Char, String] = Map([])
  for part in text.split(",") {
    if part.length() >= 2 && part[1] == '=' {
      out[part[0].unsafe_to_char()] = part[2:].to_owned()
    }
  }
  out
}
