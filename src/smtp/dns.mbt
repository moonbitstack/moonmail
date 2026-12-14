// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// One MX target returned by DNS, ordered by ascending preference.
/// A preference of `0` with `is_null()` (`""` or `"."`) signals RFC 7505 Null MX
/// — the domain accepts no mail.
#derive(Eq, Debug)
pub(all) struct MxRecord {
  preference : Int32
  exchange : String
}

///|
pub extend MxRecord with Eq::{equal, not_equal}

///|
pub extend MxRecord with Debug::{to_repr}

///|
/// Whether this record is an RFC 7505 Null MX (`0 .`).
pub fn MxRecord::is_null(self : MxRecord) -> Bool {
  self.exchange == "" || self.exchange == "."
}

///|
/// Encode a DNS wire-format MX query for `domain` (IDNA-normalized).
pub fn mx_query(
  domain : StringView,
  id~ : Int32 = 1,
) -> Bytes raise @moondns.Refused {
  let name = @moondns.Name::parse(domain, idna=true)
  @moondns.Message::query(id~, name, @moondns.RecordType::MX).encode()
}

///|
/// Decode a DNS wire-format response and return all MX answers sorted by
/// ascending `preference` (RFC 5321 section 5.1), breaking ties deterministically
/// by `exchange`.
pub fn mx_records(
  response : BytesView,
) -> Array[MxRecord] raise @moondns.Refused {
  let msg = @moondns.Message::decode(response)
  let records : Array[MxRecord] = []
  for rr in msg.answers {
    if rr.rdata is MX(preference~, exchange~) {
      records.push({ preference, exchange: exchange.to_ascii(), })
    }
  }
  records.sort_by((a, b) => {
    let cmp = a.preference.compare(b.preference)
    if cmp != 0 {
      cmp
    } else {
      a.exchange.compare(b.exchange)
    }
  })
  records
}
