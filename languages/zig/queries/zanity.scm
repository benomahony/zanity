(function_declaration
  name: (identifier) @function.name
  body: (block))

(call_expression
  function: (_) @call.callee)

(call_expression
  function: (identifier) @call.name)

(call_expression
  function: (field_expression
    object: (_) @call.receiver
    member: (identifier) @call.name))

(call_expression
  arguments: (arguments
    (_) @call.argument))

; A current-directory handle used immediately by a read with a literal path.
((call_expression
  function: (field_expression
    object: (call_expression) @test.fixture_directory
    member: (identifier) @_fixture_read)
  arguments: (arguments . (_) . (string) @test.fixture_path))
 (#any-of? @_fixture_read "openDir" "readFileAlloc" "realPathFileAlloc"))

(while_statement
  condition: (_) @loop.condition)

(for_statement
  .
  (_) @loop.iterable)

((boolean) @literal.true
  (#eq? @literal.true "true"))

((call_expression
  function: [
    (identifier) @_assert
    (field_expression
      member: (identifier) @_assert)
  ]
  arguments: (arguments
    .
    (_) @assertion.condition)) @assertion.outer
  (#eq? @_assert "assert"))

; The asserting form Zig recommends when a failure needs to explain itself:
; `if (!ok) std.debug.panic("expected {d} got {d}", .{ want, got });` or `@panic("...")`,
; as a statement, a loop body or a comptime check. Either polarity asserts: the branch only panics.
((if_statement
  condition: (_) @assertion.condition
  body: [
    (call_expression
      function: (field_expression
        member: (identifier) @_panic)
      arguments: (arguments
        .
        (_) @assertion.message))
    (builtin_function
      (builtin_identifier) @_panic
      (arguments
        .
        (_) @assertion.message))
    (block_expression
      (block
        .
        (expression_statement
          [
            (call_expression
              function: (field_expression
                member: (identifier) @_panic)
              arguments: (arguments
                .
                (_) @assertion.message))
            (builtin_function
              (builtin_identifier) @_panic
              (arguments
                .
                (_) @assertion.message))
          ])
        .))
  ]) @assertion.outer
  (#any-of? @_panic "panic" "@panic" "@compileError"))

((if_expression
  condition: (_) @assertion.condition
  [
    (call_expression
      function: (field_expression
        member: (identifier) @_panic)
      arguments: (arguments
        .
        (_) @assertion.message))
    (builtin_function
      (builtin_identifier) @_panic
      (arguments
        .
        (_) @assertion.message))
    (block_expression
      (block
        .
        (expression_statement
          [
            (call_expression
              function: (field_expression
                member: (identifier) @_panic)
              arguments: (arguments
                .
                (_) @assertion.message))
            (builtin_function
              (builtin_identifier) @_panic
              (arguments
                .
                (_) @assertion.message))
          ])
        .))
  ]) @assertion.outer
  (#any-of? @_panic "panic" "@panic" "@compileError"))

(assignment_expression
  left: (_) @assignment.lhs
  operator: "="
  right: _ @assignment.rhs) @assignment.outer

(variable_declaration
  (identifier) @assignment.lhs @value.binding
  "="
  _ @assignment.rhs) @assignment.outer

[
  (integer)
  (float)
  (string)
  (multiline_string)
  (boolean)
  "null"
] @literal.constant

((boolean) @literal.falsy
  (#eq? @literal.falsy "false"))

((integer) @literal.falsy
  (#any-of? @literal.falsy "0" "0x0" "0b0" "0o0"))

"null" @literal.falsy

"null" @literal.none

(anonymous_struct_initializer) @literal.collection

; A string or explicit array literal has an intrinsic non-negative length. Only index known
; sources at declarations and length reads: an arbitrary field named len can be signed.
(variable_declaration
  "="
  .
  [(string)
   (multiline_string)
   (struct_initializer . (array_type) (initializer_list))] @length.source)

((field_expression
  object: [(string)
           (multiline_string)
           (parenthesized_expression
             [(string)
              (multiline_string)
              (struct_initializer . (array_type) (initializer_list))])] @length.source
  member: (identifier) @_length_source)
  (#eq? @_length_source "len"))

((field_expression
  object: (_) @length.receiver
  member: (identifier) @_length) @length.read
  (#eq? @_length "len"))

((binary_expression
  left: (_) @compare.subject
  operator: ">="
  right: (integer) @_length_zero) @compare.non_negative
  (#eq? @_length_zero "0"))

((binary_expression
  left: (integer) @_length_zero
  operator: "<="
  right: (_) @compare.subject) @compare.non_negative
  (#eq? @_length_zero "0"))

[
  (identifier)
  (field_expression)
] @expression.path

; An element read with a constant or a name, so a message can show `items[i]` rather than all
; of `items`.
(index_expression
  object: [
    (identifier)
    (field_expression)
  ]
  index: [
    (identifier)
    (integer)
    (field_expression)
  ]) @expression.path

; Code that may not run when the expression around it does, so reading it again in a message
; could fail where the expression did not: `items[i]` in `i < items.len and items[i] > 0`.
(binary_expression
  operator: [
    "and"
    "or"
  ]
  right: (_) @expression.conditional)

[
  (if_expression)
  (switch_expression)
] @expression.conditional

(binary_expression
  left: (_) @compare.subject
  operator: "!="
  right: "null") @compare.not_null

(binary_expression
  left: (_) @compare.subject
  operator: "=="
  right: _ @compare.value) @compare.equal

(function_declaration
  (parameters
    (parameter) @function.parameter))

(function_declaration
  body: (block
    .
    (expression_statement
      [
        (call_expression)
        (return_expression
          (call_expression))
        (return_expression
          (try_expression
            (call_expression)))
      ])
    .)) @function.passthrough

(catch_expression
  (block
    .
    "{"
    .
    "}"
    .) @catch.swallowed)

(catch_expression
  (block
    (expression_statement
      (return_expression
        [(anonymous_struct_initializer (initializer_list) @fallback.value)
         (unary_expression "&" argument: [
           (anonymous_struct_initializer (initializer_list) @fallback.value)
           (struct_initializer (array_type) (initializer_list) @fallback.value)
         ])]) @finding.ambiguous-failure-value @finding.fallback-masks-failure)))
(initializer_list) @fallback.group
[(integer) (float) (boolean) (string)] @fallback.atom

; A function named as an error handler whose body is empty drops every error passed to it.
((function_declaration
  name: (identifier) @_handler
  body: (block
    .
    "{"
    .
    "}"
    .)) @catch.swallowed
  (#any-word? @_handler "except" "exception" "catch" "rescue" "error" "err"))

(test_declaration) @test.outer

(test_declaration
  [
    (string)
    (identifier)
  ] @test.name)

(function_declaration
  name: (identifier) @name) @definition.function

; The value is anchored right after `=`, allowing one comment between: left unanchored, the
; query engine keeps every enclosing declaration's match open through the whole container it
; defines, which in Zig is often the rest of the file. The anchor also leaves out a container
; that is only a variable's type, as in `const state: enum { a, b } = .a`.
(variable_declaration
  (identifier) @name
  "="
  .
  (comment)?
  .
  [
    (struct_declaration)
    (enum_declaration)
    (union_declaration)
    (opaque_declaration)
  ]) @definition.class

(source_file
  (variable_declaration
    (identifier) @name
    "="
    .
    (comment)?
    .
    [
      (integer)
      (float)
      (string)
      (multiline_string)
      (boolean)
    ]) @definition.constant)

; A file-level name for another file, `const ts = @import("ts.zig")`, or for a declaration reached
; through one, `const Allocator = std.mem.Allocator`.
(source_file
  (variable_declaration
    (identifier) @name
    "="
    .
    (builtin_function
      (builtin_identifier) @_import
      (#eq? @_import "@import"))) @definition.import)

(source_file
  (variable_declaration
    (identifier) @name
    "="
    .
    (field_expression)) @definition.alias)

[
  (while_statement)
  (for_statement)
] @loop.outer

(function_declaration) @function.outer

; Engineering error catalogue rules: each `@finding.<rule>` capture is a finding of that rule.

(string) @literal.string

; CWE-1071: an empty body with not even a comment.
([
  (if_statement
    body: (block_expression
      (block) @_body))
  (while_statement
    body: (block_expression
      (block) @_body))
  (for_statement
    body: (block_expression
      (block) @_body))
  (else_clause
    alternative: (labeled_statement
      (block) @_body))
] @finding.empty-block
  (#empty? @_body))

; CWE-570, CWE-571: a condition that is a literal. `while (true)` is unbounded-loop's.
[
  (if_statement
    condition: (boolean))
  (if_expression
    condition: (boolean))
] @finding.constant-condition

((while_statement
  condition: (boolean) @_value) @finding.constant-condition
  (#eq? @_value "false"))

; CWE-1077: exact equality with a floating-point literal other than zero.
((binary_expression
  operator: ["==" "!="]
  right: (float) @_float) @finding.float-equality
  (#not-any-of? @_float "0.0"))

((binary_expression
  left: (float) @_float
  operator: ["==" "!="]) @finding.float-equality
  (#not-any-of? @_float "0.0"))

; CWE-489: `@breakpoint()` stops the program for a debugger.
((builtin_function
  (builtin_identifier) @_builtin) @finding.debug-leftover
  (#eq? @_builtin "@breakpoint"))

; catch evaluates the fallback only on failure. When its only work is providing a
; constant to the discard, the operation's failure is neither propagated nor handled.
((variable_declaration
  . (identifier) @_discard "="
  (catch_expression
    .
    (_)
    .
    [(boolean) (integer) "null"]
    .)) @finding.discarded-error @error-flow.discard-proof
  (#eq? @_discard "_"))

; A real std.http.Server.Request responds from the native error arm.
((source_file
  (variable_declaration (identifier) @_std
    (builtin_function (builtin_identifier) @_import
      (arguments (string (string_content) @_std_library))))
  (function_declaration
    (parameters (parameter name: (identifier) @_request type: (field_expression) @_type))
    body: (block
      [(variable_declaration
         (catch_expression
           (block
             (expression_statement
               (return_expression
                 (call_expression
                   function: (field_expression object: (identifier) @_target member: (identifier) @_response)
                   arguments: (arguments . (_)
                     . (anonymous_struct_initializer (initializer_list
                        . (assignment_expression left: (field_expression member: (identifier) @_key)
                                               right: (field_expression member: (identifier) @_status @error-flow.http-status)) .))
                     .))) @finding.error-as-success @error-flow.http-proof))))
       ])))
  (#eq? @_std "std")
  (#eq? @_import "@import")
  (#eq? @_std_library "std")
  (#eq? @_type "*std.http.Server.Request")
  (#eq? @_request @_target)
  (#eq? @_response "respond")
  (#eq? @_key "status")
  (#any-of? @_status "ok" "created" "accepted" "no_content" "partial_content"))

; The message of a panic outside an assertion, for the error-message rules.
((builtin_function
  (builtin_identifier) @_builtin
  (arguments
    .
    (string) @error.message))
  (#any-of? @_builtin "@panic" "@compileError"))

; Shapes the engine measures: subtractions (wall-clock durations), nesting and decisions.
(binary_expression
  operator: "-") @arith.difference

[
  (if_statement)
  (while_statement)
  (for_statement)
  (switch_expression)
] @control.outer

(else_clause
  alternative: (if_statement) @control.chain)

[
  (if_statement)
  (if_expression)
  (while_statement)
  (for_statement)
  (switch_case)
] @decision.point

(binary_expression
  operator: ["and" "or"]) @decision.point

; A local declared as a statement of a block, and the blocks it could move into. This grammar
; parses an assignment such as `a += b` as a variable_declaration too, so the name must follow
; `const` or `var`.
(block
  (variable_declaration
    ["const" "var"]
    .
    (identifier) @declaration.name) @declaration.outer)

(block) @declaration.block

; Code that runs once per iteration, or later, so a local moved into it is made at a different time.
[
  (for_expression)
  (while_expression)
  (defer_statement)
  (errdefer_statement)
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
  (builtin_function)
  (assignment_expression)
] @declaration.effect

; A literal executable leading argv with no options that can change its working directory.
((call_expression
  arguments: (arguments
    (_)
    . (anonymous_struct_initializer
      (initializer_list
        . (assignment_expression
          left: (field_expression member: (identifier) @_fixture_argv)
          right: (unary_expression operator: "&"
            argument: (anonymous_struct_initializer
              (initializer_list . (string) @test.fixture_executable))))
        .))
    .)) @test.fixture_process_options
 (#eq? @_fixture_argv "argv"))

; A check a test makes through std.testing, so a test's checks can be counted.
((call_expression
  function: (field_expression
    member: (identifier) @_check)) @test.check
  (#any-of? @_check "expect" "expectEqual" "expectEqualStrings" "expectEqualSlices" "expectEqualDeep" "expectError" "expectApproxEqAbs" "expectApproxEqRel" "expectFmt" "expectStringStartsWith" "expectStringEndsWith"))

; A yes/no check of one comparison, which fails with "TestUnexpectedResult" and hides both sides.
((call_expression
  function: (field_expression
    member: (identifier) @_check)
  arguments: (arguments
    .
    (binary_expression
      left: _ @opaque.left
      operator: _ @opaque.key
      right: _ @opaque.right)
    .)) @finding.opaque-check
  (#eq? @_check "expect"))

((call_expression
  function: (field_expression
    member: (identifier) @_check)
  arguments: (arguments
    .
    (call_expression
      function: (field_expression
        member: (identifier) @opaque.key)
      arguments: (arguments
        .
        (_) @_type
        .
        (_) @opaque.left
        .
        (_) @opaque.right
        .))
    .)) @finding.opaque-check
  (#eq? @_check "expect")
  (#eq? @opaque.key "eql")
  (#eq? @_type "u8"))

; A test turned off with no condition: `return error.SkipZigTest;` as the test's own statement.
; A skip under an `if` says when the test can't run, so it is left alone.
((test_declaration
  (block
    (expression_statement
      (return_expression
        (error_type
          (identifier) @_skip)) @finding.skipped-test)))
  (#eq? @_skip "SkipZigTest"))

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
  (variable_declaration
    .
    (_) @write.target)
]

; A call made for its effect, its value discarded: copies of it each do something.
[
  (expression_statement
    (call_expression) @call.discarded)
  (expression_statement
    (try_expression
      (call_expression) @call.discarded))
]

; A returned value: each early return computes it once, on its own way out.
(return_expression
  (_) @expression.returned)

; A call whose result something else ends, such as a span: the caller it is returned to, or the
; struct it is stored on.
[
  (return_expression
    (call_expression) @call.handed_off)
  (return_expression
    (try_expression
      (call_expression) @call.handed_off))
  (variable_declaration
    (field_expression)
    (call_expression) @call.handed_off)
  (variable_declaration
    (field_expression)
    (try_expression
      (call_expression) @call.handed_off))
]

; The name a call's result is bound to, such as the span a start returns.
(variable_declaration
  (identifier) @binding.name
  "="
  (call_expression) @binding.value)

; A name stored on a struct, which then owns what it holds.
(variable_declaration
  (field_expression)
  "="
  (identifier) @binding.handed_off)

; Text formatted at runtime, into a buffer or a new allocation.
((call_expression
  function: (field_expression
    member: (identifier) @_print)) @string.built
  (#any-of? @_print "allocPrint" "allocPrintSentinel" "bufPrint" "bufPrintZ"))

((try_expression
  (call_expression
    function: (field_expression
      member: (identifier) @_print))) @string.built
  (#any-of? @_print "allocPrint" "allocPrintSentinel" "bufPrint" "bufPrintZ"))

; `pub`, so code outside the file can use it.
[
  (function_declaration
    "pub")
  (variable_declaration
    "pub")
] @visibility.public

; Names the code refers to, for dead-symbol: every name other than where it is defined.
(identifier) @reference.name

; A field's own name, where it is declared or initialized, which names a member and never a
; file-level declaration, so a field named like an import doesn't keep the import alive.
(container_field
  name: (identifier) @reference.field)

(initializer_list
  (assignment_expression
    left: (field_expression
      member: (identifier) @reference.field)))

; Statements that leave the block they are in, so code holding one can't move into a function.
[
  (return_expression)
  (break_expression)
  (continue_expression)
] @flow.exit

; CWE-369: a literal zero divisor.
((binary_expression
  operator: ["/" "%"]
  right: [(integer) (float)] @_zero_divisor) @finding.divide-by-zero
  (#any-of? @_zero_divisor "0" "00" "0.0" "0." "0x0" "0o0" "0b0"))

; Values checked by common test frameworks, for deterministic test-quality checks.

; Constant-only std.testing checks: capture both sides, never just the expected value.
((call_expression
  function: (field_expression object: (_) @_testing member: (identifier) @_check)
  arguments: (arguments . (_) @test.value .)) @test.constant
  (#any-of? @_testing "std.testing" "testing")
  (#eq? @_check "expect"))
((call_expression
  function: (field_expression object: (_) @_testing member: (identifier) @_check)
  arguments: (arguments . (_) @test.value . (_) @test.value .)) @test.constant
  (#any-of? @_testing "std.testing" "testing")
  (#any-of? @_check "expectEqual" "expectEqualDeep" "expectEqualStrings"))

((call_expression
  function: (field_expression object: (_) @_testing member: (identifier) @_check)
  arguments: (arguments . (_) (_) @test.value . (_) @test.value .)) @test.constant
  (#any-of? @_testing "std.testing" "testing")
  (#eq? @_check "expectEqualSlices"))

((call_expression
  function: (field_expression object: (_) @_testing member: (identifier) @_check)
  arguments: (arguments . (_) @test.value . (_) @test.value . (_) @test.value .)) @test.constant
  (#any-of? @_testing "std.testing" "testing")
  (#any-of? @_check "expectApproxEqAbs" "expectApproxEqRel"))

; A file's imports, for cyclic-import, each marked @import.statement: the module each names, the
; name a top-level `const rules = @import("rules.zig")` binds the whole module to, and the name
; `@import("words.zig").Words` takes from it, wherever it is written, since every @import is a
; dependency of the file whether it runs at the top level or inside a function.
(source_file
  (variable_declaration
    (identifier) @import.binding
    "="
    .
    (builtin_function
      (builtin_identifier) @_import
      (#eq? @_import "@import")
      (arguments
        (string) @import.module))) @import.statement)

(field_expression
  object: (builtin_function
    (builtin_identifier) @_import
    (#eq? @_import "@import")
    (arguments
      (string) @import.module))
  member: (identifier) @import.name) @import.statement

(builtin_function
  (builtin_identifier) @_import
  (#eq? @_import "@import")
  (arguments
    (string) @import.module)) @import.statement

; A member read through a name, `rules.first()`, so each import counts the names it supplies.
(field_expression
  object: (identifier) @import.via
  member: (identifier) @import.used)

; Data layout: a slice, array or list of pointers, so walking it follows a pointer per element.
(slice_type
  (pointer_type)) @finding.pointer-collection

(array_type
  (pointer_type)) @finding.pointer-collection

(call_expression
  (field_expression
    (identifier) @_list .)
  (arguments
    .
    (pointer_type))
  (#any-of? @_list "ArrayList" "ArrayListUnmanaged" "SegmentedList")) @finding.pointer-collection

; Data layout: a struct whose fields sit in the order they are written, each stored member, the
; type that sizes it, members that take no room in it, and ones whose size can't be read.
(struct_declaration
  "extern") @layout.struct

(container_field
  type: (_) @layout.field) @layout.member

; Runtime library contracts. The HTTP captures describe option literals; the shared checker
; also requires the receiver to have the configured HTTP type before reporting.
(function_declaration
  (parameters
    (parameter
      name: (identifier)
      type: (_) @parameter.type)))

((integer) @integer.zero
  (#any-of? @integer.zero "0" "0x0" "0o0" "0b0"))

((builtin_function
  (builtin_identifier) @_safety_builtin
  (arguments . (boolean) @_safety_value .)) @finding.relaxed-check
  (#eq? @_safety_builtin "@setRuntimeSafety")
  (#eq? @_safety_value "false"))

((call_expression
  function: (field_expression object: (identifier) @_mock_type member: (identifier) @_mock_ctor)) @double.construct
  (#any-of? @_mock_ctor "init" "create")
  (#any-word? @_mock_type "Mock"))

((function_declaration
  "extern"
  (string) @_browser_host
  name: (identifier) @browser.opener)
  (#eq? @_browser_host "\"browser\"")
  (#eq? @browser.opener "windowOpen"))

((call_expression
  function: (field_expression member: (identifier) @_fetch)
  arguments: (arguments
    .
    (anonymous_struct_initializer
      (initializer_list
        (assignment_expression
          left: (field_expression member: (identifier) @_location)
          right: (anonymous_struct_initializer
            (initializer_list
              (assignment_expression
                left: (field_expression member: (identifier) @_url)
                right: (string) @http.endpoint)))))) @http.options))
  (#eq? @_fetch "fetch")
  (#eq? @_location "location")
  (#eq? @_url "url"))

((call_expression
  function: (field_expression member: (identifier) @_respond)
  arguments: (arguments
    .
    (_)
    .
    (anonymous_struct_initializer
      (initializer_list
        (assignment_expression
          left: (field_expression member: (identifier) @_headers)
          right: (unary_expression operator: "&"
            argument: (anonymous_struct_initializer
              (initializer_list
                (anonymous_struct_initializer
                  (initializer_list
                    (assignment_expression
                      left: (field_expression member: (identifier) @_name)
                      right: (string) @_mime_name)
                    (assignment_expression
                      left: (field_expression member: (identifier) @_value)
                      right: (string) @_mime_value))))))))))) @http.html_response
  (#any-of? @_respond "respond" "respondUnflushed")
  (#eq? @_headers "extra_headers")
  (#eq? @_name "name")
  (#eq? @_value "value")
  (#eq? @_mime_name "\"content-type\"")
  (#any-prefix? @_mime_value "\"text/html\"" "\"text/html;"))

((call_expression
  arguments: (arguments
    .
    (string) @_log_format
    .
    (anonymous_struct_initializer
      (initializer_list . (identifier) @log.message .)) @log.arguments
    .))
  (#eq? @_log_format "\"{s}\""))

; Comparing reflected type names as text is not the same as comparing the types.
((call_expression
  function: (field_expression) @_type_name_eql
  arguments: (arguments
    .
    (builtin_type) @_type_name_bytes
    .
    (builtin_function (builtin_identifier) @_left_type_name)
    .
    (builtin_function (builtin_identifier) @_right_type_name)
    .)) @finding.class-name-comparison
  (#eq? @_type_name_eql "std.mem.eql")
  (#eq? @_type_name_bytes "u8")
  (#eq? @_left_type_name "@typeName")
  (#eq? @_right_type_name "@typeName"))

; Proofs use only standalone assertions with a known failure path.
((expression_statement
  (call_expression function: (_) @_assert_target) @proof.assert)
  (#eq? @_assert_target "std.debug.assert"))

((if_statement
  condition: (_) @guard.condition
  .
  body: [
    (return_expression)
    (block_expression
      . (block (expression_statement (return_expression)) .) .)
  ]
  .) @guard.outer)

((if_statement
  body: [
    (call_expression function: (field_expression) @_failure)
    (builtin_function (builtin_identifier) @_failure)
    (block_expression
      . (block
          . (expression_statement [
              (call_expression function: (field_expression) @_failure)
              (builtin_function (builtin_identifier) @_failure)
            ]) .) .)
  ]
  .) @proof.panic @logic.failure
  (#any-of? @_failure "std.debug.panic" "@panic" "@compileError"))

[
  (call_expression)
  (builtin_function)
  (field_expression)
  (index_expression)
  (dereference_expression)
] @proof.unstable

(error_union_type !error "!" ok: (_)) @logic.not
(parenthesized_expression) @logic.group
(binary_expression operator: "and") @logic.and
(binary_expression operator: "or") @logic.or
(binary_expression
  left: _ @proof.operand
  operator: ["==" "!="]
  right: _ @proof.operand) @logic.relation

; Zig container-level const and var are namespace declarations. Only pub var gives importers
; write access to the binding, including a binding that is stored separately for each thread.
(variable_declaration
  "pub"
  "var") @finding.public-static-field

; A public constant can still expose writable slots. Capture the view's type, rather than a
; nested pointee, so []*const T is writable while []const *const T is not.
(variable_declaration
  "pub" "const"
  type: [
    (slice_type) @array-exposure.view
    (pointer_type (array_type)) @array-exposure.view
    (nullable_type [
      (slice_type) @array-exposure.view
      (pointer_type (array_type)) @array-exposure.view
    ])
  ]) @finding.public-static-array

((variable_declaration
   "pub" "const"
   (identifier)
   .
   "="
   .
   (builtin_function
     (builtin_identifier) @_cast
     (arguments . [
       (slice_type) @array-exposure.view
       (pointer_type (array_type)) @array-exposure.view
       (nullable_type [
         (slice_type) @array-exposure.view
         (pointer_type (array_type)) @array-exposure.view
       ])
     ]))) @finding.public-static-array
 (#eq? @_cast "@as"))

[
  (slice_type "const")
  (pointer_type "const")
] @array-exposure.readonly

; With no type annotation, verify that the referent is a mutable array in this namespace.
(variable_declaration
  "pub" "const"
  (identifier)
  .
  "="
  .
  [
    (unary_expression operator: "&" argument: (identifier) @array-exposure.reference)
    (index_expression object: (identifier) @array-exposure.reference index: (range_expression))
  ]) @finding.public-static-array

(variable_declaration
  "var"
  .
  (identifier) @array-exposure.storage
  type: (array_type))


(variable_declaration
  "var"
  .
  (identifier) @array-exposure.storage
  .
  "="
  .
  (struct_initializer (array_type)))

; Zig requires a non-void result to be explicitly assigned to the discard target.
((variable_declaration
  (identifier) @_future_discard
  "="
  .
  [
    (call_expression function: (_) @statement.call) @call.discarded
    (try_expression (call_expression function: (_) @statement.call) @call.discarded)
  ])
  (#eq? @_future_discard "_"))

; An empty critical section takes and immediately releases the same lock with the same Io.
; A deferred release qualifies only at the end of the block. The caller checks the receiver type.
((block
  (expression_statement [
    (call_expression
      function: (field_expression object: (identifier) @_lock_receiver member: (identifier) @_lock_take)
      arguments: (arguments . (identifier) @_lock_io .)) @finding.empty-synchronized
    (try_expression
     (call_expression
      function: (field_expression object: (identifier) @_lock_receiver member: (identifier) @_lock_take)
      arguments: (arguments . (identifier) @_lock_io .)) @finding.empty-synchronized)
  ])
  .
  (comment)*
  .
  (expression_statement (call_expression
      function: (field_expression object: (identifier) @_release_receiver member: (identifier) @_lock_release)
      arguments: (arguments . (identifier) @_release_io .))))
  (#eq? @_lock_receiver @_release_receiver)
  (#eq? @_lock_io @_release_io)
  (#any-of? @_lock_take "lock" "lockUncancelable")
  (#eq? @_lock_release "unlock"))

((block
  (expression_statement [
    (call_expression
      function: (field_expression object: (identifier) @_lock_receiver member: (identifier) @_lock_take)
      arguments: (arguments . (identifier) @_lock_io .)) @finding.empty-synchronized
    (try_expression
     (call_expression
      function: (field_expression object: (identifier) @_lock_receiver member: (identifier) @_lock_take)
      arguments: (arguments . (identifier) @_lock_io .)) @finding.empty-synchronized)
  ])
  .
  (comment)*
  .
  (defer_statement
    (expression_statement (call_expression
      function: (field_expression object: (identifier) @_release_receiver member: (identifier) @_lock_release)
      arguments: (arguments . (identifier) @_release_io .))))
  .)
  (#eq? @_lock_receiver @_release_receiver)
  (#eq? @_lock_io @_release_io)
  (#any-of? @_lock_take "lock" "lockUncancelable")
  (#eq? @_lock_release "unlock"))

((block
  (expression_statement [
    (call_expression
      function: (field_expression object: (identifier) @_lock_receiver member: (identifier) @_lock_take)
      arguments: (arguments . (identifier) @_lock_io .)) @finding.empty-synchronized
    (try_expression
     (call_expression
      function: (field_expression object: (identifier) @_lock_receiver member: (identifier) @_lock_take)
      arguments: (arguments . (identifier) @_lock_io .)) @finding.empty-synchronized)
  ])
  .
  (comment)*
  .
  (expression_statement (call_expression
      function: (field_expression object: (identifier) @_release_receiver member: (identifier) @_lock_release)
      arguments: (arguments . (identifier) @_release_io .))))
  (#eq? @_lock_receiver @_release_receiver)
  (#eq? @_lock_io @_release_io)
  (#any-of? @_lock_take "lockShared" "lockSharedUncancelable")
  (#eq? @_lock_release "unlockShared"))

((block
  (expression_statement [
    (call_expression
      function: (field_expression object: (identifier) @_lock_receiver member: (identifier) @_lock_take)
      arguments: (arguments . (identifier) @_lock_io .)) @finding.empty-synchronized
    (try_expression
     (call_expression
      function: (field_expression object: (identifier) @_lock_receiver member: (identifier) @_lock_take)
      arguments: (arguments . (identifier) @_lock_io .)) @finding.empty-synchronized)
  ])
  .
  (comment)*
  .
  (defer_statement
    (expression_statement (call_expression
      function: (field_expression object: (identifier) @_release_receiver member: (identifier) @_lock_release)
      arguments: (arguments . (identifier) @_release_io .))))
  .)
  (#eq? @_lock_receiver @_release_receiver)
  (#eq? @_lock_io @_release_io)
  (#any-of? @_lock_take "lockShared" "lockSharedUncancelable")
  (#eq? @_lock_release "unlockShared"))

; A Zig byte seed written as a fixed broadcast, for example @splat(0).
((builtin_function
  (builtin_identifier) @_seed_bytes
  (arguments . (integer) .)) @literal.fixed_bytes
  (#eq? @_seed_bytes "@splat"))

; An actual formatting substitution, not allocating a copy of a statement with no arguments.
((call_expression
  function: (_) @_sql_formatter
  arguments: (arguments
    . (_) . (_)
    . (anonymous_struct_initializer (initializer_list (_) )))) @sql.format
  (#any-of? @_sql_formatter "std.fmt.allocPrint" "std.fmt.allocPrintSentinel" "std.fmt.bufPrint" "std.fmt.bufPrintZ"))

(variable_declaration
  "const" . (identifier) @sql.binding
  "=" . (_) @sql.initializer)

; Only the command slot is parsed as shell source. Later argv entries to sh -c are data.

((call_expression
  function: (_) @_launcher
  arguments: (arguments
    (anonymous_struct_initializer
      (initializer_list
        (assignment_expression
          left: (field_expression member: (identifier) @_argv)
          right: (unary_expression operator: "&"
            argument: (anonymous_struct_initializer
              (initializer_list
                . (string) @_shell
                . (string) @_switch
                . (_) @finding.shell-command))))))))
  (#any-of? @_launcher "std.process.run" "std.process.spawn" "std.process.spawnPath")
  (#eq? @_argv "argv")
  (#any-of? @_shell "\"sh\"" "\"/bin/sh\"" "\"/usr/bin/sh\"" "\"bash\"" "\"/bin/bash\"" "\"/usr/bin/bash\"" "\"zsh\"" "\"/bin/zsh\"" "\"dash\"" "\"ksh\"" "\"fish\"")
  (#any-of? @_switch "\"-c\"" "\"-lc\"" "\"-ec\"" "\"-xc\"")
  (#not-kind-eq? @finding.shell-command "string" "multiline_string"))

((call_expression
  function: (_) @_launcher
  arguments: (arguments
    (anonymous_struct_initializer
      (initializer_list
        (assignment_expression
          left: (field_expression member: (identifier) @_argv)
          right: (unary_expression operator: "&"
            argument: (anonymous_struct_initializer
              (initializer_list
                . (string) @_shell
                . (string) @_switch
                . (_) @finding.shell-command))))))))
  (#any-of? @_launcher "std.process.run" "std.process.spawn" "std.process.spawnPath")
  (#eq? @_argv "argv")
  (#any-of? @_shell "\"cmd\"" "\"cmd.exe\"" "\"CMD\"" "\"CMD.EXE\"")
  (#any-of? @_switch "\"/C\"" "\"/c\"" "\"/K\"" "\"/k\"")
  (#not-kind-eq? @finding.shell-command "string" "multiline_string"))

((call_expression
  function: (_) @_launcher
  arguments: (arguments
    (anonymous_struct_initializer
      (initializer_list
        (assignment_expression
          left: (field_expression member: (identifier) @_argv)
          right: (unary_expression operator: "&"
            argument: (anonymous_struct_initializer
              (initializer_list
                . (string) @_shell
                . (string) @_switch
                . (_) @finding.shell-command))))))))
  (#any-of? @_launcher "std.process.run" "std.process.spawn" "std.process.spawnPath")
  (#eq? @_argv "argv")
  (#any-of? @_shell "\"powershell\"" "\"powershell.exe\"" "\"pwsh\"" "\"pwsh.exe\"")
  (#any-of? @_switch "\"-Command\"" "\"-command\"" "\"-c\"" "\"-EncodedCommand\"" "\"-encodedcommand\"")
  (#not-kind-eq? @finding.shell-command "string" "multiline_string"))

; The TLS client documents both unauthenticated certificate modes and a disabled host check.
((call_expression
  function: (_) @_tls_client
  arguments: (arguments
    . (_) . (_)
    . (anonymous_struct_initializer
      (initializer_list
        (assignment_expression
          left: (field_expression member: (identifier) @_verification)
          right: (_) @finding.tls-verification-disabled)))))
  (#eq? @_tls_client "std.crypto.tls.Client.init")
  (#any-of? @_verification "host" "ca")
  (#any-of? @finding.tls-verification-disabled ".no_verification" ".self_signed"))

((anonymous_struct_initializer
  (initializer_list
    (assignment_expression
      left: (field_expression member: (identifier) @_fetch_location)
      right: (anonymous_struct_initializer
        (initializer_list
          (assignment_expression
            left: (field_expression member: (identifier) @_fetch_target)
            right: (_) @http.destination))))))
  (#eq? @_fetch_location "location")
  (#any-of? @_fetch_target "url" "uri"))

; Capture each header separately so header names and values never cross-pair.
((anonymous_struct_initializer
  (initializer_list
    (assignment_expression
      left: (field_expression member: (identifier) @_header_list)
      right: (unary_expression operator: "&"
        argument: (anonymous_struct_initializer
          (initializer_list
             (anonymous_struct_initializer) @http.header_item))))))
  (#any-of? @_header_list "extra_headers" "privileged_headers"))

((assignment_expression
  left: (field_expression member: (identifier) @_header_property)
  right: (string) @http.header_name)
  (#eq? @_header_property "name"))

((assignment_expression
  left: (field_expression member: (identifier) @_header_property)
  right: (_) @http.header_value)
  (#eq? @_header_property "value"))

((anonymous_struct_initializer
  (initializer_list
    (assignment_expression
      left: (field_expression member: (identifier) @_http_status)
      right: (_) @_redirect_status))) @http.redirect_options
  (#eq? @_http_status "status")
  (#any-of? @_redirect_status ".moved_permanently" ".found" ".see_other" ".temporary_redirect" ".permanent_redirect"))

; Zig passes callbacks as function names or pointers. Only a branch whose selector reads a
; declared argument proves the callback is routing by what it was called with.
((function_declaration
  name: (identifier) @double.named
  (parameters (parameter name: (identifier) @_double_input))
  body: (block
    [
      (if_statement condition: [
        (identifier) @_double_selector
        (binary_expression left: (identifier) @_double_selector)
        (binary_expression right: (identifier) @_double_selector)
      ]) @double.branch
      (expression_statement
        (return_expression
          [
            (if_expression condition: [
              (identifier) @_double_selector
              (binary_expression left: (identifier) @_double_selector)
              (binary_expression right: (identifier) @_double_selector)
            ]) @double.branch
            (switch_expression . (identifier) @_double_selector) @double.branch
          ]))
    ])) @double.behaviour
  (#eq? @_double_input @_double_selector))

(unary_expression operator: "&" argument: (identifier) @double.reference)

; Inline Zig fields don't indirect. Tie a loop element back to a named aggregate and prove
; that the first member read has a pointer type before diagnosing a chain.
(for_statement
  (payload . (identifier) @layout.loop_binding))

(parameter
  name: (identifier) @layout.sequence_parameter
  type: [
    (slice_type (identifier) @layout.element_type)
    (array_type (identifier) @layout.element_type)
  ])

(variable_declaration
  "const" . (identifier) @layout.sequence_local
  type: [
    (slice_type (identifier) @layout.element_type)
    (array_type (identifier) @layout.element_type)
  ])

(variable_declaration
  "const" . (identifier) @layout.named_aggregate
  "=" . (struct_declaration) @layout.aggregate)

(container_field
  name: (identifier) @layout.pointer_field
  type: (pointer_type))

; No operation can change the bare binding between an assertion and its forced unwrap.

((block
  (expression_statement
    (call_expression
      function: (_) @_assert_optional
      arguments: (arguments
        . [
          (binary_expression left: (identifier) @_optional operator: "!=" right: "null")
          (binary_expression left: "null" operator: "!=" right: (identifier) @_optional)
        ] .))) @finding.redundant-null-check
  . (comment)* .
  [
    (variable_declaration
      "=" . (null_coercion_expression . (identifier) @_unwrapped .) @_force_unwrap)
    (expression_statement
      (return_expression (null_coercion_expression . (identifier) @_unwrapped .) @_force_unwrap))
  ])
  (#eq? @_assert_optional "std.debug.assert")
  (#eq? @_optional @_unwrapped)
  (#any-suffix? @_force_unwrap ".?"))

((block
  [
    (variable_declaration
      "=" . (null_coercion_expression . (identifier) @_unwrapped .) @_force_unwrap)
    (expression_statement
      (return_expression (null_coercion_expression . (identifier) @_unwrapped .) @_force_unwrap))
  ]
  . (comment)* .
  (expression_statement
    (call_expression
      function: (_) @_assert_optional
      arguments: (arguments
        . [
          (binary_expression left: (identifier) @_optional operator: "!=" right: "null")
          (binary_expression left: "null" operator: "!=" right: (identifier) @_optional)
        ] .))) @finding.redundant-null-check)
  (#eq? @_assert_optional "std.debug.assert")
  (#eq? @_optional @_unwrapped)
  (#any-suffix? @_force_unwrap ".?"))
