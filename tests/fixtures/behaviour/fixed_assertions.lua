#!/usr/bin/env lua
-- The checked module verifies that assertion checks do not format values or discard results.
package.path = arg[1] .. "/?.lua;" .. package.path
require("assertions")
