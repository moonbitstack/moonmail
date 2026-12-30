// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Injectable HTTP transport seam for `JmapClient` so callers can bind any
/// HTTP client or deterministic offline mock.
pub(open) trait JmapTransport {
  async fn get(Self, String) -> Bytes
  async fn post(Self, String, Bytes) -> Bytes
}

///|
/// Async JMAP client supporting session discovery, batched method calls, and
/// EventSource `StateChange` decoding via `@moonhttp/sse`.
pub struct JmapClient {
  transport : &JmapTransport
  session_url : String
  mut api_url : String?
}

///|
pub fn JmapClient::new(
  transport : &JmapTransport,
  session_url : String,
) -> JmapClient {
  { transport, session_url, api_url: None, }
}

///|
/// Fetch and decode the RFC 8620 `Session` resource, caching `apiUrl`.
pub async fn JmapClient::discover(self : JmapClient) -> @jmap.Session {
  let raw = self.transport.get(self.session_url)
  let session = @jmap.Session::parse(
    self.session_url,
    @utf8.decode_lossy(raw[:]),
  )
  self.api_url = Some(session.api_url)
  session
}

///|
/// Execute a batched `@jmap.Request` against the discovered `apiUrl`.
pub async fn JmapClient::call(
  self : JmapClient,
  request : @jmap.Request,
) -> @jmap.Response {
  let url = match self.api_url {
    Some(u) => u
    None => self.discover().api_url
  }
  let payload = @utf8.encode(@moonjson.dumps(request.to_json()))
  let raw = self.transport.post(url, payload)
  @jmap.Response::parse(@utf8.decode_lossy(raw[:]))
}

///|
/// Decode RFC 8620 `StateChange` events from an EventSource (SSE) text chunk
/// using `@moonhttp/sse.decode`.
pub fn parse_state_stream(sse_chunk : StringView) -> Array[@jmap.StateChange] {
  let out : Array[@jmap.StateChange] = []
  for event in @sse.decode(sse_chunk) {
    let json = @moonjson.loads(event.data[:], flavor=@moonjson.strict) catch {
      _ => continue
    }
    if @jmap.StateChange::parse(json) is Some(sc) {
      out.push(sc)
    }
  }
  out
}
