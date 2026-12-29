// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Open a mailbox read-only.
pub fn Client::examine(
  self : Client,
  mailbox : String,
  condstore~ : Bool = false,
) -> Int32 raise Refused {
  self.open("EXAMINE", mailbox, condstore)
}

///|
fn Client::open(
  self : Client,
  verb : String,
  mailbox : String,
  condstore : Bool,
) -> Int32 raise Refused {
  self.expect(["authenticated", "selected"])
  let mut command = verb + " " + self.name(mailbox)
  if condstore {
    if !self.has("CONDSTORE") {
      raise Unsupported("CONDSTORE")
    }
    command = command + " (CONDSTORE)"
  }
  self.planned = Selected(mailbox)
  self.enqueue(command, effect=Select(mailbox))
}

///|
pub fn Client::create(self : Client, mailbox : String) -> Int32 raise Refused {
  self.expect(["authenticated", "selected"])
  self.enqueue("CREATE " + self.name(mailbox))
}

///|
pub fn Client::delete(self : Client, mailbox : String) -> Int32 raise Refused {
  self.expect(["authenticated", "selected"])
  self.enqueue("DELETE " + self.name(mailbox))
}

///|
pub fn Client::rename(
  self : Client,
  from : String,
  to : String,
) -> Int32 raise Refused {
  self.expect(["authenticated", "selected"])
  self.enqueue("RENAME " + self.name(from) + " " + self.name(to))
}

///|
pub fn Client::subscribe(
  self : Client,
  mailbox : String,
) -> Int32 raise Refused {
  self.expect(["authenticated", "selected"])
  self.enqueue("SUBSCRIBE " + self.name(mailbox))
}

///|
pub fn Client::unsubscribe(
  self : Client,
  mailbox : String,
) -> Int32 raise Refused {
  self.expect(["authenticated", "selected"])
  self.enqueue("UNSUBSCRIBE " + self.name(mailbox))
}

///|
/// List the mailboxes under `reference` that match `pattern`, where `*`
/// matches anything and `%` anything but the hierarchy delimiter.
pub fn Client::list(
  self : Client,
  reference : String,
  pattern : String,
) -> Int32 raise Refused {
  self.expect(["authenticated", "selected"])
  self.enqueue(
    "LIST " + self.name(reference) + " " + self.name(pattern),
    pipeline=true,
  )
}

///|
pub fn Client::namespaces(self : Client) -> Int32 raise Refused {
  self.expect(["authenticated", "selected"])
  self.needs("NAMESPACE")
  self.enqueue("NAMESPACE", pipeline=true)
}

///|
/// Ask about a mailbox without opening it, as `items` such as `MESSAGES`,
/// `UIDNEXT`, `UNSEEN` or `HIGHESTMODSEQ` name.
pub fn Client::status(
  self : Client,
  mailbox : String,
  items : Array[String],
) -> Int32 raise Refused {
  self.expect(["authenticated", "selected"])
  self.enqueue(
    "STATUS " + self.name(mailbox) + " (" + items.join(" ") + ")",
    pipeline=true,
  )
}

///|
/// Add a message to a mailbox. `flags` such as `\Seen` are set on it; `date`
/// is its internal date as IMAP writes one, `"17-Jul-1996 02:44:25 -0700"`.
pub fn Client::append(
  self : Client,
  mailbox : String,
  message : BytesView,
  flags? : Array[String],
  date? : String,
) -> Int32 raise Refused {
  self.expect(["authenticated", "selected"])
  let command = StringBuilder()
  command.write_string("APPEND " + self.name(mailbox))
  if flags is Some(list) {
    command.write_string(" (" + list.join(" ") + ")")
  }
  if date is Some(when) {
    command.write_string(" " + quoted(when))
  }
  self.enqueue(command.to_string(), literal=message)
}

///|
/// Wait for the server to report changes as they happen (RFC 2177); they come
/// as `Data` until `done`.
pub fn Client::idle(self : Client) -> Int32 raise Refused {
  self.expect(["authenticated", "selected"])
  self.needs("IDLE")
  if self.idling is Some(_) {
    raise Order("already idling")
  }
  let tag = self.enqueue("IDLE", effect=Idle)
  self.idling = Some(tag)
  tag
}

///|
/// End `idle`; its completion then follows.
pub fn Client::done(self : Client) -> Unit raise Refused {
  guard self.idling is Some(_) else { raise Order("not idling") }
  self.idling = None
  self.urgent.write_bytesview(b"DONE\r\n")
}

///|
/// Close the mailbox, expunging what is marked `\Deleted`.
pub fn Client::close(self : Client) -> Int32 raise Refused {
  self.expect(["selected"])
  self.planned = Authenticated
  self.enqueue("CLOSE", effect=Deselect)
}

///|
/// Close the mailbox without expunging (RFC 3691, part of IMAP4rev2).
pub fn Client::unselect(self : Client) -> Int32 raise Refused {
  self.expect(["selected"])
  self.needs("UNSELECT")
  self.planned = Authenticated
  self.enqueue("UNSELECT", effect=Deselect)
}

///|
pub fn Client::expunge(self : Client) -> Int32 raise Refused {
  self.expect(["selected"])
  self.enqueue("EXPUNGE")
}

///|
/// Expunge only the messages in the UID set (RFC 4315, part of IMAP4rev2).
pub fn Client::uid_expunge(self : Client, set : String) -> Int32 raise Refused {
  self.expect(["selected"])
  self.needs("UIDPLUS")
  self.enqueue("UID EXPUNGE " + set, pipeline=true)
}

///|
/// Search with `criteria` as IMAP writes them, `UNSEEN SINCE 1-Jan-2026`.
pub fn Client::search(
  self : Client,
  criteria : String,
  uid~ : Bool = false,
) -> Int32 raise Refused {
  self.expect(["selected"])
  self.enqueue(prefix(uid) + "SEARCH " + criteria, pipeline=uid)
}

///|
/// Fetch `items`, as IMAP writes them, `(FLAGS BODY.PEEK[])`, for the
/// messages in `set`. `changedsince` keeps only those whose mod-sequence is
/// higher (RFC 7162).
pub fn Client::fetch(
  self : Client,
  set : String,
  items : String,
  uid~ : Bool = false,
  changedsince? : Int64,
) -> Int32 raise Refused {
  self.expect(["selected"])
  let modifier = match changedsince {
    Some(n) => {
      if !self.has("CONDSTORE") {
        raise Unsupported("CONDSTORE")
      }
      " (CHANGEDSINCE " + n.to_string() + ")"
    }
    None => ""
  }
  self.enqueue(
    prefix(uid) + "FETCH " + set + " " + items + modifier,
    pipeline=uid,
  )
}

///|
/// Change flags: `action` is as IMAP writes it, `+FLAGS (\Seen)`.
/// `unchangedsince` makes the change conditional on the mod-sequence
/// (RFC 7162); the messages that failed it come back in a `Modified` code.
pub fn Client::store(
  self : Client,
  set : String,
  action : String,
  uid~ : Bool = false,
  unchangedsince? : Int64,
) -> Int32 raise Refused {
  self.expect(["selected"])
  let modifier = match unchangedsince {
    Some(n) => {
      if !self.has("CONDSTORE") {
        raise Unsupported("CONDSTORE")
      }
      " (UNCHANGEDSINCE " + n.to_string() + ")"
    }
    None => ""
  }
  self.enqueue(
    prefix(uid) + "STORE " + set + modifier + " " + action,
    pipeline=uid,
  )
}

///|
pub fn Client::copy(
  self : Client,
  set : String,
  mailbox : String,
  uid~ : Bool = false,
) -> Int32 raise Refused {
  self.expect(["selected"])
  self.enqueue(
    prefix(uid) + "COPY " + set + " " + self.name(mailbox),
    pipeline=uid,
  )
}

///|
/// Move messages (RFC 6851, part of IMAP4rev2).
pub fn Client::move_to(
  self : Client,
  set : String,
  mailbox : String,
  uid~ : Bool = false,
) -> Int32 raise Refused {
  self.expect(["selected"])
  self.needs("MOVE")
  self.enqueue(
    prefix(uid) + "MOVE " + set + " " + self.name(mailbox),
    pipeline=uid,
  )
}

///|
/// The octets to send now, if any. Nothing goes out before the greeting.
pub fn Client::next_write(self : Client) -> Bytes? {
  let out = Buffer()
  out.write_bytesview(self.urgent.to_bytes())
  self.urgent.reset()
  if self.greeted {
    while self.queue is [next, ..] {
      let blocked = self.waiting.length() > 0 &&
        (!next.pipeline || self.waiting.iter().any(p => !p.pipeline))
      if blocked {
        break
      }
      let _ = self.queue.remove(0)
      out.write_bytesview(next.head)
      self.waiting.push(next)
    }
  }
  if out.is_empty() {
    None
  } else {
    Some(out.to_bytes())
  }
}

///|
/// Take octets from the server and report the responses they complete.
pub fn Client::feed(
  self : Client,
  data : BytesView,
) -> Array[Event] raise Refused {
  let joined = Buffer()
  joined.write_bytesview(self.buffer[self.at:])
  joined.write_bytesview(data)
  self.buffer = joined.to_bytes()
  self.at = 0
  let events = []
  while complete(self.buffer, self.at, self.limits) is Some(end) {
    let raw = parse(self.buffer[self.at:end])
    self.at = end
    self.dispatch(raw, events)
  }
  events
}
