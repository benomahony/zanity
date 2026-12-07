((call_expression
  . (_) @_sink
  (call_suffix (value_arguments .
    (value_argument name: (value_argument_label) @_label value: (_) @artifact.target))))
 (#eq? @_sink "FileManager.default.createFile") (#eq? @_label "atPath"))

(comment) @artifact.comment
