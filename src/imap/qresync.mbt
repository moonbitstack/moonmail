// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// RFC 7162 `QRESYNC` parameters for incremental mailbox resynchronization.
#derive(Eq, Debug)
pub(all) struct QresyncParams {
  uid_validity : UInt32
  modseq : UInt64
  known_uids : String?
}

///|
pub extend QresyncParams with Eq::{equal, not_equal}

///|
pub extend QresyncParams with Debug::{to_repr}

///|
pub fn QresyncParams::new(
  uid_validity : UInt32,
  modseq : UInt64,
  known_uids? : String,
) -> QresyncParams {
  { uid_validity, modseq, known_uids, }
}

///|
/// Format the `SELECT mailbox (QRESYNC ...)` command line fragment.
pub fn QresyncParams::format(self : QresyncParams) -> String {
  let base = "(QRESYNC (" +
    self.uid_validity.to_string() +
    " " +
    self.modseq.to_string()
  match self.known_uids {
    Some(uids) => base + " " + uids + "))"
    None => base + "))"
  }
}

///|
/// Queue a `SELECT` command with RFC 7162 `QRESYNC` parameters.
pub fn Client::select_qresync(
  self : Client,
  mailbox : String,
  params : QresyncParams,
) -> Int32 raise Refused {
  self.expect(["authenticated", "selected"])
  self.enqueue("SELECT " + self.name(mailbox) + " " + params.format())
}

///|
/// Parse an untagged `VANISHED (EARLIER) 1,3:5` UID sequence line (RFC 7162).
pub fn parse_vanished(line : StringView) -> (Bool, String)? {
  let upper = line.trim().to_upper().to_owned()
  if !upper.has_prefix("* VANISHED ") {
    return None
  }
  let rest = line.trim()[11:].trim().to_owned()
  if rest.to_upper().has_prefix("(EARLIER) ") {
    Some((true, rest[10:].trim().to_owned()))
  } else {
    Some((false, rest))
  }
}

///|
/// RFC 9208 `QUOTA` resource limit entry.
#derive(Eq, Debug)
pub(all) struct QuotaResource {
  name : String
  usage : Int64
  limit : Int64
}

///|
pub extend QuotaResource with Eq::{equal, not_equal}

///|
pub extend QuotaResource with Debug::{to_repr}

///|
/// Parse an untagged `* QUOTA "root" (STORAGE 10 512)` line (RFC 9208).
pub fn parse_quota(line : StringView) -> Array[QuotaResource]? {
  let text = line.trim().to_owned()
  guard text.find("(") is Some(l) && text.rev_find(")") is Some(r) && r > l else {
    return None
  }
  let inner = text[l + 1:r].trim().to_owned()
  let toks = inner
    .split(" ")
    .filter(s => !s.is_empty())
    .map(s => s.to_owned())
    .to_array()
  let out : Array[QuotaResource] = []
  let mut i = 0
  while i + 2 < toks.length() {
    let usage = parse_i64(toks[i + 1]).unwrap_or(0L)
    let limit = parse_i64(toks[i + 2]).unwrap_or(0L)
    out.push({ name: toks[i].to_upper(), usage, limit, })
    i += 3
  }
  Some(out)
}

///|
fn parse_i64(s : String) -> Int64? {
  if s.is_empty() {
    return None
  }
  let mut n = 0L
  for c in s {
    if c >= '0' && c <= '9' {
      n = n * 10L + (c.to_int() - '0'.to_int()).to_int64()
    } else {
      return None
    }
  }
  Some(n)
}
