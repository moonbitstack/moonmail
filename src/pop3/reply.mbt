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
/// - `line`: the longest status line, CRLF excluded; Python `poplib`'s
///   `_MAXLINE`. A line of a message is not held to it.
/// - `message`: the largest multi-line response, which is how a message
///   arrives; 150 MB, the largest message Exchange Online lets an
///   administrator allow.
#derive(Eq, Debug)
pub(all) struct Limits {
  line : Int32
  message : Int32
}

///|
pub extend Limits with Eq::{equal, not_equal}

///|
pub extend Limits with Debug::{to_repr}

///|
pub let limits : Limits = { line: 2048, message: 157286400, }

///|
pub fn Limits::new(
  line~ : Int32 = limits.line,
  message~ : Int32 = limits.message,
) -> Limits {
  { line, message, }
}

///|
/// Where the session stands (RFC 1939 section 3).
#derive(Eq, Debug)
pub(all) enum State {
  Authorization
  Transaction
  Update
}

///|
pub extend State with Eq::{equal, not_equal}

///|
pub extend State with Debug::{to_repr}

///|
/// The command a reply answers. `Greeting` is the server's opening.
#derive(Eq, Debug)
pub(all) enum Command {
  Greeting
  User(String)
  Pass
  Apop(String)
  Auth(String)
  Stls
  Capa
  Stat
  List(Int32?)
  Uidl(Int32?)
  Retr(Int32)
  Top(Int32, Int32)
  Dele(Int32)
  Rset
  Noop
  Quit
}

///|
pub extend Command with Eq::{equal, not_equal}

///|
pub extend Command with Debug::{to_repr}

///|
/// A reply, read by the shape its command gives it. `Err` is any `-ERR`;
/// `Listing` and `Uids` answer `LIST` and `UIDL` for one message or all;
/// `Content` is a message or its top, dot-unstuffed, CRLF line ends kept.
#derive(Eq, Debug)
pub(all) enum Reply {
  Greeting(text~ : String, timestamp~ : String?)
  Ok(String)
  Err(String)
  Stat(count~ : Int32, size~ : Int64)
  Listing(Array[(Int32, Int64)])
  Uids(Array[(Int32, String)])
  Content(Bytes)
  Capabilities(Array[String])
}

///|
pub extend Reply with Eq::{equal, not_equal}

///|
pub extend Reply with Debug::{to_repr}

///|
/// What `Client::feed` reports: each reply with the command it answers, or a
/// SASL mechanism refusing the server. `Sasl` during the exchange means `*`
/// has gone out to cancel it; in place of the `+OK` it means the server
/// claimed success without the proof the mechanism needs.
#derive(Eq, Debug)
pub(all) enum Event {
  Reply(Command, Reply)
  Sasl(@sasl.Refused)
}

///|
pub extend Event with Eq::{equal, not_equal}

///|
pub extend Event with Debug::{to_repr}

///|
priv struct Pending {
  command : Command
  line : Bytes
  barrier : Bool
  multiline : Bool
  mechanism : &@sasl.Mechanism?
}

///|
/// A POP3 client (RFC 1939, RFC 2449, RFC 5034, RFC 2595) with no I/O:
/// commands go into a queue, `next_write` gives the octets to send, and
/// `feed` takes what the server sent and reports each reply.
///
/// Without `PIPELINING` one command goes out at a time; with it, commands go
/// out together up to one that changes the state (`USER`, `PASS`, `APOP`,
/// `AUTH`, `STLS`, `QUIT`).
struct Client {
  limits : Limits
  mut data : Bytes
  mut at : Int32
  queue : Array[Pending]
  waiting : Array[Pending]
  urgent : Buffer
  content : Buffer
  mut reading : Bool
  mut greeted : Bool
  mut timestamp : String?
  mut state : State
  mut planned : State
  mut capabilities : Array[String]
}

///|
pub fn Client::new(limits~ : Limits = limits) -> Client {
  {
    limits,
    data: b"",
    at: 0,
    queue: [],
    waiting: [],
    urgent: Buffer(),
    content: Buffer(),
    reading: false,
    greeted: false,
    timestamp: None,
    state: Authorization,
    planned: Authorization,
    capabilities: [],
  }
}

///|
/// The session state as of the replies fed so far.
pub fn Client::state(self : Client) -> State {
  self.state
}

///|
/// The capabilities the last `CAPA` reply listed, each line as written.
pub fn Client::capabilities(self : Client) -> Array[String] {
  self.capabilities.copy()
}

///|
/// Whether the last `CAPA` reply listed `name`, the first word of a line.
pub fn Client::has(self : Client, name : String) -> Bool {
  let wanted = name.to_upper()
  self.capabilities.any(line => {
    match line.find(" ") {
      Some(i) => line[:i].to_upper() == wanted[:]
      None => line.to_upper() == wanted
    }
  })
}

///|
/// How many replies the client still expects: the greeting until it arrives,
/// and one for every command queued or sent.
pub fn Client::pending(self : Client) -> Int32 {
  (if self.greeted { 0 } else { 1 }) +
  self.queue.length() +
  self.waiting.length()
}

///|
fn Client::enqueue(
  self : Client,
  command : Command,
  line : String,
  barrier~ : Bool = false,
  multiline~ : Bool = false,
  mechanism? : &@sasl.Mechanism,
) -> Unit {
  self.queue.push({
    command,
    line: @utf8.encode(line + "\r\n"),
    barrier,
    multiline,
    mechanism,
  })
}

///|
fn Client::expect(self : Client, wanted : State) -> Unit raise Refused {
  if self.planned != wanted {
    let name = match wanted {
      Authorization => "authorization"
      Transaction => "transaction"
      Update => "update"
    }
    raise Order("only in the " + name + " state")
  }
}

///|
pub fn Client::user(self : Client, name : String) -> Unit raise Refused {
  self.expect(Authorization)
  argument(name)
  self.enqueue(User(name), "USER " + name, barrier=true)
}

///|
/// The password after `user`; on success the session enters the transaction
/// state.
pub fn Client::pass(self : Client, password : String) -> Unit raise Refused {
  self.expect(Authorization)
  argument(password)
  self.planned = Transaction
  self.enqueue(Pass, "PASS " + password, barrier=true)
}

///|
/// APOP (RFC 1939 section 7): the user name and the MD5 of the greeting's
/// timestamp and the shared secret, so the secret never crosses. Needs a
/// greeting that carried a timestamp.
pub fn Client::apop(
  self : Client,
  name : String,
  secret : String,
) -> Unit raise Refused {
  self.expect(Authorization)
  argument(name)
  guard self.timestamp is Some(stamp) else { raise Unsupported("APOP") }
  let digest = @md5.hash(@utf8.encode(stamp + secret)[:])
  self.planned = Transaction
  self.enqueue(Apop(name), "APOP " + name + " " + hex(digest[:]), barrier=true)
}

///|
/// SASL authentication (RFC 5034). The first response rides on the command
/// line, `=` when empty; each `+` challenge gets the mechanism's next step.
pub fn Client::auth(
  self : Client,
  mechanism : &@sasl.Mechanism,
) -> Unit raise Refused {
  self.expect(Authorization)
  let name = mechanism.name()
  let line = match mechanism.start() {
    None => "AUTH " + name
    Some(data) if data.is_empty() => "AUTH " + name + " ="
    Some(data) => "AUTH " + name + " " + @base64.encode(data[:])
  }
  self.planned = Transaction
  self.enqueue(Auth(name), line, barrier=true, mechanism~)
}

///|
/// Ask to start TLS (RFC 2595). After the `+OK` the caller upgrades the
/// transport; the client has then forgotten the capabilities.
pub fn Client::stls(self : Client) -> Unit raise Refused {
  self.expect(Authorization)
  if !self.capabilities.is_empty() && !self.has("STLS") {
    raise Unsupported("STLS")
  }
  self.enqueue(Stls, "STLS", barrier=true)
}

///|
/// Ask for the capabilities (RFC 2449); allowed in any state.
pub fn Client::capa(self : Client) -> Unit {
  self.enqueue(Capa, "CAPA", multiline=true)
}

///|
pub fn Client::stat(self : Client) -> Unit raise Refused {
  self.expect(Transaction)
  self.enqueue(Stat, "STAT")
}
