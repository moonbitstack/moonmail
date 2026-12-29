// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Open a mail transaction (`MAIL FROM`). `from` is the reverse path, empty for
/// a bounce. The parameters each need the extension that defines them:
/// `size` needs `SIZE` (RFC 1870) and must not pass the size the server
/// announced; `body` needs `8BITMIME` (RFC 6152), and `BINARYMIME` with
/// `CHUNKING` for `Binary` (RFC 3030); `utf8` needs `SMTPUTF8` (RFC 6531) and
/// is what lets the addresses be non-ASCII; `ret` and `envid` need `DSN`
/// (RFC 3461); `auth` needs `AUTH` (RFC 4954 section 5).
pub fn Client::mail(
  self : Client,
  from : String,
  size? : Int32,
  body? : Body,
  utf8~ : Bool = false,
  ret? : Ret,
  envid? : String,
  auth? : String,
) -> Unit raise Refused {
  if self.hello is Unsent {
    raise Order("greet with ehlo or helo first")
  }
  if self.txn is Some(_) {
    raise Order("a transaction is open: send its message or rset")
  }
  path(from)
  if !is_ascii(from) && !utf8 {
    raise Malformed("a non-ASCII address needs utf8")
  }
  let line = StringBuilder()
  line.write_string("MAIL FROM:<" + from + ">")
  if size is Some(n) {
    self.require("SIZE")
    let announced = number(self.extensions.get("SIZE").unwrap_or("")).unwrap_or(
      0,
    )
    if announced > 0 && n > announced {
      raise Exceeded(limit=announced, got=n)
    }
    line.write_string(" SIZE=" + n.to_string())
  }
  match body {
    Some(SevenBit) => {
      self.require("8BITMIME")
      line.write_string(" BODY=7BIT")
    }
    Some(EightBit) => {
      self.require("8BITMIME")
      line.write_string(" BODY=8BITMIME")
    }
    Some(Binary) => {
      self.require("BINARYMIME")
      self.require("CHUNKING")
      line.write_string(" BODY=BINARYMIME")
    }
    None => ()
  }
  if utf8 {
    self.require("SMTPUTF8")
    line.write_string(" SMTPUTF8")
  }
  match ret {
    Some(how) => {
      self.require("DSN")
      line.write_string(
        match how {
          Full => " RET=FULL"
          Headers => " RET=HDRS"
        },
      )
    }
    None => ()
  }
  if envid is Some(id) {
    self.require("DSN")
    line.write_string(" ENVID=" + xtext(id))
  }
  if auth is Some(identity) {
    self.require("AUTH")
    let value = if identity.is_empty() { "<>" } else { xtext(identity) }
    line.write_string(" AUTH=" + value)
  }
  self.txn = Some({
    utf8,
    binary: body is Some(Binary),
    recipients: 0,
    accepted: [],
  })
  self.enqueue(Mail(from), line.to_string(), barrier=false)
}

///|
/// Name a recipient (`RCPT TO`). `notify` and `orcpt` need `DSN` (RFC 3461);
/// `orcpt` is the original recipient, written as `rfc822` or, when it is not
/// ASCII, as `utf-8` (RFC 6533).
pub fn Client::rcpt(
  self : Client,
  to : String,
  notify? : Array[Notify],
  orcpt? : String,
) -> Unit raise Refused {
  guard self.txn is Some(txn) else { raise Order("rcpt needs mail first") }
  path(to)
  if to.is_empty() {
    raise Malformed("a recipient cannot be empty")
  }
  if !is_ascii(to) && !txn.utf8 {
    raise Malformed("a non-ASCII address needs a transaction opened with utf8")
  }
  let line = StringBuilder()
  line.write_string("RCPT TO:<" + to + ">")
  if notify is Some(when) {
    self.require("DSN")
    let names = when.map(n => {
      match n {
        Success => "SUCCESS"
        Failure => "FAILURE"
        Delay => "DELAY"
      }
    })
    let value = if names.is_empty() { "NEVER" } else { names.join(",") }
    line.write_string(" NOTIFY=" + value)
  }
  if orcpt is Some(original) {
    self.require("DSN")
    if is_ascii(original) {
      line.write_string(" ORCPT=rfc822;" + xtext(original))
    } else if txn.utf8 {
      line.write_string(" ORCPT=utf-8;" + utf8_xtext(original))
    } else {
      raise Malformed(
        "a non-ASCII address needs a transaction opened with utf8",
      )
    }
  }
  txn.recipients += 1
  self.enqueue(Rcpt(to), line.to_string(), barrier=false)
}

///|
/// Send the message with `DATA`. It goes out once the server answers `354`,
/// with every line ended by CRLF, a leading dot doubled, and the closing
/// `.` line added. The transaction ends with it.
pub fn Client::data(self : Client, message : BytesView) -> Unit raise Refused {
  guard self.txn is Some(txn) && txn.recipients > 0 else {
    raise Order("data needs at least one rcpt")
  }
  if txn.binary {
    raise Order("a BINARYMIME transaction sends its body with bdat")
  }
  self.enqueue(Data, "DATA", barrier=true, body=stuff(message))
  self.txn = None
}

///|
/// Send one chunk of the message with `BDAT` (RFC 3030), exactly as given.
/// `last` ends the message and the transaction.
pub fn Client::bdat(
  self : Client,
  chunk : BytesView,
  last~ : Bool = false,
) -> Unit raise Refused {
  self.require("CHUNKING")
  guard self.txn is Some(txn) && txn.recipients > 0 else {
    raise Order("bdat needs at least one rcpt")
  }
  let line = "BDAT " +
    chunk.length().to_string() +
    (if last { " LAST" } else { "" })
  self.enqueue(Bdat(chunk.length()), line, barrier=false, payload=chunk, last~)
  if last {
    self.txn = None
  }
}

///|
/// Queue a whole transaction: `MAIL`, a `RCPT` for each recipient and `DATA`.
/// The parameters follow the announced extensions: `SIZE` when the server
/// takes it, `BODY=8BITMIME` when the message holds 8-bit octets, `SMTPUTF8`
/// when an address is not ASCII. The `EHLO` reply must be in.
pub fn Client::send(
  self : Client,
  from : String,
  to : Array[String],
  message : BytesView,
) -> Unit raise Refused {
  guard self.hello is Done else {
    raise Order("the EHLO reply has not arrived")
  }
  if to.is_empty() {
    raise Malformed("send needs at least one recipient")
  }
  let utf8 = !is_ascii(from) || to.any(t => !is_ascii(t))
  if utf8 && !self.has("SMTPUTF8") {
    raise Unsupported("SMTPUTF8")
  }
  let eight = message.iter().any(b => b >= 0x80)
  let body = if eight && self.has("8BITMIME") {
    Some(EightBit)
  } else if eight && !utf8 {
    raise Unsupported("8BITMIME")
  } else {
    None
  }
  let size = if self.has("SIZE") { Some(message.length()) } else { None }
  self.mail(from, size?, body?, utf8~)
  for recipient in to {
    self.rcpt(recipient)
  }
  self.data(message)
}

///|
/// End the open transaction (`RSET`).
pub fn Client::rset(self : Client) -> Unit {
  self.enqueue(Rset, "RSET", barrier=false)
  self.txn = None
}

///|
pub fn Client::noop(self : Client) -> Unit {
  self.enqueue(Noop, "NOOP", barrier=true)
}

///|
/// Ask whether `who` is a user or mailbox here (`VRFY`).
pub fn Client::vrfy(self : Client, who : String) -> Unit raise Refused {
  argument(who)
  self.enqueue(Vrfy(who), "VRFY " + who, barrier=true)
}

///|
/// Ask for the members of the mailing list `list` (`EXPN`).
pub fn Client::expn(self : Client, list : String) -> Unit raise Refused {
  argument(list)
  self.enqueue(Expn(list), "EXPN " + list, barrier=true)
}

///|
pub fn Client::help(self : Client, topic? : String) -> Unit raise Refused {
  match topic {
    Some(word) => {
      argument(word)
      self.enqueue(Help, "HELP " + word, barrier=false)
    }
    None => self.enqueue(Help, "HELP", barrier=false)
  }
}

///|
pub fn Client::quit(self : Client) -> Unit {
  self.enqueue(Quit, "QUIT", barrier=true)
}

///|
/// The octets to send now, if any: continuations the last reply called for,
/// then as many queued commands as pipelining allows. Nothing goes out before
/// the server's greeting.
pub fn Client::next_write(self : Client) -> Bytes? {
  let out = Buffer()
  out.write_bytesview(self.urgent.to_bytes())
  self.urgent.reset()
  if self.greeted {
    let pipelining = self.has("PIPELINING")
    while self.queue.length() > 0 {
      if self.waiting.length() > 0 && (self.barrier || !pipelining) {
        break
      }
      let next = self.queue.remove(0)
      out.write_bytesview(next.line)
      self.waiting.push(next)
      self.barrier = next.barrier
    }
  }
  if out.is_empty() {
    None
  } else {
    Some(out.to_bytes())
  }
}

///|
/// Take octets from the server and report the replies they complete.
pub fn Client::feed(
  self : Client,
  data : BytesView,
) -> Array[Event] raise Refused {
  self.inbox.push(data)
  let events = []
  while true {
    match self.inbox.line(self.limits.line) {
      More => break
      Long(got, ..) => raise Exceeded(limit=self.limits.line, got~)
      Got(line) =>
        if self.reply_line(line) is Some(reply) {
          self.dispatch(reply, events)
        }
    }
  }
  events
}

///|
/// Add one reply line; a whole reply once its last line is in.
fn Client::reply_line(self : Client, line : String) -> Reply? raise Refused {
  if line.length() < 3 {
    raise Malformed("a reply line needs a code: " + line)
  }
  guard number(line[:3]) is Some(code) && code >= 200 && code < 600 else {
    raise Malformed("a reply code is three digits from 200 to 599: " + line)
  }
  let more = line.length() > 3 && line[3] == '-'
  if line.length() > 3 && line[3] != ' ' && !more {
    raise Malformed("a reply code is followed by a space or a hyphen: " + line)
  }
  if self.partial.length() > 0 && self.code != code {
    raise Malformed("a multi-line reply changed its code")
  }
  self.partial.push(if line.length() > 4 { line[4:].to_owned() } else { "" })
  self.code = code
  if more {
    return None
  }
  let reply = { code, lines: self.partial.copy(), }
  self.partial.clear()
  Some(reply)
}
