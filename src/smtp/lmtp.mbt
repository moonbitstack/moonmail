// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
fn Server::extensions(self : Server) -> Array[String] {
  let out = [
    "PIPELINING",
    "SIZE " + self.limits.size.to_string(),
    "8BITMIME",
    "BINARYMIME",
    "CHUNKING",
    "SMTPUTF8",
    "DSN",
    "ENHANCEDSTATUSCODES",
  ]
  if self.starttls && !self.tls {
    out.push("STARTTLS")
  }
  if self.auth_offered() {
    out.push("AUTH " + self.mechanisms.join(" "))
  }
  out
}

///|
fn Server::auth_offered(self : Server) -> Bool {
  !self.mechanisms.is_empty() && (self.tls || !self.starttls)
}

///|
fn Server::send(self : Server, code : Int32, text : String) -> Unit {
  self.out.write_bytesview(Reply::new(code, text).encode())
}

///|
fn Server::reset(self : Server) -> Unit {
  self.mail = false
  self.binary = false
  self.utf8 = false
  self.recipients = 0
  self.message.reset()
  self.overflow = false
}

///|
fn Server::wait(self : Server, request : Request) -> Request? {
  self.awaiting = Some(request)
  Some(request)
}

///|
/// Act on one command line: answer it, or hand it to the application.
fn Server::command(self : Server, line : String) -> Request? {
  let (verb, rest) = match line.find(" ") {
    Some(i) => (line[:i].to_upper().to_owned(), line[i + 1:])
    None => (line[:].to_upper().to_owned(), ""[:])
  }
  match verb {
    "EHLO" | "HELO" if !self.lmtp => self.hello_command(verb != "HELO", rest)
    "LHLO" if self.lmtp => self.hello_command(true, rest)
    "MAIL" => self.mail_command(rest)
    "RCPT" => self.rcpt_command(rest)
    "DATA" => {
      if !rest.trim().is_empty() {
        self.send(501, "5.5.4 DATA takes no argument")
      } else if !self.mail {
        self.send(503, "5.5.1 Need MAIL before DATA")
      } else if self.recipients == 0 {
        self.send(554, "5.5.1 No valid recipients")
      } else if self.binary {
        self.send(503, "5.5.1 BINARYMIME needs BDAT")
      } else {
        self.message.reset()
        self.overflow = false
        self.phase = Content
        self.send(354, "End data with <CR><LF>.<CR><LF>")
      }
      None
    }
    "BDAT" => {
      self.bdat_command(rest)
      None
    }
    "RSET" => {
      self.reset()
      self.send(250, "2.0.0 Ok")
      Some(Rset)
    }
    "NOOP" => {
      self.send(250, "2.0.0 Ok")
      None
    }
    "HELP" => {
      self.send(
        214, "2.0.0 Commands: EHLO HELO MAIL RCPT DATA BDAT RSET NOOP QUIT VRFY EXPN STARTTLS AUTH",
      )
      None
    }
    "QUIT" => {
      self.send(221, "2.0.0 Bye")
      self.closed = true
      Some(Quit)
    }
    "VRFY" | "EXPN" => {
      let argument = rest.trim()
      if argument.is_empty() {
        self.send(501, "5.5.4 " + verb + " needs an argument")
        return None
      }
      if verb == "VRFY" {
        self.wait(Vrfy(argument.to_owned()))
      } else {
        self.wait(Expn(argument.to_owned()))
      }
    }
    "STARTTLS" => {
      if !self.starttls {
        self.send(502, "5.5.1 STARTTLS not offered")
      } else if self.tls {
        self.send(503, "5.5.1 TLS already started")
      } else if !rest.trim().is_empty() {
        self.send(501, "5.5.4 STARTTLS takes no argument")
      } else {
        return self.wait(StartTls)
      }
      None
    }
    "AUTH" => self.auth_command(rest)
    _ => {
      self.send(500, "5.5.2 Command unrecognized")
      None
    }
  }
}

///|
fn Server::hello_command(
  self : Server,
  extended : Bool,
  rest : StringView,
) -> Request? {
  let domain = rest.trim()
  if domain.is_empty() {
    self.send(501, "5.5.4 A domain is needed")
    return None
  }
  self.reset()
  self.wait(Hello(domain.to_owned(), extended~))
}

///|
fn Server::mail_command(self : Server, rest : StringView) -> Request? {
  if !self.hello {
    self.send(503, "5.5.1 Send EHLO first")
    return None
  }
  if self.mail {
    self.send(503, "5.5.1 Nested MAIL command")
    return None
  }
  guard envelope(rest, "FROM:") is Some((from, words)) else {
    self.send(501, "5.5.4 Syntax: MAIL FROM:<address>")
    return None
  }
  guard parameters(words) is Some(params) else {
    self.send(501, "5.5.4 Malformed parameters")
    return None
  }
  for keyword, value in params {
    let valid = match (keyword, value) {
      ("SIZE", Some(n)) =>
        match number(n) {
          Some(size) if size > self.limits.size => {
            self.send(
              552, "5.3.4 Message size exceeds fixed maximum message size",
            )
            return None
          }
          Some(_) => true
          None => false
        }
      ("BODY", Some(kind)) => kind is ("7BIT" | "8BITMIME" | "BINARYMIME")
      ("SMTPUTF8", None) => true
      ("RET", Some(how)) => how is ("FULL" | "HDRS")
      ("ENVID", Some(id)) => !id.is_empty()
      ("AUTH", Some(identity)) => !identity.is_empty()
      ("SIZE" | "BODY" | "SMTPUTF8" | "RET" | "ENVID" | "AUTH", _) => false
      _ => {
        self.send(555, "5.5.4 Unsupported parameter " + keyword)
        return None
      }
    }
    if !valid {
      self.send(501, "5.5.4 Bad value for " + keyword)
      return None
    }
  }
  if !is_ascii(from) && !params.contains("SMTPUTF8") {
    self.send(553, "5.6.7 A non-ASCII address needs SMTPUTF8")
    return None
  }
  self.wait(Mail(from, params))
}

///|
fn Server::rcpt_command(self : Server, rest : StringView) -> Request? {
  if !self.mail {
    self.send(503, "5.5.1 Need MAIL before RCPT")
    return None
  }
  guard envelope(rest, "TO:") is Some((to, words)) && !to.is_empty() else {
    self.send(501, "5.1.3 Syntax: RCPT TO:<address>")
    return None
  }
  guard parameters(words) is Some(params) else {
    self.send(501, "5.5.4 Malformed parameters")
    return None
  }
  if self.recipients >= self.limits.recipients {
    self.send(452, "4.5.3 Too many recipients")
    return None
  }
  for keyword, value in params {
    let valid = match (keyword, value) {
      ("NOTIFY", Some(list)) =>
        list == "NEVER" ||
        list
        .split(",")
        .all(n => n.to_upper() is ("SUCCESS" | "FAILURE" | "DELAY"))
      ("ORCPT", Some(original)) => original.contains(";")
      ("NOTIFY" | "ORCPT", _) => false
      _ => {
        self.send(555, "5.5.4 Unsupported parameter " + keyword)
        return None
      }
    }
    if !valid {
      self.send(501, "5.5.4 Bad value for " + keyword)
      return None
    }
  }
  if !is_ascii(to) && !self.utf8 {
    self.send(553, "5.6.7 A non-ASCII address needs SMTPUTF8")
    return None
  }
  self.wait(Rcpt(to, params))
}

///|
/// `BDAT size [LAST]`: the chunk is read whatever happens to the command,
/// since its octets follow regardless, and a refusal is sent after them.
fn Server::bdat_command(self : Server, rest : StringView) -> Unit {
  let words = rest.split(" ").filter(w => !w.is_empty()).to_array()
  let (size, last) = match words {
    [n] => (number(n), false)
    [n, word] if word.to_upper() == "LAST" => (number(n), true)
    _ => (None, false)
  }
  guard size is Some(size) else {
    self.send(501, "5.5.4 Syntax: BDAT size [LAST]")
    return
  }
  self.refusal = if !self.mail {
    Some(Reply::new(503, "5.5.1 Need MAIL before BDAT"))
  } else if self.recipients == 0 {
    Some(Reply::new(554, "5.5.1 No valid recipients"))
  } else {
    None
  }
  self.phase = Chunk(size, last)
}

///|
fn Server::auth_command(self : Server, rest : StringView) -> Request? {
  if !self.auth_offered() {
    self.send(502, "5.5.1 AUTH not offered")
    return None
  }
  if self.authenticated {
    self.send(503, "5.5.1 Already authenticated")
    return None
  }
  if self.mail {
    self.send(503, "5.5.1 AUTH not allowed inside a transaction")
    return None
  }
  let words = rest.split(" ").filter(w => !w.is_empty()).to_array()
  guard words is [name, .. more] && more.length() <= 1 else {
    self.send(501, "5.5.4 Syntax: AUTH mechanism [initial-response]")
    return None
  }
  let mechanism = name.to_upper().to_owned()
  if !self.mechanisms.contains(mechanism) {
    self.send(504, "5.5.4 Unrecognized authentication type")
    return None
  }
  let initial = match more {
    [] => None
    ["="] => Some(b"")
    [text] =>
      Some(
        @base64.decode(text) catch {
          _ => {
            self.send(501, "5.5.2 Cannot decode response")
            return None
          }
        },
      )
    _ => None
  }
  self.wait(Auth(mechanism, initial))
}

///|
/// Keep message octets up to `limits.size`; past it, note the overflow and
/// keep reading to the end without storing.
fn Server::gather(self : Server, data : BytesView) -> Unit {
  if self.overflow {
    return
  }
  if self.message.length() + data.length() > self.limits.size {
    self.overflow = true
    self.message.reset()
  } else {
    self.message.write_bytesview(data)
  }
}

///|
/// The message is in: refuse it if it outgrew the limit, else hand it over.
fn Server::finish(self : Server) -> Request? {
  if self.overflow {
    self.reset()
    self.send(552, "5.3.4 Message size exceeds fixed maximum message size")
    return None
  }
  self.due = if self.lmtp { self.recipients } else { 1 }
  let request = Request::Data(self.message.to_bytes())
  self.message.reset()
  self.wait(request)
}
