; Procedures: a declaration with a body, one only declared in a foreign block, and a literal.
(procedure_declaration
  name: (identifier) @function.name
  procedure: (procedure
    body: (block)))

(procedure_declaration
  procedure: (procedure
    (parameters
      [
        (parameter
          name: (identifier) @function.parameter @parameter.name)
        (default_parameter
          name: (identifier) @function.parameter @parameter.name)
      ])
    body: (block)))

(procedure_declaration
  procedure: (procedure
    (parameters
      (parameter
        name: (identifier)
        type: (_) @parameter.type))
    body: (block)))

; A body that only stops the program is unfinished, not a wrapper.
((procedure_declaration
  procedure: (procedure
    body: (block
      .
      [
        (call_expression
          function: (_) @_forwarded)
        (or_return_expression
          value: (call_expression))
        (return_statement
          .
          (call_expression)
          .)
        (return_statement
          .
          (or_return_expression
            value: (call_expression))
          .)
      ]
      .))) @function.passthrough
  (#not-any-of? @_forwarded "unimplemented" "unreachable" "panic"))

; Calls, `fmt.println(x)` and `object->method(x)`.
(call_expression
  function: (_) @call.callee)

(call_expression
  function: (identifier) @call.name)

(call_expression
  function: (member_expression
    object: (_) @call.receiver
    property: (identifier) @call.name))

(selector_call_expression
  object: (_) @call.receiver
  function: (identifier) @call.name)

[
  (call_expression
    argument: (_) @call.argument)
  (selector_call_expression
    argument: (_) @call.argument)
]

; A procedure passed to a call, which runs it.
[
  (call_expression
    argument: (procedure
      body: (block)) @call.handler)
  (selector_call_expression
    argument: (procedure
      body: (block)) @call.handler)
]

; Loops
(for_statement
  condition: (_) @loop.condition)

(for_statement
  iterable: (_) @loop.iterable)

((boolean) @literal.true
  (#eq? @literal.true "true"))

; Assertions: the built-in ones, and log's, which report through the logger.
((call_expression
  function: [
    (identifier) @_assert
    (member_expression
      object: (identifier) @_log
      property: (identifier) @_assert)
  ]
  .
  argument: (_) @assertion.condition) @assertion.outer
  (#any-of? @_assert "assert" "ensure" "assertf" "ensuref" "assert_contextless" "ensure_contextless" "fmt_assertf"))

((call_expression
  function: [
    (identifier) @_assert
    (member_expression
      property: (identifier) @_assert)
  ]
  .
  argument: (_)
  .
  argument: (_) @assertion.message)
  (#any-of? @_assert "assert" "ensure" "assertf" "ensuref" "assert_contextless" "ensure_contextless" "fmt_assertf"))

; Assignments and declarations that bind one name to one value.
(assignment_statement
  .
  left: (_) @assignment.lhs
  .
  right: (_) @assignment.rhs
  .) @assignment.outer

(var_declaration
  left: (identifier) @assignment.lhs
  right: (_) @assignment.rhs .) @assignment.outer

; Literals
[
  (number)
  (float)
  (string)
  (character)
  (boolean)
  (nil)
] @literal.constant

((boolean) @literal.falsy
  (#eq? @literal.falsy "false"))

((number) @literal.falsy
  (#any-of? @literal.falsy "0" "0x0" "0b0" "0o0"))

(nil) @literal.falsy @literal.none

(struct) @literal.collection

(string) @literal.string

((number) @integer.zero
  (#any-of? @integer.zero "0" "0x0" "0o0" "0b0"))

; Names and field accesses, for rules that look at the values an expression reads.
[
  (identifier)
  (member_expression
    object: (_))
] @expression.path

; An implicit selector such as `.Ed25519` chooses a value where it is passed, stored or returned.
; As a case or an array's index it only names one.
[
  (call_expression
    argument: (member_expression
      !object) @expression.path)
  (selector_call_expression
    argument: (member_expression
      !object) @expression.path)
  (struct_field
    value: (member_expression
      !object) @expression.path)
  (assignment_statement
    right: (member_expression
      !object) @expression.path)
  (var_declaration
    right: (member_expression
      !object) @expression.path)
  (return_statement
    (member_expression
      !object) @expression.path)
]

; An element read with a constant or a name, so a message can show `items[i]` rather than all
; of `items`.
(index_expression
  object: [
    (identifier)
    (member_expression)
  ]
  index: [
    (identifier)
    (number)
    (member_expression)
  ]) @expression.path

; Code that may not run when the expression around it does, so reading it again in a message
; could fail where the expression did not.
(binary_expression
  operator: [
    "&&"
    "||"
    "or_else"
  ]
  right: (_) @expression.conditional)

(ternary_expression) @expression.conditional

(binary_expression
  left: (_) @compare.subject
  operator: "!="
  right: (nil)) @compare.not_null

(binary_expression
  left: (_) @compare.subject
  operator: "=="
  right: (_) @compare.value) @compare.equal

; A length can't be negative, so checking that `len(xs)` is at least zero proves nothing.
((binary_expression
  left: (_) @compare.subject
  operator: ">="
  right: (number) @_zero) @compare.non_negative
  (#eq? @_zero "0"))

((binary_expression
  left: (number) @_zero
  operator: "<="
  right: (_) @compare.subject) @compare.non_negative
  (#eq? @_zero "0"))

((call_expression
  function: (identifier) @_length
  .
  argument: (_) @length.receiver @length.source
  .) @length.read
  (#any-of? @_length "len" "cap"))

; An error checked and then ignored: `if err != nil {}`.
((if_statement
  condition: (binary_expression
    left: (identifier) @_err
    operator: "!="
    right: (nil))
  consequence: (block) @_body) @catch.swallowed
  (#any-suffix? @_err "err" "error")
  (#empty? @_body))

; A procedure named as an error handler whose body is empty drops every error passed to it.
((procedure_declaration
  name: (identifier) @_handler
  procedure: (procedure
    body: (block) @_body)) @catch.swallowed
  (#empty? @_body)
  (#any-word? @_handler "except" "exception" "catch" "rescue" "error" "err"))

; Tests: `@(test) name :: proc(t: ^testing.T)`.
((procedure_declaration
  (attributes
    (attribute
      name: (identifier) @_test))
  name: (identifier) @test.name) @test.outer
  (#eq? @_test "test"))

; A check a test makes through core:testing, so a test's checks can be counted.
((call_expression
  function: (member_expression
    object: (identifier) @_testing
    property: (identifier) @_check)) @test.check
  (#eq? @_testing "testing")
  (#any-of? @_check "expect" "expectf" "expect_value" "expect_leaks" "expect_assert" "expect_assert_from" "expect_assert_message" "expect_signal" "fail" "fail_now"))

; core:testing fails a test that logs an error.
((call_expression
  function: (member_expression
    object: (identifier) @_log
    property: (identifier) @_check)) @test.check
  (#eq? @_log "log")
  (#any-of? @_check "error" "errorf" "fatal" "fatalf"))

; A yes/no check of one comparison, which fails without showing either side.
((call_expression
  function: (member_expression
    object: (identifier) @_testing
    property: (identifier) @_check)
  .
  argument: (_)
  .
  argument: (binary_expression
    left: (_) @opaque.left
    operator: _ @opaque.key
    right: (_) @opaque.right)
  .) @finding.opaque-check
  (#eq? @_testing "testing")
  (#eq? @_check "expect"))

; A test that accepts any error, so it passes when the code fails for the wrong reason.
((call_expression
  function: (member_expression
    object: (identifier) @_testing
    property: (identifier) @_check)
  .
  argument: (_)
  .
  argument: (binary_expression
    left: (identifier) @_err
    operator: "!="
    right: (nil))) @finding.broad-expected-error
  (#eq? @_testing "testing")
  (#any-of? @_check "expect" "expectf")
  (#any-suffix? @_err "err" "error"))

; A test turned off: core:testing has no skip, so a file keeps one by wrapping it in `when false`.
((when_statement
  condition: (boolean) @_never
  (block
    (procedure_declaration
      (attributes
        (attribute
          name: (identifier) @_test))
      name: (identifier) @finding.skipped-test)))
  (#eq? @_never "false")
  (#eq? @_test "test"))

; Constant-only checks: capture both sides, never just the expected value.
((call_expression
  function: (member_expression
    object: (identifier) @_testing
    property: (identifier) @_check)
  .
  argument: (_)
  .
  argument: (_) @test.value) @test.constant
  (#eq? @_testing "testing")
  (#any-of? @_check "expect" "expectf"))

((call_expression
  function: (member_expression
    object: (identifier) @_testing
    property: (identifier) @_check)
  .
  argument: (_)
  .
  argument: (_) @test.value
  .
  argument: (_) @test.value) @test.constant
  (#eq? @_testing "testing")
  (#eq? @_check "expect_value"))

; Engineering error catalogue rules: each `@finding.<rule>` capture is a finding of that rule.

; CWE-1071: an empty body with not even a comment.
([
  (if_statement
    consequence: (block) @_body)
  (for_statement
    consequence: (block) @_body)
] @finding.empty-block
  (#empty? @_body))

((else_clause
  consequence: (block) @_body) @finding.empty-block
  (#empty? @_body))

((else_if_clause
  consequence: (block) @_body) @finding.empty-block
  (#empty? @_body))

; CWE-570, CWE-571: a condition that is a literal. `for true` is unbounded-loop's.
(if_statement
  condition: (boolean)) @finding.constant-condition

((for_statement
  condition: (boolean) @_value) @finding.constant-condition
  (#eq? @_value "false"))

; CWE-1077: exact equality with a floating-point literal other than zero.
((binary_expression
  operator: ["==" "!="]
  right: (float) @_float) @finding.float-equality
  (#not-any-of? @_float "0.0" "0." ".0"))

((binary_expression
  left: (float) @_float
  operator: ["==" "!="]) @finding.float-equality
  (#not-any-of? @_float "0.0" "0." ".0"))

; CWE-369: a literal zero divisor.
((binary_expression
  operator: ["/" "%" "%%"]
  right: [(number) (float)] @_zero_divisor) @finding.divide-by-zero
  (#any-of? @_zero_divisor "0" "00" "0.0" "0." ".0" "0x0" "0o0" "0b0"))

; CWE-1056: a parameter that takes any number of arguments.
(procedure_declaration
  procedure: (procedure
    (parameters
      (parameter
        type: (type
          (variadic_type))) @finding.variadic-parameter)
    body: (block)))

; CWE-478: a switch over numbers, characters or text with no default case. The compiler already
; requires a switch over an enum or a union to cover every case.
(switch_statement
  !initializer
  (switch_case
    condition: [
      (number)
      (character)
      (string)
    ])) @finding.missing-default

(switch_case
  !condition) @unless.missing-default

; CWE-295: a TLS connection made without checking the peer's certificate.
((call_expression
  name: (identifier) @_option
  .
  argument: (boolean) @_on) @finding.tls-verification-disabled
  (#eq? @_option "unsafe_skip_verify")
  (#eq? @_on "true"))

((struct_field
  name: (identifier) @_option
  value: (boolean) @_on) @finding.tls-verification-disabled
  (#eq? @_option "unsafe_skip_verify")
  (#eq? @_on "true"))

; CWE-78: a command line handed to a shell. Only the command slot is parsed as shell source;
; later entries are data.
((struct_field
  name: (identifier) @_command
  value: (struct
    .
    (type)?
    .
    (struct_field
      value: (string) @_shell)
    .
    (struct_field
      value: (string) @_switch)
    .
    (struct_field
      value: (_) @finding.shell-command)))
  (#eq? @_command "command")
  (#any-of? @_shell "\"sh\"" "\"/bin/sh\"" "\"/usr/bin/sh\"" "\"bash\"" "\"/bin/bash\"" "\"/usr/bin/bash\"" "\"zsh\"" "\"/bin/zsh\"" "\"dash\"" "\"cmd\"" "\"cmd.exe\"" "\"powershell\"" "\"pwsh\"")
  (#any-of? @_switch "\"-c\"" "\"-lc\"" "\"-ec\"" "\"-xc\"" "\"/C\"" "\"/c\"" "\"-Command\"" "\"-command\"")
  (#not-kind-eq? @finding.shell-command "string"))

; CWE-585: a lock taken and released with nothing between.
((block
  (call_expression
    function: (member_expression
      object: (identifier) @_sync
      property: (identifier) @_take)
    .
    argument: (_) @_taken
    .) @finding.empty-synchronized
  .
  (comment)*
  .
  (call_expression
    function: (member_expression
      object: (identifier) @_sync
      property: (identifier) @_release)
    .
    argument: (_) @_released
    .))
  (#eq? @_sync "sync")
  (#eq? @_taken @_released)
  (#any-of? @_take "lock" "mutex_lock" "recursive_mutex_lock" "rw_mutex_lock" "rw_mutex_shared_lock" "shared_lock")
  (#any-of? @_release "unlock" "mutex_unlock" "recursive_mutex_unlock" "rw_mutex_unlock" "rw_mutex_shared_unlock" "shared_unlock"))

; CWE-493: a package variable any importer can reassign. A program's own package, `main`, has no
; importers, and an attribute such as @(private) or @(thread_local) says who shares it.
((source_file
  (package_declaration
    (identifier) @_package)
  [
    (var_declaration
      .
      left: (identifier))
    (variable_declaration
      .
      left: (identifier))
  ] @finding.public-static-field)
  (#not-eq? @_package "main"))

; Data layout: a slice, array or map of pointers, so walking it follows a pointer per element.
(array_type
  (type
    (pointer_type))) @finding.pointer-collection

(map_type
  (type)
  .
  (type
    (pointer_type))) @finding.pointer-collection

; Data layout: a struct whose fields sit in the order they are written, each stored member, the
; type that sizes it, and members that name several fields at once. A tag such as #packed or
; #align sets another layout, so a struct with one is left out.
(struct_declaration
  "struct"
  .
  "{") @layout.struct

(field
  type: (type) @layout.field) @layout.member

(field
  name: (identifier)
  name: (identifier)) @layout.unknown

; Fields are stored inline unless their type is a pointer. Tie a loop element back to the struct
; it is and check that the first member read is a pointer before calling a chain one.
(for_statement
  .
  left: (identifier) @layout.loop_binding)

(parameter
  name: (identifier) @layout.sequence_parameter
  type: (type
    (array_type
      (type
        (identifier) @layout.element_type))))

(var_declaration
  left: (identifier) @layout.sequence_local
  type: (type
    (array_type
      (type
        (identifier) @layout.element_type))))

(struct_declaration
  name: (identifier) @layout.named_aggregate) @layout.aggregate

(field
  name: (identifier) @layout.pointer_field
  type: (type
    (pointer_type)))

; Shapes the engine measures: subtractions, text built at runtime, nesting and decisions.
(binary_expression
  operator: "-") @arith.difference

((call_expression
  function: (member_expression
    object: (identifier) @_time
    property: (identifier) @_diff)) @arith.difference
  (#eq? @_time "time")
  (#eq? @_diff "diff"))

((call_expression
  function: (member_expression
    object: (identifier) @_fmt
    property: (identifier) @_print)) @string.built
  (#eq? @_fmt "fmt")
  (#any-of? @_print "tprintf" "aprintf" "bprintf" "caprintf" "ctprintf" "sbprintf" "tprint" "aprint" "bprint"))

((call_expression
  function: (member_expression
    object: (identifier) @_strings
    property: (identifier) @_concatenate)) @string.built
  (#eq? @_strings "strings")
  (#any-of? @_concatenate "concatenate" "concatenate_safe" "join"))

[
  (if_statement)
  (for_statement)
  (switch_statement)
] @control.outer

[
  (if_statement)
  (else_if_clause)
  (for_statement)
  (switch_case
    condition: (_))
  (ternary_expression)
] @decision.point

(binary_expression
  operator: ["&&" "||"]) @decision.point

; A local declared as a statement of a block, and the blocks it could move into.
((block
  (assignment_statement
    left: (identifier) @declaration.name
    ":=") @declaration.outer)
  (#not-eq? @declaration.name "_"))

(block
  (var_declaration
    left: (identifier) @declaration.name) @declaration.outer)

(block) @declaration.block

; Code that runs once per iteration, or later, so a local moved into it is made at a different time.
[
  (defer_statement)
  (procedure)
] @declaration.barrier

; An initializer that can leave the block, so moving it would skip or change what comes after.
[
  (or_return_expression)
  (or_break_expression)
  (or_continue_expression)
] @declaration.exit

; An initializer that does something besides compute a value, so --fix won't move it.
[
  (call_expression)
  (selector_call_expression)
] @declaration.effect

; A member access, so chains of them can be measured.
(member_expression
  object: (_)) @chain.link

; Expressions whose copies within a function are duplication: calls, member accesses, indexing
; and arithmetic.
[
  (call_expression)
  (selector_call_expression)
  (member_expression
    object: (_))
  (index_expression)
  (binary_expression)
] @expression.repeatable

; What an assignment or update writes to, so an expression that reads it is known to change.
[
  (assignment_statement
    left: (_) @write.target)
  (update_statement
    left: (_) @write.target)
]

; `&x` passed on lets the callee write to x.
(call_expression
  argument: (unary_expression
    operator: "&"
    argument: (_) @write.target))

; A call made for its effect, its value discarded: copies of it each do something.
[
  (block
    [
      (call_expression)
      (selector_call_expression)
    ] @call.discarded)
  (block
    (or_return_expression
      value: (_) @call.discarded))
]

; A returned value: each early return computes it once, on its own way out.
(return_statement
  (_) @expression.returned)

; A guard: an `if` whose body always leaves the procedure, with nothing after it.
(if_statement
  !initializer
  condition: (_) @guard.condition
  consequence: [
    (return_statement)
    (block
      .
      (return_statement)
      .)
  ]
  .) @guard.outer

; A call can answer differently each time, so a guard on one proves nothing about the next.
[
  (call_expression)
  (selector_call_expression)
] @proof.unstable

(unary_expression
  operator: "!") @logic.not

(parenthesized_expression) @logic.group

(binary_expression
  operator: "&&") @logic.and

(binary_expression
  operator: "||") @logic.or

(binary_expression
  operator: ["==" "!=" "<" ">" "<=" ">="]) @logic.relation

; A name other packages can use: one defined outside every procedure, however many `foreign` and
; `when` blocks are around it, without @(private).
(([
  (procedure_declaration
    .
    name: (identifier))
  (overloaded_procedure_declaration
    .
    name: (identifier))
  (struct_declaration
    .
    name: (identifier))
  (enum_declaration
    .
    name: (identifier))
  (union_declaration
    .
    name: (identifier))
] @visibility.public)
  (#not-has-ancestor? @visibility.public procedure))

(([
  (procedure_declaration
    (attributes) @_attributes)
  (overloaded_procedure_declaration
    (attributes) @_attributes)
  (struct_declaration
    (attributes) @_attributes)
  (enum_declaration
    (attributes) @_attributes)
  (union_declaration
    (attributes) @_attributes)
] @visibility.public)
  (#not-any-word? @_attributes "private")
  (#not-has-ancestor? @visibility.public procedure))

; Names the code refers to, for dead-symbol: every name other than where it is defined.
(identifier) @reference.name

; A field's own name, where it is declared or given a value, names a member and never a
; file-level declaration.
(field
  name: (identifier) @reference.field)

; A procedure used as a value, whose signature is fixed by whoever calls it.
[
  (call_expression
    argument: (identifier) @reference.passed)
  (selector_call_expression
    argument: (identifier) @reference.passed)
  (struct_field
    value: (identifier) @reference.passed)
  (assignment_statement
    right: (identifier) @reference.passed)
  (var_declaration
    right: (identifier) @reference.passed)
  (return_statement
    (identifier) @reference.passed)
  (default_parameter
    default: (identifier) @reference.passed)
]

; Statements that leave the block they are in, so code holding one can't move into a function.
[
  (return_statement)
  (break_statement)
  (continue_statement)
  (fallthrough_statement)
  (or_return_expression)
] @flow.exit

; The message of a panic outside an assertion, for the error-message rules.
((call_expression
  function: (identifier) @_panic
  .
  argument: (string) @error.message)
  (#any-of? @_panic "panic" "panic_contextless" "unimplemented"))

; A procedure or block compiled without its bounds or type-assertion checks.
((tag) @finding.relaxed-check
  (#any-of? @finding.relaxed-check "#no_bounds_check" "#no_type_assert"))

; Text reinterpreted as bytes, as a fixed salt or key is: `transmute([]byte)string("salt")`.
(cast_expression
  (type
    (array_type))
  [
    (string)
    (call_expression
      function: (identifier)
      .
      argument: (string)
      .)
  ]) @literal.fixed_bytes

; `value.?` already stops the program when value is nil, so an assertion right before it that
; value is not nil adds nothing.
((block
  (call_expression
    function: (identifier) @_assert_present
    .
    argument: (binary_expression
      left: (identifier) @_present
      operator: "!="
      right: (nil))) @finding.redundant-null-check
  .
  (comment)*
  .
  [
    (assignment_statement
      right: (member_expression
        !property
        object: (identifier) @_unwrapped) @_unwrap)
    (var_declaration
      right: (member_expression
        !property
        object: (identifier) @_unwrapped) @_unwrap)
    (return_statement
      .
      (member_expression
        !property
        object: (identifier) @_unwrapped) @_unwrap)
  ])
  (#eq? @_assert_present "assert")
  (#eq? @_present @_unwrapped)
  (#any-suffix? @_unwrap ".?"))

; A file built only for some platforms declares the same procedures as the file for the others,
; so its parameters are fixed by theirs.
(source_file
  (build_tag)
  (procedure_declaration) @method.override)

; What each parameter and local is declared as, so a procedure named for a word a project ties to
; a type can be held to using it.
(parameter
  name: (identifier) @type.name
  type: (type) @type.declared)

(var_declaration
  left: (identifier) @type.name
  type: (type) @type.declared)

; The runtime calls these without naming them, and an exported name is for other programs. The
; second pattern keeps a linker name that mentions "private" from hiding the procedure.
((procedure_declaration
  (attributes
    (attribute
      name: (identifier) @_attribute))) @visibility.public
  (#any-of? @_attribute "init" "fini" "export" "test"))

((procedure_declaration
  (attributes
    (attribute
      value: (string) @_linked))) @visibility.public
  (#any-word? @_linked "private"))

; Fields and enum members, whose names the vocabulary checks read.
(field
  name: (identifier) @field.name)

(enum_declaration
  (identifier) @_enum
  .
  "::"
  (identifier) @field.name)
