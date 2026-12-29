// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// A letter, as RFC 8621 section 4.1 describes it. Only some of these are fast
/// to fetch; the ones a list shows are the metadata and the parsed headers.
pub fn email_model() -> @moonmodel.Model {
  @moonmodel.Model::new(
    "Email",
    [
      id("id", doc="The email's id, which is not its Message-ID"),
      prop("blobId", @moonmodel.Text, doc="The id of the raw message"),
      prop("threadId", @moonmodel.Text, doc="The thread it belongs to"),
      prop(
        "mailboxIds",
        @moonmodel.Dict(@moonmodel.Bool),
        doc="Every mailbox it is in; the values are true",
      ),
      prop(
        "keywords",
        @moonmodel.Dict(@moonmodel.Bool),
        doc="$seen, $flagged, $answered, $draft and any of its own",
      ),
      prop("size", @moonmodel.Int, doc="Octets of the raw message"),
      prop(
        "receivedAt",
        @moonmodel.Stamp,
        doc="When the store took it, the IMAP internal date",
      ),
      maybe_prop(
        "messageId",
        list_of(@moonmodel.Text),
        doc="The Message-ID field, parsed",
      ),
      maybe_prop(
        "inReplyTo",
        list_of(@moonmodel.Text),
        doc="The In-Reply-To field, parsed",
      ),
      maybe_prop(
        "references",
        list_of(@moonmodel.Text),
        doc="The References field, parsed",
      ),
      maybe_prop(
        "sender",
        list_of(refers("EmailAddress")),
        doc="The Sender field",
      ),
      maybe_prop("from", list_of(refers("EmailAddress")), doc="The From field"),
      maybe_prop("to", list_of(refers("EmailAddress")), doc="The To field"),
      maybe_prop("cc", list_of(refers("EmailAddress")), doc="The Cc field"),
      maybe_prop("bcc", list_of(refers("EmailAddress")), doc="The Bcc field"),
      maybe_prop(
        "replyTo",
        list_of(refers("EmailAddress")),
        doc="The Reply-To field",
      ),
      maybe_prop("subject", @moonmodel.Text, doc="The Subject field, decoded"),
      maybe_prop("sentAt", @moonmodel.Stamp, doc="The Date field, parsed"),
      prop(
        "hasAttachment",
        @moonmodel.Bool,
        doc="There is something a reader would offer to download",
      ),
      prop(
        "preview",
        @moonmodel.Text,
        doc="Up to 256 characters of the body, for a list",
      ),
      prop(
        "bodyValues",
        @moonmodel.Dict(refers("EmailBodyValue")),
        doc="Decoded text, by part id",
      ),
      prop(
        "headers",
        list_of(refers("EmailHeader")),
        doc="Every header field, in the order the message has them",
      ),
      prop("bodyStructure", refers("EmailBodyPart"), doc="The whole MIME tree"),
      prop(
        "textBody",
        list_of(refers("EmailBodyPart")),
        doc="The parts to show as the body, plain text preferred",
      ),
      prop(
        "htmlBody",
        list_of(refers("EmailBodyPart")),
        doc="The parts to show as the body, HTML preferred",
      ),
      prop(
        "attachments",
        list_of(refers("EmailBodyPart")),
        doc="The parts that are not the body",
      ),
    ],
    doc="A letter",
  )
}

///|
/// What a search matched, quoted back (RFC 8621 section 5).
pub fn search_snippet_model() -> @moonmodel.Model {
  @moonmodel.Model::new(
    "SearchSnippet",
    [
      id("emailId", doc="The email the snippet belongs to"),
      maybe_prop(
        "subject",
        @moonmodel.Text,
        doc="The subject with the match marked",
      ),
      maybe_prop("preview", @moonmodel.Text, doc="Body text around the match"),
    ],
    doc="The part of a letter a search matched",
  )
}

///|
/// An address the account may send from (RFC 8621 section 6).
pub fn identity_model() -> @moonmodel.Model {
  @moonmodel.Model::new(
    "Identity",
    [
      id("id", doc="The identity's id"),
      prop("name", @moonmodel.Text, doc="The From name to use"),
      prop(
        "email",
        @moonmodel.Text,
        doc="The From address; *@example.com allows any local part",
      ),
      maybe_prop(
        "replyTo",
        list_of(refers("EmailAddress")),
        doc="Reply-To to set on new mail",
      ),
      maybe_prop(
        "bcc",
        list_of(refers("EmailAddress")),
        doc="Bcc to set on new mail",
      ),
      prop("textSignature", @moonmodel.Text, doc="To append to plain text"),
      prop(
        "htmlSignature",
        @moonmodel.Text,
        doc="To insert into the body of HTML",
      ),
      prop("mayDelete", @moonmodel.Bool, doc="The user may destroy it"),
    ],
    doc="An address the account may send from",
  )
}

///|
/// One recipient of a submission, or its sender, with the ESMTP parameters
/// (RFC 8621 section 7.1).
pub fn address_model() -> @moonmodel.Model {
  @moonmodel.Model::new(
    "Address",
    [
      prop("email", @moonmodel.Text, doc="The address"),
      maybe_prop(
        "parameters",
        @moonmodel.Dict(@moonmodel.Text),
        doc="ESMTP parameters; a parameter that takes no value maps to null",
      ),
    ],
    doc="One envelope address and its parameters",
  )
}

///|
/// The SMTP envelope a submission goes out with (RFC 8621 section 7.1).
pub fn envelope_model() -> @moonmodel.Model {
  @moonmodel.Model::new(
    "Envelope",
    [
      prop(
        "mailFrom",
        refers("Address"),
        doc="Who the message is from, for the envelope",
      ),
      prop(
        "rcptTo",
        list_of(refers("Address")),
        doc="Who it goes to, deduplicated",
      ),
    ],
    doc="The envelope of a submitted message",
  )
}

///|
/// How far one recipient's copy has got (RFC 8621 section 7.1).
pub fn delivery_status_model() -> @moonmodel.Model {
  @moonmodel.Model::new(
    "DeliveryStatus",
    [
      prop("smtpReply", @moonmodel.Text, doc="The SMTP reply, its lines joined"),
      prop("delivered", @moonmodel.Text, doc="queued, yes, no or unknown"),
      prop("displayed", @moonmodel.Text, doc="yes or unknown"),
    ],
    doc="The delivery of one recipient's copy",
  )
}

///|
/// A letter handed to the submission server (RFC 8621 section 7.1).
pub fn email_submission_model() -> @moonmodel.Model {
  @moonmodel.Model::new(
    "EmailSubmission",
    [
      id("id", doc="The submission's id"),
      id("identityId", doc="The identity it is sent as"),
      id("emailId", doc="The email it sends"),
      id("threadId", doc="The thread that email is in"),
      maybe_prop(
        "envelope",
        refers("Envelope"),
        doc="The envelope; the server derives one when null",
      ),
      prop("sendAt", @moonmodel.Stamp, doc="When it is released for delivery"),
      prop("undoStatus", @moonmodel.Text, doc="pending, final or canceled"),
      maybe_prop(
        "deliveryStatus",
        @moonmodel.Dict(refers("DeliveryStatus")),
        doc="Per recipient, when the server knows",
      ),
      prop(
        "dsnBlobIds",
        list_of(@moonmodel.Text),
        doc="Delivery status notifications received, oldest first",
      ),
      prop(
        "mdnBlobIds",
        list_of(@moonmodel.Text),
        doc="Display notifications received, oldest first",
      ),
    ],
    doc="One sending of one letter",
  )
}

///|
/// The automatic answer an account sends while away (RFC 8621 section 8).
pub fn vacation_response_model() -> @moonmodel.Model {
  @moonmodel.Model::new(
    "VacationResponse",
    [
      id("id", doc="The singleton's id"),
      prop("isEnabled", @moonmodel.Bool, doc="Whether it answers at all"),
      maybe_prop("fromDate", @moonmodel.Stamp, doc="When it starts answering"),
      maybe_prop("toDate", @moonmodel.Stamp, doc="When it stops"),
      maybe_prop(
        "subject",
        @moonmodel.Text,
        doc="The subject to answer with; null to reuse the incoming one",
      ),
      maybe_prop(
        "textBody",
        @moonmodel.Text,
        doc="The plain text to answer with",
      ),
      maybe_prop("htmlBody", @moonmodel.Text, doc="The HTML to answer with"),
    ],
    doc="The answer sent while the account is away",
  )
}

///|
/// Why one record of a `set` was refused (RFC 8620 section 5.3). The type is a
/// registered string; the properties it carries depend on that type.
pub fn set_error_model() -> @moonmodel.Model {
  @moonmodel.Model::new(
    "SetError",
    [
      prop(
        "type",
        @moonmodel.Text,
        doc="invalidProperties, forbidden, overQuota, notFound and the rest",
      ),
      maybe_prop("description", @moonmodel.Text, doc="For a person to read"),
      maybe_prop(
        "properties",
        list_of(@moonmodel.Text),
        doc="The properties at fault, for invalidProperties",
      ),
      @moonmodel.Field::new(
        "existingId",
        @moonmodel.Text,
        required=false,
        doc="For alreadyExists",
      ),
    ],
    doc="Why one record of a set was refused",
  )
}

///|
/// Why a request was refused as a whole (RFC 8620 section 3.6.1): an HTTP
/// status and one of the registered problem types.
pub fn request_error_model() -> @moonmodel.Model {
  @moonmodel.Model::new(
    "RequestError",
    [
      prop("type", @moonmodel.Text, doc="A urn:ietf:params:jmap:error: type"),
      maybe_prop("status", @moonmodel.Int, doc="The HTTP status"),
      maybe_prop("detail", @moonmodel.Text, doc="For a person to read"),
      @moonmodel.Field::new(
        "limit",
        @moonmodel.Text,
        required=false,
        doc="The limit that was exceeded, when that is the problem",
      ),
    ],
    doc="Why a request was refused as a whole",
  )
}

///|
/// Every object this module describes, in the order RFC 8621 introduces them.
/// A `Ref` is resolved against this list, so a model may point at one that
/// comes later.
pub fn models() -> Array[@moonmodel.Model] {
  [
    mailbox_model(),
    mailbox_rights_model(),
    thread_model(),
    email_model(),
    email_address_model(),
    email_address_group_model(),
    email_body_part_model(),
    email_body_value_model(),
    email_header_model(),
    search_snippet_model(),
    identity_model(),
    address_model(),
    envelope_model(),
    delivery_status_model(),
    email_submission_model(),
    vacation_response_model(),
    set_error_model(),
    request_error_model(),
  ]
}

///|
/// The description of one object by the name RFC 8621 gives it, or none when
/// there is no such object.
pub fn model(name : String) -> @moonmodel.Model? {
  for entry in models() {
    if entry.name == name {
      return Some(entry)
    }
  }
  None
}

///|
/// The properties of one object, in the order they are described. Reading them
/// from the model rather than from a list of strings is what keeps `properties`
/// arguments and filters from naming a property the object does not have.
pub fn properties(name : String) -> Array[String] {
  match model(name) {
    Some(entry) => entry.fields.map(fn(field) { field.name })
    None => []
  }
}

///|
/// Whether `name` is a property of the object, which is the check a caller runs
/// before putting it in a `properties` list or a patch.
pub fn has_property(name : String, property : String) -> Bool {
  match model(name) {
    Some(entry) =>
      match entry.field(property) {
        Some(_) => true
        None => false
      }
    None => false
  }
}
