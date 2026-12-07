((method_invocation object: (_) @_files name: (identifier) @_write
   arguments: (argument_list .
     (method_invocation object: (_) @_path name: (identifier) @_of
       arguments: (argument_list . (_) @artifact.target .))))
 (#eq? @_files "java.nio.file.Files") (#eq? @_path "java.nio.file.Path") (#eq? @_of "of")
 (#any-of? @_write "write" "writeString"))

[(line_comment) (block_comment)] @artifact.comment
