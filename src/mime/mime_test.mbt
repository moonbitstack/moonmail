// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
struct StubSigner {
  tag : String
}

///|
impl @mime.MailSigner for StubSigner with fn protocol(_self) {
  "application/pkcs7-signature"
}

///|
impl @mime.MailSigner for StubSigner with fn micalg(_self) {
  "sha-256"
}

///|
impl @mime.MailSigner for StubSigner with fn sign(self, data) {
  let out = Buffer()
  out.write_bytesview(@utf8.encode(self.tag + ":"))
  out.write_bytesview(data)
  out.to_bytes()
}

///|
impl @mime.MailSigner for StubSigner with fn verify(self, data, sig) {
  let out = Buffer()
  out.write_bytesview(@utf8.encode(self.tag + ":"))
  out.write_bytesview(data)
  out.to_bytes()[:] == sig
}

///|
test "mime: streaming MimeReader scans multipart and enforces limits" {
  let raw = b"From: a@example.com\r\nContent-Type: multipart/mixed; boundary=\"b1\"\r\n\r\n--b1\r\nContent-Type: text/plain\r\n\r\nhello\r\n--b1\r\nContent-Type: text/plain\r\n\r\nworld\r\n--b1--\r\n"
  let reader = @mime.MimeReader::new()
  let events = reader.scan(raw[:])
  assert_eq(reader.parts_seen(), 3)
  assert_eq(reader.depth_seen(), 1)
  assert_true(events.length() >= 6)
  let tight = @mime.MimeReader::new(
    limits=@moonmail.Limits::resolve(max_depth=0),
  )
  let mut got_exceeded = false
  let _ = tight.scan(raw[:]) catch {
    @moonmail.Exceeded(kind="depth", ..) => {
      got_exceeded = true
      []
    }
    e => raise e
  }
  assert_true(got_exceeded)
}

///|
test "mime: multipart/signed preserves exact payload slice" {
  let payload = b"Content-Type: text/plain\r\n\r\nKeep  exact   spaces!\r\n"
  let signer : StubSigner = { tag: "SIG", }
  let signed = @mime.sign_message(payload[:], signer)
  let extracted = @mime.extract_signed(signed[:]).unwrap()
  assert_eq(extracted.protocol, "application/pkcs7-signature")
  assert_eq(extracted.micalg, "sha-256")
  assert_eq(extracted.signed_bytes.to_owned(), payload)
}

///|
test "mime: CalendarInvite delegates to moondate/ical and jscal" {
  let ics = "BEGIN:VCALENDAR\r\nVERSION:2.0\r\nPRODID:-//MoonStack//Test//EN\r\nMETHOD:REQUEST\r\nBEGIN:VEVENT\r\nUID:evt-1@example.com\r\nDTSTAMP:20261229T090000Z\r\nDTSTART:20261230T100000Z\r\nDTEND:20261230T110000Z\r\nSUMMARY:Design Review\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n"
  let invite = @mime.CalendarInvite::parse(ics[:])
  assert_eq(invite.method_, @mime.Request)
  let att = invite.to_attachment()
  assert_true(att.media_type.contains("text/calendar"))
  assert_true(att.media_type.contains("method=REQUEST"))
  let jscal = invite.to_jscal()
  assert_eq(jscal.length(), 1)
  let back = @mime.CalendarInvite::from_jscal(jscal, method_=Reply)
  assert_eq(back.method_, @mime.Reply)
  assert_true(back.to_ical().contains("METHOD:REPLY"))
}
