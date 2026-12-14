// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
fn make_txt_response(
  name : String,
  records : Array[Array[Bytes]],
) -> Bytes raise {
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
test "dkim_query, dmarc_query, spf_record, and dmarc_record decode wire packets" {
  let dkim_q = @moondns.Message::decode(
    @dkim.dkim_query("sel1", "example.com")[:],
  )
  assert_eq(dkim_q.questions[0].name.to_ascii(), "sel1._domainkey.example.com")
  assert_eq(dkim_q.questions[0].qtype, @moondns.RecordType::TXT)

  let dmarc_q = @moondns.Message::decode(@dkim.dmarc_query("example.com")[:])
  assert_eq(dmarc_q.questions[0].name.to_ascii(), "_dmarc.example.com")

  let spf_wire = make_txt_response("example.com", [
    [b"google-site-verification=abc"],
    [b"v=spf1 ", b"include:_spf.example.com -all"],
  ])
  assert_eq(
    @dkim.spf_record(spf_wire[:]),
    Some("v=spf1 include:_spf.example.com -all"),
  )

  let dmarc_wire = make_txt_response("_dmarc.example.com", [
    [b"v=DMARC1; p=reject; rua=mailto:dmarc@example.com"],
  ])
  assert_eq(
    @dkim.dmarc_record(dmarc_wire[:]),
    Some("v=DMARC1; p=reject; rua=mailto:dmarc@example.com"),
  )
}

///|
test "dkim_record reassembles multi-chunk TXT and verifies signed mail" {
  let seed = @base64.decode("nWGxne/9WmC6hEr0kuwsxERJxWl7MmkZcDusAxyuf2A=")
  let sk = @ed25519.PrivateKey::of_secret(seed[:])
  let txt = "v=DKIM1; k=ed25519; p=11qYAYKxCrfVS/7TyWQHOg7hcvPapiMlrwIaaPcHURo="
  let mid = txt.length() / 2
  let chunk1 = @utf8.encode(txt[:mid])
  let chunk2 = @utf8.encode(txt[mid:])
  let wire = make_txt_response("s1._domainkey.example.com", [[chunk1, chunk2]])

  let raw = b"From: a@example.com\r\nSubject: DNS\r\n\r\nBody\r\n"
  let header = @dkim.sign(
    raw[:],
    @dkim.Key::Ed25519(sk),
    domain="example.com",
    selector="s1",
    headers=["From", "Subject"],
  )
  let signed = @utf8.encode(header + "\r\n") + raw
  let verdicts = @dkim.verify(
    signed[:],
    name => {
      assert_eq(name, "s1._domainkey.example.com")
      @dkim.dkim_record(wire[:])
    },
    now=0L,
  )
  assert_eq(verdicts, [@dkim.Verdict::Pass(domain="example.com", selector="s1")])

  let bad = Some(@dkim.txt_records(b"\x00\x01")) catch { _ => None }
  assert_true(bad is None)
}
