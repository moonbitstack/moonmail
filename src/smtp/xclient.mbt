// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Reverse-proxy client metadata carried by Postfix `XCLIENT`.
#derive(Eq, Debug)
pub(all) struct XclientInfo {
  name : String?
  addr : String?
  port : Int32?
  proto : String?
  helo : String?
  login : String?
}

///|
pub extend XclientInfo with Eq::{equal, not_equal}

///|
pub extend XclientInfo with Debug::{to_repr}

///|
/// Parse an `XCLIENT` command argument string into structured proxy metadata.
pub fn parse_xclient(args : StringView) -> XclientInfo {
  let mut name : String? = None
  let mut addr : String? = None
  let mut port : Int32? = None
  let mut proto : String? = None
  let mut helo : String? = None
  let mut login : String? = None
  for token in args.split(" ") {
    let t = token.trim()
    if t.is_empty() {
      continue
    }
    guard t.find("=") is Some(eq) else { continue }
    let k = t[:eq].to_upper().to_owned()
    let v = t[eq + 1:].to_owned()
    if v == "[UNAVAILABLE]" || v == "[TEMPUNAVAIL]" {
      continue
    }
    match k {
      "NAME" => name = Some(v)
      "ADDR" => addr = Some(v)
      "PORT" => {
        let mut p = 0
        let mut ok = !v.is_empty()
        for c in v {
          if c >= '0' && c <= '9' {
            p = p * 10 + (c.to_int() - '0'.to_int())
          } else {
            ok = false
            break
          }
        }
        if ok && p >= 0 && p <= 65535 {
          port = Some(p)
        }
      }
      "PROTO" => proto = Some(v)
      "HELO" => helo = Some(v)
      "LOGIN" => login = Some(v)
      _ => ()
    }
  }
  { name, addr, port, proto, helo, login, }
}
