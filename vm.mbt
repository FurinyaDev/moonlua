///| Sandboxed, deterministic Lua 5.3 execution engine with Host FFI & core stdlib.

priv enum ControlFlow {
  Normal
  Break
  Return(LuaValue)
}

///| Embeddable Lua 5.3 VM with deterministic step budget, call-depth limit, and Host FFI.
pub struct Vm {
  priv globals : EnvFrame
  priv output : Array[String]
  mut steps : Int
  max_steps : Int
  mut call_depth : Int
  max_call_depth : Int
}

///| Create a sandboxed Lua 5.3 VM with built-in safe standard library.
pub fn Vm::new(max_steps? : Int = 50000, max_call_depth? : Int = 128) -> Vm {
  let vm : Vm = {
    globals: EnvFrame::new(None),
    output: [],
    steps: 0,
    max_steps,
    call_depth: 0,
    max_call_depth,
  }
  vm.install_stdlib()
  vm
}

///| Register a MoonBit host function callable directly from Lua scripts.
pub fn Vm::register_fn(
  self : Vm,
  name : String,
  func : (Array[LuaValue]) -> Result[LuaValue, LuaError],
) -> Unit {
  self.globals.bind(name, HostFn(name, HostCallback(func)))
}

///| Set a global Lua variable from the MoonBit host.
pub fn Vm::set_global(self : Vm, name : String, value : LuaValue) -> Unit {
  self.globals.bind(name, value)
}

///| Read a global Lua variable from the MoonBit host.
pub fn Vm::get_global(self : Vm, name : String) -> LuaValue {
  self.globals.lookup(name).unwrap_or(Nil)
}

fn Vm::install_stdlib(self : Vm) -> Unit {
  self.register_fn("print", fn(args) {
    let parts : Array[String] = []
    for v in args {
      match self.value_to_string(v) {
        Ok(s) => parts.push(s)
        Err(e) => return Err(e)
      }
    }
    self.output.push(parts.join("\t"))
    Ok(Nil)
  })
  self.register_fn("tostring", fn(args) {
    if args.length() > 0 {
      match self.value_to_string(args[0]) {
        Ok(s) => Ok(Str(s))
        Err(e) => Err(e)
      }
    } else {
      Ok(Str("nil"))
    }
  })
  self.register_fn("tonumber", fn(args) {
    if args.length() == 0 {
      return Ok(Nil)
    }
    match args[0] {
      Int(i) => Ok(Int(i))
      Float(f) => Ok(Float(f))
      Str(s) => Ok(parse_lua_number(s).unwrap_or(Nil))
      _ => Ok(Nil)
    }
  })
  self.register_fn("type", fn(args) {
    let v = if args.length() > 0 { args[0] } else { Nil }
    Ok(Str(lua_type_name(v)))
  })
  self.register_fn("assert", fn(args) {
    let cond = if args.length() > 0 { args[0] } else { Nil }
    if is_truthy(cond) {
      Ok(cond)
    } else {
      let msg = if args.length() > 1 {
        lua_tostring(args[1])
      } else {
        "assertion failed!"
      }
      Err(RuntimeError(msg))
    }
  })
  self.register_fn("error", fn(args) {
    let msg = if args.length() > 0 { lua_tostring(args[0]) } else { "error" }
    Err(RuntimeError(msg))
  })
  self.register_fn("getmetatable", fn(args) {
    if args.length() == 0 {
      return Err(RuntimeError("bad argument #1 to 'getmetatable' (value expected)"))
    }
    match args[0] {
      Table(t) =>
        match t.metatable {
          None => Ok(Nil)
          Some(mt) =>
            match mt.get(Str("__metatable")) {
              Nil => Ok(Table(mt))
              guarded => Ok(guarded)
            }
        }
      _ => Ok(Nil)
    }
  })
  self.register_fn("setmetatable", fn(args) {
    if args.length() < 2 {
      return Err(RuntimeError("bad argument #2 to 'setmetatable' (nil or table expected)"))
    }
    match args[0] {
      Table(t) => {
        match t.metatable {
          Some(existing) =>
            match existing.get(Str("__metatable")) {
              Nil => ()
              _ => return Err(RuntimeError("cannot change a protected metatable"))
            }
          None => ()
        }
        match args[1] {
          Nil => {
            t.metatable = None
            Ok(Table(t))
          }
          Table(mt) => {
            t.metatable = Some(mt)
            Ok(Table(t))
          }
          _ => Err(RuntimeError("bad argument #2 to 'setmetatable' (nil or table expected)"))
        }
      }
      _ => Err(RuntimeError("bad argument #1 to 'setmetatable' (table expected)"))
    }
  })
  self.register_fn("rawget", fn(args) {
    if args.length() < 2 {
      return Err(RuntimeError("rawget expects table and key"))
    }
    match args[0] {
      Table(t) => Ok(t.get(args[1]))
      _ => Err(RuntimeError("bad argument #1 to 'rawget' (table expected)"))
    }
  })
  self.register_fn("rawset", fn(args) {
    if args.length() < 3 {
      return Err(RuntimeError("rawset expects table, key, and value"))
    }
    match args[0] {
      Table(t) =>
        match t.set(args[1], args[2]) {
          Ok(_) => Ok(Table(t))
          Err(e) => Err(e)
        }
      _ => Err(RuntimeError("bad argument #1 to 'rawset' (table expected)"))
    }
  })
  self.register_fn("rawequal", fn(args) {
    if args.length() < 2 {
      return Err(RuntimeError("rawequal expects 2 arguments"))
    }
    Ok(Bool(lua_eq(args[0], args[1])))
  })
  self.register_fn("rawlen", fn(args) {
    if args.length() == 0 {
      return Err(RuntimeError("rawlen expects 1 argument"))
    }
    match args[0] {
      Str(s) => Ok(Int(s.length().to_int64()))
      Table(t) => Ok(Int(t.seq_len()))
      _ => Err(RuntimeError("bad argument #1 to 'rawlen' (table or string expected)"))
    }
  })
  self.register_fn("pcall", fn(args) {
    if args.length() == 0 {
      return Err(RuntimeError("bad argument #1 to 'pcall' (value expected)"))
    }
    let fn_val = args[0]
    let call_args : Array[LuaValue] = []
    for i = 1; i < args.length(); i = i + 1 {
      call_args.push(args[i])
    }
    match self.call_value(fn_val, call_args) {
      Ok(_) => Ok(Bool(true))
      Err(StepBudgetExceeded(limit)) => Err(StepBudgetExceeded(limit))
      Err(CallDepthExceeded(limit)) => Err(CallDepthExceeded(limit))
      Err(_) => Ok(Bool(false))
    }
  })

  // math library
  let math_tbl = LuaTable::new()
  let _ = math_tbl.set(Str("pi"), Float(3.141592653589793))
  let _ = math_tbl.set(Str("maxinteger"), Int(9223372036854775807L))
  let _ = math_tbl.set(Str("mininteger"), Int(-9223372036854775808L))
  let _ = math_tbl.set(
    Str("abs"),
    HostFn("math.abs", HostCallback(fn(args) {
      if args.length() == 0 {
        return Err(RuntimeError("math.abs expects 1 argument"))
      }
      match args[0] {
        Int(i) => Ok(Int(if i < 0L { -i } else { i }))
        Float(f) => Ok(Float(if f < 0.0 { -f } else { f }))
        _ => Err(RuntimeError("math.abs expects number"))
      }
    })),
  )
  let _ = math_tbl.set(
    Str("floor"),
    HostFn("math.floor", HostCallback(fn(args) {
      if args.length() == 0 {
        return Err(RuntimeError("math.floor expects 1 argument"))
      }
      match args[0] {
        Int(i) => Ok(Int(i))
        Float(f) => Ok(Int(f.floor().to_int64()))
        _ => Err(RuntimeError("math.floor expects number"))
      }
    })),
  )
  let _ = math_tbl.set(
    Str("ceil"),
    HostFn("math.ceil", HostCallback(fn(args) {
      if args.length() == 0 {
        return Err(RuntimeError("math.ceil expects 1 argument"))
      }
      match args[0] {
        Int(i) => Ok(Int(i))
        Float(f) => Ok(Int(f.ceil().to_int64()))
        _ => Err(RuntimeError("math.ceil expects number"))
      }
    })),
  )
  let _ = math_tbl.set(
    Str("sqrt"),
    HostFn("math.sqrt", HostCallback(fn(args) {
      if args.length() == 0 {
        return Err(RuntimeError("math.sqrt expects 1 argument"))
      }
      match to_float(args[0]) {
        Some(f) => Ok(Float(f.sqrt()))
        None => Err(RuntimeError("math.sqrt expects number"))
      }
    })),
  )
  let _ = math_tbl.set(
    Str("max"),
    HostFn("math.max", HostCallback(fn(args) {
      if args.length() == 0 {
        return Err(RuntimeError("math.max expects at least 1 argument"))
      }
      let mut best = args[0]
      for i = 1; i < args.length(); i = i + 1 {
        match (to_float(best), to_float(args[i])) {
          (Some(a), Some(b)) => if b > a { best = args[i] }
          _ => return Err(RuntimeError("math.max expects numbers"))
        }
      }
      Ok(best)
    })),
  )
  let _ = math_tbl.set(
    Str("min"),
    HostFn("math.min", HostCallback(fn(args) {
      if args.length() == 0 {
        return Err(RuntimeError("math.min expects at least 1 argument"))
      }
      let mut best = args[0]
      for i = 1; i < args.length(); i = i + 1 {
        match (to_float(best), to_float(args[i])) {
          (Some(a), Some(b)) => if b < a { best = args[i] }
          _ => return Err(RuntimeError("math.min expects numbers"))
        }
      }
      Ok(best)
    })),
  )
  self.globals.bind("math", Table(math_tbl))

  // string library
  let str_tbl = LuaTable::new()
  let _ = str_tbl.set(
    Str("len"),
    HostFn("string.len", HostCallback(fn(args) {
      if args.length() == 0 {
        return Err(RuntimeError("string.len expects 1 argument"))
      }
      match args[0] {
        Str(s) => Ok(Int(s.length().to_int64()))
        _ => Err(RuntimeError("string.len expects string"))
      }
    })),
  )
  let _ = str_tbl.set(
    Str("upper"),
    HostFn("string.upper", HostCallback(fn(args) {
      if args.length() == 0 {
        return Err(RuntimeError("string.upper expects 1 argument"))
      }
      match args[0] {
        Str(s) => Ok(Str(s.to_upper()))
        _ => Err(RuntimeError("string.upper expects string"))
      }
    })),
  )
  let _ = str_tbl.set(
    Str("lower"),
    HostFn("string.lower", HostCallback(fn(args) {
      if args.length() == 0 {
        return Err(RuntimeError("string.lower expects 1 argument"))
      }
      match args[0] {
        Str(s) => Ok(Str(s.to_lower()))
        _ => Err(RuntimeError("string.lower expects string"))
      }
    })),
  )
  let _ = str_tbl.set(
    Str("rep"),
    HostFn("string.rep", HostCallback(fn(args) {
      if args.length() < 2 {
        return Err(RuntimeError("string.rep expects string and count"))
      }
      match (args[0], to_exact_int(args[1])) {
        (Str(s), Some(count)) => {
          let sep = if args.length() >= 3 {
            match args[2] {
              Str(sp) => sp
              _ => ""
            }
          } else {
            ""
          }
          let buf = StringBuilder()
          let n = count.to_int()
          for i = 0; i < n; i = i + 1 {
            if i > 0 && sep.length() > 0 {
              buf.write_string(sep)
            }
            buf.write_string(s)
          }
          Ok(Str(buf.to_string()))
        }
        _ => Err(RuntimeError("invalid arguments to string.rep"))
      }
    })),
  )
  let _ = str_tbl.set(
    Str("reverse"),
    HostFn("string.reverse", HostCallback(fn(args) {
      if args.length() == 0 {
        return Err(RuntimeError("string.reverse expects 1 argument"))
      }
      match args[0] {
        Str(s) => {
          let chars = s.to_array()
          let buf = StringBuilder()
          let mut i = chars.length() - 1
          while i >= 0 {
            buf.write_char(chars[i])
            i -= 1
          }
          Ok(Str(buf.to_string()))
        }
        _ => Err(RuntimeError("string.reverse expects string"))
      }
    })),
  )
  let _ = str_tbl.set(
    Str("sub"),
    HostFn("string.sub", HostCallback(fn(args) {
      if args.length() < 2 {
        return Err(RuntimeError("string.sub expects string and start index"))
      }
      match (args[0], to_exact_int(args[1])) {
        (Str(s), Some(raw_i)) => {
          let chars = s.to_array()
          let len = chars.length()
          let raw_j = if args.length() >= 3 {
            match to_exact_int(args[2]) {
              Some(j) => j.to_int()
              None => return Err(RuntimeError("string.sub end index must be integer"))
            }
          } else {
            len
          }
          let mut i = raw_i.to_int()
          let mut j = raw_j
          if i < 0 {
            i = len + 1 + i
          }
          if j < 0 {
            j = len + 1 + j
          }
          if i < 1 {
            i = 1
          }
          if j > len {
            j = len
          }
          if i > j || len == 0 {
            return Ok(Str(""))
          }
          let buf = StringBuilder()
          for k = i - 1; k < j; k = k + 1 {
            buf.write_char(chars[k])
          }
          Ok(Str(buf.to_string()))
        }
        _ => Err(RuntimeError("invalid arguments to string.sub"))
      }
    })),
  )
  let _ = str_tbl.set(
    Str("byte"),
    HostFn("string.byte", HostCallback(fn(args) {
      if args.length() == 0 {
        return Err(RuntimeError("string.byte expects string"))
      }
      match args[0] {
        Str(s) => {
          let chars = s.to_array()
          let len = chars.length()
          let mut idx = if args.length() >= 2 {
            match to_exact_int(args[1]) {
              Some(n) => n.to_int()
              None => return Err(RuntimeError("string.byte index must be integer"))
            }
          } else {
            1
          }
          if idx < 0 {
            idx = len + 1 + idx
          }
          if idx < 1 || idx > len {
            Ok(Nil)
          } else {
            Ok(Int(chars[idx - 1].to_int().to_int64()))
          }
        }
        _ => Err(RuntimeError("string.byte expects string"))
      }
    })),
  )
  let _ = str_tbl.set(
    Str("char"),
    HostFn("string.char", HostCallback(fn(args) {
      let buf = StringBuilder()
      for a in args {
        match to_exact_int(a) {
          Some(code) =>
            if code < 0L || code > 255L {
              return Err(RuntimeError("string.char value out of range"))
            } else {
              match Int::to_char(code.to_int()) {
                Some(ch) => buf.write_char(ch)
                None => return Err(RuntimeError("invalid character code"))
              }
            }
          None => return Err(RuntimeError("string.char expects integer arguments"))
        }
      }
      Ok(Str(buf.to_string()))
    })),
  )
  self.globals.bind("string", Table(str_tbl))

  // table library
  let table_tbl = LuaTable::new()
  let _ = table_tbl.set(
    Str("insert"),
    HostFn("table.insert", HostCallback(fn(args) {
      if args.length() < 2 {
        return Err(RuntimeError("table.insert expects table and value"))
      }
      match args[0] {
        Table(t) => {
          let len = t.seq_len()
          if args.length() == 2 {
            let _ = t.set(Int(len + 1L), args[1])
            Ok(Nil)
          } else {
            match to_exact_int(args[1]) {
              Some(pos) => {
                let mut idx = len
                while idx >= pos {
                  let _ = t.set(Int(idx + 1L), t.get(Int(idx)))
                  idx -= 1L
                }
                let _ = t.set(Int(pos), args[2])
                Ok(Nil)
              }
              None => Err(RuntimeError("table.insert position must be integer"))
            }
          }
        }
        _ => Err(RuntimeError("table.insert expects table"))
      }
    })),
  )
  let _ = table_tbl.set(
    Str("remove"),
    HostFn("table.remove", HostCallback(fn(args) {
      if args.length() == 0 {
        return Err(RuntimeError("table.remove expects table"))
      }
      match args[0] {
        Table(t) => {
          let len = t.seq_len()
          if len == 0L {
            return Ok(Nil)
          }
          let pos = if args.length() >= 2 {
            match to_exact_int(args[1]) {
              Some(p) => p
              None => return Err(RuntimeError("table.remove position must be integer"))
            }
          } else {
            len
          }
          let removed = t.get(Int(pos))
          let mut idx = pos
          while idx < len {
            let _ = t.set(Int(idx), t.get(Int(idx + 1L)))
            idx += 1L
          }
          let _ = t.set(Int(len), Nil)
          Ok(removed)
        }
        _ => Err(RuntimeError("table.remove expects table"))
      }
    })),
  )
  let _ = table_tbl.set(
    Str("concat"),
    HostFn("table.concat", HostCallback(fn(args) {
      if args.length() == 0 {
        return Err(RuntimeError("table.concat expects table"))
      }
      match args[0] {
        Table(t) => {
          let sep = if args.length() >= 2 { lua_tostring(args[1]) } else { "" }
          let len = t.seq_len()
          let parts : Array[String] = []
          let mut i : Int64 = 1L
          while i <= len {
            parts.push(lua_tostring(t.get(Int(i))))
            i += 1L
          }
          Ok(Str(parts.join(sep)))
        }
        _ => Err(RuntimeError("table.concat expects table"))
      }
    })),
  )
  let _ = table_tbl.set(
    Str("sort"),
    HostFn("table.sort", HostCallback(fn(args) {
      if args.length() == 0 {
        return Err(RuntimeError("table.sort expects table"))
      }
      match args[0] {
        Table(t) => {
          let comp : LuaValue? = if args.length() >= 2 { Some(args[1]) } else { None }
          let n = t.seq_len().to_int()
          let items : Array[LuaValue] = []
          for i = 1; i <= n; i = i + 1 {
            items.push(t.get(Int(i.to_int64())))
          }
          // Deterministic insertion sort respecting VM step budget & Lua comparator semantics
          for i = 1; i < items.length(); i = i + 1 {
            let key = items[i]
            let mut j = i - 1
            while j >= 0 {
              let less = match comp {
                Some(fn_v) =>
                  match self.call_value(fn_v, [key, items[j]]) {
                    Ok(v) => is_truthy(v)
                    Err(e) => return Err(e)
                  }
                None =>
                  match self.eval_binary_vm("<", key, items[j]) {
                    Ok(v) => is_truthy(v)
                    Err(e) => return Err(e)
                  }
              }
              if less {
                items[j + 1] = items[j]
                j -= 1
              } else {
                break
              }
            }
            items[j + 1] = key
          }
          for i = 0; i < items.length(); i = i + 1 {
            let _ = t.set(Int((i + 1).to_int64()), items[i])
          }
          Ok(Nil)
        }
        _ => Err(RuntimeError("table.sort expects table"))
      }
    })),
  )
  self.globals.bind("table", Table(table_tbl))
}

fn Vm::tick(self : Vm) -> Result[Unit, LuaError] {
  self.steps += 1
  if self.steps > self.max_steps {
    Err(StepBudgetExceeded(self.max_steps))
  } else {
    Ok(())
  }
}

fn get_metamethod(v : LuaValue, name : String) -> LuaValue? {
  match v {
    Table(t) =>
      match t.metatable {
        Some(mt) =>
          match mt.get(Str(name)) {
            Nil => None
            mm => Some(mm)
          }
        None => None
      }
    _ => None
  }
}

fn Vm::table_index(self : Vm, obj : LuaValue, key : LuaValue) -> Result[LuaValue, LuaError] {
  let mut cur = obj
  for _hop = 0; _hop < 100; _hop = _hop + 1 {
    match cur {
      Table(t) => {
        let raw = t.get(key)
        match raw {
          Nil =>
            match get_metamethod(cur, "__index") {
              None => return Ok(Nil)
              Some(Table(_) as next_tbl) => cur = next_tbl
              Some(mm) => return self.call_value(mm, [cur, key])
            }
          found => return Ok(found)
        }
      }
      other =>
        return Err(
          RuntimeError("attempt to index a " + lua_type_name(other) + " value"),
        )
    }
  }
  Err(RuntimeError("loop in gettable"))
}

fn Vm::table_newindex(
  self : Vm,
  obj : LuaValue,
  key : LuaValue,
  val : LuaValue,
) -> Result[Unit, LuaError] {
  let mut cur = obj
  for _hop = 0; _hop < 100; _hop = _hop + 1 {
    match cur {
      Table(t) => {
        let existing = t.get(key)
        match existing {
          Nil =>
            match get_metamethod(cur, "__newindex") {
              None => return t.set(key, val)
              Some(Table(_) as next_tbl) => cur = next_tbl
              Some(mm) =>
                match self.call_value(mm, [cur, key, val]) {
                  Ok(_) => return Ok(())
                  Err(e) => return Err(e)
                }
            }
          _ => return t.set(key, val)
        }
      }
      other =>
        return Err(
          RuntimeError("attempt to index a " + lua_type_name(other) + " value"),
        )
    }
  }
  Err(RuntimeError("loop in settable"))
}

fn Vm::value_to_string(self : Vm, v : LuaValue) -> Result[String, LuaError] {
  match get_metamethod(v, "__tostring") {
    Some(mm) =>
      match self.call_value(mm, [v]) {
        Ok(Str(s)) => Ok(s)
        Ok(other) => Ok(lua_tostring(other))
        Err(e) => Err(e)
      }
    None => Ok(lua_tostring(v))
  }
}

fn Vm::call_value(
  self : Vm,
  callee : LuaValue,
  args : Array[LuaValue],
) -> Result[LuaValue, LuaError] {
  match self.tick() {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  self.call_depth += 1
  if self.call_depth > self.max_call_depth {
    self.call_depth -= 1
    return Err(CallDepthExceeded(self.max_call_depth))
  }
  let result = match callee {
    HostFn(_, HostCallback(f)) => f(args)
    Closure(c) => {
      let frame = EnvFrame::new(Some(c.captured))
      for i = 0; i < c.params.length(); i = i + 1 {
        let v = if i < args.length() { args[i] } else { Nil }
        frame.bind(c.params[i], v)
      }
      match self.exec_block(c.body, frame) {
        Ok(Return(v)) => Ok(v)
        Ok(_) => Ok(Nil)
        Err(e) => Err(e)
      }
    }
    other =>
      match get_metamethod(other, "__call") {
        Some(mm) => {
          let call_args : Array[LuaValue] = [other]
          for a in args {
            call_args.push(a)
          }
          self.call_value(mm, call_args)
        }
        None => Err(RuntimeError("attempt to call a " + lua_type_name(other) + " value"))
      }
  }
  self.call_depth -= 1
  result
}

fn Vm::eval_expr(self : Vm, expr : Expr, env : EnvFrame) -> Result[LuaValue, LuaError] {
  match self.tick() {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  match expr {
    Lit(v) => Ok(v)
    Var(name) => Ok(env.lookup(name).unwrap_or(Nil))
    FuncExpr(params, body) => {
      let id = next_fn_id.val
      next_fn_id.val = id + 1
      Ok(Closure({ id, params, body, captured: env }))
    }
    TableLit(fields) => {
      let tbl = LuaTable::new()
      let mut seq_idx : Int64 = 1L
      for field in fields {
        match field {
          Positional(e) => {
            let v = match self.eval_expr(e, env) {
              Ok(val) => val
              Err(err) => return Err(err)
            }
            match tbl.set(Int(seq_idx), v) {
              Err(err) => return Err(err)
              Ok(_) => ()
            }
            seq_idx += 1L
          }
          Named(k, e) => {
            let v = match self.eval_expr(e, env) {
              Ok(val) => val
              Err(err) => return Err(err)
            }
            match tbl.set(Str(k), v) {
              Err(err) => return Err(err)
              Ok(_) => ()
            }
          }
          Indexed(ke, ve) => {
            let k = match self.eval_expr(ke, env) {
              Ok(val) => val
              Err(err) => return Err(err)
            }
            let v = match self.eval_expr(ve, env) {
              Ok(val) => val
              Err(err) => return Err(err)
            }
            match tbl.set(k, v) {
              Err(err) => return Err(err)
              Ok(_) => ()
            }
          }
        }
      }
      Ok(Table(tbl))
    }
    Index(obj_e, key_e) => {
      let obj = match self.eval_expr(obj_e, env) {
        Ok(v) => v
        Err(e) => return Err(e)
      }
      let key = match self.eval_expr(key_e, env) {
        Ok(v) => v
        Err(e) => return Err(e)
      }
      self.table_index(obj, key)
    }
    Unary(op, inner) => {
      let v = match self.eval_expr(inner, env) {
        Ok(val) => val
        Err(e) => return Err(e)
      }
      match op {
        "-" =>
          match coerce_arith(v) {
            Some(Int(i)) => Ok(Int(-i))
            Some(Float(f)) => Ok(Float(-f))
            _ =>
              match get_metamethod(v, "__unm") {
                Some(mm) => self.call_value(mm, [v, v])
                None => Err(RuntimeError("attempt to negate non-number"))
              }
          }
        "not" => Ok(Bool(!is_truthy(v)))
        "#" =>
          match v {
            Str(s) => Ok(Int(s.length().to_int64()))
            Table(t) =>
              match get_metamethod(v, "__len") {
                Some(mm) => self.call_value(mm, [v, v])
                None => Ok(Int(t.seq_len()))
              }
            other =>
              Err(
                RuntimeError(
                  "attempt to get length of a " + lua_type_name(other) + " value",
                ),
              )
          }
        "~" =>
          match to_exact_int(v) {
            Some(i) => Ok(Int(i.lnot()))
            None => Err(RuntimeError("bitwise NOT requires integer"))
          }
        _ => Err(RuntimeError("unknown unary op: " + op))
      }
    }
    Binary("and", l, r) => {
      let lv = match self.eval_expr(l, env) {
        Ok(val) => val
        Err(e) => return Err(e)
      }
      if is_truthy(lv) {
        self.eval_expr(r, env)
      } else {
        Ok(lv)
      }
    }
    Binary("or", l, r) => {
      let lv = match self.eval_expr(l, env) {
        Ok(val) => val
        Err(e) => return Err(e)
      }
      if is_truthy(lv) {
        Ok(lv)
      } else {
        self.eval_expr(r, env)
      }
    }
    Binary(op, l, r) => {
      let lv = match self.eval_expr(l, env) {
        Ok(val) => val
        Err(e) => return Err(e)
      }
      let rv = match self.eval_expr(r, env) {
        Ok(val) => val
        Err(e) => return Err(e)
      }
      self.eval_binary_vm(op, lv, rv)
    }
    Call(callee_e, arg_es) => {
      let callee = match self.eval_expr(callee_e, env) {
        Ok(v) => v
        Err(e) => return Err(e)
      }
      let args : Array[LuaValue] = []
      for ae in arg_es {
        match self.eval_expr(ae, env) {
          Ok(v) => args.push(v)
          Err(e) => return Err(e)
        }
      }
      self.call_value(callee, args)
    }
    MethodCall(obj_e, method_name, arg_es) => {
      let obj = match self.eval_expr(obj_e, env) {
        Ok(v) => v
        Err(e) => return Err(e)
      }
      let callee = match self.table_index(obj, Str(method_name)) {
        Ok(c) => c
        Err(e) => return Err(e)
      }
      let args : Array[LuaValue] = [obj]
      for ae in arg_es {
        match self.eval_expr(ae, env) {
          Ok(v) => args.push(v)
          Err(e) => return Err(e)
        }
      }
      self.call_value(callee, args)
    }
  }
}

fn bin_metamethod_name(op : String) -> String? {
  match op {
    "+" => Some("__add")
    "-" => Some("__sub")
    "*" => Some("__mul")
    "/" => Some("__div")
    "//" => Some("__idiv")
    "%" => Some("__mod")
    "^" => Some("__pow")
    ".." => Some("__concat")
    _ => None
  }
}

fn find_bin_metamethod(lv : LuaValue, rv : LuaValue, name : String) -> LuaValue? {
  match get_metamethod(lv, name) {
    Some(mm) => Some(mm)
    None => get_metamethod(rv, name)
  }
}

fn Vm::eval_binary_vm(
  self : Vm,
  op : String,
  lv : LuaValue,
  rv : LuaValue,
) -> Result[LuaValue, LuaError] {
  match op {
    "==" | "~=" => {
      let mut eq = lua_eq(lv, rv)
      if !eq {
        match (lv, rv) {
          (Table(_), Table(_)) =>
            match find_bin_metamethod(lv, rv, "__eq") {
              Some(mm) =>
                match self.call_value(mm, [lv, rv]) {
                  Ok(res) => eq = is_truthy(res)
                  Err(e) => return Err(e)
                }
              None => ()
            }
          _ => ()
        }
      }
      return Ok(Bool(if op == "==" { eq } else { !eq }))
    }
    ".." =>
      match (lv, rv) {
        (Str(_) | Int(_) | Float(_), Str(_) | Int(_) | Float(_)) =>
          return Ok(Str(lua_tostring(lv) + lua_tostring(rv)))
        _ =>
          match find_bin_metamethod(lv, rv, "__concat") {
            Some(mm) => return self.call_value(mm, [lv, rv])
            None =>
              return Err(
                RuntimeError(
                  "attempt to concatenate a " + lua_type_name(lv) + " value",
                ),
              )
          }
      }
    "<" | ">" | "<=" | ">=" =>
      match (lv, rv) {
        (Str(_), Str(_)) | (Int(_) | Float(_), Int(_) | Float(_)) =>
          return eval_binary(op, lv, rv)
        _ =>
          if op == "<" {
            match find_bin_metamethod(lv, rv, "__lt") {
              Some(mm) =>
                return match self.call_value(mm, [lv, rv]) {
                  Ok(v) => Ok(Bool(is_truthy(v)))
                  Err(e) => Err(e)
                }
              None => ()
            }
          } else if op == ">" {
            match find_bin_metamethod(rv, lv, "__lt") {
              Some(mm) =>
                return match self.call_value(mm, [rv, lv]) {
                  Ok(v) => Ok(Bool(is_truthy(v)))
                  Err(e) => Err(e)
                }
              None => ()
            }
          } else if op == "<=" {
            match find_bin_metamethod(lv, rv, "__le") {
              Some(mm) =>
                return match self.call_value(mm, [lv, rv]) {
                  Ok(v) => Ok(Bool(is_truthy(v)))
                  Err(e) => Err(e)
                }
              None =>
                match find_bin_metamethod(rv, lv, "__lt") {
                  Some(mm) =>
                    return match self.call_value(mm, [rv, lv]) {
                      Ok(v) => Ok(Bool(!is_truthy(v)))
                      Err(e) => Err(e)
                    }
                  None => ()
                }
            }
          } else {
            match find_bin_metamethod(rv, lv, "__le") {
              Some(mm) =>
                return match self.call_value(mm, [rv, lv]) {
                  Ok(v) => Ok(Bool(is_truthy(v)))
                  Err(e) => Err(e)
                }
              None =>
                match find_bin_metamethod(lv, rv, "__lt") {
                  Some(mm) =>
                    return match self.call_value(mm, [lv, rv]) {
                      Ok(v) => Ok(Bool(!is_truthy(v)))
                      Err(e) => Err(e)
                    }
                  None => ()
                }
            }
          }
      }
    _ => ()
  }
  match eval_binary(op, lv, rv) {
    Ok(v) => Ok(v)
    Err(orig_err) =>
      match bin_metamethod_name(op) {
        Some(mm_name) =>
          match find_bin_metamethod(lv, rv, mm_name) {
            Some(mm) => self.call_value(mm, [lv, rv])
            None => Err(orig_err)
          }
        None => Err(orig_err)
      }
  }
}

fn eval_binary(op : String, lv : LuaValue, rv : LuaValue) -> Result[LuaValue, LuaError] {
  match op {
    "==" => return Ok(Bool(lua_eq(lv, rv)))
    "~=" => return Ok(Bool(!lua_eq(lv, rv)))
    ".." => return Ok(Str(lua_tostring(lv) + lua_tostring(rv)))
    _ => ()
  }
  // Comparisons preserve string vs number distinction without numeric coercion
  match (op, lv, rv) {
    ("<", Str(a), Str(b)) => return Ok(Bool(lua_str_cmp(a, b) < 0))
    ("<=", Str(a), Str(b)) => return Ok(Bool(lua_str_cmp(a, b) <= 0))
    (">", Str(a), Str(b)) => return Ok(Bool(lua_str_cmp(a, b) > 0))
    (">=", Str(a), Str(b)) => return Ok(Bool(lua_str_cmp(a, b) >= 0))
    ("<", Int(a), Int(b)) => return Ok(Bool(a < b))
    ("<=", Int(a), Int(b)) => return Ok(Bool(a <= b))
    (">", Int(a), Int(b)) => return Ok(Bool(a > b))
    (">=", Int(a), Int(b)) => return Ok(Bool(a >= b))
    ("<", _, _) | ("<=", _, _) | (">", _, _) | (">=", _, _) =>
      match (lv, rv) {
        (Int(_) | Float(_), Int(_) | Float(_)) =>
          match (to_float(lv), to_float(rv)) {
            (Some(a), Some(b)) =>
              return match op {
                "<" => Ok(Bool(a < b))
                "<=" => Ok(Bool(a <= b))
                ">" => Ok(Bool(a > b))
                ">=" => Ok(Bool(a >= b))
                _ => Err(RuntimeError("unreachable"))
              }
            _ => ()
          }
        _ =>
          return Err(
            RuntimeError(
              "attempt to compare " + lua_type_name(lv) + " with " + lua_type_name(rv),
            ),
          )
      }
    _ => ()
  }
  // Bitwise ops coerce numeric strings to exact integers
  match op {
    "&" | "|" | "~" | "<<" | ">>" =>
      match (to_exact_int(lv), to_exact_int(rv)) {
        (Some(a), Some(b)) =>
          return match op {
            "&" => Ok(Int(a & b))
            "|" => Ok(Int(a | b))
            "~" => Ok(Int(a ^ b))
            "<<" => Ok(Int(lua_shl(a, b)))
            ">>" => Ok(Int(lua_shr(a, b)))
            _ => Err(RuntimeError("unreachable"))
          }
        _ => return Err(RuntimeError("bitwise operation requires integer operands"))
      }
    _ => ()
  }
  // Arithmetic ops coerce numeric strings to Float per Lua 5.3 §3.4.3; Int+Int stays Int64
  let nl = match coerce_arith(lv) {
    Some(v) => v
    None =>
      return Err(
        RuntimeError("attempt to perform '" + op + "' on incompatible types"),
      )
  }
  let nr = match coerce_arith(rv) {
    Some(v) => v
    None =>
      return Err(
        RuntimeError("attempt to perform '" + op + "' on incompatible types"),
      )
  }
  match (op, nl, nr) {
    ("+", Int(a), Int(b)) => return Ok(Int(a + b))
    ("-", Int(a), Int(b)) => return Ok(Int(a - b))
    ("*", Int(a), Int(b)) => return Ok(Int(a * b))
    ("//", Int(a), Int(b)) =>
      if b == 0L {
        return Err(RuntimeError("attempt to divide by zero"))
      } else {
        return Ok(Int(lua_floor_div_int(a, b)))
      }
    ("%", Int(a), Int(b)) =>
      if b == 0L {
        return Err(RuntimeError("attempt to perform 'n%0'"))
      } else {
        return Ok(Int(lua_mod_int(a, b)))
      }
    _ => ()
  }
  // Floating-point / mixed Int+Float path
  match (to_float(nl), to_float(nr)) {
    (Some(a), Some(b)) =>
      match op {
        "+" => Ok(Float(a + b))
        "-" => Ok(Float(a - b))
        "*" => Ok(Float(a * b))
        "/" => Ok(Float(a / b))
        "//" => Ok(Float((a / b).floor()))
        "%" => Ok(Float(a - (a / b).floor() * b))
        "^" => Ok(Float(@math.pow(a, b)))
        _ => Err(RuntimeError("unsupported numeric op: " + op))
      }
    _ => Err(RuntimeError("attempt to perform '" + op + "' on incompatible types"))
  }
}

fn Vm::exec_block(
  self : Vm,
  stmts : Array[Stmt],
  env : EnvFrame,
) -> Result[ControlFlow, LuaError] {
  for stmt in stmts {
    match self.tick() {
      Err(e) => return Err(e)
      Ok(_) => ()
    }
    match stmt {
      LocalAssign(names, exprs) => {
        let vals : Array[LuaValue] = []
        for e in exprs {
          match self.eval_expr(e, env) {
            Ok(v) => vals.push(v)
            Err(err) => return Err(err)
          }
        }
        for i = 0; i < names.length(); i = i + 1 {
          let v = if i < vals.length() { vals[i] } else { Nil }
          env.bind(names[i], v)
        }
      }
      LocalFunc(name, params, body) => {
        // Define name first so recursive local functions capture themselves.
        env.bind(name, Nil)
        let id = next_fn_id.val
        next_fn_id.val = id + 1
        env.bind(name, Closure({ id, params, body, captured: env }))
      }
      Assign(targets, exprs) => {
        let vals : Array[LuaValue] = []
        for e in exprs {
          match self.eval_expr(e, env) {
            Ok(v) => vals.push(v)
            Err(err) => return Err(err)
          }
        }
        for i = 0; i < targets.length(); i = i + 1 {
          let v = if i < vals.length() { vals[i] } else { Nil }
          match targets[i] {
            LVar(name) =>
              if !env.assign_existing(name, v) {
                self.globals.bind(name, v)
              }
            LIndex(obj_e, key_e) => {
              let obj = match self.eval_expr(obj_e, env) {
                Ok(o) => o
                Err(err) => return Err(err)
              }
              let key = match self.eval_expr(key_e, env) {
                Ok(k) => k
                Err(err) => return Err(err)
              }
              match self.table_newindex(obj, key, v) {
                Err(err) => return Err(err)
                Ok(_) => ()
              }
            }
          }
        }
      }
      ExprStmt(expr) =>
        match self.eval_expr(expr, env) {
          Ok(_) => ()
          Err(err) => return Err(err)
        }
      IfStmt(cond, then_b, elseifs, else_b) => {
        let cv = match self.eval_expr(cond, env) {
          Ok(v) => v
          Err(err) => return Err(err)
        }
        if is_truthy(cv) {
          let sub = EnvFrame::new(Some(env))
          match self.exec_block(then_b, sub) {
            Ok(Normal) => ()
            other => return other
          }
        } else {
          let mut matched = false
          for pair in elseifs {
            let ec = match self.eval_expr(pair.0, env) {
              Ok(v) => v
              Err(err) => return Err(err)
            }
            if is_truthy(ec) {
              matched = true
              let sub = EnvFrame::new(Some(env))
              match self.exec_block(pair.1, sub) {
                Ok(Normal) => break
                other => return other
              }
            }
          }
          if !matched && else_b.length() > 0 {
            let sub = EnvFrame::new(Some(env))
            match self.exec_block(else_b, sub) {
              Ok(Normal) => ()
              other => return other
            }
          }
        }
      }
      WhileStmt(cond, body) =>
        while true {
          let cv = match self.eval_expr(cond, env) {
            Ok(v) => v
            Err(err) => return Err(err)
          }
          if !is_truthy(cv) {
            break
          }
          let sub = EnvFrame::new(Some(env))
          match self.exec_block(body, sub) {
            Ok(Normal) => ()
            Ok(Break) => break
            Ok(Return(v)) => return Ok(Return(v))
            Err(err) => return Err(err)
          }
        }
      RepeatStmt(body, cond) =>
        while true {
          let sub = EnvFrame::new(Some(env))
          match self.exec_block(body, sub) {
            Ok(Normal) => ()
            Ok(Break) => break
            Ok(Return(v)) => return Ok(Return(v))
            Err(err) => return Err(err)
          }
          // In Lua, `until` condition can see locals declared inside `repeat` block.
          let cv = match self.eval_expr(cond, sub) {
            Ok(v) => v
            Err(err) => return Err(err)
          }
          if is_truthy(cv) {
            break
          }
        }
      NumForStmt(var_name, start_e, stop_e, step_e, body) => {
        let start_v = match self.eval_expr(start_e, env) {
          Ok(v) => v
          Err(err) => return Err(err)
        }
        let stop_v = match self.eval_expr(stop_e, env) {
          Ok(v) => v
          Err(err) => return Err(err)
        }
        let step_v = match step_e {
          Some(se) =>
            match self.eval_expr(se, env) {
              Ok(v) => v
              Err(err) => return Err(err)
            }
          None => Int(1L)
        }
        match (start_v, stop_v, step_v) {
          (Int(s0), Int(lim), Int(step)) => {
            if step == 0L {
              return Err(RuntimeError("'for' step is zero"))
            }
            let mut cur = s0
            while (step > 0L && cur <= lim) || (step < 0L && cur >= lim) {
              let sub = EnvFrame::new(Some(env))
              sub.bind(var_name, Int(cur))
              match self.exec_block(body, sub) {
                Ok(Normal) => ()
                Ok(Break) => break
                Ok(Return(v)) => return Ok(Return(v))
                Err(err) => return Err(err)
              }
              cur += step
            }
          }
          _ =>
            match (to_float(start_v), to_float(stop_v), to_float(step_v)) {
              (Some(s0), Some(lim), Some(step)) => {
                if step == 0.0 {
                  return Err(RuntimeError("'for' step is zero"))
                }
                let mut cur = s0
                while (step > 0.0 && cur <= lim) || (step < 0.0 && cur >= lim) {
                  let sub = EnvFrame::new(Some(env))
                  sub.bind(var_name, Float(cur))
                  match self.exec_block(body, sub) {
                    Ok(Normal) => ()
                    Ok(Break) => break
                    Ok(Return(v)) => return Ok(Return(v))
                    Err(err) => return Err(err)
                  }
                  cur += step
                }
              }
              _ => return Err(RuntimeError("'for' limits must be numbers"))
            }
        }
      }
      BreakStmt => return Ok(Break)
      ReturnStmt(opt) =>
        match opt {
          None => return Ok(Return(Nil))
          Some(expr) =>
            match self.eval_expr(expr, env) {
              Ok(v) => return Ok(Return(v))
              Err(err) => return Err(err)
            }
        }
    }
  }
  Ok(Normal)
}

///| Execute a Lua 5.3 chunk inside this VM, returning its result and captured output.
pub fn Vm::eval(self : Vm, src : String) -> Result[ExecResult, LuaError] {
  let block = match parse_chunk(src) {
    Ok(b) => b
    Err(e) => return Err(e)
  }
  let chunk_env = EnvFrame::new(Some(self.globals))
  let start_steps = self.steps
  let out_start = self.output.length()
  match self.exec_block(block, chunk_env) {
    Err(e) => Err(e)
    Ok(flow) => {
      let ret = match flow {
        Return(v) => v
        _ => Nil
      }
      let chunk_out : Array[String] = []
      for i = out_start; i < self.output.length(); i = i + 1 {
        chunk_out.push(self.output[i])
      }
      Ok({
        value: ret,
        output: chunk_out,
        steps_used: self.steps - start_steps,
      })
    }
  }
}
