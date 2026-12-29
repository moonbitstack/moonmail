// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
fn addresses_of(message : @moonmail.Message, header : String) -> Json? {
  let parsed = message.addresses(header) catch { _ => [] }
  let out : Array[Json] = []
  for address in parsed {
    for mailbox in address.mailboxes() {
      out.push(
        object([
          (
            "name",
            match mailbox.name {
              Some(name) => Json::string(name)
              None => Json::null()
            },
          ),
          ("email", Json::string(mailbox.address)),
        ]),
      )
    }
  }
  if out.is_empty() {
    None
  } else {
    Some(Json::array(out))
  }
}

///|
/// The message ids of a header field: RFC 8621 section 4.1.2.5 keeps the
/// brackets and the comments out and the ids in.
fn ids_of(message : @moonmail.Message, header : String) -> Json? {
  let value = header_of(message, header)
  let out : Array[Json] = []
  match value {
    Some(value) => {
      let current = StringBuilder()
      for char in value {
        if char == '<' {
          current.reset()
        } else if char == '>' {
          let id = current.to_string().trim()
          if id != "" {
            out.push(Json::string(id.to_owned()))
          }
          current.reset()
        } else {
          current.write_char(char)
        }
      }
    }
    None => ()
  }
  if out.is_empty() {
    None
  } else {
    Some(Json::array(out))
  }
}

///|
/// The octets of a message as the `Email` object RFC 8621 describes: what a
/// server answers `Email/get` with, and what another server could import. The
/// ids the store assigns — `id`, `blobId`, `threadId` — are the caller's, since
/// they name rows this library does not keep.
pub fn email_from_message(
  raw : BytesView,
  mailbox_ids~ : Array[String],
  keywords~ : Array[String] = [],
  received_at? : String,
  blob_id? : String,
  thread_id? : String,
  id? : String,
) -> Json raise Refused {
  let message = @moonmail.Message::parse(raw) catch {
    _ => raise Refused::Malformed(at="message")
  }
  let body = email_body_of(message)
  let pairs : Array[(String, Json)] = [
    ("mailboxIds", flagged(mailbox_ids)),
    ("keywords", flagged(keywords)),
    ("size", number(raw.length())),
    ("bodyStructure", body.structure.to_json()),
    ("textBody", Json::array(body.text.map(fn(part) { part.to_json() }))),
    ("htmlBody", Json::array(body.html.map(fn(part) { part.to_json() }))),
    (
      "attachments",
      Json::array(body.attachments.map(fn(part) { part.to_json() })),
    ),
    (
      "hasAttachment",
      Json::boolean(
        body.attachments.any(fn(part) { part.disposition != Some("inline") }),
      ),
    ),
    ("preview", Json::string(preview_of(message))),
  ]
  match id {
    Some(id) => pairs.push(("id", Json::string(id)))
    None => ()
  }
  match blob_id {
    Some(blob_id) => pairs.push(("blobId", Json::string(blob_id)))
    None => ()
  }
  match thread_id {
    Some(thread_id) => pairs.push(("threadId", Json::string(thread_id)))
    None => ()
  }
  match received_at {
    Some(stamp) => pairs.push(("receivedAt", Json::string(stamp)))
    None => ()
  }
  match message.subject() {
    Some(subject) => pairs.push(("subject", Json::string(subject)))
    None => ()
  }
  for header in ["sender", "from", "to", "cc", "bcc", "replyTo"] {
    let name = match header {
      "replyTo" => "Reply-To"
      "sender" => "Sender"
      "from" => "From"
      "to" => "To"
      "cc" => "Cc"
      _ => "Bcc"
    }
    match addresses_of(message, name) {
      Some(list) => pairs.push((header, list))
      None => ()
    }
  }
  for
    pair in [
      ("messageId", "Message-ID"),
      ("inReplyTo", "In-Reply-To"),
      ("references", "References"),
    ] {
    match ids_of(message, pair.1) {
      Some(ids) => pairs.push((pair.0, ids))
      None => ()
    }
  }
  let moment : @moondate.Moment? = message.date() catch { _ => None }
  match moment {
    Some(moment) =>
      match utc_stamp(moment) {
        Some(stamp) => pairs.push(("sentAt", Json::string(stamp)))
        None => ()
      }
    None => ()
  }
  object(pairs)
}
