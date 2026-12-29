; A function's name follows the namespace or type it belongs to, as `total` does in
; `fn shop.Order.total(o: Order)`. Behind a type's name it is that type's method.
((fn_item
  "fn"
  .
  name: (identifier) @name
  .
  [
    (type_parameters)
    (parameters)
  ]) @definition.function
  (#not-has-ancestor? @definition.function impl_item trait_item service_item layer_item))

; What a trait, a service or an implementation of one declares belongs to it.
((fn_item
  "fn"
  .
  name: (identifier) @name
  .
  [
    (type_parameters)
    (parameters)
  ]) @definition.method
  (#has-ancestor? @definition.method impl_item trait_item service_item layer_item))

((fn_item
  name: (identifier) @_owner
  .
  name: "."
  .
  name: (identifier) @name
  .
  [
    (type_parameters)
    (parameters)
  ]) @definition.function
  (#not-any-prefix? @_owner "A" "B" "C" "D" "E" "F" "G" "H" "I" "J" "K" "L" "M" "N" "O" "P" "Q" "R" "S" "T" "U" "V" "W" "X" "Y" "Z"))

((fn_item
  name: (identifier) @_owner
  .
  name: "."
  .
  name: (identifier) @name
  .
  [
    (type_parameters)
    (parameters)
  ]) @definition.method
  (#any-prefix? @_owner "A" "B" "C" "D" "E" "F" "G" "H" "I" "J" "K" "L" "M" "N" "O" "P" "Q" "R" "S" "T" "U" "V" "W" "X" "Y" "Z"))

; Types
(struct_item
  name: (identifier) @name
  .
  [
    (type_parameters)
    "{"
  ]) @definition.class

(enum_item
  name: (identifier) @name
  .
  [
    (type_parameters)
    "{"
  ]) @definition.class

(trait_item
  name: (identifier) @name
  .
  [
    (type_parameters)
    "{"
  ]) @definition.interface

(service_item
  name: (identifier) @name
  .
  [
    (type_parameters)
    "{"
  ]) @definition.interface

(type_item
  name: (identifier) @name
  .
  [
    (type_parameters)
    "="
  ]) @definition.type

; Constants
(const_item
  name: (identifier) @name
  .
  ":") @definition.constant
