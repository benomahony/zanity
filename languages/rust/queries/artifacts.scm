((call_expression
   function: (scoped_identifier) @_sink
   arguments: (arguments . (_) @artifact.target))
 (#any-of? @_sink "std::fs::write" "::std::fs::write"))

[(line_comment) (block_comment)] @artifact.comment
