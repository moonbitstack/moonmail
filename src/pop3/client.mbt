// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// The size of one message, or of every message when `message` is not given.
pub fn Client::list(self : Client, message? : Int32) -> Unit raise Refused {
  self.expect(Transaction)
  match message {
    Some(n) => self.enqueue(List(Some(n)), "LIST " + n.to_string())
    None => self.enqueue(List(None), "LIST", multiline=true)
  }
}

///|
/// The unique id of one message, or of every message (RFC 1939 section 7).
pub fn Client::uidl(self : Client, message? : Int32) -> Unit raise Refused {
  self.expect(Transaction)
  match message {
    Some(n) => self.enqueue(Uidl(Some(n)), "UIDL " + n.to_string())
    None => self.enqueue(Uidl(None), "UIDL", multiline=true)
  }
}

///|
pub fn Client::retr(self : Client, message : Int32) -> Unit raise Refused {
  self.expect(Transaction)
  self.enqueue(Retr(message), "RETR " + message.to_string(), multiline=true)
}

///|
/// The header of a message and its first `lines` body lines.
pub fn Client::top(
  self : Client,
  message : Int32,
  lines : Int32,
) -> Unit raise Refused {
  self.expect(Transaction)
  self.enqueue(
    Top(message, lines),
    "TOP " + message.to_string() + " " + lines.to_string(),
    multiline=true,
  )
}

///|
pub fn Client::dele(self : Client, message : Int32) -> Unit raise Refused {
  self.expect(Transaction)
  self.enqueue(Dele(message), "DELE " + message.to_string())
}

///|
pub fn Client::rset(self : Client) -> Unit raise Refused {
  self.expect(Transaction)
  self.enqueue(Rset, "RSET")
}

///|
pub fn Client::noop(self : Client) -> Unit raise Refused {
  self.expect(Transaction)
  self.enqueue(Noop, "NOOP")
}

///|
/// End the session; in the transaction state the server then removes what
/// `dele` marked.
pub fn Client::quit(self : Client) -> Unit {
  self.enqueue(Quit, "QUIT", barrier=true)
}

///|
/// The octets to send now, if any. Nothing goes out before the greeting.
pub fn Client::next_write(self : Client) -> Bytes? {
  let out = Buffer()
  out.write_bytesview(self.urgent.to_bytes())
  self.urgent.reset()
  if self.greeted {
    let pipelining = self.has("PIPELINING")
    while self.queue is [next, ..] {
      let blocked = self.waiting.length() > 0 &&
        (!pipelining || next.barrier || self.waiting.iter().any(p => p.barrier))
      if blocked {
        break
      }
      let _ = self.queue.remove(0)
      out.write_bytesview(next.line)
      self.waiting.push(next)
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
  let joined = Buffer()
  joined.write_bytesview(self.data[self.at:])
  joined.write_bytesview(data)
  self.data = joined.to_bytes()
  self.at = 0
  let events = []
  while self.line() is Some(line) {
    if self.reading {
      self.content_line(line, events)
    } else {
      self.status_line(line, events)
    }
  }
  events
}

///|
/// The next line, CRLF or LF included.
///
/// The line limit is for a status line, which the protocol does bound. A line
/// of a multi-line response is message content and has no length of its own:
/// `message` bounds that instead, so a letter written as one long line — a
/// minified page, a base64 part nobody wrapped — still arrives.
fn Client::line(self : Client) -> BytesView? raise Refused {
  let mut end = self.at
  while end < self.data.length() && self.data[end] != b'\n' {
    end += 1
  }
  let got = end - self.at
  if !self.reading && got > self.limits.line + 1 {
    raise Exceeded(limit=self.limits.line, got~)
  }
  if end == self.data.length() {
    return None
  }
  let start = self.at
  self.at = end + 1
  Some(self.data[start:end + 1])
}

///|
fn Client::status_line(
  self : Client,
  raw : BytesView,
  events : Array[Event],
) -> Unit raise Refused {
  let line = @utf8.decode_lossy(trim_eol(raw))
  if !self.greeted {
    self.greeted = true
    if line.has_prefix("+OK") {
      let text = rest(line, 3)
      self.timestamp = stamp_of(text)
      events.push(Reply(Greeting, Greeting(text~, timestamp=self.timestamp)))
    } else {
      events.push(Reply(Greeting, Err(rest(line, 4))))
    }
    return
  }
  guard self.waiting is [front, ..] else {
    raise Malformed("a reply nobody asked for: " + line)
  }
  if line.has_prefix("+ ") || line == "+" {
    guard front.mechanism is Some(mechanism) else {
      raise Malformed("a continuation nobody asked for")
    }
    let answer = @sasl.respond(mechanism, rest(line, 1)) catch {
      refused => {
        events.push(Sasl(refused))
        "*"
      }
    }
    self.urgent.write_bytesview(@utf8.encode(answer + "\r\n"))
    return
  }
  let ok = if line.has_prefix("+OK") {
    true
  } else if line.has_prefix("-ERR") {
    false
  } else {
    raise Malformed("a status line opens with +OK or -ERR: " + line)
  }
  if ok && front.multiline {
    self.reading = true
    self.content.reset()
    return
  }
  let _ = self.waiting.remove(0)
  let text = if ok { rest(line, 3) } else { rest(line, 4) }
  if !ok {
    self.failed(front.command)
    events.push(Reply(front.command, Err(text)))
    return
  }
  let reply : Reply = match front.command {
    Stat =>
      match words(text) {
        [count, size, ..] =>
          Stat(count=number(count).to_int(), size=number(size))
        _ => raise Malformed("STAT gives a count and a size: " + text)
      }
    List(Some(_)) =>
      match words(text) {
        [n, size, ..] => Listing([(number(n).to_int(), number(size))])
        _ => raise Malformed("LIST gives a number and a size: " + text)
      }
    Uidl(Some(_)) =>
      match words(text) {
        [n, uid, ..] => Uids([(number(n).to_int(), uid.to_owned())])
        _ => raise Malformed("UIDL gives a number and an id: " + text)
      }
    _ => Ok(text)
  }
  match front.command {
    Pass | Apop(_) | Auth(_) => {
      self.state = Transaction
      if front.mechanism is Some(mechanism) {
        mechanism.finish() catch {
          refused => {
            events.push(Sasl(refused))
            return
          }
        }
      }
    }
    Stls => {
      self.capabilities = []
      // What followed the +OK in the clear was not protected (RFC 2595
      // section 4).
      self.at = self.data.length()
    }
    Quit => self.state = Update
    _ => ()
  }
  events.push(Reply(front.command, reply))
}

///|
/// A failed login leaves the session where it was.
fn Client::failed(self : Client, command : Command) -> Unit {
  if command is (Pass | Apop(_) | Auth(_)) {
    self.planned = self.state
  }
}

///|
fn Client::content_line(
  self : Client,
  raw : BytesView,
  events : Array[Event],
) -> Unit raise Refused {
  let body = trim_eol(raw)
  if body.length() == 1 && body[0] == b'.' {
    self.reading = false
    let front = self.waiting.remove(0)
    let data = self.content.to_bytes()
    self.content.reset()
    events.push(Reply(front.command, self.multi(front.command, data)))
    return
  }
  let line = if body.length() > 0 && body[0] == b'.' { raw[1:] } else { raw }
  if self.content.length() + line.length() > self.limits.message {
    raise Exceeded(
      limit=self.limits.message,
      got=self.content.length() + line.length(),
    )
  }
  self.content.write_bytesview(line)
}

///|
fn Client::multi(
  self : Client,
  command : Command,
  data : Bytes,
) -> Reply raise Refused {
  let lines = () => {
    @utf8.decode_lossy(data[:])
    .split("\n")
    .map(l => l.trim_end(chars="\r"))
    .filter(l => !l.is_empty())
    .to_array()
  }
  match command {
    Capa => {
      let list = lines().map(l => l.to_owned())
      self.capabilities = list
      Capabilities(list)
    }
    List(None) =>
      Listing(
        lines().map(l => {
          match words(l) {
            [n, size, ..] => (number(n).to_int(), number(size))
            _ => raise Malformed("a LIST line gives a number and a size")
          }
        }),
      )
    Uidl(None) =>
      Uids(
        lines().map(l => {
          match words(l) {
            [n, uid, ..] => (number(n).to_int(), uid.to_owned())
            _ => raise Malformed("a UIDL line gives a number and an id")
          }
        }),
      )
    _ => Content(data)
  }
}

///|
fn trim_eol(line : BytesView) -> BytesView {
  let mut end = line.length()
  if end > 0 && line[end - 1] == b'\n' {
    end -= 1
  }
  if end > 0 && line[end - 1] == b'\r' {
    end -= 1
  }
  line[:end]
}

///|
/// The text after a status word and the space that follows it.
fn rest(line : String, skip : Int32) -> String {
  if line.length() > skip + 1 {
    line[skip + 1:].to_owned()
  } else {
    ""
  }
}

///|
/// The `<...>` timestamp an APOP-capable greeting carries.
fn stamp_of(text : String) -> String? {
  guard text.find("<") is Some(open) && text[open:].find(">") is Some(close) else {
    None
  }
  Some(text[open:open + close + 1].to_owned())
}

///|
fn words(text : StringView) -> Array[StringView] {
  text.split(" ").filter(w => !w.is_empty()).to_array()
}
