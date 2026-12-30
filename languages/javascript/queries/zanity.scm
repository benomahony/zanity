(function_declaration
  name: (identifier) @function.name)

(method_definition
  name: (property_identifier) @function.name)

(variable_declarator
  name: (identifier) @function.name
  value: [
    (arrow_function)
    (function_expression)
  ]) @function.outer

([
  (function_declaration
    body: (statement_block
      .
      [
        (expression_statement
          (call_expression))
        (return_statement
          (call_expression))
      ]
      .))
  (method_definition
    body: (statement_block
      .
      [
        (expression_statement
          (call_expression))
        (return_statement
          (call_expression))
      ]
      .))
  (arrow_function
    body: (call_expression))
  (arrow_function
    body: (statement_block
      .
      [
        (expression_statement
          (call_expression))
        (return_statement
          (call_expression))
      ]
      .))
] @function.passthrough)

(call_expression
  function: (_) @call.callee)

(call_expression
  function: (identifier) @call.name)

(call_expression
  function: (member_expression
    object: (_) @call.receiver
    property: (property_identifier) @call.name))

(call_expression
  arguments: (arguments
    (_) @call.argument))

; A function passed to a call, which runs it: a request handler when the call registers a route.
(call_expression
  arguments: (arguments
    [
      (arrow_function)
      (function_expression)
    ] @call.handler))

(while_statement
  condition: (parenthesized_expression
    (_) @loop.condition))

(do_statement
  condition: (parenthesized_expression
    (_) @loop.condition))

((for_statement
  condition: (_) @loop.condition)
  (#not-eq? @loop.condition ";"))

(for_in_statement
  right: (_) @loop.iterable)

; A loop whose body is one statement without braces: that statement is its body, so a loop
; written there is a loop of its own, as in `for (const t of i) for (o = 0; o < c; ++o) g(t);`.
((for_in_statement
  body: (_) @loop.inner)
  (#not-kind-eq? @loop.inner "statement_block"))

((for_statement
  body: (_) @loop.inner)
  (#not-kind-eq? @loop.inner "statement_block"))

((while_statement
  body: (_) @loop.inner)
  (#not-kind-eq? @loop.inner "statement_block"))

((do_statement
  body: (_) @loop.inner)
  (#not-kind-eq? @loop.inner "statement_block"))

(true) @literal.true

((call_expression
  function: (identifier) @_assert
  arguments: (arguments
    .
    (_) @assertion.condition)) @assertion.outer
  (#eq? @_assert "assert"))

((call_expression
  function: (member_expression
    object: (identifier) @_console
    property: (property_identifier) @_assert)
  arguments: (arguments
    .
    (_) @assertion.condition)) @assertion.outer
  (#eq? @_console "console")
  (#eq? @_assert "assert"))

((call_expression
  function: [
    (identifier) @_assert
    (member_expression
      property: (property_identifier) @_assert)
  ]
  arguments: (arguments
    .
    (_)
    .
    (_) @assertion.message))
  (#eq? @_assert "assert"))

(catch_clause
  body: (statement_block
    .
    "{"
    .
    "}"
    .)) @catch.swallowed

; A function named as an error handler whose body is empty drops every error passed to it.
([
  (function_declaration
    name: (identifier) @_handler
    body: (statement_block
    .
    "{"
    .
    "}"
    .))
  (method_definition
    name: (property_identifier) @_handler
    body: (statement_block
    .
    "{"
    .
    "}"
    .))
] @catch.swallowed
  (#any-word? @_handler "except" "exception" "catch" "rescue" "error" "err"))

((call_expression
  function: (identifier) @_test
  arguments: (arguments
    .
    (string) @test.name
    .
    [
      (arrow_function)
      (function_expression)
    ])) @test.outer
  (#any-of? @_test "it" "test"))

(variable_declarator
  name: (_) @assignment.lhs
  value: (_) @assignment.rhs) @assignment.outer

[
  (number)
  (string)
  (template_string)
  (true)
  (false)
  (null)
] @literal.constant

[
  (false)
  (null)
] @literal.falsy

((number) @literal.falsy
  (#any-of? @literal.falsy "0" "0.0"))

(null) @literal.none

[
  (array)
  (object)
] @literal.collection

[
  (identifier)
  (member_expression)
] @expression.path

(binary_expression
  left: (_) @compare.subject
  operator: [
    "!=="
    "!="
  ]
  right: [
    (null)
    (undefined)
  ]) @compare.not_null

; A type test written as syntax: what it tests, and the type it tests for.
(binary_expression
  left: (unary_expression
    operator: "typeof"
    argument: (_) @typecheck.subject)
  operator: [
    "==="
    "=="
  ]
  right: (string
    (string_fragment) @typecheck.type)) @typecheck.outer

; A String result assertion uses this comparison's own operands, never a
; nested typeof inside the converted input.
((binary_expression
  left: (unary_expression operator: "typeof" argument: (_) @typecheck.subject) @typecheck.probe
  operator: ["===" "=="]
  right: (string . (string_fragment) @_type .)) @typecheck.typeof
 (#eq? @_type "string"))

((binary_expression
  left: (string . (string_fragment) @_type .)
  operator: ["===" "=="]
  right: (unary_expression operator: "typeof" argument: (_) @typecheck.subject) @typecheck.probe) @typecheck.typeof
 (#eq? @_type "string"))

(binary_expression
  left: (_) @typecheck.subject
  operator: "instanceof"
  right: (_) @typecheck.type) @typecheck.outer

(binary_expression
  left: (_) @compare.subject
  operator: [
    "==="
    "=="
  ]
  right: (_) @compare.value) @compare.equal

; An untagged interpolation produces a string whenever it returns. Its tagged form
; has a call expression around the template, and that whole call is not a conversion.
(template_string (template_substitution)) @conversion.string

((call_expression
  function: (identifier) @conversion.callee
  arguments: (arguments)
  !optional_chain) @conversion.string
 (#eq? @conversion.callee "String"))

; Only a bare, unambiguous standard String call counts. A use of its name outside
; that form could declare, rebind or alias it, including a declaration later in the file.
([
  (identifier)
  (property_identifier)
  (shorthand_property_identifier)
  (shorthand_property_identifier_pattern)
  (string_fragment)
] @conversion.unresolved
 (#eq? @conversion.unresolved "String"))

; Dynamic name resolution makes builtin lookup ambiguous.
(with_statement) @conversion.unresolved
((call_expression function: (identifier) @_eval) @conversion.unresolved
 (#eq? @_eval "eval"))

; Only compare guarantees from simple declarations, not setters or destructuring.
(variable_declarator name: (identifier) @value.binding)

; Array and string syntax proves normal length semantics. Capture it at a
; declaration or a length read, not on unrelated literals throughout the file.
(variable_declarator
  value: [(array) (string) (template_string)] @length.source)

((member_expression
  object: [(array) (string) (template_string)] @length.source
  property: (property_identifier) @_length_source)
 (#eq? @_length_source "length"))

((member_expression
  object: (_) @length.receiver
  property: (property_identifier) @_length) @length.read
 (#eq? @_length "length"))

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

((binary_expression
  left: (_) @compare.subject
  operator: ">"
  right: (unary_expression operator: "-" argument: (number) @_one)) @compare.non_negative
 (#eq? @_one "1"))

((binary_expression
  left: (unary_expression operator: "-" argument: (number) @_one)
  operator: "<"
  right: (_) @compare.subject) @compare.non_negative
 (#eq? @_one "1"))

; A guard: an `if` with no `else` whose body always leaves, so its condition is false after it.
(if_statement
  condition: (parenthesized_expression
    (_) @guard.condition)
  consequence: [
    (statement_block
      [
        (return_statement)
        (throw_statement)
        (break_statement)
        (continue_statement)
      ]
      .)
    (return_statement)
    (throw_statement)
    (break_statement)
    (continue_statement)
  ]
  !alternative) @guard.outer

; The logic of a condition, for working out what a guard rules out.
(unary_expression
  operator: "!") @logic.not

(binary_expression
  operator: "&&") @logic.and

(binary_expression
  operator: "||") @logic.or

(binary_expression
  operator: [
    "==="
    "!=="
    "=="
    "!="
  ]) @logic.relation

(parenthesized_expression) @logic.group

[
  (while_statement)
  (do_statement)
  (for_statement)
  (for_in_statement)
] @loop.outer

[
  (function_declaration)
  (method_definition)
  (arrow_function)
  (function_expression)
] @function.outer

; Engineering error catalogue rules: each `@finding.<rule>` capture is a finding of that rule.

(string) @literal.string

; CWE-1071: an empty body with not even a comment. Empty catch bodies are swallowed-error's.
([
  (if_statement
    consequence: (statement_block) @_body)
  (else_clause
    (statement_block) @_body)
  (for_statement
    body: (statement_block) @_body)
  (for_in_statement
    body: (statement_block) @_body)
  (while_statement
    body: (statement_block) @_body)
  (do_statement
    body: (statement_block) @_body)
] @finding.empty-block
  (#empty? @_body))

; CWE-570, CWE-571: a condition that is a literal. `while (true)` is unbounded-loop's.
(if_statement
  condition: (parenthesized_expression
    [(true) (false) (null) (undefined) (number) (string)])) @finding.constant-condition

(while_statement
  condition: (parenthesized_expression
    [(false) (null) (undefined)])) @finding.constant-condition

(ternary_expression
  condition: [(true) (false) (null) (undefined)]) @finding.constant-condition

; CWE-480: a comparison whose result is thrown away.
(expression_statement
  (binary_expression
    operator: ["==" "===" "!=" "!==" "<" ">" "<=" ">="]) @finding.discarded-comparison)

; CWE-561: the statement right after one that always leaves the block.
; Function and class declarations are hoisted, so they still take effect and are not listed.
; One pattern per way of leaving, and a kind check on the next statement, rather than an
; alternation on each side: the query engine tracks an alternation one state per kind through
; every nested block, which made this the costliest TypeScript pattern.
(statement_block
  (return_statement)
  .
  (_) @finding.unreachable-code
  (#kind-eq? @finding.unreachable-code "expression_statement" "lexical_declaration" "variable_declaration" "if_statement" "for_statement" "for_in_statement" "while_statement" "do_statement" "return_statement" "throw_statement" "try_statement" "switch_statement" "break_statement" "continue_statement"))

(statement_block
  (throw_statement)
  .
  (_) @finding.unreachable-code
  (#kind-eq? @finding.unreachable-code "expression_statement" "lexical_declaration" "variable_declaration" "if_statement" "for_statement" "for_in_statement" "while_statement" "do_statement" "return_statement" "throw_statement" "try_statement" "switch_statement" "break_statement" "continue_statement"))

(statement_block
  (break_statement)
  .
  (_) @finding.unreachable-code
  (#kind-eq? @finding.unreachable-code "expression_statement" "lexical_declaration" "variable_declaration" "if_statement" "for_statement" "for_in_statement" "while_statement" "do_statement" "return_statement" "throw_statement" "try_statement" "switch_statement" "break_statement" "continue_statement"))

(statement_block
  (continue_statement)
  .
  (_) @finding.unreachable-code
  (#kind-eq? @finding.unreachable-code "expression_statement" "lexical_declaration" "variable_declaration" "if_statement" "for_statement" "for_in_statement" "while_statement" "do_statement" "return_statement" "throw_statement" "try_statement" "switch_statement" "break_statement" "continue_statement"))

(switch_case
  (return_statement)
  .
  (_) @finding.unreachable-code
  (#kind-eq? @finding.unreachable-code "expression_statement" "lexical_declaration" "variable_declaration" "if_statement" "for_statement" "for_in_statement" "while_statement" "do_statement" "return_statement" "throw_statement" "try_statement" "switch_statement" "break_statement" "continue_statement"))

(switch_case
  (throw_statement)
  .
  (_) @finding.unreachable-code
  (#kind-eq? @finding.unreachable-code "expression_statement" "lexical_declaration" "variable_declaration" "if_statement" "for_statement" "for_in_statement" "while_statement" "do_statement" "return_statement" "throw_statement" "try_statement" "switch_statement" "break_statement" "continue_statement"))

(switch_case
  (break_statement)
  .
  (_) @finding.unreachable-code
  (#kind-eq? @finding.unreachable-code "expression_statement" "lexical_declaration" "variable_declaration" "if_statement" "for_statement" "for_in_statement" "while_statement" "do_statement" "return_statement" "throw_statement" "try_statement" "switch_statement" "break_statement" "continue_statement"))

(switch_case
  (continue_statement)
  .
  (_) @finding.unreachable-code
  (#kind-eq? @finding.unreachable-code "expression_statement" "lexical_declaration" "variable_declaration" "if_statement" "for_statement" "for_in_statement" "while_statement" "do_statement" "return_statement" "throw_statement" "try_statement" "switch_statement" "break_statement" "continue_statement"))

(debugger_statement) @finding.debug-leftover

; The message of a thrown error, for the error-message rules.
(throw_statement
  (new_expression
    arguments: (arguments
      .
      (string) @error.message)))

; CWE-584: a return inside finally replaces the exception or return already under way.
((return_statement) @finding.return-in-finally
  (#has-ancestor? @finding.return-in-finally finally_clause))

; CWE-783: `!a == b` negates `a`, and `a & b == c` compares before masking.
(binary_expression
  left: (unary_expression
    operator: "!")
  operator: ["==" "===" "!=" "!=="]) @finding.precedence-trap

(binary_expression
  operator: ["&" "|" "^"]
  right: (binary_expression
    operator: ["==" "===" "!=" "!==" "<" ">" "<=" ">="])) @finding.precedence-trap

(binary_expression
  left: (binary_expression
    operator: ["==" "===" "!=" "!==" "<" ">" "<=" ">="])
  operator: ["&" "|" "^"]) @finding.precedence-trap

; CWE-484: a case whose last statement is an ordinary statement, followed by another case.
; A trailing comment such as `// falls through` is the last child instead, so it is not reported.
(switch_body
  (switch_case
    [(expression_statement) (lexical_declaration)]
    .) @finding.switch-fallthrough
  .
  [(switch_case) (switch_default)])

; CWE-78: child_process given a `shell` option and a command line built at runtime. Node joins the
; argument list onto the command, so a value in either is parsed as shell source.
((call_expression
  function: [
    (member_expression
      property: (property_identifier) @_launch)
    (identifier) @_launch
  ]
  arguments: (arguments
    .
    [
      (identifier)
      (member_expression)
      (subscript_expression)
      (call_expression)
      (binary_expression operator: "+")
      (template_string (template_substitution))
    ]
    (object
      (pair
        key: [(property_identifier) (string)] @_shell
        value: [(true) (string)])))) @finding.shell-command
  (#any-of? @_launch "spawn" "spawnSync" "execFile" "execFileSync")
  (#any-of? @_shell "shell" "\"shell\"" "'shell'"))

((call_expression
  function: [
    (member_expression
      property: (property_identifier) @_launch)
    (identifier) @_launch
  ]
  arguments: (arguments
    .
    (_)
    .
    [
      (array [
        (identifier)
        (member_expression)
        (subscript_expression)
        (call_expression)
        (spread_element)
        (binary_expression operator: "+")
        (template_string (template_substitution))
      ])
      (identifier)
      (member_expression)
      (subscript_expression)
      (call_expression)
    ]
    (object
      (pair
        key: [(property_identifier) (string)] @_shell
        value: [(true) (string)])))) @finding.shell-command
  (#any-of? @_launch "spawn" "spawnSync" "execFile" "execFileSync")
  (#any-of? @_shell "shell" "\"shell\"" "'shell'"))

; CWE-78: `sh -c`, as the program and its arguments or inside one argument list. Only the item after
; `-c` is parsed as shell source; the ones after it are data.
((call_expression
  arguments: (arguments
    .
    (string) @_shell
    .
    (array
      .
      (string) @_flag
      .
      [
        (identifier)
        (member_expression)
        (subscript_expression)
        (call_expression)
        (binary_expression operator: "+")
        (template_string (template_substitution))
      ]))) @finding.shell-command
  (#any-of? @_shell "\"sh\"" "'sh'" "\"/bin/sh\"" "'/bin/sh'" "\"/usr/bin/sh\"" "'/usr/bin/sh'" "\"bash\"" "'bash'" "\"/bin/bash\"" "'/bin/bash'" "\"/usr/bin/bash\"" "'/usr/bin/bash'" "\"zsh\"" "'zsh'" "\"/bin/zsh\"" "'/bin/zsh'" "\"dash\"" "'dash'" "\"ksh\"" "'ksh'")
  (#any-of? @_flag "\"-c\"" "'-c'" "\"-lc\"" "'-lc'" "\"-ec\"" "'-ec'" "\"-xc\"" "'-xc'"))

((array
  (string) @_shell
  .
  (string) @_flag
  .
  [
    (identifier)
    (member_expression)
    (subscript_expression)
    (call_expression)
    (binary_expression operator: "+")
    (template_string (template_substitution))
  ]) @finding.shell-command
  (#any-of? @_shell "\"sh\"" "'sh'" "\"/bin/sh\"" "'/bin/sh'" "\"/usr/bin/sh\"" "'/usr/bin/sh'" "\"bash\"" "'bash'" "\"/bin/bash\"" "'/bin/bash'" "\"/usr/bin/bash\"" "'/usr/bin/bash'" "\"zsh\"" "'zsh'" "\"/bin/zsh\"" "'/bin/zsh'" "\"dash\"" "'dash'" "\"ksh\"" "'ksh'")
  (#any-of? @_flag "\"-c\"" "'-c'" "\"-lc\"" "'-lc'" "\"-ec\"" "'-ec'" "\"-xc\"" "'-xc'"))

; CWE-79: text put into the page as markup, by a DOM property, a DOM call or React's
; dangerouslySetInnerHTML. markup.zig reports the parameters that become part of it.
(assignment_expression
  left: (member_expression
    property: (property_identifier) @_sink)
  right: (_) @markup.value
  (#any-of? @_sink "innerHTML" "outerHTML" "srcdoc"))

(augmented_assignment_expression
  left: (member_expression
    property: (property_identifier) @_sink)
  operator: "+="
  right: (_) @markup.value
  (#any-of? @_sink "innerHTML" "outerHTML" "srcdoc"))

(pair
  key: (property_identifier) @_sink
  value: (_) @markup.value
  (#eq? @_sink "__html"))

(call_expression
  function: (member_expression
    property: (property_identifier) @_sink)
  arguments: (arguments
    .
    (_)
    .
    (_) @markup.value)
  (#eq? @_sink "insertAdjacentHTML"))

(call_expression
  function: (member_expression
    property: (property_identifier) @_sink)
  arguments: (arguments
    .
    (_) @markup.value)
  (#any-of? @_sink "setHTMLUnsafe" "createContextualFragment"))

(call_expression
  function: (member_expression
    object: (identifier) @_document
    property: (property_identifier) @_sink)
  arguments: (arguments
    (_) @markup.value)
  (#eq? @_document "document")
  (#any-of? @_sink "write" "writeln"))

; What text passes through unchanged on its way into markup, besides being joined to other text.
[
  (template_substitution)
  (parenthesized_expression)
] @markup.part

(binary_expression
  operator: ["||" "??"]) @markup.part

; CWE-478: a switch without a default case.
(switch_statement) @finding.missing-default

(switch_default) @unless.missing-default

; CWE-1164: a bare name, property access or number as a statement.
(expression_statement
  [(identifier) (member_expression) (number)] @finding.no-effect-statement)

; CWE-295: Node's TLS options with certificate checks turned off.
((pair
  key: (property_identifier) @_key
  value: (false)) @finding.tls-verification-disabled
  (#eq? @_key "rejectUnauthorized"))

; Shapes the engine measures or cross-checks: subtractions (wall-clock durations), strings built at
; runtime (SQL), async functions and calls made as statements (unawaited calls), nesting and decisions.
(binary_expression
  operator: "-") @arith.difference

(binary_expression
  operator: "+") @string.built

(template_string
  (template_substitution)) @string.built

(function_declaration
  "async"
  name: (identifier) @async.name)

(method_definition
  "async"
  name: (property_identifier) @async.name)

(variable_declarator
  name: (identifier) @async.name
  value: (arrow_function
    "async"))

(expression_statement
  (call_expression
    function: (_) @statement.call))

[
  (if_statement)
  (for_statement)
  (for_in_statement)
  (while_statement)
  (do_statement)
  (try_statement)
  (switch_statement)
] @control.outer

(else_clause
  (if_statement) @control.chain)

[
  (if_statement)
  (for_statement)
  (for_in_statement)
  (while_statement)
  (do_statement)
  (switch_case)
  (catch_clause)
  (ternary_expression)
] @decision.point

(binary_expression
  operator: ["&&" "||" "??"]) @decision.point

; A local declared with let or const as a statement of a block, and the blocks it could move
; into. var is scoped to the whole function, so it is left out.
(statement_block
  (lexical_declaration
    (variable_declarator
      name: (identifier) @declaration.name)) @declaration.outer)

(statement_block) @declaration.block

; A class body's methods run later, so a local moved into one would be made at a different time.
(class_body) @declaration.barrier

; An initializer that does something besides compute a value, so --fix won't move it.
[
  (call_expression)
  (new_expression)
  (await_expression)
  (yield_expression)
  (assignment_expression)
  (augmented_assignment_expression)
  (update_expression)
] @declaration.effect

; A check a test makes, `expect(x).toBe(y)` or `assert.equal(x, y)`, so a test's checks can be
; counted.
(call_expression
  function: (member_expression
    object: [
      (call_expression
        function: (identifier) @_expect)
      (member_expression
        object: (call_expression
          function: (identifier) @_expect))
    ])
  (#eq? @_expect "expect")) @test.check

((call_expression
  function: (member_expression
    object: (identifier) @_assert)) @test.check
  (#eq? @_assert "assert"))

; An assignment to the process environment, which changes it for every test after this one.
((assignment_expression
  left: [
    (member_expression
      object: (member_expression
        object: (identifier) @_process
        property: (property_identifier) @_env))
    (subscript_expression
      object: (member_expression
        object: (identifier) @_process
        property: (property_identifier) @_env))
  ]) @test.shared_state
  (#eq? @_process "process")
  (#eq? @_env "env"))

; A function that takes arguments, given to a test double as its behaviour, and the branches in it:
; a stand-in that picks its answer by what it was called with re-implements what it replaces.
[
  (arrow_function
    parameter: (_))
  (arrow_function
    parameters: (formal_parameters
      (_)))
  (function_expression
    parameters: (formal_parameters
      (_)))
] @double.behaviour

[
  (if_statement)
  (switch_statement)
  (ternary_expression)
] @double.branch

; A query built with the ORM's select builder, `db.select().from(table)`, which reads rows directly.
((call_expression
  function: (member_expression
    object: (call_expression
      function: (member_expression
        property: (property_identifier) @_select))
    property: (property_identifier) @_from)) @storage.read
  (#any-of? @_select "select" "selectDistinct")
  (#eq? @_from "from"))

; A test or suite turned off: `it.skip`, `describe.skip`, `test.skip`, or the `x`-prefixed forms.
((call_expression
  function: (member_expression
    object: (identifier) @_suite
    property: (property_identifier) @_skip)
  arguments: (arguments)) @finding.skipped-test
  (#any-of? @_suite "it" "test" "describe" "suite" "context")
  (#eq? @_skip "skip"))

((call_expression
  function: (identifier) @_skipped
  arguments: (arguments)) @finding.skipped-test
  (#any-of? @_skipped "xit" "xtest" "xdescribe" "xcontext"))

; A test that expects any error at all, so it passes when the code fails for the wrong reason:
; `toThrow()` with nothing to match, or `toThrow(Error)`.
((call_expression
  function: (member_expression
    property: (property_identifier) @_throw)
  arguments: (arguments) @_expected) @finding.broad-expected-error
  (#any-of? @_throw "toThrow" "toThrowError" "rejects.toThrow")
  (#empty? @_expected))

((call_expression
  function: (member_expression
    property: (property_identifier) @_throw)
  arguments: (arguments
    .
    (identifier) @_error
    .)) @finding.broad-expected-error
  (#any-of? @_throw "toThrow" "toThrowError")
  (#eq? @_error "Error"))

; A member access, so chains of them can be measured.
(member_expression) @chain.link

; Expressions whose copies within a function are duplication: calls, member accesses, indexing
; and arithmetic.
[
  (call_expression)
  (member_expression)
  (subscript_expression)
  (binary_expression)
] @expression.repeatable

; What an assignment or increment writes to, so an expression that reads it is known to change.
[
  (assignment_expression
    left: (_) @write.target)
  (augmented_assignment_expression
    left: (_) @write.target)
  (update_expression
    argument: (_) @write.target)
]

; A call made for its effect, its value discarded: copies of it each do something.
[
  (expression_statement
    (call_expression) @call.discarded)
  (expression_statement
    (await_expression
      (call_expression) @call.discarded))
]

; A returned value: each early return computes it once, on its own way out.
(return_statement
  (_) @expression.returned)

; A call whose result something else ends, such as a span: the caller it is returned to, or the
; object it is stored on.
[
  (return_statement
    (call_expression) @call.handed_off)
  (arrow_function
    body: (call_expression) @call.handed_off)
  (assignment_expression
    left: (member_expression)
    right: (call_expression) @call.handed_off)
]

; The name a call's result is bound to, such as the span a start returns, or the callback
; parameter it is passed to, as in `tracer.startActiveSpan(name, (span) => ...)`.
(variable_declarator
  name: (identifier) @binding.name
  value: (call_expression) @binding.value)

(call_expression
  arguments: (arguments
    [
      (arrow_function
        parameter: (identifier) @binding.name)
      (arrow_function
        parameters: (formal_parameters . (identifier) @binding.name))
      (function_expression
        parameters: (formal_parameters . (identifier) @binding.name))
    ])) @binding.value

; A name stored on an object, which then owns what it holds.
(assignment_expression
  left: (member_expression)
  right: (identifier) @binding.handed_off)

; Functions, classes and methods, which the upstream tags leave to JavaScript's.
(function_declaration
  name: (identifier) @name) @definition.function

(generator_function_declaration
  name: (identifier) @name) @definition.function

(method_definition
  name: (property_identifier) @name) @definition.method

(lexical_declaration
  (variable_declarator
    name: (identifier) @name
    value: [
      (arrow_function)
      (function_expression)
    ])) @definition.function

; Exported, so code outside the module can use it, and so can a method of an exported class.
(export_statement
  declaration: (_) @visibility.public)

(export_statement
  declaration: (class_declaration
    body: (class_body
      (method_definition) @visibility.public @method.override)))

; Decorated, so a framework can reach it, as Angular's @Component and NestJS's @Get do.
(class_declaration
  (decorator)) @visibility.public

; Statements that leave the block they are in, so code holding one can't move into a function.
[
  (return_statement)
  (break_statement)
  (continue_statement)
] @flow.exit

; JavaScript's forms of what TypeScript's patterns above capture through types.
(formal_parameters
  [
    (identifier)
    (assignment_pattern)
    (object_pattern)
    (array_pattern)
    (rest_pattern)
  ] @function.parameter)

(formal_parameters
  (identifier) @parameter.name)

(formal_parameters
  (assignment_pattern
    left: (identifier) @parameter.name))

(class_declaration
  name: (identifier) @name) @definition.class

; An ES module, which exports only what it says it does, rather than a script or CommonJS file.
(program
  [
    (import_statement)
    (export_statement)
  ] @module.syntax)

[
  (identifier)
  (property_identifier)
  (shorthand_property_identifier)
  (shorthand_property_identifier_pattern)
] @reference.name

(class_heritage
  (identifier) @implementation.base)

; A method of a class that extends another can override one the base calls.
(class_declaration
  (class_heritage)
  body: (class_body
    (method_definition) @visibility.public))

; CWE-369: a literal zero divisor.
((binary_expression
  operator: ["/" "%"]
  right: (number) @_zero_divisor) @finding.divide-by-zero
  (#any-of? @_zero_divisor "0" "00" "0.0" "0." ".0" "0x0" "0o0" "0b0"))

; CWE-1321: direct writes through the legacy prototype mutator.
((assignment_expression
  left: (member_expression
    property: (property_identifier) @_prototype_property)) @finding.prototype-mutation
  (#eq? @_prototype_property "__proto__"))

((assignment_expression
  left: (subscript_expression
    index: (string) @_prototype_key)) @finding.prototype-mutation
  (#any-of? @_prototype_key "\"__proto__\"" "'__proto__'"))

; CWE-481: assignment used as a condition instead of an equality comparison.
(if_statement
  condition: (parenthesized_expression
    (assignment_expression) @finding.assignment-in-condition))

; A yes/no check of one comparison or `includes`, which fails with "expected true, received false"
; and hides both sides.
((call_expression
  function: (member_expression
    object: (call_expression
      function: (identifier) @_expect
      arguments: (arguments
        .
        [
          (binary_expression
            left: (_) @opaque.left
            operator: _ @opaque.key
            right: (_) @opaque.right)
          (call_expression
            function: (member_expression
              object: (_) @opaque.left
              property: (property_identifier) @opaque.key)
            arguments: (arguments
              .
              (_) @opaque.right
              .))
        ]
        .))
    property: (property_identifier) @_matcher)
  arguments: (arguments
    .
    (true)
    .)) @finding.opaque-check
  (#eq? @_expect "expect")
  (#eq? @_matcher "toBe"))

((call_expression
  function: (member_expression
    object: (call_expression
      function: (identifier) @_expect
      arguments: (arguments
        .
        [
          (binary_expression
            left: (_) @opaque.left
            operator: _ @opaque.key
            right: (_) @opaque.right)
          (call_expression
            function: (member_expression
              object: (_) @opaque.left
              property: (property_identifier) @opaque.key)
            arguments: (arguments
              .
              (_) @opaque.right
              .))
        ]
        .))
    property: (property_identifier) @_matcher)) @finding.opaque-check
  (#eq? @_expect "expect")
  (#eq? @_matcher "toBeTruthy"))

((call_expression
  function: (member_expression
    object: (call_expression
      function: (identifier) @_expect
      arguments: (arguments
        .
        [
          (binary_expression
            left: (_) @opaque.left
            operator: _ @opaque.key
            right: (_) @opaque.right)
          (call_expression
            function: (member_expression
              object: (_) @opaque.left
              property: (property_identifier) @opaque.key)
            arguments: (arguments
              .
              (_) @opaque.right
              .))
        ]
        .))
    property: (property_identifier) @_matcher)
  arguments: (arguments
    .
    (false)
    .)) @finding.opaque-check @opaque.negated
  (#eq? @_expect "expect")
  (#eq? @_matcher "toBe"))

((call_expression
  function: (member_expression
    object: (call_expression
      function: (identifier) @_expect
      arguments: (arguments
        .
        [
          (binary_expression
            left: (_) @opaque.left
            operator: _ @opaque.key
            right: (_) @opaque.right)
          (call_expression
            function: (member_expression
              object: (_) @opaque.left
              property: (property_identifier) @opaque.key)
            arguments: (arguments
              .
              (_) @opaque.right
              .))
        ]
        .))
    property: (property_identifier) @_matcher)) @finding.opaque-check @opaque.negated
  (#eq? @_expect "expect")
  (#eq? @_matcher "toBeFalsy"))

; CWE-1056: a parameter that takes any number of arguments.
(formal_parameters
  (rest_pattern) @finding.variadic-parameter)

; Values checked by common test frameworks, for deterministic test-quality checks.

((call_expression
  function: (member_expression object: (identifier) @_assert property: (property_identifier) @_check)
  arguments: (arguments . (_) @test.value (_) @test.value)) @test.constant
  (#eq? @_assert "assert")
  (#any-of? @_check "equal" "notEqual" "strictEqual" "notStrictEqual" "deepEqual" "deepStrictEqual"))
((call_expression
  function: (member_expression
    object: (call_expression function: (identifier) @_expect arguments: (arguments . (_) @test.value .))
    property: (property_identifier) @_matcher)
  arguments: (arguments . (_) @test.value .)) @test.constant
  (#eq? @_expect "expect")
  (#any-of? @_matcher "toBe" "toEqual" "toStrictEqual" "toBeGreaterThan" "toBeLessThan"))
((call_expression
  function: (member_expression
    object: (call_expression function: (identifier) @_expect arguments: (arguments . (_) @test.value .))
    property: (property_identifier) @_matcher)
  arguments: (arguments) @_constant_empty) @test.constant
  (#empty? @_constant_empty)
  (#eq? @_expect "expect")
  (#any-of? @_matcher "toBeTruthy" "toBeFalsy" "toBeNull" "toBeDefined" "toBeUndefined"))

; Export modifiers belong to the declaration sent for inference.
(export_statement) @unit.prefix

; A module's imports, for cyclic-import, each marked @import.statement: the file it names by a
; relative path, the names `import { ... }`, a default import or `export { ... } from` take from it,
; written as they are, such as `default as total`, `*` for `export * from` and `* as ns` for
; `export * as ns from`, and the name `import * as` or a top-level `require` binds the whole
; module to. A bare name such as "react" is a package, not a checked file; `import()` inside a
; function runs after every module has loaded, so it makes no cycle; and `import "./setup.js"` runs
; a file for its side effects without taking a name a finding could tell you to move.
(import_statement
  (import_clause
    (named_imports
      (import_specifier) @import.name))
  source: (string
    (string_fragment) @import.module)
  (#any-prefix? @import.module "./" "../")) @import.statement

(import_statement
  (import_clause
    (identifier) @import.name)
  source: (string
    (string_fragment) @import.module)
  (#any-prefix? @import.module "./" "../")) @import.statement

(import_statement
  (import_clause
    (namespace_import
      (identifier) @import.binding))
  source: (string
    (string_fragment) @import.module)
  (#any-prefix? @import.module "./" "../")) @import.statement

(export_statement
  (export_clause
    (export_specifier) @import.name)
  source: (string
    (string_fragment) @import.module)
  (#any-prefix? @import.module "./" "../")) @import.statement

(export_statement
  "*" @import.name
  source: (string
    (string_fragment) @import.module)
  (#any-prefix? @import.module "./" "../")) @import.statement

(export_statement
  (namespace_export) @import.name
  source: (string
    (string_fragment) @import.module)
  (#any-prefix? @import.module "./" "../")) @import.statement

(program
  ([
    (lexical_declaration
      (variable_declarator
        name: (identifier) @import.binding
        value: (call_expression
          function: (identifier) @_require
          arguments: (arguments
            .
            (string
              (string_fragment) @import.module)
            .))))
    (variable_declaration
      (variable_declarator
        name: (identifier) @import.binding
        value: (call_expression
          function: (identifier) @_require
          arguments: (arguments
            .
            (string
              (string_fragment) @import.module)
            .))))
  ] @import.statement
    (#eq? @_require "require")
    (#any-prefix? @import.module "./" "../")))

(program
  ([
    (lexical_declaration
      (variable_declarator
        name: (object_pattern
          (shorthand_property_identifier_pattern) @import.name)
        value: (call_expression
          function: (identifier) @_require
          arguments: (arguments
            .
            (string
              (string_fragment) @import.module)
            .))))
    (variable_declaration
      (variable_declarator
        name: (object_pattern
          (shorthand_property_identifier_pattern) @import.name)
        value: (call_expression
          function: (identifier) @_require
          arguments: (arguments
            .
            (string
              (string_fragment) @import.module)
            .))))
  ] @import.statement
    (#eq? @_require "require")
    (#any-prefix? @import.module "./" "../")))

; A member read through a name, `orders.place`, so each import counts the names it supplies.
(member_expression
  object: (identifier) @import.via
  property: (property_identifier) @import.used)

((call_expression
  function: (_) @_serial) @finding.serial-test-suite
  (#any-of? @_serial "test.serial" "it.serial" "describe.serial" "test.describe.serial" "test.sequential" "it.sequential" "describe.sequential" "suite.sequential"))

((call_expression
  function: (_) @_configure
  arguments: (arguments
    (object
      (pair
        key: (property_identifier) @_mode
        value: (string (string_fragment) @_serial))))) @finding.serial-test-suite
  (#eq? @_configure "test.describe.configure")
  (#eq? @_mode "mode")
  (#eq? @_serial "serial"))

[
  (function_declaration "async")
  (function_expression "async")
  (arrow_function "async")
  (method_definition "async")
] @async.function

((call_expression
  function: (_) @_blocking) @finding.blocking-async-test
  (#any-of? @_blocking "execSync" "execFileSync" "spawnSync" "child_process.execSync" "child_process.execFileSync" "child_process.spawnSync" "childProcess.execSync" "childProcess.execFileSync" "childProcess.spawnSync" "Atomics.wait"))

; Fields and enum members, whose names the vocabulary checks read.
(field_definition
  property: [
    (property_identifier)
    (private_property_identifier)
  ] @field.name)
