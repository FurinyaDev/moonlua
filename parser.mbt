///| Recursive-descent parser following Lua 5.3 operator precedence (§3.4.8).

priv struct Parser {
  tokens : Array[Token]
  mut pos : Int
}

fn Parser::peek(self : Parser) -> Token {
  if self.pos < self.tokens.length() {
    self.tokens[self.pos]
  } else {
    TokEof
  }
}

fn Parser::peek_at(self : Parser, offset : Int) -> Token {
  let idx = self.pos + offset
  if idx < self.tokens.length() {
    self.tokens[idx]
  } else {
    TokEof
  }
}

fn Parser::next(self : Parser) -> Token {
  let t = self.peek()
  if self.pos < self.tokens.length() {
    self.pos += 1
  }
  t
}

fn Parser::expect(self : Parser, expected : Token) -> Result[Unit, LuaError] {
  let got = self.next()
  if got == expected {
    Ok(())
  } else {
    Err(
      SyntaxError(
        "expected " + @debug.to_string(expected) + ", got " + @debug.to_string(got),
      ),
    )
  }
}

fn Parser::parse_block(self : Parser) -> Result[Array[Stmt], LuaError] {
  let stmts : Array[Stmt] = []
  while true {
    match self.peek() {
      TokEof | TokEnd | TokElse | TokElseIf | TokUntil => break
      TokSemi => {
        let _ = self.next()
      }
      _ =>
        match self.parse_stmt() {
          Ok(s) => stmts.push(s)
          Err(e) => return Err(e)
        }
    }
  }
  Ok(stmts)
}

fn Parser::parse_param_list(self : Parser) -> Result[Array[String], LuaError] {
  match self.expect(TokLParen) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let params : Array[String] = []
  if self.peek() != TokRParen {
    while true {
      match self.next() {
        TokIdent(name) => params.push(name)
        other =>
          return Err(
            SyntaxError("expected parameter name, got " + @debug.to_string(other)),
          )
      }
      if self.peek() == TokComma {
        let _ = self.next()
      } else {
        break
      }
    }
  }
  match self.expect(TokRParen) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  Ok(params)
}

fn Parser::parse_expr_list(self : Parser) -> Result[Array[Expr], LuaError] {
  let exprs : Array[Expr] = []
  while true {
    match self.parse_expr() {
      Ok(e) => exprs.push(e)
      Err(err) => return Err(err)
    }
    if self.peek() == TokComma {
      let _ = self.next()
    } else {
      break
    }
  }
  Ok(exprs)
}

fn expr_to_lvalue(expr : Expr) -> Result[LValue, LuaError] {
  match expr {
    Var(name) => Ok(LVar(name))
    Index(obj, key) => Ok(LIndex(obj, key))
    _ => Err(SyntaxError("invalid assignment target"))
  }
}

fn Parser::parse_stmt(self : Parser) -> Result[Stmt, LuaError] {
  match self.peek() {
    TokLocal => {
      let _ = self.next()
      if self.peek() == TokFunction {
        let _ = self.next()
        let name = match self.next() {
          TokIdent(n) => n
          other =>
            return Err(
              SyntaxError("expected function name, got " + @debug.to_string(other)),
            )
        }
        let params = match self.parse_param_list() {
          Ok(p) => p
          Err(e) => return Err(e)
        }
        let body = match self.parse_block() {
          Ok(b) => b
          Err(e) => return Err(e)
        }
        match self.expect(TokEnd) {
          Err(e) => return Err(e)
          Ok(_) => ()
        }
        return Ok(LocalFunc(name, params, body))
      }
      let names : Array[String] = []
      while true {
        match self.next() {
          TokIdent(name) => names.push(name)
          other =>
            return Err(
              SyntaxError(
                "expected identifier after local, got " + @debug.to_string(other),
              ),
            )
        }
        if self.peek() == TokComma {
          let _ = self.next()
        } else {
          break
        }
      }
      let values = if self.peek() == TokEq {
        let _ = self.next()
        match self.parse_expr_list() {
          Ok(es) => es
          Err(e) => return Err(e)
        }
      } else {
        []
      }
      Ok(LocalAssign(names, values))
    }
    TokFunction => {
      let _ = self.next()
      let first = match self.next() {
        TokIdent(n) => n
        other =>
          return Err(
            SyntaxError("expected function name, got " + @debug.to_string(other)),
          )
      }
      let mut target : Expr = Var(first)
      let mut is_method = false
      while self.peek() == TokDot {
        let _ = self.next()
        match self.next() {
          TokIdent(field) => target = Index(target, Lit(Str(field)))
          other =>
            return Err(
              SyntaxError("expected field name, got " + @debug.to_string(other)),
            )
        }
      }
      if self.peek() == TokColon {
        let _ = self.next()
        is_method = true
        match self.next() {
          TokIdent(m) => target = Index(target, Lit(Str(m)))
          other =>
            return Err(
              SyntaxError("expected method name, got " + @debug.to_string(other)),
            )
        }
      }
      let raw_params = match self.parse_param_list() {
        Ok(p) => p
        Err(e) => return Err(e)
      }
      let params : Array[String] = []
      if is_method {
        params.push("self")
      }
      for p in raw_params {
        params.push(p)
      }
      let body = match self.parse_block() {
        Ok(b) => b
        Err(e) => return Err(e)
      }
      match self.expect(TokEnd) {
        Err(e) => return Err(e)
        Ok(_) => ()
      }
      let lv = match expr_to_lvalue(target) {
        Ok(v) => v
        Err(e) => return Err(e)
      }
      Ok(Assign([lv], [FuncExpr(params, body)]))
    }
    TokIf => {
      let _ = self.next()
      let cond = match self.parse_expr() {
        Ok(e) => e
        Err(err) => return Err(err)
      }
      match self.expect(TokThen) {
        Err(err) => return Err(err)
        Ok(_) => ()
      }
      let then_body = match self.parse_block() {
        Ok(b) => b
        Err(err) => return Err(err)
      }
      let elseifs : Array[(Expr, Array[Stmt])] = []
      while self.peek() == TokElseIf {
        let _ = self.next()
        let c = match self.parse_expr() {
          Ok(e) => e
          Err(err) => return Err(err)
        }
        match self.expect(TokThen) {
          Err(err) => return Err(err)
          Ok(_) => ()
        }
        let b = match self.parse_block() {
          Ok(blk) => blk
          Err(err) => return Err(err)
        }
        elseifs.push((c, b))
      }
      let else_body = if self.peek() == TokElse {
        let _ = self.next()
        match self.parse_block() {
          Ok(blk) => blk
          Err(err) => return Err(err)
        }
      } else {
        []
      }
      match self.expect(TokEnd) {
        Err(err) => return Err(err)
        Ok(_) => ()
      }
      Ok(IfStmt(cond, then_body, elseifs, else_body))
    }
    TokWhile => {
      let _ = self.next()
      let cond = match self.parse_expr() {
        Ok(e) => e
        Err(err) => return Err(err)
      }
      match self.expect(TokDo) {
        Err(err) => return Err(err)
        Ok(_) => ()
      }
      let body = match self.parse_block() {
        Ok(b) => b
        Err(err) => return Err(err)
      }
      match self.expect(TokEnd) {
        Err(err) => return Err(err)
        Ok(_) => ()
      }
      Ok(WhileStmt(cond, body))
    }
    TokRepeat => {
      let _ = self.next()
      let body = match self.parse_block() {
        Ok(b) => b
        Err(err) => return Err(err)
      }
      match self.expect(TokUntil) {
        Err(err) => return Err(err)
        Ok(_) => ()
      }
      let cond = match self.parse_expr() {
        Ok(e) => e
        Err(err) => return Err(err)
      }
      Ok(RepeatStmt(body, cond))
    }
    TokFor => {
      let _ = self.next()
      let var_name = match self.next() {
        TokIdent(n) => n
        other =>
          return Err(
            SyntaxError("expected loop variable, got " + @debug.to_string(other)),
          )
      }
      match self.expect(TokEq) {
        Err(err) => return Err(err)
        Ok(_) => ()
      }
      let start_e = match self.parse_expr() {
        Ok(e) => e
        Err(err) => return Err(err)
      }
      match self.expect(TokComma) {
        Err(err) => return Err(err)
        Ok(_) => ()
      }
      let stop_e = match self.parse_expr() {
        Ok(e) => e
        Err(err) => return Err(err)
      }
      let step_e = if self.peek() == TokComma {
        let _ = self.next()
        match self.parse_expr() {
          Ok(e) => Some(e)
          Err(err) => return Err(err)
        }
      } else {
        None
      }
      match self.expect(TokDo) {
        Err(err) => return Err(err)
        Ok(_) => ()
      }
      let body = match self.parse_block() {
        Ok(b) => b
        Err(err) => return Err(err)
      }
      match self.expect(TokEnd) {
        Err(err) => return Err(err)
        Ok(_) => ()
      }
      Ok(NumForStmt(var_name, start_e, stop_e, step_e, body))
    }
    TokBreak => {
      let _ = self.next()
      Ok(BreakStmt)
    }
    TokReturn => {
      let _ = self.next()
      match self.peek() {
        TokEof | TokEnd | TokElse | TokElseIf | TokUntil | TokSemi =>
          Ok(ReturnStmt(None))
        _ =>
          match self.parse_expr() {
            Ok(e) => Ok(ReturnStmt(Some(e)))
            Err(err) => Err(err)
          }
      }
    }
    _ => {
      let first_expr = match self.parse_postfix() {
        Ok(e) => e
        Err(err) => return Err(err)
      }
      if self.peek() == TokEq || self.peek() == TokComma {
        let targets : Array[LValue] = []
        match expr_to_lvalue(first_expr) {
          Ok(lv) => targets.push(lv)
          Err(e) => return Err(e)
        }
        while self.peek() == TokComma {
          let _ = self.next()
          let next_e = match self.parse_postfix() {
            Ok(e) => e
            Err(err) => return Err(err)
          }
          match expr_to_lvalue(next_e) {
            Ok(lv) => targets.push(lv)
            Err(e) => return Err(e)
          }
        }
        match self.expect(TokEq) {
          Err(err) => return Err(err)
          Ok(_) => ()
        }
        let values = match self.parse_expr_list() {
          Ok(vs) => vs
          Err(err) => return Err(err)
        }
        Ok(Assign(targets, values))
      } else {
        Ok(ExprStmt(first_expr))
      }
    }
  }
}

fn Parser::parse_expr(self : Parser) -> Result[Expr, LuaError] {
  self.parse_or()
}

fn Parser::parse_or(self : Parser) -> Result[Expr, LuaError] {
  let mut left = match self.parse_and() {
    Ok(e) => e
    Err(err) => return Err(err)
  }
  while self.peek() == TokOr {
    let _ = self.next()
    let right = match self.parse_and() {
      Ok(e) => e
      Err(err) => return Err(err)
    }
    left = Binary("or", left, right)
  }
  Ok(left)
}

fn Parser::parse_and(self : Parser) -> Result[Expr, LuaError] {
  let mut left = match self.parse_cmp() {
    Ok(e) => e
    Err(err) => return Err(err)
  }
  while self.peek() == TokAnd {
    let _ = self.next()
    let right = match self.parse_cmp() {
      Ok(e) => e
      Err(err) => return Err(err)
    }
    left = Binary("and", left, right)
  }
  Ok(left)
}

fn Parser::parse_cmp(self : Parser) -> Result[Expr, LuaError] {
  let mut left = match self.parse_bitor() {
    Ok(e) => e
    Err(err) => return Err(err)
  }
  while true {
    let op = match self.peek() {
      TokEqEq => "=="
      TokNotEq => "~="
      TokLt => "<"
      TokLe => "<="
      TokGt => ">"
      TokGe => ">="
      _ => break
    }
    let _ = self.next()
    let right = match self.parse_bitor() {
      Ok(e) => e
      Err(err) => return Err(err)
    }
    left = Binary(op, left, right)
  }
  Ok(left)
}

fn Parser::parse_bitor(self : Parser) -> Result[Expr, LuaError] {
  let mut left = match self.parse_bitxor() {
    Ok(e) => e
    Err(err) => return Err(err)
  }
  while self.peek() == TokPipe {
    let _ = self.next()
    let right = match self.parse_bitxor() {
      Ok(e) => e
      Err(err) => return Err(err)
    }
    left = Binary("|", left, right)
  }
  Ok(left)
}

fn Parser::parse_bitxor(self : Parser) -> Result[Expr, LuaError] {
  let mut left = match self.parse_bitand() {
    Ok(e) => e
    Err(err) => return Err(err)
  }
  while self.peek() == TokTilde {
    let _ = self.next()
    let right = match self.parse_bitand() {
      Ok(e) => e
      Err(err) => return Err(err)
    }
    left = Binary("~", left, right)
  }
  Ok(left)
}

fn Parser::parse_bitand(self : Parser) -> Result[Expr, LuaError] {
  let mut left = match self.parse_shift() {
    Ok(e) => e
    Err(err) => return Err(err)
  }
  while self.peek() == TokAmp {
    let _ = self.next()
    let right = match self.parse_shift() {
      Ok(e) => e
      Err(err) => return Err(err)
    }
    left = Binary("&", left, right)
  }
  Ok(left)
}

fn Parser::parse_shift(self : Parser) -> Result[Expr, LuaError] {
  let mut left = match self.parse_concat() {
    Ok(e) => e
    Err(err) => return Err(err)
  }
  while true {
    let op = match self.peek() {
      TokShl => "<<"
      TokShr => ">>"
      _ => break
    }
    let _ = self.next()
    let right = match self.parse_concat() {
      Ok(e) => e
      Err(err) => return Err(err)
    }
    left = Binary(op, left, right)
  }
  Ok(left)
}

fn Parser::parse_concat(self : Parser) -> Result[Expr, LuaError] {
  let left = match self.parse_add() {
    Ok(e) => e
    Err(err) => return Err(err)
  }
  if self.peek() == TokConcat {
    let _ = self.next()
    let right = match self.parse_concat() {
      Ok(e) => e
      Err(err) => return Err(err)
    }
    Ok(Binary("..", left, right))
  } else {
    Ok(left)
  }
}

fn Parser::parse_add(self : Parser) -> Result[Expr, LuaError] {
  let mut left = match self.parse_mul() {
    Ok(e) => e
    Err(err) => return Err(err)
  }
  while true {
    let op = match self.peek() {
      TokPlus => "+"
      TokMinus => "-"
      _ => break
    }
    let _ = self.next()
    let right = match self.parse_mul() {
      Ok(e) => e
      Err(err) => return Err(err)
    }
    left = Binary(op, left, right)
  }
  Ok(left)
}

fn Parser::parse_mul(self : Parser) -> Result[Expr, LuaError] {
  let mut left = match self.parse_unary() {
    Ok(e) => e
    Err(err) => return Err(err)
  }
  while true {
    let op = match self.peek() {
      TokStar => "*"
      TokSlash => "/"
      TokFloorDiv => "//"
      TokPercent => "%"
      _ => break
    }
    let _ = self.next()
    let right = match self.parse_unary() {
      Ok(e) => e
      Err(err) => return Err(err)
    }
    left = Binary(op, left, right)
  }
  Ok(left)
}

fn Parser::parse_unary(self : Parser) -> Result[Expr, LuaError] {
  match self.peek() {
    TokMinus => {
      let _ = self.next()
      match self.parse_unary() {
        Ok(e) => Ok(Unary("-", e))
        Err(err) => Err(err)
      }
    }
    TokNot => {
      let _ = self.next()
      match self.parse_unary() {
        Ok(e) => Ok(Unary("not", e))
        Err(err) => Err(err)
      }
    }
    TokHash => {
      let _ = self.next()
      match self.parse_unary() {
        Ok(e) => Ok(Unary("#", e))
        Err(err) => Err(err)
      }
    }
    TokTilde => {
      let _ = self.next()
      match self.parse_unary() {
        Ok(e) => Ok(Unary("~", e))
        Err(err) => Err(err)
      }
    }
    _ => self.parse_pow()
  }
}

fn Parser::parse_pow(self : Parser) -> Result[Expr, LuaError] {
  let base = match self.parse_postfix() {
    Ok(e) => e
    Err(err) => return Err(err)
  }
  if self.peek() == TokCaret {
    let _ = self.next()
    let exp = match self.parse_unary() {
      Ok(e) => e
      Err(err) => return Err(err)
    }
    Ok(Binary("^", base, exp))
  } else {
    Ok(base)
  }
}

fn Parser::parse_call_args(self : Parser) -> Result[Array[Expr], LuaError] {
  match self.expect(TokLParen) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let args : Array[Expr] = []
  if self.peek() != TokRParen {
    while true {
      match self.parse_expr() {
        Ok(a) => args.push(a)
        Err(err) => return Err(err)
      }
      if self.peek() == TokComma {
        let _ = self.next()
      } else {
        break
      }
    }
  }
  match self.expect(TokRParen) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  Ok(args)
}

fn Parser::parse_postfix(self : Parser) -> Result[Expr, LuaError] {
  let mut expr = match self.parse_primary() {
    Ok(e) => e
    Err(err) => return Err(err)
  }
  while true {
    match self.peek() {
      TokDot => {
        let _ = self.next()
        match self.next() {
          TokIdent(field) => expr = Index(expr, Lit(Str(field)))
          other =>
            return Err(
              SyntaxError("expected field name after '.', got " + @debug.to_string(other)),
            )
        }
      }
      TokLBracket => {
        let _ = self.next()
        let key = match self.parse_expr() {
          Ok(k) => k
          Err(err) => return Err(err)
        }
        match self.expect(TokRBracket) {
          Err(err) => return Err(err)
          Ok(_) => ()
        }
        expr = Index(expr, key)
      }
      TokColon => {
        let _ = self.next()
        let method_name = match self.next() {
          TokIdent(m) => m
          other =>
            return Err(
              SyntaxError("expected method name after ':', got " + @debug.to_string(other)),
            )
        }
        let args = match self.parse_call_args() {
          Ok(a) => a
          Err(err) => return Err(err)
        }
        expr = MethodCall(expr, method_name, args)
      }
      TokLParen => {
        let args = match self.parse_call_args() {
          Ok(a) => a
          Err(err) => return Err(err)
        }
        expr = Call(expr, args)
      }
      TokStr(s) => {
        let _ = self.next()
        expr = Call(expr, [Lit(Str(s))])
      }
      TokLBrace =>
        match self.parse_table_lit() {
          Ok(tbl) => expr = Call(expr, [tbl])
          Err(err) => return Err(err)
        }
      _ => break
    }
  }
  Ok(expr)
}

fn Parser::parse_table_lit(self : Parser) -> Result[Expr, LuaError] {
  match self.expect(TokLBrace) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let fields : Array[TableField] = []
  while self.peek() != TokRBrace {
    if self.peek() == TokLBracket {
      let _ = self.next()
      let k = match self.parse_expr() {
        Ok(e) => e
        Err(err) => return Err(err)
      }
      match self.expect(TokRBracket) {
        Err(err) => return Err(err)
        Ok(_) => ()
      }
      match self.expect(TokEq) {
        Err(err) => return Err(err)
        Ok(_) => ()
      }
      let v = match self.parse_expr() {
        Ok(e) => e
        Err(err) => return Err(err)
      }
      fields.push(Indexed(k, v))
    } else if self.peek_at(1) == TokEq {
      match self.next() {
        TokIdent(name) => {
          let _ = self.next()
          let v = match self.parse_expr() {
            Ok(e) => e
            Err(err) => return Err(err)
          }
          fields.push(Named(name, v))
        }
        other =>
          return Err(
            SyntaxError("expected field name, got " + @debug.to_string(other)),
          )
      }
    } else {
      let v = match self.parse_expr() {
        Ok(e) => e
        Err(err) => return Err(err)
      }
      fields.push(Positional(v))
    }
    if self.peek() == TokComma || self.peek() == TokSemi {
      let _ = self.next()
    } else {
      break
    }
  }
  match self.expect(TokRBrace) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  Ok(TableLit(fields))
}

fn Parser::parse_primary(self : Parser) -> Result[Expr, LuaError] {
  match self.peek() {
    TokInt(v) => {
      let _ = self.next()
      Ok(Lit(Int(v)))
    }
    TokFloat(f) => {
      let _ = self.next()
      Ok(Lit(Float(f)))
    }
    TokStr(s) => {
      let _ = self.next()
      Ok(Lit(Str(s)))
    }
    TokTrue => {
      let _ = self.next()
      Ok(Lit(Bool(true)))
    }
    TokFalse => {
      let _ = self.next()
      Ok(Lit(Bool(false)))
    }
    TokNil => {
      let _ = self.next()
      Ok(Lit(Nil))
    }
    TokIdent(name) => {
      let _ = self.next()
      Ok(Var(name))
    }
    TokLParen => {
      let _ = self.next()
      let e = match self.parse_expr() {
        Ok(expr) => expr
        Err(err) => return Err(err)
      }
      match self.expect(TokRParen) {
        Err(err) => Err(err)
        Ok(_) => Ok(e)
      }
    }
    TokLBrace => self.parse_table_lit()
    TokFunction => {
      let _ = self.next()
      let params = match self.parse_param_list() {
        Ok(p) => p
        Err(err) => return Err(err)
      }
      let body = match self.parse_block() {
        Ok(b) => b
        Err(err) => return Err(err)
      }
      match self.expect(TokEnd) {
        Err(err) => return Err(err)
        Ok(_) => ()
      }
      Ok(FuncExpr(params, body))
    }
    other =>
      Err(SyntaxError("unexpected token in expression: " + @debug.to_string(other)))
  }
}

fn parse_chunk(src : String) -> Result[Array[Stmt], LuaError] {
  let tokens = match tokenize(src) {
    Ok(t) => t
    Err(e) => return Err(e)
  }
  let parser : Parser = { tokens, pos: 0 }
  let block = match parser.parse_block() {
    Ok(b) => b
    Err(e) => return Err(e)
  }
  if parser.peek() != TokEof {
    return Err(
      SyntaxError("unexpected trailing token: " + @debug.to_string(parser.peek())),
    )
  }
  Ok(block)
}
