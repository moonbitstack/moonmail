// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// What one signature on a message comes to (RFC 6376 section 6.1, RFC 8601).
#derive(Eq, Debug)
pub(all) enum Verdict {
  Pass(domain~ : String, selector~ : String)
  Fail(domain~ : String, reason~ : String)
  PermError(String)
  TempError(String)
}

///|
pub extend Verdict with Eq::{equal, not_equal}

///|
pub extend Verdict with Debug::{to_repr}

///|
/// Check every `DKIM-Signature` on a message, top to bottom, one verdict each.
pub fn verify(
  message : BytesView,
  lookup : (String) -> String? raise,
  now~ : Int64,
) -> Array[Verdict] {
  let (fields, body) = split(message)
  fields
  .filter(f => f.name.to_lower() == "dkim-signature")
  .map(f => check(f, fields, body, lookup, now))
}

///|
fn check(
  field : Field,
  fields : Array[Field],
  body : BytesView,
  lookup : (String) -> String? raise,
  now : Int64,
) -> Verdict {
  let value = field.raw[field.raw.find(":").unwrap_or(0) + 1:].to_owned()
  guard tag_list(value) is Some(tags) else {
    return PermError("the signature's tags do not parse")
  }
  for name in ["v", "a", "b", "bh", "d", "h", "s"] {
    if !tags.contains(name) {
      return PermError("the signature has no " + name + "=")
    }
  }
  let domain = tags["d"]
  let selector = tags["s"]
  if tags["v"] != "1" {
    return PermError("v= is not 1")
  }
  let algorithm = tags["a"].to_lower()
  if !(algorithm is ("rsa-sha256" | "ed25519-sha256")) {
    return PermError("a=" + algorithm + " is not accepted")
  }
  let names = tags["h"].split(":").map(n => n.trim().to_owned()).to_array()
  if !names.iter().any(n => n.to_lower() == "from") {
    return PermError("h= does not cover From")
  }
  if tags.get("i") is Some(identity) {
    let at = identity
      .rev_find("@")
      .map(i => identity[i + 1:].to_lower().to_owned())
    guard at is Some(host) &&
      (host == domain.to_lower() || host.has_suffix("." + domain.to_lower())) else {
      return PermError("i= is not within d=")
    }
  }
  let (header_canon, body_canon) = match tags.get("c").map(c => c.to_lower()) {
    None => (Simple, Simple)
    Some(c) =>
      match c.split("/").map(p => p.trim().to_owned()).to_array() {
        ["simple"] => (Simple, Simple)
        ["relaxed"] => (Relaxed, Simple)
        [h, b] if canon_of(h) is Some(hc) && canon_of(b) is Some(bc) => (hc, bc)
        _ => return PermError("c= is not a canonicalization")
      }
  }
  let expiry = tags.get("x").map(x => number(x))
  if expiry is Some(Some(x)) {
    if tags.get("t").map(t => number(t)) is Some(Some(t)) && x < t {
      return PermError("x= is before t=")
    }
    if x < now {
      return Fail(domain~, reason="the signature expired")
    }
  }
  let mut canonical = canon_body(body, body_canon)
  if tags.get("l") is Some(l) {
    guard number(l) is Some(n) && n <= canonical.length().to_int64() else {
      return Fail(domain~, reason="l= is longer than the body")
    }
    canonical = canonical[:n.to_int()].to_owned()
  }
  let expected = @base64.decode_lossy(tags["bh"])
  if @sha2.hash(canonical[:]) != expected {
    return Fail(domain~, reason="the body hash does not match")
  }
  let name = selector + "._domainkey." + domain
  let record = lookup(name) catch {
    e =>
      return TempError(
        "the key for " + name + " could not be fetched: " + e.to_string(),
      )
  }
  guard record is Some(text) else {
    return PermError("no key is published at " + name)
  }
  guard tag_list(text) is Some(key_tags) else {
    return PermError("the key record does not parse")
  }
  let kind = key_tags.get("k").unwrap_or("rsa").to_lower()
  if (kind == "rsa") != (algorithm == "rsa-sha256") ||
    !(kind is ("rsa" | "ed25519")) {
    return PermError("the key is k=" + kind + " for a=" + algorithm)
  }
  if key_tags.get("h") is Some(hashes) &&
    !hashes.split(":").any(h => h.trim().to_lower() == "sha256") {
    return PermError("the key does not allow sha256")
  }
  if key_tags.get("s") is Some(services) &&
    !services.split(":").any(s => s.trim() is ("*" | "email")) {
    return PermError("the key is not for email")
  }
  let public = @base64.decode_lossy(key_tags.get("p").unwrap_or(""))
  if public.is_empty() {
    return PermError("the key is revoked")
  }
  let data = signed_data(fields, names, without_b(field.raw), header_canon)
  let signature = @base64.decode_lossy(tags["b"])
  let good = match kind {
    "rsa" =>
      match rsa_key(public) {
        Some(k) => k.verify(data[:], signature[:])
        None => return PermError("the RSA key does not parse")
      }
    _ => {
      let k = @ed25519.PublicKey::new(public[:]) catch {
        _ => return PermError("the Ed25519 key does not parse")
      }
      k.verify(@sha2.hash(data[:])[:], signature[:])
    }
  }
  if good {
    Pass(domain~, selector~)
  } else {
    Fail(domain~, reason="the signature does not verify")
  }
}

///|
fn rsa_key(der : Bytes) -> @rsa.PublicKey? {
  let parse = () => {
    let top = @asn1.only(der[:])
    let items = top.items()
    let key = if items.length() == 2 && items[1].tag == 0x03 {
      @asn1.only(items[1].bits().bytes[:]).items()
    } else {
      items
    }
    guard key is [n, e, ..] else { raise @asn1.Malformed("no modulus") }
    @rsa.PublicKey::new(n.value, e.value)
  }
  Some(parse()) catch {
    _ => None
  }
}
