// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// RFC 5228 Sieve script AST node errors.
#derive(Eq, Debug)
pub(all) suberror Refused {
  Syntax(at~ : Int32, why~ : String)
  Limit(kind~ : String, max~ : Int32)
}

///|
pub extend Refused with Eq::{equal, not_equal}

///|
pub extend Refused with Debug::{to_repr}

///|
/// Match comparator operator for Sieve string tests (including RFC 5231).
#derive(Eq, Debug)
pub(all) enum MatchOp {
  Is
  Contains
  Matches
  Gt
  Ge
  Lt
  Le
  Eq
  Ne
}

///|
pub extend MatchOp with Eq::{equal, not_equal}

///|
pub extend MatchOp with Debug::{to_repr}

///|
/// Address part selector (including RFC 5233 subaddress `detail`).
#derive(Eq, Debug)
pub(all) enum AddressPart {
  All
  LocalPart
  Domain
  Detail
}

///|
pub extend AddressPart with Eq::{equal, not_equal}

///|
pub extend AddressPart with Debug::{to_repr}

///|
/// Sieve boolean test expression.
#derive(Eq, Debug)
pub(all) enum Test {
  True
  False
  Not(Test)
  AllOf(Array[Test])
  AnyOf(Array[Test])
  Exists(Array[String])
  SizeOver(Int32)
  SizeUnder(Int32)
  Header(op~ : MatchOp, names~ : Array[String], keys~ : Array[String])
  Address(
    part~ : AddressPart,
    op~ : MatchOp,
    names~ : Array[String],
    keys~ : Array[String],
  )
  Envelope(
    part~ : AddressPart,
    op~ : MatchOp,
    names~ : Array[String],
    keys~ : Array[String],
  )
}

///|
pub extend Test with Eq::{equal, not_equal}

///|
pub extend Test with Debug::{to_repr}

///|
/// Sieve action or control-flow statement.
#derive(Eq, Debug)
pub(all) enum Stmt {
  Require(Array[String])
  Keep
  Discard
  Stop
  FileInto(String)
  Redirect(String)
  AddFlag(Array[String])
  Vacation(subject~ : String?, body~ : String)
  If(branches~ : Array[(Test, Array[Stmt])], else_body~ : Array[Stmt])
}

///|
pub extend Stmt with Eq::{equal, not_equal}

///|
pub extend Stmt with Debug::{to_repr}

///|
/// Parsed Sieve script.
#derive(Eq, Debug)
pub(all) struct Script {
  stmts : Array[Stmt]
}

///|
pub extend Script with Eq::{equal, not_equal}

///|
pub extend Script with Debug::{to_repr}

///|
/// Action produced by evaluating a Sieve script.
#derive(Eq, Debug)
pub(all) enum Action {
  Keep
  Discard
  FileInto(String)
  Redirect(String)
  AddFlag(Array[String])
  Vacation(subject~ : String?, body~ : String)
}

///|
pub extend Action with Eq::{equal, not_equal}

///|
pub extend Action with Debug::{to_repr}

///|
/// Open action sink trait so callers can bind Sieve filtering to any mailbox
/// store or MTA pipeline.
pub(open) trait ActionSink {
  fn apply(Self, Action) -> Unit
}

///|
/// Default collector sink recording every emitted action in order.
pub struct CollectSink {
  actions : Array[Action]
}

///|
pub fn CollectSink::new() -> CollectSink {
  { actions: [], }
}

///|
pub impl ActionSink for CollectSink with fn apply(self, action) {
  self.actions.push(action)
}
