// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
fn txt_response(name : String, records : Array[Array[Bytes]]) -> Bytes raise {
  let qname = @moondns.Name::parse(name)
  let answers : Array[@moondns.ResourceRecord] = []
  for chunks in records {
    answers.push({
      name: qname,
      rtype: @moondns.RecordType::TXT,
      rclass: @moondns.RecordClass::IN,
      cache_flush: false,
      ttl: 300U,
      rdata: @moondns.RData::TXT(chunks),
    })
  }
  let msg : @moondns.Message = {
    header: {
      id: 1,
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
      ancount: answers.length(),
      nscount: 0,
      arcount: 0,
    },
    questions: [@moondns.Question::new(qname, @moondns.RecordType::TXT)],
    answers,
    authorities: [],
    additionals: [],
  }
  msg.encode()
}

///|
fn mx_response(name : String, entries : Array[(Int32, String)]) -> Bytes raise {
  let qname = @moondns.Name::parse(name)
  let answers : Array[@moondns.ResourceRecord] = []
  for entry in entries {
    let (preference, host) = entry
    let exchange = if host == "." {
      @moondns.Name::root()
    } else {
      @moondns.Name::parse(host)
    }
    answers.push({
      name: qname,
      rtype: @moondns.RecordType::MX,
      rclass: @moondns.RecordClass::IN,
      cache_flush: false,
      ttl: 300U,
      rdata: @moondns.RData::MX(preference~, exchange~),
    })
  }
  let msg : @moondns.Message = {
    header: {
      id: 2,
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
      ancount: answers.length(),
      nscount: 0,
      arcount: 0,
    },
    questions: [@moondns.Question::new(qname, @moondns.RecordType::MX)],
    answers,
    authorities: [],
    additionals: [],
  }
  msg.encode()
}

///|
fn main {
  try {
    // Build DNS wire queries for MX, DKIM, and DMARC
    let mx_q = @smtp.mx_query("example.com", id=42)
    let dkim_q = @dkim.dkim_query("sel1", "example.com", id=43)
    let dmarc_q = @dkim.dmarc_query("example.com", id=44)
    println(
      "queries: mx=\{mx_q.length()}B dkim=\{dkim_q.length()}B dmarc=\{dmarc_q.length()}B",
    )

    // Decode MX answers sorted by preference
    let mx_wire = mx_response("example.com", [
      (20, "mx2.example.com"),
      (10, "mx1.example.com"),
    ])
    let records = @smtp.mx_records(mx_wire[:])
    for rec in records {
      println("mx: \{rec.preference} \{rec.exchange} (null=\{rec.is_null()})")
    }

    // Decode SPF, DKIM, and DMARC TXT responses
    let spf_wire = txt_response("example.com", [
      [b"v=spf1 ", b"include:_spf.example.com -all"],
    ])
    let dkim_wire = txt_response("sel1._domainkey.example.com", [
      [
        b"v=DKIM1; k=ed25519; ", b"p=11qYAYKxCrfVS/7TyWQHOg7hcvPapiMlrwIaaPcHURo=",
      ],
    ])
    let dmarc_wire = txt_response("_dmarc.example.com", [
      [b"v=DMARC1; p=reject; rua=mailto:dmarc@example.com"],
    ])
    let spf = @dkim.spf_record(spf_wire[:]).unwrap_or("(none)")
    let dkim = @dkim.dkim_record(dkim_wire[:]).unwrap_or("(none)")
    let dmarc = @dkim.dmarc_record(dmarc_wire[:]).unwrap_or("(none)")
    println("spf: \{spf}")
    println("dkim: \{dkim}")
    println("dmarc: \{dmarc}")
  } catch {
    err => {
      let msg = err.to_string()
      println("error: \{msg}")
    }
  }
}
