// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// BIMI DNS TXT record (`default._bimi.<domain>`).
#derive(Eq, Debug)
pub(all) struct BimiRecord {
  logo_url : String
  authority_url : String?
}

///|
pub extend BimiRecord with Eq::{equal, not_equal}

///|
pub extend BimiRecord with Debug::{to_repr}

///|
/// Parse a BIMI DNS TXT record (`v=BIMI1; l=...; a=...`).
pub fn parse_bimi(text : StringView) -> BimiRecord? {
  let tags : Map[String, String] = Map([])
  for part in text.split(";") {
    let trimmed = part.trim(chars=" \t\r\n")
    if trimmed.is_empty() {
      continue
    }
    guard trimmed.find("=") is Some(eq) else { return None }
    tags[trimmed[:eq].trim().to_lower().to_owned()] = trimmed[eq + 1:]
      .trim()
      .to_owned()
  }
  guard tags.get("v") is Some("BIMI1") else { return None }
  guard tags.get("l") is Some(logo_url) && logo_url.has_prefix("https://") else {
    return None
  }
  let authority_url = tags
    .get("a")
    .bind(a => if a.is_empty() { None } else { Some(a) })
  Some({ logo_url, authority_url, })
}

///|
/// Return the default BIMI DNS query name for `domain`.
pub fn bimi_query(domain : String, selector~ : String = "default") -> String {
  selector + "._bimi." + domain.trim(chars=".").to_lower().to_owned()
}
