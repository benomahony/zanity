((call_expression function: (field_expression) @_sink
  arguments: (arguments (anonymous_struct_initializer
    (initializer_list (assignment_expression
      left: (field_expression member: (identifier) @_field) right: (_) @artifact.target)))))
 (#any-of? @_sink "std.Io.Dir.cwd().writeFile" "std.fs.cwd().writeFile")
 (#eq? @_field "sub_path"))
(comment) @artifact.comment
