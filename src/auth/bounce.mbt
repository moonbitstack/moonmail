// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// RFC 3464 Delivery Status Notification (DSN) action.
#derive(Eq, Debug)
pub(all) enum BounceAction {
  Failed
  Delayed
  Delivered
  Relayed
  Expanded
  Unknown(String)
}

///|
pub extend BounceAction with Eq::{equal, not_equal}

///|
pub extend BounceAction with Debug::{to_repr}

///|
/// Per-recipient bounce entry extracted from `message/delivery-status`.
#derive(Eq, Debug)
pub(all) struct BounceRecord {
  recipient : String
  action : BounceAction
  status : String
  diagnostic : String?
}

///|
pub extend BounceRecord with Eq::{equal, not_equal}

///|
pub extend BounceRecord with Debug::{to_repr}

///|
/// Parse an RFC 3464 `message/delivery-status` body into recipient records.
pub fn parse_dsn(body : StringView) -> Array[BounceRecord] {
  let records : Array[BounceRecord] = []
  let normalized = body.to_owned().replace_all(old="\r\n", new="\n")
  for block in normalized.split("\n\n") {
    let mut recipient : String? = None
    let mut action : BounceAction? = None
    let mut status : String? = None
    let mut diagnostic : String? = None
    for line in block.split("\n") {
      let trimmed = line.trim(chars=" \t\r")
      if trimmed.is_empty() {
        continue
      }
      guard trimmed.find(":") is Some(colon) else { continue }
      let k = trimmed[:colon].trim().to_lower().to_owned()
      let v = trimmed[colon + 1:].trim().to_owned()
      match k {
        "final-recipient" | "original-recipient" =>
          recipient = Some(
            match v.find(";") {
              Some(sc) => v[sc + 1:].trim().to_owned()
              None => v
            },
          )
        "action" =>
          action = Some(
            match v.to_lower() {
              "failed" => Failed
              "delayed" => Delayed
              "delivered" => Delivered
              "relayed" => Relayed
              "expanded" => Expanded
              other => Unknown(other)
            },
          )
        "status" => status = Some(v)
        "diagnostic-code" => diagnostic = Some(v)
        _ => ()
      }
    }
    if recipient is Some(r) && action is Some(a) && status is Some(s) {
      records.push({ recipient: r, action: a, status: s, diagnostic, })
    }
  }
  records
}

///|
/// Extract DSN bounce records from a parsed `@moonmail.Message` if it carries
/// a `message/delivery-status` part.
pub fn bounce_from_message(message : @moonmail.Message) -> Array[BounceRecord] {
  let ct = message.content_type()
  match message.body {
    @moonmail.Leaf(bytes) if ct.essence == "message/delivery-status" =>
      parse_dsn(@utf8.decode_lossy(bytes[:])[:])
    @moonmail.Multipart(parts) => {
      let out : Array[BounceRecord] = []
      for p in parts {
        out.append(bounce_from_message(p))
      }
      out
    }
    @moonmail.Embedded(inner) => bounce_from_message(inner)
    _ => []
  }
}
