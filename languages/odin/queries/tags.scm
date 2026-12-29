; Procedures, whether they have a body, are only declared, or group others.
(procedure_declaration
  name: (identifier) @name) @definition.function

(overloaded_procedure_declaration
  name: (identifier) @name) @definition.function

; Types
(struct_declaration
  name: (identifier) @name) @definition.class

(enum_declaration
  name: (identifier) @name) @definition.class

(union_declaration
  name: (identifier) @name) @definition.class

; File-level constants
(source_file
  (const_declaration
    left: (identifier) @name
    right: [
      (number)
      (float)
      (string)
      (character)
      (boolean)
    ]) @definition.constant)
