; Path methods are only interpreted after seeing an unaliased pathlib binding in this module.
(module
  (import_from_statement module_name: (dotted_name) @_module name: (dotted_name) @_class) @artifact.import
  (#eq? @_module "pathlib") (#eq? @_class "Path"))

(assignment left: (identifier) @artifact.binding)
(named_expression name: (identifier) @artifact.binding)
(function_definition name: (identifier) @artifact.binding)
(class_definition name: (identifier) @artifact.binding)
(parameters (identifier) @artifact.binding)
(typed_parameter (identifier) @artifact.binding)
(default_parameter name: (identifier) @artifact.binding)
(aliased_import alias: (identifier) @artifact.binding)
((assignment left: (identifier) @artifact.shadow) (#eq? @artifact.shadow "Path"))
((parameters (identifier) @artifact.shadow) (#eq? @artifact.shadow "Path"))

((call function: (attribute
  object: (call function: (identifier) @_path arguments: (argument_list . (string) @artifact.target .))
  attribute: (identifier) @_method)) @_writer
  (#eq? @_path "Path") (#any-of? @_method "write_text" "write_bytes"))

; Only a single-statement, undecorated, same-file wrapper forwarding its first positional
; argument unchanged to Path(...).write_*(). The checker rejects a second binding of its name.
(module
  (function_definition
    name: (identifier) @artifact.wrapper
    parameters: (parameters . (identifier) @_parameter)
    body: (block .
      (call function: (attribute
        object: (call function: (identifier) @_ctor arguments: (argument_list . (identifier) @_forwarded .))
        attribute: (identifier) @_sink)) .)) @_wrapper
  (#eq? @_ctor "Path") (#eq? @_forwarded @_parameter)
  (#any-of? @_sink "write_text" "write_bytes"))

(call function: (identifier) @artifact.callee
      arguments: (argument_list . (string) @artifact.argument)) @artifact.call


(comment) @artifact.comment
((function_definition name: (identifier) @artifact.shadow) (#eq? @artifact.shadow "Path"))
((class_definition name: (identifier) @artifact.shadow) (#eq? @artifact.shadow "Path"))
((aliased_import alias: (identifier) @artifact.shadow) (#eq? @artifact.shadow "Path"))
((for_statement left: (identifier) @artifact.shadow) (#eq? @artifact.shadow "Path"))
