((call_expression function: (member_expression
   object: (call_expression function: (identifier) @_require
     arguments: (arguments . (string) @_module .))
   property: (property_identifier) @_method)
   arguments: (arguments . (_) @artifact.target))
 (#eq? @_require "require")
 (#any-of? @_module "\"node:fs\"" "'node:fs'" "\"fs\"" "'fs'")
 (#any-of? @_method "writeFile" "writeFileSync" "appendFile" "appendFileSync"))

(comment) @artifact.comment
