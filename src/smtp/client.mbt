// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// What a message body is, as `BODY=` declares it (RFC 6152, RFC 3030).
#derive(Eq, Debug)
pub(all) enum Body {
  SevenBit
  EightBit
  Binary
}

///|
pub extend Body with Eq::{equal, not_equal}

///|
pub extend Body with Debug::{to_repr}

///|
/// How much of a bounced message a delivery status notification returns
/// (RFC 3461 `RET=`).
#derive(Eq, Debug)
pub(all) enum Ret {
  Full
  Headers
}

///|
pub extend Ret with Eq::{equal, not_equal}

///|
pub extend Ret with Debug::{to_repr}

///|
/// When a recipient wants a delivery status notification (RFC 3461
/// `NOTIFY=`). An empty list asks for none.
#derive(Eq, Debug)
pub(all) enum Notify {
  Success
  Failure
  Delay
}

///|
pub extend Notify with Eq::{equal, not_equal}

///|
pub extend Notify with Debug::{to_repr}

///|
/// The command a reply answers. `Greeting` is the server's opening, or a reply
/// it sent unprompted, such as a `421` before it closes. `Delivery` is one of
/// the per-recipient replies LMTP sends after the message.
#derive(Eq, Debug)
pub(all) enum Command {
  Greeting
  Hello(String)
  StartTls
  Auth(String)
  Mail(String)
  Rcpt(String)
  Data
  Bdat(Int32)
  Delivery(String)
  Rset
  Noop
  Vrfy(String)
  Expn(String)
  Help
  Quit
}

///|
pub extend Command with Eq::{equal, not_equal}

///|
pub extend Command with Debug::{to_repr}

///|
/// What `Client::feed` reports: each final reply with the command it answers,
/// or a SASL mechanism refusing the server. The intermediate `334` and `354`
/// replies are answered inside the client.
///
/// `Sasl` after a challenge means the client has sent `*` to cancel, and the
/// server's reply to that follows as `Reply(Auth(_), _)`. `Sasl` in place of a
/// `235` means the server claimed success without the proof the mechanism
/// needs, as SCRAM's signature: the session is not to be trusted.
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
/// RFC 5321 section 4.5.3.1.4: the longest command line, CRLF included, that
/// every server takes. An `AUTH` whose first response would pass it sends the
/// response after the first challenge instead (RFC 4954 section 4).
let command_line = 512

///|
/// One mail transaction as the client issued it.
priv struct Txn {
  utf8 : Bool
  binary : Bool
  mut recipients : Int32
  accepted : Array[String]
}

///|
/// A command queued or written, waiting for its final reply.
priv struct Pending {
  command : Command
  line : Bytes
  barrier : Bool
  txn : Txn?
  mechanism : &@sasl.Mechanism?
  mut initial : Bytes?
  mut body : Bytes?
  last : Bool
}

///|
priv enum Hello {
  Unsent
  Sent
  Done
}

///|
/// An SMTP or LMTP client with no I/O: commands go into a queue, `next_write`
/// gives the octets to send, and `feed` takes what the server sent back and
/// reports each reply.
///
/// Without `PIPELINING` one command goes out at a time; with it the client
/// sends commands in groups as RFC 2920 allows, ending a group at `EHLO`,
/// `DATA`, `AUTH`, `STARTTLS`, `NOOP`, `VRFY`, `EXPN` or `QUIT`. A command that
/// needs an extension the server did not announce, or that is out of sequence,
/// is refused when it is queued.
struct Client {
  lmtp : Bool
  limits : Limits
  inbox : Inbox
  queue : Array[Pending]
  waiting : Array[Pending]
  urgent : Buffer
  mut barrier : Bool
  mut greeted : Bool
  mut hello : Hello
  mut extensions : Map[String, String]
  mut txn : Txn?
  partial : Array[String]
  mut code : Int32
}

///|
/// A client for SMTP, or for LMTP (RFC 2033) when `lmtp` is set: `ehlo` then
/// sends `LHLO`, and the message gets one reply per accepted recipient.
pub fn Client::new(lmtp~ : Bool = false, limits~ : Limits = limits) -> Client {
  {
    lmtp,
    limits,
    inbox: Inbox::new(),
    queue: [],
    waiting: [],
    urgent: Buffer(),
    barrier: false,
    greeted: false,
    hello: Unsent,
    extensions: Map([]),
    txn: None,
    partial: [],
    code: 0,
  }
}

///|
/// The extensions the last `EHLO` reply announced: each keyword in upper case
/// and the parameters after it.
pub fn Client::extensions(self : Client) -> Map[String, String] {
  self.extensions.copy()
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
/// Whether the last `EHLO` reply announced the extension `name`.
pub fn Client::has(self : Client, name : String) -> Bool {
  self.extensions.contains(name.to_upper())
}

///|
fn Client::enqueue(
  self : Client,
  command : Command,
  line : String,
  barrier~ : Bool,
  payload? : BytesView,
  body? : Bytes,
  mechanism? : &@sasl.Mechanism,
  initial? : Bytes,
  last~ : Bool = false,
) -> Unit {
  let out = Buffer()
  out.write_bytesview(@utf8.encode(line + "\r\n"))
  if payload is Some(data) {
    out.write_bytesview(data)
  }
  self.queue.push({
    command,
    line: out.to_bytes(),
    barrier,
    txn: self.txn,
    mechanism,
    initial,
    body,
    last,
  })
}

///|
/// Greet the server and ask for its extensions (`LHLO` under LMTP). The reply
/// replaces what `extensions` reports and ends any open transaction.
pub fn Client::ehlo(self : Client, domain : String) -> Unit raise Refused {
  argument(domain)
  let verb = if self.lmtp { "LHLO " } else { "EHLO " }
  self.enqueue(Hello(domain), verb + domain, barrier=true)
  self.hello = Sent
  self.txn = None
}

///|
/// Greet the server the RFC 821 way, without extensions. LMTP has no `HELO`.
pub fn Client::helo(self : Client, domain : String) -> Unit raise Refused {
  if self.lmtp {
    raise Order("LMTP greets with LHLO")
  }
  argument(domain)
  self.enqueue(Hello(domain), "HELO " + domain, barrier=true)
  self.hello = Sent
  self.txn = None
}

///|
/// Ask to start TLS (RFC 3207). After the `220` the caller upgrades the
/// transport; the client has then forgotten the extensions and wants a fresh
/// `ehlo`.
pub fn Client::starttls(self : Client) -> Unit raise Refused {
  self.require("STARTTLS")
  self.enqueue(StartTls, "STARTTLS", barrier=true)
}

///|
/// Authenticate with SASL (RFC 4954). The mechanism's first response rides on
/// the command line, `=` when it is empty, unless the line would grow past 512
/// octets; each `334` challenge is answered with its next step.
pub fn Client::auth(
  self : Client,
  mechanism : &@sasl.Mechanism,
) -> Unit raise Refused {
  self.require("AUTH")
  let name = mechanism.name()
  let offered = self.extensions
    .get("AUTH")
    .unwrap_or("")
    .split(" ")
    .any(m => m.to_upper().to_owned() == name.to_upper())
  if !offered {
    raise Unsupported("AUTH " + name)
  }
  if self.txn is Some(_) {
    raise Order("AUTH is not allowed inside a mail transaction")
  }
  match mechanism.start() {
    None => self.enqueue(Auth(name), "AUTH " + name, barrier=true, mechanism~)
    Some(data) => {
      let encoded = if data.is_empty() { "=" } else { @base64.encode(data[:]) }
      let line = "AUTH " + name + " " + encoded
      if line.length() + 2 <= command_line {
        self.enqueue(Auth(name), line, barrier=true, mechanism~)
      } else {
        self.enqueue(
          Auth(name),
          "AUTH " + name,
          barrier=true,
          mechanism~,
          initial=data,
        )
      }
    }
  }
}
