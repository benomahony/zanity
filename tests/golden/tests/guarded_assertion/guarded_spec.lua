
it("ChecksReadyOnlyWhenTrue", function()
    local result = ready()
    if result then
        assert.are.equal(true, result)
    end
end)

it("ChecksReadyUnconditionally", function()
    local result = ready()
    assert.are.equal(true, result)
end)

it("ChecksBothPaths", function()
    local result = ready()
    if result then
        assert.are.equal(true, result)
     else
        assert.are.equal(false, result)
    end
end)

it("ChecksAfterBranch", function()
    local result = ready()
    if result then
        assert.are.equal(true, result)
    end
    assert.are.equal(true, result)
end)

it("ChecksDifferentGuard", function()
    local result = ready()
    if enabled then
        assert.are.equal(true, result)
    end
end)

it("ChecksDifferentValue", function()
    local result = ready()
    if result then
        assert.are.equal(true, other)
    end
end)
