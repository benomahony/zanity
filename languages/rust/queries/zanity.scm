(function_item
  name: (identifier) @function.name)

(function_item
  parameters: (parameters
    [
      (parameter)
      (self_parameter)
    ] @function.parameter))

(function_item
  body: (block
    .
    [
      (call_expression)
      (expression_statement
        (call_expression))
      (expression_statement
        (return_expression
          (call_expression)))
    ]
    .)) @function.passthrough

(call_expression
  function: (_) @call.callee)

(call_expression
  function: (identifier) @call.name)

(call_expression
  function: (scoped_identifier
    name: (identifier) @call.name))

(call_expression
  function: (field_expression
    value: (_) @call.receiver
    field: (field_identifier) @call.name))

(call_expression
  arguments: (arguments
    (_) @call.argument))

(while_expression
  condition: (_) @loop.condition)

(for_expression
  value: (_) @loop.iterable)

((boolean_literal) @literal.true
  (#eq? @literal.true "true"))

; Names, field accesses and paths, for rules that look at the values an expression reads, as
; Go's selector_expression and Java's field_access are: `self.config.nonce`, `Algorithm::RS256`.
[
  (identifier)
  (field_expression)
  (scoped_identifier)
] @expression.path

((macro_invocation
  macro: (identifier) @_assert
  (token_tree) @assertion.condition) @assertion.outer
  (#any-of? @_assert "assert" "debug_assert" "assert_eq" "assert_ne" "debug_assert_eq" "debug_assert_ne"))

((macro_invocation
  macro: (identifier) @_assert
  (token_tree
    ","
    (string_literal) @assertion.message))
  (#any-of? @_assert "assert" "debug_assert" "assert_eq" "assert_ne" "debug_assert_eq" "debug_assert_ne"))

; A check a test makes through a matcher macro (hamcrest2, assert_matches), so a test's checks
; can be counted.
((macro_invocation
  macro: (identifier) @_check) @test.check
  (#any-of? @_check "assert_that" "assert_matches"))

((match_arm
  pattern: (match_pattern
    (tuple_struct_pattern
      type: (identifier) @_err))
  value: (block
    .
    "{"
    .
    "}"
    .)) @catch.swallowed
  (#eq? @_err "Err"))

; The documented standard-library calls return Result, so an Err arm is a failure.
((match_expression
  value: (call_expression function: (scoped_identifier) @_fallible)
  body: (match_block
    (match_arm
      pattern: (match_pattern (tuple_struct_pattern type: (identifier) @_error))
      value: (array_expression) @fallback.value) @finding.ambiguous-failure-value @finding.fallback-masks-failure))
  (#any-of? @_fallible "std::fs::read" "std::fs::read_to_string" "::std::fs::read" "::std::fs::read_to_string")
  (#eq? @_error "Err"))
(array_expression) @fallback.group
[(integer_literal) (float_literal) (boolean_literal) (char_literal) (string_literal)] @fallback.atom

; A function named as an error handler whose body is empty drops every error passed to it.
((function_item
  name: (identifier) @_handler
  body: (block
    .
    "{"
    .
    "}"
    .)) @catch.swallowed
  (#any-word? @_handler "except" "exception" "catch" "rescue" "error" "err"))

(let_declaration
  pattern: "_"
  value: (call_expression)) @catch.swallowed

(_
  (attribute_item
    (attribute
      [
        (identifier) @_test
        (scoped_identifier
          name: (identifier) @_test)
      ]))
  .
  (function_item) @test.outer
  (#eq? @_test "test"))

[
  (loop_expression)
  (while_expression)
  (for_expression)
] @loop.outer

(function_item) @function.outer

; Parameter names, so findings can refer to them.
(parameter
  pattern: (identifier) @parameter.name)

; Engineering error catalogue rules: each `@finding.<rule>` capture is a finding of that rule.

[
  (string_literal)
  (raw_string_literal)
] @literal.string

[
  (integer_literal)
  (float_literal)
  (char_literal)
  (boolean_literal)
] @literal.constant

; Textobjects capture `let` and plain assignments; constants and statics are added here.
[
  (const_item
    name: (identifier) @assignment.lhs
    value: (_) @assignment.rhs)
  (static_item
    name: (identifier) @assignment.lhs
    value: (_) @assignment.rhs)
] @assignment.outer

; CWE-1071: an empty body with not even a comment.
([
  (if_expression
    consequence: (block) @_body)
  (else_clause
    (block) @_body)
  (for_expression
    body: (block) @_body)
  (while_expression
    body: (block) @_body)
] @finding.empty-block
  (#empty? @_body))

; CWE-570, CWE-571: a condition that is a literal. `while true` is unbounded-loop's.
(if_expression
  condition: (boolean_literal)) @finding.constant-condition

((while_expression
  condition: (boolean_literal) @_value) @finding.constant-condition
  (#eq? @_value "false"))

; CWE-1077: exact equality with a floating-point literal other than zero.
((binary_expression
  operator: ["==" "!="]
  right: (float_literal) @_float) @finding.float-equality
  (#not-any-of? @_float "0.0" "0." "0.0f32" "0.0f64" "0f32" "0f64"))

((binary_expression
  left: (float_literal) @_float
  operator: ["==" "!="]) @finding.float-equality
  (#not-any-of? @_float "0.0" "0." "0.0f32" "0.0f64" "0f32" "0f64"))

; CWE-480: a comparison whose result is thrown away.
(expression_statement
  (binary_expression
    operator: ["==" "!=" "<" ">" "<=" ">="]) @finding.discarded-comparison)

; CWE-561: the statement right after one that always leaves the block. Items still take effect.
(block
  (expression_statement
    [
      (return_expression)
      (break_expression)
      (continue_expression)
    ])
  .
  [
    (expression_statement)
    (let_declaration)
  ] @finding.unreachable-code)

; CWE-489: `dbg!` dumps its argument to stderr.
((macro_invocation
  macro: (identifier) @_macro) @finding.debug-leftover
  (#eq? @_macro "dbg"))

; Explicit wildcard assignment suppresses rustc's must-use warning. These qualified
; standard-library calls return io::Result, unlike an arbitrary wildcard assignment.
((let_declaration
  "_"
  value: (call_expression function: (scoped_identifier) @_call)) @finding.discarded-error @error-flow.discard-proof
  (#any-of? @_call "std::fs::read" "std::fs::read_to_string" "std::fs::write" "std::fs::File::open"
    "std::fs::File::create" "std::fs::metadata"))

; A wildcard map_err closure on these Result-producing std calls drops the failure.
((call_expression
  function: (field_expression
    value: (call_expression function: (scoped_identifier) @_fallible)
    field: (field_identifier) @_map)
  arguments: (arguments
    . (closure_expression parameters: (closure_parameters "_") body: (scoped_identifier)) .)) @finding.lost-error-cause @error-flow.cause-proof
  (#eq? @_map "map_err")
  (#any-of? @_fallible "std::fs::read" "std::fs::read_to_string" "std::fs::write"
    "std::fs::File::open" "std::fs::File::create" "std::fs::metadata"))

; Axum converts a tuple prefixed by StatusCode into an HTTP response. The
; annotation and qualified Err arm resolve both this contract and failure.
((function_item
  return_type: (abstract_type trait: (scoped_type_identifier) @_response)
  body: (block
    . (expression_statement (match_expression
      value: (call_expression function: (scoped_identifier) @_fallible)
      body: (match_block (match_arm
        pattern: (match_pattern (tuple_struct_pattern type: (scoped_identifier) @_err))
        value: (tuple_expression . (scoped_identifier) @_success @error-flow.http-status))
          @finding.error-as-success @error-flow.http-proof)))
    .))
  (#eq? @_response "::axum::response::IntoResponse")
  (#eq? @_err "::std::result::Result::Err")
  (#any-of? @_fallible "::std::fs::read" "::std::fs::read_to_string")
  (#any-of? @_success "::axum::http::StatusCode::OK" "::axum::http::StatusCode::CREATED"
    "::axum::http::StatusCode::ACCEPTED" "::axum::http::StatusCode::NO_CONTENT"
    "::axum::http::StatusCode::PARTIAL_CONTENT"))

; The message of a panic and its relatives, for the error-message rules.
((macro_invocation
  macro: (identifier) @_macro
  (token_tree
    .
    (string_literal) @error.message))
  (#any-of? @_macro "panic" "unreachable" "todo" "unimplemented" "bail" "anyhow"))

; CWE-1164: a bare name, field access or number as a statement.
(expression_statement
  [(identifier) (field_expression) (integer_literal) (float_literal)] @finding.no-effect-statement)

; CWE-295: reqwest and native-tls builders with certificate checks turned off.
((call_expression
  function: (field_expression
    field: (field_identifier) @_method)
  arguments: (arguments
    (boolean_literal) @_value)) @finding.tls-verification-disabled
  (#any-of? @_method "danger_accept_invalid_certs" "danger_accept_invalid_hostnames")
  (#eq? @_value "true"))

; Shapes the engine measures: subtractions (wall-clock durations), nesting and decisions.
(binary_expression
  operator: "-") @arith.difference

[
  (if_expression)
  (for_expression)
  (while_expression)
  (loop_expression)
  (match_expression)
] @control.outer

(else_clause
  (if_expression) @control.chain)

[
  (if_expression)
  (for_expression)
  (while_expression)
  (match_arm)
] @decision.point

(binary_expression
  operator: ["&&" "||"]) @decision.point

; A local declared as a statement of a block, and the blocks it could move into.
(block
  (let_declaration
    pattern: (identifier) @declaration.name) @declaration.outer)

(block) @declaration.block

; Code that runs later, so a local moved into it would be made at a different time.
[
  (closure_expression)
  (async_block)
] @declaration.barrier

; An initializer that can leave the block, so moving it would skip or change what comes after.
[
  (return_expression)
  (break_expression)
  (continue_expression)
  (try_expression)
] @declaration.exit

; An initializer that does something besides compute a value, so --fix won't move it.
[
  (call_expression)
  (macro_invocation)
  (await_expression)
  (assignment_expression)
  (compound_assignment_expr)
  (unsafe_block)
] @declaration.effect

; A test turned off with #[ignore], which `cargo test` skips unless asked.
((attribute_item
  (attribute
    (identifier) @_ignore)) @finding.skipped-test
  (#eq? @_ignore "ignore"))

; A test that expects any panic at all, so it passes when the code panics for the wrong reason:
; #[should_panic] without `expected = "..."`.
((attribute_item
  (attribute
    (identifier) @_panic
    .)) @finding.broad-expected-error
  (#eq? @_panic "should_panic"))

; A member access, so chains of them can be measured.
(field_expression) @chain.link

; Expressions whose copies within a function are duplication: calls, member accesses, indexing
; and arithmetic.
[
  (call_expression)
  (field_expression)
  (index_expression)
  (binary_expression)
] @expression.repeatable

; What an assignment or increment writes to, so an expression that reads it is known to change.
[
  (assignment_expression
    left: (_) @write.target)
  (compound_assignment_expr
    left: (_) @write.target)
]

; A call made for its effect, its value discarded: copies of it each do something.
[
  (expression_statement
    (call_expression) @call.discarded)
  (expression_statement
    (try_expression
      (call_expression) @call.discarded))
  (expression_statement
    (await_expression
      (call_expression) @call.discarded))
]

; A returned value: each early return computes it once, on its own way out.
(return_expression
  (_) @expression.returned)

; `pub`, so code outside the module can use it.
(_
  (visibility_modifier)) @visibility.public

; Names the code refers to, for dead-symbol: every name other than where it is defined.
[
  (identifier)
  (field_identifier)
  (type_identifier)
] @reference.name

; The type an impl block belongs to, which naming there doesn't keep alive, and the trait it
; implements, which only that type, if reachable, keeps alive.
(impl_item
  type: [
    (type_identifier) @reference.self
    (generic_type
      type: (type_identifier) @reference.self)
  ])

(impl_item
  trait: [
    (type_identifier) @reference.held
    (generic_type
      type: (type_identifier) @reference.held)
    (scoped_type_identifier
      name: (type_identifier) @reference.held)
  ])

; Traits, and what types implement them, for single-impl-abstraction.
(trait_item
  name: (type_identifier) @abstraction.name)

(impl_item
  trait: [
    (type_identifier) @implementation.base
    (generic_type
      type: (type_identifier) @implementation.base)
    (scoped_type_identifier
      name: (type_identifier) @implementation.base)
  ])

; Statements that leave the block they are in, so code holding one can't move into a function.
[
  (return_expression)
  (break_expression)
  (continue_expression)
] @flow.exit

; A method of a trait's implementation is called through the trait.
(impl_item
  trait: (_)
  body: (declaration_list
    (function_item) @visibility.public))

; CWE-369: a literal zero divisor.
((binary_expression
  operator: ["/" "%"]
  right: [(integer_literal) (float_literal)] @_zero_divisor) @finding.divide-by-zero
  (#any-of? @_zero_divisor "0" "00" "0.0" "0." "0x0" "0o0" "0b0"))

; EXT-VERIFY-004: an attribute that turns a compiler or lint check off, directly or under cfg_attr.
([
  (attribute_item
    (attribute
      (identifier) @_lint_off))
  (inner_attribute_item
    (attribute
      (identifier) @_lint_off))
] @finding.relaxed-check
  (#any-of? @_lint_off "allow" "expect"))

([
  (attribute_item
    (attribute
      (identifier) @_lint_when
      arguments: (token_tree
        (identifier) @_lint_off)))
  (inner_attribute_item
    (attribute
      (identifier) @_lint_when
      arguments: (token_tree
        (identifier) @_lint_off)))
] @finding.relaxed-check
  (#eq? @_lint_when "cfg_attr")
  (#any-of? @_lint_off "allow" "expect"))

; Values checked by common test frameworks, for deterministic test-quality checks.

((macro_invocation
  macro: (identifier) @_assert
  (token_tree) @test.value) @test.constant
  (#any-of? @_assert "assert" "debug_assert" "assert_eq" "assert_ne" "debug_assert_eq" "debug_assert_ne"))

; Attributes are siblings of their declaration and belong in its inference source.
(attribute_item) @unit.prefix

; A file's top-level `use` declarations, for cyclic-import, each marked @import.statement: the
; module path each names and what it takes from it, written as it is, such as `Order`, `*` or
; `ledger::Line` in a list. `mod billing;` only declares a child module, so it makes no edge;
; `use` inside a function or an inline `mod tests` is not at the top level.
(source_file
  (use_declaration
    argument: (scoped_identifier
      name: (identifier) @import.name) @import.module) @import.statement)

(source_file
  (use_declaration
    argument: (use_as_clause
      path: (scoped_identifier
        name: (identifier) @import.name) @import.module)) @import.statement)

(source_file
  (use_declaration
    argument: (scoped_use_list
      path: (_) @import.module
      list: (use_list
        (_) @import.name))) @import.statement)

(source_file
  (use_declaration
    argument: (use_wildcard
      (_) @import.module
      "*" @import.name)) @import.statement)

; Data layout: a collection whose elements each sit behind their own pointer, so walking it follows
; a pointer per element; a boxed trait object is left alone, since it can't be stored inline.
(generic_type
  (type_identifier) @_collection
  (type_arguments
    (generic_type
      (type_identifier) @_box
      (type_arguments
        .
        (_) @_boxed)))
  (#any-of? @_collection "Vec" "VecDeque" "LinkedList" "HashMap" "BTreeMap" "HashSet" "BTreeSet")
  (#any-of? @_box "Box" "Rc" "Arc")
  (#not-kind-eq? @_boxed "dynamic_type")) @finding.pointer-collection

; Data layout: a struct whose fields sit in the order they are written, each stored member, the
; type that sizes it, members that take no room in it, and ones whose size can't be read.
((attribute_item
  (attribute
    (identifier) @_repr
    arguments: (token_tree
      (identifier) @_c)))
  .
  (struct_item) @layout.struct
  (#eq? @_repr "repr")
  (#eq? @_c "C"))

(field_declaration
  type: (_) @layout.field) @layout.member

; A function actix-web calls for a route, as #[get("/orders")] registers it, alone or beside one
; other attribute.
(_
  (attribute_item
    (attribute
      (identifier) @_route))
  .
  (function_item) @route.handler
  (#any-of? @_route "get" "post" "put" "patch" "delete" "route"))

(_
  (attribute_item
    (attribute
      (identifier) @_route))
  .
  (attribute_item)
  .
  (function_item) @route.handler
  (#any-of? @_route "get" "post" "put" "patch" "delete" "route"))

; A function the tracing crate's #[instrument] wraps in a span, and a span its macros start.
(_
  (attribute_item
    (attribute
      (identifier) @_span))
  .
  (function_item) @span.start
  (#eq? @_span "instrument"))

(_
  (attribute_item
    (attribute
      (identifier) @_span))
  .
  (attribute_item)
  .
  (function_item) @span.start
  (#eq? @_span "instrument"))

((macro_invocation
  macro: [
    (identifier) @_span
    (scoped_identifier
      name: (identifier) @_span)
  ]) @span.start
  (#any-of? @_span "span" "info_span" "debug_span" "trace_span" "warn_span" "error_span"))

; A function passed to a call, which runs it: a request handler when the call registers a route.
(call_expression
  arguments: (arguments
    (closure_expression) @call.handler))

; Text format! builds at runtime.
((macro_invocation
  macro: (identifier) @_format) @string.built
  (#eq? @_format "format"))
