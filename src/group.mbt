// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// A piece of a phrase, and whether white space or a comment stood before it.
priv struct Piece {
  text : String
  spaced : Bool
  quoted : Bool
}

///|
priv struct Lexer {
  text : Array[Char]
  mut at : Int32
}

///|
fn Lexer::new(text : StringView) -> Lexer {
  { text: text.to_array(), at: 0, }
}

///|
fn Lexer::at_end(self : Lexer) -> Bool {
  self.at >= self.text.length()
}

///|
fn Lexer::peek(self : Lexer) -> Char? {
  self.text.get(self.at)
}

///|
fn Lexer::eat(self : Lexer, c : Char) -> Bool {
  if self.peek() == Some(c) {
    self.at += 1
    true
  } else {
    false
  }
}

///|
fn Lexer::expect(self : Lexer, c : Char) -> Unit raise Refused {
  if !self.eat(c) {
    raise Address(at=self.at)
  }
}

///|
/// Skip folding white space and comments; whether there was any.
fn Lexer::cfws(self : Lexer) -> Bool raise Refused {
  let start = self.at
  while self.peek() is Some(c) {
    if c == ' ' || c == '\t' || c == '\r' || c == '\n' {
      self.at += 1
    } else if c == '(' {
      self.comment()
    } else {
      break
    }
  }
  self.at > start
}

///|
/// A comment, nested ones and quoted pairs included.
fn Lexer::comment(self : Lexer) -> Unit raise Refused {
  let start = self.at
  self.at += 1
  let mut depth = 1
  while depth > 0 {
    guard self.peek() is Some(c) else { raise Address(at=start) }
    self.at += 1
    if c == '\\' {
      self.at += 1
    } else if c == '(' {
      depth += 1
    } else if c == ')' {
      depth -= 1
    }
  }
}

///|
/// A quoted string's content, the quoted pairs resolved.
fn Lexer::quoted(self : Lexer) -> String raise Refused {
  let start = self.at
  self.at += 1
  let out = StringBuilder()
  while true {
    guard self.peek() is Some(c) else { raise Address(at=start) }
    self.at += 1
    match c {
      '"' => break
      '\\' => {
        guard self.peek() is Some(next) else { raise Address(at=start) }
        out.write_char(next)
        self.at += 1
      }
      '\r' | '\n' => ()
      _ => out.write_char(c)
    }
  }
  out.to_string()
}

///|
fn Lexer::atom(self : Lexer) -> String? {
  let start = self.at
  while self.peek() is Some(c) && is_atext(c) {
    self.at += 1
  }
  if self.at == start {
    None
  } else {
    Some(String::from_array(self.text[start:self.at]))
  }
}

///|
/// A word: an atom or a quoted string.
fn Lexer::word(self : Lexer) -> (String, Bool)? raise Refused {
  match self.peek() {
    Some('"') => Some((self.quoted(), true))
    _ => self.atom().map(a => (a, false))
  }
}

///|
/// The words of a phrase, with the periods of RFC 5322 section 4.1 allowed
/// between them.
fn Lexer::phrase(self : Lexer) -> Array[Piece] raise Refused {
  let pieces = []
  while true {
    let spaced = self.cfws()
    if self.peek() == Some('.') && pieces.length() > 0 {
      self.at += 1
      pieces.push({ text: ".", spaced, quoted: false, })
      continue
    }
    match self.word() {
      Some((text, quoted)) => pieces.push({ text, spaced, quoted, })
      None => break
    }
  }
  pieces
}

///|
fn Lexer::address(self : Lexer) -> Address raise Refused {
  let start = self.at
  let pieces = self.phrase()
  self.cfws() |> ignore
  match self.peek() {
    Some(':') if pieces.length() > 0 => {
      self.at += 1
      let members = []
      while true {
        self.cfws() |> ignore
        if self.eat(';') {
          break
        }
        if self.eat(',') {
          continue
        }
        members.push(self.mailbox())
        self.cfws() |> ignore
        if self.peek() is Some(c) && c != ',' && c != ';' {
          raise Address(at=self.at)
        }
      }
      Group(name=display(pieces), members~)
    }
    _ => {
      self.at = start
      Mailbox(self.mailbox())
    }
  }
}

///|
fn Lexer::mailbox(self : Lexer) -> Mailbox raise Refused {
  self.cfws() |> ignore
  let start = self.at
  let pieces = self.phrase()
  self.cfws() |> ignore
  if self.peek() == Some('<') {
    let address = self.angle()
    let name = display(pieces)
    return { name: if name.is_empty() { None } else { Some(name) }, address, }
  }
  self.at = start
  let address = self.addr_spec()
  // RFC 5322 section 4.4 still lets a comment-only trailer stand after it.
  self.cfws() |> ignore
  { name: None, address, }
}

///|
/// `<` [route] addr-spec `>`; an obsolete route (`@a,@b:`) is read and dropped.
fn Lexer::angle(self : Lexer) -> String raise Refused {
  self.expect('<')
  self.cfws() |> ignore
  if self.peek() == Some('@') {
    while self.eat('@') || self.eat(',') {
      self.cfws() |> ignore
      if self.peek() != Some('@') && self.peek() != Some(',') {
        let _ = self.domain()
      }
      self.cfws() |> ignore
    }
    self.expect(':')
  }
  let address = self.addr_spec()
  self.cfws() |> ignore
  self.expect('>')
  address
}

///|
fn Lexer::addr_spec(self : Lexer) -> String raise Refused {
  self.cfws() |> ignore
  let words = []
  let mut quoted = false
  while true {
    self.cfws() |> ignore
    guard self.word() is Some((text, q)) else { raise Address(at=self.at) }
    words.push(text)
    quoted = quoted || q
    self.cfws() |> ignore
    if !self.eat('.') {
      break
    }
  }
  self.cfws() |> ignore
  self.expect('@')
  let user = words.join(".")
  let dot_atom = user
    .split(".")
    .all(w => !w.is_empty() && w.iter().all(is_atext))
  (if dot_atom { user } else { quote(user) }) + "@" + self.domain()
}

///|
/// A dot-atom domain, an obsolete one with comments between its atoms, or a
/// domain literal.
fn Lexer::domain(self : Lexer) -> String raise Refused {
  self.cfws() |> ignore
  if self.peek() == Some('[') {
    let start = self.at
    while self.peek() is Some(c) && c != ']' {
      if c == '\\' {
        self.at += 1
      }
      self.at += 1
    }
    self.expect(']')
    return String::from_array(self.text[start:self.at])
  }
  let atoms = []
  while true {
    self.cfws() |> ignore
    guard self.atom() is Some(atom) else { raise Address(at=self.at) }
    atoms.push(atom)
    let mark = self.at
    self.cfws() |> ignore
    if !self.eat('.') {
      self.at = mark
      break
    }
  }
  atoms.join(".")
}

///|
/// A display name from its pieces: one space where any white space or
/// comment stood, and encoded words decoded.
fn display(pieces : Array[Piece]) -> String {
  let out = StringBuilder()
  for i, piece in pieces {
    if i > 0 && piece.spaced {
      out.write_char(' ')
    }
    out.write_string(piece.text)
  }
  let joined = out.to_string()
  if pieces.iter().any(p => !p.quoted && p.text.contains("=?")) {
    @moonmime.decode_words(joined)
  } else {
    joined
  }
}
