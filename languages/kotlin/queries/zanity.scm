; The grammar gives its nodes few fields, so names and arguments are found by position.

(object_declaration) @class.outer

[
  (function_declaration)
  (anonymous_function)
  (lambda_literal)
] @function.outer

; A function's name is its one direct identifier; its receiver and return type are types.
(function_declaration
  (simple_identifier) @function.name)

(function_declaration
  (function_value_parameters
    (parameter) @function.parameter))

(function_declaration
  receiver: (receiver_type)) @function.receiver

(anonymous_function
  (function_value_parameters
    (parameter) @function.parameter))

; A parameter's name is its identifier, which comes before its type.
(function_value_parameters
  (parameter
    .
    (simple_identifier) @parameter.name))

(function_value_parameters
  (parameter
    ":"
    .
    (_) @parameter.type))

(function_value_parameters
  "="
  .
  (_) @parameter.default)

(function_value_parameters
  (parameter_modifiers
    (parameter_modifier) @_modifier)
  .
  (parameter
    ":"
    .
    (_) @parameter.variadic)
  (#eq? @_modifier "vararg"))

; A body that is one call, returned or not, in braces or after `=`.
((function_declaration
  (modifiers
    [
      (member_modifier)
      (platform_modifier)
    ] @_member)?
  (function_body
    (statements
      .
      [
        (call_expression)
        (jump_expression
          "return"
          .
          (call_expression))
      ]
      .))) @function.passthrough
  (#not-any-of? @_member "override" "actual"))

((function_declaration
  (modifiers
    [
      (member_modifier)
      (platform_modifier)
    ] @_member)?
  (function_body
    "="
    .
    (call_expression))) @function.passthrough
  (#not-any-of? @_member "override" "actual"))

; A call. Kotlin writes a constructor call the same way, and indexing, `items[i]`, is its own node.
(call_expression) @call.outer

(call_expression
  .
  (_) @call.callee)

(call_expression
  .
  (simple_identifier) @call.name)

(call_expression
  .
  (navigation_expression
    (_) @call.receiver
    .
    (navigation_suffix
      (simple_identifier) @call.name)))

; A named argument, `retries = 3`, is its value; a trailing lambda is an argument too.
(call_expression
  (call_suffix
    (value_arguments
      (value_argument
        (_) @call.argument .))))

(call_expression
  (call_suffix
    (annotated_lambda
      (lambda_literal) @call.argument)))

[
  (while_statement)
  (do_while_statement)
  (for_statement)
] @loop.outer

(while_statement
  "("
  .
  (_) @loop.condition
  .
  ")")

(do_while_statement
  "while"
  "("
  .
  (_) @loop.condition
  .
  ")")

(for_statement
  "in"
  .
  (_) @loop.iterable)

((boolean_literal) @literal.true
  (#eq? @literal.true "true"))

((boolean_literal) @literal.falsy
  (#eq? @literal.falsy "false"))

(null_literal) @literal.falsy

(null_literal) @literal.none

((integer_literal) @literal.falsy
  (#eq? @literal.falsy "0"))

[
  (integer_literal)
  (long_literal)
  (unsigned_literal)
  (hex_literal)
  (bin_literal)
  (real_literal)
  (boolean_literal)
  (character_literal)
  (null_literal)
] @literal.constant

(string_literal) @literal.string

(collection_literal) @literal.collection

[
  (simple_identifier)
  (navigation_expression)
] @expression.path

; A string with `$name` or `${value}` in it is built at runtime, as is one joined with `+`.
(string_literal
  [
    (interpolated_identifier)
    (interpolated_expression)
  ]) @string.built @string.format

(additive_expression
  "+") @string.built

(additive_expression
  "-") @arith.difference

(catch_block
  "{"
  .
  "}") @catch.swallowed

; The message of a thrown exception, for the error-message rules.
(jump_expression
  "throw"
  .
  (call_expression
    (call_suffix
      (value_arguments
        .
        (value_argument
          (string_literal) @error.message)))))

; What an assignment or increment writes to, so an expression that reads it is known to change.
[
  (assignment
    (directly_assignable_expression) @write.target)
  (postfix_expression
    (_) @write.target
    [
      "++"
      "--"
    ])
  (prefix_expression
    [
      "++"
      "--"
    ]
    (_) @write.target)
]

; Statements that leave the block they are in, so code holding one can't move into a function.
(jump_expression) @flow.exit

; Methods whose parameters something else decides, for dead-parameter: overrides, the methods a
; class lets others override, and an interface's members.
((function_declaration
  (modifiers
    [
      (member_modifier)
      (platform_modifier)
    ] @_override)) @method.override
  (#any-of? @_override "override" "actual"))

((function_declaration
  (modifiers
    (inheritance_modifier) @_open)) @method.override
  (#any-of? @_open "open" "abstract"))

(class_declaration
  "interface"
  (class_body
    (function_declaration) @method.override))

; A test: a function with JUnit's or kotlin.test's @Test, however its annotation is qualified, or
; Kotest's `test("name") { }` and `it("name") { }`.
((function_declaration
  (modifiers
    (annotation
      [
        (user_type
          (type_identifier) @_test
          .)
        (constructor_invocation
          (user_type
            (type_identifier) @_test
            .))
      ]))
  (simple_identifier) @test.name) @test.outer
  (#eq? @_test "Test"))

((call_expression
  .
  (simple_identifier) @_test
  (call_suffix
    (value_arguments
      .
      (value_argument
        (string_literal) @test.name
        .)
      .)
    (annotated_lambda))) @test.outer
  (#any-of? @_test "test" "it"))

; A test turned off: JUnit's @Disabled, or @Ignore.
((annotation
  [
    (user_type
      (type_identifier) @_disabled
      .)
    (constructor_invocation
      (user_type
        (type_identifier) @_disabled
        .))
  ]) @finding.skipped-test
  (#any-of? @_disabled "Disabled" "Ignore"))

; A check a test makes through JUnit, kotlin.test or AssertJ, or Kotest's infix matchers, so a
; test's checks can be counted.
((call_expression
  .
  [
    (simple_identifier) @_check
    (navigation_expression
      (navigation_suffix
        (simple_identifier) @_check)
      .)
  ]) @test.check
  (#any-of? @_check "assertEquals" "assertNotEquals" "assertTrue" "assertFalse" "assertNull" "assertNotNull" "assertSame" "assertNotSame" "assertContentEquals" "assertArrayEquals" "assertIterableEquals" "assertIs" "assertIsNot" "assertFails" "assertFailsWith" "assertThrows" "assertDoesNotThrow" "assertAll" "assertThat" "assertContains" "assertEquivalent" "fail" "expect"))

((infix_expression
  .
  (_)
  .
  (simple_identifier) @_check) @test.check
  (#any-of? @_check "shouldBe" "shouldNotBe" "shouldBeEqualTo" "shouldBeGreaterThan" "shouldBeLessThan" "shouldContain" "shouldNotContain" "shouldHaveSize" "shouldBeSameInstanceAs" "shouldStartWith" "shouldEndWith" "shouldMatch" "shouldBeNull" "shouldNotBeNull" "shouldThrow"))

; Kotlin's assert runs only when assertions are on, so its condition is checked for side effects;
; require and check always run, so only their messages are read.
((call_expression
  .
  (simple_identifier) @_assert
  (call_suffix
    (value_arguments
      .
      (value_argument
        (_) @assertion.condition
        .)))) @assertion.outer
  (#eq? @_assert "assert"))

((call_expression
  .
  (simple_identifier) @_assert
  (call_suffix
    (value_arguments
      .
      (value_argument))
    (annotated_lambda
      (lambda_literal
        (statements
          .
          (string_literal) @assertion.message
          .))))) @assertion.outer
  (#any-of? @_assert "assert" "require" "check"))

((call_expression
  .
  (simple_identifier) @_assert
  (call_suffix
    (value_arguments
      .
      (value_argument)
      .))) @assertion.outer
  (#any-of? @_assert "require" "check"))

; Values checked by common test frameworks, for deterministic test-quality checks. Capture every
; argument: JUnit 4 puts the message first, JUnit 5 puts it last.
((call_expression
  .
  (simple_identifier) @_check
  (call_suffix
    (value_arguments
      .
      (value_argument
        (_) @test.value
        .)
      .))) @test.constant
  (#any-of? @_check "assertTrue" "assertFalse" "assertNull" "assertNotNull"))

((call_expression
  .
  (simple_identifier) @_check
  (call_suffix
    (value_arguments
      .
      (value_argument
        (_) @test.value
        .)
      .
      (value_argument
        (_) @test.value
        .)
      .))) @test.constant
  (#any-of? @_check "assertEquals" "assertNotEquals" "assertSame" "assertNotSame" "assertTrue" "assertFalse" "assertNull" "assertNotNull"))

((call_expression
  .
  (simple_identifier) @_check
  (call_suffix
    (value_arguments
      .
      (value_argument
        (_) @test.value
        .)
      .
      (value_argument
        (_) @test.value
        .)
      .
      (value_argument
        (_) @test.value
        .)
      .))) @test.constant
  (#any-of? @_check "assertEquals" "assertNotEquals" "assertSame" "assertNotSame"))

[
  (if_expression)
  (when_expression)
  (for_statement)
  (while_statement)
  (do_while_statement)
  (try_expression)
] @control.outer

; Bytes written out in the source: Kotlin's zeroed `ByteArray(16)`, `byteArrayOf(1, 2, 3)` whose
; first and last elements are literals, and a literal string converted to bytes.
((call_expression
  .
  (simple_identifier) @_fixed_array
  (call_suffix
    (value_arguments
      .
      (value_argument
        [
          (integer_literal)
          (hex_literal)
          (bin_literal)
        ])
      .)
    .)) @literal.fixed_bytes
  (#eq? @_fixed_array "ByteArray"))

((call_expression
  .
  (simple_identifier) @_fixed_array
  (call_suffix
    (value_arguments
      .
      (value_argument
        [
          (integer_literal)
          (hex_literal)
          (bin_literal)
          (call_expression
            (navigation_expression
              [
                (integer_literal)
                (hex_literal)
                (bin_literal)
              ]))
        ])
      .))) @literal.fixed_bytes
  (#eq? @_fixed_array "byteArrayOf"))

((call_expression
  .
  (simple_identifier) @_fixed_array
  (call_suffix
    (value_arguments
      .
      (value_argument
        [
          (integer_literal)
          (hex_literal)
          (bin_literal)
          (call_expression
            (navigation_expression
              [
                (integer_literal)
                (hex_literal)
                (bin_literal)
              ]))
        ])
      (value_argument
        [
          (integer_literal)
          (hex_literal)
          (bin_literal)
          (call_expression
            (navigation_expression
              [
                (integer_literal)
                (hex_literal)
                (bin_literal)
              ]))
        ])
      .))) @literal.fixed_bytes
  (#eq? @_fixed_array "byteArrayOf"))

((call_expression
  (navigation_expression
    (string_literal
      .
      (string_content)
      .)
    (navigation_suffix
      (simple_identifier) @_to_bytes))) @literal.fixed_bytes
  (#any-of? @_to_bytes "toByteArray" "encodeToByteArray"))

; A `val x = ...` or `var x: T = ...` property, in a body, a class or at top level; a delegate has no `=`.
(property_declaration
  (variable_declaration
    .
    (simple_identifier) @assignment.lhs)
  "="
  .
  (_) @assignment.rhs) @assignment.outer

; A plain `x = ...` or `this.x = ...`; `+=` and its kin are not captured.
(assignment
  (directly_assignable_expression) @assignment.lhs
  .
  "="
  .
  (_) @assignment.rhs) @assignment.outer

; `$name` in a string is a use of that name.
(interpolated_identifier) @expression.path

; CWE-295: a trust manager whose server check does nothing.
((function_declaration
  (simple_identifier) @_name
  (function_body
    "{"
    .
    "}")) @finding.tls-verification-disabled
  (#eq? @_name "checkServerTrusted"))

; CWE-295: a hostname verifier that accepts every host, `HostnameVerifier { _, _ -> true }`.
((call_expression
  .
  (simple_identifier) @_verifier
  (call_suffix
    (annotated_lambda
      (lambda_literal
        (statements
          .
          (boolean_literal) @_accepts
          .))))) @finding.tls-verification-disabled
  (#eq? @_verifier "HostnameVerifier")
  (#eq? @_accepts "true"))

; CWE-295: `.hostnameVerifier { _, _ -> true }`.
((call_expression
  .
  (navigation_expression
    (navigation_suffix
      (simple_identifier) @_setter))
  (call_suffix
    (annotated_lambda
      (lambda_literal
        (statements
          .
          (boolean_literal) @_accepts
          .))))) @finding.tls-verification-disabled
  (#eq? @_setter "hostnameVerifier")
  (#eq? @_accepts "true"))

; CWE-295: Apache HttpClient strategies that trust every certificate or host.
((call_expression
  .
  (simple_identifier) @_strategy) @finding.tls-verification-disabled
  (#eq? @_strategy "TrustAllStrategy"))

((navigation_expression
  .
  (simple_identifier) @_verifier
  (navigation_suffix
    (simple_identifier) @_member)) @finding.tls-verification-disabled
  (#eq? @_verifier "NoopHostnameVerifier")
  (#eq? @_member "INSTANCE"))

[
  (simple_identifier)
  (type_identifier)
] @reference.name

([
  (source_file
    [
      (function_declaration
        (modifiers
          (visibility_modifier) @_visibility)?)
      (class_declaration
        (modifiers
          (visibility_modifier) @_visibility)?)
      (object_declaration
        (modifiers
          (visibility_modifier) @_visibility)?)
    ] @visibility.public)
  (class_body
    [
      (function_declaration
        (modifiers
          (visibility_modifier) @_visibility)?)
      (class_declaration
        (modifiers
          (visibility_modifier) @_visibility)?)
      (object_declaration
        (modifiers
          (visibility_modifier) @_visibility)?)
    ] @visibility.public)
  (enum_class_body
    [
      (function_declaration
        (modifiers
          (visibility_modifier) @_visibility)?)
      (class_declaration
        (modifiers
          (visibility_modifier) @_visibility)?)
      (object_declaration
        (modifiers
          (visibility_modifier) @_visibility)?)
    ] @visibility.public)
]
  (#not-any-of? @_visibility "private" "internal"))

; An `else if` continues its chain, so it adds no level of nesting.
(if_expression
  alternative: (control_structure_body
    .
    (if_expression) @control.chain
    .))

; EXT-VERIFY-004: an annotation that turns a compiler or analyser check off.
((annotation
  [
    (user_type
      (type_identifier) @_lint_off
      .)
    (constructor_invocation
      (user_type
        (type_identifier) @_lint_off
        .))
  ]) @finding.relaxed-check
  (#any-of? @_lint_off "Suppress" "SuppressWarnings" "SuppressLint"))

((file_annotation
  [
    (user_type
      (type_identifier) @_lint_off
      .)
    (constructor_invocation
      (user_type
        (type_identifier) @_lint_off
        .))
  ]) @finding.relaxed-check
  (#any-of? @_lint_off "Suppress" "SuppressWarnings" "SuppressLint"))

; A function a web framework calls for a route, as Spring's @GetMapping registers it.
((function_declaration
  (modifiers
    (annotation
      [
        (user_type
          (type_identifier) @_route
          .)
        (constructor_invocation
          (user_type
            (type_identifier) @_route
            .))
      ]))) @route.handler
  (#any-of? @_route "GetMapping" "PostMapping" "PutMapping" "PatchMapping" "DeleteMapping" "RequestMapping"))

; A function OpenTelemetry's @WithSpan traces, starting a span for each call.
((function_declaration
  (modifiers
    (annotation
      [
        (user_type
          (type_identifier) @_span
          .)
        (constructor_invocation
          (user_type
            (type_identifier) @_span
            .))
      ]))) @span.start
  (#eq? @_span "WithSpan"))

; A function passed to a call, which runs it: a request handler when the call registers a route.
(call_expression
  (call_suffix
    (annotated_lambda
      (lambda_literal) @call.handler)))

; Fields and enum members, whose names the vocabulary checks read.
(class_body
  (property_declaration
    (variable_declaration
      (simple_identifier) @field.name)))

(class_parameter
  (binding_pattern_kind)
  (simple_identifier) @field.name)

(enum_entry
  (simple_identifier) @field.name)

(function_declaration
  receiver: (receiver_type)) @member.field

((function_declaration
  (modifiers
    [
      (member_modifier)
      (platform_modifier)
    ] @_platform)) @member.field
  (#any-of? @_platform "override" "actual" "expect"))

(_
  (modifiers
    (annotation))) @visibility.public

(companion_object) @visibility.public

(class_declaration
  (class_body
    [
      (function_declaration
        (modifiers
          (annotation)))
      (class_declaration
        (modifiers
          (annotation)))
    ])) @visibility.public
