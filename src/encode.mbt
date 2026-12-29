// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// The message as it goes on the wire: CRLF line ends, header fields folded
/// at 78 columns. Each leaf is written in its `Content-Transfer-Encoding`; a
/// leaf whose encoding cannot carry it (8-bit octets or lines past 998 in
/// `7bit`) is written in quoted-printable if it is text and base64 otherwise,
/// with the field changed to say so, and a multipart body without a boundary
/// gets one. `utf8` writes non-ASCII header text as UTF-8 (RFC 6532);
/// otherwise it goes out as encoded words.
///
/// Reading what this writes gives the same tree back, and writing that again
/// gives the same octets.
pub fn Message::encode(self : Message, utf8~ : Bool = false) -> Bytes {
  let out = Buffer()
  write(self, out, utf8)
  out.to_bytes()
}

///|
fn write(message : Message, out : Buffer, utf8 : Bool) -> Unit {
  let overrides : Array[(String, String)] = []
  let body = Buffer()
  match message.body {
    Leaf(data) => {
      let text = message.content_type().type_() == "text"
      match encoding_of(message.headers) {
        Some("base64") => body.write_bytesview(base64_lines(data))
        Some("quoted-printable") => body.write_bytesview(@qp.encode(data[:]))
        Some("binary") => body.write_bytesview(data)
        declared =>
          if fits(data, declared is Some("8bit")) {
            body.write_bytesview(crlf(data))
          } else if text {
            overrides.push(("Content-Transfer-Encoding", "quoted-printable"))
            body.write_bytesview(@qp.encode(data[:]))
          } else {
            overrides.push(("Content-Transfer-Encoding", "base64"))
            body.write_bytesview(base64_lines(data))
          }
      }
    }
    Multipart(parts) => {
      let encoded = parts.map(p => p.encode(utf8~))
      let kind = message.content_type()
      let boundary = match kind.param("boundary") {
        Some(b) if kind.type_() == "multipart" && !b.is_empty() => b
        _ => {
          let fresh = boundary_of(encoded)
          let essence = if kind.type_() == "multipart" {
            kind.essence
          } else {
            "multipart/mixed"
          }
          overrides.push(
            ("Content-Type", essence + "; boundary=\"" + fresh + "\""),
          )
          fresh
        }
      }
      for part in encoded {
        body.write_bytesview(@utf8.encode("--" + boundary + "\r\n"))
        body.write_bytesview(part)
        body.write_bytesview(b"\r\n")
      }
      body.write_bytesview(@utf8.encode("--" + boundary + "--\r\n"))
    }
    Embedded(inner) => body.write_bytesview(inner.encode(utf8~))
  }
  let written = []
  for field in message.headers.iter() {
    let (name, value) = field
    let value = match overrides.search_by(o => same(o.0, name)) {
      Some(i) => {
        written.push(i)
        overrides[i].1
      }
      None => value
    }
    out.write_bytesview(
      @utf8.encode(fold(name, header_text(name, value, utf8))),
    )
  }
  for i, field in overrides {
    if !written.contains(i) {
      out.write_bytesview(@utf8.encode(fold(field.0, field.1)))
    }
  }
  out.write_bytesview(b"\r\n")
  out.write_bytesview(body.to_bytes())
}

///|
/// A field value as it goes out: unchanged when ASCII or under `utf8`;
/// otherwise address fields are written with encoded display names and the
/// rest as encoded words.
fn header_text(name : String, value : String, utf8 : Bool) -> String {
  if utf8 || value.iter().all(c => c.to_int() < 0x80) {
    return value
  }
  let lower = name.to_lower()
  let address_field = lower
    is ("from" | "to" | "cc" | "bcc" | "reply-to" | "sender") ||
    lower.has_prefix("resent-")
  if address_field {
    let list = parse_addresses(value) catch { _ => [] }
    if !list.is_empty() {
      return encode_addresses(list[:])
    }
  }
  @moonmime.encode_words(value, column=name.length() + 2) catch {
    _ => value
  }
}

///|
/// RFC 5321 section 4.5.3.1.6: no line of a message passes 998 octets.
let hard_line = 998

///|
/// Whether a leaf can go out as it is: ASCII unless 8-bit is declared, and no
/// line past 998 octets.
fn fits(data : Bytes, eight : Bool) -> Bool {
  let mut run = 0
  for b in data {
    if b == b'\n' || b == b'\r' {
      run = 0
    } else {
      run += 1
      if run > hard_line || (!eight && b >= 0x80) || b == 0 {
        return false
      }
    }
  }
  true
}

///|
/// Every line end made CRLF, whatever it was.
fn crlf(data : Bytes) -> Bytes {
  let out = Buffer(capacity=data.length() + 16)
  let mut i = 0
  while i < data.length() {
    let b = data[i]
    if b == b'\r' {
      out.write_bytesview(b"\r\n")
      if i + 1 < data.length() && data[i + 1] == b'\n' {
        i += 1
      }
    } else if b == b'\n' {
      out.write_bytesview(b"\r\n")
    } else {
      out.write_byte(b)
    }
    i += 1
  }
  out.to_bytes()
}

///|
/// RFC 2045 section 6.8: base64 lines of at most 76 characters.
fn base64_lines(data : Bytes) -> Bytes {
  let text = @base64.encode(data[:])
  let out = StringBuilder()
  let mut at = 0
  while at < text.length() {
    let stop = if at + 76 < text.length() { at + 76 } else { text.length() }
    out.write_string(text[at:stop].to_owned())
    out.write_string("\r\n")
    at = stop
  }
  @utf8.encode(out.to_string())
}

///|
/// A boundary drawn from the parts' own octets, so writing the same parts
/// again gives the same boundary, and none of them can contain it by chance.
fn boundary_of(parts : Array[Bytes]) -> String {
  let hasher = @sha2.Hasher::new()
  for part in parts {
    hasher.write(part[:])
  }
  let digest = hasher.finish()
  let digits = "0123456789abcdef"
  let out = StringBuilder()
  out.write_string("=_")
  for b in digest[:12] {
    out.write_char(digits[b.to_int() / 16].unsafe_to_char())
    out.write_char(digits[b.to_int() % 16].unsafe_to_char())
  }
  out.to_string()
}

///|
fn line_end(data : BytesView, at : Int32) -> Int32 {
  let mut i = at
  while i < data.length() && data[i] != b'\n' {
    i += 1
  }
  if i < data.length() {
    i + 1
  } else {
    i
  }
}

///|
/// Where the line break that ends before `at` starts.
fn before_eol(data : BytesView, at : Int32) -> Int32 {
  let mut stop = at
  if stop > 0 && data[stop - 1] == b'\n' {
    stop -= 1
  }
  if stop > 0 && data[stop - 1] == b'\r' {
    stop -= 1
  }
  stop
}

///|
fn trim_eol(line : BytesView) -> BytesView {
  line[:before_eol(line, line.length())]
}
