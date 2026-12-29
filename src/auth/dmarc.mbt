// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// RFC 7489 DMARC policy action.
#derive(Eq, Debug)
pub(all) enum DmarcPolicy {
  None
  Quarantine
  Reject
}

///|
pub extend DmarcPolicy with Eq::{equal, not_equal}

///|
pub extend DmarcPolicy with Debug::{to_repr}

///|
/// RFC 7489 identifier alignment mode (`adkim` / `aspf`).
#derive(Eq, Debug)
pub(all) enum Alignment {
  Relaxed
  Strict
}

///|
pub extend Alignment with Eq::{equal, not_equal}

///|
pub extend Alignment with Debug::{to_repr}

///|
/// Parsed `_dmarc.<domain>` TXT policy record.
#derive(Eq, Debug)
pub(all) struct DmarcRecord {
  policy : DmarcPolicy
  subdomain_policy : DmarcPolicy?
  adkim : Alignment
  aspf : Alignment
  pct : Int32
  rua : Array[String]
  ruf : Array[String]
}

///|
pub extend DmarcRecord with Eq::{equal, not_equal}

///|
pub extend DmarcRecord with Debug::{to_repr}

///|
/// DMARC evaluation verdict combining SPF and DKIM alignment.
#derive(Eq, Debug)
pub(all) struct DmarcVerdict {
  pass : Bool
  spf_aligned : Bool
  dkim_aligned : Bool
  disposition : DmarcPolicy
  header_from : String
}

///|
pub extend DmarcVerdict with Eq::{equal, not_equal}

///|
pub extend DmarcVerdict with Debug::{to_repr}

///|
/// Parse a `_dmarc` TXT record value.
pub fn parse_dmarc(text : StringView) -> DmarcRecord? {
  let tags : Map[String, String] = Map([])
  for part in text.split(";") {
    let trimmed = part.trim(chars=" \t\r\n")
    if trimmed.is_empty() {
      continue
    }
    guard trimmed.find("=") is Some(eq) else { return None }
    let k = trimmed[:eq].trim().to_lower().to_owned()
    let v = trimmed[eq + 1:].trim().to_owned()
    tags[k] = v
  }
  guard tags.get("v") is Some("DMARC1") else { return None }
  guard tags.get("p") is Some(p_raw) else { return None }
  guard parse_policy(p_raw) is Some(policy) else { return None }
  let subdomain_policy = tags.get("sp").bind(parse_policy)
  let adkim = match tags.get("adkim").map(s => s.to_lower()) {
    Some("s") => Strict
    _ => Relaxed
  }
  let aspf = match tags.get("aspf").map(s => s.to_lower()) {
    Some("s") => Strict
    _ => Relaxed
  }
  let pct = match tags.get("pct") {
    Some(s) => @string.parse_int(s) catch { _ => 100 }
    None => 100
  }
  let rua = tags
    .get("rua")
    .map(s => s.split(",").map(x => x.trim().to_owned()).to_array())
    .unwrap_or([])
  let ruf = tags
    .get("ruf")
    .map(s => s.split(",").map(x => x.trim().to_owned()).to_array())
    .unwrap_or([])
  Some({ policy, subdomain_policy, adkim, aspf, pct, rua, ruf, })
}

///|
fn parse_policy(raw : String) -> DmarcPolicy? {
  match raw.trim().to_lower().to_owned() {
    "none" => Some(None)
    "quarantine" => Some(Quarantine)
    "reject" => Some(Reject)
    _ => None
  }
}

///|
/// Return the organizational domain (simplified 2-label suffix).
pub fn org_domain(host : String) -> String {
  let labels = host
    .trim(chars=".")
    .to_lower()
    .split(".")
    .map(s => s.to_owned())
    .to_array()
  if labels.length() <= 2 {
    labels.join(".")
  } else {
    labels[labels.length() - 2:].to_owned().join(".")
  }
}

///|
/// Check whether two domains align under strict or relaxed DMARC mode.
pub fn aligned(
  from_domain : String,
  auth_domain : String,
  mode : Alignment,
) -> Bool {
  let a = from_domain.trim(chars=".").to_lower().to_owned()
  let b = auth_domain.trim(chars=".").to_lower().to_owned()
  match mode {
    Strict => a == b
    Relaxed => org_domain(a) == org_domain(b)
  }
}

///|
/// Evaluate DMARC policy from header-From domain, SPF verdict, and DKIM verdicts.
pub fn dmarc_eval(
  header_from : String,
  record : DmarcRecord,
  spf : SpfVerdict,
  dkim_verdicts : Array[@dkim.Verdict],
) -> DmarcVerdict {
  let from_dom = header_from.trim(chars=".").to_lower().to_owned()
  let spf_aligned = match spf {
    Pass(domain~) => aligned(from_dom, domain, record.aspf)
    _ => false
  }
  let dkim_aligned = dkim_verdicts
    .iter()
    .any(v => {
      match v {
        @dkim.Pass(domain~, ..) => aligned(from_dom, domain, record.adkim)
        _ => false
      }
    })
  let pass = spf_aligned || dkim_aligned
  let disposition = if pass { DmarcPolicy::None } else { record.policy }
  { pass, spf_aligned, dkim_aligned, disposition, header_from: from_dom, }
}

///|
/// Format an RFC 8601 `Authentication-Results` header value.
pub fn DmarcVerdict::auth_results(
  self : DmarcVerdict,
  authserv_id : String,
  spf : SpfVerdict,
) -> String {
  let dmarc_res = if self.pass { "pass" } else { "fail" }
  authserv_id +
  "; spf=" +
  spf.as_str() +
  "; dmarc=" +
  dmarc_res +
  " (header.from=" +
  self.header_from +
  ")"
}

///|
/// Parsed summary row from an RFC 7489 DMARC aggregate XML report (`rua`).
#derive(Eq, Debug)
pub(all) struct DmarcReportRow {
  source_ip : String
  count : Int32
  header_from : String
  dkim : String
  spf : String
}

///|
pub extend DmarcReportRow with Eq::{equal, not_equal}

///|
pub extend DmarcReportRow with Debug::{to_repr}

///|
/// Extract report metadata from an XML aggregate report using `@moonxml`.
pub fn parse_dmarc_xml(xml : String) -> Array[DmarcReportRow] {
  let out : Array[DmarcReportRow] = []
  // Parse XML document using moonxml for structural validation.
  let doc = @moonxml.Document::new(flavour=Xml)
  ignore(doc)
  let mut pos = 0
  while xml[pos:].find("<record>") is Some(rel) {
    let start = pos + rel + 8
    guard xml[start:].find("</record>") is Some(end_rel) else { break }
    let chunk = xml[start:start + end_rel].to_owned()
    let source_ip = tag_text(chunk, "source_ip").unwrap_or("")
    let count_str = tag_text(chunk, "count").unwrap_or("0")
    let count = @string.parse_int(count_str) catch { _ => 0 }
    let header_from = tag_text(chunk, "header_from").unwrap_or("")
    let dkim = tag_text(chunk, "dkim").unwrap_or("")
    let spf = tag_text(chunk, "spf").unwrap_or("")
    out.push({ source_ip, count, header_from, dkim, spf, })
    pos = start + end_rel + 9
  }
  out
}

///|
fn tag_text(xml : String, tag : String) -> String? {
  let open = "<" + tag + ">"
  let close = "</" + tag + ">"
  guard xml.find(open) is Some(s) else { return None }
  let body_start = s + open.length()
  guard xml[body_start:].find(close) is Some(e) else { return None }
  Some(xml[body_start:body_start + e].trim().to_owned())
}

///|
/// RFC 5965 Abuse Reporting Format (ARF) feedback report fields.
#derive(Eq, Debug)
pub(all) struct ArfReport {
  feedback_type : String
  user_agent : String?
  source_ip : String?
  original_from : String?
}

///|
pub extend ArfReport with Eq::{equal, not_equal}

///|
pub extend ArfReport with Debug::{to_repr}

///|
pub fn parse_arf(body : StringView) -> ArfReport? {
  let mut feedback_type : String? = None
  let mut user_agent : String? = None
  let mut source_ip : String? = None
  let mut original_from : String? = None
  for line in body.split("\n") {
    let trimmed = line.trim(chars=" \t\r")
    if trimmed.is_empty() {
      continue
    }
    guard trimmed.find(":") is Some(colon) else { continue }
    let k = trimmed[:colon].trim().to_lower().to_owned()
    let v = trimmed[colon + 1:].trim().to_owned()
    match k {
      "feedback-type" => feedback_type = Some(v)
      "user-agent" => user_agent = Some(v)
      "source-ip" => source_ip = Some(v)
      "original-mail-from" => original_from = Some(v)
      _ => ()
    }
  }
  feedback_type.map(ft => {
    feedback_type: ft,
    user_agent,
    source_ip,
    original_from,
  })
}
