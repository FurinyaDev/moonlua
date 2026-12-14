///| MoonLua public convenience API.
///|
///| Embeddable, sandboxed, deterministic Lua 5.3 runtime in pure MoonBit.

///| Evaluate a standalone Lua 5.3 script with a deterministic step budget.
pub fn eval_lua(
  src : String,
  max_steps? : Int = 50000,
  max_call_depth? : Int = 128,
) -> Result[ExecResult, LuaError] {
  let vm = Vm::new(max_steps~, max_call_depth~)
  vm.eval(src)
}
