// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// What a session cannot go on with: a response that does not parse, one over
/// its limit, a command asked for in the wrong state, or one that needs a
/// capability the server did not announce.
#derive(Eq, Debug)
pub(all) suberror Refused {
  Malformed(String)
  Exceeded(limit~ : Int32, got~ : Int32)
  Order(String)
  Unsupported(String)
}

///|
pub extend Refused with Eq::{equal, not_equal}

///|
pub extend Refused with Debug::{to_repr}

///|
/// How much a client takes from the server.
///
/// - `line`: the longest response line, CRLF and literals excluded; Python
///   `imaplib`'s `_MAXLINE`.
/// - `literal`: the largest literal, which is how messages arrive; 150 MB,
///   the largest message Exchange Online lets an administrator allow.
#derive(Eq, Debug)
pub(all) struct Limits {
  line : Int32
  literal : Int32
}

///|
pub extend Limits with Eq::{equal, not_equal}

///|
pub extend Limits with Debug::{to_repr}

///|
pub let limits : Limits = { line: 1000000, literal: 157286400, }

///|
pub fn Limits::new(
  line~ : Int32 = limits.line,
  literal~ : Int32 = limits.literal,
) -> Limits {
  { line, literal, }
}

///|
/// A piece of a response, as RFC 9051's grammar builds them: `NIL`, a number,
/// an atom, a string (quoted or literal, as octets), or a parenthesised list.
/// A fetch key such as `BODY[HEADER.FIELDS (DATE)]<0>` is one atom.
///
/// A literal8 (RFC 3516) is `Text` too: it is octets that are not necessarily
/// text, but they are carried exactly as they arrived, and `text()` is what
/// asks for an interpretation rather than `Text` being one.
#derive(Eq, Debug)
pub(all) enum Value {
  Nil
  Number(Int64)
  Atom(String)
  Text(Bytes)
  List(Array[Value])
}

///|
pub extend Value with Eq::{equal, not_equal}

///|
pub extend Value with Debug::{to_repr}

///|
/// The value as text: a string's octets as UTF-8, an atom or number as
/// written; `None` for `NIL` and lists.
pub fn Value::text(self : Value) -> String? {
  match self {
    Text(data) => Some(@utf8.decode_lossy(data[:]))
    Atom(atom) => Some(atom)
    Number(n) => Some(n.to_string())
    Nil | List(_) => None
  }
}

///|
/// The value as a number, when it is one.
pub fn Value::number(self : Value) -> Int64? {
  match self {
    Number(n) => Some(n)
    _ => None
  }
}

///|
/// The value as a list; `NIL` reads as an empty one.
pub fn Value::list(self : Value) -> Array[Value]? {
  match self {
    List(items) => Some(items)
    Nil => Some([])
    _ => None
  }
}

///|
/// How a tagged command completed.
#derive(Eq, Debug)
pub(all) enum Status {
  Ok
  No
  Bad
}

///|
pub extend Status with Eq::{equal, not_equal}

///|
pub extend Status with Debug::{to_repr}

///|
/// A response code, the bracketed part of a status response (RFC 9051
/// section 7.1, RFC 4315, RFC 7162). One this package does not know comes as
/// `Other` with its name and the text after it.
#derive(Eq, Debug)
pub(all) enum Code {
  Alert
  Capability(Array[String])
  PermanentFlags(Array[String])
  ReadOnly
  ReadWrite
  TryCreate
  UidNext(Int64)
  UidValidity(Int64)
  HighestModseq(Int64)
  NoModseq
  Modified(String)
  AppendUid(Int64, String)
  CopyUid(Int64, String, String)
  Closed
  Other(String, String?)
}

///|
pub extend Code with Eq::{equal, not_equal}

///|
pub extend Code with Debug::{to_repr}

///|
/// Which mailboxes a listing covers: `LIST` returns every one the pattern
/// matches, `LSUB` only those the user subscribed to (RFC 9051 section 6.3.9).
/// The replies have the same shape, so the two are one value carrying the
/// command that asked for it rather than one value losing the difference.
#derive(Eq, Debug)
pub(all) enum Listing {
  All
  Subscribed
}

///|
pub extend Listing with Eq::{equal, not_equal}

///|
pub extend Listing with Debug::{to_repr}

///|
/// An untagged response (RFC 9051 section 7). `Condition` is an untagged
/// `OK`, `NO`, `BAD`, `PREAUTH` or `BYE`. A `Fetch` maps each data item's name,
/// in upper case and as written for `BODY[...]`, to its value. A response this
/// package does not know comes as `Other`, its name and its values.
///
/// `List` is both a `LIST` and an `LSUB`, told apart by `listing`. Its
/// `extended` is the return data of a LIST-EXTENDED reply (RFC 5258), the
/// `(childinfo (subscribed))` after the name, as a flat list of names and
/// values; empty when the reply carries none.
#derive(Eq, Debug)
pub(all) enum Response {
  Condition(String, Code?, String)
  Capability(Array[String])
  Enabled(Array[String])
  Flags(Array[String])
  Exists(Int64)
  Expunge(Int64)
  List(
    listing~ : Listing,
    flags~ : Array[String],
    delimiter~ : String?,
    name~ : String,
    extended~ : Array[Value],
  )
  Status(String, Map[String, Int64])
  Esearch(tag~ : String?, uid~ : Bool, items~ : Map[String, Value])
  Search(Array[Int64], modseq~ : Int64?)
  Fetch(Int64, Map[String, Value])
  Namespace(Value, Value, Value)
  Other(String, Array[Value])
}

///|
pub extend Response with Eq::{equal, not_equal}

///|
pub extend Response with Debug::{to_repr}

///|
/// One response as it arrived, before decoding: untagged, a continuation
/// request, or the completion of a tagged command.
priv enum Raw {
  Untagged(Response)
  Continue(String)
  Tagged(String, Status, Code?, String)
}

///|
/// Where the response that starts at `start` ends, once all of it is in: past
/// the CRLF of its last line, its literals included.
fn complete(
  data : Bytes,
  start : Int32,
  limits : Limits,
) -> Int32? raise Refused {
  let mut at = start
  while true {
    let mut end = at
    while end < data.length() && data[end] != b'\n' {
      end += 1
    }
    if end - at > limits.line {
      raise Exceeded(limit=limits.line, got=end - at)
    }
    if end == data.length() {
      return None
    }
    match literal_size(data[at:end]) {
      Some(n) => {
        if n > limits.literal {
          raise Exceeded(limit=limits.literal, got=n)
        }
        if end + 1 + n > data.length() {
          return None
        }
        at = end + 1 + n
      }
      None => return Some(end + 1)
    }
  }
  None
}

///|
/// The size a line announces with a closing `{n}`, CR or not.
fn literal_size(line : BytesView) -> Int32? {
  let mut end = line.length()
  if end > 0 && line[end - 1] == b'\r' {
    end -= 1
  }
  guard end > 2 && line[end - 1] == b'}' else { None }
  let mut i = end - 2
  let mut n = 0L
  let mut digits = 0
  while i >= 0 && line[i] >= b'0' && line[i] <= b'9' {
    i -= 1
    digits += 1
  }
  guard digits > 0 && digits <= 10 && i >= 0 && line[i] == b'{' else { None }
  for j in (i + 1)..<(end - 1) {
    n = n * 10 + (line[j] - b'0').to_int64()
  }
  if n > 0x7FFFFFFFL {
    None
  } else {
    Some(n.to_int())
  }
}

///|
/// A cursor over one complete response.
priv struct Scan {
  data : BytesView
  mut at : Int32
}

///|
fn Scan::peek(self : Scan) -> Byte? {
  if self.at < self.data.length() {
    Some(self.data[self.at])
  } else {
    None
  }
}

///|
fn Scan::eat(self : Scan, b : Byte) -> Bool {
  if self.peek() == Some(b) {
    self.at += 1
    true
  } else {
    false
  }
}

///|
fn Scan::space(self : Scan) -> Unit raise Refused {
  if !self.eat(b' ') {
    raise Malformed("expected a space at " + self.at.to_string())
  }
}

///|
/// Whether the line has ended: CRLF, a bare LF, or nothing left.
fn Scan::at_end(self : Scan) -> Bool {
  match self.peek() {
    None | Some(b'\r') | Some(b'\n') => true
    _ => false
  }
}

///|
/// The rest of the line, as text.
fn Scan::rest(self : Scan) -> String {
  let start = self.at
  while !self.at_end() {
    self.at += 1
  }
  @utf8.decode_lossy(self.data[start:self.at])
}
