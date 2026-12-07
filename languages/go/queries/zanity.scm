(function_declaration
  name: (identifier) @function.name)

(method_declaration
  name: (field_identifier) @function.name)

(function_declaration
  parameters: (parameter_list
    [
      (parameter_declaration
        name: (identifier) @function.parameter)
      (variadic_parameter_declaration
        name: (identifier) @function.parameter)
    ]))

; Keep the incoming request's cancellation and deadline when forwarding its method and body.
; https://pkg.go.dev/net/http#NewRequestWithContext
((import_spec
  !name
  path: (interpreted_string_literal
    (interpreted_string_literal_content) @_forward_import)) @forward.http-module
  (#eq? @_forward_import "net/http"))

((import_spec
  !name
  path: (interpreted_string_literal
    (interpreted_string_literal_content) @_forward_import)) @forward.context-module
  (#eq? @_forward_import "context"))

((function_declaration
  parameters: (parameter_list
    (parameter_declaration
      name: (identifier) @_incoming
      type: (pointer_type
        (qualified_type
          package: (package_identifier) @_incoming_package
          name: (type_identifier) @_incoming_type))))
  body: (block
    (statement_list .
      (return_statement
        (expression_list .
          (call_expression
            function: (selector_expression
              operand: (identifier) @forward.http-qualifier
              field: (field_identifier) @_new_request)
            arguments: (argument_list .
              (call_expression
                function: (selector_expression
                  operand: (identifier) @forward.context-qualifier
                  field: (field_identifier) @_fresh_context)
                arguments: (argument_list) @_empty_context) .
              (selector_expression
                operand: (identifier) @_method_receiver
                field: (field_identifier) @_method) .
              [(identifier) (interpreted_string_literal) (raw_string_literal)] .
              (selector_expression
                operand: (identifier) @_body_receiver
                field: (field_identifier) @_body) .)) @finding.lost-request-context .)) .)))
  (#eq? @forward.http-qualifier "http")
  (#eq? @forward.context-qualifier "context")
  (#eq? @_incoming_package "http")
  (#eq? @_incoming_type "Request")
  (#eq? @_incoming @_method_receiver)
  (#eq? @_incoming @_body_receiver)
  (#eq? @_new_request "NewRequestWithContext")
  (#any-of? @_fresh_context "Background" "TODO")
  (#empty? @_empty_context)
  (#eq? @_method "Method")
  (#eq? @_body "Body"))

(method_declaration
  parameters: (parameter_list
    [
      (parameter_declaration
        name: (identifier) @function.parameter)
      (variadic_parameter_declaration
        name: (identifier) @function.parameter)
    ]))

([
  (function_declaration
    body: (block
      (statement_list
        .
        [
          (expression_statement
            (call_expression))
          (return_statement
            (expression_list
              .
              (call_expression)
              .))
        ]
        .)))
  (method_declaration
    body: (block
      (statement_list
        .
        [
          (expression_statement
            (call_expression))
          (return_statement
            (expression_list
              .
              (call_expression)
              .))
        ]
        .)))
] @function.passthrough)

(call_expression
  function: (_) @call.callee)

(call_expression
  function: (identifier) @call.name)

(call_expression
  function: (selector_expression
    operand: (_) @call.receiver
    field: (field_identifier) @call.name))

(call_expression
  arguments: (argument_list
    (_) @call.argument))

; A function passed to a call, which runs it: a request handler when the call registers a route.
(call_expression
  arguments: (argument_list
    (func_literal) @call.handler))

(for_statement
  (range_clause) @loop.iterable)

(for_statement
  (for_clause
    condition: (_) @loop.condition))

(for_statement
  [
    (binary_expression)
    (unary_expression)
    (identifier)
    (call_expression)
    (selector_expression)
    (parenthesized_expression)
    (true)
    (false)
  ] @loop.condition)

(true) @literal.true

((if_statement
  condition: (_) @assertion.condition
  consequence: (block
    (statement_list
      .
      (expression_statement
        (call_expression
          function: (identifier) @_panic
          arguments: (argument_list
            .
            (_) @assertion.message)))
      .))) @assertion.outer
  (#eq? @_panic "panic"))

((if_statement
  condition: (binary_expression
    left: (identifier) @_err
    operator: "!="
    right: (nil))
  consequence: (block
    .
    "{"
    .
    "}"
    .)) @catch.swallowed
  (#eq? @_err "err"))

; Check a function parameter declared as error, not an arbitrary nil test.
((function_declaration
  parameters: (parameter_list
    (parameter_declaration name: (identifier) @_failure type: (type_identifier) @_error_type))
  body: (block
    (statement_list
      (if_statement
        condition: (binary_expression left: (identifier) @_test operator: "!=" right: (nil))
        consequence: (block
          (statement_list
            (return_statement
              [
                (expression_list
                  . (composite_literal
                      type: [(array_type) (slice_type) (map_type)]
                      body: (literal_value) @fallback.value) .)
                (expression_list
                  . (composite_literal
                      type: [(array_type) (slice_type) (map_type)]
                      body: (literal_value) @fallback.value)
                  . (nil) .)
              ]) @finding.ambiguous-failure-value @finding.fallback-masks-failure))))))
  (#eq? @_error_type "error")
  (#eq? @_failure @_test))
[(literal_value) (literal_element) (keyed_element)] @fallback.group
[(int_literal) (float_literal) (imaginary_literal) (rune_literal) (interpreted_string_literal)
 (raw_string_literal) (true) (false) (nil)] @fallback.atom

; A function named as an error handler whose body is empty drops every error passed to it.
([
  (function_declaration
    name: (identifier) @_handler
    body: (block
    .
    "{"
    .
    "}"
    .))
  (method_declaration
    name: (field_identifier) @_handler
    body: (block
    .
    "{"
    .
    "}"
    .))
] @catch.swallowed
  (#any-word? @_handler "except" "exception" "catch" "rescue" "error" "err"))

(for_statement) @loop.outer

[
  (function_declaration)
  (method_declaration)
  (func_literal)
] @function.outer

; Parameter names, so findings can refer to them.
(parameter_declaration
  name: (identifier) @parameter.name)

(variadic_parameter_declaration
  name: (identifier) @parameter.name)

; Engineering error catalogue rules: each `@finding.<rule>` capture is a finding of that rule.

(interpreted_string_literal) @literal.string

(raw_string_literal) @literal.string

[
  (int_literal)
  (float_literal)
  (imaginary_literal)
  (rune_literal)
  (true)
  (false)
  (nil)
] @literal.constant

; CWE-1071: an empty body with not even a comment.
([
  (if_statement
    consequence: (block) @_body)
  (for_statement
    body: (block) @_body)
] @finding.empty-block
  (#empty? @_body))

; An empty `else` is reported at the `else`, not at the `if` whose body may be fine.
((if_statement
  "else" @finding.empty-block
  alternative: (block) @_body)
  (#empty? @_body))

; CWE-570, CWE-571: a condition that is a literal.
(if_statement
  condition: [(true) (false)]) @finding.constant-condition

; CWE-1077: exact equality with a floating-point literal other than zero.
((binary_expression
  operator: ["==" "!="]
  right: (float_literal) @_float) @finding.float-equality
  (#not-any-of? @_float "0.0" "0." ".0"))

((binary_expression
  left: (float_literal) @_float
  operator: ["==" "!="]) @finding.float-equality
  (#not-any-of? @_float "0.0" "0." ".0"))

; CWE-561: the statement right after one that always leaves the block.
; Labeled statements can be reached by goto, so they are not listed.
; One pattern per way of leaving, and a kind check on the next statement: an alternation on
; each side made the query engine track one state per kind through every nested block.
(statement_list
  (return_statement)
  .
  (_) @finding.unreachable-code
  (#kind-eq? @finding.unreachable-code "expression_statement" "assignment_statement" "short_var_declaration" "inc_statement" "dec_statement" "send_statement" "var_declaration" "const_declaration" "if_statement" "for_statement" "expression_switch_statement" "type_switch_statement" "select_statement" "go_statement" "defer_statement" "return_statement" "break_statement" "continue_statement" "block"))

(statement_list
  (break_statement)
  .
  (_) @finding.unreachable-code
  (#kind-eq? @finding.unreachable-code "expression_statement" "assignment_statement" "short_var_declaration" "inc_statement" "dec_statement" "send_statement" "var_declaration" "const_declaration" "if_statement" "for_statement" "expression_switch_statement" "type_switch_statement" "select_statement" "go_statement" "defer_statement" "return_statement" "break_statement" "continue_statement" "block"))

(statement_list
  (continue_statement)
  .
  (_) @finding.unreachable-code
  (#kind-eq? @finding.unreachable-code "expression_statement" "assignment_statement" "short_var_declaration" "inc_statement" "dec_statement" "send_statement" "var_declaration" "const_declaration" "if_statement" "for_statement" "expression_switch_statement" "type_switch_statement" "select_statement" "go_statement" "defer_statement" "return_statement" "break_statement" "continue_statement" "block"))

(statement_list
  (goto_statement)
  .
  (_) @finding.unreachable-code
  (#kind-eq? @finding.unreachable-code "expression_statement" "assignment_statement" "short_var_declaration" "inc_statement" "dec_statement" "send_statement" "var_declaration" "const_declaration" "if_statement" "for_statement" "expression_switch_statement" "type_switch_statement" "select_statement" "go_statement" "defer_statement" "return_statement" "break_statement" "continue_statement" "block"))

; CWE-478: a switch without a default case.
[
  (expression_switch_statement)
  (type_switch_statement)
] @finding.missing-default

(default_case) @unless.missing-default

; CWE-295: a TLS config with certificate checks turned off.
((keyed_element
  key: (literal_element
    (identifier) @_key)
  value: (literal_element
    (true))) @finding.tls-verification-disabled
  (#eq? @_key "InsecureSkipVerify"))

; Shapes the engine measures or cross-checks: strings built at runtime (SQL), nesting and decisions.
(binary_expression
  operator: "-") @arith.difference

(binary_expression
  operator: "+") @string.built

((call_expression
  function: (selector_expression
    field: (field_identifier) @_function)) @string.built
  (#eq? @_function "Sprintf"))

[
  (if_statement)
  (for_statement)
  (expression_switch_statement)
  (type_switch_statement)
  (select_statement)
] @control.outer

(if_statement
  alternative: (if_statement) @control.chain)

[
  (if_statement)
  (for_statement)
  (expression_case)
  (type_case)
  (communication_case)
] @decision.point

(binary_expression
  operator: ["&&" "||"]) @decision.point

; Names and field accesses, for rules that look at the values an expression reads.
[
  (identifier)
  (selector_expression)
] @expression.path

; A local declared as a statement of a block, and the blocks it could move into. `_` discards
; a value; it declares nothing.
(block
  (statement_list
    (short_var_declaration
      left: (expression_list
        (identifier) @declaration.name
        (#not-eq? @declaration.name "_"))) @declaration.outer))

(block
  (statement_list
    (var_declaration
      (var_spec
        name: (identifier) @declaration.name
        (#not-eq? @declaration.name "_"))) @declaration.outer))

(block) @declaration.block

; An initializer that does something besides compute a value, so --fix won't move it.
[
  (call_expression)
  (unary_expression
    operator: "<-")
  (func_literal)
] @declaration.effect

; A check a test makes, through testing.T or testify, so a test's checks can be counted.
((call_expression
  function: (selector_expression
    field: (field_identifier) @_check)) @test.check
  (#any-of? @_check "Error" "Errorf" "Fatal" "Fatalf" "Fail" "FailNow"))

((call_expression
  function: (selector_expression
    operand: (identifier) @_package)) @test.check
  (#any-of? @_package "assert" "require"))

; A check through Gomega, `Expect(x).To(Equal(y))` or `g.Expect(x).To(...)`: the matcher call
; counts, so an `Expect` with no matcher checks nothing.
((call_expression
  function: (selector_expression
    operand: (call_expression
      function: [
        (identifier) @_expect
        (selector_expression
          field: (field_identifier) @_expect)
      ])
    field: (field_identifier) @_check)) @test.check
  (#any-of? @_expect "Expect" "Ω" "Eventually" "Consistently")
  (#any-of? @_check "To" "ToNot" "NotTo" "Should" "ShouldNot"))

; A test turned off with no condition: a skip as the test body's own statement. A skip under an
; `if` says when the test can't run, so it is left alone.
((function_declaration
  body: (block
    (statement_list
      (expression_statement
        (call_expression
          function: (selector_expression
            field: (field_identifier) @_skip)) @finding.skipped-test))))
  (#any-of? @_skip "Skip" "SkipNow" "Skipf"))

; A member access, so chains of them can be measured.
(selector_expression) @chain.link

; Expressions whose copies within a function are duplication: calls, member accesses, indexing
; and arithmetic.
[
  (call_expression)
  (selector_expression)
  (index_expression)
  (binary_expression)
] @expression.repeatable

; What an assignment or increment writes to, so an expression that reads it is known to change.
[
  (assignment_statement
    left: (expression_list
      (_) @write.target))
  (inc_statement
    (_) @write.target)
  (dec_statement
    (_) @write.target)
]

; A call made for its effect, its value discarded: copies of it each do something.
(expression_statement
  (call_expression) @call.discarded)

; A sole tuple-returning call assigned to slots, one of which is explicitly discarded.
([
  (short_var_declaration
    left: (expression_list (identifier) @_discarded) @error-flow.targets
    right: (expression_list
      . (call_expression function: (_) @error-flow.callee) .))
  (assignment_statement
    left: (expression_list (identifier) @_discarded) @error-flow.targets
    operator: "="
    right: (expression_list
      . (call_expression function: (_) @error-flow.callee) .))
] @error-flow.assignment @error-flow.discard-proof
  (#eq? @_discarded "_"))

; Only the standard package's resolved import qualifies for a library contract.
(import_spec
  name: _? @error-flow.import-name
  path: (_) @error-flow.import-path) @error-flow.import
(selector_expression
  operand: (identifier) @error-flow.receiver
  field: (field_identifier) @error-flow.member)

(function_declaration
  name: (identifier) @error-flow.declaration
  result: (_) @error-flow.result)
(function_declaration
  result: (parameter_list
    (parameter_declaration type: (_) @error-flow.slot-type)) @error-flow.result-list)
(function_declaration
  result: (parameter_list
    (parameter_declaration name: (identifier) @error-flow.slot-name)))

((type_identifier) @error-flow.builtin-error
  (#eq? @error-flow.builtin-error "error"))
[
  (type_spec name: (type_identifier) @error-flow.type-name)
  (type_alias name: (type_identifier) @error-flow.type-name)
  (type_parameter_declaration name: (identifier) @error-flow.type-name)
]

; A declaration is not visible until its own initializer has finished.
[
  (short_var_declaration)
  (var_spec)
  (const_spec)
  (range_clause)
] @error-flow.binding-statement

; Only a resolved net/http.Error is an error-response API. Keep the status's exact
; literal or qualified constant rather than guessing from names on arbitrary calls.
((call_expression
  function: (selector_expression field: (field_identifier) @_error_reply) @error-flow.http-selector
  arguments: (argument_list
    . (_)
    . (_)
    . [(int_literal) (selector_expression)] @error-flow.http-status
    .)) @error-flow.http-call
  (#eq? @_error_reply "Error"))

; A direct nil check on a typed error parameter. If its branch returns a new
; errors.New value, that constructor cannot retain the original error.
((function_declaration
  parameters: (parameter_list
    (parameter_declaration name: (identifier) @_original type: (type_identifier) @_type))
  body: (block
    (statement_list
      (if_statement
        condition: (binary_expression
          left: (identifier) @_tested operator: "!=" right: (nil))
        consequence: (block
          (statement_list
            (return_statement
              (expression_list
                . (call_expression function: (selector_expression field: (field_identifier) @_new) @error-flow.go-cause-constructor)
                .)) @error-flow.go-cause-loss @error-flow.cause-proof))))))
  (#eq? @_type "error")
  (#eq? @_original @_tested)
  (#eq? @_new "New"))

; A returned value: each early return computes it once, on its own way out.
(return_statement
  (expression_list
    (_) @expression.returned))

; A call whose results are unpacked into two names, as a span start's context and span are; not
; a value and its error, as in `srv, err := pool.Start(ctx, cfg)`.
((short_var_declaration
  left: (expression_list . (_) . (_) @_second .)
  right: (expression_list . (call_expression) @call.paired .))
  (#not-any-suffix? @_second "err" "Err"))

((assignment_statement
  left: (expression_list . (_) . (_) @_second .)
  right: (expression_list . (call_expression) @call.paired .))
  (#not-any-suffix? @_second "err" "Err"))

; The same with its first result thrown away, as in `_, span := tracer.Start(ctx, name)`.
((short_var_declaration
  left: (expression_list . (identifier) @_first . (_) .)
  right: (expression_list . (call_expression) @call.context_discarded .))
  (#eq? @_first "_"))

((assignment_statement
  left: (expression_list . (identifier) @_first . (_) .)
  right: (expression_list . (call_expression) @call.context_discarded .))
  (#eq? @_first "_"))

; A call whose result something else ends, such as a span: the caller it is returned to, or the
; struct it is stored on.
[
  (return_statement
    (expression_list
      (call_expression) @call.handed_off))
  (assignment_statement
    left: (expression_list
      (selector_expression))
    right: (expression_list
      (call_expression) @call.handed_off))
]

; The name a call's last result is bound to, such as the span in `ctx, span := tracer.Start(ctx, name)`.
[
  (short_var_declaration
    left: (expression_list
      (identifier) @binding.name .)
    right: (expression_list . (call_expression) @binding.value .))
  (assignment_statement
    left: (expression_list
      (identifier) @binding.name .)
    right: (expression_list . (call_expression) @binding.value .))
]

; A name stored on a struct, which then owns what it holds.
(assignment_statement
  left: (expression_list
    (selector_expression))
  right: (expression_list
    (identifier) @binding.handed_off))

; Names the code refers to, for dead-symbol: every name other than where it is defined.
[
  (identifier)
  (field_identifier)
  (type_identifier)
] @reference.name

; Statements that leave the block they are in, so code holding one can't move into a function.
[
  (return_statement)
  (break_statement)
  (continue_statement)
  (goto_statement)
] @flow.exit

; CWE-369: a literal zero divisor.
((binary_expression
  operator: ["/" "%"]
  right: [(int_literal) (float_literal)] @_zero_divisor) @finding.divide-by-zero
  (#any-of? @_zero_divisor "0" "00" "0.0" "0." ".0" "0x0" "0o0" "0b0"))

; CWE-1056: a parameter that takes any number of arguments.
(variadic_parameter_declaration) @finding.variadic-parameter

; CWE-1075: a goto.
(goto_statement) @finding.goto-statement

; Values checked by common test frameworks, for deterministic test-quality checks.

((call_expression
  function: (selector_expression operand: (identifier) @_assert field: (field_identifier) @_check)
  arguments: (argument_list . (_) (_) @test.value)) @test.constant
  (#any-of? @_assert "assert" "require")
  (#any-of? @_check "True" "False" "Nil" "NotNil"))
((call_expression
  function: (selector_expression operand: (identifier) @_assert field: (field_identifier) @_check)
  arguments: (argument_list . (_) (_) @test.value (_) @test.value)) @test.constant
  (#any-of? @_assert "assert" "require")
  (#any-of? @_check "Equal" "NotEqual" "EqualValues" "Greater" "Less"))

; Data layout: a slice, array or map of pointers, so walking it follows a pointer per element.
(slice_type
  element: (pointer_type)) @finding.pointer-collection

(array_type
  element: (pointer_type)) @finding.pointer-collection

(map_type
  value: (pointer_type)) @finding.pointer-collection

; Data layout: a struct whose fields sit in the order they are written, each stored member, the
; type that sizes it, members that take no room in it, and ones whose size can't be read.
(struct_type) @layout.struct

(field_declaration
  type: (_) @layout.field) @layout.member

(field_declaration
  name: (field_identifier)
  name: (field_identifier)) @layout.unknown

; A lone type declaration belongs to the type it declares, so its doc comment does too.
(type_declaration) @unit.prefix
