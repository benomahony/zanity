# Lines whose whole value is one quoted string: a shell array element or a bare path argument.
"bin/afk.sh"
  "a"
"a" # c
"
"a" "b"
"bin/afk.sh" tail
x="bin/afk.sh"
echo "bin/afk.sh"
  # "a"
"pytest -n 0"