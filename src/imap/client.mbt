// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Where the session stands (RFC 9051 section 3).
#derive(Eq, Debug)
pub(all) enum State {
  NotAuthenticated
  Authenticated
  Selected(String)
  Logout
}

///|
pub extend State with Eq::{equal, not_equal}

///|
pub extend State with Debug::{to_repr}

///|
/// What `Client::feed` reports: an untagged response, the completion of the
/// command with that tag number, or a SASL mechanism refusing the server.
///
/// `Sasl` during the exchange means the client has sent `*` to cancel, and the
/// tagged `BAD` that answers it follows. `Sasl` in place of the tagged `OK`
/// means the server claimed success without the proof the mechanism needs:
/// the session is not to be trusted.
#derive(Eq, Debug)
pub(all) enum Event {
  Data(Response)
  Done(Int32, Status, Code?, String)
  Sasl(@sasl.Refused)
}

///|
pub extend Event with Eq::{equal, not_equal}

///|
pub extend Event with Debug::{to_repr}

///|
/// What a command's completion does to the session.
priv enum Effect {
  Plain
  Login
  Select(String)
  Deselect
  StartTls
  Idle
  Logout
}

///|
/// A command queued or written, waiting for its completion.
priv struct Pending {
  tag : Int32
  head : Bytes
  mut tail : Bytes?
  effect : Effect
  pipeline : Bool
  mechanism : &@sasl.Mechanism?
  mut initial : Bytes?
}

///|
/// An IMAP4rev2 client (RFC 9051) with no I/O, which also speaks to IMAP4rev1
/// servers (RFC 3501): commands go into a queue and each returns its tag
/// number, `next_write` gives the octets to send, and `feed` takes what the
/// server sent and reports each response.
///
/// UID commands and the read-only `CAPABILITY`, `LIST`, `STATUS` and
/// `NAMESPACE` go out together; any other command waits until those before it
/// are complete, so sequence numbers never shift under a pipelined command
/// (RFC 9051 section 5.5). A literal goes without waiting for the server when
/// it announced `LITERAL+`, or `LITERAL-` or IMAP4rev2 and the literal is at
/// most 4096 octets (RFC 7888).
///
/// Mailbox names are UTF-8. Toward a server that announced neither `IMAP4rev2`
/// nor an enabled `UTF8=ACCEPT`, they are written, and read back from `LIST`
/// and `STATUS`, in modified UTF-7 (RFC 3501 section 5.1.3).
struct Client {
  limits : Limits
  mut buffer : Bytes
  mut at : Int32
  queue : Array[Pending]
  waiting : Array[Pending]
  urgent : Buffer
  mut next_tag : Int32
  mut greeted : Bool
  mut state : State
  mut planned : State
  mut capabilities : Array[String]
  mut utf8 : Bool
  mut idling : Int32?
}

///|
pub fn Client::new(limits~ : Limits = limits) -> Client {
  {
    limits,
    buffer: b"",
    at: 0,
    queue: [],
    waiting: [],
    urgent: Buffer(),
    next_tag: 1,
    greeted: false,
    state: NotAuthenticated,
    planned: NotAuthenticated,
    capabilities: [],
    utf8: false,
    idling: None,
  }
}

///|
/// The capabilities the server announced last, in upper case.
pub fn Client::capabilities(self : Client) -> Array[String] {
  self.capabilities.copy()
}

///|
/// How many responses the client still expects: the greeting until it
/// arrives, and the completion of every command queued or sent. A transport
/// reads until it is zero.
pub fn Client::pending(self : Client) -> Int32 {
  (if self.greeted { 0 } else { 1 }) +
  self.queue.length() +
  self.waiting.length()
}

///|
/// Whether the server announced `name`.
pub fn Client::has(self : Client, name : String) -> Bool {
  self.capabilities.contains(name.to_upper())
}

///|
/// The session state as of the responses fed so far.
pub fn Client::state(self : Client) -> State {
  self.state
}

///|
fn Client::rev2(self : Client) -> Bool {
  self.has("IMAP4rev2")
}

///|
fn Client::enqueue(
  self : Client,
  command : String,
  effect~ : Effect = Plain,
  pipeline~ : Bool = false,
  literal? : BytesView,
  after~ : String = "",
  mechanism? : &@sasl.Mechanism,
  initial? : Bytes,
) -> Int32 {
  let tag = self.next_tag
  self.next_tag += 1
  let head = Buffer()
  head.write_bytesview(@utf8.encode(tag_of(tag) + " " + command))
  let mut tail = None
  match literal {
    None => head.write_bytesview(b"\r\n")
    Some(data) => {
      let rest = Buffer()
      rest.write_bytesview(data)
      rest.write_bytesview(@utf8.encode(after + "\r\n"))
      let quick = self.has("LITERAL+") ||
        ((self.has("LITERAL-") || self.rev2()) && data.length() <= 4096)
      if quick {
        head.write_bytesview(
          @utf8.encode(" {" + data.length().to_string() + "+}\r\n"),
        )
        head.write_bytesview(rest.to_bytes())
      } else {
        head.write_bytesview(
          @utf8.encode(" {" + data.length().to_string() + "}\r\n"),
        )
        tail = Some(rest.to_bytes())
      }
    }
  }
  self.queue.push({
    tag,
    head: head.to_bytes(),
    tail,
    effect,
    pipeline,
    mechanism,
    initial,
  })
  tag
}

///|
fn Client::expect(self : Client, allowed : Array[String]) -> Unit raise Refused {
  let now = match self.planned {
    NotAuthenticated => "not authenticated"
    Authenticated => "authenticated"
    Selected(_) => "selected"
    Logout => "logout"
  }
  if !allowed.contains(now) {
    raise Order("not allowed in the " + now + " state")
  }
}

///|
fn Client::needs(self : Client, name : String) -> Unit raise Refused {
  if !self.rev2() && !self.has(name) {
    raise Unsupported(name)
  }
}

///|
fn Client::name(self : Client, mailbox : String) -> String raise Refused {
  if self.utf8 || self.rev2() {
    quoted(mailbox)
  } else {
    quoted(encode_utf7(mailbox))
  }
}

///|
pub fn Client::capability(self : Client) -> Int32 {
  self.enqueue("CAPABILITY", pipeline=true)
}

///|
pub fn Client::noop(self : Client) -> Int32 {
  self.enqueue("NOOP")
}

///|
pub fn Client::logout(self : Client) -> Int32 {
  self.planned = Logout
  self.enqueue("LOGOUT", effect=Logout)
}

///|
/// Ask to start TLS. After the `OK` the caller upgrades the transport; the
/// client has then forgotten the capabilities and wants a fresh `capability`.
pub fn Client::starttls(self : Client) -> Int32 raise Refused {
  self.expect(["not authenticated"])
  if !self.has("STARTTLS") {
    raise Unsupported("STARTTLS")
  }
  self.enqueue("STARTTLS", effect=StartTls)
}

///|
pub fn Client::login(
  self : Client,
  user : String,
  password : String,
) -> Int32 raise Refused {
  self.expect(["not authenticated"])
  if self.has("LOGINDISABLED") {
    raise Unsupported("LOGIN")
  }
  self.planned = Authenticated
  self.enqueue("LOGIN " + quoted(user) + " " + quoted(password), effect=Login)
}

///|
/// SASL authentication. The first response rides on the command line when the
/// server takes it there (`SASL-IR`, RFC 4959, part of IMAP4rev2), else it
/// answers the first `+`; every other `+` gets the mechanism's next step.
pub fn Client::authenticate(
  self : Client,
  mechanism : &@sasl.Mechanism,
) -> Int32 raise Refused {
  self.expect(["not authenticated"])
  let name = mechanism.name()
  if !self.has("AUTH=" + name) {
    raise Unsupported("AUTH=" + name)
  }
  self.planned = Authenticated
  let command = "AUTHENTICATE " + name
  match mechanism.start() {
    Some(data) if self.rev2() || self.has("SASL-IR") => {
      let encoded = if data.is_empty() { "=" } else { @base64.encode(data[:]) }
      self.enqueue(command + " " + encoded, effect=Login, mechanism~)
    }
    first => self.enqueue(command, effect=Login, mechanism~, initial?=first)
  }
}

///|
/// Turn on extensions (RFC 5161), such as `UTF8=ACCEPT` or `CONDSTORE`.
pub fn Client::enable(
  self : Client,
  extensions : Array[String],
) -> Int32 raise Refused {
  self.expect(["authenticated"])
  self.needs("ENABLE")
  self.enqueue("ENABLE " + extensions.join(" "))
}

///|
/// `ID` (RFC 2971): say who this client is.
///
/// Servers that care about it do not ask politely. 163 and 126 answer `SELECT`
/// with "Unsafe Login" until they have heard it, so a client can authenticate
/// successfully and then find every mailbox shut; the failure looks like a
/// permissions problem rather than a missing sentence. The pairs are the fields
/// the RFC names: `name`, `version`, `vendor`, and optionally `support-url` and
/// `address`.
pub fn Client::id(
  self : Client,
  fields : Array[(String, String)],
) -> Int32 raise Refused {
  self.expect(["authenticated", "selected"])
  self.needs("ID")
  let mut line = "ID ("
  let mut first = true
  for pair in fields {
    if !first {
      line = line + " "
    }
    first = false
    line = line + quoted(pair.0) + " " + quoted(pair.1)
  }
  line = line + ")"
  self.enqueue(line)
}

///|
/// Open a mailbox read-write. `condstore` asks for mod-sequences on it
/// (RFC 7162).
pub fn Client::select(
  self : Client,
  mailbox : String,
  condstore~ : Bool = false,
) -> Int32 raise Refused {
  self.open("SELECT", mailbox, condstore)
}
