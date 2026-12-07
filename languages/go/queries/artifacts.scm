((import_spec !name path: (interpreted_string_literal) @_module) @artifact.import
 (#eq? @_module "\"os\""))

((call_expression
   function: (selector_expression operand: (identifier) @_os field: (field_identifier) @_write)
   arguments: (argument_list . (_) @artifact.target))
 (#eq? @_os "os") (#eq? @_write "WriteFile"))

((short_var_declaration left: (expression_list (identifier) @artifact.shadow))
 (#eq? @artifact.shadow "os"))

((parameter_declaration name: (identifier) @artifact.shadow) (#eq? @artifact.shadow "os"))

(comment) @artifact.comment
