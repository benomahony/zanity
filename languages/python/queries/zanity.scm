(function_definition
  name: (identifier) @function.name)

(call
  function: (_) @call.callee)

(call
  function: (identifier) @call.name)

(call
  function: (attribute
    object: (_) @call.receiver
    attribute: (identifier) @call.name))

(while_statement
  condition: (_) @loop.condition)

(for_statement
  right: (_) @loop.iterable)

(true) @literal.true

(assert_statement
  .
  (_) @assertion.condition) @assertion.outer

(assert_statement
  ","
  (_) @assertion.message)

(call
  arguments: (argument_list
    (_) @call.argument))

(augmented_assignment) @assignment.compound

(typed_parameter
  (identifier) @parameter.name
  type: (type) @parameter.type)

(typed_default_parameter
  name: (identifier) @parameter.name
  type: (type) @parameter.type)

[
  (string)
  (concatenated_string)
  (integer)
  (float)
  (true)
  (false)
  (none)
] @literal.constant

[
  (false)
  (none)
] @literal.falsy

((integer) @literal.falsy
  (#any-of? @literal.falsy "0" "00" "000" "0x0" "0o0" "0b0"))

((float) @literal.falsy
  (#any-of? @literal.falsy "0.0" "0." ".0" "0.00" "00.0"))

((string
  .
  (string_start)
  .
  (string_end)) @literal.falsy)

(none) @literal.none

[
  (dictionary)
  (list)
  (set)
  (tuple)
] @literal.collection

; Only a direct literal in the executable position can name a fixture process.
[
  (list . (string) @test.fixture_executable)
  (tuple . (string) @test.fixture_executable)
] @test.fixture_argv

((string
  (string_start) @_start) @string.format
  (#any-of? @_start "f\"" "f'" "f\"\"\"" "f'''" "F\"" "F'" "F\"\"\"" "F'''" "rf\"" "rf'" "rf\"\"\"" "rf'''" "rF\"" "rF'" "rF\"\"\"" "rF'''" "Rf\"" "Rf'" "Rf\"\"\"" "Rf'''" "RF\"" "RF'" "RF\"\"\"" "RF'''" "fr\"" "fr'" "fr\"\"\"" "fr'''" "fR\"" "fR'" "fR\"\"\"" "fR'''" "Fr\"" "Fr'" "Fr\"\"\"" "Fr'''" "FR\"" "FR'" "FR\"\"\"" "FR'''"))

[
  (identifier)
  (attribute)
] @expression.path

; An element read with a constant or a name, one or two deep, so a message can show `d['id']`
; rather than all of `d`.
(subscript
  value: [
    (identifier)
    (attribute)
  ]
  subscript: [
    (string)
    (integer)
    (identifier)
    (attribute)
  ]) @expression.path

(subscript
  value: (subscript
    value: [
      (identifier)
      (attribute)
    ]
    subscript: [
      (string)
      (integer)
      (identifier)
      (attribute)
    ])
  subscript: [
    (string)
    (integer)
    (identifier)
    (attribute)
  ]) @expression.path

; Code that may not run when the expression around it does, so reading it again in a message
; could fail where the expression did not: `d[k]` in `k in d and d[k] > 0`.
(boolean_operator
  right: (_) @expression.conditional)

[
  (conditional_expression)
  (list_comprehension)
  (set_comprehension)
  (dictionary_comprehension)
  (generator_expression)
  (lambda)
] @expression.conditional

(comparison_operator
  .
  (_) @compare.subject
  .
  "is not"
  .
  (none)
  .) @compare.not_null

(comparison_operator
  .
  (_) @compare.subject
  .
  ">="
  .
  ((integer) @_zero
    (#eq? @_zero "0"))
  .) @compare.non_negative

(comparison_operator
  .
  (_) @compare.subject
  .
  ">"
  .
  ((unary_operator
    "-"
    (integer) @_one)
    (#eq? @_one "1"))
  .) @compare.non_negative

(comparison_operator
  .
  (_) @compare.subject
  .
  "=="
  .
  (_) @compare.value
  .) @compare.equal

(function_definition
  parameters: (parameters
    [
      (identifier)
      (typed_parameter)
      (default_parameter)
      (typed_default_parameter)
      (list_splat_pattern)
      (dictionary_splat_pattern)
    ] @function.parameter))

(function_definition
  body: (block
    .
    [
      (call)
      (await
        (call))
      (return_statement
        (call))
    ]
    .)) @function.passthrough

(except_clause
  (block
    .
    [
      (pass_statement)
      (ellipsis)
      (expression_statement
        (ellipsis))
    ]
    .)) @catch.swallowed

; A function named as an error handler whose body is empty drops every error passed to it.
; A decorated one, such as an abstract method, is wrapped in decorated_definition and left alone.
([
  (module
    (function_definition
      name: (identifier) @_handler
      body: (block . (pass_statement) .)) @catch.swallowed)
  (block
    (function_definition
      name: (identifier) @_handler
      body: (block . (pass_statement) .)) @catch.swallowed)
]
  (#any-word? @_handler "except" "exception" "catch" "rescue" "error" "err"))

(named_expression
  name: (_) @assignment.lhs
  value: (_) @assignment.rhs) @assignment.outer

[
  (while_statement)
  (for_statement)
] @loop.outer

(function_definition) @function.outer

; Engineering error catalogue rules: each `@finding.<rule>` capture is a finding of that rule.

(string) @literal.string

; CWE-1071: a body that is only `pass`. Function and class stubs are left alone, and so is a
; body with a comment, which the grammar puts just before the block.
[
  (if_statement
    condition: (_)
    .
    consequence: (block . (pass_statement) .))
  (elif_clause
    condition: (_)
    .
    consequence: (block . (pass_statement) .))
  (else_clause
    .
    body: (block . (pass_statement) .))
  (for_statement
    right: (_)
    .
    body: (block . (pass_statement) .))
  (while_statement
    condition: (_)
    .
    body: (block . (pass_statement) .))
  (with_statement
    (with_clause)
    .
    body: (block . (pass_statement) .))
] @finding.empty-block

; CWE-570, CWE-571: a condition that is a literal. `while True` is unbounded-loop's.
[
  (if_statement
    condition: [(true) (false) (none) (integer) (float) (string)])
  (elif_clause
    condition: [(true) (false) (none) (integer) (float) (string)])
  (while_statement
    condition: [(false) (none)])
] @finding.constant-condition

; A bare `yield` that can never run is how a function that only raises or returns is made a
; generator, so @generator.marker is excused when the function has no other yield. `yield value`
; and `yield from` are real code.
(yield) @generator.yield

((if_statement
  condition: [(false) (none)]
  consequence: (block
    .
    (yield) @_yield
    .)) @generator.marker
  (#eq? @_yield "yield"))

((block
  [
    (return_statement)
    (raise_statement)
  ]
  .
  (yield) @generator.marker)
  (#eq? @generator.marker "yield"))

; CWE-1077: exact equality with a floating-point literal other than zero.
((comparison_operator
  ["==" "!="]
  (float) @_float) @finding.float-equality
  (#not-any-of? @_float "0.0" "0." ".0"))

((comparison_operator
  (float) @_float
  ["==" "!="]) @finding.float-equality
  (#not-any-of? @_float "0.0" "0." ".0"))

; CWE-480: a comparison whose result is thrown away.
(block
  (comparison_operator) @finding.discarded-comparison)

(module
  (comparison_operator) @finding.discarded-comparison)

; CWE-561: the statement right after one that always leaves the block.
; One pattern per way of leaving: an alternation made the query engine track one state per
; kind through every nested block.
(block
  (return_statement)
  .
  (_) @finding.unreachable-code)

(block
  (raise_statement)
  .
  (_) @finding.unreachable-code)

; What follows such a yield never runs either.
((block
  (return_statement)
  .
  (yield) @_yield
  .
  (_) @finding.unreachable-code)
  (#eq? @_yield "yield"))

((block
  (raise_statement)
  .
  (yield) @_yield
  .
  (_) @finding.unreachable-code)
  (#eq? @_yield "yield"))

(block
  (break_statement)
  .
  (_) @finding.unreachable-code)

(block
  (continue_statement)
  .
  (_) @finding.unreachable-code)

; CWE-396: a bare `except:` or one naming the root exception types.
(except_clause
  !value) @finding.generic-catch

((except_clause
  value: [
    (identifier) @_type
    (as_pattern
      .
      (identifier) @_type)
  ]) @finding.generic-catch
  (#any-of? @_type "Exception" "BaseException"))

; The message of a raised exception, for the error-message rules.
(raise_statement
  (call
    arguments: (argument_list
      .
      (string) @error.message)))

; CWE-584: a return inside finally replaces the exception or return already under way.
((return_statement) @finding.return-in-finally
  (#has-ancestor? @finding.return-in-finally finally_clause))

; CWE-595: `is` compares identity; with a literal, equal values can compare unequal.
(comparison_operator
  (_)
  ["is" "is not"]
  [(string) (integer) (float)]) @finding.identity-comparison

; CWE-397: raising the root exception types.
((raise_statement
  [
    (call
      function: (identifier) @_type)
    (identifier) @_type
  ]) @finding.generic-throw
  (#any-of? @_type "Exception" "BaseException"))

; CWE-1164: a bare name, attribute or number as a statement. Strings are left alone: they document.
; One pattern per kind, for the same reason.
(block
  (identifier) @finding.no-effect-statement)

(block
  (attribute) @finding.no-effect-statement)

(block
  (integer) @finding.no-effect-statement)

(block
  (float) @finding.no-effect-statement)

; CWE-295: requests and httpx calls with certificate checks turned off.
((keyword_argument
  name: (identifier) @_name
  value: (false)) @finding.tls-verification-disabled
  (#eq? @_name "verify"))

; CWE-78: subprocess given `shell=True` and a command line built at runtime. A list's first item is
; the command line and the rest are the shell's own arguments; fixed text can't be changed by a caller.
((call
  function: [
    (attribute
      attribute: (identifier) @_launch)
    (identifier) @_launch
  ]
  arguments: (argument_list
    .
    [
      (list . [
        (identifier)
        (attribute)
        (subscript)
        (call)
        (binary_operator)
        (string (interpolation))
        (concatenated_string (string (interpolation)))
        (parenthesized_expression [
          (call)
          (binary_operator)
          (string (interpolation))
          (concatenated_string (string (interpolation)))
        ])
      ])
      [
        (identifier)
        (attribute)
        (subscript)
        (call)
        (binary_operator)
        (string (interpolation))
        (concatenated_string (string (interpolation)))
        (parenthesized_expression [
          (call)
          (binary_operator)
          (string (interpolation))
          (concatenated_string (string (interpolation)))
        ])
      ]
    ]
    (keyword_argument
      name: (identifier) @_shell
      value: (true)))) @finding.shell-command
  (#any-of? @_launch "run" "call" "check_call" "check_output" "Popen")
  (#eq? @_shell "shell"))

((call
  function: [
    (attribute
      attribute: (identifier) @_launch)
    (identifier) @_launch
  ]
  arguments: (argument_list
    (keyword_argument
      name: (identifier) @_args
      value: [
        (identifier)
        (attribute)
        (subscript)
        (call)
        (binary_operator)
        (string (interpolation))
        (concatenated_string (string (interpolation)))
        (parenthesized_expression [
          (call)
          (binary_operator)
          (string (interpolation))
          (concatenated_string (string (interpolation)))
        ])
      ])
    (keyword_argument
      name: (identifier) @_shell
      value: (true)))) @finding.shell-command
  (#any-of? @_launch "run" "call" "check_call" "check_output" "Popen")
  (#eq? @_shell "shell")
  (#eq? @_args "args"))

((call
  function: [
    (attribute
      attribute: (identifier) @_launch)
    (identifier) @_launch
  ]
  arguments: (argument_list
    (keyword_argument
      name: (identifier) @_shell
      value: (true))
    (keyword_argument
      name: (identifier) @_args
      value: [
        (identifier)
        (attribute)
        (subscript)
        (call)
        (binary_operator)
        (string (interpolation))
        (concatenated_string (string (interpolation)))
        (parenthesized_expression [
          (call)
          (binary_operator)
          (string (interpolation))
          (concatenated_string (string (interpolation)))
        ])
      ]))) @finding.shell-command
  (#any-of? @_launch "run" "call" "check_call" "check_output" "Popen")
  (#eq? @_shell "shell")
  (#eq? @_args "args"))

; CWE-78: `sh -c` in an argument list. Only the item after `-c` is parsed as shell source; the ones
; after it are data.
((list
  (string) @_shell
  .
  (string) @_flag
  .
  [
    (identifier)
    (attribute)
    (subscript)
    (call)
    (binary_operator)
    (string (interpolation))
    (concatenated_string (string (interpolation)))
    (parenthesized_expression [
      (call)
      (binary_operator)
      (string (interpolation))
      (concatenated_string (string (interpolation)))
    ])
  ]) @finding.shell-command
  (#any-of? @_shell "\"sh\"" "'sh'" "\"/bin/sh\"" "'/bin/sh'" "\"/usr/bin/sh\"" "'/usr/bin/sh'" "\"bash\"" "'bash'" "\"/bin/bash\"" "'/bin/bash'" "\"/usr/bin/bash\"" "'/usr/bin/bash'" "\"zsh\"" "'zsh'" "\"/bin/zsh\"" "'/bin/zsh'" "\"dash\"" "'dash'" "\"ksh\"" "'ksh'")
  (#any-of? @_flag "\"-c\"" "'-c'" "\"-lc\"" "'-lc'" "\"-ec\"" "'-ec'" "\"-xc\"" "'-xc'"))

; CWE-478: a match statement without a `case _:` catch-all.
(match_statement) @finding.missing-default

((case_clause
  (case_pattern) @unless.missing-default)
  (#eq? @unless.missing-default "_"))

; Shapes the engine measures or cross-checks: subtractions (wall-clock durations), strings built at
; runtime (SQL), async functions and calls made as statements (unawaited calls), nesting and decisions.
(binary_operator
  operator: "-") @arith.difference

(binary_operator
  operator: ["+" "%"]) @string.built

((call
  function: (attribute
    attribute: (identifier) @_method)) @string.built
  (#eq? @_method "format"))

(function_definition
  "async"
  name: (identifier) @async.name)

(block
  (call
    function: (_) @statement.call))

[
  (if_statement)
  (for_statement)
  (while_statement)
  (try_statement)
  (with_statement)
  (match_statement)
] @control.outer

[
  (if_statement)
  (elif_clause)
  (for_statement)
  (while_statement)
  (except_clause)
  (case_clause)
  (conditional_expression)
  (boolean_operator)
  (for_in_clause)
  (if_clause)
] @decision.point

; A check a test makes through unittest, so a test's checks can be counted. `assert` itself is
; already an assertion.
((call
  function: (attribute
    object: (identifier) @_self
    attribute: (identifier) @_check)) @test.check
  (#eq? @_self "self")
  (#any-of? @_check "assertEqual" "assertNotEqual" "assertTrue" "assertFalse" "assertIs" "assertIsNot" "assertIsNone" "assertIsNotNone" "assertIn" "assertNotIn" "assertIsInstance" "assertNotIsInstance" "assertRaises" "assertRaisesRegex" "assertAlmostEqual" "assertNotAlmostEqual" "assertGreater" "assertGreaterEqual" "assertLess" "assertLessEqual" "assertRegex" "assertNotRegex" "assertCountEqual" "assertDictEqual" "assertListEqual" "assertSetEqual" "assertTupleEqual" "assertSequenceEqual" "assertMultiLineEqual" "fail"))

; A yes/no check of one comparison, which fails with "False is not true" and hides both sides.
((call
  function: (attribute
    object: (identifier) @_self
    attribute: (identifier) @_check)
  arguments: (argument_list
    .
    (comparison_operator
      .
      (_) @opaque.left
      operators: _ @opaque.key
      (_) @opaque.right
      .))) @finding.opaque-check
  (#eq? @_self "self")
  (#eq? @_check "assertTrue"))

((call
  function: (attribute
    object: (identifier) @_self
    attribute: (identifier) @_check)
  arguments: (argument_list
    .
    (comparison_operator
      .
      (_) @opaque.left
      operators: _ @opaque.key
      (_) @opaque.right
      .))) @finding.opaque-check @opaque.negated
  (#eq? @_self "self")
  (#eq? @_check "assertFalse"))

; A check a test makes through PyHamcrest, imported or qualified.
((call
  function: (identifier) @_check) @test.check
  (#eq? @_check "assert_that"))

((call
  function: (attribute
    attribute: (identifier) @_check)) @test.check
  (#eq? @_check "assert_that"))

; Statements that change state shared beyond a test: a global, or the process environment.
(global_statement) @test.shared_state

((assignment
  left: (subscript
    value: (attribute
      object: (identifier) @_os
      attribute: (identifier) @_environ))) @test.shared_state
  (#eq? @_os "os")
  (#eq? @_environ "environ"))

((delete_statement
  (subscript
    value: (attribute
      object: (identifier) @_os
      attribute: (identifier) @_environ))) @test.shared_state
  (#eq? @_os "os")
  (#eq? @_environ "environ"))

; A test turned off with no condition: a skip mark, an expected failure that passes silently when
; the test starts passing, or a skip as the test body's own statement. A skip under an `if` or a
; `skipif` mark says when the test can't run, so it is left alone.
((decorator
  [
    (attribute
      object: (attribute
        object: (identifier) @_pytest
        attribute: (identifier) @_mark)
      attribute: (identifier) @_skip)
    (call
      function: (attribute
        object: (attribute
          object: (identifier) @_pytest
          attribute: (identifier) @_mark)
        attribute: (identifier) @_skip))
  ]) @finding.skipped-test
  (#eq? @_pytest "pytest")
  (#eq? @_mark "mark")
  (#any-of? @_skip "skip" "xfail"))

((decorator
  [
    (attribute
      object: (identifier) @_unittest
      attribute: (identifier) @_skip)
    (call
      function: (attribute
        object: (identifier) @_unittest
        attribute: (identifier) @_skip))
  ]) @finding.skipped-test
  (#eq? @_unittest "unittest")
  (#any-of? @_skip "skip" "expectedFailure"))

((keyword_argument
  name: (identifier) @_strict
  value: (true)) @unless.skipped-test
  (#eq? @_strict "strict"))

((function_definition
  body: (block
    (call
      function: (attribute
        object: (identifier) @_owner
        attribute: (identifier) @_skip)) @finding.skipped-test))
  (#any-of? @_owner "pytest" "self")
  (#any-of? @_skip "skip" "skipTest"))

; A test that expects any exception at all, so it passes when the code fails for the wrong reason.
((call
  function: (attribute
    object: (identifier) @_owner
    attribute: (identifier) @_raises)
  arguments: (argument_list
    .
    (identifier) @_exception)) @finding.broad-expected-error
  (#any-of? @_owner "pytest" "self")
  (#any-of? @_raises "raises" "assertRaises" "assertRaisesRegex")
  (#any-of? @_exception "Exception" "BaseException"))

; A member access, so chains of them can be measured.
(attribute) @chain.link

; Expressions whose copies within a function are duplication: calls, member accesses, indexing
; and arithmetic. A type annotation such as `str | None` isn't computed, so its copies aren't.
([
  (call)
  (attribute)
  (subscript)
  (binary_operator)
] @expression.repeatable
  (#not-has-ancestor? @expression.repeatable type))

; What an assignment or increment writes to, so an expression that reads it is known to change.
[
  (assignment
    left: (_) @write.target)
  (augmented_assignment
    left: (_) @write.target)
]

; A call made for its effect, its value discarded: copies of it each do something.
[
  (block
    (call) @call.discarded)
  (block
    (await
      (call) @call.discarded))
]

; A returned value: each early return computes it once, on its own way out.
(return_statement
  (_) @expression.returned)

; A call whose result something else ends, such as a span: a `with` block, the caller it is
; returned to, or the object it is stored on.
[
  (with_item
    value: (call) @call.handed_off)
  (with_item
    value: (as_pattern
      (call) @call.handed_off))
  (return_statement
    (call) @call.handed_off)
  (assignment
    left: (attribute)
    right: (call) @call.handed_off)
]

; The name a call's result is bound to, such as the span a start returns.
(assignment
  left: (identifier) @binding.name
  right: (call) @binding.value)

; A name stored on an object, which then owns what it holds.
(assignment
  left: (attribute)
  right: (identifier) @binding.handed_off)

; Names the code refers to, for dead-symbol: every identifier other than where it is defined.
(identifier) @reference.name

; An abstract class or protocol, and the classes that build on a base, for single-impl-abstraction.
((class_definition
  name: (identifier) @abstraction.name
  superclasses: (argument_list
    [
      (identifier) @_base
      (attribute
        attribute: (identifier) @_base)
    ]))
  (#any-of? @_base "ABC" "Protocol"))

; CWE-369: a literal zero divisor.
((binary_operator
  operator: ["/" "//" "%"]
  right: [(integer) (float)] @_zero_divisor) @finding.divide-by-zero
  (#any-of? @_zero_divisor "0" "00" "0.0" "0." ".0" "0x0" "0o0" "0b0"))

((class_definition
  name: (identifier) @abstraction.name
  superclasses: (argument_list
    (keyword_argument
      name: (identifier) @_metaclass
      value: [
        (identifier) @_meta
        (attribute
          attribute: (identifier) @_meta)
      ])))
  (#eq? @_metaclass "metaclass")
  (#eq? @_meta "ABCMeta"))

; A class with a method left for subclasses to write: a body of only pass, ... or
; raise NotImplementedError.
((class_definition
  name: (identifier) @abstraction.name
  body: (block
    (function_definition
      body: (block
        .
        [
          (pass_statement)
          (ellipsis)
          (expression_statement
            (ellipsis))
          (raise_statement
            [
              (identifier) @_not_implemented
              (call
                function: (identifier) @_not_implemented)
            ])
        ]
        .))))
  (#eq? @_not_implemented "NotImplementedError"))

(class_definition
  superclasses: (argument_list
    [
      (identifier) @implementation.base
      (attribute
        attribute: (identifier) @implementation.base)
      (subscript
        value: (identifier) @implementation.base)
    ]))

; Decorated, so a framework can reach it by registering it, as @app.route and @pytest.fixture do.
(decorated_definition
  definition: (_) @visibility.public)

; Statements that leave the block they are in, so code holding one can't move into a function.
[
  (return_statement)
  (break_statement)
  (continue_statement)
] @flow.exit

; A method of a class with a base can override one the base calls, as http.server's handlers do.
(class_definition
  superclasses: (argument_list)
  body: (block
    [
      (function_definition) @visibility.public @method.override
      (decorated_definition
        definition: (function_definition) @visibility.public @method.override)
    ]))

; CWE-1056: a parameter that takes any number of arguments, in a function at module level or a
; method of a class that extends nothing. A method of a class that extends another may override
; one whose signature it must keep, and a function inside a function is usually a decorator's
; wrapper, where *args and **kwargs pass every call through unchanged.
(module
  [
    (function_definition
    parameters: (parameters
      [
            (list_splat_pattern)
            (dictionary_splat_pattern)
            (typed_parameter
              [
                (list_splat_pattern)
                (dictionary_splat_pattern)
              ])
          ] @finding.variadic-parameter))
    (decorated_definition
      definition: (function_definition
        parameters: (parameters
          [
                (list_splat_pattern)
                (dictionary_splat_pattern)
                (typed_parameter
                  [
                    (list_splat_pattern)
                    (dictionary_splat_pattern)
                  ])
              ] @finding.variadic-parameter)))
  ])

(class_definition
  !superclasses
  body: (block
    [
      (function_definition
      parameters: (parameters
        [
              (list_splat_pattern)
              (dictionary_splat_pattern)
              (typed_parameter
                [
                  (list_splat_pattern)
                  (dictionary_splat_pattern)
                ])
            ] @finding.variadic-parameter))
      (decorated_definition
        definition: (function_definition
          parameters: (parameters
            [
                  (list_splat_pattern)
                  (dictionary_splat_pattern)
                  (typed_parameter
                    [
                      (list_splat_pattern)
                      (dictionary_splat_pattern)
                    ])
                ] @finding.variadic-parameter)))
    ]))

; Values checked by common test frameworks, for deterministic test-quality checks.

((call
  function: (attribute object: (identifier) @_self attribute: (identifier) @_check)
  arguments: (argument_list . (_) @test.value)) @test.constant
  (#eq? @_self "self")
  (#any-of? @_check "assertTrue" "assertFalse" "assertIsNone" "assertIsNotNone"))
((call
  function: (attribute object: (identifier) @_self attribute: (identifier) @_check)
  arguments: (argument_list . (_) @test.value (_) @test.value)) @test.constant
  (#eq? @_self "self")
  (#any-of? @_check "assertEqual" "assertNotEqual" "assertGreater" "assertGreaterEqual" "assertLess" "assertLessEqual"))

; A module's top-level imports, for cyclic-import: the module each names, the names a
; `from ... import` takes from it, and the name `import` binds the whole module to. Imports under
; `if TYPE_CHECKING:` or inside a function are not top-level, so they make no cycle at run time.
; A name a `from ... import` takes may be a submodule, as `from . import billing` imports billing.py.
(module
  (import_from_statement
    module_name: (_) @import.module
    name: (dotted_name) @import.name @import.submodule) @import.statement)

(module
  (import_from_statement
    module_name: (_) @import.module
    name: (aliased_import
      name: (dotted_name) @import.name @import.submodule)) @import.statement)

(module
  (import_from_statement
    module_name: (_) @import.module
    (wildcard_import) @import.name) @import.statement)

(module
  (import_statement
    name: (dotted_name) @import.module @import.binding) @import.statement)

(module
  (import_statement
    name: (aliased_import
      name: (dotted_name) @import.module
      alias: (identifier) @import.binding)) @import.statement)

; An attribute read through a name, `billing.charge`, so each import counts the names it supplies.
(attribute
  object: (identifier) @import.via
  attribute: (identifier) @import.used)

(function_definition "async") @async.function

((call
  function: (attribute
    object: (identifier) @_module
    attribute: (identifier) @_blocking)) @finding.blocking-async-test
  (#eq? @_module "subprocess")
  (#any-of? @_blocking "run" "call" "check_call" "check_output" "getoutput" "getstatusoutput"))

((call
  function: (attribute
    object: (identifier) @_module
    attribute: (identifier) @_blocking)) @finding.blocking-async-test
  (#eq? @_module "time")
  (#eq? @_blocking "sleep"))

; Fields and enum members, whose names the vocabulary checks read.
(class_definition
  body: (block
    (assignment
      left: (identifier) @field.name)))

(class_definition
  body: (block
    (function_definition
      name: (identifier) @_initializer
      body: (block
        (assignment
          left: (attribute
            object: (identifier) @_instance
            attribute: (identifier) @field.name)))))
  (#eq? @_initializer "__init__")
  (#eq? @_instance "self"))

; A name assigned at the top level of a module, for a file hook to tell an Alembic revision, which
; defines `revision` and `down_revision`, from an ordinary module.
(module
  (assignment
    left: (identifier) @toplevel.name))
