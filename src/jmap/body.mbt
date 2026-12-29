// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// A letter to write, before the server has given it an id.
pub(all) struct Draft {
  from : String?
  to : Array[String]
  cc : Array[String]
  bcc : Array[String]
  subject : String
  text : String
}

///|
pub fn Draft::new(
  to~ : Array[String],
  subject~ : String,
  text~ : String,
) -> Draft {
  { from: None, to, cc: [], bcc: [], subject, text, }
}

///|
fn addressed(value : String) -> Json {
  object([("email", Json::string(value))])
}

///|
fn address_list(values : Array[String]) -> Json {
  Json::array(values.map(fn(value) { addressed(value) }))
}

///|
/// `Email/query` (RFC 8621 section 4.4): the ids in one mailbox, newest first.
/// The ids say nothing about the messages, so `email_get` follows.
pub fn Request::email_query(
  self : Request,
  account : String,
  mailbox : String,
  limit : Int32,
) -> String {
  self.using_capability(Kind::Email.capability())
  let args = query_args(
    account,
    Some(object([("inMailbox", Json::string(mailbox))])),
    Some([Comparator::new(property="receivedAt", ascending=false)]),
    None,
    None,
    None,
    Some(limit),
    None,
  )
  self.call("Email/query", object(args))
}

///|
/// `Email/set` with one `create` (RFC 8621 section 4.6): a draft in the given
/// mailbox. The body goes as `textBody` with a `bodyValues` entry, which is
/// the shape a server expects when it renders the letter itself.
pub fn Request::email_set_draft(
  self : Request,
  account : String,
  mailbox : String,
  draft : Draft,
) -> String {
  let properties : Array[(String, Json)] = [
    ("mailboxIds", flagged([mailbox])),
    ("keywords", flagged(["$draft"])),
    ("subject", Json::string(draft.subject)),
    (
      "textBody",
      Json::array([
        object([
          ("partId", Json::string("body")),
          ("type", Json::string("text/plain")),
        ]),
      ]),
    ),
    (
      "bodyValues",
      object([("body", object([("value", Json::string(draft.text))]))]),
    ),
    ("to", address_list(draft.to)),
  ]
  if !draft.cc.is_empty() {
    properties.push(("cc", address_list(draft.cc)))
  }
  if !draft.bcc.is_empty() {
    properties.push(("bcc", address_list(draft.bcc)))
  }
  match draft.from {
    Some(from) => properties.push(("from", Json::array([addressed(from)])))
    None => ()
  }
  self.call(
    "Email/set",
    object([
      ("accountId", Json::string(account)),
      ("create", object([("draft", object(properties))])),
    ]),
  )
}

///|
/// `Email/set` with one `update` (RFC 8621 section 4.6): change a letter that
/// already exists. The patch keys are paths, so `keywords/$seen` sets one
/// keyword without rewriting the map, and `mailboxIds` replaces the set of
/// mailboxes the letter is filed in.
pub fn Request::email_set_update(
  self : Request,
  account : String,
  id : String,
  patch : Array[(String, Json)],
) -> String {
  self.call(
    "Email/set",
    object([
      ("accountId", Json::string(account)),
      ("update", object([(id, object(patch))])),
    ]),
  )
}

///|
/// Mark a letter read or unread. This is the write a mail client performs more
/// than any other, and the one a reader notices if it is wrong.
pub fn Request::email_mark_seen(
  self : Request,
  account : String,
  id : String,
  seen : Bool,
) -> String {
  self.email_set_update(account, id, [("keywords/$seen", Json::boolean(seen))])
}

///|
/// File a letter in a mailbox. JMAP replaces the set, so the letter ends up in
/// `mailbox` and nowhere else — one mailbox is how a move is spelled.
pub fn Request::email_move(
  self : Request,
  account : String,
  id : String,
  mailbox : String,
) -> String {
  self.email_set_update(account, id, [("mailboxIds", flagged([mailbox]))])
}

///|
/// `Email/set` with one `destroy`: delete a letter for good, not into Trash.
/// Moving to the trash mailbox is `email_move`, and a client that offers
/// "delete" should say which of the two it means.
pub fn Request::email_destroy(
  self : Request,
  account : String,
  id : String,
) -> String {
  self.call(
    "Email/set",
    object([
      ("accountId", Json::string(account)),
      ("destroy", Json::array([Json::string(id)])),
    ]),
  )
}
