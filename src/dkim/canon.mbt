// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// How a header field or the body is flattened before it is hashed (RFC 6376
/// section 3.4). `Simple` keeps the octets; `Relaxed` survives what gateways
/// do to white space and header case.
#derive(Eq, Debug)
pub(all) enum Canon {
  Simple
  Relaxed
}

///|
pub extend Canon with Eq::{equal, not_equal}

///|
pub extend Canon with Debug::{to_repr}

///|
/// One header field as it came: its name and its whole text, folds included,
/// without the CRLF after it.
priv struct Field {
  name : String
  raw : String
}

///|
/// Incremental streaming DKIM body canonicalizer and SHA-256 hasher.
/// Avoids buffering an entire canonicalized body before computing `bh=`.
pub struct BodyHasher {
  canon : Canon
  hasher : @sha2.Hasher
  mut pending_empty : Int32
  mut wrote_any : Bool
}

///|
pub fn BodyHasher::new(canon : Canon) -> BodyHasher {
  { canon, hasher: @sha2.Hasher::new(), pending_empty: 0, wrote_any: false, }
}

///|
/// Feed one body line (without trailing CR/LF).
pub fn BodyHasher::push_line(self : BodyHasher, line : BytesView) -> Unit {
  let normalized = match self.canon {
    Simple => line.to_owned()
    Relaxed => {
      let squeezed = Buffer()
      let mut space = false
      for b in line {
        if b == b' ' || b == b'\t' {
          space = true
        } else {
          if space {
            squeezed.write_byte(b' ')
          }
          space = false
          squeezed.write_byte(b)
        }
      }
      squeezed.to_bytes()
    }
  }
  if normalized.is_empty() {
    self.pending_empty += 1
  } else {
    for _ in 0..<self.pending_empty {
      self.hasher.write(b"\r\n")
      self.wrote_any = true
    }
    self.pending_empty = 0
    self.hasher.write(normalized[:])
    self.hasher.write(b"\r\n")
    self.wrote_any = true
  }
}

///|
/// Feed a complete body byte slice.
pub fn BodyHasher::push_body(self : BodyHasher, body : BytesView) -> Unit {
  let mut at = 0
  while at < body.length() {
    let mut end = at
    while end < body.length() && body[end] != b'\n' {
      end += 1
    }
    let stop = if end > at && body[end - 1] == b'\r' { end - 1 } else { end }
    self.push_line(body[at:stop])
    at = end + 1
  }
}

///|
/// Finalize and return the SHA-256 digest of the canonicalized body.
pub fn BodyHasher::finish(self : BodyHasher) -> Bytes {
  if !self.wrote_any && self.canon is Simple {
    self.hasher.write(b"\r\n")
  }
  self.hasher.finish()
}

///|
/// The header fields and the body.
fn split(message : BytesView) -> (Array[Field], BytesView) {
  let fields = []
  let mut at = 0
  while at < message.length() {
    let mut end = at
    while end < message.length() && message[end] != b'\n' {
      end += 1
    }
    let next = if end < message.length() { end + 1 } else { end }
    let stop = if end > at && message[end - 1] == b'\r' { end - 1 } else { end }
    let line = @utf8.decode_lossy(message[at:stop])
    if line.is_empty() {
      return (fields, message[next:])
    }
    let first = line[0]
    if (first == ' ' || first == '\t') && fields.length() > 0 {
      let last = fields.length() - 1
      fields[last] = {
        name: fields[last].name,
        raw: fields[last].raw + "\r\n" + line,
      }
    } else {
      let name = match line.find(":") {
        Some(i) => line[:i].trim_end().to_owned()
        None => line
      }
      fields.push({ name, raw: line, })
    }
    at = next
  }
  (fields, message[message.length():])
}

///|
/// RFC 6376 section 3.4.1 and 3.4.2.
fn canon_header(name : String, raw : String, canon : Canon) -> String {
  match canon {
    Simple => raw + "\r\n"
    Relaxed => {
      let value = raw[raw.find(":").unwrap_or(raw.length() - 1) + 1:]
      let out = StringBuilder()
      let mut space = false
      for c in value {
        if c == '\r' || c == '\n' {
          continue
        }
        if c == ' ' || c == '\t' {
          space = true
        } else {
          if space && out.to_string().length() > 0 {
            out.write_char(' ')
          }
          space = false
          out.write_char(c)
        }
      }
      name.trim().to_lower().to_owned() + ":" + out.to_string() + "\r\n"
    }
  }
}

///|
/// RFC 6376 section 3.4.3 and 3.4.4, with every line end made CRLF first.
fn canon_body(body : BytesView, canon : Canon) -> Bytes {
  let lines = []
  let mut at = 0
  while at < body.length() {
    let mut end = at
    while end < body.length() && body[end] != b'\n' {
      end += 1
    }
    let stop = if end > at && body[end - 1] == b'\r' { end - 1 } else { end }
    lines.push(body[at:stop])
    at = end + 1
  }
  let out = Buffer()
  let kept = lines.map(line => {
    match canon {
      Simple => line.to_owned()
      Relaxed => {
        let squeezed = Buffer()
        let mut space = false
        for b in line {
          if b == b' ' || b == b'\t' {
            space = true
          } else {
            if space {
              squeezed.write_byte(b' ')
            }
            space = false
            squeezed.write_byte(b)
          }
        }
        squeezed.to_bytes()
      }
    }
  })
  let mut last = kept.length()
  while last > 0 && kept[last - 1].is_empty() {
    last -= 1
  }
  for i in 0..<last {
    out.write_bytesview(kept[i])
    out.write_bytesview(b"\r\n")
  }
  if last == 0 && canon is Simple {
    out.write_bytesview(b"\r\n")
  }
  out.to_bytes()
}

///|
/// The signature field with the value of `b=` taken out, white space and all.
fn without_b(raw : String) -> String {
  let colon = raw.find(":").unwrap_or(0)
  let segments = raw[colon + 1:].split(";").map(s => s.to_owned()).to_array()
  let kept = segments.map(segment => {
    match segment.find("=") {
      Some(eq) if segment[:eq].trim() == "b" => segment[:eq + 1].to_owned()
      _ => segment
    }
  })
  raw[:colon + 1].to_owned() + kept.join(";")
}

///|
/// A tag list (RFC 6376 section 3.2).
fn tag_list(text : String) -> Map[String, String]? {
  let out = Map([])
  for spec in text.split(";") {
    let trimmed = spec.trim(chars=" \t\r\n")
    if trimmed.is_empty() {
      continue
    }
    guard trimmed.find("=") is Some(eq) else { return None }
    let name = trimmed[:eq].trim(chars=" \t\r\n").to_owned()
    if name.is_empty() || out.contains(name) {
      return None
    }
    let value = trimmed[eq + 1:].trim(chars=" \t\r\n")
    let squeezed = if name is ("b" | "bh" | "p") {
      value.iter().filter(c => !c.is_whitespace()).collect()
      |> String::from_array
    } else {
      value.to_owned()
    }
    out[name] = squeezed
  }
  Some(out)
}

///|
fn canon_name(canon : Canon) -> String {
  match canon {
    Simple => "simple"
    Relaxed => "relaxed"
  }
}

///|
fn canon_of(name : String) -> Canon? {
  match name {
    "simple" => Some(Simple)
    "relaxed" => Some(Relaxed)
    _ => None
  }
}

///|
fn number(text : String) -> Int64? {
  if text.is_empty() || text.length() > 18 {
    return None
  }
  let mut n = 0L
  for c in text {
    guard c >= '0' && c <= '9' else { return None }
    n = n * 10 + (c.to_int() - '0'.to_int()).to_int64()
  }
  Some(n)
}

///|
fn tag_safe(value : String) -> Unit raise Refused {
  if value.is_empty() ||
    value.iter().any(c => c == ';' || c == '=' || c.is_whitespace() || c < ' ') {
    raise Malformed(value)
  }
}
