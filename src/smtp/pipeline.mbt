// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
fn Client::dispatch(
  self : Client,
  reply : Reply,
  events : Array[Event],
) -> Unit {
  if !self.greeted {
    self.greeted = true
    events.push(Reply(Greeting, reply))
    return
  }
  guard self.waiting is [front, ..] else {
    events.push(Reply(Greeting, reply))
    return
  }
  match front.command {
    Auth(_) if reply.code == 334 => {
      let answer = match front.initial {
        Some(data) => {
          front.initial = None
          @base64.encode(data[:])
        }
        None =>
          @sasl.respond(front.mechanism.unwrap(), reply.text()) catch {
            refused => {
              events.push(Sasl(refused))
              "*"
            }
          }
      }
      self.urgent.write_bytesview(@utf8.encode(answer + "\r\n"))
      return
    }
    Data if reply.code == 354 =>
      if front.body is Some(body) {
        front.body = None
        self.urgent.write_bytesview(body)
        return
      }
    _ => ()
  }
  let _ = self.waiting.remove(0)
  let mut command = front.command
  match front.command {
    Hello(_) =>
      if reply.is_ok() {
        self.hello = Done
        // A HELO reply announces nothing.
        self.extensions = if front.line[0] == b'H' {
          Map([])
        } else {
          announced(reply)
        }
      } else {
        self.hello = Unsent
      }
    StartTls =>
      if reply.code == 220 {
        self.hello = Unsent
        self.extensions = Map([])
        self.txn = None
        // What followed the 220 in the clear was not protected; TLS starts
        // from nothing (RFC 3207 section 4.2).
        self.inbox.at = self.inbox.data.length()
      }
    Auth(_) =>
      if reply.code == 235 {
        front.mechanism.unwrap().finish() catch {
          refused => {
            events.push(Sasl(refused))
            return
          }
        }
      }
    Mail(_) =>
      if !reply.is_ok() && self.txn is Some(open) && front.txn is Some(mine) {
        if physical_equal(open, mine) {
          self.txn = None
        }
      }
    Rcpt(to) =>
      if reply.is_ok() && front.txn is Some(txn) {
        txn.accepted.push(to)
      }
    Data =>
      if front.body is Some(_) {
        if !reply.is_ok() && self.txn is None {
          self.txn = front.txn
        }
      } else {
        command = self.deliveries(front, command)
      }
    Bdat(_) => if front.last { command = self.deliveries(front, command) }
    _ => ()
  }
  events.push(Reply(command, reply))
}

///|
/// Under LMTP the reply after the message is the first of one per accepted
/// recipient: name it for that recipient, and expect the others next.
fn Client::deliveries(
  self : Client,
  front : Pending,
  command : Command,
) -> Command {
  guard self.lmtp && front.txn is Some(txn) && txn.accepted is [first, .. rest] else {
    return command
  }
  for i = rest.length() - 1; i >= 0; i = i - 1 {
    self.waiting.insert(0, {
      command: Delivery(rest[i]),
      line: b"",
      barrier: true,
      txn: None,
      mechanism: None,
      initial: None,
      body: None,
      last: false,
    })
  }
  Delivery(first)
}

///|
fn Client::require(self : Client, name : String) -> Unit raise Refused {
  guard self.hello is Done else {
    raise Order("the EHLO reply has not arrived")
  }
  if !self.has(name) {
    raise Unsupported(name)
  }
}

///|
/// The extensions an `EHLO` reply announces, one per line after the first. An
/// old server's `AUTH=` line counts as `AUTH`.
fn announced(reply : Reply) -> Map[String, String] {
  let out = Map([])
  for line in reply.lines[1:] {
    let (keyword, params) = match line.find(" ") {
      Some(i) => (line[:i].to_upper(), line[i + 1:].to_owned())
      None => (line[:].to_upper(), "")
    }
    let keyword = keyword.to_owned()
    if keyword.has_prefix("AUTH=") {
      if !out.contains("AUTH") {
        out["AUTH"] = keyword[5:].to_owned() +
          (if params.is_empty() { "" } else { " " + params })
      }
    } else {
      out[keyword] = params
    }
  }
  out
}

///|
/// The message as `DATA` carries it: every line ended by CRLF whatever ended
/// it, a dot doubled at the start of a line, and the `.` line that closes it.
fn stuff(message : BytesView) -> Bytes {
  let out = Buffer(capacity=message.length() + 16)
  let mut start = true
  let mut i = 0
  while i < message.length() {
    let b = message[i]
    if start && b == b'.' {
      out.write_byte(b'.')
    }
    if b == b'\r' {
      out.write_bytesview(b"\r\n")
      start = true
      if i + 1 < message.length() && message[i + 1] == b'\n' {
        i += 1
      }
    } else if b == b'\n' {
      out.write_bytesview(b"\r\n")
      start = true
    } else {
      out.write_byte(b)
      start = false
    }
    i += 1
  }
  if !start {
    out.write_bytesview(b"\r\n")
  }
  out.write_bytesview(b".\r\n")
  out.to_bytes()
}

///|
/// A command argument: something, and no line break or control character to
/// smuggle a second command in.
fn argument(text : String) -> Unit raise Refused {
  if text.is_empty() || text.iter().any(c => c < ' ' || c == '\u{7F}') {
    raise Malformed("not a command argument: " + text)
  }
}

///|
/// A path for `MAIL` or `RCPT`: no angle bracket and no control character.
fn path(address : String) -> Unit raise Refused {
  if address.iter().any(c => c < ' ' || c == '\u{7F}' || c == '<' || c == '>') {
    raise Malformed("not an address: " + address)
  }
}

///|
/// A decimal count, digits only.
fn number(text : StringView) -> Int32? {
  if text.is_empty() || text.length() > 10 {
    return None
  }
  let mut n = 0L
  for c in text {
    guard c >= '0' && c <= '9' else { return None }
    n = n * 10 + (c.to_int() - '0'.to_int()).to_int64()
  }
  if n > 0x7FFFFFFFL {
    None
  } else {
    Some(n.to_int())
  }
}
