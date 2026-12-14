// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "mx_query encodes an MX question for the domain" {
  let wire = @smtp.mx_query("example.com", id=42)
  let msg = @moondns.Message::decode(wire[:])
  assert_eq(msg.header.id, 42)
  assert_eq(msg.questions.length(), 1)
  assert_eq(msg.questions[0].qtype, @moondns.RecordType::MX)
  assert_eq(msg.questions[0].name.to_ascii(), "example.com")
}

///|
test "mx_records sorts by preference and ignores non-MX answers" {
  let qname = @moondns.Name::parse("example.com")
  let mx1 = @moondns.Name::parse("mx2.example.com")
  let mx2 = @moondns.Name::parse("mx1.example.com")
  let mx3 = @moondns.Name::parse("mx3.example.com")
  let resp : @moondns.Message = {
    header: {
      id: 7,
      qr: true,
      opcode: @moondns.Opcode::Query,
      aa: false,
      tc: false,
      rd: true,
      ra: true,
      z: false,
      ad: false,
      cd: false,
      rcode: @moondns.RCode::NoError,
      qdcount: 1,
      ancount: 4,
      nscount: 0,
      arcount: 0,
    },
    questions: [@moondns.Question::new(qname, @moondns.RecordType::MX)],
    answers: [
      {
        name: qname,
        rtype: @moondns.RecordType::TXT,
        rclass: @moondns.RecordClass::IN,
        cache_flush: false,
        ttl: 300U,
        rdata: @moondns.RData::TXT([b"v=spf1 -all"]),
      },
      {
        name: qname,
        rtype: @moondns.RecordType::MX,
        rclass: @moondns.RecordClass::IN,
        cache_flush: false,
        ttl: 300U,
        rdata: @moondns.RData::MX(preference=20, exchange=mx1),
      },
      {
        name: qname,
        rtype: @moondns.RecordType::MX,
        rclass: @moondns.RecordClass::IN,
        cache_flush: false,
        ttl: 300U,
        rdata: @moondns.RData::MX(preference=10, exchange=mx3),
      },
      {
        name: qname,
        rtype: @moondns.RecordType::MX,
        rclass: @moondns.RecordClass::IN,
        cache_flush: false,
        ttl: 300U,
        rdata: @moondns.RData::MX(preference=10, exchange=mx2),
      },
    ],
    authorities: [],
    additionals: [],
  }
  let wire = resp.encode()
  let parsed = @smtp.mx_records(wire[:])
  assert_eq(parsed, [
    { preference: 10, exchange: "mx1.example.com", },
    { preference: 10, exchange: "mx3.example.com", },
    { preference: 20, exchange: "mx2.example.com", },
  ])
  assert_false(parsed[0].is_null())
}

///|
test "mx_records detects RFC 7505 Null MX and rejects malformed wire data" {
  let qname = @moondns.Name::parse("nomail.example")
  let resp : @moondns.Message = {
    header: {
      id: 9,
      qr: true,
      opcode: @moondns.Opcode::Query,
      aa: false,
      tc: false,
      rd: true,
      ra: true,
      z: false,
      ad: false,
      cd: false,
      rcode: @moondns.RCode::NoError,
      qdcount: 1,
      ancount: 1,
      nscount: 0,
      arcount: 0,
    },
    questions: [@moondns.Question::new(qname, @moondns.RecordType::MX)],
    answers: [
      {
        name: qname,
        rtype: @moondns.RecordType::MX,
        rclass: @moondns.RecordClass::IN,
        cache_flush: false,
        ttl: 300U,
        rdata: @moondns.RData::MX(preference=0, exchange=@moondns.Name::root()),
      },
    ],
    authorities: [],
    additionals: [],
  }
  let parsed = @smtp.mx_records(resp.encode()[:])
  assert_eq(parsed.length(), 1)
  assert_true(parsed[0].is_null())
  let bad = Some(@smtp.mx_records(b"\x00\x01\x02")) catch { _ => None }
  assert_true(bad is None)
}
