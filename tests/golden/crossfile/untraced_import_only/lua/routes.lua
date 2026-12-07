local lapis = require("lapis")
local app = lapis.Application()
app:get("/orders", function(self)
    return self.params
end)
