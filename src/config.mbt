// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Shared parser and codec bounds for MIME messages and mail protocols.
#derive(Eq, Debug)
pub(all) struct Limits {
  max_bytes : Int32
  max_depth : Int32
  max_parts : Int32
  max_header_bytes : Int32
  max_line : Int32
}

///|
pub extend Limits with Eq::{equal, not_equal}

///|
pub extend Limits with Debug::{to_repr}

///|
/// Default safe limits for general email processing.
pub let limits : Limits = {
  max_bytes: 50 * 1024 * 1024,
  max_depth: 32,
  max_parts: 512,
  max_header_bytes: 256 * 1024,
  max_line: 998,
}

///|
/// Strict limits suitable for untrusted edge gateways or browser sandboxes.
pub let strict_limits : Limits = {
  max_bytes: 10 * 1024 * 1024,
  max_depth: 12,
  max_parts: 128,
  max_header_bytes: 64 * 1024,
  max_line: 998,
}

///|
/// Resolve `Limits` by merging a base record with flat optional overrides via
/// `@moonknob.Merge`.
#callsite(autofill(loc))
pub fn Limits::resolve(
  base? : Limits,
  max_bytes? : Int32,
  max_depth? : Int32,
  max_parts? : Int32,
  max_header_bytes? : Int32,
  max_line? : Int32,
  wins~ : @moonknob.Wins = Extra,
  clash~ : @moonknob.OnClash[Limits] = Ignore,
  loc~ : SourceLoc,
) -> Limits {
  let b = base.unwrap_or(limits)
  let m = @moonknob.Merge::new(wins)
  let merged : Limits = {
    max_bytes: m.pick("max_bytes", b.max_bytes, max_bytes),
    max_depth: m.pick("max_depth", b.max_depth, max_depth),
    max_parts: m.pick("max_parts", b.max_parts, max_parts),
    max_header_bytes: m.pick(
      "max_header_bytes",
      b.max_header_bytes,
      max_header_bytes,
    ),
    max_line: m.pick("max_line", b.max_line, max_line),
  }
  m.settle(clash, b, merged, "moonmail.Limits", loc~)
}

///|
/// Top-level configuration for message encoding, parsing, and SMTP/EAI modes.
#derive(Eq, Debug)
pub(all) struct MailConfig {
  utf8 : Bool
  strict : Bool
  line_len : Int32
  limits : Limits
}

///|
pub extend MailConfig with Eq::{equal, not_equal}

///|
pub extend MailConfig with Debug::{to_repr}

///|
/// Default mail configuration (RFC 5322 compatible, ASCII encoded words).
pub let config : MailConfig = {
  utf8: false,
  strict: false,
  line_len: 78,
  limits,
}

///|
/// Internationalized email configuration (RFC 6532 EAI UTF-8 headers).
pub let eai_config : MailConfig = {
  utf8: true,
  strict: false,
  line_len: 78,
  limits,
}

///|
/// Resolve `MailConfig` using `@moonknob.Merge` three-layer precedence
/// (`preset < base < flat`).
#callsite(autofill(loc))
pub fn MailConfig::resolve(
  base? : MailConfig,
  utf8? : Bool,
  strict? : Bool,
  line_len? : Int32,
  limits? : Limits,
  wins~ : @moonknob.Wins = Extra,
  clash~ : @moonknob.OnClash[MailConfig] = Ignore,
  loc~ : SourceLoc,
) -> MailConfig {
  let b = base.unwrap_or(config)
  let m = @moonknob.Merge::new(wins)
  let merged : MailConfig = {
    utf8: m.pick("utf8", b.utf8, utf8),
    strict: m.pick("strict", b.strict, strict),
    line_len: m.pick("line_len", b.line_len, line_len),
    limits: m.pick("limits", b.limits, limits),
  }
  m.settle(clash, b, merged, "moonmail.MailConfig", loc~)
}

///|
/// Classify message parsing and encoding errors for `@moonward` resilience.
pub impl @moonward.ErrorClassified for Refused with fn error_class(self) {
  match self {
    Header(_) | Address(_) | Boundary(_) | Encoding(_) | Charset(_) | Date =>
      @moonward.Refused
    Exceeded(..) => @moonward.Exceeded
  }
}

///|
pub fn Refused::error_class(self : Refused) -> @moonward.ErrorClass {
  @moonward.ErrorClassified::error_class(self)
}
