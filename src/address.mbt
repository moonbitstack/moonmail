// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// One mailbox: an address and the display name in front of it, decoded.
/// `address` is the addr-spec, its user part quoted only where a dot-atom
/// cannot carry it.
#derive(Eq, Debug)
pub(all) struct Mailbox {
  name : String?
  address : String
}

///|
pub extend Mailbox with Eq::{equal, not_equal}

///|
pub extend Mailbox with Debug::{to_repr}

///|
pub fn Mailbox::new(address : String, name? : String) -> Mailbox {
  { name, address, }
}

///|
/// One entry of an address list: a mailbox, or a named group of them, which
/// may be empty (`undisclosed-recipients:;`).
#derive(Eq, Debug)
pub(all) enum Address {
  Mailbox(Mailbox)
  Group(name~ : String, members~ : Array[Mailbox])
}

///|
pub extend Address with Eq::{equal, not_equal}

///|
pub extend Address with Debug::{to_repr}

///|
/// The mailboxes, a group's members in place of the group.
pub fn Address::mailboxes(self : Address) -> Array[Mailbox] {
  match self {
    Mailbox(m) => [m]
    Group(members~, ..) => members
  }
}

///|
/// Read one address (RFC 5322 section 3.4): a mailbox, with or without a
/// display name, or a group. The obsolete forms of section 4.4 are read too:
/// a phrase with periods, a route in the angle brackets, a user part or
/// domain with comments between its pieces. Encoded words in a display name
/// are decoded (RFC 2047).
pub fn parse_address(text : StringView) -> Address raise Refused {
  let lex = Lexer::new(text)
  let address = lex.address()
  lex.cfws() |> ignore
  if !lex.at_end() {
    raise Address(at=lex.at)
  }
  address
}

///|
/// Read an address list, as `To` and `Cc` carry; empty entries between commas
/// are skipped, as RFC 5322 section 4.4 allows.
pub fn parse_addresses(text : StringView) -> Array[Address] raise Refused {
  let lex = Lexer::new(text)
  let out = []
  while true {
    lex.cfws() |> ignore
    if lex.at_end() {
      break
    }
    if lex.eat(',') {
      continue
    }
    out.push(lex.address())
    lex.cfws() |> ignore
    if lex.at_end() {
      break
    }
    if !lex.eat(',') {
      raise Address(at=lex.at)
    }
  }
  out
}

///|
/// The mailbox as a header carries it. A display name that is not a run of
/// atoms is quoted; one that is not ASCII is written as encoded words, or as
/// UTF-8 when `utf8` is set (RFC 6532).
pub fn Mailbox::encode(self : Mailbox, utf8~ : Bool = false) -> String {
  match self.name {
    None | Some("") => self.address
    Some(name) => phrase(name, utf8) + " <" + self.address + ">"
  }
}

///|
/// The address as a header carries it; see `Mailbox::encode`.
pub fn Address::encode(self : Address, utf8~ : Bool = false) -> String {
  match self {
    Mailbox(m) => m.encode(utf8~)
    Group(name~, members~) =>
      phrase(name, utf8) +
      ":" +
      (if members.is_empty() { "" } else { " " }) +
      members.map(m => m.encode(utf8~)).join(", ") +
      ";"
  }
}

///|
/// An address list as a header carries it.
pub fn encode_addresses(
  addresses : ArrayView[Address],
  utf8~ : Bool = false,
) -> String {
  addresses.map(a => a.encode(utf8~)).join(", ")
}

///|
fn phrase(name : String, utf8 : Bool) -> String {
  let ascii = name.iter().all(c => c.to_int() < 0x80)
  if !ascii && !utf8 {
    return @moonmime.encode_words(name) catch { _ => quote(name) }
  }
  let words = name.split(" ").to_array()
  if words.iter().all(w => !w.is_empty() && w.iter().all(is_atext)) {
    name
  } else {
    quote(name)
  }
}

///|
fn quote(text : String) -> String {
  let out = StringBuilder()
  out.write_char('"')
  for c in text {
    if c == '"' || c == '\\' {
      out.write_char('\\')
    }
    out.write_char(c)
  }
  out.write_char('"')
  out.to_string()
}

///|
/// RFC 5322 section 3.2.3 `atext`, with the non-ASCII characters RFC 6532 adds.
fn is_atext(c : Char) -> Bool {
  (c >= 'a' && c <= 'z') ||
  (c >= 'A' && c <= 'Z') ||
  (c >= '0' && c <= '9') ||
  "!#$%&'*+-/=?^_`{|}~".contains_char(c) ||
  c.to_int() >= 0x80
}
