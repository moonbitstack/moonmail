// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// An atom, a bracketed section and a `<partial>` included, so that
/// `BODY[HEADER.FIELDS (DATE)]<0>` is one word.
fn Scan::atom(self : Scan) -> String raise Refused {
  let start = self.at
  while self.peek() is Some(b) {
    if b == b'[' {
      let mut depth = 0
      while self.peek() is Some(c) {
        self.at += 1
        if c == b'[' {
          depth += 1
        } else if c == b']' {
          depth -= 1
          if depth == 0 {
            break
          }
        } else if c == b'\r' || c == b'\n' {
          raise Malformed("an unclosed [ in an atom")
        }
      }
      continue
    }
    if b == b' ' ||
      b == b'(' ||
      b == b')' ||
      b == b'{' ||
      b == b'"' ||
      b == b'\r' ||
      b == b'\n' ||
      b == b']' ||
      b < b' ' {
      break
    }
    self.at += 1
  }
  if self.at == start {
    raise Malformed("expected an atom at " + start.to_string())
  }
  @utf8.decode_lossy(self.data[start:self.at])
}

///|
fn Scan::value(self : Scan) -> Value raise Refused {
  match self.peek() {
    Some(b'(') => {
      self.at += 1
      let items = []
      while !self.eat(b')') {
        if items.length() > 0 && !self.eat(b' ') {
          // A list may follow the one before it with no space between them, as
          // a thread's do: `(1 (2 4)(3))`.
          guard self.peek() is Some(b'(') else {
            raise Malformed("expected a space at " + self.at.to_string())
          }
        }
        if self.eat(b')') {
          break
        }
        items.push(self.value())
      }
      List(items)
    }
    Some(b'"') => {
      self.at += 1
      let out = Buffer()
      while true {
        match self.peek() {
          None | Some(b'\r') | Some(b'\n') =>
            raise Malformed("an unclosed quoted string")
          Some(b'"') => {
            self.at += 1
            break
          }
          Some(b'\\') => {
            self.at += 1
            guard self.peek() is Some(c) else {
              raise Malformed("an unclosed quoted string")
            }
            out.write_byte(c)
            self.at += 1
          }
          Some(c) => {
            out.write_byte(c)
            self.at += 1
          }
        }
      }
      Text(out.to_bytes())
    }
    Some(b'{') | Some(b'~') => {
      let _ = self.eat(b'~')
      let start = self.at
      while self.peek() is Some(c) && c != b'\n' {
        self.at += 1
      }
      guard literal_size(self.data[start:self.at]) is Some(n) &&
        self.eat(b'\n') &&
        self.at + n <= self.data.length() else {
        raise Malformed("a malformed literal at " + start.to_string())
      }
      let data = self.data[self.at:self.at + n].to_owned()
      self.at += n
      Text(data)
    }
    _ => {
      let atom = self.atom()
      if atom.to_upper() == "NIL" {
        Nil
      } else if number(atom) is Some(n) {
        Number(n)
      } else {
        Atom(atom)
      }
    }
  }
}

///|
/// Values to the end of the line. RFC 5256 writes a thread's lists one after
/// another with no space between them — `* THREAD (2)(3)` — so a value that is
/// a list may follow the one before it directly.
fn Scan::values(self : Scan) -> Array[Value] raise Refused {
  let out = []
  while !self.at_end() {
    if !self.eat(b' ') {
      guard self.peek() is Some(b'(') else { break }
    }
    if self.at_end() {
      break
    }
    out.push(self.value())
  }
  out
}

///|
/// A status response's optional `[code]`, and its text.
fn Scan::condition(self : Scan) -> (Code?, String) raise Refused {
  if !self.eat(b' ') {
    return (None, "")
  }
  let code = if self.eat(b'[') {
    let name = self.atom().to_upper()
    let start = self.at
    let mut depth = 0
    while self.peek() is Some(c) && !(c == b']' && depth == 0) {
      if c == b'\r' || c == b'\n' {
        raise Malformed("an unclosed response code")
      }
      if c == b'(' {
        depth += 1
      } else if c == b')' {
        depth -= 1
      }
      self.at += 1
    }
    let args = @utf8.decode_lossy(self.data[start:self.at]).trim().to_owned()
    let _ = self.eat(b']')
    let _ = self.eat(b' ')
    Some(code_of(name, args))
  } else {
    None
  }
  (code, self.rest())
}

///|
fn code_of(name : String, args : String) -> Code {
  let words = args.split(" ").filter(w => !w.is_empty()).to_array()
  let flags = () => {
    args
    .trim(chars="()")
    .split(" ")
    .filter(w => !w.is_empty())
    .map(w => w.to_owned())
    .to_array()
  }
  match (name, words) {
    ("ALERT", []) => Alert
    ("CAPABILITY", _) => Capability(words.map(w => w.to_owned()))
    ("PERMANENTFLAGS", _) => PermanentFlags(flags())
    ("READ-ONLY", []) => ReadOnly
    ("READ-WRITE", []) => ReadWrite
    ("TRYCREATE", []) => TryCreate
    ("UIDNEXT", [n]) if number(n) is Some(v) => UidNext(v)
    ("UIDVALIDITY", [n]) if number(n) is Some(v) => UidValidity(v)
    ("HIGHESTMODSEQ", [n]) if number(n) is Some(v) => HighestModseq(v)
    ("NOMODSEQ", []) => NoModseq
    ("MODIFIED", [set]) => Modified(set.to_owned())
    ("APPENDUID", [v, uids]) if number(v) is Some(validity) =>
      AppendUid(validity, uids.to_owned())
    ("COPYUID", [v, from, to]) if number(v) is Some(validity) =>
      CopyUid(validity, from.to_owned(), to.to_owned())
    ("CLOSED", []) => Closed
    _ => Other(name, if args.is_empty() { None } else { Some(args) })
  }
}

///|
/// Read one complete response.
fn parse(data : BytesView) -> Raw raise Refused {
  let scan = { data, at: 0, }
  if scan.eat(b'+') {
    let _ = scan.eat(b' ')
    return Continue(scan.rest())
  }
  if scan.eat(b'*') {
    scan.space()
    return Untagged(untagged(scan))
  }
  let tag = scan.atom()
  scan.space()
  let status = match scan.atom().to_upper() {
    "OK" => Ok
    "NO" => No
    "BAD" => Bad
    word =>
      raise Malformed("a tagged response ends in OK, NO or BAD, not " + word)
  }
  let (code, text) = scan.condition()
  Tagged(tag, status, code, text)
}

///|
fn untagged(scan : Scan) -> Response raise Refused {
  let first = scan.atom()
  if number(first) is Some(n) {
    scan.space()
    let kind = scan.atom().to_upper()
    return match kind {
      "EXISTS" => Exists(n)
      "EXPUNGE" => Expunge(n)
      "FETCH" => {
        scan.space()
        guard scan.value() is List(items) && items.length() % 2 == 0 else {
          raise Malformed("FETCH data is a list of names and values")
        }
        let out = Map([])
        for i = 0; i < items.length(); i = i + 2 {
          guard items[i] is Atom(key) else {
            raise Malformed("a FETCH data item needs a name")
          }
          out[key.to_upper()] = items[i + 1]
        }
        Fetch(n, out)
      }
      _ => Other(kind, [Number(n)] + scan.values())
    }
  }
  let name = first.to_upper()
  match name {
    "OK" | "NO" | "BAD" | "PREAUTH" | "BYE" => {
      let (code, text) = scan.condition()
      Condition(name, code, text)
    }
    "CAPABILITY" => Capability(words(scan.values()))
    "ENABLED" => Enabled(words(scan.values()))
    "FLAGS" => {
      scan.space()
      Flags(words(scan.value().list().unwrap_or([])))
    }
    "LIST" | "LSUB" => {
      scan.space()
      let flags = words(scan.value().list().unwrap_or([]))
      scan.space()
      let delimiter = scan.value().text()
      scan.space()
      guard scan.value().text() is Some(mailbox) else {
        raise Malformed("LIST needs a mailbox name")
      }
      // Whatever follows the name is the return data of LIST-EXTENDED
      // (RFC 5258 section 3.1): a parenthesised list of `name value` pairs,
      // kept flat, the way a FETCH's items are.
      let tail = scan.values()
      let extended = match tail {
        [List(items)] => items
        _ => tail
      }
      List(
        listing=if name == "LSUB" { Subscribed } else { All },
        flags~,
        delimiter~,
        name=mailbox,
        extended~,
      )
    }
    "STATUS" => {
      scan.space()
      guard scan.value().text() is Some(mailbox) else {
        raise Malformed("STATUS needs a mailbox name")
      }
      scan.space()
      let items = scan.value().list().unwrap_or([])
      let out = Map([])
      for i = 0; i + 1 < items.length(); i = i + 2 {
        if items[i] is Atom(key) && items[i + 1] is Number(v) {
          out[key.to_upper()] = v
        }
      }
      Status(mailbox, out)
    }
    "SEARCH" => {
      let numbers = []
      let mut modseq = None
      for value in scan.values() {
        match value {
          Number(n) => numbers.push(n)
          List([Atom(word), Number(m)]) if word.to_upper() == "MODSEQ" =>
            modseq = Some(m)
          _ => raise Malformed("SEARCH returns numbers")
        }
      }
      Search(numbers, modseq~)
    }
    "ESEARCH" => {
      let values = scan.values()
      let mut tag = None
      let mut i = 0
      if values is [List([Atom(word), Text(t)]), ..] && word.to_upper() == "TAG" {
        tag = Some(@utf8.decode_lossy(t[:]))
        i = 1
      }
      let mut uid = false
      if i < values.length() &&
        values[i] is Atom(word) &&
        word.to_upper() == "UID" {
        uid = true
        i += 1
      }
      let items = Map([])
      while i + 1 < values.length() {
        if values[i] is Atom(key) {
          items[key.to_upper()] = values[i + 1]
        }
        i += 2
      }
      Esearch(tag~, uid~, items~)
    }
    "NAMESPACE" =>
      match scan.values() {
        [personal, others, shared] => Namespace(personal, others, shared)
        _ => raise Malformed("NAMESPACE has three parts")
      }
    _ => Other(name, scan.values())
  }
}

///|
fn words(values : Array[Value]) -> Array[String] {
  values.filter_map(v => v.text())
}

///|
/// A non-negative decimal number, digits only.
fn number(text : StringView) -> Int64? {
  if text.is_empty() || text.length() > 19 {
    return None
  }
  let mut n = 0L
  for c in text {
    guard c >= '0' && c <= '9' else { return None }
    n = n * 10 + (c.to_int() - '0'.to_int()).to_int64()
  }
  Some(n)
}
