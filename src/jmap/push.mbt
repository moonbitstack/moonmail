// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// RFC 8620 section 7.1 `StateChange` push payload.
#derive(Eq, Debug)
pub(all) struct StateChange {
  changed : Map[String, Map[String, String]]
}

///|
pub extend StateChange with Eq::{equal, not_equal}

///|
pub extend StateChange with Debug::{to_repr}

///|
/// Parse a JMAP `StateChange` JSON object (`@type: "StateChange"`).
pub fn StateChange::parse(json : Json) -> StateChange? {
  match json {
    { "@type": String("StateChange"), "changed": Object(accounts), .. } => {
      let changed : Map[String, Map[String, String]] = Map([])
      for account, value in accounts {
        match value {
          Object(types) => {
            let map : Map[String, String] = Map([])
            for k, v in types {
              if v is String(state) {
                map[k] = state
              }
            }
            changed[account] = map
          }
          _ => ()
        }
      }
      Some({ changed, })
    }
    _ => None
  }
}

///|
/// RFC 8887 JMAP-over-WebSocket frame representation.
#derive(Eq, Debug)
pub(all) enum WsFrame {
  Request(request_id~ : String?, body~ : Json)
  EnablePush(data_types~ : Array[String]?)
  DisablePush
  State(StateChange)
  Unknown(Json)
}

///|
pub extend WsFrame with Eq::{equal, not_equal}

///|
pub extend WsFrame with Debug::{to_repr}

///|
/// Encode a `WsFrame` into RFC 8887 JSON text.
pub fn WsFrame::encode(self : WsFrame) -> Json {
  match self {
    Request(request_id~, body~) =>
      match request_id {
        Some(id) =>
          match body {
            Object(fields) => {
              let out : Map[String, Json] = Map([])
              out["@type"] = Json::string("Request")
              out["id"] = Json::string(id)
              for k, v in fields {
                out[k] = v
              }
              Json::object(out)
            }
            _ => body
          }
        None => body
      }
    EnablePush(data_types~) =>
      match data_types {
        Some(list) =>
          {
            "@type": "WebSocketPushEnable",
            "dataTypes": Json::array(list.map(s => Json::string(s))),
          }
        None => { "@type": "WebSocketPushEnable" }
      }
    DisablePush => { "@type": "WebSocketPushDisable" }
    State(sc) => {
      let changed : Map[String, Json] = Map([])
      for acct, types in sc.changed {
        let inner : Map[String, Json] = Map([])
        for k, v in types {
          inner[k] = Json::string(v)
        }
        changed[acct] = Json::object(inner)
      }
      { "@type": "StateChange", "changed": Json::object(changed) }
    }
    Unknown(j) => j
  }
}

///|
/// Decode an RFC 8887 JSON WebSocket frame.
pub fn WsFrame::decode(json : Json) -> WsFrame {
  match json {
    { "@type": String("StateChange"), .. } =>
      match StateChange::parse(json) {
        Some(sc) => State(sc)
        None => Unknown(json)
      }
    { "@type": String("WebSocketPushDisable"), .. } => DisablePush
    { "@type": String("WebSocketPushEnable"), .. } => {
      let dt = match json {
        { "dataTypes": Array(arr), .. } =>
          Some(
            arr.filter_map(item => {
              match item {
                String(s) => Some(s)
                _ => None
              }
            }),
          )
        _ => None
      }
      EnablePush(data_types=dt)
    }
    _ => Unknown(json)
  }
}
