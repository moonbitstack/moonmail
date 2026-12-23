name = "moonbitstack/moonmail"

version = "0.3.0"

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
  "moonbitstack/moonbase@0.6.0",
  "moonbitstack/mooncrypt@0.5.5",
  "moonbitstack/moonmime@0.3.4",
  "moonbitstack/moondate@0.2.3",
  "moonbitstack/moonucd@0.2.2",
  "moonbitstack/moonnet@0.4.3",
  "moonbitstack/moontls@0.10.9",
  "moonbitstack/mooncred@0.9.3",
  "moonbitlang/async@0.22.11",
  "moonbitstack/moonfetch@0.3.2",
  "moonbitstack/moonmodel@0.2.6",
  "moonbitstack/moonschema@0.3.4",
  "moonbitstack/moonjson@0.5.5",
  "moonbitstack/moondns@0.1.3",
}
