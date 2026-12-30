; Functions: `fn total(o: Order) -> u64 { ... }`, or a body after `=`.
(fn_item
  name: (identifier) @function.name
  .
  [
    (type_parameters)
    (parameters)
  ]
  body: (_))

(fn_item
  parameters: (parameters
    (parameter
      name: (identifier) @function.parameter @parameter.name
      type: (_) @parameter.type))
  body: (_))

; A body that only stops the program is unfinished, not a wrapper, and an implementation of a
; trait or a service forwards because its signature is fixed.
((fn_item
  body: [
    (block
      .
      (statement
        [
          (call_expr
            function: (_) @_forwarded)
          (question_expr
            .
            (call_expr
              function: (_) @_forwarded))
          (return_expr
            .
            (call_expr
              function: (_) @_forwarded))
        ])
      .)
    (call_expr
      function: (_) @_forwarded)
    (question_expr
      .
      (call_expr
        function: (_) @_forwarded))
  ]) @function.passthrough
  (#not-any-of? @_forwarded "todo" "trap" "panic" "unreachable")
  (#not-has-ancestor? @function.passthrough impl_item layer_item trait_item))

; A function named for a type belongs to it, as `total` does in `fn Order.total(o: Order)`.
((fn_item
  name: (identifier) @_owner
  .
  name: "."
  .
  name: (identifier)
  .
  [
    (type_parameters)
    (parameters)
  ]) @function.method
  (#any-prefix? @_owner "A" "B" "C" "D" "E" "F" "G" "H" "I" "J" "K" "L" "M" "N" "O" "P" "Q" "R" "S" "T" "U" "V" "W" "X" "Y" "Z"))

[
  (impl_item
    (fn_item) @function.method)
  (trait_item
    (fn_item) @function.method)
  (service_item
    (fn_item) @function.method)
  (layer_item
    (fn_item) @function.method)
]

; Calls: `f(x)`, `order.total()`, `Vec<u64>.new()` and `names.each { name => ... }`.
[
  (call_expr
    function: (_) @call.callee)
  (generic_call_expr
    function: (_) @call.callee)
  (call_block_expr
    function: [
      (member_expr)
      (applied_member_expr)
      (path)
    ] @call.callee)
]

[
  (call_expr
    function: (path
      .
      (path_segment
        name: (identifier) @call.name)
      .))
  (generic_call_expr
    function: (path
      .
      (path_segment
        name: (identifier) @call.name)
      .))
]

[
  (call_expr
    function: (member_expr
      object: (_) @call.receiver
      property: (identifier) @call.name))
  (call_expr
    function: (applied_member_expr
      object: (_) @call.receiver
      property: (identifier) @call.name))
  (generic_call_expr
    function: (member_expr
      object: (_) @call.receiver
      property: (identifier) @call.name))
  (call_block_expr
    function: (member_expr
      object: (_) @call.receiver
      property: (identifier) @call.name))
  (call_block_expr
    function: (applied_member_expr
      object: (_) @call.receiver
      property: (identifier) @call.name))
]

(argument
  value: (_) @call.argument)

; A closure passed to a call, which runs it.
(argument
  value: (closure) @call.handler)

; Loops. `loop` has no condition: only a break leaves it.
(while_expr
  condition: (_) @loop.condition)

(for_expr
  iterable: (_) @loop.iterable)

((boolean) @_true @literal.true
  (#eq? @_true "true"))

; Assertions. An assert shows the values it compared, so it takes no message.
(assert_expr
  (_) @assertion.condition) @assertion.outer

; `requires xs.len > 0` is checked on every call.
(requires_clause
  (_) @assertion.condition) @assertion.outer

; Assignments and declarations that bind one name to one value.
(let_statement
  pattern: (path
    .
    (path_segment)
    .) @assignment.lhs
  value: (_) @assignment.rhs) @assignment.outer

(assignment_expr
  left: (_) @assignment.lhs
  "="
  right: (_) @assignment.rhs) @assignment.outer

(const_item
  name: (identifier) @assignment.lhs
  .
  ":"
  value: (_) @assignment.rhs) @assignment.outer

(let_statement
  pattern: (path
    .
    (path_segment)
    .) @value.binding)

; Literals
[
  (number)
  (string)
  (raw_string)
  (block_string)
  (bytes_string)
  (char)
  (boolean)
] @literal.constant

((boolean) @_false @literal.falsy
  (#eq? @_false "false"))

((number) @_zero @literal.falsy @integer.zero
  (#any-of? @_zero "0" "0x0" "0b0" "0o0" "0u8" "0u16" "0u32" "0u64" "0i8" "0i16" "0i32" "0i64"))

((implicit_variant
  (identifier) @_none) @literal.falsy @literal.none
  (#eq? @_none "None"))

(list_expr) @literal.collection

[
  (string)
  (raw_string)
  (block_string)
] @literal.string

; A string that holds `$name` or `${...}` is built when it runs. A tagged one, sql"... $id",
; hands its values over separately.
((string
  [
    (interpolation_name)
    (interpolation_expression)
  ]) @string.built @string.format)

; Bytes written out in the source, as a fixed salt, key or nonce is: b"salt" or [1, 2, 3].
(bytes_string) @literal.fixed_bytes

(list_expr
  .
  (number)) @literal.fixed_bytes

((repeat_expr
  .
  (number)) @literal.fixed_bytes)

; Names and field accesses, for rules that look at the values an expression reads.
(path) @expression.path

(member_expr) @expression.path

(interpolation_name
  (identifier) @expression.path)

; A variant such as `.Ed25519` chooses a value where it is passed, stored or returned. As a match
; arm's pattern it only names one.
[
  (argument
    value: (implicit_variant) @expression.path)
  (field_initializer
    value: (implicit_variant) @expression.path)
  (let_statement
    value: (implicit_variant) @expression.path)
  (assignment_expr
    right: (implicit_variant) @expression.path)
  (return_expr
    (implicit_variant) @expression.path)
]

; An element read with a constant or a name, so a message can show `items[i]` rather than all
; of `items`.
(index_expr
  object: [
    (path)
    (member_expr)
  ]
  index: [
    (path)
    (number)
    (member_expr)
  ]) @expression.path

; Code that may not run when the expression around it does, so reading it again in a message
; could fail where the expression did not.
(binary_expr
  [
    "&&"
    "||"
  ]
  right: (_) @expression.conditional)

[
  (if_expr)
  (match_expr)
] @expression.conditional

; `x is .Some(_)`, or not `.None`, says that x holds a value.
((binary_expr
  left: (_) @compare.subject
  "is"
  right: (call_expr
    function: (implicit_variant
      (identifier) @_some)
    (argument
      value: (_) @_any))) @compare.not_null
  (#eq? @_some "Some")
  (#eq? @_any "_"))

((binary_expr
  left: (_) @compare.subject
  "!="
  right: (implicit_variant
    (identifier) @_none)) @compare.not_null
  (#eq? @_none "None"))

((call_expr
  function: (member_expr
    object: (_) @compare.subject
    property: (identifier) @_some)
  .
  "("
  .
  ")") @compare.not_null
  (#eq? @_some "is_some"))

(binary_expr
  left: (_) @compare.subject
  "=="
  right: (_) @compare.value) @compare.equal

; Every length is unsigned, so checking that `xs.len()` is at least zero proves nothing.
((binary_expr
  left: (_) @compare.subject
  ">="
  right: (number) @_zero) @compare.non_negative
  (#any-of? @_zero "0" "0u64"))

((binary_expr
  left: (number) @_zero
  "<="
  right: (_) @compare.subject) @compare.non_negative
  (#any-of? @_zero "0" "0u64"))

((call_expr
  function: (member_expr
    property: (identifier) @_length) @length.receiver @length.source
  .
  "("
  .
  ")") @length.read
  (#any-of? @_length "len" "cap"))

((member_expr
  object: (_) @length.receiver @length.source
  property: (identifier) @_length) @length.read
  (#eq? @_length "len"))

; A failure thrown away: `let _ = try save()`, `try save()` as a statement of its own, and a catch
; arm for every failure that does nothing. A deferred cleanup has nobody to report to.
((block
  (statement
    (let_statement
      pattern: (path
        .
        (path_segment
          name: (identifier) @_dropped)
        .)
      value: (try_result_expr)) @catch.swallowed))
  (#eq? @_dropped "_")
  (#not-has-ancestor? @catch.swallowed defer_statement))

((block
  (statement
    (try_result_expr) @catch.swallowed)
  .
  [
    (line_comment)
    (doc_comment)
  ]*
  .
  (statement))
  (#not-has-ancestor? @catch.swallowed defer_statement))

((catch_arm
  pattern: (path
    .
    (path_segment
      name: (identifier) @_every)
    .)
  value: (block) @_body) @catch.swallowed
  (#eq? @_every "_")
  (#empty? @_body))

; A function named as an error handler whose body is empty drops every error passed to it.
((fn_item
  name: (identifier) @_handler
  .
  (parameters)
  body: (block) @_body) @catch.swallowed
  (#empty? @_body)
  (#any-word? @_handler "except" "exception" "catch" "rescue" "error" "err")
  (#not-any-prefix? @_handler "write"))

; Tests: `test "adds two numbers" { ... }`, and properties checked over generated values.
(test_item
  name: (string) @test.name) @test.outer

; What a test provides in place of the machine's own services, for a block or for all of it.
(provide_expr
  "provide"
  [
    (path)
    (member_expr)
    (call_expr)
    (generic_call_expr)
    (assignment_expr)
    (applied_expr)
    (construct_expr)
  ] @test.layer)

(test_item
  "provide"
  [
    (path)
    (member_expr)
    (call_expr)
    (generic_call_expr)
    (assignment_expr)
    (applied_expr)
    (construct_expr)
  ] @test.layer)

; A check a test makes through std.test, so a test's checks can be counted.
((call_expr
  function: (member_expr
    object: (_) @_test
    property: (identifier) @_check)) @test.check
  (#any-of? @_test "std.test" "std.r#test")
  (#any-of? @_check "assert_eq" "assert_eq_str" "assert_msg" "fail_msg" "expect_trap" "expect_trap_msg" "expect_trap_kind"))

; A test that accepts any failure, so it passes when the code fails for the wrong reason.
((assert_expr
  (binary_expr
    "is"
    right: (call_expr
      function: (implicit_variant
        (identifier) @_err)
      .
      (argument
        value: (_) @_any)
      .))) @finding.broad-expected-error
  (#eq? @_err "Err")
  (#eq? @_any "_")
  (#has-ancestor? @finding.broad-expected-error test_item))

((assert_expr
  (call_expr
    function: (member_expr
      property: (identifier) @_check)
    .
    "("
    .
    ")")) @finding.broad-expected-error
  (#eq? @_check "is_err")
  (#has-ancestor? @finding.broad-expected-error test_item))

; A test turned off, by its attribute or by its own first statement.
((test_item
  (attribute
    .
    (identifier) @_skip)
  name: (string) @finding.skipped-test)
  (#eq? @_skip "skip"))

((test_item
  body: (block
    (statement
      (call_expr
        function: (member_expr
          object: (_) @_test
          property: (identifier) @_skip)) @finding.skipped-test)))
  (#any-of? @_test "std.test" "std.r#test")
  (#eq? @_skip "skip"))

; Constant-only checks: capture both sides, never just the expected value. An assert's own
; condition is read as @assertion.condition.
((call_expr
  function: (member_expr
    object: (_) @_test
    property: (identifier) @_check)
  .
  (argument)
  .
  (argument
    value: (_) @test.value)
  .
  (argument
    value: (_) @test.value)
  .) @test.constant
  (#any-of? @_test "std.test" "std.r#test")
  (#any-of? @_check "assert_eq" "assert_eq_str"))

((call_expr
  function: (member_expr
    object: (_) @_test
    property: (identifier) @_check)
  .
  (argument
    value: (_) @test.value)) @test.constant
  (#any-of? @_test "std.test" "std.r#test")
  (#eq? @_check "assert_msg"))

; `let .Some(x) = f() else { assert false; return }` fails the test when the value is missing.
(let_statement
  otherwise: (block
    (statement
      (assert_expr) @test.constant)))

; `assert false` marks a point a test must not reach: after a call that has to fail, in the arm for
; a failure that shouldn't happen, or in a callback nothing should call.
((assert_expr
  (boolean) @_never) @test.constant
  (#eq? @_never "false")
  (#has-ancestor? @test.constant try_expr catch_arm match_arm closure call_block_expr))

; Engineering error catalogue rules: each `@finding.<rule>` capture is a finding of that rule.

; CWE-1071: an empty body with not even a comment.
([
  (if_expr
    then: (block) @_body)
  (for_expr
    body: (block) @_body)
] @finding.empty-block
  (#empty? @_body))

; A loop whose condition makes a call can do its work there, as `while heap.pop() is .Some(_) {}`
; does, so only one that computes its condition is empty.
((while_expr
  condition: [
    (path)
    (member_expr)
    (binary_expr
      left: [
        (path)
        (member_expr)
        (number)
      ]
      right: [
        (path)
        (member_expr)
        (number)
      ])
    (unary_expr
      [
        (path)
        (member_expr)
      ])
  ]
  body: (block) @_body) @finding.empty-block
  (#empty? @_body))

; An empty `else` is reported at the `else`, not at the `if` whose body may be fine.
((if_expr
  "else" @finding.empty-block
  else: (block) @_body)
  (#empty? @_body))

; CWE-570, CWE-571: a condition that is a literal. `while true` is unbounded-loop's.
(if_expr
  condition: (boolean)) @finding.constant-condition

((while_expr
  condition: (boolean) @_value) @finding.constant-condition
  (#eq? @_value "false"))

; CWE-1077: exact equality with a floating-point literal other than zero.
((binary_expr
  ["==" "!="]
  right: (number
    (float) @_float)) @finding.float-equality
  (#not-any-of? @_float "0.0" "0.0f32" "0.0f64"))

((binary_expr
  left: (number
    (float) @_float)
  ["==" "!="]) @finding.float-equality
  (#not-any-of? @_float "0.0" "0.0f32" "0.0f64"))

; CWE-369: a literal zero divisor. The compiler rejects one only where both sides are constants.
; Dividing by a float zero is how infinity and NaN are written, and never traps.
((binary_expr
  ["/" "%"]
  right: (number) @_zero_divisor) @finding.divide-by-zero
  (#any-of? @_zero_divisor "0" "0x0" "0o0" "0b0" "0u8" "0u16" "0u32" "0u64" "0i8" "0i16" "0i32" "0i64"))

; CWE-480: a comparison whose result is thrown away. The last expression of a block is its value.
(block
  (statement
    (binary_expr
      ["==" "!=" "<" ">" "<=" ">=" "is"]) @finding.discarded-comparison)
  .
  [
    (line_comment)
    (doc_comment)
  ]*
  .
  (statement))

; CWE-1164: a bare name, field access or literal as a statement, where it is no block's value.
(block
  (statement
    [
      [
        (path)
        (number)
        (string)
        (boolean)
      ]
      (member_expr)
    ] @finding.no-effect-statement)
  .
  [
    (line_comment)
    (doc_comment)
  ]*
  .
  (statement))

; CWE-561: the statement right after one that always leaves the block.
(block
  (statement
    [
      (return_expr)
      (break_expr)
      (continue_expr)
      (fail_expr)
    ])
  .
  [
    (line_comment)
    (doc_comment)
  ]*
  .
  (statement) @finding.unreachable-code)

; CWE-585: a lock taken and released with nothing between: `state.with_mutex { s => }`.
((call_block_expr
  function: (member_expr
    property: (identifier) @_take)
  body: (block
    (block_params)
    .
    "=>"
    .
    "}")) @finding.empty-synchronized
  (#any-of? @_take "with_mutex" "with_lock" "with_read" "with_write"))

; Data layout: a list, map or slice of boxes, so walking it follows a pointer per element.
((type_path
  (type_segment
    (identifier) @_collection
    (type_arguments
      (type_path
        (type_segment
          (identifier) @_box) .)))
  .) @finding.pointer-collection
  (#any-of? @_collection "Vec" "VecDeque" "Map" "Set")
  (#eq? @_box "Box"))

((slice_type
  (type_path
    (type_segment
      (identifier) @_box) .)) @finding.pointer-collection
  (#eq? @_box "Box"))

; Fields are stored inline unless their type is a Box. Tie a loop element back to the struct
; it is and check that the first member read is a pointer before calling a chain one.
(for_expr
  pattern: (path
    .
    (path_segment
      name: (identifier) @layout.loop_binding)
    .))

(parameter
  name: (identifier) @layout.sequence_parameter
  type: [
    (slice_type
      (type_path
        (type_segment
          (identifier) @layout.element_type) .))
    (view_type
      (slice_type
        (type_path
          (type_segment
            (identifier) @layout.element_type) .)))
  ])

((parameter
  name: (identifier) @layout.sequence_parameter
  type: (type_path
    (type_segment
      (identifier) @_collection
      (type_arguments
        (type_path
          (type_segment
            (identifier) @layout.element_type) .)))
    .))
  (#eq? @_collection "Vec"))

((let_statement
  pattern: (path
    .
    (path_segment)
    .) @layout.sequence_local
  type: (type_path
    (type_segment
      (identifier) @_collection
      (type_arguments
        (type_path
          (type_segment
            (identifier) @layout.element_type) .)))
    .))
  (#eq? @_collection "Vec"))

(struct_item
  name: (identifier) @layout.named_aggregate
  .
  [
    (type_parameters)
    "{"
  ]) @layout.aggregate

((field
  name: (identifier) @layout.pointer_field
  type: (type_path
    (type_segment
      (identifier) @_box
      (type_arguments))
    .))
  (#eq? @_box "Box"))

; Shapes the engine measures: subtractions, text built at runtime, nesting and decisions.
(binary_expr
  "-") @arith.difference

((call_expr
  function: (member_expr
    object: (_) @_time
    property: (identifier) @_between)) @arith.difference
  (#eq? @_time "std.time")
  (#any-of? @_between "between" "since"))

((call_expr
  function: (member_expr
    object: (_) @_time
    property: (identifier) @_between)
  (argument) @arith.difference)
  (#eq? @_time "std.time")
  (#any-of? @_between "between" "since"))

[
  (if_expr)
  (while_expr)
  (for_expr)
  (loop_expr)
  (match_expr)
] @control.outer

; An `else if` continues its chain, so it adds no level of nesting.
(if_expr
  (if_expr) @control.chain)

[
  (if_expr)
  (while_expr)
  (for_expr)
  (loop_expr)
  (match_arm)
  (catch_arm)
] @decision.point

(binary_expr
  ["&&" "||"]) @decision.point

; A local declared as a statement of a block, and the blocks it could move into.
((block
  (statement
    (let_statement
      pattern: (path
        .
        (path_segment
          name: (identifier) @declaration.name)
        .)) @declaration.outer))
  (#not-eq? @declaration.name "_"))

(block) @declaration.block

; Code that runs once per iteration, or later, or never, so a local moved into it is made at a
; different time.
[
  (defer_statement)
  (closure)
  (call_block_expr)
  (comprehension)
  (fork_expr)
  (all_expr)
  (race_expr)
] @declaration.barrier

; An initializer that can leave the block, so moving it would skip or change what comes after.
[
  (question_expr)
  (return_expr)
  (break_expr)
  (continue_expr)
  (fail_expr)
] @declaration.exit

; An initializer that does something besides compute a value, so --fix won't move it.
[
  (call_expr)
  (generic_call_expr)
  (call_block_expr)
] @declaration.effect

; A member access, so chains of them can be measured. A plain one is a single node of names.
(member_expr) @chain.link

(path
  .
  (path_segment)
  .
  (path_segment)) @chain.names @chain.link

; Expressions whose copies within a function are duplication: calls, member accesses, indexing
; and arithmetic. A capitalised call builds a value or, in a pattern, takes one apart.
((call_expr
  function: [
    (path
      (path_segment
        name: (identifier) @_name) .)
    (member_expr
      property: (identifier) @_name)
  ]) @expression.repeatable
  (#not-any-prefix? @_name "A" "B" "C" "D" "E" "F" "G" "H" "I" "J" "K" "L" "M" "N" "O" "P" "Q" "R" "S" "T" "U" "V" "W" "X" "Y" "Z"))

(path
  .
  (path_segment)
  .
  (path_segment)) @expression.repeatable

[
  (member_expr)
  (index_expr)
] @expression.repeatable

(binary_expr
  ["+" "-" "*" "/" "%" "==" "!=" "<" ">" "<=" ">=" "&&" "||" "&" "^" "<<" ">>"]) @expression.repeatable

; What an assignment writes to, so an expression that reads it is known to change.
(assignment_expr
  left: (_) @write.target)

; `mut x` and `move x` passed on let the callee write to x or take it.
(argument
  ["mut" "move"]
  value: (_) @write.target)

; A call made for its effect, its value discarded: copies of it each do something. The last
; expression of a block is its value.
[
  (block
    (statement
      [
        (call_expr)
        (generic_call_expr)
        (call_block_expr)
      ] @call.discarded)
    .
    [
      (line_comment)
      (doc_comment)
    ]*
    .
    (statement))
  (block
    (statement
      (question_expr
        .
        [
          (call_expr)
          (generic_call_expr)
          (call_block_expr)
        ] @call.discarded)))
]

((let_statement
  pattern: (path
    .
    (path_segment
      name: (identifier) @_dropped)
    .)
  value: [
    (call_expr)
    (generic_call_expr)
    (call_block_expr)
  ] @call.discarded)
  (#eq? @_dropped "_"))

; A returned value: each early return computes it once, on its own way out.
(return_expr
  (_) @expression.returned)

; A guard: an `if` whose body always leaves the function, with nothing after it.
(statement
  (if_expr
    condition: (_) @guard.condition
    then: (block
      .
      (statement
        [
          (return_expr)
          (fail_expr)
        ])
      .)
    .)) @guard.outer

; A call can answer differently each time, so a guard on one proves nothing about the next.
[
  (call_expr)
  (generic_call_expr)
  (call_block_expr)
] @proof.unstable

(unary_expr
  "!") @logic.not

(tuple_expr
  .
  (_)
  .) @logic.group

(binary_expr
  "&&") @logic.and

(binary_expr
  "||") @logic.or

(binary_expr
  ["==" "!=" "<" ">" "<=" ">="]) @logic.relation

; A name other files can use: every item is public unless it says `priv`.
([
  (fn_item
    (visibility) @_visibility)
  (struct_item
    (visibility) @_visibility)
  (enum_item
    (visibility) @_visibility)
  (type_item
    (visibility) @_visibility)
  (trait_item
    (visibility) @_visibility)
  (service_item
    (visibility) @_visibility)
  (const_item
    (visibility) @_visibility)
] @visibility.public
  (#eq? @_visibility "pub"))

[
  (fn_item
    .
    "fn")
  (fn_item
    (attribute)+
    .
    "fn")
  (struct_item
    .
    ["struct" "linear"])
  (struct_item
    (attribute)+
    .
    ["struct" "linear"])
  (enum_item
    .
    ["enum" "linear"])
  (enum_item
    (attribute)+
    .
    ["enum" "linear"])
  (type_item
    .
    "type")
  (type_item
    (attribute)+
    .
    "type")
  (trait_item
    .
    "trait")
  (service_item
    .
    ["service" "shareable" "extern"])
  (const_item
    .
    "const")
  (const_item
    (attribute)+
    .
    "const")
] @visibility.public

; A name in an attribute, or exported to C, is called by code that doesn't name it.
((fn_item
  (attribute
    .
    (identifier) @_attribute)) @visibility.public
  (#any-of? @_attribute "export" "intrinsic" "lang" "compiler" "deriver" "std" "blood" "cli" "c_symbol" "c_fn" "derive" "property" "selector" "objc" "http" "interpolator" "fragment" "vertex"))

; A function of a trait's or a service's implementation is called through the trait or service,
; which fixes its signature.
(impl_item
  (fn_item) @visibility.public @method.override)

(layer_item
  (fn_item) @visibility.public @method.override)

(trait_item
  (fn_item) @visibility.public @method.override)

(service_item
  (fn_item) @visibility.public @method.override)

; A function built only for some platforms has the same signature as the one for the others.
((fn_item
  (attribute
    .
    (identifier) @_target)) @method.override
  (#any-of? @_target "target" "export" "intrinsic"))

; Names the code refers to, for dead-symbol: every name other than where it is defined.
(identifier) @reference.name

; A field's own name, where it is declared or given a value, names a member and never a
; file-level declaration. So does an argument's label.
(field
  name: (identifier) @reference.field)

(field_initializer
  name: (identifier) @reference.field
  value: (_))

(argument
  label: (identifier) @reference.field)

; A `quote` builds its code with the builder in scope without naming it.
(parameter
  name: (identifier) @parameter.field
  type: (type_path
    (type_segment
      (identifier) @_builder)
    .)
  (#eq? @_builder "Builder"))

; A function used as a value, whose signature is fixed by whoever calls it.
[
  (argument
    value: (path
      (path_segment
        name: (identifier) @reference.passed) .))
  (field_initializer
    value: (path
      (path_segment
        name: (identifier) @reference.passed) .))
  (assignment_expr
    right: (path
      (path_segment
        name: (identifier) @reference.passed) .))
  (let_statement
    value: (path
      (path_segment
        name: (identifier) @reference.passed) .))
  (list_expr
    (path
      (path_segment
        name: (identifier) @reference.passed) .))
]

; Traits, and what types implement them, for single-impl-abstraction.
(trait_item
  name: (identifier) @abstraction.name
  .
  [
    (type_parameters)
    "{"
  ])

(impl_item
  trait: (type_path
    (type_segment
      (identifier) @implementation.base)
    .))

; Statements that leave the block they are in, so code holding one can't move into a function.
[
  (return_expr)
  (break_expr)
  (continue_expr)
  (fail_expr)
  (question_expr)
] @flow.exit

; The message of a trap outside an assertion, for the error-message rules.
((call_expr
  function: (path) @_trap
  .
  (argument
    value: (string) @error.message))
  (#any-of? @_trap "todo" "trap" "panic" "unreachable"))

; What each parameter and local is declared as, so a function named for a word a project ties to
; a type can be held to using it.
(parameter
  name: (identifier) @type.name
  type: (_) @type.declared)

(let_statement
  pattern: (path
    .
    (path_segment
      name: (identifier) @type.name)
    .)
  type: (_) @type.declared)

; Fields and enum members, whose names the vocabulary checks read.
(field
  name: (identifier) @field.name)

(variant
  name: (identifier) @field.name)
