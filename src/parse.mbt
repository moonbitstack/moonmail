// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Read a message (RFC 5322, MIME as RFC 2045 and RFC 2046 lay it out): the
/// header unfolded, the body split into parts by its boundary and each leaf's
/// transfer encoding taken off. Line ends may be CRLF or LF.
///
/// What a careful reader tolerates is tolerated: a line in the header that is
/// not a field ends the header there, a missing closing boundary ends the
/// last part at the end, an unknown or broken transfer encoding leaves the
/// octets as they came. `strict` refuses each of these instead.
pub fn Message::parse(
  data : BytesView,
  strict~ : Bool = false,
) -> Message raise Refused {
  read(data, 0, strict, false)
}

///|
fn read(
  data : BytesView,
  base : Int32,
  strict : Bool,
  digest : Bool,
) -> Message raise Refused {
  let (headers, start) = read_headers(data, base, strict)
  let body = read_body(headers, data[start:], base + start, strict, digest)
  { headers, body, }
}

///|
/// The header fields, and where the body starts.
fn read_headers(
  data : BytesView,
  base : Int32,
  strict : Bool,
) -> (Headers, Int32) raise Refused {
  let fields : Array[(String, String)] = []
  let mut at = 0
  // An mbox `From ` line in front of the header is not a field.
  if data.length() >= 5 && data[0:5] == b"From "[:] {
    at = line_end(data, 0)
  }
  while at < data.length() {
    let end = line_end(data, at)
    let line = trim_eol(data[at:end])
    if line.length() == 0 {
      return ({ fields, }, end)
    }
    if (line[0] == b' ' || line[0] == b'\t') && fields.length() > 0 {
      let last = fields.length() - 1
      fields[last] = (fields[last].0, fields[last].1 + @utf8.decode_lossy(line))
      at = end
      continue
    }
    let text = @utf8.decode_lossy(line)
    match text.find(":") {
      Some(colon) if colon > 0 &&
        text[:colon]
        .trim_end()
        .iter()
        .all(c => c.to_int() > 32 && c.to_int() < 127) => {
        let name = text[:colon].trim_end().to_owned()
        let value = text[colon + 1:].trim_start(chars=" \t").to_owned()
        fields.push((name, value))
      }
      _ => {
        if strict {
          raise Header(at=base + at)
        }
        return ({ fields, }, at)
      }
    }
    at = end
  }
  ({ fields, }, data.length())
}

///|
fn read_body(
  headers : Headers,
  data : BytesView,
  base : Int32,
  strict : Bool,
  digest : Bool,
) -> Body raise Refused {
  let kind = type_of(headers, digest)
  match kind.type_() {
    "multipart" => {
      guard kind.param("boundary") is Some(boundary) && !boundary.is_empty() else {
        if strict {
          raise Boundary(at=base)
        }
        return Leaf(data.to_owned())
      }
      guard split(data, boundary, base, strict) is Some(parts) else {
        return Leaf(data.to_owned())
      }
      let digest = kind.subtype() == "digest"
      Multipart(parts.map(p => read(p.0, p.1, strict, digest)))
    }
    "message" if kind.subtype() is ("rfc822" | "global") => {
      let inner = transfer_decode(headers, data, base, strict)
      Embedded(read(inner[:], base, strict, false))
    }
    _ => Leaf(transfer_decode(headers, data, base, strict))
  }
}

///|
/// The parts between the delimiters of `boundary`, each with its offset; the
/// line break before a delimiter belongs to the delimiter (RFC 2046 section
/// 5.1.1). `None` when no delimiter is there at all.
fn split(
  data : BytesView,
  boundary : String,
  base : Int32,
  strict : Bool,
) -> Array[(BytesView, Int32)]? raise Refused {
  let dash = @utf8.encode("--" + boundary)
  let parts = []
  let mut open : Int32? = None
  let mut closed = false
  let mut at = 0
  while at < data.length() {
    let end = line_end(data, at)
    let line = trim_eol(data[at:end])
    if line.length() >= dash.length() && line[:dash.length()] == dash[:] {
      let tail = line[dash.length():]
      let close = tail.length() >= 2 && tail[0] == b'-' && tail[1] == b'-'
      let padding = tail.iter().all(b => b == b' ' || b == b'\t')
      if close || padding {
        if open is Some(start) {
          let stop = before_eol(data, at)
          parts.push(
            (data[start:if stop < start { start } else { stop }], base + start),
          )
        }
        if close {
          closed = true
          break
        }
        open = Some(end)
      }
    }
    at = end
  }
  if open is None {
    if strict {
      raise Boundary(at=base)
    }
    return None
  }
  if !closed {
    if strict {
      raise Boundary(at=base + data.length())
    }
    if open is Some(start) {
      parts.push((data[start:], base + start))
    }
  }
  Some(parts)
}

///|
/// The content of a leaf with its `Content-Transfer-Encoding` taken off.
fn transfer_decode(
  headers : Headers,
  data : BytesView,
  base : Int32,
  strict : Bool,
) -> Bytes raise Refused {
  match encoding_of(headers) {
    Some("base64") =>
      if strict {
        let text = @utf8.decode_lossy(data)
          .iter()
          .filter(c => !c.is_whitespace())
          .collect()
        @base64.decode(String::from_array(text)[:]) catch {
          _ => raise Encoding(at=base)
        }
      } else {
        @base64.decode_lossy(@utf8.decode_lossy(data)[:])
      }
    Some("quoted-printable") =>
      @qp.decode(data, strict~) catch {
        _ => raise Encoding(at=base)
      }
    None | Some("7bit" | "8bit" | "binary") => data.to_owned()
    Some(_) => {
      if strict {
        raise Encoding(at=base)
      }
      data.to_owned()
    }
  }
}

///|
/// The media type, or RFC 2045's default: `text/plain; charset=us-ascii`, or
/// `message/rfc822` inside a digest (RFC 2046 section 5.1.5).
fn type_of(headers : Headers, digest : Bool) -> @moonmime.MediaType {
  match headers.get("Content-Type") {
    Some(value) if value.contains("/") => @moonmime.media_type(value)
    _ =>
      if digest {
        { essence: "message/rfc822", params: [], }
      } else {
        { essence: "text/plain", params: [("charset", "us-ascii")], }
      }
  }
}

///|
fn encoding_of(headers : Headers) -> String? {
  headers
  .get("Content-Transfer-Encoding")
  .map(v => v.trim().to_lower().to_owned())
}
