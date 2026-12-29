; Types
(struct_declaration) @class.outer

(union_declaration) @class.outer

(enum_declaration) @class.outer

; Procedures: a declaration with a body, or one written as a value.
(procedure_declaration
  procedure: (procedure
    body: (block))) @function.outer

(procedure_declaration
  procedure: (procedure
    body: (block
      .
      "{"
      .
      (_) @function.inner)))

(call_expression
  argument: (procedure
    body: (block)) @function.outer)

(selector_call_expression
  argument: (procedure
    body: (block)) @function.outer)

(assignment_statement
  right: (procedure
    body: (block)) @function.outer)

(struct_field
  value: (procedure
    body: (block)) @function.outer)

; Loops
(for_statement) @loop.outer

(for_statement
  consequence: (block) @loop.inner)

; Blocks
(block) @block.outer

; Conditionals
(if_statement) @conditional.outer

(when_statement) @conditional.outer

(switch_statement) @conditional.outer

(if_statement
  condition: (_) @conditional.inner)

; Statements
(block
  [
    (assignment_statement)
    (update_statement)
    (var_declaration)
    (const_declaration)
    (call_expression)
    (selector_call_expression)
    (or_return_expression)
    (if_statement)
    (when_statement)
    (for_statement)
    (switch_statement)
    (label_statement)
    (defer_statement)
    (return_statement)
    (break_statement)
    (continue_statement)
    (block)
  ] @statement.outer)

(switch_case
  [
    (assignment_statement)
    (update_statement)
    (var_declaration)
    (or_return_expression)
    (if_statement)
    (for_statement)
    (switch_statement)
    (defer_statement)
    (return_statement)
    (break_statement)
    (continue_statement)
  ] @statement.outer)

; Calls
[
  (call_expression)
  (selector_call_expression)
] @call.outer

; Parameters
[
  (parameter)
  (default_parameter)
] @parameter.outer

; Comments
[
  (comment)
  (block_comment)
] @comment.outer
