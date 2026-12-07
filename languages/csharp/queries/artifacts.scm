((invocation_expression function: (member_access_expression) @_sink
   arguments: (argument_list . (argument (_) @artifact.target)))
 (#any-of? @_sink "System.IO.File.WriteAllText" "System.IO.File.WriteAllLines"
                  "System.IO.File.WriteAllBytes" "System.IO.File.AppendAllText"
                  "System.IO.File.AppendAllLines"))

(comment) @artifact.comment
