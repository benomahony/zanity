; Types
(struct_item) @class.outer

(enum_item) @class.outer

; Functions: one with a body in braces or after `=`. A trait or service only names the others.
(fn_item
  body: (_)) @function.outer

(fn_item
  body: (block
    .
    "{"
    .
    (_) @function.inner))

; Loops
[
  (for_expr)
  (while_expr)
  (loop_expr)
] @loop.outer

(for_expr
  body: (block) @loop.inner)

(while_expr
  body: (block) @loop.inner)

(loop_expr
  body: (block) @loop.inner)

; Blocks
(block) @block.outer

; Conditionals
[
  (if_expr)
  (match_expr)
] @conditional.outer

(if_expr
  condition: (_) @conditional.inner)

; Statements
(statement) @statement.outer

; A body after `=` is one statement.
(fn_item
  "="
  body: (_) @statement.outer @function.inner)

; Calls. A call with a trailing block, `f(x) { y => ... }`, is the call inside it.
[
  (call_expr)
  (generic_call_expr)
] @call.outer

(call_block_expr
  function: [
    (member_expr)
    (applied_member_expr)
    (path)
  ]) @call.outer

; Parameters
(parameter) @parameter.outer

; Comments
[
  (line_comment)
  (doc_comment)
] @comment.outer
