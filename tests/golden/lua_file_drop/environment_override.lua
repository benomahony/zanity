local _ENV = { io = { open = function(name) return name end } }
io.open("example.txt")
