// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Encode a DNS wire-format TXT query for `name` (IDNA-normalized).
pub fn txt_query(
  name : StringView,
  id~ : Int32 = 1,
) -> Bytes raise @moondns.Refused {
  let qname = @moondns.Name::parse(name, idna=true)
  @moondns.Message::query(id~, qname, @moondns.RecordType::TXT).encode()
}

///|
/// Encode a DNS wire-format TXT query for `<selector>._domainkey.<domain>`.
pub fn dkim_query(
  selector : StringView,
  domain : StringView,
  id~ : Int32 = 1,
) -> Bytes raise @moondns.Refused {
  txt_query(selector.to_owned() + "._domainkey." + domain.to_owned(), id~)
}

///|
/// Encode a DNS wire-format TXT query for `_dmarc.<domain>`.
pub fn dmarc_query(
  domain : StringView,
  id~ : Int32 = 1,
) -> Bytes raise @moondns.Refused {
  txt_query("_dmarc." + domain.to_owned(), id~)
}

///|
/// Decode a DNS wire-format response and return every TXT answer string,
/// concatenating multi-chunk character-strings in order (RFC 6376 section 3.6.2.2).
pub fn txt_records(
  response : BytesView,
) -> Array[String] raise @moondns.Refused {
  let msg = @moondns.Message::decode(response)
  let out : Array[String] = []
  for rr in msg.answers {
    if rr.rdata is TXT(chunks) {
      let buf = Buffer()
      for chunk in chunks {
        buf.write_bytesview(chunk[:])
      }
      out.push(@utf8.decode_lossy(buf.contents()[:]))
    }
  }
  out
}

///|
/// Extract the first SPF policy (`v=spf1` or `v=spf1 ...`, RFC 7208 section 4.5)
/// from a DNS wire-format TXT response.
pub fn spf_record(response : BytesView) -> String? raise @moondns.Refused {
  for txt in txt_records(response) {
    let lower = txt.to_lower()
    if lower == "v=spf1" || lower.has_prefix("v=spf1 ") {
      return Some(txt)
    }
  }
  None
}

///|
/// Extract the first DMARC policy (`v=DMARC1;...`, RFC 7489 section 6.6.3)
/// from a DNS wire-format TXT response.
pub fn dmarc_record(response : BytesView) -> String? raise @moondns.Refused {
  for txt in txt_records(response) {
    let trimmed = txt.trim()
    if trimmed.has_prefix("v=DMARC1") {
      let rest = trimmed[8:].trim_start()
      if rest.has_prefix(";") {
        return Some(txt)
      }
    }
  }
  None
}

///|
/// Extract the DKIM public-key TXT record (`v=DKIM1` or `p=...`) from a DNS
/// wire-format TXT response, suitable for wiring directly into [`verify`].
pub fn dkim_record(response : BytesView) -> String? raise @moondns.Refused {
  for txt in txt_records(response) {
    if tag_list(txt) is Some(tags) &&
      (tags.get("v") is Some("DKIM1") || tags.contains("p")) {
      return Some(txt)
    }
  }
  None
}
