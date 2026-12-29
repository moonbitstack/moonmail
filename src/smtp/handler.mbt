// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// A chunk before the last is in, or the message outgrew the limit.
fn Server::finish_chunk(self : Server, last : Bool) -> Request? {
  if self.overflow {
    self.reset()
    self.send(552, "5.3.4 Message size exceeds fixed maximum message size")
    return None
  }
  ignore(last)
  self.send(
    250,
    "2.0.0 " + self.message.length().to_string() + " octets received",
  )
  None
}

///|
/// `FROM:<path> params` or `TO:<path> params`: the path, with any source route
/// dropped, and the parameter words. A space after the colon is tolerated.
fn envelope(text : StringView, prefix : String) -> (String, Array[StringView])? {
  guard text.length() >= prefix.length() &&
    text[:prefix.length()].to_upper() == prefix[:] else {
    return None
  }
  let rest = text[prefix.length():].trim_start()
  guard rest.has_prefix("<") && rest.find(">") is Some(close) else {
    return None
  }
  let mut path = rest[1:close]
  if path.has_prefix("@") {
    guard path.find(":") is Some(colon) else { return None }
    path = path[colon + 1:]
  }
  if path.iter().any(c => c < ' ' || c == '<') {
    return None
  }
  let words = rest[close + 1:].split(" ").filter(w => !w.is_empty()).to_array()
  Some((path.to_owned(), words))
}

///|
/// `KEYWORD` or `KEYWORD=value` words, keywords in upper case; `None` when a
/// keyword repeats or is empty.
fn parameters(words : Array[StringView]) -> Map[String, String?]? {
  let out : Map[String, String?] = Map([])
  for word in words {
    let (keyword, value) = match word.find("=") {
      Some(i) => (word[:i].to_upper().to_owned(), Some(word[i + 1:].to_owned()))
      None => (word.to_upper().to_owned(), None)
    }
    if keyword.is_empty() || out.contains(keyword) {
      return None
    }
    out[keyword] = value
  }
  Some(out)
}
