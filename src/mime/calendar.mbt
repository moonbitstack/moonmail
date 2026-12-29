// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// RFC 6047 iTIP calendar invitation method carried in
/// `text/calendar; method=...`.
#derive(Eq, Debug)
pub(all) enum CalendarMethod {
  Request
  Reply
  Cancel
  Custom(String)
}

///|
pub extend CalendarMethod with Eq::{equal, not_equal}

///|
pub extend CalendarMethod with Debug::{to_repr}

///|
pub fn CalendarMethod::as_str(self : CalendarMethod) -> String {
  match self {
    Request => "REQUEST"
    Reply => "REPLY"
    Cancel => "CANCEL"
    Custom(s) => s
  }
}

///|
pub fn CalendarMethod::parse(text : StringView) -> CalendarMethod {
  match text.trim().to_upper().to_owned() {
    "REQUEST" => Request
    "REPLY" => Reply
    "CANCEL" => Cancel
    other => Custom(other)
  }
}

///|
/// Email calendar invitation wrapping `@moondate/ical.Calendar` directly
/// (zero re-implementation of RFC 5545 or RFC 8984 parsers).
#derive(Eq, Debug)
pub(all) struct CalendarInvite {
  method_ : CalendarMethod
  calendar : @ical.Calendar
}

///|
pub extend CalendarInvite with Eq::{equal, not_equal}

///|
pub extend CalendarInvite with Debug::{to_repr}

///|
pub fn CalendarInvite::new(
  method_ : CalendarMethod,
  calendar : @ical.Calendar,
) -> CalendarInvite {
  { method_, calendar, }
}

///|
/// Parse an iCalendar payload via `@moondate/ical.parse`.
pub fn CalendarInvite::parse(
  text : StringView,
  method_? : CalendarMethod,
) -> CalendarInvite raise @ical.Refused {
  let calendar = @ical.parse(text)
  let m = match method_ {
    Some(explicit) => explicit
    None =>
      match calendar.method_ {
        Some(raw) => CalendarMethod::parse(raw)
        None => Request
      }
  }
  { method_: m, calendar, }
}

///|
/// Render the calendar as folded RFC 5545 text via `@moondate/ical`.
pub fn CalendarInvite::to_ical(self : CalendarInvite) -> String {
  let cal : @ical.Calendar = {
    ..self.calendar,
    method_: Some(self.method_.as_str()),
  }
  cal.to_ical()
}

///|
/// Convert to a MIME `Attachment` (`text/calendar; charset=utf-8; method=...`).
pub fn CalendarInvite::to_attachment(
  self : CalendarInvite,
  name~ : String = "invite.ics",
) -> @moonmail.Attachment {
  let media_type = "text/calendar; charset=utf-8; method=" +
    self.method_.as_str()
  @moonmail.Attachment::new(
    name,
    @utf8.encode(self.to_ical()),
    media_type~,
    inline=false,
  )
}

///|
/// Extract the first `text/calendar` invitation from a `@moonmail.Message`.
pub fn CalendarInvite::from_message(
  message : @moonmail.Message,
) -> CalendarInvite? raise @ical.Refused {
  match find_calendar_part(message) {
    Some((text, ct_method)) => {
      let m = ct_method.map(s => CalendarMethod::parse(s))
      Some(CalendarInvite::parse(text[:], method_?=m))
    }
    None => None
  }
}

///|
/// Convert the invitation's calendar objects to RFC 8984 JSCalendar via
/// `@moondate/jscal.from_ical`.
pub fn CalendarInvite::to_jscal(
  self : CalendarInvite,
) -> Array[@jscal.JsObject] raise @jscal.Refused {
  @jscal.from_ical(self.calendar)
}

///|
/// Construct a `CalendarInvite` from RFC 8984 JSCalendar objects via
/// `@moondate/jscal.to_ical`.
pub fn CalendarInvite::from_jscal(
  objects : Array[@jscal.JsObject],
  method_~ : CalendarMethod = Request,
  prodid? : String,
) -> CalendarInvite raise @jscal.Refused {
  let calendar = match prodid {
    Some(p) => @jscal.to_ical(objects, prodid=p)
    None => @jscal.to_ical(objects)
  }
  { method_, calendar, }
}

///|
fn find_calendar_part(message : @moonmail.Message) -> (String, String?)? {
  let ct = message.content_type()
  match message.body {
    Leaf(bytes) if ct.essence == "text/calendar" =>
      Some((@utf8.decode_lossy(bytes[:]), ct.param("method")))
    Multipart(parts) => {
      for p in parts {
        if find_calendar_part(p) is Some(found) {
          return Some(found)
        }
      }
      None
    }
    Embedded(inner) => find_calendar_part(inner)
    _ => None
  }
}
