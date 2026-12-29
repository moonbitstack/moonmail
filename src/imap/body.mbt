// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// `BODY[HEADER.FIELDS (...)]`: the named headers, in the order they appear,
/// with the blank line that closes them.
fn header_fields(body : Bytes, section : String) -> Bytes {
  let wanted = []
  let lower = section.to_upper()
  if lower.find("(") is Some(at) {
    let inner = section[at + 1:]
    let inner = match inner.find(")") {
      Some(end) => inner[:end].to_owned()
      None => inner.to_owned()
    }
    for word in inner.split(" ") {
      if word != "" {
        wanted.push(word.to_upper())
      }
    }
  }
  let head = @utf8.decode_lossy(header_of(body)[:])
  let out = Buffer()
  for line in head.split("\n") {
    let clean = line.trim_end(chars="\r")
    if clean == "" {
      continue
    }
    let field = match clean.find(":") {
      Some(at) => clean[:at].to_owned()
      None => clean.to_owned()
    }
    if wanted.contains(field.to_upper()) {
      out.write_bytesview(@utf8.encode(clean + "\r\n"))
    }
  }
  out.write_bytesview(b"\r\n")
  out.to_bytes()
}

///|
/// The envelope of a message, built from its headers (RFC 3501 section 7.4.2).
fn envelope(body : Bytes) -> String {
  let head = @utf8.decode_lossy(header_of(body)[:])
  let from = addresses(field(head, "From"))
  let sender = addresses(field(head, "Sender"))
  let reply = addresses(field(head, "Reply-To"))
  let to = addresses(field(head, "To"))
  let cc = addresses(field(head, "Cc"))
  let bcc = addresses(field(head, "Bcc"))
  "(" +
  nstring(field(head, "Date")) +
  " " +
  nstring(field(head, "Subject")) +
  " " +
  from +
  " " +
  sender +
  " " +
  reply +
  " " +
  to +
  " " +
  cc +
  " " +
  bcc +
  " " +
  nstring(field(head, "In-Reply-To")) +
  " " +
  nstring(field(head, "Message-ID")) +
  ")"
}

///|
/// A header value, its folded lines joined back into one.
fn field(head : String, name : String) -> String? {
  let wanted = name.to_upper()
  let joined = StringBuilder()
  let mut collecting = false
  for line in head.split("\n") {
    let clean = line.trim_end(chars="\r")
    if clean == "" {
      continue
    }
    if collecting && (clean.has_prefix(" ") || clean.has_prefix("\t")) {
      joined.write_string(" " + clean.trim(chars=" \t").to_owned())
      continue
    }
    collecting = false
    if clean.find(":") is Some(at) {
      if clean[:at].to_owned().to_upper() == wanted {
        collecting = true
        joined.write_string(clean[at + 1:].trim(chars=" ").to_owned())
      }
    }
  }
  let text = joined.to_string()
  if text == "" {
    None
  } else {
    Some(text)
  }
}

///|
/// An address list as the envelope wants it: a parenthesised list of
/// `(name route mailbox host)`, or NIL when there is none.
fn addresses(value : String?) -> String {
  guard value is Some(text) && text.trim(chars=" ") != "" else { return "NIL" }
  let parts = []
  for piece in text.split(",").to_array() {
    let address = piece.trim(chars=" ").to_owned()
    if address == "" {
      continue
    }
    let mut display : String? = None
    let mut rest = address
    if address.find("<") is Some(bracket) {
      display = Some(address[:bracket].to_owned().trim(chars=" \"").to_owned())
      rest = match address.find(">") {
        Some(close) => address[bracket + 1:close].to_owned()
        None => address[bracket + 1:].to_owned()
      }
    }
    let at = rest.find("@")
    let mailbox = match at {
      Some(at) => rest[:at].to_owned()
      None => rest
    }
    let host = match at {
      Some(at) => rest[at + 1:].to_owned()
      None => ""
    }
    parts.push(
      "(" +
      nstring(display) +
      " NIL " +
      nstring(Some(mailbox)) +
      " " +
      nstring(Some(host)) +
      ")",
    )
  }
  if parts.length() == 0 {
    "NIL"
  } else {
    "(" + parts.join(" ") + ")"
  }
}

///|
/// A string as IMAP writes one, or NIL.
fn nstring(text : String?) -> String {
  match text {
    Some(value) => as_quoted(value)
    None => "NIL"
  }
}

///|
/// The structure of a single-part message, which is what this server serves.
fn structure(body : Bytes) -> String {
  let head = @utf8.decode_lossy(header_of(body)[:])
  let kind = field(head, "Content-Type").unwrap_or("text/plain")
  let (main, rest) = match kind.find(";") {
    Some(at) => (kind[:at].to_owned(), kind[at + 1:].to_owned())
    None => (kind, "")
  }
  let (top, sub) = match main.find("/") {
    Some(at) => (main[:at].to_owned(), main[at + 1:].to_owned())
    None => (main, "plain")
  }
  let mut params = ""
  for piece in rest.split(";") {
    let pair = piece.trim(chars=" ").to_owned()
    if pair.find("=") is Some(at) {
      let key = pair[:at].to_owned().trim(chars=" ").to_owned().to_lower()
      let value = pair[at + 1:].to_owned().trim(chars=" \"").to_owned()
      if key == "charset" {
        params = "(\"charset\" " + as_quoted(value) + ")"
      }
    }
  }
  if params == "" {
    params = "NIL"
  }
  let text = text_of(body)
  let lines = if text.length() == 0 {
    0
  } else {
    @utf8.decode_lossy(text[:]).split("\n").count()
  }
  "(" +
  as_quoted(top.to_lower()) +
  " " +
  as_quoted(sub.to_lower()) +
  " " +
  params +
  " NIL NIL " +
  as_quoted(
    field(head, "Content-Transfer-Encoding").unwrap_or("7bit").to_lower(),
  ) +
  " " +
  text.length().to_string() +
  " " +
  lines.to_string() +
  ")"
}
