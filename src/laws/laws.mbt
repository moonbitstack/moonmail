///|
/// Clamp an RFC 5322 email line wrap length to `[76, 998]` octets.
pub fn clamp_line_len(
  n : Int32,
) -> Int32 where {
  proof_ensure: r => valid_line_len(r),
} {
  if n < 76 {
    76
  } else if n > 998 {
    998
  } else {
    n
  }
}

///|
/// Compute the remaining SMTP recipient budget for a transaction.
pub fn remaining_rcpt_budget(
  used : Int32,
  limit : Int32,
) -> Int32 where {
  proof_require: used >= 0 && limit >= 0 && used <= limit,
  proof_ensure: r => r >= 0 && used + r == limit,
} {
  limit - used
}

///|
/// Verify that an SMTP three-digit reply code lies in `[100, 599]`.
pub fn valid_smtp_reply(
  code : Int32,
) -> Bool where {
  proof_require: code >= 100 && code <= 599,
  proof_ensure: r => r,
} {
  code >= 100 && code <= 599
}

///|
/// RFC 7208 section 4.6.4: SPF DNS lookup mechanism count must never exceed 10.
pub fn spf_lookup_budget(
  used : Int32,
) -> Int32 where {
  proof_require: used >= 0 && used <= 10,
  proof_ensure: r => r >= 0 && r <= 10 && used + r == 10,
} {
  10 - used
}

///|
/// RFC 8617 section 4.1: ARC instance numbers must lie strictly in `[1, 50]`.
pub fn valid_arc_instance(
  i : Int32,
) -> Bool where {
  proof_require: i >= 1 && i <= 50,
  proof_ensure: r => r,
} {
  i >= 1 && i <= 50
}

///|
/// RFC 9051 / RFC 7162: IMAP UID and MODSEQ values strictly advance on update.
pub fn next_uid(
  current : Int32,
) -> Int32 where {
  proof_require: current >= 1 && current < 2147483647,
  proof_ensure: r => r > current && r >= 2,
} {
  current + 1
}

///|
/// RFC 8620 section 6.3: JMAP batched method call count stays within budget.
pub fn jmap_batch_budget(
  calls : Int32,
  max_calls : Int32,
) -> Int32 where {
  proof_require: calls >= 0 && max_calls >= 1 && calls <= max_calls,
  proof_ensure: r => r >= 0 && calls + r == max_calls,
} {
  max_calls - calls
}
