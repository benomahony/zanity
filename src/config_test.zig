const std = @import("std");
const assert = @import("assert.zig");
const config = @import("config.zig");
const config_toml = @import("config_toml.zig");
const rules = @import("rules.zig");

fn parsed(arena: std.mem.Allocator, text: []const u8) !config.Config {
    if (text.len == 0) assert.panic("parsing an empty test config; pass the TOML under test", .{});
    const result = try config_toml.parseConfig(try arena.dupe(u8, text));
    if (result.exclude_len > config.max_excludes) assert.panic("parsed {d} exclude patterns in room for {d}; parseConfig() must refuse lists longer than max_excludes", .{ result.exclude_len, config.max_excludes });
    return result;
}

fn expectProblem(text: []const u8, expected: []const u8) !void {
    if (!std.mem.startsWith(u8, expected, config.file_name)) assert.panic("expected problem '{s}' should start with the file name; start the expected problem with zanity.toml:<line>:", .{expected});
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    try std.testing.expectError(error.InvalidConfig, parsed(arena_state.allocator(), text));
    try std.testing.expectEqualStrings(expected, config.lastConfigProblem());
    if (config.lastConfigProblem().len == 0) assert.panic("the problem for '{s}' is empty; fail() must record a description of the problem", .{text});
}

test "a zanity.toml chooses rules, excludes paths and sets concurrency" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const c = try parsed(arena_state.allocator(),
        \\# which rules run
        \\rules = ["recursion", "long-function", 'NASA02']
        \\exclude = [
        \\    "vendor/",   # third-party
        \\    "tests/golden/**",
        \\]
        \\
        \\[infer]
        \\concurrency = 1_6
        \\threshold = 0.95
        \\url = "http://127.0.0.1:8009/"
        \\model = 'kev-latest'
        \\api_key_env = "KEV_API_KEY"
        \\
    );
    try std.testing.expect(c.rules.?.enabled("recursion"));
    try std.testing.expect(c.rules.?.enabled("unbounded-loop"));
    try std.testing.expect(!c.rules.?.enabled("duplicate-name"));
    try std.testing.expectEqual(@as(usize, 2), c.exclude_len);
    try std.testing.expectEqualStrings("tests/golden/**", c.exclude[1]);
    try std.testing.expectEqual(@as(?u32, 16), c.concurrency);
    try std.testing.expectEqual(@as(?f64, 0.95), c.threshold);
    try std.testing.expectEqualStrings("http://127.0.0.1:8009/", c.url.?);
    try std.testing.expectEqualStrings("kev-latest", c.model.?);
    try std.testing.expectEqualStrings("KEV_API_KEY", c.api_key_env.?);
}

test "[infer] max_request_bytes caps --infer's requests, and is unset unless written" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    try std.testing.expectEqual(@as(?u32, 250_000), (try parsed(arena_state.allocator(), "[infer]\nmax_request_bytes = 250_000\n")).max_request_bytes);
    try std.testing.expectEqual(@as(?u32, null), (try parsed(arena_state.allocator(), "[infer]\nconcurrency = 4\n")).max_request_bytes);
}

test "[infer] enabled turns --infer on for every check" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    try std.testing.expect((try parsed(arena_state.allocator(), "[infer]\nenabled = true\n")).infer);
    try std.testing.expect(!(try parsed(arena_state.allocator(), "[infer]\nenabled = false\n")).infer);
    try std.testing.expect(!(try parsed(arena_state.allocator(), "[infer]\nconcurrency = 4\n")).infer);
}

test "a [rules] table at the end selects and disables rules, as zanity init writes it" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const c = try parsed(arena_state.allocator(),
        \\exclude = ["vendor/"]
        \\
        \\[infer]
        \\concurrency = 4
        \\
        \\[rules]
        \\select = ["all"]
        \\disable = [
        \\  "long-file",
        \\  # "recursion",
        \\]
        \\
    );
    const chosen = c.selection(false);
    try std.testing.expect(chosen.enabled("restated-type"));
    try std.testing.expect(chosen.enabled("recursion"));
    try std.testing.expect(!chosen.enabled("long-file"));
    try std.testing.expectEqual(@as(?u32, 4), c.concurrency);
    try expectProblem("[rules]\nrules = [\"all\"]\n", "zanity.toml:2: 'rules' isn't a [rules] setting; the settings are select and disable.");
    try expectProblem("[rules]\nselect = []\n", "zanity.toml:2: 'select' is empty, so nothing would run; list at least one rule, or remove it to run the defaults.");
}

test "'all' enables every rule, as --production does" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const c = try parsed(arena_state.allocator(), "rules = [\"all\"]\ndisable = [\"long-file\"]\n");
    const chosen = c.selection(false);
    try std.testing.expect(chosen.enabled("restated-type"));
    try std.testing.expect(chosen.enabled("wide-scope"));
    try std.testing.expect(!chosen.enabled("long-file"));
    try std.testing.expectEqual(rules.all.len - 1, chosen.len);
}

test "disable removes rules from the defaults" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const c = try parsed(arena_state.allocator(), "disable = [\"duplicate-name\", \"name-drift\"]\n");
    const chosen = c.selection(false);
    try std.testing.expect(!chosen.enabled("duplicate-name"));
    try std.testing.expect(!chosen.enabled("name-drift"));
    try std.testing.expect(chosen.enabled("long-function"));
}

test "production adds every other rule to the defaults, without what disable removes" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const c = try parsed(arena_state.allocator(), "disable = [\"recursion\"]\n");
    try std.testing.expect(!c.selection(false).enabled("assertion-density"));
    const chosen = c.selection(true);
    try std.testing.expect(chosen.enabled("assertion-density"));
    try std.testing.expect(chosen.enabled("long-function"));
    try std.testing.expect(!chosen.enabled("recursion"));
    try std.testing.expect(chosen.enabled("misleading-error"));
    try std.testing.expectEqual(rules.all.len - 1, chosen.len);
}

test "the deprecated select 'strict' still runs every rule, and records its line for the warning" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const c = try parsed(arena_state.allocator(), "[rules]\nselect = [\"strict\"]\n");
    try std.testing.expectEqual(rules.all.len, c.selection(false).len);
    try std.testing.expectEqual(@as(u32, 2), c.strict_line);
}

test "term-meaning accepts the threshold advertised by the semantic schema" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const custom = try parsed(arena, "[semantic]\nterm-meaning = 0.1\n");
    try std.testing.expectEqual(@as(?f64, 0.1), custom.semantic.@"term-meaning");
    try std.testing.expectEqual(@as(?f64, null), custom.semantic.@"intent-mismatch");
    const maximum = try parsed(arena, "[semantic]\nterm-meaning = 1.0\n");
    try std.testing.expectEqual(@as(?f64, 1.0), maximum.semantic.@"term-meaning");
    const unset = try parsed(arena, "[semantic]\nenabled = false\n");
    try std.testing.expectEqual(@as(?f64, null), unset.semantic.@"term-meaning");
    try expectProblem("[semantic]\nterm-meaning = 0.0\n", "zanity.toml:2: term-meaning is 0; it must be above 0 and at most 1, such as 0.85 to report only scores of 0.85 and up.");
    try expectProblem("[semantic]\nterm-meaning = 1.1\n", "zanity.toml:2: term-meaning is 1.1; it must be above 0 and at most 1, such as 0.85 to report only scores of 0.85 and up.");
}

test "mistakes in zanity.toml name the line and what to write" {
    try expectProblem("rules = [\"recursions\"]\n", "zanity.toml:1: 'recursions' isn't a rule; the rules are listed in the README, 'all' names every rule, and 'zanity check --rules' takes the same names.");
    try expectProblem("\ndisabled = []\n", "zanity.toml:2: 'disabled' isn't a setting; the settings are exclude and, under [rules], select and disable, and under [infer], enabled, url, model, api_key_env, concurrency, threshold and max_request_bytes.");
    try expectProblem("[inference]\n", "zanity.toml:1: '[inference]' isn't a table zanity knows; the tables are [rules], [infer], [semantic], [paths.\"<pattern>\"], [questions.\"<name>\"], [vocabulary], [limits], [domains.<name>] and [contexts.<name>].");
    try expectProblem("[contexts]\n", "zanity.toml:1: '[contexts]' needs a name, such as [contexts.billing].");
    try expectProblem("[vocabulary.words]\n", "zanity.toml:1: '[vocabulary.words]' isn't a table zanity knows; the tables inside [vocabulary] are synonyms and terms.<word>.");
    try expectProblem("[contexts.billing]\ninclude = [\"\"]\n", "zanity.toml:2: an include pattern of [billing] is empty; name the files it covers.");
    try expectProblem("[contexts.billing]\nexports = [\"\"]\n", "zanity.toml:2: an exports pattern of [billing] is empty; name the files other contexts may import.");
    try expectProblem("[domains.commerce]\nexports = [\"src/api.py\"]\n", "zanity.toml:2: [domains.commerce] can't have exports; only a context has a public surface, so declare it as [contexts.commerce].");
    try expectProblem("[paths]\n", "zanity.toml:1: '[paths]' needs a pattern for the files it covers, such as [paths.\"tests/**\"].");
    try expectProblem("[paths.\"\"]\n", "zanity.toml:1: a [paths] pattern is empty; name the files it covers, such as \"tests/**\".");
    try expectProblem("[paths.\"tests/\"]\nrules = [\"recursion\"]\n", "zanity.toml:2: 'rules' isn't a [paths] setting; the only one is disable.");
    try expectProblem("[infer]\nconcurrency = 500\n", "zanity.toml:2: concurrency is 500; it must be between 1 and 64.");
    try expectProblem("[infer]\nmax_request_bytes = 0\n", "zanity.toml:2: max_request_bytes is 0; it must be between 1 and 4294967295 bytes, such as max_request_bytes = 250000.");
    try expectProblem("[infer]\nthreshold = 1.5\n", "zanity.toml:2: threshold is 1.5; it must be above 0 and at most 1, such as 0.9 to report only what the model is at least 90% sure of.");
    try expectProblem("[infer]\nthreshold = high\n", "zanity.toml:2: 'threshold' needs a number, such as threshold = 0.9.");
    try expectProblem("[infer]\nenabled = truely\n", "zanity.toml:2: 'enabled' needs true or false, not 'truely'; write enabled = true or enabled = false.");
    try expectProblem("[infer]\nurl = \"http://user@kev:8009\"\n", "zanity.toml:2: url is 'http://user@kev:8009', which has '@' at byte 11; use only letters, digits and '-._~:/[]%', such as \"http://127.0.0.1:8009\".");
    try expectProblem("[infer]\nurl = \"http://:8009\"\n", "zanity.toml:2: url is 'http://:8009', which isn't a URL; write one such as \"http://127.0.0.1:8009\".");
    try expectProblem("[infer]\nmodel = \"kev'latest\"\n", "zanity.toml:2: model is 'kev'latest', which has ''' at byte 3; use only letters, digits and '-._:/', such as \"kev-latest\".");
    try expectProblem("[infer]\nmodel = \"kev latest\"\n", "zanity.toml:2: model is 'kev latest', which has ' ' at byte 3; use only letters, digits and '-._:/', such as \"kev-latest\".");
    try expectProblem("[infer]\napi_key_env = \"KEV-KEY\"\n", "zanity.toml:2: api_key_env is 'KEV-KEY', which has '-' at byte 3; use only letters, digits and '_', such as \"KEV_API_KEY\".");
    try expectProblem("[infer]\napi_key_env = \"1KEY\"\n", "zanity.toml:2: api_key_env is '1KEY', which starts with a digit; name an environment variable, such as \"KEV_API_KEY\".");
    try expectProblem("[infer]\nenabled = yes\n", "zanity.toml:2: 'enabled' needs true or false, such as enabled = true.");
    try expectProblem("[infer]\nmodels = \"x\"\n", "zanity.toml:2: 'models' isn't an [infer] setting; the settings are enabled, url, model, api_key_env, concurrency, threshold and max_request_bytes.");
    try expectProblem("[infer]\nurl = \"localhost:8009\"\n", "zanity.toml:2: url is 'localhost:8009'; it must start with http:// or https://, such as \"http://127.0.0.1:8009\".");
    try expectProblem("[infer]\nmodel = \"\"\n", "zanity.toml:2: 'model' is empty; name one, or remove the line to use the default.");
    try expectProblem("rules = []\n", "zanity.toml:1: 'rules' is empty, so nothing would run; list at least one rule, or remove it to run the defaults.");
    try expectProblem("exclude = [\"a\" \"b\"]\n", "zanity.toml:1: items in 'exclude' must be separated by commas, such as [\"a\", \"b\"].");
    try expectProblem("rules = [\"recursion\"] extra\n", "zanity.toml:1: unexpected 'e' after a value; put each setting on its own line.");
    try expectProblem("[questions.\"mine\"]\nquestion = \"Does it?\"\nfinding = \"It does\"\n", "zanity.toml:1: [questions.\"mine\"] has no fix; a question of your own needs a question, a finding and a fix.");
    try expectProblem("[questions.\"long-function\"]\nthreshold = 0.9\n", "zanity.toml:1: 'long-function' is a deterministic rule, not a question, so there is nothing to retune; give your question a name of its own.");
    try expectProblem("[questions.\"cwe-15\"]\nseverity = \"fatal\"\n", "zanity.toml:2: severity must be \"error\", \"warning\" or \"information\".");
    try expectProblem("[questions.\"cwe-15\"]\nweight = 2\n", "zanity.toml:2: 'weight' isn't a question setting; the settings are question, finding, fix, severity, asks and threshold.");
}

test "a [questions] table adds a question, or retunes one of zanity's from what it asks" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const c = try parsed(arena_state.allocator(),
        \\[questions."payment-without-key"]
        \\question = "Does the function charge a card without an idempotency key?"
        \\finding = "A card is charged without an idempotency key"
        \\fix = "Pass the order's id as the idempotency key."
        \\severity = "error"
        \\threshold = 0.9
        \\
        \\[questions."cwe-15"]
        \\threshold = 0.95
        \\
    );
    const questions = c.questionRules();
    try std.testing.expectEqual(@as(usize, 2), questions.len);
    try std.testing.expectEqualStrings("payment-without-key", questions[0].name);
    try std.testing.expectEqual(rules.Severity.@"error", questions[0].severity);
    try std.testing.expectEqual(@as(?f64, 0.9), questions[0].threshold);
    try std.testing.expectEqualStrings((rules.find("cwe-15") orelse unreachable).question, questions[1].question);
    try std.testing.expectEqual(@as(?f64, 0.95), questions[1].threshold);
}

test "a [paths] section turns rules off for the files its pattern matches" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    var c = try parsed(arena_state.allocator(),
        \\disable = ["name-drift"]
        \\
        \\[paths."src/golden_test.zig"]
        \\disable = ["process-in-test", "filesystem-in-test"]
        \\
        \\[paths."tests/e2e/"]
        \\disable = ["network-in-test"]
        \\
        \\[paths."*_integration.py"]
        \\disable = ["database-in-test"]
        \\
    );
    c.dir = "/repo";
    try std.testing.expectEqual(@as(usize, 3), c.pathRules().len);
    try std.testing.expect(c.disabledAt("src/golden_test.zig", "process-in-test"));
    try std.testing.expect(!c.disabledAt("src/golden_test.zig", "network-in-test"));
    try std.testing.expect(!c.disabledAt("other/src/golden_test.zig", "process-in-test"));
    try std.testing.expect(c.disabledAt("tests/e2e/api/test_login.py", "network-in-test"));
    try std.testing.expect(!c.disabledAt("tests/unit/test_login.py", "network-in-test"));
    try std.testing.expect(c.disabledAt("deep/down/orders_integration.py", "database-in-test"));
    try std.testing.expect(!c.selection(false).enabled("name-drift"));
}

test "a zanity.toml's vocabulary bans words, maps aliases and scopes them to contexts" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const c = try parsed(arena_state.allocator(),
        \\[vocabulary]
        \\forbidden = ["util"]
        \\
        \\[vocabulary.synonyms]
        \\customer = ["client", "user"]
        \\
        \\[contexts.billing]
        \\include = ["src/billing/**"]
        \\exports = ["src/billing/__init__.py"]
        \\forbidden = ["discount"]
        \\
        \\[contexts.billing.synonyms]
        \\invoice = ["bill"]
        \\
    );
    const terms = c.vocabulary();
    try std.testing.expectEqual(@as(usize, 5), terms.len);
    try std.testing.expectEqualStrings("util", terms[0].word);
    try std.testing.expectEqualStrings("", terms[0].canonical);
    try std.testing.expectEqualStrings("customer", terms[2].canonical);
    try std.testing.expectEqual(@as(u8, 1), terms[4].scope);
    try std.testing.expectEqual(@as(usize, 1), c.scopes_len);
    try std.testing.expectEqualStrings("billing", c.scopes[0].name);
    try std.testing.expect(c.scopes[0].context);
    try std.testing.expect(c.scopes[0].exported("src/billing/__init__.py"));
    try std.testing.expect(!c.scopes[0].exported("src/billing/ledger.py"));
}

test "a [vocabulary.terms.<word>] table describes the word beside the aliases it replaces" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const c = try parsed(arena_state.allocator(),
        \\[vocabulary.terms.diagnostic]
        \\description = "A finding located within one document."
        \\synonyms = ["issue", "violation"]
        \\
        \\[vocabulary.terms.order]
        \\synonyms = ["purchase"]
        \\
    );
    const described = c.termDescriptions();
    try std.testing.expectEqual(@as(usize, 1), described.len);
    try std.testing.expectEqualStrings("diagnostic", described[0].word);
    try std.testing.expectEqualStrings("A finding located within one document.", described[0].text);
    const terms = c.vocabulary();
    try std.testing.expectEqual(@as(usize, 3), terms.len);
    try std.testing.expectEqualStrings("issue", terms[0].word);
    try std.testing.expectEqualStrings("diagnostic", terms[0].canonical);
    try std.testing.expectEqualStrings("order", terms[2].canonical);
}

test "a term table links its word to the type that carries its meaning" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const c = try parsed(arena_state.allocator(),
        \\[vocabulary.terms.finding]
        \\type = "Finding"
        \\
        \\[vocabulary.terms.store]
        \\description = "zanity's database."
        \\type = "Store"
        \\
    );
    const linked = c.termTypes();
    if (linked.len != 2) assert.panic("expected 2 linked types, got {d}", .{linked.len});
    const expected = [_][2][]const u8{ .{ "finding", "Finding" }, .{ "store", "Store" } };
    for (linked, expected) |l, e| if (!std.mem.eql(u8, l.word, e[0]) or !std.mem.eql(u8, l.type_name, e[1])) assert.panic("expected {s} linked to {s}, got {s} linked to {s}", .{ e[0], e[1], l.word, l.type_name });
    if (c.termDescriptions().len != 1) assert.panic("expected only store described, got {d} descriptions", .{c.termDescriptions().len});
}

test "a term's type refuses an empty name and a second type" {
    try expectProblem("[vocabulary.terms.order]\ntype = \"\"\n", "zanity.toml:2: the type of 'order' is empty; write the type's name as the code declares it, or remove the line.");
    try expectProblem("[vocabulary.terms.order]\ntype = \"Order\"\ntype = \"Cart\"\n", "zanity.toml:3: 'order' has two types; link the one that carries its meaning, and name the others for 'order' so they count as its own.");
}

test "a term table refuses another setting, an empty or second description, and a scope's terms" {
    try expectProblem("[vocabulary.terms.order]\nmeaning = \"x\"\n", "zanity.toml:2: 'meaning' isn't a term setting; [vocabulary.terms.order] takes description, synonyms and type.");
    try expectProblem("[vocabulary.terms.order]\ndescription = \"\"\n", "zanity.toml:2: the description of 'order' is empty; say what the project means by it, or remove the line.");
    try expectProblem("[vocabulary.terms.order]\ndescription = \"a\"\ndescription = \"b\"\n", "zanity.toml:3: 'order' has two descriptions; keep the one the project means.");
    try expectProblem("[vocabulary.terms.order]\ndescription = \"a\"\n[vocabulary.terms.order]\n", "zanity.toml:3: [vocabulary.terms.order] appears twice; describe each word in one table.");
    try expectProblem("[contexts.billing.terms]\n", "zanity.toml:1: '[contexts.terms]' isn't a table zanity knows; the only one inside [contexts] is synonyms, and words are described once, in [vocabulary.terms.<word>].");
}
