// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Evaluation context supplied to the pure Sans-I/O Sieve interpreter.
pub(all) struct Context {
  message : @moonmail.Message
  size : Int32
  envelope_from : String
  envelope_to : String
  max_steps : Int32
}

///|
pub fn Context::new(
  message : @moonmail.Message,
  size? : Int32,
  envelope_from~ : String = "",
  envelope_to~ : String = "",
  max_steps~ : Int32 = 1024,
) -> Context {
  let msg_size = size.unwrap_or_else(() => message.encode(utf8=true).length())
  { message, size: msg_size, envelope_from, envelope_to, max_steps, }
}

///|
priv struct EvalState {
  mut steps : Int32
  mut stopped : Bool
  mut acted : Bool
}

///|
/// Evaluate a parsed Sieve `Script` against `ctx`, emitting actions to `sink`.
/// Implicit `keep` runs when no explicit action fired (RFC 5228 section 2.10.2).
pub fn eval(
  script : Script,
  ctx : Context,
  sink : &ActionSink,
) -> Unit raise Refused {
  let st : EvalState = { steps: 0, stopped: false, acted: false, }
  eval_stmts(script.stmts, ctx, sink, st)
  if !st.acted {
    sink.apply(Keep)
  }
}

///|
fn eval_stmts(
  stmts : Array[Stmt],
  ctx : Context,
  sink : &ActionSink,
  st : EvalState,
) -> Unit raise Refused {
  for stmt in stmts {
    if st.stopped {
      return
    }
    st.steps += 1
    if st.steps > ctx.max_steps {
      raise Limit(kind="steps", max=ctx.max_steps)
    }
    match stmt {
      Require(_) => ()
      Keep => {
        sink.apply(Keep)
        st.acted = true
      }
      Discard => st.acted = true
      Stop => {
        st.stopped = true
        return
      }
      FileInto(folder) => {
        sink.apply(FileInto(folder))
        st.acted = true
      }
      Redirect(addr) => {
        sink.apply(Redirect(addr))
        st.acted = true
      }
      AddFlag(flags) => sink.apply(AddFlag(flags))
      Vacation(subject~, body~) => sink.apply(Vacation(subject~, body~))
      If(branches~, else_body~) => {
        let mut matched = false
        for branch in branches {
          if eval_test(branch.0, ctx, st) {
            eval_stmts(branch.1, ctx, sink, st)
            matched = true
            break
          }
        }
        if !matched {
          eval_stmts(else_body, ctx, sink, st)
        }
      }
    }
  }
}

///|
fn eval_test(test_ : Test, ctx : Context, st : EvalState) -> Bool raise Refused {
  st.steps += 1
  if st.steps > ctx.max_steps {
    raise Limit(kind="steps", max=ctx.max_steps)
  }
  match test_ {
    True => true
    False => false
    Not(inner) => !eval_test(inner, ctx, st)
    AllOf(list) => {
      for t in list {
        if !eval_test(t, ctx, st) {
          return false
        }
      }
      true
    }
    AnyOf(list) => {
      for t in list {
        if eval_test(t, ctx, st) {
          return true
        }
      }
      false
    }
    Exists(names) =>
      names.iter().all(n => ctx.message.headers.get(n[:]) is Some(_))
    SizeOver(n) => ctx.size > n
    SizeUnder(n) => ctx.size < n
    Header(op~, names~, keys~) => {
      let vals : Array[String] = []
      for n in names {
        vals.append(ctx.message.headers.all(n[:]))
      }
      match_any(vals, keys, op)
    }
    Address(part~, op~, names~, keys~) => {
      let vals : Array[String] = []
      for n in names {
        let addrs = ctx.message.addresses(n[:]) catch { _ => [] }
        for a in addrs {
          for m in a.mailboxes() {
            vals.push(select_part(m.address, part))
          }
        }
      }
      match_any(vals, keys, op)
    }
    Envelope(part~, op~, names~, keys~) => {
      let vals : Array[String] = []
      for n in names {
        match n.to_lower() {
          "from" => vals.push(select_part(ctx.envelope_from, part))
          "to" => vals.push(select_part(ctx.envelope_to, part))
          _ => ()
        }
      }
      match_any(vals, keys, op)
    }
  }
}

///|
fn select_part(addr : String, part : AddressPart) -> String {
  match part {
    All => addr
    LocalPart =>
      match addr.find("@") {
        Some(at) => addr[:at].to_owned()
        None => addr
      }
    Domain =>
      match addr.find("@") {
        Some(at) => addr[at + 1:].to_owned()
        None => ""
      }
    Detail => {
      let user_part = match addr.find("@") {
        Some(at) => addr[:at].to_owned()
        None => addr
      }
      match user_part.find("+") {
        Some(plus) => user_part[plus + 1:].to_owned()
        None => ""
      }
    }
  }
}

///|
fn match_any(vals : Array[String], keys : Array[String], op : MatchOp) -> Bool {
  for v in vals {
    let lv = v.trim().to_lower().to_owned()
    for k in keys {
      let lk = k.to_lower()
      let ok = match op {
        Is | Eq => lv == lk
        Ne => lv != lk
        Contains => lv.contains(lk)
        Matches => glob_match(lv, lk)
        Gt => lv > lk
        Ge => lv >= lk
        Lt => lv < lk
        Le => lv <= lk
      }
      if ok {
        return true
      }
    }
  }
  false
}

///|
fn glob_match(text : String, pat : String) -> Bool {
  let s = text.to_array()
  let p = pat.to_array()
  let mut si = 0
  let mut pi = 0
  let mut star = -1
  let mut mark = 0
  while si < s.length() {
    if pi < p.length() && (p[pi] == '?' || p[pi] == s[si]) {
      si += 1
      pi += 1
    } else if pi < p.length() && p[pi] == '*' {
      star = pi
      mark = si
      pi += 1
    } else if star != -1 {
      pi = star + 1
      mark += 1
      si = mark
    } else {
      return false
    }
  }
  while pi < p.length() && p[pi] == '*' {
    pi += 1
  }
  pi == p.length()
}
