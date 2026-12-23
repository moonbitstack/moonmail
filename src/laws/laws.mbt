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
