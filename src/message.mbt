// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// What a message carries after its header: content with the transfer
/// encoding taken off, the parts of a multipart body (their boundary is in
/// `Content-Type`), or a whole message attached as `message/rfc822`.
#derive(Eq, Debug)
pub(all) enum Body {
  Leaf(Bytes)
  Multipart(Array[Message])
  Embedded(Message)
}

///|
pub extend Body with Eq::{equal, not_equal}

///|
pub extend Body with Debug::{to_repr}

///|
/// A message, or one part of a multipart body: parts are messages too, as in
/// Python's `email`.
#derive(Eq, Debug)
pub(all) struct Message {
  headers : Headers
  body : Body
}

///|
pub extend Message with Eq::{equal, not_equal}

///|
pub extend Message with Debug::{to_repr}

///|
/// The media type, with RFC 2045's default when the field is missing.
pub fn Message::content_type(self : Message) -> @moonmime.MediaType {
  type_of(self.headers, false)
}

///|
/// The subject, encoded words decoded.
pub fn Message::subject(self : Message) -> String? {
  self.headers.get("Subject").map(v => @moonmime.decode_words(v))
}

///|
/// `Message-ID` as written, angle brackets included.
pub fn Message::message_id(self : Message) -> String? {
  self.headers.get("Message-ID").map(v => v.trim().to_owned())
}

///|
/// The authors in `From`.
pub fn Message::from(self : Message) -> Array[Mailbox] raise Refused {
  self
  .addresses("From")
  .map(a => a.mailboxes())
  .fold(init=[], (all, m) => all + m)
}

///|
pub fn Message::to(self : Message) -> Array[Address] raise Refused {
  self.addresses("To")
}

///|
pub fn Message::cc(self : Message) -> Array[Address] raise Refused {
  self.addresses("Cc")
}

///|
pub fn Message::bcc(self : Message) -> Array[Address] raise Refused {
  self.addresses("Bcc")
}

///|
pub fn Message::reply_to(self : Message) -> Array[Address] raise Refused {
  self.addresses("Reply-To")
}

///|
/// Every address of every field named `name`.
pub fn Message::addresses(
  self : Message,
  name : StringView,
) -> Array[Address] raise Refused {
  let out = []
  for value in self.headers.all(name) {
    out.append(parse_addresses(value))
  }
  out
}

///|
/// `Date`, read as RFC 5322 writes it.
pub fn Message::date(self : Message) -> @moondate.Moment? raise Refused {
  match self.headers.get("Date") {
    Some(value) => Some(parse_date(value))
    None => None
  }
}

///|
/// The plain text body: the `text/plain` leaf a reader would show, preferring
/// the last of an alternative, decoded by its charset. UTF-8, US-ASCII and
/// ISO-8859-1 are built in; others come in `charsets`.
pub fn Message::text(
  self : Message,
  charsets? : Map[String, &@moonmime.Charset],
) -> String? raise Refused {
  self.body_text("plain", charsets)
}

///|
/// The HTML body, chosen and decoded as `text` chooses and decodes.
pub fn Message::html(
  self : Message,
  charsets? : Map[String, &@moonmime.Charset],
) -> String? raise Refused {
  self.body_text("html", charsets)
}

///|
fn Message::body_text(
  self : Message,
  subtype : String,
  charsets : Map[String, &@moonmime.Charset]?,
) -> String? raise Refused {
  guard find_body(self, subtype) is Some(part) else { return None }
  guard part.body is Leaf(data) else { return None }
  let charset = part.content_type().param("charset").unwrap_or("us-ascii")
  Some(
    @moonmime.decode_charset(name=charset, data=data[:], charsets?) catch {
      _ => raise Charset(name=charset)
    },
  )
}

///|
fn find_body(message : Message, subtype : String) -> Message? {
  let kind = message.content_type()
  match message.body {
    Leaf(_) =>
      if kind.essence == "text/" + subtype && !is_attachment(message) {
        Some(message)
      } else {
        None
      }
    Multipart(parts) =>
      match kind.subtype() {
        "alternative" => {
          for i = parts.length() - 1; i >= 0; i = i - 1 {
            if find_body(parts[i], subtype) is Some(found) {
              return Some(found)
            }
          }
          None
        }
        "related" => parts.get(0).bind(root => find_body(root, subtype))
        _ => {
          for part in parts {
            if find_body(part, subtype) is Some(found) {
              return Some(found)
            }
          }
          None
        }
      }
    Embedded(_) => None
  }
}

///|
fn is_attachment(message : Message) -> Bool {
  match message.headers.get("Content-Disposition") {
    Some(value) =>
      @moonmime.Disposition::parse(value).kind.to_lower() == "attachment"
    None => false
  }
}

///|
/// Every part that is not a body a reader would show: what is marked as an
/// attachment, what sits inline beside an HTML body, an attached message, and
/// any leaf that is not text.
pub fn Message::attachments(self : Message) -> Array[Attachment] {
  let out = []
  if self.body is Multipart(parts) {
    let bodies = [find_body(self, "plain"), find_body(self, "html")]
    for part in parts {
      collect(part, bodies, out)
    }
  } else if is_attachment(self) {
    out.push(attachment_of(self))
  }
  out
}

///|
fn collect(
  part : Message,
  bodies : Array[Message?],
  out : Array[Attachment],
) -> Unit {
  match part.body {
    Multipart(parts) =>
      for p in parts {
        collect(p, bodies, out)
      }
    Embedded(_) => out.push(attachment_of(part))
    Leaf(_) => {
      let chosen = bodies
        .iter()
        .any(b => b is Some(m) && physical_equal(m, part))
      if is_attachment(part) {
        out.push(attachment_of(part))
      } else if !chosen &&
        !(part.content_type().essence is ("text/plain" | "text/html")) {
        out.push(attachment_of(part))
      }
    }
  }
}

///|
fn attachment_of(part : Message) -> Attachment {
  let kind = part.content_type()
  let disposition = part.headers
    .get("Content-Disposition")
    .map(v => @moonmime.Disposition::parse(v))
  let written = match disposition.bind(d => d.filename()) {
    Some(n) => Some(n)
    None => kind.param("name")
  }
  let name = written.map(n => @moonmime.decode_words(n)).unwrap_or("")
  let data = match part.body {
    Leaf(bytes) => bytes
    Embedded(inner) => inner.encode(utf8=true)
    Multipart(_) => b""
  }
  {
    name,
    media_type: kind.essence,
    data,
    inline: disposition is Some(d) && d.kind.to_lower() == "inline",
    id: part.headers
    .get("Content-ID")
    .map(v => v.trim().trim_start(chars="<").trim_end(chars=">").to_owned()),
  }
}
