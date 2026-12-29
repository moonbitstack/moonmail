// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// RFC 7208 SPF evaluation verdict.
#derive(Eq, Debug)
pub(all) enum SpfVerdict {
  Pass(domain~ : String)
  Fail(domain~ : String, reason~ : String)
  SoftFail(domain~ : String)
  Neutral(domain~ : String)
  None
  TempError(String)
  PermError(String)
}

///|
pub extend SpfVerdict with Eq::{equal, not_equal}

///|
pub extend SpfVerdict with Debug::{to_repr}

///|
pub fn SpfVerdict::as_str(self : SpfVerdict) -> String {
  match self {
    Pass(..) => "pass"
    Fail(..) => "fail"
    SoftFail(..) => "softfail"
    Neutral(..) => "neutral"
    None => "none"
    TempError(_) => "temperror"
    PermError(_) => "permerror"
  }
}

///|
/// Format an RFC 7208 `Received-SPF` header value (without field name).
pub fn SpfVerdict::received_header(
  self : SpfVerdict,
  client_ip : String,
  helo : String,
  sender : String,
) -> String {
  self.as_str() +
  " (client-ip=" +
  client_ip +
  "; helo=" +
  helo +
  "; envelope-from=" +
  sender +
  ")"
}

///|
/// Injectable DNS resolver for pure Sans-I/O SPF evaluation.
pub(all) struct SpfLookup {
  txt : (String) -> Array[String] raise
  a : (String) -> Array[@moonip.Addr] raise
  aaaa : (String) -> Array[@moonip.Addr] raise
  mx : (String) -> Array[String] raise
  ptr : (@moonip.Addr) -> Array[String] raise
}

///|
pub fn SpfLookup::new(
  txt~ : (String) -> Array[String] raise,
  a? : (String) -> Array[@moonip.Addr] raise,
  aaaa? : (String) -> Array[@moonip.Addr] raise,
  mx? : (String) -> Array[String] raise,
  ptr? : (@moonip.Addr) -> Array[String] raise,
) -> SpfLookup {
  {
    txt,
    a: a.unwrap_or(_ => []),
    aaaa: aaaa.unwrap_or(_ => []),
    mx: mx.unwrap_or(_ => []),
    ptr: ptr.unwrap_or(_ => []),
  }
}

///|
priv struct SpfState {
  mut dns_lookups : Int32
  mut void_lookups : Int32
  ip : @moonip.Addr
  sender : String
  helo : String
}

///|
fn SpfState::charge_dns(self : SpfState) -> Bool {
  self.dns_lookups += 1
  self.dns_lookups <= 10
}

///|
fn SpfState::charge_void(self : SpfState) -> Bool {
  self.void_lookups += 1
  self.void_lookups <= 2
}

///|
/// Evaluate SPF (RFC 7208) for a sender IP, MAIL FROM address, and HELO name.
/// Enforces the strict 10 DNS lookup limit and 2 void lookup limit.
pub fn spf_check(
  ip : @moonip.Addr,
  domain : String,
  lookup : SpfLookup,
  sender? : String,
  helo? : String,
) -> SpfVerdict {
  let state : SpfState = {
    dns_lookups: 0,
    void_lookups: 0,
    ip,
    sender: sender.unwrap_or("postmaster@" + domain),
    helo: helo.unwrap_or(domain),
  }
  eval_domain(domain.to_lower(), lookup, state)
}

///|
fn eval_domain(
  domain : String,
  lookup : SpfLookup,
  state : SpfState,
) -> SpfVerdict {
  let records = (lookup.txt)(domain) catch {
    e => return TempError("txt lookup failed: " + e.to_string())
  }
  let spf_recs = records.filter(r => {
    let low = r.trim().to_lower()
    low == "v=spf1" || low.has_prefix("v=spf1 ")
  })
  if spf_recs.is_empty() {
    return None
  }
  if spf_recs.length() > 1 {
    return PermError("multiple v=spf1 records for " + domain)
  }
  let terms = spf_recs[0]
    .trim()
    .split(" ")
    .filter(s => !s.is_empty())
    .map(s => s.to_owned())
    .to_array()
  let mut redirect : String? = None
  for i in 1..<terms.length() {
    let term = terms[i]
    if term.to_lower().has_prefix("redirect=") {
      redirect = Some(term[9:].to_owned())
      continue
    }
    if term.to_lower().has_prefix("exp=") {
      continue
    }
    let (qual, mech) = parse_qualifier(term)
    match eval_mechanism(mech, domain, lookup, state) {
      Ok(true) =>
        return match qual {
          '+' => Pass(domain~)
          '-' => Fail(domain~, reason="matched -" + mech)
          '~' => SoftFail(domain~)
          '?' => Neutral(domain~)
          _ => Neutral(domain~)
        }
      Ok(false) => ()
      Err(v) => return v
    }
  }
  if redirect is Some(target) {
    if !state.charge_dns() {
      return PermError("exceeded 10 DNS lookup limit")
    }
    let expanded = expand_macros(
      target,
      domain,
      sender=state.sender,
      helo=state.helo,
      ip=state.ip,
    )
    return eval_domain(expanded.to_lower(), lookup, state)
  }
  Neutral(domain~)
}

///|
fn eval_mechanism(
  mech : String,
  domain : String,
  lookup : SpfLookup,
  state : SpfState,
) -> Result[Bool, SpfVerdict] {
  let low = mech.to_lower()
  if low == "all" {
    return Ok(true)
  }
  if low.has_prefix("ip4:") {
    return Ok(match_ip_cidr(state.ip, mech[4:].to_owned(), true))
  }
  if low.has_prefix("ip6:") {
    return Ok(match_ip_cidr(state.ip, mech[4:].to_owned(), false))
  }
  if low == "a" || low.has_prefix("a:") || low.has_prefix("a/") {
    if !state.charge_dns() {
      return Err(PermError("exceeded 10 DNS lookup limit"))
    }
    let (target, plen4, plen6) = split_target_cidr(mech, domain, state)
    let addrs = collect_addrs(target, state.ip.is_v4(), lookup)
    if addrs.is_empty() && !state.charge_void() {
      return Err(PermError("exceeded 2 void lookup limit"))
    }
    let plen = if state.ip.is_v4() { plen4 } else { plen6 }
    return Ok(addrs.iter().any(a => addr_matches_prefix(state.ip, a, plen)))
  }
  if low == "mx" || low.has_prefix("mx:") || low.has_prefix("mx/") {
    if !state.charge_dns() {
      return Err(PermError("exceeded 10 DNS lookup limit"))
    }
    let (target, plen4, plen6) = split_target_cidr(mech, domain, state)
    let hosts = (lookup.mx)(target) catch {
      e => return Err(TempError("mx lookup failed: " + e.to_string()))
    }
    if hosts.is_empty() {
      if !state.charge_void() {
        return Err(PermError("exceeded 2 void lookup limit"))
      }
      return Ok(false)
    }
    let plen = if state.ip.is_v4() { plen4 } else { plen6 }
    for host in hosts {
      let addrs = collect_addrs(host, state.ip.is_v4(), lookup)
      if addrs.iter().any(a => addr_matches_prefix(state.ip, a, plen)) {
        return Ok(true)
      }
    }
    return Ok(false)
  }
  if low.has_prefix("include:") {
    if !state.charge_dns() {
      return Err(PermError("exceeded 10 DNS lookup limit"))
    }
    let target = expand_macros(
      mech[8:].to_owned(),
      domain,
      sender=state.sender,
      helo=state.helo,
      ip=state.ip,
    ).to_lower()
    return match eval_domain(target, lookup, state) {
      Pass(..) => Ok(true)
      Fail(..) | SoftFail(..) | Neutral(..) => Ok(false)
      TempError(msg) => Err(TempError(msg))
      PermError(msg) => Err(PermError(msg))
      None => Err(PermError("include target has no SPF record: " + target))
    }
  }
  if low.has_prefix("exists:") {
    if !state.charge_dns() {
      return Err(PermError("exceeded 10 DNS lookup limit"))
    }
    let target = expand_macros(
      mech[7:].to_owned(),
      domain,
      sender=state.sender,
      helo=state.helo,
      ip=state.ip,
    )
    let addrs = (lookup.a)(target) catch {
      e => return Err(TempError("exists lookup failed: " + e.to_string()))
    }
    if addrs.is_empty() && !state.charge_void() {
      return Err(PermError("exceeded 2 void lookup limit"))
    }
    return Ok(!addrs.is_empty())
  }
  if low == "ptr" || low.has_prefix("ptr:") {
    if !state.charge_dns() {
      return Err(PermError("exceeded 10 DNS lookup limit"))
    }
    let target = if low.has_prefix("ptr:") {
      expand_macros(
        mech[4:].to_owned(),
        domain,
        sender=state.sender,
        helo=state.helo,
        ip=state.ip,
      ).to_lower()
    } else {
      domain.to_lower()
    }
    let names = (lookup.ptr)(state.ip) catch {
      e => return Err(TempError("ptr lookup failed: " + e.to_string()))
    }
    return Ok(
      names
      .iter()
      .any(n => {
        let low_n = n.to_lower()
        low_n == target || low_n.has_suffix("." + target)
      }),
    )
  }
  Err(PermError("unknown SPF mechanism: " + mech))
}

///|
fn match_ip_cidr(ip : @moonip.Addr, spec : String, want_v4 : Bool) -> Bool {
  if ip.is_v4() != want_v4 {
    return false
  }
  let text = if spec.contains("/") {
    spec
  } else if want_v4 {
    spec + "/32"
  } else {
    spec + "/128"
  }
  let prefix = @moonip.Prefix::parse(text[:], strict=false) catch {
    _ => return false
  }
  prefix.contains(ip)
}

///|
fn addr_matches_prefix(
  ip : @moonip.Addr,
  candidate : @moonip.Addr,
  plen : Int32,
) -> Bool {
  if ip.is_v4() != candidate.is_v4() {
    return false
  }
  let prefix = @moonip.Prefix::new(candidate, plen) catch { _ => return false }
  prefix.contains(ip)
}

///|
fn collect_addrs(
  host : String,
  v4 : Bool,
  lookup : SpfLookup,
) -> Array[@moonip.Addr] {
  if v4 {
    (lookup.a)(host) catch {
      _ => []
    }
  } else {
    (lookup.aaaa)(host) catch {
      _ => []
    }
  }
}

///|
fn split_target_cidr(
  mech : String,
  domain : String,
  state : SpfState,
) -> (String, Int32, Int32) {
  let rest = match mech.find(":") {
    Some(i) => mech[i + 1:].to_owned()
    None =>
      match mech.find("/") {
        Some(i) => domain + mech[i:].to_owned()
        None => domain
      }
  }
  match rest.find("/") {
    Some(i) => {
      let host = expand_macros(
        rest[:i].to_owned(),
        domain,
        sender=state.sender,
        helo=state.helo,
        ip=state.ip,
      )
      let p = @string.parse_int(rest[i + 1:]) catch { _ => 32 }
      (host, if p > 32 { 32 } else { p }, if p > 128 { 128 } else { p })
    }
    None =>
      (
        expand_macros(
          rest,
          domain,
          sender=state.sender,
          helo=state.helo,
          ip=state.ip,
        ),
        32,
        128,
      )
  }
}
