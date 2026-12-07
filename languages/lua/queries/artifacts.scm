((function_call name: (dot_index_expression) @_open
  arguments: (arguments . (_) @artifact.target . (string) @_mode))
 (#eq? @_open "io.open")
 (#any-of? @_mode "\"w\"" "'w'" "\"wb\"" "'wb'" "\"w+\"" "'w+'" "\"a\"" "'a'" "\"ab\"" "'ab'"))

(comment) @artifact.comment
