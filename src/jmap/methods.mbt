// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// The arguments every `/queryChanges` takes (RFC 8620 section 5.6): how to
/// turn the old result into the new one without fetching it again.
fn query_changes_args(
  account : String,
  since_query_state : String,
  filter : Json?,
  sort : Array[Comparator]?,
  max_changes : Int32?,
  up_to_id : String?,
  calculate_total : Bool?,
) -> Array[(String, Json)] {
  let args : Array[(String, Json)] = [
    ("accountId", Json::string(account)),
    ("sinceQueryState", Json::string(since_query_state)),
  ]
  args.push(maybe_filter(filter))
  args.push(maybe_comparators(sort))
  match max_changes {
    Some(value) => args.push(("maxChanges", number(value)))
    None => ()
  }
  match up_to_id {
    Some(value) => args.push(("upToId", Json::string(value)))
    None => ()
  }
  match calculate_total {
    Some(value) => args.push(("calculateTotal", Json::boolean(value)))
    None => ()
  }
  args
}

///|
/// A standard `/get` (RFC 8620 section 5.1): the objects of one type, whole or
/// narrowed to the properties a page shows.
pub fn Request::get(
  self : Request,
  account : String,
  kind : Kind,
  ids? : Array[String],
  properties? : Array[String],
) -> String {
  self.using_capability(kind.capability())
  self.call(kind.name() + "/get", object(get_args(account, ids, properties)))
}

///|
/// A standard `/changes` (RFC 8620 section 5.2): what happened since a state
/// string, as created, updated and destroyed ids.
pub fn Request::changes(
  self : Request,
  account : String,
  kind : Kind,
  since_state~ : String,
  max_changes? : Int32,
) -> String {
  self.using_capability(kind.capability())
  self.call(
    kind.name() + "/changes",
    object(changes_args(account, since_state, max_changes)),
  )
}

///|
/// A standard `/set` (RFC 8620 section 5.3): create, update and destroy in one
/// call, each record answered for itself.
pub fn Request::set(
  self : Request,
  account : String,
  kind : Kind,
  create? : Map[String, Json],
  update? : Map[String, Json],
  destroy? : Array[String],
  if_in_state? : String,
) -> String {
  self.using_capability(kind.capability())
  self.call(
    kind.name() + "/set",
    object(set_args(account, create, update, destroy, if_in_state)),
  )
}

///|
/// A standard `/query` (RFC 8620 section 5.5): the ids that match, in the order
/// asked for, from `position` on.
pub fn Request::query(
  self : Request,
  account : String,
  kind : Kind,
  filter? : Json,
  sort? : Array[Comparator],
  position? : Int32,
  anchor? : String,
  anchor_offset? : Int32,
  limit? : Int32,
  calculate_total? : Bool,
) -> String {
  self.using_capability(kind.capability())
  self.call(
    kind.name() + "/query",
    object(
      query_args(
        account, filter, sort, position, anchor, anchor_offset, limit, calculate_total,
      ),
    ),
  )
}

///|
/// A standard `/queryChanges` (RFC 8620 section 5.6): the difference between
/// two results of the same query, which is how a list updates without being
/// fetched again.
pub fn Request::query_changes(
  self : Request,
  account : String,
  kind : Kind,
  since_query_state~ : String,
  filter? : Json,
  sort? : Array[Comparator],
  max_changes? : Int32,
  up_to_id? : String,
  calculate_total? : Bool,
) -> String {
  self.using_capability(kind.capability())
  self.call(
    kind.name() + "/queryChanges",
    object(
      query_changes_args(
        account, since_query_state, filter, sort, max_changes, up_to_id, calculate_total,
      ),
    ),
  )
}

///|
/// A standard `/copy` (RFC 8620 section 5.4): records of one account written
/// into another. `create` maps a creation id to an object whose `id` is the
/// record in the source account; the properties beside it replace what the
/// source holds.
pub fn Request::copy(
  self : Request,
  from_account~ : String,
  account~ : String,
  kind~ : Kind,
  create~ : Map[String, Json],
  if_from_in_state? : String,
  if_in_state? : String,
  on_success_destroy_original? : Bool,
  destroy_from_if_in_state? : String,
) -> String {
  self.using_capability(kind.capability())
  let args : Array[(String, Json)] = [
    ("fromAccountId", Json::string(from_account)),
  ]
  args.push(maybe_string("ifFromInState", if_from_in_state))
  args.push(("accountId", Json::string(account)))
  args.push(maybe_string("ifInState", if_in_state))
  args.push(maybe_objects("create", Some(create)))
  match on_success_destroy_original {
    Some(value) => args.push(("onSuccessDestroyOriginal", Json::boolean(value)))
    None => ()
  }
  args.push(maybe_string("destroyFromIfInState", destroy_from_if_in_state))
  self.call(kind.name() + "/copy", object(args))
}

///|
/// `Core/echo` (RFC 8620 section 4): the arguments come back unchanged. It
/// costs a server nothing and tells a client whether its credentials, its URL
/// and its document format are right before anything else is attempted.
pub fn Request::echo(self : Request, values : Json) -> String {
  self.using_capability("urn:ietf:params:jmap:core")
  self.call("Core/echo", values)
}
