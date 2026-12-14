///| Lua 5.3 Lexer supporting integers, hex, floats, long strings, and block comments.

#derive(Debug, Eq)
priv enum Token {
  TokInt(Int64)
  TokFloat(Double)
  TokStr(String)
  TokIdent(String)
  TokLocal
  TokFunction
  TokIf
  TokThen
  TokElseIf
  TokElse
  TokWhile
  TokRepeat
  TokUntil
  TokFor
  TokDo
  TokEnd
  TokBreak
  TokReturn
  TokTrue
  TokFalse
  TokNil
  TokAnd
  TokOr
  TokNot
  TokPlus
  TokMinus
  TokStar
  TokSlash
  TokFloorDiv
  TokPercent
  TokCaret
  TokHash
  TokAmp
  TokPipe
  TokTilde
  TokShl
  TokShr
  TokConcat
  TokDot
  TokColon
  TokEq
  TokEqEq
  TokNotEq
  TokLt
  TokLe
  TokGt
  TokGe
  TokLParen
  TokRParen
  TokLBrace
  TokRBrace
  TokLBracket
  TokRBracket
  TokComma
  TokSemi
  TokEof
}

fn is_alpha(c : Char) -> Bool {
  (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || c == '_'
}

fn is_digit(c : Char) -> Bool {
  c >= '0' && c <= '9'
}

fn is_hex(c : Char) -> Bool {
  is_digit(c) || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F')
}

fn tokenize(src : String) -> Result[Array[Token], LuaError] {
  let chars = src.to_array()
  let n = chars.length()
  let tokens : Array[Token] = []
  let mut i = 0
  while i < n {
    let c = chars[i]
    if c == ' ' || c == '\t' || c == '\r' || c == '\n' {
      i += 1
      continue
    }
    // Comments: -- line or --[[ block ]]
    if c == '-' && i + 1 < n && chars[i + 1] == '-' {
      i += 2
      if i + 1 < n && chars[i] == '[' && chars[i + 1] == '[' {
        i += 2
        let mut closed = false
        while i + 1 < n {
          if chars[i] == ']' && chars[i + 1] == ']' {
            i += 2
            closed = true
            break
          }
          i += 1
        }
        if !closed {
          return Err(SyntaxError("unterminated block comment"))
        }
      } else {
        while i < n && chars[i] != '\n' {
          i += 1
        }
      }
      continue
    }
    // Long string [[ ... ]]
    if c == '[' && i + 1 < n && chars[i + 1] == '[' {
      i += 2
      if i < n && chars[i] == '\n' {
        i += 1
      }
      let buf = StringBuilder()
      let mut closed = false
      while i + 1 < n {
        if chars[i] == ']' && chars[i + 1] == ']' {
          i += 2
          closed = true
          break
        }
        buf.write_char(chars[i])
        i += 1
      }
      if !closed {
        return Err(SyntaxError("unterminated long string"))
      }
      tokens.push(TokStr(buf.to_string()))
      continue
    }
    // Numbers: decimal int, hex int, or float
    if is_digit(c) {
      let start = i
      if c == '0' && i + 1 < n && (chars[i + 1] == 'x' || chars[i + 1] == 'X') {
        i += 2
        while i < n && is_hex(chars[i]) {
          i += 1
        }
      } else {
        while i < n && is_digit(chars[i]) {
          i += 1
        }
        if i < n && chars[i] == '.' && !(i + 1 < n && chars[i + 1] == '.') {
          i += 1
          while i < n && is_digit(chars[i]) {
            i += 1
          }
        }
        if i < n && (chars[i] == 'e' || chars[i] == 'E') {
          i += 1
          if i < n && (chars[i] == '+' || chars[i] == '-') {
            i += 1
          }
          while i < n && is_digit(chars[i]) {
            i += 1
          }
        }
      }
      let num_buf = StringBuilder()
      for k = start; k < i; k = k + 1 {
        num_buf.write_char(chars[k])
      }
      match parse_lua_number(num_buf.to_string()) {
        Some(Int(v)) => tokens.push(TokInt(v))
        Some(Float(f)) => tokens.push(TokFloat(f))
        _ => return Err(SyntaxError("malformed number: " + num_buf.to_string()))
      }
      continue
    }
    // Quoted strings
    if c == '"' || c == '\'' {
      let quote = c
      i += 1
      let buf = StringBuilder()
      let mut closed = false
      while i < n {
        let ch = chars[i]
        if ch == '\\' && i + 1 < n {
          let next = chars[i + 1]
          match next {
            'n' => buf.write_char('\n')
            't' => buf.write_char('\t')
            'r' => buf.write_char('\r')
            '\\' => buf.write_char('\\')
            '"' => buf.write_char('"')
            '\'' => buf.write_char('\'')
            _ => buf.write_char(next)
          }
          i += 2
        } else if ch == quote {
          i += 1
          closed = true
          break
        } else {
          buf.write_char(ch)
          i += 1
        }
      }
      if !closed {
        return Err(SyntaxError("unterminated string literal"))
      }
      tokens.push(TokStr(buf.to_string()))
      continue
    }
    // Identifiers & keywords
    if is_alpha(c) {
      let buf = StringBuilder()
      while i < n && (is_alpha(chars[i]) || is_digit(chars[i])) {
        buf.write_char(chars[i])
        i += 1
      }
      let word = buf.to_string()
      let tok = match word {
        "local" => TokLocal
        "function" => TokFunction
        "if" => TokIf
        "then" => TokThen
        "elseif" => TokElseIf
        "else" => TokElse
        "while" => TokWhile
        "repeat" => TokRepeat
        "until" => TokUntil
        "for" => TokFor
        "do" => TokDo
        "end" => TokEnd
        "break" => TokBreak
        "return" => TokReturn
        "true" => TokTrue
        "false" => TokFalse
        "nil" => TokNil
        "and" => TokAnd
        "or" => TokOr
        "not" => TokNot
        _ => TokIdent(word)
      }
      tokens.push(tok)
      continue
    }
    match c {
      '+' => {
        tokens.push(TokPlus)
        i += 1
      }
      '-' => {
        tokens.push(TokMinus)
        i += 1
      }
      '*' => {
        tokens.push(TokStar)
        i += 1
      }
      '^' => {
        tokens.push(TokCaret)
        i += 1
      }
      '#' => {
        tokens.push(TokHash)
        i += 1
      }
      '&' => {
        tokens.push(TokAmp)
        i += 1
      }
      '|' => {
        tokens.push(TokPipe)
        i += 1
      }
      '/' =>
        if i + 1 < n && chars[i + 1] == '/' {
          tokens.push(TokFloorDiv)
          i += 2
        } else {
          tokens.push(TokSlash)
          i += 1
        }
      '%' => {
        tokens.push(TokPercent)
        i += 1
      }
      '.' =>
        if i + 1 < n && chars[i + 1] == '.' {
          tokens.push(TokConcat)
          i += 2
        } else {
          tokens.push(TokDot)
          i += 1
        }
      ':' => {
        tokens.push(TokColon)
        i += 1
      }
      '=' =>
        if i + 1 < n && chars[i + 1] == '=' {
          tokens.push(TokEqEq)
          i += 2
        } else {
          tokens.push(TokEq)
          i += 1
        }
      '~' =>
        if i + 1 < n && chars[i + 1] == '=' {
          tokens.push(TokNotEq)
          i += 2
        } else {
          tokens.push(TokTilde)
          i += 1
        }
      '<' =>
        if i + 1 < n && chars[i + 1] == '=' {
          tokens.push(TokLe)
          i += 2
        } else if i + 1 < n && chars[i + 1] == '<' {
          tokens.push(TokShl)
          i += 2
        } else {
          tokens.push(TokLt)
          i += 1
        }
      '>' =>
        if i + 1 < n && chars[i + 1] == '=' {
          tokens.push(TokGe)
          i += 2
        } else if i + 1 < n && chars[i + 1] == '>' {
          tokens.push(TokShr)
          i += 2
        } else {
          tokens.push(TokGt)
          i += 1
        }
      '(' => {
        tokens.push(TokLParen)
        i += 1
      }
      ')' => {
        tokens.push(TokRParen)
        i += 1
      }
      '{' => {
        tokens.push(TokLBrace)
        i += 1
      }
      '}' => {
        tokens.push(TokRBrace)
        i += 1
      }
      '[' => {
        tokens.push(TokLBracket)
        i += 1
      }
      ']' => {
        tokens.push(TokRBracket)
        i += 1
      }
      ',' => {
        tokens.push(TokComma)
        i += 1
      }
      ';' => {
        tokens.push(TokSemi)
        i += 1
      }
      _ => return Err(SyntaxError("unexpected character: " + c.to_string()))
    }
  }
  tokens.push(TokEof)
  Ok(tokens)
}
