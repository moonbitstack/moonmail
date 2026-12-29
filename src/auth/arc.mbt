// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// RFC 8617 ARC chain validation status (`cv=`).
#derive(Eq, Debug)
pub(all) enum ArcStatus {
  None
  Pass
  Fail
}

///|
pub extend ArcStatus with Eq::{equal, not_equal}

///|
pub extend ArcStatus with Debug::{to_repr}

///|
pub fn ArcStatus::as_str(self : ArcStatus) -> String {
  match self {
    None => "none"
    Pass => "pass"
    Fail => "fail"
  }
}

///|
/// One hop's ARC header triplet (RFC 8617 section 4.1).
#derive(Eq, Debug)
pub(all) struct ArcSet {
  instance : Int32
  aar : String
  ams : String
  as_ : String
  cv : ArcStatus
}

///|
pub extend ArcSet with Eq::{equal, not_equal}

///|
pub extend ArcSet with Debug::{to_repr}

///|
/// Extract tag `name=` value from a semicolon-delimited ARC header.
fn arc_tag(header : String, name : String) -> String? {
  for seg in header.split(";") {
    let trimmed = seg.trim(chars=" \t\r\n")
    guard trimmed.find("=") is Some(eq) else { continue }
    let k = trimmed[:eq].trim().to_owned()
    if k == name {
      return Some(trimmed[eq + 1:].trim().to_owned())
    }
  }
  None
}

///|
fn parse_cv(raw : String) -> ArcStatus? {
  match raw.to_lower() {
    "none" => Some(None)
    "pass" => Some(Pass)
    "fail" => Some(Fail)
    _ => None
  }
}

///|
/// Verify structural continuity of an ARC chain (`1 <= i <= 50`, strictly
/// increasing consecutive instance numbers, and `cv=none` at `i=1`).
pub fn arc_verify(sets : ArrayView[ArcSet]) -> ArcStatus {
  if sets.is_empty() {
    return None
  }
  if sets.length() > 50 {
    return Fail
  }
  for idx, set in sets {
    let want = idx + 1
    if set.instance != want || set.instance < 1 || set.instance > 50 {
      return Fail
    }
    if want == 1 && set.cv != None {
      return Fail
    }
    if want > 1 && set.cv == None {
      return Fail
    }
    if set.cv == Fail {
      return Fail
    }
    if set.aar.is_empty() || set.ams.is_empty() || set.as_.is_empty() {
      return Fail
    }
  }
  Pass
}

///|
/// Seal a message hop by producing the next `ArcSet` (`AAR`, `AMS`, `AS`) signed
/// with an Ed25519 key (RFC 8617 / RFC 8463).
pub fn arc_seal(
  previous : ArrayView[ArcSet],
  body : BytesView,
  authserv_id : String,
  auth_results : String,
  domain : String,
  selector : String,
  key : @ed25519.PrivateKey,
  timestamp? : Int64,
) -> ArcSet? {
  let prev_status = arc_verify(previous)
  let next_i = previous.length() + 1
  if next_i > 50 {
    return None
  }
  let cv = if next_i == 1 {
    ArcStatus::None
  } else if prev_status == Pass {
    ArcStatus::Pass
  } else {
    ArcStatus::Fail
  }
  let t_part = match timestamp {
    Some(t) => "; t=" + t.to_string()
    None => ""
  }
  let bh = @base64.encode(@sha2.hash(body)[:])
  let aar = "i=" + next_i.to_string() + "; " + authserv_id + "; " + auth_results
  let ams_unsigned = "i=" +
    next_i.to_string() +
    "; a=ed25519-sha256; d=" +
    domain +
    "; s=" +
    selector +
    t_part +
    "; bh=" +
    bh +
    "; b="
  let ams_sig = @base64.encode(
    key.sign(@sha2.hash(@utf8.encode(ams_unsigned)[:])[:])[:],
  )
  let ams = ams_unsigned + ams_sig
  let as_unsigned = "i=" +
    next_i.to_string() +
    "; cv=" +
    cv.as_str() +
    "; a=ed25519-sha256; d=" +
    domain +
    "; s=" +
    selector +
    t_part +
    "; b="
  let as_sig = @base64.encode(
    key.sign(@sha2.hash(@utf8.encode(as_unsigned)[:])[:])[:],
  )
  let as_ = as_unsigned + as_sig
  Some({ instance: next_i, aar, ams, as_, cv, })
}

///|
/// Parse ARC instance number from any ARC header field value.
pub fn arc_instance(header : String) -> Int32? {
  arc_tag(header, "i").bind(s => {
    let n = @string.parse_int(s) catch { _ => return None }
    if n >= 1 && n <= 50 {
      Some(n)
    } else {
      None
    }
  })
}

///|
/// Parse `cv=` status from an `ARC-Seal` header value.
pub fn arc_cv(header : String) -> ArcStatus? {
  arc_tag(header, "cv").bind(parse_cv)
}
