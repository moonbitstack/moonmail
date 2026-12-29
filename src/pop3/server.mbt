// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Commands decoded by the symmetric Sans-I/O `pop3.Server`.
#derive(Eq, Debug)
pub(all) enum ServerRequest {
  Capa
  User(String)
  Pass(String)
  Stat
  List(Int32?)
  Uidl(Int32?)
  Retr(Int32)
  Top(Int32, Int32)
  Dele(Int32)
  Rset
  Noop
  Quit
  Unknown(String)
}

///|
pub extend ServerRequest with Eq::{equal, not_equal}

///|
pub extend ServerRequest with Debug::{to_repr}

///|
/// Symmetric Sans-I/O POP3 server state machine (RFC 1939 / RFC 2449).
pub struct Server {
  mut state : State
  mut incoming : String
  outgoing : Buffer
  requests : Array[ServerRequest]
  mut closed : Bool
}

///|
pub fn Server::new(banner~ : String = "moonmail POP3 ready") -> Server {
  let outgoing = Buffer()
  outgoing.write_bytesview(@utf8.encode("+OK " + banner + "\r\n"))
  { state: Authorization, incoming: "", outgoing, requests: [], closed: false, }
}

///|
pub fn Server::state(self : Server) -> State {
  self.state
}

///|
pub fn Server::closed(self : Server) -> Bool {
  self.closed
}

///|
pub fn Server::feed(self : Server, data : BytesView) -> Unit {
  self.incoming = self.incoming + @utf8.decode_lossy(data)
  while self.incoming.find("\n") is Some(nl) {
    let raw = self.incoming[:nl].trim_end(chars="\r").to_owned()
    self.incoming = self.incoming[nl + 1:].to_owned()
    if raw.is_empty() {
      continue
    }
    let req = parse_pop3_cmd(raw)
    match req {
      Capa =>
        self.write_multiline(["CAPA", "USER", "TOP", "UIDL", "PIPELINING"])
      Noop => self.ok("noop")
      Quit => {
        self.ok("bye")
        self.state = Update
        self.closed = true
        self.requests.push(Quit)
      }
      _ => self.requests.push(req)
    }
  }
}

///|
pub fn Server::next(self : Server) -> ServerRequest? {
  if self.requests.is_empty() {
    None
  } else {
    Some(self.requests.remove(0))
  }
}

///|
pub fn Server::next_write(self : Server) -> Bytes? {
  let out = self.outgoing.to_bytes()
  if out.is_empty() {
    None
  } else {
    self.outgoing.reset()
    Some(out)
  }
}

///|
pub fn Server::ok(self : Server, text : String) -> Unit {
  self.outgoing.write_bytesview(@utf8.encode("+OK " + text + "\r\n"))
}

///|
pub fn Server::err(self : Server, text : String) -> Unit {
  self.outgoing.write_bytesview(@utf8.encode("-ERR " + text + "\r\n"))
}

///|
pub fn Server::enter_transaction(self : Server) -> Unit {
  self.state = Transaction
}

///|
/// Write a dot-stuffed multi-line POP3 response body (RFC 1939 section 3).
pub fn Server::write_multiline(self : Server, lines : Array[String]) -> Unit {
  self.outgoing.write_bytesview(b"+OK\r\n")
  for line in lines {
    if line.has_prefix(".") {
      self.outgoing.write_byte(b'.')
    }
    self.outgoing.write_bytesview(@utf8.encode(line + "\r\n"))
  }
  self.outgoing.write_bytesview(b".\r\n")
}

///|
fn parse_pop3_cmd(line : String) -> ServerRequest {
  let (verb, arg) = match line.find(" ") {
    Some(sp) =>
      (line[:sp].to_upper().to_owned(), line[sp + 1:].trim().to_owned())
    None => (line.to_upper(), "")
  }
  match verb {
    "CAPA" => Capa
    "USER" => User(arg)
    "PASS" => Pass(arg)
    "STAT" => Stat
    "LIST" => List(parse_opt_num(arg))
    "UIDL" => Uidl(parse_opt_num(arg))
    "RETR" => Retr(parse_opt_num(arg).unwrap_or(0))
    "TOP" =>
      match arg.find(" ") {
        Some(sp) =>
          Top(
            parse_opt_num(arg[:sp].trim().to_owned()).unwrap_or(0),
            parse_opt_num(arg[sp + 1:].trim().to_owned()).unwrap_or(0),
          )
        None => Unknown(line)
      }
    "DELE" => Dele(parse_opt_num(arg).unwrap_or(0))
    "RSET" => Rset
    "NOOP" => Noop
    "QUIT" => Quit
    _ => Unknown(line)
  }
}

///|
fn parse_opt_num(text : String) -> Int32? {
  if text.is_empty() {
    return None
  }
  let mut n = 0
  for c in text {
    if c >= '0' && c <= '9' {
      n = n * 10 + (c.to_int() - '0'.to_int())
    } else {
      return None
    }
  }
  Some(n)
}
