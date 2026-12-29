// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// RFC 3454 table B.1, code points commonly mapped to nothing.
let nothing : Array[(Int32, Int32)] = [
  (0xAD, 0xAD),
  (0x34F, 0x34F),
  (0x1806, 0x1806),
  (0x180B, 0x180D),
  (0x200B, 0x200D),
  (0x2060, 0x2060),
  (0xFE00, 0xFE0F),
  (0xFEFF, 0xFEFF),
]

///|
/// RFC 3454 table C.1.2, non-ASCII space characters.
let spaces : Array[(Int32, Int32)] = [
  (0xA0, 0xA0),
  (0x1680, 0x1680),
  (0x2000, 0x200B),
  (0x202F, 0x202F),
  (0x205F, 0x205F),
  (0x3000, 0x3000),
]

///|
/// RFC 3454 table C.2.1, ASCII control characters.
let ascii_controls : Array[(Int32, Int32)] = [(0x0, 0x1F), (0x7F, 0x7F)]

///|
/// RFC 3454 table C.2.2, non-ASCII control characters.
let controls : Array[(Int32, Int32)] = [
  (0x80, 0x9F),
  (0x6DD, 0x6DD),
  (0x70F, 0x70F),
  (0x180E, 0x180E),
  (0x200C, 0x200D),
  (0x2028, 0x2029),
  (0x2060, 0x2063),
  (0x206A, 0x206F),
  (0xFEFF, 0xFEFF),
  (0xFFF9, 0xFFFC),
  (0x1D173, 0x1D17A),
]

///|
/// RFC 3454 table C.3, private use.
let private_use : Array[(Int32, Int32)] = [
  (0xE000, 0xF8FF),
  (0xF0000, 0xFFFFD),
  (0x100000, 0x10FFFD),
]

///|
/// RFC 3454 table C.4, non-character code points.
let noncharacters : Array[(Int32, Int32)] = [
  (0xFDD0, 0xFDEF),
  (0xFFFE, 0xFFFF),
  (0x1FFFE, 0x1FFFF),
  (0x2FFFE, 0x2FFFF),
  (0x3FFFE, 0x3FFFF),
  (0x4FFFE, 0x4FFFF),
  (0x5FFFE, 0x5FFFF),
  (0x6FFFE, 0x6FFFF),
  (0x7FFFE, 0x7FFFF),
  (0x8FFFE, 0x8FFFF),
  (0x9FFFE, 0x9FFFF),
  (0xAFFFE, 0xAFFFF),
  (0xBFFFE, 0xBFFFF),
  (0xCFFFE, 0xCFFFF),
  (0xDFFFE, 0xDFFFF),
  (0xEFFFE, 0xEFFFF),
  (0xFFFFE, 0xFFFFF),
  (0x10FFFE, 0x10FFFF),
]

///|
/// RFC 3454 table C.5, surrogate codes.
let surrogates : Array[(Int32, Int32)] = [(0xD800, 0xDFFF)]

///|
/// RFC 3454 table C.6, inappropriate for plain text.
let not_plain : Array[(Int32, Int32)] = [(0xFFF9, 0xFFFD)]

///|
/// RFC 3454 table C.7, inappropriate for canonical representation.
let not_canonical : Array[(Int32, Int32)] = [(0x2FF0, 0x2FFB)]

///|
/// RFC 3454 table C.8, change display properties or deprecated.
let display : Array[(Int32, Int32)] = [
  (0x340, 0x341),
  (0x200E, 0x200F),
  (0x202A, 0x202E),
  (0x206A, 0x206F),
]

///|
/// RFC 3454 table C.9, tagging characters.
let tagging : Array[(Int32, Int32)] = [(0xE0001, 0xE0001), (0xE0020, 0xE007F)]
