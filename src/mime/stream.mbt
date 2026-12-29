// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Events emitted by the pull-based streaming `MimeReader`.
#derive(Eq, Debug)
pub(all) enum MimeEvent {
  PartStart(@moonmail.Headers)
  PartChunk(BytesView)
  PartEnd
}

///|
pub extend MimeEvent with Eq::{equal, not_equal}

///|
pub extend MimeEvent with Debug::{to_repr}

///|
/// Zero-copy pull-based streaming MIME reader that enforces configured
/// `@moonmail.Limits` (total bytes, nesting depth, part count, header size)
/// while scanning without buffering whole attachment payloads.
pub struct MimeReader {
  limits : @moonmail.Limits
  mut total_bytes : Int32
  mut part_count : Int32
  mut max_depth_seen : Int32
}

///|
pub fn MimeReader::new(
  limits~ : @moonmail.Limits = @moonmail.limits,
) -> MimeReader {
  { limits, total_bytes: 0, part_count: 0, max_depth_seen: 0, }
}

///|
pub fn MimeReader::bytes_read(self : MimeReader) -> Int32 {
  self.total_bytes
}

///|
pub fn MimeReader::parts_seen(self : MimeReader) -> Int32 {
  self.part_count
}

///|
pub fn MimeReader::depth_seen(self : MimeReader) -> Int32 {
  self.max_depth_seen
}

///|
/// Scan a raw MIME message view and emit `MimeEvent` items while enforcing
/// `limits` in real time. Payload slices borrow directly from `data`.
pub fn MimeReader::scan(
  self : MimeReader,
  data : BytesView,
) -> Array[MimeEvent] raise @moonmail.Refused {
  self.total_bytes += data.length()
  if self.total_bytes > self.limits.max_bytes {
    raise @moonmail.Exceeded(
      kind="bytes",
      got=self.total_bytes,
      max=self.limits.max_bytes,
    )
  }
  let events : Array[MimeEvent] = []
  self.scan_part(data, 0, events)
  events
}

///|
fn MimeReader::scan_part(
  self : MimeReader,
  data : BytesView,
  depth : Int32,
  events : Array[MimeEvent],
) -> Unit raise @moonmail.Refused {
  if depth > self.limits.max_depth {
    raise @moonmail.Exceeded(kind="depth", got=depth, max=self.limits.max_depth)
  }
  if depth > self.max_depth_seen {
    self.max_depth_seen = depth
  }
  self.part_count += 1
  if self.part_count > self.limits.max_parts {
    raise @moonmail.Exceeded(
      kind="parts",
      got=self.part_count,
      max=self.limits.max_parts,
    )
  }
  let (headers, body_start) = split_raw_headers(data, self.limits)
  events.push(PartStart(headers))
  let body = data[body_start:]
  let boundary = match headers.get("Content-Type") {
    Some(ct) => {
      let mt = @moonmime.media_type(ct)
      if mt.type_() == "multipart" {
        mt.param("boundary")
      } else {
        None
      }
    }
    None => None
  }
  match boundary {
    Some(b) if !b.is_empty() => {
      let parts = split_raw_parts(body, b)
      for part in parts {
        self.scan_part(part, depth + 1, events)
      }
    }
    _ => if !body.is_empty() { events.push(PartChunk(body)) }
  }
  events.push(PartEnd)
}

///|
fn split_raw_headers(
  data : BytesView,
  limits : @moonmail.Limits,
) -> (@moonmail.Headers, Int32) raise @moonmail.Refused {
  let headers = @moonmail.Headers::new()
  let mut at = 0
  let mut last_name : String? = None
  let mut last_val = ""
  while at < data.length() {
    if at > limits.max_header_bytes {
      raise @moonmail.Exceeded(
        kind="header_bytes",
        got=at,
        max=limits.max_header_bytes,
      )
    }
    let end = find_line_end(data, at)
    let line = trim_raw_eol(data[at:end])
    if line.length() == 0 {
      if last_name is Some(n) {
        headers.add(n, last_val)
      }
      return (headers, end)
    }
    if (line[0] == b' ' || line[0] == b'\t') && last_name is Some(_) {
      last_val = last_val + @utf8.decode_lossy(line)
      at = end
      continue
    }
    if last_name is Some(n) {
      headers.add(n, last_val)
      last_name = None
    }
    let text = @utf8.decode_lossy(line)
    match text.find(":") {
      Some(colon) if colon > 0 => {
        let name = text[:colon].trim_end().to_owned()
        let val = text[colon + 1:].trim_start(chars=" \t").to_owned()
        last_name = Some(name)
        last_val = val
      }
      _ => return (headers, at)
    }
    at = end
  }
  if last_name is Some(n) {
    headers.add(n, last_val)
  }
  (headers, data.length())
}

///|
fn split_raw_parts(data : BytesView, boundary : String) -> Array[BytesView] {
  let dash = @utf8.encode("--" + boundary)
  let parts : Array[BytesView] = []
  let mut open : Int32? = None
  let mut at = 0
  while at < data.length() {
    let end = find_line_end(data, at)
    let line = trim_raw_eol(data[at:end])
    if line.length() >= dash.length() && line[:dash.length()] == dash[:] {
      let tail = line[dash.length():]
      let close = tail.length() >= 2 && tail[0] == b'-' && tail[1] == b'-'
      let padding = tail.iter().all(b => b == b' ' || b == b'\t')
      if close || padding {
        if open is Some(start) {
          let stop = before_raw_eol(data, at)
          parts.push(data[start:if stop < start { start } else { stop }])
        }
        if close {
          break
        }
        open = Some(end)
      }
    }
    at = end
  }
  parts
}

///|
fn find_line_end(data : BytesView, at : Int32) -> Int32 {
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
fn before_raw_eol(data : BytesView, at : Int32) -> Int32 {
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
fn trim_raw_eol(line : BytesView) -> BytesView {
  line[:before_raw_eol(line, line.length())]
}
