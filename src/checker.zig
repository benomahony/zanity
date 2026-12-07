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
const ts = @import("ts.zig");

pub const Checker = struct {
    loaded: language.Loaded,
    compiled: captures.Compiled,
    vocabulary: Vocabulary,
    enabled: rules.RuleSet,
    /// The other pruning mode, compiled only when a watch changes padded-struct selection.
    /// The original query stays alive in one slot because its strings back the capture table.
    other_query: ?*ts.Query = null,
    padding: bool,

    pub fn initChecker(gpa: Allocator, loaded: language.Loaded, requested: rules.RuleSet) !Checker {
        if (requested.len == 0) assert.panic("building a {s} checker with no rules requested; runCheck always requests at least one", .{loaded.adapter.name});
        const compiled = try captures.Compiled.initCompiled(gpa, loaded.query);
        const enabled = supported(loaded.adapter, requested);
        const padding = enabled.enabled("padded-struct");
        _ = unread.disableUnread(loaded.query, compiled, padding);
        const checker: Checker = .{
            .loaded = loaded,
            .compiled = compiled,
            .vocabulary = Vocabulary.lookup(compiled),
            .enabled = enabled,
            .padding = padding,
        };
        if (checker.enabled.len > requested.len) assert.panic("{s} enabled {d} rules from {d} requests; selectRules() must keep only supported requests", .{ loaded.adapter.name, checker.enabled.len, requested.len });
        return checker;
    }

    /// Selects the supported rules this checker will run for the language.
    ///
    /// A watch keeps its query when unrelated rules change. Padding has two cached query modes
    /// because tree-sitter cannot re-enable a pattern on the same query.
    pub fn selectRules(self: *Checker, requested: rules.RuleSet) !void {
        if (self.compiled.query != self.loaded.query) assert.panic("{s} checker has different active match and analysis queries; switch both together", .{self.loaded.adapter.name});
        const enabled = supported(self.loaded.adapter, requested);
        const padding = enabled.enabled("padded-struct");
        if (self.padding != padding and self.vocabulary.layout_struct != null) {
            const next = self.other_query orelse try self.makeQuery(padding);
            if (next == self.loaded.query) assert.panic("{s} checker reused the active query for both padding modes; disabling patterns is irreversible", .{self.loaded.adapter.name});
            self.other_query = self.loaded.query;
            self.loaded.query = next;
            self.compiled.query = next;
        }
        self.padding = padding;
        self.enabled = enabled;
    }

    fn makeQuery(self: *const Checker, padding: bool) !*ts.Query {
        if (self.other_query != null) assert.panic("{s} already has an alternative query; reuse it on later watches", .{self.loaded.adapter.name});
        const fresh = try language.compileQueries(self.loaded.adapter);
        if (ts.ts_query_capture_count(fresh.query) != self.compiled.captureCount()) assert.panic("{s} query variants have different capture IDs; compile both from the same query source", .{self.loaded.adapter.name});
        _ = unread.disableUnread(fresh.query, self.compiled, padding);
        return fresh.query;
    }
};

fn supported(adapter: *const language.Adapter, requested: rules.RuleSet) rules.RuleSet {
    if (requested.len == 0) assert.panic("selecting no rules for {s}; settings must retain at least one requested rule", .{adapter.name});
    var enabled: rules.RuleSet = .{};
    for (requested.names()) |name| {
        if (language.applies(adapter, name)) enabled.include(name);
    }
    if (enabled.len > requested.len) assert.panic("{s} supports {d} of {d} requested rules; selection cannot introduce rules", .{ adapter.name, enabled.len, requested.len });
    return enabled;
}
