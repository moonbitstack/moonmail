// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// What a client asks of the server that the application decides. `Rset` and
/// `Quit` are already answered and only tell the application that the
/// transaction, or the session, is over.
///
/// `Auth` carries the mechanism name in upper case and the first response, when
/// the client sent one on the command line; `Response` is the client's answer
/// to a `challenge`. `Mail` and `Rcpt` carry the path and the parameters, each
/// keyword in upper case with its value as written, `None` for a keyword with
/// no value. `Data` is the whole message, dot-unstuffed, or every `BDAT` chunk
/// joined.
#derive(Eq, Debug)
pub(all) enum Request {
  Hello(String, extended~ : Bool)
  StartTls
  Auth(String, Bytes?)
  Response(Bytes)
  Mail(String, Map[String, String?])
  Rcpt(String, Map[String, String?])
  Data(Bytes)
  Vrfy(String)
  Expn(String)
  Rset
  Quit
}

///|
pub extend Request with Eq::{equal, not_equal}

///|
pub extend Request with Debug::{to_repr}

///|
priv enum Phase {
  Commands
  Content
  Chunk(Int32, Bool)
  Sasl
}

///|
/// An SMTP or LMTP server with no I/O. `feed` takes the client's octets,
/// `next` hands out what the application must decide, and `next_write` gives
/// the replies to send.
///
/// The protocol's own answers it gives itself: syntax (`500`, `501`), sequence
/// (`503`), unknown parameters (`555`), lines over `limits.line`, recipients
/// over `limits.recipients` (`452`), messages over `limits.size` (`552`), the
/// `354` before the message and the replies to `NOOP`, `HELP`, `RSET`, `QUIT`
/// and the `BDAT` chunks before the last. Every request `next` returns, except
/// `Rset` and `Quit`, waits for `accept`, `reply` or `challenge`; until it gets
/// one, `next` returns `None`, so pipelined commands are taken one at a time in
/// order. Under LMTP the message is answered once per accepted recipient.
///
/// The `EHLO` reply announces `PIPELINING`, `SIZE`, `8BITMIME`, `BINARYMIME`,
/// `CHUNKING`, `SMTPUTF8`, `DSN` and `ENHANCEDSTATUSCODES`; `STARTTLS` when
/// `starttls` is set and TLS has not started; and `AUTH` with the `auth`
/// mechanisms, which, when `starttls` is set, only once TLS has started, so
/// that no password crosses in clear.
struct Server {
  name : String
  lmtp : Bool
  starttls : Bool
  mechanisms : Array[String]
  limits : Limits
  inbox : Inbox
  out : Buffer
  message : Buffer
  mut phase : Phase
  mut awaiting : Request?
  mut due : Int32
  mut refusal : Reply?
  mut overflow : Bool
  mut skipping : Bool
  mut hello : Bool
  mut tls : Bool
  mut authenticated : Bool
  mut mail : Bool
  mut binary : Bool
  mut utf8 : Bool
  mut recipients : Int32
  mut closed : Bool
}

///|
/// A server that calls itself `name` in its greeting and replies. `greeting`
/// follows the name on the `220` line, `ESMTP` or `LMTP` when not given.
pub fn Server::new(
  name : String,
  lmtp~ : Bool = false,
  starttls~ : Bool = false,
  auth~ : Array[String] = [],
  greeting? : String,
  limits~ : Limits = limits,
) -> Server {
  let server = {
    name,
    lmtp,
    starttls,
    mechanisms: auth.map(m => m.to_upper()),
    limits,
    inbox: Inbox::new(),
    out: Buffer(),
    message: Buffer(),
    phase: Commands,
    awaiting: None,
    due: 0,
    refusal: None,
    overflow: false,
    skipping: false,
    hello: false,
    tls: false,
    authenticated: false,
    mail: false,
    binary: false,
    utf8: false,
    recipients: 0,
    closed: false,
  }
  let text = greeting.unwrap_or(if lmtp { "LMTP" } else { "ESMTP" })
  server.send(220, name + " " + text)
  server
}

///|
/// Take octets from the client.
pub fn Server::feed(self : Server, data : BytesView) -> Unit {
  self.inbox.push(data)
}

///|
/// The replies to send now, if any.
pub fn Server::next_write(self : Server) -> Bytes? {
  if self.out.is_empty() {
    return None
  }
  let out = self.out.to_bytes()
  self.out.reset()
  Some(out)
}

///|
/// Whether the session is over: `QUIT` was answered, or a `421` sent.
pub fn Server::closed(self : Server) -> Bool {
  self.closed
}

///|
/// The next request for the application, or `None` while the octets for one
/// have not arrived or the last one is still unanswered.
pub fn Server::next(self : Server) -> Request? {
  while !self.closed && self.awaiting is None {
    match self.phase {
      Commands => {
        if self.skipping {
          if !self.inbox.skip_line() {
            return None
          }
          self.skipping = false
        }
        match self.inbox.line(self.limits.line) {
          More => return None
          Long(_, complete~) => {
            self.skipping = !complete
            self.send(500, "5.5.2 Line too long")
          }
          Got(line) =>
            if self.command(line) is Some(request) {
              return Some(request)
            }
        }
      }
      Content =>
        match self.inbox.crlf_line() {
          None => return None
          Some(line) =>
            if line == b".\r\n"[:] {
              self.phase = Commands
              if self.finish() is Some(request) {
                return Some(request)
              }
            } else {
              let stuffed = line.length() > 2 && line[0] == b'.'
              self.gather(if stuffed { line[1:] } else { line })
            }
        }
      Chunk(left, last) => {
        let piece = self.inbox.take(left)
        if self.refusal is None {
          self.gather(piece)
        }
        if piece.length() < left {
          self.phase = Chunk(left - piece.length(), last)
          return None
        }
        self.phase = Commands
        match self.refusal {
          Some(reply) => {
            self.refusal = None
            self.out.write_bytesview(reply.encode())
          }
          None =>
            if self.overflow || !last {
              if self.finish_chunk(last) is Some(request) {
                return Some(request)
              }
            } else if self.finish() is Some(request) {
              return Some(request)
            }
        }
      }
      Sasl =>
        match self.inbox.line(self.limits.line) {
          More => return None
          Long(_, complete~) => {
            self.skipping = !complete
            self.phase = Commands
            self.send(500, "5.5.2 Line too long")
          }
          Got(line) =>
            if line == "*" {
              self.phase = Commands
              self.send(501, "5.0.0 Authentication cancelled")
            } else {
              let data = @base64.decode(line[:]) catch {
                _ => {
                  self.phase = Commands
                  self.send(501, "5.5.2 Cannot decode response")
                  continue
                }
              }
              return self.wait(Response(data))
            }
        }
    }
  }
  None
}

///|
/// Give the request in front its usual positive reply.
pub fn Server::accept(self : Server) -> Unit raise Refused {
  guard self.awaiting is Some(request) else {
    raise Order("no request awaits an answer")
  }
  let reply = match request {
    Hello(domain, ..) => Reply::new(250, self.name + " Hello " + domain)
    StartTls => Reply::new(220, "2.0.0 Ready to start TLS")
    Auth(_, _) | Response(_) =>
      Reply::new(235, "2.7.0 Authentication successful")
    Mail(_, _) => Reply::new(250, "2.1.0 Ok")
    Rcpt(_, _) => Reply::new(250, "2.1.5 Ok")
    Data(_) => Reply::new(250, "2.0.0 Ok: queued")
    Vrfy(_) | Expn(_) =>
      Reply::new(
        252, "2.0.0 Cannot verify, but will accept the message and try delivery",
      )
    Rset | Quit => Reply::new(250, "2.0.0 Ok")
  }
  self.answer(request, reply)
}

///|
/// Answer the request in front with `code` and `text`, its lines cut at `\n`.
/// A positive answer to `EHLO` gets the extension lines after `text`.
pub fn Server::reply(
  self : Server,
  code : Int32,
  text : String,
) -> Unit raise Refused {
  guard self.awaiting is Some(request) else {
    raise Order("no request awaits an answer")
  }
  if code < 200 || code > 599 {
    raise Malformed("a reply code is from 200 to 599")
  }
  self.answer(request, Reply::new(code, text))
}

///|
/// Send a SASL challenge (`334`) to the `Auth` or `Response` in front; the
/// client's answer comes back as `Response`.
pub fn Server::challenge(self : Server, data : BytesView) -> Unit raise Refused {
  guard self.awaiting is Some(Auth(_, _) | Response(_)) else {
    raise Order("a challenge answers Auth or Response")
  }
  self.awaiting = None
  self.phase = Sasl
  // The space stays when the challenge is empty, as RFC 4954's examples show.
  self.out.write_bytesview(@utf8.encode("334 " + @base64.encode(data) + "\r\n"))
}

///|
fn Server::answer(self : Server, request : Request, reply : Reply) -> Unit {
  let mut reply = reply
  match request {
    Hello(_, extended~) =>
      if reply.is_ok() {
        self.hello = true
        self.reset()
        if extended {
          reply = { code: reply.code, lines: reply.lines + self.extensions(), }
        }
      }
    StartTls => ()
    Auth(_, _) | Response(_) => {
      self.phase = Commands
      if reply.code == 235 {
        self.authenticated = true
      }
    }
    Mail(_, params) =>
      if reply.is_ok() {
        self.mail = true
        self.binary = params.get("BODY") is Some(Some("BINARYMIME"))
        self.utf8 = params.contains("SMTPUTF8")
        self.recipients = 0
      }
    Rcpt(_, _) => if reply.is_ok() { self.recipients += 1 }
    Data(_) => {
      self.due -= 1
      if self.due > 0 {
        self.out.write_bytesview(reply.encode())
        return
      }
      self.reset()
    }
    Vrfy(_) | Expn(_) | Rset | Quit => ()
  }
  self.awaiting = None
  self.out.write_bytesview(reply.encode())
  if request is StartTls && reply.code == 220 {
    // RFC 3207 section 4.2: the session starts over under TLS, and octets the
    // client sent after STARTTLS were not protected, so they are dropped.
    self.tls = true
    self.hello = false
    self.authenticated = false
    self.reset()
    self.inbox.at = self.inbox.data.length()
  }
  if reply.code == 421 {
    self.closed = true
  }
}
