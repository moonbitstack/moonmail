// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// The objects of RFC 8621, each written down once. A description is data: the
/// same table answers what properties an object has, projects to JSON Schema
/// for documentation, and is what `@moonmail/jmap/validate` checks a document
/// against. Adding a property is a line here, not a new type.
///
/// Each model is the object as a server returns it when every property was
/// asked for, which is why the server-set properties are there too. A `create`
/// carries a subset of it and is governed by the rules of RFC 8621 section
/// 4.6, not by this table.

///|
fn prop(
  name : String,
  kind : @moonmodel.Type,
  nullable? : Bool,
  doc? : String,
) -> @moonmodel.Field {
  @moonmodel.Field::new(
    name,
    kind,
    required=false,
    nullable=nullable.unwrap_or(false),
    doc=doc.unwrap_or(""),
  )
}

///|
/// `Id`: an identifier the server assigns, opaque to the client.
fn id(name : String, doc? : String) -> @moonmodel.Field {
  prop(name, @moonmodel.Text, doc=doc.unwrap_or(""))
}

///|
/// A value that may be null, which is how JMAP writes "absent, but part of the
/// object" — a missing property and a null one mean the same thing.
fn maybe_prop(
  name : String,
  kind : @moonmodel.Type,
  doc? : String,
) -> @moonmodel.Field {
  prop(name, kind, nullable=true, doc=doc.unwrap_or(""))
}

///|
fn list_of(kind : @moonmodel.Type) -> @moonmodel.Type {
  @moonmodel.List(kind)
}

///|
fn refers(name : String) -> @moonmodel.Type {
  @moonmodel.Ref(name)
}

///|
/// The rights a user has in one mailbox (RFC 8621 section 2, `MailboxRights`),
/// spelled the way IMAP ACLs are.
pub fn mailbox_rights_model() -> @moonmodel.Model {
  @moonmodel.Model::new(
    "MailboxRights",
    [
      prop(
        "mayReadItems",
        @moonmodel.Bool,
        doc="May be used as a filter, and its emails fetched",
      ),
      prop("mayAddItems", @moonmodel.Bool, doc="May take mail in"),
      prop(
        "mayRemoveItems",
        @moonmodel.Bool,
        doc="May let mail out, or be destroyed from",
      ),
      prop("maySetSeen", @moonmodel.Bool, doc="May set the $seen keyword"),
      prop("maySetKeywords", @moonmodel.Bool, doc="May set any other keyword"),
      prop(
        "mayCreateChild",
        @moonmodel.Bool,
        doc="May create a mailbox under this one",
      ),
      prop("mayRename", @moonmodel.Bool, doc="May be renamed or moved"),
      prop("mayDelete", @moonmodel.Bool, doc="May be destroyed"),
      prop("maySubmit", @moonmodel.Bool, doc="Mail may be submitted to it"),
    ],
    doc="What the user may do in one mailbox",
  )
}

///|
/// A named set of emails: the folder of a mail store, which JMAP calls a
/// mailbox (RFC 8621 section 2).
pub fn mailbox_model() -> @moonmodel.Model {
  @moonmodel.Model::new(
    "Mailbox",
    [
      id("id", doc="The mailbox's id, immutable"),
      prop(
        "name",
        @moonmodel.Text,
        doc="What the user sees, in their own language",
      ),
      maybe_prop(
        "parentId",
        @moonmodel.Text,
        doc="The parent mailbox, or null at the top",
      ),
      maybe_prop(
        "role",
        @moonmodel.Text,
        doc="inbox, sent, drafts, trash and the other IMAP roles, lowercased",
      ),
      prop(
        "sortOrder",
        @moonmodel.Int,
        doc="Where it sits among its siblings; 0 by default",
      ),
      prop("totalEmails", @moonmodel.Int, doc="How many emails are in it"),
      prop(
        "unreadEmails",
        @moonmodel.Int,
        doc="How many are neither $seen nor $draft",
      ),
      prop(
        "totalThreads",
        @moonmodel.Int,
        doc="How many threads have an email in it",
      ),
      prop(
        "unreadThreads",
        @moonmodel.Int,
        doc="How many of those threads a reader would see unread",
      ),
      prop(
        "myRights",
        refers("MailboxRights"),
        doc="What this user may do in it",
      ),
      prop(
        "isSubscribed",
        @moonmodel.Bool,
        doc="Whether the user asked to see it",
      ),
    ],
    doc="A named set of emails",
  )
}

///|
/// Emails grouped by the conversation they belong to (RFC 8621 section 3).
pub fn thread_model() -> @moonmodel.Model {
  @moonmodel.Model::new(
    "Thread",
    [
      id("id", doc="The thread's id"),
      prop("emailIds", list_of(@moonmodel.Text), doc="Its emails, oldest first"),
    ],
    doc="A conversation, as a list of emails",
  )
}

///|
/// One correspondent (RFC 8621 section 4.1.2.3), as an address header yields
/// it.
pub fn email_address_model() -> @moonmodel.Model {
  @moonmodel.Model::new(
    "EmailAddress",
    [
      maybe_prop(
        "name",
        @moonmodel.Text,
        doc="The display name, decoded; null when there was none",
      ),
      prop("email", @moonmodel.Text, doc="The addr-spec"),
    ],
    doc="One address of a header",
  )
}

///|
/// An address group, kept as a group: `Friends: a@example.com, b@example.com;`
/// is one of these (RFC 8621 section 4.1.2.4).
pub fn email_address_group_model() -> @moonmodel.Model {
  @moonmodel.Model::new(
    "EmailAddressGroup",
    [
      maybe_prop(
        "name",
        @moonmodel.Text,
        doc="The group name; null for addresses outside a group",
      ),
      prop(
        "addresses",
        list_of(refers("EmailAddress")),
        doc="Its members, in the order written",
      ),
    ],
    doc="A group of addresses, or the addresses outside one",
  )
}

///|
/// One header field, in the order and the capitalisation the message has
/// (RFC 8621 section 4.1.3).
pub fn email_header_model() -> @moonmodel.Model {
  @moonmodel.Model::new(
    "EmailHeader",
    [
      prop(
        "name",
        @moonmodel.Text,
        doc="The field name as written, case and all",
      ),
      prop("value", @moonmodel.Text, doc="The field value, unfolded only"),
    ],
    doc="One header field of a message",
  )
}

///|
/// A part of a message body (RFC 8621 section 4.1.4): the leaf of a MIME tree,
/// or a multipart with its children under it.
pub fn email_body_part_model() -> @moonmodel.Model {
  @moonmodel.Model::new(
    "EmailBodyPart",
    [
      maybe_prop(
        "partId",
        @moonmodel.Text,
        doc="Its name inside this email; null for multipart/*",
      ),
      maybe_prop(
        "blobId",
        @moonmodel.Text,
        doc="The id of its decoded octets; null for multipart/*",
      ),
      prop("size", @moonmodel.Int, doc="Octets after transfer decoding"),
      prop(
        "headers",
        list_of(refers("EmailHeader")),
        doc="Its own header fields, in order",
      ),
      maybe_prop(
        "name",
        @moonmodel.Text,
        doc="The filename, decoded from either header that carries one",
      ),
      prop("type", @moonmodel.Text, doc="The media type without parameters"),
      maybe_prop(
        "charset",
        @moonmodel.Text,
        doc="The charset of a text part, us-ascii when unsaid",
      ),
      maybe_prop(
        "disposition",
        @moonmodel.Text,
        doc="inline, attachment, or null",
      ),
      maybe_prop(
        "cid",
        @moonmodel.Text,
        doc="The Content-Id without its angle brackets",
      ),
      maybe_prop(
        "language",
        list_of(@moonmodel.Text),
        doc="The Content-Language tags",
      ),
      maybe_prop("location", @moonmodel.Text, doc="The Content-Location URI"),
      maybe_prop(
        "subParts",
        list_of(refers("EmailBodyPart")),
        doc="Its children, for multipart/*",
      ),
    ],
    doc="One part of a message body",
  )
}

///|
/// The text of a part, decoded for the client so it need not fetch the blob
/// (RFC 8621 section 4.1.4).
pub fn email_body_value_model() -> @moonmodel.Model {
  @moonmodel.Model::new(
    "EmailBodyValue",
    [
      prop(
        "value",
        @moonmodel.Text,
        doc="The decoded text, every CRLF a single LF",
      ),
      prop(
        "isEncodingProblem",
        @moonmodel.Bool,
        doc="Something was malformed or unknown while decoding",
      ),
      prop(
        "isTruncated",
        @moonmodel.Bool,
        doc="The value was cut at maxBodyValueBytes",
      ),
    ],
    doc="The decoded text of one part",
  )
}
