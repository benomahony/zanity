; Definitions
(procedure_declaration
  name: (identifier) @local.definition.function)

(overloaded_procedure_declaration
  name: (identifier) @local.definition.function)

(struct_declaration
  name: (identifier) @local.definition.type)

(enum_declaration
  name: (identifier) @local.definition.type)

(union_declaration
  name: (identifier) @local.definition.type)

(parameter
  name: (identifier) @local.definition.parameter)

(default_parameter
  name: (identifier) @local.definition.parameter)

(named_type
  name: (identifier) @local.definition.var)

; `x := 1` declares x; `x = 1` only writes to it.
(assignment_statement
  left: (identifier) @local.definition.var
  ":=")

(var_declaration
  left: (identifier) @local.definition.var)

(variable_declaration
  left: (identifier) @local.definition.var)

(const_declaration
  left: (identifier) @local.definition.constant)

(for_statement
  left: (identifier) @local.definition.var)

(for_statement
  left: (unary_expression
    argument: (identifier) @local.definition.var))

(field
  name: (identifier) @local.definition.field)

(import_declaration
  alias: (identifier) @local.definition.import)

; References
(identifier) @local.reference

; Scopes
[
  (source_file)
  (procedure)
  (block)
  (for_statement)
  (if_statement)
  (switch_statement)
  (switch_case)
] @local.scope
