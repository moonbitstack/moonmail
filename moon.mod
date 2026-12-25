name = "moonbitstack/moonmail"

version = "0.3.1"

readme = "README.md"

repository = "https://github.com/moonbitstack/moonmail"

license = "Apache-2.0"

keywords = [
  "email",
  "mail",
  "smtp",
  "lmtp",
  "imap",
  "pop3",
  "jmap",
  "mime",
  "dkim",
  "sasl",
  "starttls",
  "xoauth2",
  "oauthbearer",
  "scram",
  "cram-md5",
  "client",
  "server",
  "rfc5321",
  "rfc5322",
  "rfc9051",
  "rfc1939",
  "rfc6376",
  "rfc8620",
  "lettre",
  "stalwart-mail",
  "dovecot",
]

description = "Email for MoonBit: messages and MIME, DKIM, SASL, SMTP, LMTP, IMAP, POP3 and JMAP."

source = "src"

import {
  "moonbitstack/moonbase@0.7.0",
  "moonbitstack/mooncrypt@0.7.1",
  "moonbitstack/moonmime@0.4.1",
  "moonbitstack/moondate@0.3.0",
  "moonbitstack/moonucd@0.3.0",
  "moonbitstack/moonnet@0.5.1",
  "moonbitstack/moontls@0.11.1",
  "moonbitstack/mooncred@0.10.1",
  "moonbitlang/async@0.22.11",
  "moonbitstack/moonfetch@0.4.1",
  "moonbitstack/moonmodel@0.4.0",
  "moonbitstack/moonschema@0.4.1",
  "moonbitstack/moonjson@0.6.1",
  "moonbitstack/moondns@0.2.1",
}
