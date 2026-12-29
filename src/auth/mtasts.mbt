// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// RFC 8461 MTA-STS enforcement mode.
#derive(Eq, Debug)
pub(all) enum MtaStsMode {
  Enforce
  Testing
  None
}

///|
pub extend MtaStsMode with Eq::{equal, not_equal}

///|
pub extend MtaStsMode with Debug::{to_repr}

///|
/// RFC 8461 MTA-STS policy document.
#derive(Eq, Debug)
pub(all) struct MtaStsPolicy {
  version : String
  mode : MtaStsMode
  mx : Array[String]
  max_age : Int64
}

///|
pub extend MtaStsPolicy with Eq::{equal, not_equal}

///|
pub extend MtaStsPolicy with Debug::{to_repr}

///|
/// Parse an RFC 8461 MTA-STS policy file.
pub fn parse_mtasts(text : StringView) -> MtaStsPolicy? {
  let mut version = ""
  let mut mode : MtaStsMode? = None
  let mx : Array[String] = []
  let mut max_age : Int64 = 0L
  for line in text.split("\n") {
    let trimmed = line.trim(chars=" \t\r")
    if trimmed.is_empty() {
      continue
    }
    guard trimmed.find(":") is Some(colon) else { return None }
    let k = trimmed[:colon].trim().to_lower().to_owned()
    let v = trimmed[colon + 1:].trim().to_owned()
    match k {
      "version" => version = v
      "mode" =>
        mode = match v.to_lower() {
          "enforce" => Some(Enforce)
          "testing" => Some(Testing)
          "none" => Some(None)
          _ => return None
        }
      "mx" => mx.push(v.to_lower())
      "max_age" => max_age = @string.parse_int64(v) catch { _ => return None }
      _ => ()
    }
  }
  if version != "STSv1" {
    return None
  }
  mode.map(m => { version, mode: m, mx, max_age, })
}

///|
/// Check whether an MX hostname matches this policy's `mx` patterns,
/// supporting leading wildcard `*.example.com` (RFC 8461 section 4.1).
pub fn MtaStsPolicy::allows_mx(self : MtaStsPolicy, host : String) -> Bool {
  let h = host.trim(chars=".").to_lower().to_owned()
  self.mx
  .iter()
  .any(pattern => {
    if pattern.has_prefix("*.") {
      let suffix = pattern[1:].to_owned()
      h.has_suffix(suffix) &&
      h.length() > suffix.length() &&
      !h[:h.length() - suffix.length()].contains(".")
    } else {
      h == pattern
    }
  })
}

///|
/// RFC 8460 TLS-RPT summary report model.
#derive(Eq, Debug)
pub(all) struct TlsRptReport {
  organization : String
  contact : String
  report_id : String
  successful : Int32
  failed : Int32
}

///|
pub extend TlsRptReport with Eq::{equal, not_equal}

///|
pub extend TlsRptReport with Debug::{to_repr}

///|
pub fn TlsRptReport::to_json(self : TlsRptReport) -> @json.Json {
  @json.Json::object({
    "organization-name": @json.Json::string(self.organization),
    "contact-info": @json.Json::string(self.contact),
    "report-id": @json.Json::string(self.report_id),
    "policies": @json.Json::array([
      @json.Json::object({
        "summary": @json.Json::object({
          "total-successful-session-count": @json.Json::number(
            self.successful.to_double(),
          ),
          "total-failure-session-count": @json.Json::number(
            self.failed.to_double(),
          ),
        }),
      }),
    ]),
  })
}

///|
/// RFC 7672 DANE `TLSA` record match helper for `selector` and `matching`.
pub fn tlsa_matches(
  der_bytes : BytesView,
  matching_type : Int32,
  expected : BytesView,
) -> Bool {
  match matching_type {
    0 => der_bytes == expected
    1 => @sha2.hash(der_bytes)[:] == expected
    _ => false
  }
}
