// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
fn Client::dispatch(
  self : Client,
  raw : Raw,
  events : Array[Event],
) -> Unit raise Refused {
  match raw {
    Untagged(response) => {
      if !self.greeted {
        self.greeted = true
        if response is Condition("PREAUTH", _, _) {
          self.state = Authenticated
          self.planned = Authenticated
        }
      }
      self.learn(response)
      events.push(Data(self.decoded(response)))
    }
    Continue(text) => {
      guard self.waiting
        .iter()
        .find_first(p => {
          p.tail is Some(_) || p.mechanism is Some(_) || p.effect is Idle
        })
        is Some(front) else {
        raise Malformed("a continuation nobody asked for")
      }
      match front.tail {
        Some(rest) => {
          front.tail = None
          self.urgent.write_bytesview(rest)
          return
        }
        None => ()
      }
      match (front.mechanism, front.initial) {
        (Some(_), Some(data)) => {
          front.initial = None
          self.urgent.write_bytesview(
            @utf8.encode(@base64.encode(data[:]) + "\r\n"),
          )
        }
        (Some(mechanism), None) => {
          let answer = @sasl.respond(mechanism, text) catch {
            refused => {
              events.push(Sasl(refused))
              "*"
            }
          }
          self.urgent.write_bytesview(@utf8.encode(answer + "\r\n"))
        }
        (None, _) => ()
      }
    }
    Tagged(tag, status, code, text) => {
      guard tag_number(tag) is Some(n) &&
        self.waiting.search_by(p => p.tag == n) is Some(i) else {
        raise Malformed("a completion for a tag nobody sent: " + tag)
      }
      let front = self.waiting.remove(i)
      if code is Some(Capability(list)) {
        self.capabilities = list.map(c => c.to_upper())
      }
      match front.effect {
        Login =>
          if status is Ok {
            self.state = Authenticated
            if front.mechanism is Some(mechanism) {
              mechanism.finish() catch {
                refused => {
                  events.push(Sasl(refused))
                  return
                }
              }
            }
          } else {
            self.planned = NotAuthenticated
          }
        Select(mailbox) =>
          if status is Ok {
            self.state = Selected(mailbox)
          } else {
            self.state = Authenticated
            self.planned = Authenticated
          }
        Deselect => if status is Ok { self.state = Authenticated }
        StartTls =>
          if status is Ok {
            // What followed the OK in the clear was not protected; TLS
            // starts from nothing (RFC 9051 section 6.2.1).
            self.capabilities = []
            self.at = self.buffer.length()
          }
        Idle => self.idling = None
        Logout => self.state = Logout
        Plain => ()
      }
      events.push(Done(n, status, code, text))
    }
  }
}

///|
/// Keep what an untagged response says about the server.
fn Client::learn(self : Client, response : Response) -> Unit {
  match response {
    Capability(list) => self.capabilities = list.map(c => c.to_upper())
    Condition(_, Some(Capability(list)), _) =>
      self.capabilities = list.map(c => c.to_upper())
    Condition("BYE", _, _) => {
      self.state = Logout
      self.planned = Logout
    }
    Enabled(list) =>
      if list.any(e => e.to_upper() == "UTF8=ACCEPT") {
        self.utf8 = true
      }
    _ => ()
  }
}

///|
/// Mailbox names in modified UTF-7 read back as UTF-8.
fn Client::decoded(self : Client, response : Response) -> Response {
  if self.utf8 || self.rev2() {
    return response
  }
  match response {
    List(listing~, flags~, delimiter~, name~, extended~) =>
      List(listing~, flags~, delimiter~, name=decode_utf7(name), extended~)
    Status(name, items) => Status(decode_utf7(name), items)
    other => other
  }
}

///|
fn prefix(uid : Bool) -> String {
  if uid {
    "UID "
  } else {
    ""
  }
}

///|
fn tag_of(n : Int32) -> String {
  let digits = n.to_string()
  "A" +
  "0".repeat(if digits.length() < 4 { 4 - digits.length() } else { 0 }) +
  digits
}

///|
fn tag_number(tag : String) -> Int32? {
  guard tag.has_prefix("A") && number(tag[1:]) is Some(n) && n <= 0x7FFFFFFFL else {
    None
  }
  Some(n.to_int())
}

///|
/// A quoted string; CR and LF cannot be in one.
fn quoted(text : String) -> String raise Refused {
  if text.iter().any(c => c == '\r' || c == '\n' || c == '\u{0}') {
    raise Malformed("a line break or NUL cannot be quoted: " + text)
  }
  "\"" +
  text.replace_all(old="\\", new="\\\\").replace_all(old="\"", new="\\\"") +
  "\""
}
