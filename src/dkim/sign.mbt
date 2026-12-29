// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// The signing key: RSA for `rsa-sha256`, Ed25519 for `ed25519-sha256`
/// (RFC 8463).
pub(all) enum Key {
  Rsa(@rsa.PrivateKey)
  Ed25519(@ed25519.PrivateKey)
}

///|
/// Why a message cannot be signed.
#derive(Eq, Debug)
pub(all) suberror Refused {
  /// The message has no `From`, which every signature must cover.
  Missing(String)
  /// A value that would break the signature field.
  Malformed(String)
}

///|
pub extend Refused with Eq::{equal, not_equal}

///|
pub extend Refused with Debug::{to_repr}

///|
/// The fields signed when none are named: RFC 6376 section 5.4.1's list, as
/// Python's dkimpy signs it.
pub let signed : Array[String] = [
  "From", "Sender", "Reply-To", "Subject", "Date", "Message-ID", "To", "Cc", "MIME-Version",
  "Content-Type", "Content-Transfer-Encoding", "Content-ID", "Content-Description",
  "Resent-Date", "Resent-From", "Resent-Sender", "Resent-To", "Resent-Cc", "Resent-Message-ID",
  "In-Reply-To", "References", "List-Id", "List-Help", "List-Unsubscribe", "List-Subscribe",
  "List-Post", "List-Owner", "List-Archive",
]

///|
/// Sign a message and return the `DKIM-Signature` field to put in front of
/// it, without its CRLF.
pub fn sign(
  message : BytesView,
  key : Key,
  domain~ : String,
  selector~ : String,
  headers? : Array[String],
  header_canon~ : Canon = Relaxed,
  body_canon~ : Canon = Simple,
  timestamp? : Int64,
  expire? : Int64,
  length~ : Bool = false,
  identity? : String,
) -> String raise Refused {
  for value in [domain, selector] + identity.map(i => [i]).unwrap_or([]) {
    tag_safe(value)
  }
  let (fields, body) = split(message)
  if !fields.iter().any(f => f.name.to_lower() == "from") {
    raise Missing("From")
  }
  let names = match headers {
    Some(list) => list
    None => {
      let wanted = signed.map(n => n.to_lower())
      fields.filter(f => wanted.contains(f.name.to_lower())).map(f => f.name)
    }
  }
  for name in names {
    tag_safe(name)
  }
  if !names.iter().any(n => n.to_lower() == "from") {
    raise Missing("From")
  }
  let canonical = canon_body(body, body_canon)
  let tags = [
    ("v", "1"),
    (
      "a",
      match key {
        Rsa(_) => "rsa-sha256"
        Ed25519(_) => "ed25519-sha256"
      },
    ),
    ("c", canon_name(header_canon) + "/" + canon_name(body_canon)),
    ("d", domain),
  ]
  if identity is Some(i) {
    tags.push(("i", i))
  }
  tags.push(("s", selector))
  if timestamp is Some(t) {
    tags.push(("t", t.to_string()))
  }
  if expire is Some(x) {
    tags.push(("x", x.to_string()))
  }
  if length {
    tags.push(("l", canonical.length().to_string()))
  }
  tags.push(("h", names.join(":")))
  tags.push(("bh", @base64.encode(@sha2.hash(canonical[:])[:])))
  tags.push(("b", ""))
  let field = "DKIM-Signature: " + tags.map(t => t.0 + "=" + t.1).join("; ")
  field + @base64.encode(signature(key, fields, names, field, header_canon)[:])
}

///|
fn signature(
  key : Key,
  fields : Array[Field],
  names : Array[String],
  field : String,
  canon : Canon,
) -> Bytes {
  let data = signed_data(fields, names, field, canon)
  match key {
    Rsa(k) => k.sign(data[:])
    Ed25519(k) => k.sign(@sha2.hash(data[:])[:])
  }
}

///|
fn signed_data(
  fields : Array[Field],
  names : Array[String],
  signature_field : String,
  canon : Canon,
) -> Bytes {
  let used : Map[String, Int32] = Map([])
  let out = StringBuilder()
  for name in names {
    let key = name.trim().to_lower().to_owned()
    let skip = used.get(key).unwrap_or(0)
    used[key] = skip + 1
    let matching = fields.filter(f => f.name.to_lower() == key)
    let index = matching.length() - 1 - skip
    if index >= 0 {
      out.write_string(
        canon_header(matching[index].name, matching[index].raw, canon),
      )
    }
  }
  let colon = signature_field.find(":").unwrap_or(0)
  let last = canon_header(
    signature_field[:colon].to_owned(),
    signature_field,
    canon,
  )
  out.write_string(last.strip_suffix("\r\n").unwrap_or(last[:]).to_owned())
  @utf8.encode(out.to_string())
}
