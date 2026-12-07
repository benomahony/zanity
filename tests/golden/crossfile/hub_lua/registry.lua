local billing = require("billing")
local shipping = require("shipping")
local tax = require("tax")

return { billing.handle, shipping.handle, tax.handle }
