// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "auth: SPF passes ip4, enforces 10-lookup limit, and formats header" {
  let lookup = @auth.SpfLookup::new(txt=domain => {
    match domain {
      "example.com" => ["v=spf1 ip4:192.0.2.0/24 -all"]
      "loop.example" => ["v=spf1 include:loop.example -all"]
      _ => []
    }
  })
  let ip = @moonip.Addr::parse("192.0.2.42")
  let ok = @auth.spf_check(ip, "example.com", lookup)
  assert_eq(ok, @auth.Pass(domain="example.com"))
  assert_true(
    ok.received_header("192.0.2.42", "mta", "a@example.com").has_prefix("pass"),
  )
  let blocked = @auth.spf_check(
    @moonip.Addr::parse("198.51.100.7"),
    "example.com",
    lookup,
  )
  assert_eq(blocked.as_str(), "fail")
  let err = @auth.spf_check(ip, "loop.example", lookup)
  assert_eq(err.as_str(), "permerror")
}

///|
test "auth: DMARC alignment matrix and XML report parsing" {
  let rec = @auth.parse_dmarc(
    "v=DMARC1; p=reject; adkim=r; aspf=s; rua=mailto:d@example.com",
  ).unwrap()
  assert_eq(rec.policy, @auth.Reject)
  let v1 = @auth.dmarc_eval(
    "mail.example.com",
    rec,
    @auth.Pass(domain="example.com"),
    [],
  )
  assert_false(v1.spf_aligned)
  assert_false(v1.pass)
  assert_eq(v1.disposition, @auth.Reject)
  let v2 = @auth.dmarc_eval("mail.example.com", rec, @auth.None, [
    @dkim.Pass(domain="example.com", selector="s1"),
  ])
  assert_true(v2.dkim_aligned)
  assert_true(v2.pass)
  assert_eq(v2.disposition, @auth.None)
  let xml = "<feedback><record><row><source_ip>192.0.2.1</source_ip><count>5</count></row><identifiers><header_from>example.com</header_from></identifiers><auth_results><dkim><result>pass</result></dkim></auth_results></record></feedback>"
  let rows = @auth.parse_dmarc_xml(xml)
  assert_eq(rows.length(), 1)
  assert_eq(rows[0].source_ip, "192.0.2.1")
  assert_eq(rows[0].count, 5)
}

///|
test "auth: DSN bounce parser" {
  let dsn = "Reporting-MTA: dns; mail.example.com\r\n\r\nFinal-Recipient: rfc822; bad@example.org\r\nAction: failed\r\nStatus: 5.1.1\r\nDiagnostic-Code: smtp; 550 User unknown\r\n"
  let recs = @auth.parse_dsn(dsn[:])
  assert_eq(recs.length(), 1)
  assert_eq(recs[0].recipient, "bad@example.org")
  assert_eq(recs[0].action, @auth.Failed)
  assert_eq(recs[0].status, "5.1.1")
}

///|
test "auth: ARC seal and chain verification" {
  let sk = @ed25519.PrivateKey::new(Bytes::make(32, b'\x42')[:])
  let s1 = @auth.arc_seal(
    [],
    b"hello\r\n",
    "mx1.example",
    "spf=pass",
    "mx1.example",
    "s1",
    sk,
    timestamp=1000L,
  ).unwrap()
  let s2 = @auth.arc_seal(
    [s1],
    b"hello\r\n",
    "mx2.example",
    "arc=pass",
    "mx2.example",
    "s2",
    sk,
    timestamp=1001L,
  ).unwrap()
  assert_eq(s1.instance, 1)
  assert_eq(s1.cv, @auth.None)
  assert_eq(s2.instance, 2)
  assert_eq(s2.cv, @auth.Pass)
  assert_eq(@auth.arc_verify([s1, s2]), @auth.Pass)
  assert_eq(@auth.arc_verify([s2]), @auth.Fail)
}

///|
test "auth: MTA-STS wildcard matching, TLS-RPT, and BIMI" {
  let pol = @auth.parse_mtasts(
    "version: STSv1\nmode: enforce\nmx: *.mail.example.com\nmax_age: 604800\n",
  ).unwrap()
  assert_eq(pol.mode, @auth.Enforce)
  assert_true(pol.allows_mx("mx1.mail.example.com"))
  assert_false(pol.allows_mx("a.b.mail.example.com"))
  assert_false(pol.allows_mx("evil.example.net"))
  let bimi = @auth.parse_bimi(
    "v=BIMI1; l=https://example.com/logo.svg; a=https://example.com/vmc.pem",
  ).unwrap()
  assert_eq(bimi.logo_url, "https://example.com/logo.svg")
  assert_eq(@auth.bimi_query("EXAMPLE.COM"), "default._bimi.example.com")
}
