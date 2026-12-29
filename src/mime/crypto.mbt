// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Cryptographic envelope kind for `multipart/signed` and
/// `multipart/encrypted` (RFC 8551 S/MIME and RFC 3156 OpenPGP/MIME).
#derive(Eq, Debug)
pub(all) enum CryptoKind {
  Smime
  OpenPgp
}

///|
pub extend CryptoKind with Eq::{equal, not_equal}

///|
pub extend CryptoKind with Debug::{to_repr}

///|
/// Raw extracted payload and detached signature from a `multipart/signed`
/// message. `signed_bytes` preserves the exact wire octets without
/// re-wrapping or canonicalizing so detached signature verification succeeds.
#derive(Eq, Debug)
pub(all) struct SignedPart {
  protocol : String
  micalg : String
  signed_bytes : BytesView
  signature_bytes : BytesView
}

///|
pub extend SignedPart with Eq::{equal, not_equal}

///|
pub extend SignedPart with Debug::{to_repr}

///|
/// Open signing backend seam for S/MIME CMS or OpenPGP detached signatures.
pub(open) trait MailSigner {
  fn protocol(Self) -> String
  fn micalg(Self) -> String
  fn sign(Self, BytesView) -> Bytes raise @moonmail.Refused
  fn verify(Self, BytesView, BytesView) -> Bool
}

///|
/// Open encryption backend seam for S/MIME CMS or OpenPGP/MIME envelopes.
pub(open) trait MailCipher {
  fn protocol(Self) -> String
  fn encrypt(Self, BytesView) -> Bytes raise @moonmail.Refused
  fn decrypt(Self, BytesView) -> Bytes raise @moonmail.Refused
}

///|
/// Extract the exact raw signed sub-part slice and signature bytes from a
/// `multipart/signed` wire message without altering any header folding,
/// line endings, or whitespace in the signed slice.
pub fn extract_signed(data : BytesView) -> SignedPart? raise @moonmail.Refused {
  let (headers, body_start) = split_raw_headers(data, @moonmail.limits)
  let ct = match headers.get("Content-Type") {
    Some(v) => @moonmime.media_type(v)
    None => return None
  }
  if ct.essence != "multipart/signed" {
    return None
  }
  let boundary = match ct.param("boundary") {
    Some(b) if !b.is_empty() => b
    _ => return None
  }
  let protocol = ct.param("protocol").unwrap_or("")
  let micalg = ct.param("micalg").unwrap_or("")
  let parts = split_raw_parts(data[body_start:], boundary)
  if parts.length() < 2 {
    return None
  }
  Some({ protocol, micalg, signed_bytes: parts[0], signature_bytes: parts[1], })
}

///|
/// Build a `multipart/signed` MIME message using any `&MailSigner`.
pub fn sign_message(
  payload : BytesView,
  signer : &MailSigner,
  boundary~ : String = "=_moonmail_signed",
) -> Bytes raise @moonmail.Refused {
  let sig = signer.sign(payload)
  let proto = signer.protocol()
  let alg = signer.micalg()
  let out = Buffer()
  let hdr = "MIME-Version: 1.0\r\n" +
    "Content-Type: multipart/signed; protocol=\"" +
    proto +
    "\"; micalg=\"" +
    alg +
    "\"; boundary=\"" +
    boundary +
    "\"\r\n\r\n"
  out.write_bytesview(@utf8.encode(hdr))
  out.write_bytesview(@utf8.encode("--" + boundary + "\r\n"))
  out.write_bytesview(payload)
  out.write_bytesview(@utf8.encode("\r\n--" + boundary + "\r\n"))
  let sig_hdr = "Content-Type: " +
    proto +
    "\r\nContent-Transfer-Encoding: binary\r\n\r\n"
  out.write_bytesview(@utf8.encode(sig_hdr))
  out.write_bytesview(sig)
  out.write_bytesview(@utf8.encode("\r\n--" + boundary + "--\r\n"))
  out.to_bytes()
}

///|
/// Build a `multipart/encrypted` envelope (RFC 3156 / RFC 8551) using any
/// `&MailCipher`.
pub fn encrypt_message(
  payload : BytesView,
  cipher : &MailCipher,
  kind~ : CryptoKind = OpenPgp,
  boundary~ : String = "=_moonmail_encrypted",
) -> Bytes raise @moonmail.Refused {
  let ct_bytes = cipher.encrypt(payload)
  let proto = cipher.protocol()
  let out = Buffer()
  let hdr = "MIME-Version: 1.0\r\n" +
    "Content-Type: multipart/encrypted; protocol=\"" +
    proto +
    "\"; boundary=\"" +
    boundary +
    "\"\r\n\r\n"
  out.write_bytesview(@utf8.encode(hdr))
  out.write_bytesview(@utf8.encode("--" + boundary + "\r\n"))
  match kind {
    OpenPgp => {
      out.write_bytesview(
        @utf8.encode(
          "Content-Type: application/pgp-encrypted\r\n\r\nVersion: 1\r\n",
        ),
      )
      out.write_bytesview(@utf8.encode("--" + boundary + "\r\n"))
      out.write_bytesview(
        @utf8.encode(
          "Content-Type: application/octet-stream\r\nContent-Transfer-Encoding: binary\r\n\r\n",
        ),
      )
    }
    Smime =>
      out.write_bytesview(
        @utf8.encode(
          "Content-Type: application/pkcs7-mime; smime-type=enveloped-data\r\nContent-Transfer-Encoding: binary\r\n\r\n",
        ),
      )
  }
  out.write_bytesview(ct_bytes)
  out.write_bytesview(@utf8.encode("\r\n--" + boundary + "--\r\n"))
  out.to_bytes()
}
