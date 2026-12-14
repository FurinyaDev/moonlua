///| Abstract Syntax Tree definitions for MoonLua (Lua 5.3).

priv enum TableField {
  Positional(Expr)
  Named(String, Expr)
  Indexed(Expr, Expr)
}

priv enum Expr {
  Lit(LuaValue)
  Var(String)
  TableLit(Array[TableField])
  FuncExpr(Array[String], Array[Stmt])
  Index(Expr, Expr)
  Unary(String, Expr)
  Binary(String, Expr, Expr)
  Call(Expr, Array[Expr])
  MethodCall(Expr, String, Array[Expr])
}

priv enum LValue {
  LVar(String)
  LIndex(Expr, Expr)
}

priv enum Stmt {
  LocalAssign(Array[String], Array[Expr])
  LocalFunc(String, Array[String], Array[Stmt])
  Assign(Array[LValue], Array[Expr])
  ExprStmt(Expr)
  IfStmt(Expr, Array[Stmt], Array[(Expr, Array[Stmt])], Array[Stmt])
  WhileStmt(Expr, Array[Stmt])
  RepeatStmt(Array[Stmt], Expr)
  NumForStmt(String, Expr, Expr, Expr?, Array[Stmt])
  BreakStmt
  ReturnStmt(Expr?)
}
