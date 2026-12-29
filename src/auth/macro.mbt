// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Expand core RFC 7208 section 7.2 SPF macros (`%{s}`, `%{l}`, `%{o}`, `%{d}`,
/// `%{i}`, `%{h}`, `%%`, `%_`, `%-`).
pub fn expand_macros(
  spec : String,
  domain : String,
  sender~ : String = "",
  helo~ : String = "",
  ip~ : @moonip.Addr = @moonip.loopback4,
) -> String {
  let out = StringBuilder()
  let mut i = 0
  while i < spec.length() {
    if spec[i] == '%' && i + 1 < spec.length() {
      let next = spec[i + 1]
      if next == '%' {
        out.write_char('%')
        i += 2
        continue
      }
      if next == '_' {
        out.write_char(' ')
        i += 2
        continue
      }
      if next == '-' {
        out.write_string("%20")
        i += 2
        continue
      }
      if next == '{' {
        match spec[i:].find("}") {
          Some(rel) => {
            let key = spec[i + 2:i + rel].to_lower()
            let user_part = match sender.find("@") {
              Some(at) => sender[:at].to_owned()
              None => "postmaster"
            }
            let org = match sender.find("@") {
              Some(at) => sender[at + 1:].to_owned()
              None => domain
            }
            match key {
              "s" => out.write_string(sender)
              "l" => out.write_string(user_part)
              "o" => out.write_string(org)
              "d" => out.write_string(domain)
              "i" => out.write_string(ip.to_string())
              "h" => out.write_string(helo)
              "v" =>
                out.write_string(if ip.is_v4() { "in-addr" } else { "ip6" })
              _ => ()
            }
            i += rel + 1
            continue
          }
          None => ()
        }
      }
    }
    out.write_char(spec[i].unsafe_to_char())
    i += 1
  }
  out.to_string()
}

///|
fn parse_qualifier(term : String) -> (Char, String) {
  if term.is_empty() {
    return ('+', term)
  }
  match term[0] {
    '+' | '-' | '~' | '?' => (term[0].unsafe_to_char(), term[1:].to_owned())
    _ => ('+', term)
  }
}
