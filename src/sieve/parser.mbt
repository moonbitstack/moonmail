// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
priv struct Parser {
  src : Array[Char]
  mut pos : Int32
}

///|
/// Parse an RFC 5228 Sieve script into a `Script` AST.
pub fn parse(text : StringView) -> Script raise Refused {
  let p : Parser = { src: text.to_array(), pos: 0, }
  let stmts = p.parse_stmts(false)
  { stmts, }
}

///|
fn Parser::skip_ws(self : Parser) -> Unit {
  while self.pos < self.src.length() {
    let c = self.src[self.pos]
    if c == ' ' || c == '\t' || c == '\r' || c == '\n' {
      self.pos += 1
    } else if c == '#' {
      while self.pos < self.src.length() && self.src[self.pos] != '\n' {
        self.pos += 1
      }
    } else if c == '/' &&
      self.pos + 1 < self.src.length() &&
      self.src[self.pos + 1] == '*' {
      self.pos += 2
      while self.pos + 1 < self.src.length() &&
            !(self.src[self.pos] == '*' && self.src[self.pos + 1] == '/') {
        self.pos += 1
      }
      if self.pos + 1 < self.src.length() {
        self.pos += 2
      }
    } else {
      break
    }
  }
}

///|
fn Parser::peek(self : Parser) -> Char? {
  self.skip_ws()
  self.src.get(self.pos)
}

///|
fn Parser::eat(self : Parser, ch : Char) -> Bool {
  self.skip_ws()
  if self.src.get(self.pos) == Some(ch) {
    self.pos += 1
    true
  } else {
    false
  }
}

///|
fn Parser::expect(self : Parser, ch : Char) -> Unit raise Refused {
  if !self.eat(ch) {
    raise Syntax(at=self.pos, why="expected '" + ch.to_string() + "'")
  }
}

///|
fn Parser::ident(self : Parser) -> String raise Refused {
  self.skip_ws()
  let start = self.pos
  while self.pos < self.src.length() {
    let c = self.src[self.pos]
    if (c >= 'a' && c <= 'z') ||
      (c >= 'A' && c <= 'Z') ||
      (c >= '0' && c <= '9') ||
      c == '_' {
      self.pos += 1
    } else {
      break
    }
  }
  if self.pos == start {
    raise Syntax(at=self.pos, why="expected identifier")
  }
  String::from_array(self.src[start:self.pos]).to_lower()
}

///|
fn Parser::tag(self : Parser) -> String? {
  self.skip_ws()
  if self.src.get(self.pos) != Some(':') {
    return None
  }
  self.pos += 1
  let start = self.pos
  while self.pos < self.src.length() {
    let c = self.src[self.pos]
    if (c >= 'a' && c <= 'z') ||
      (c >= 'A' && c <= 'Z') ||
      (c >= '0' && c <= '9') ||
      c == '_' ||
      c == '-' {
      self.pos += 1
    } else {
      break
    }
  }
  Some(String::from_array(self.src[start:self.pos]).to_lower())
}

///|
fn Parser::str(self : Parser) -> String raise Refused {
  self.skip_ws()
  guard self.src.get(self.pos) == Some('"') else {
    raise Syntax(at=self.pos, why="expected string")
  }
  self.pos += 1
  let out = StringBuilder()
  while self.pos < self.src.length() {
    let c = self.src[self.pos]
    self.pos += 1
    if c == '"' {
      return out.to_string()
    }
    if c == '\\' && self.pos < self.src.length() {
      out.write_char(self.src[self.pos])
      self.pos += 1
    } else {
      out.write_char(c)
    }
  }
  raise Syntax(at=self.pos, why="unterminated string")
}

///|
fn Parser::str_list(self : Parser) -> Array[String] raise Refused {
  if self.eat('[') {
    let out : Array[String] = []
    if self.eat(']') {
      return out
    }
    while true {
      out.push(self.str())
      if self.eat(',') {
        continue
      }
      self.expect(']')
      break
    }
    out
  } else {
    [self.str()]
  }
}

///|
fn Parser::size_num(self : Parser) -> Int32 raise Refused {
  self.skip_ws()
  let start = self.pos
  while self.pos < self.src.length() &&
        self.src[self.pos] >= '0' &&
        self.src[self.pos] <= '9' {
    self.pos += 1
  }
  let base = @string.parse_int(String::from_array(self.src[start:self.pos])) catch {
    _ => raise Syntax(at=start, why="expected number")
  }
  match self.src.get(self.pos) {
    Some('K' | 'k') => {
      self.pos += 1
      base * 1024
    }
    Some('M' | 'm') => {
      self.pos += 1
      base * 1024 * 1024
    }
    _ => base
  }
}

///|
fn Parser::parse_stmts(
  self : Parser,
  in_block : Bool,
) -> Array[Stmt] raise Refused {
  let out : Array[Stmt] = []
  while true {
    match self.peek() {
      None =>
        if in_block {
          raise Syntax(at=self.pos, why="unclosed block")
        } else {
          break
        }
      Some('}') =>
        if in_block {
          self.pos += 1
          break
        } else {
          raise Syntax(at=self.pos, why="unexpected '}'")
        }
      Some(_) => out.push(self.parse_stmt())
    }
  }
  out
}

///|
fn Parser::parse_stmt(self : Parser) -> Stmt raise Refused {
  let kw = self.ident()
  match kw {
    "require" => {
      let caps = self.str_list()
      self.expect(';')
      Require(caps)
    }
    "keep" => {
      self.expect(';')
      Keep
    }
    "discard" => {
      self.expect(';')
      Discard
    }
    "stop" => {
      self.expect(';')
      Stop
    }
    "fileinto" => {
      let folder = self.str()
      self.expect(';')
      FileInto(folder)
    }
    "redirect" => {
      let addr = self.str()
      self.expect(';')
      Redirect(addr)
    }
    "addflag" => {
      let flags = self.str_list()
      self.expect(';')
      AddFlag(flags)
    }
    "vacation" => {
      let mut subject : String? = None
      while self.tag() is Some(t) {
        if t == "subject" {
          subject = Some(self.str())
        } else {
          let _ = self.str()
        }
      }
      let body = self.str()
      self.expect(';')
      Vacation(subject~, body~)
    }
    "if" => {
      let branches : Array[(Test, Array[Stmt])] = []
      let cond = self.parse_test()
      self.expect('{')
      branches.push((cond, self.parse_stmts(true)))
      let mut else_body : Array[Stmt] = []
      while true {
        let save = self.pos
        match self.peek() {
          Some(_) => {
            let next = self.ident() catch {
              _ => {
                self.pos = save
                break
              }
            }
            if next == "elsif" {
              let c = self.parse_test()
              self.expect('{')
              branches.push((c, self.parse_stmts(true)))
            } else if next == "else" {
              self.expect('{')
              else_body = self.parse_stmts(true)
              break
            } else {
              self.pos = save
              break
            }
          }
          None => break
        }
      }
      If(branches~, else_body~)
    }
    other => raise Syntax(at=self.pos, why="unknown command: " + other)
  }
}

///|
fn Parser::parse_test(self : Parser) -> Test raise Refused {
  let kw = self.ident()
  match kw {
    "true" => True
    "false" => False
    "not" => Not(self.parse_test())
    "allof" => AllOf(self.parse_test_list())
    "anyof" => AnyOf(self.parse_test_list())
    "exists" => Exists(self.str_list())
    "size" => {
      let cmp = self.tag().unwrap_or("over")
      let n = self.size_num()
      if cmp == "under" {
        SizeUnder(n)
      } else {
        SizeOver(n)
      }
    }
    "header" | "address" | "envelope" => {
      let mut part = AddressPart::All
      let mut op = MatchOp::Is
      while self.tag() is Some(t) {
        match t {
          "is" => op = Is
          "contains" => op = Contains
          "matches" => op = Matches
          "localpart" => part = LocalPart
          "domain" => part = Domain
          "detail" => part = Detail
          "all" => part = All
          "value" =>
            op = match self.str().to_lower() {
              "gt" => Gt
              "ge" => Ge
              "lt" => Lt
              "le" => Le
              "eq" => Eq
              "ne" => Ne
              _ => Is
            }
          _ => ()
        }
      }
      let names = self.str_list()
      let keys = self.str_list()
      match kw {
        "header" => Header(op~, names~, keys~)
        "address" => Address(part~, op~, names~, keys~)
        _ => Envelope(part~, op~, names~, keys~)
      }
    }
    other => raise Syntax(at=self.pos, why="unknown test: " + other)
  }
}

///|
fn Parser::parse_test_list(self : Parser) -> Array[Test] raise Refused {
  self.expect('(')
  let out : Array[Test] = []
  if self.eat(')') {
    return out
  }
  while true {
    out.push(self.parse_test())
    if self.eat(',') {
      continue
    }
    self.expect(')')
    break
  }
  out
}
