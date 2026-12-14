///| Core Lua 5.3 value model, tables, closures, and exact numeric semantics.

///| Unique table identity counter for reference equality.
let next_table_id : Ref[Int] = { val: 1 }

///| Unique closure identity counter.
let next_fn_id : Ref[Int] = { val: 1 }

///| Sandboxed execution errors with clear diagnostics.
#derive(Debug, Eq)
pub(all) enum LuaError {
  SyntaxError(String)
  RuntimeError(String)
  StepBudgetExceeded(Int)
  CallDepthExceeded(Int)
}

///| Lua 5.3 table supporting integer, string, boolean keys, and optional metatable.
pub struct LuaTable {
  id : Int
  entries : Map[String, LuaValue]
  mut metatable : LuaTable?
}

///| Key encoding for LuaTable map storage.
fn table_key(k : LuaValue) -> Result[String, LuaError] {
  match k {
    Nil => Err(RuntimeError("table index is nil"))
    Bool(true) => Ok("b:1")
    Bool(false) => Ok("b:0")
    Int(i) => Ok("i:" + i.to_string())
    Float(f) =>
      if f != f {
        Err(RuntimeError("table index is NaN"))
      } else {
        let i = f.to_int64()
        if i.to_double() == f {
          Ok("i:" + i.to_string())
        } else {
          Ok("f:" + f.to_string())
        }
      }
    Str(s) => Ok("s:" + s)
    Table(t) => Ok("t:" + t.id.to_string())
    Closure(c) => Ok("c:" + c.id.to_string())
    HostFn(name, _) => Ok("h:" + name)
  }
}

///| Create a new empty LuaTable.
pub fn LuaTable::new() -> LuaTable {
  let id = next_table_id.val
  next_table_id.val = id + 1
  { id, entries: {}, metatable: None }
}

///| Read a key from a LuaTable (returns Nil if absent).
pub fn LuaTable::get(self : LuaTable, key : LuaValue) -> LuaValue {
  match table_key(key) {
    Ok(k) => self.entries.get(k).unwrap_or(Nil)
    Err(_) => Nil
  }
}

///| Write a key into a LuaTable (writing Nil deletes the entry).
pub fn LuaTable::set(
  self : LuaTable,
  key : LuaValue,
  val : LuaValue,
) -> Result[Unit, LuaError] {
  match table_key(key) {
    Err(e) => Err(e)
    Ok(k) => {
      match val {
        Nil => self.entries.remove(k)
        _ => self.entries[k] = val
      }
      Ok(())
    }
  }
}

///| Compute Lua 5.3 sequence length (#t): largest contiguous 1..n without nil hole.
pub fn LuaTable::seq_len(self : LuaTable) -> Int64 {
  let mut n : Int64 = 0L
  while true {
    match self.entries.get("i:" + (n + 1L).to_string()) {
      Some(_) => n += 1L
      None => break
    }
  }
  n
}

///| Lexical environment frame supporting closures and mutable upvalues.
priv struct EnvFrame {
  vars : Map[String, LuaValue]
  parent : EnvFrame?
}

fn EnvFrame::new(parent : EnvFrame?) -> EnvFrame {
  { vars: {}, parent }
}

fn EnvFrame::bind(self : EnvFrame, name : String, val : LuaValue) -> Unit {
  self.vars[name] = val
}

fn EnvFrame::lookup(self : EnvFrame, name : String) -> LuaValue? {
  match self.vars.get(name) {
    Some(v) => Some(v)
    None =>
      match self.parent {
        Some(p) => p.lookup(name)
        None => None
      }
  }
}

fn EnvFrame::assign_existing(self : EnvFrame, name : String, val : LuaValue) -> Bool {
  if self.vars.contains(name) {
    self.vars[name] = val
    true
  } else {
    match self.parent {
      Some(p) => p.assign_existing(name, val)
      None => false
    }
  }
}

///| Lua user closure capturing its defining lexical environment.
pub struct LuaClosure {
  id : Int
  params : Array[String]
  priv body : Array[Stmt]
  priv captured : EnvFrame
}

///| Host FFI callback signature.
pub(all) struct HostCallback((Array[LuaValue]) -> Result[LuaValue, LuaError])

///| Runtime value representation matching Lua 5.3's core types.
pub(all) enum LuaValue {
  Nil
  Bool(Bool)
  Int(Int64)
  Float(Double)
  Str(String)
  Table(LuaTable)
  Closure(LuaClosure)
  HostFn(String, HostCallback)
}

///| Lexicographical string comparison matching Lua 5.3 (MoonBit String `<` is length-first).
pub fn lua_str_cmp(a : String, b : String) -> Int {
  let ca = a.to_array()
  let cb = b.to_array()
  let n = if ca.length() < cb.length() { ca.length() } else { cb.length() }
  for i = 0; i < n; i = i + 1 {
    if ca[i] < cb[i] {
      return -1
    }
    if ca[i] > cb[i] {
      return 1
    }
  }
  if ca.length() < cb.length() {
    -1
  } else if ca.length() > cb.length() {
    1
  } else {
    0
  }
}

///| Lua 5.3 structural/reference equality (note: Int(1) == Float(1.0) is true in Lua 5.3).
pub fn lua_eq(a : LuaValue, b : LuaValue) -> Bool {
  match (a, b) {
    (Nil, Nil) => true
    (Bool(x), Bool(y)) => x == y
    (Int(x), Int(y)) => x == y
    (Float(x), Float(y)) => x == y
    (Int(x), Float(y)) => x.to_double() == y
    (Float(x), Int(y)) => x == y.to_double()
    (Str(x), Str(y)) => x == y
    (Table(x), Table(y)) => x.id == y.id
    (Closure(x), Closure(y)) => x.id == y.id
    (HostFn(x, _), HostFn(y, _)) => x == y
    _ => false
  }
}

///| Lua truthiness: only `nil` and `false` are falsy.
pub fn is_truthy(v : LuaValue) -> Bool {
  match v {
    Nil | Bool(false) => false
    _ => true
  }
}

///| Lua `type(v)` string.
pub fn lua_type_name(v : LuaValue) -> String {
  match v {
    Nil => "nil"
    Bool(_) => "boolean"
    Int(_) | Float(_) => "number"
    Str(_) => "string"
    Table(_) => "table"
    Closure(_) | HostFn(_, _) => "function"
  }
}

///| Format a Double matching Lua 5.3's `tostring` convention (integral floats end in `.0`).
pub fn format_lua_float(f : Double) -> String {
  if f != f {
    return "-nan"
  }
  let s = f.to_string()
  if s == "Infinity" {
    return "inf"
  }
  if s == "-Infinity" {
    return "-inf"
  }
  let chars = s.to_array()
  let mut has_dot_or_exp = false
  for c in chars {
    if c == '.' || c == 'e' || c == 'E' {
      has_dot_or_exp = true
      break
    }
  }
  if has_dot_or_exp {
    s
  } else {
    s + ".0"
  }
}

///| Lua `tostring(v)` formatting.
pub fn lua_tostring(v : LuaValue) -> String {
  match v {
    Nil => "nil"
    Bool(true) => "true"
    Bool(false) => "false"
    Int(i) => i.to_string()
    Float(f) => format_lua_float(f)
    Str(s) => s
    Table(t) => "table: #" + t.id.to_string()
    Closure(c) => "function: #" + c.id.to_string()
    HostFn(name, _) => "function: host:" + name
  }
}

///| Coerce a LuaValue for arithmetic per Lua 5.3 §3.4.3: strings convert to Float.
fn coerce_arith(v : LuaValue) -> LuaValue? {
  match v {
    Int(_) | Float(_) => Some(v)
    Str(s) =>
      match parse_lua_number(s) {
        Some(Int(i)) => Some(Float(i.to_double()))
        Some(Float(f)) => Some(Float(f))
        _ => None
      }
    _ => None
  }
}

///| Coerce a LuaValue to numeric (Int or Float), preserving Int for bitwise ops.
fn coerce_numeric(v : LuaValue) -> LuaValue? {
  match v {
    Int(_) | Float(_) => Some(v)
    Str(s) => parse_lua_number(s)
    _ => None
  }
}

///| Convert LuaValue to Double if numeric (including numeric string coercion).
fn to_float(v : LuaValue) -> Double? {
  match coerce_numeric(v) {
    Some(Int(i)) => Some(i.to_double())
    Some(Float(f)) => Some(f)
    _ => None
  }
}

///| Convert LuaValue to exact Int64 if integer-valued (for Lua 5.3 bitwise ops).
fn to_exact_int(v : LuaValue) -> Int64? {
  match coerce_numeric(v) {
    Some(Int(i)) => Some(i)
    Some(Float(f)) => {
      let i = f.to_int64()
      if i.to_double() == f {
        Some(i)
      } else {
        None
      }
    }
    _ => None
  }
}

///| Lua 5.3 logical left shift: >=64 yields 0, negative shift reverses direction.
pub fn lua_shl(a : Int64, b : Int64) -> Int64 {
  if b < 0L {
    if b <= -64L {
      0L
    } else {
      (a.reinterpret_as_uint64() >> (-b).to_int()).reinterpret_as_int64()
    }
  } else if b >= 64L {
    0L
  } else {
    a << b.to_int()
  }
}

///| Lua 5.3 logical right shift: >=64 yields 0, negative shift reverses direction.
pub fn lua_shr(a : Int64, b : Int64) -> Int64 {
  if b < 0L {
    if b <= -64L {
      0L
    } else {
      a << (-b).to_int()
    }
  } else if b >= 64L {
    0L
  } else {
    (a.reinterpret_as_uint64() >> b.to_int()).reinterpret_as_int64()
  }
}

///| Lua 5.3 floor division toward -infinity.
pub fn lua_floor_div_int(a : Int64, b : Int64) -> Int64 {
  let q = a / b
  let r = a % b
  if r != 0L && (r < 0L) != (b < 0L) {
    q - 1L
  } else {
    q
  }
}

///| Lua 5.3 modulo: a - floor(a / b) * b.
pub fn lua_mod_int(a : Int64, b : Int64) -> Int64 {
  a - lua_floor_div_int(a, b) * b
}

///| Parse a decimal or hexadecimal string into Int or Float.
pub fn parse_lua_number(raw : String) -> LuaValue? {
  let s = raw.trim().to_owned()
  if s.length() == 0 {
    return None
  }
  let chars = s.to_array()
  let mut idx = 0
  let mut neg = false
  if chars[0] == '-' {
    neg = true
    idx = 1
  } else if chars[0] == '+' {
    idx = 1
  }
  if idx >= chars.length() {
    return None
  }
  // Hex integer
  if idx + 1 < chars.length() &&
    chars[idx] == '0' &&
    (chars[idx + 1] == 'x' || chars[idx + 1] == 'X') {
    idx += 2
    if idx >= chars.length() {
      return None
    }
    let mut acc : Int64 = 0L
    while idx < chars.length() {
      let c = chars[idx]
      let d : Int64 = if c >= '0' && c <= '9' {
        (c.to_int() - '0'.to_int()).to_int64()
      } else if c >= 'a' && c <= 'f' {
        (c.to_int() - 'a'.to_int() + 10).to_int64()
      } else if c >= 'A' && c <= 'F' {
        (c.to_int() - 'A'.to_int() + 10).to_int64()
      } else {
        return None
      }
      acc = (acc << 4) | d
      idx += 1
    }
    return Some(Int(if neg { -acc } else { acc }))
  }
  // Decimal integer or float
  let mut is_float = false
  let mut int_part : Int64 = 0L
  let mut frac_part : Double = 0.0
  let mut frac_scale : Double = 0.1
  let mut has_digits = false
  while idx < chars.length() && chars[idx] >= '0' && chars[idx] <= '9' {
    has_digits = true
    let d = (chars[idx].to_int() - '0'.to_int()).to_int64()
    int_part = int_part * 10L + d
    idx += 1
  }
  if idx < chars.length() && chars[idx] == '.' {
    is_float = true
    idx += 1
    while idx < chars.length() && chars[idx] >= '0' && chars[idx] <= '9' {
      has_digits = true
      let d = (chars[idx].to_int() - '0'.to_int()).to_double()
      frac_part = frac_part + d * frac_scale
      frac_scale = frac_scale * 0.1
      idx += 1
    }
  }
  if !has_digits {
    return None
  }
  let mut exp_val = 0
  if idx < chars.length() && (chars[idx] == 'e' || chars[idx] == 'E') {
    is_float = true
    idx += 1
    let mut exp_neg = false
    if idx < chars.length() && chars[idx] == '-' {
      exp_neg = true
      idx += 1
    } else if idx < chars.length() && chars[idx] == '+' {
      idx += 1
    }
    let mut exp_digits = false
    while idx < chars.length() && chars[idx] >= '0' && chars[idx] <= '9' {
      exp_digits = true
      exp_val = exp_val * 10 + (chars[idx].to_int() - '0'.to_int())
      idx += 1
    }
    if !exp_digits {
      return None
    }
    if exp_neg {
      exp_val = -exp_val
    }
  }
  if idx != chars.length() {
    return None
  }
  if !is_float {
    Some(Int(if neg { -int_part } else { int_part }))
  } else {
    let mut f = int_part.to_double() + frac_part
    if exp_val != 0 {
      f = f * @math.pow(10.0, exp_val.to_double())
    }
    Some(Float(if neg { -f } else { f }))
  }
}

///| Execution result including return value, captured stdout, and steps consumed.
pub(all) struct ExecResult {
  value : LuaValue
  output : Array[String]
  steps_used : Int
}
