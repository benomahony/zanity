//! A language's compiled queries and the rules selected for it.
const std = @import("std");
const capture_ids = @import("capture_ids.zig");
const Vocabulary = capture_ids.Vocabulary;
const assert = @import("assert.zig");
const Allocator = std.mem.Allocator;
const captures = @import("captures.zig");
const language = @import("language.zig");
const rules = @import("rules.zig");
const unread = @import("unread.zig");

pub const Checker = struct {
    loaded: language.Loaded,
    compiled: captures.Compiled,
    vocabulary: Vocabulary,
    enabled: rules.RuleSet,

    pub fn initChecker(gpa: Allocator, loaded: language.Loaded, requested: rules.RuleSet) !Checker {
        if (requested.len == 0) assert.panic("initializing a checker without rules; pass a nonempty selection", .{});
        const adapter = loaded.adapter;
        if (adapter.name.len == 0) assert.panic("initializing a checker for an unnamed adapter", .{});
        return initProjectChecker(gpa, loaded, requested, false);
    }

    pub fn initProjectChecker(gpa: Allocator, loaded: language.Loaded, requested: rules.RuleSet, api: bool) !Checker {
        if (requested.len == 0) assert.panic("building a {s} checker with no rules requested; runCheck always requests at least one", .{loaded.adapter.name});
        const compiled = try captures.Compiled.initCompiled(gpa, loaded.query);
        _ = unread.disableUnread(loaded.query, compiled, api);
        var checker: Checker = .{
            .loaded = loaded,
            .compiled = compiled,
            .vocabulary = Vocabulary.lookup(compiled),
            .enabled = .{},
        };
        checker.selectProjectRules(requested, api);
        if (checker.enabled.len > requested.len) assert.panic("{s} enabled {d} rules from {d} requests; selectRules() must keep only supported requests", .{ loaded.adapter.name, checker.enabled.len, requested.len });
        return checker;
    }

    /// Turns on each requested rule, each a named check, that applies to this language and turns
    /// off the rest, so only those checks report findings in its files.
    pub fn selectRules(self: *Checker, requested: rules.RuleSet) void {
        if (requested.len == 0) assert.panic("selecting an empty rule set for a checker", .{});
        const loaded = self.loaded;
        const adapter = loaded.adapter;
        if (adapter.name.len == 0) assert.panic("selecting rules for an unnamed checker", .{});
        self.selectProjectRules(requested, true);
    }

    pub fn selectProjectRules(self: *Checker, requested: rules.RuleSet, api: bool) void {
        if (requested.len == 0) assert.panic("selecting no rules for {s}; settings must retain at least one requested rule", .{self.loaded.adapter.name});
        self.enabled = .{};
        for (requested.names()) |name| {
            if (!api and std.mem.eql(u8, name, "undocumented-response")) continue;
            if (language.applies(self.loaded.adapter, name)) self.enabled.include(name);
        }
        if (self.enabled.len > requested.len) assert.panic("{s} supports {d} of {d} requested rules; selection cannot introduce rules", .{ self.loaded.adapter.name, self.enabled.len, requested.len });
    }
};
