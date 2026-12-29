; Definitions
(fn_item
  name: (identifier) @local.definition.function
  .
  [
    (type_parameters)
    (parameters)
  ])

(struct_item
  name: (identifier) @local.definition.type
  .
  [
    (type_parameters)
    "{"
  ])

(enum_item
  name: (identifier) @local.definition.type
  .
  [
    (type_parameters)
    "{"
  ])

(parameter
  name: (identifier) @local.definition.parameter)

(closure_parameter
  name: (identifier) @local.definition.parameter)

(block_params
  name: (identifier) @local.definition.parameter)

(let_statement
  pattern: (path
    .
    (path_segment
      name: (identifier) @local.definition.var)
    .))

; A pattern that takes a value apart: `let (a, b) = pair` and `let Point { x, y } = p`.
(let_statement
  pattern: (tuple_expr
    (path
      .
      (path_segment
        name: (identifier) @local.definition.var)
      .)))

(let_statement
  pattern: (construct_expr
    (field_initializer
      name: (identifier) @local.definition.var
      !value)))

(let_statement
  pattern: (construct_expr
    (field_initializer
      value: (path
        .
        (path_segment
          name: (identifier) @local.definition.var)
        .))))

; `.Some(v)` binds v where it is a pattern.
(let_statement
  pattern: (call_expr
    (argument
      value: (path
        .
        (path_segment
          name: (identifier) @local.definition.var)
        .))))

(match_arm
  pattern: (call_expr
    (argument
      value: (path
        .
        (path_segment
          name: (identifier) @local.definition.var)
        .))))

(match_arm
  pattern: (path
    .
    (path_segment
      name: (identifier) @local.definition.var)
    .))

(match_arm
  pattern: (construct_expr
    (field_initializer
      name: (identifier) @local.definition.var
      !value)))

(catch_arm
  pattern: (path
    .
    (path_segment
      name: (identifier) @local.definition.var)
    .))

(binary_expr
  "is"
  right: (call_expr
    (argument
      value: (path
        .
        (path_segment
          name: (identifier) @local.definition.var)
        .))))

(for_expr
  pattern: (path
    .
    (path_segment
      name: (identifier) @local.definition.var)
    .))

(for_expr
  pattern: (tuple_expr
    (path
      .
      (path_segment
        name: (identifier) @local.definition.var)
      .)))

(comprehension
  pattern: (path
    .
    (path_segment
      name: (identifier) @local.definition.var)
    .))

(loop_state
  name: (identifier) @local.definition.var)

(const_item
  name: (identifier) @local.definition.constant
  .
  ":")

(field
  name: (identifier) @local.definition.field)

(variant
  name: (identifier) @local.definition.field)

; References
(identifier) @local.reference

; Scopes
[
  (source_file)
  (fn_item)
  (test_item)
  (block)
  (closure)
  (for_expr)
  (loop_expr)
  (match_arm)
  (catch_arm)
  (comprehension)
] @local.scope
