//! `--format sarif`: a check as one SARIF 2.1.0 log with one run, which GitHub code scanning,
//! GitLab, Azure DevOps and most security dashboards read.
const std = @import("std");
const assert = @import("assert.zig");
const rules = @import("rules.zig");
const PublishedFinding = @import("rows.zig").PublishedFinding;
const Places = @import("sarif_places.zig").Places;
const characterLength = @import("sarif_places.zig").characterLength;
const Region = @import("sarif_places.zig").Region;
const ArtifactLocation = @import("sarif_places.zig").ArtifactLocation;

const schema_uri = "https://docs.oasis-open.org/sarif/sarif/v2.1.0/errata01/os/schemas/sarif-schema-2.1.0.json";
const site = "https://benomahony.github.io/zanity/";

/// Words that may quote a file in another encoding. JSON is UTF-8, so a byte that is not is
/// written as U+FFFD, the replacement character.
const Words = struct {
    bytes: []const u8,

    pub fn jsonStringify(self: Words, json: *std.json.Stringify) !void {
        if (std.unicode.utf8ValidateSlice(self.bytes)) return json.write(self.bytes);
        if (self.bytes.len == 0) assert.panic("no bytes were taken for text that is not UTF-8", .{});
        try json.beginWriteRaw();
        const out = json.writer;
        try out.writeByte('"');
        var at: usize = 0;
        while (at < self.bytes.len) {
            const length = characterLength(self.bytes[at..]);
            if (length == 0) try out.writeAll("\u{FFFD}") else try std.json.Stringify.encodeJsonStringChars(self.bytes[at..][0..length], .{}, out);
            at += @max(length, 1);
        }
        if (at != self.bytes.len) assert.panic("wrote {d} of {d} bytes; characterLength() must not pass the end", .{ at, self.bytes.len });
        try out.writeByte('"');
        json.endWriteRaw();
    }
};

const Text = struct { text: Words };

/// The page of the site that describes a rule, written as its address.
const Page = struct {
    rule: []const u8,

    pub fn jsonStringify(self: Page, json: *std.json.Stringify) !void {
        if (self.rule.len == 0) assert.panic("linking to the page of a rule with no name", .{});
        if (rules.ruleIndex(self.rule) == null) assert.panic("linking to a page for {s}, but the site describes only zanity's own rules", .{self.rule});
        try json.print("\"{s}rules/#{s}\"", .{ site, self.rule });
    }
};

/// What a rule checks and how to fix what it finds. A finding a baseline kept may name a rule
/// zanity no longer has, which leaves only its id.
const Descriptor = struct {
    id: []const u8,
    shortDescription: ?Text = null,
    fullDescription: ?Text = null,
    help: ?Text = null,
    helpUri: ?Page = null,
    defaultConfiguration: ?struct { level: []const u8 } = null,
};

const Replacement = struct { deletedRegion: Region, insertedContent: Text };
const Change = struct { artifactLocation: ArtifactLocation, replacements: [1]Replacement };
const Fix = struct { description: Text, artifactChanges: [1]Change };
const Location = struct { physicalLocation: struct { artifactLocation: ArtifactLocation, region: Region } };

const Result = struct {
    ruleId: []const u8,
    ruleIndex: usize,
    level: []const u8,
    message: Text,
    locations: [1]Location,
    partialFingerprints: struct { @"zanityIdentity/v1": []const u8 },
    baselineState: ?[]const u8,
    fixes: ?[1]Fix,
    /// The advice for this finding, which may say more than its rule's.
    properties: struct { fix: Words },
};

/// Writes `rows` as one log. `arena` holds what the log is made of, and must outlive the call.
pub fn renderSarif(arena: std.mem.Allocator, out: *std.Io.Writer, rows: []const PublishedFinding, run: struct { places: *Places, version: []const u8 }) !void {
    if (run.version.len == 0) assert.panic("writing a SARIF log for a zanity with no version; pass the one zanity --version prints", .{});
    const described: Described = try .initDescribed(arena, rows);
    if (described.indices.count() != described.descriptors.len) assert.panic("{d} rules are indexed but {d} are described; initDescribed() adds each to both", .{ described.indices.count(), described.descriptors.len });
    var json: std.json.Stringify = .{ .writer = out, .options = .{ .emit_null_optional_fields = false } };
    try json.beginObject();
    try json.objectField("$schema");
    try json.write(schema_uri);
    try json.objectField("version");
    try json.write("2.1.0");
    try json.objectField("runs");
    try json.beginArray();
    try json.beginObject();
    try json.objectField("tool");
    try json.write(.{ .driver = .{ .name = "zanity", .version = run.version, .informationUri = site, .rules = described.descriptors } });
    try json.objectField("columnKind");
    try json.write("unicodeCodePoints");
    try json.objectField("originalUriBaseIds");
    try json.write(.{ .@"%SRCROOT%" = .{ .description = .{ .text = "The root of the repository zanity checked." } } });
    try json.objectField("results");
    try json.beginArray();
    for (rows) |row| try json.write(try resultOf(run.places, row, described.indices.get(row.rule).?));
    try json.endArray();
    try json.endObject();
    try json.endArray();
    try json.endObject();
    try out.writeByte('\n');
}

/// The rules that reported, in the order they first appear, and where each is among them.
const Described = struct {
    descriptors: []const Descriptor,
    indices: std.StringHashMapUnmanaged(usize),

    fn initDescribed(arena: std.mem.Allocator, rows: []const PublishedFinding) !Described {
        var descriptors: std.ArrayList(Descriptor) = .empty;
        var indices: std.StringHashMapUnmanaged(usize) = .empty;
        for (rows) |row| {
            const entry = try indices.getOrPut(arena, row.rule);
            if (entry.found_existing) continue;
            entry.value_ptr.* = descriptors.items.len;
            try descriptors.append(arena, describe(row.rule));
        }
        if (descriptors.items.len > rows.len) assert.panic("{d} rules described for {d} findings; describe only rules that reported", .{ descriptors.items.len, rows.len });
        if ((rows.len == 0) != (descriptors.items.len == 0)) assert.panic("no rule described for {d} findings; each finding names its rule", .{rows.len});
        return .{ .descriptors = descriptors.items, .indices = indices };
    }
};

fn describe(name: []const u8) Descriptor {
    const rule = rules.find(name) orelse return .{ .id = name };
    if (rule.description.len == 0) assert.panic("rule {s} has no description; add it in src/rules.zig", .{rule.name});
    if (rule.advice.len == 0) assert.panic("rule {s} has no advice; add it in src/rules.zig", .{rule.name});
    const description: Text = .{ .text = .{ .bytes = rule.description } };
    return .{
        .id = name,
        .shortDescription = description,
        .fullDescription = description,
        .help = .{ .text = .{ .bytes = rule.advice } },
        // A project's own question has no page on the site.
        .helpUri = if (rules.ruleIndex(name) == null) null else .{ .rule = rule.name },
        .defaultConfiguration = .{ .level = levelOf(@tagName(rule.severity)) },
    };
}

fn resultOf(places: *Places, row: PublishedFinding, rule_index: usize) !Result {
    if (row.id.len == 0) assert.panic("the {s} finding at {s}:{d} has no identity; baseline.identify() gives each row one", .{ row.rule, row.path, row.line });
    if ((row.edit_start == null) != (row.edit_text == null)) assert.panic("the {s} finding at {s}:{d} has half an edit; publish its span and its text together", .{ row.rule, row.path, row.line });
    const artifact = try places.artifact(row.path);
    const absent = std.mem.eql(u8, row.classification, "absent");
    // An absent finding was located in a file that has changed since, so only its line is given.
    const region: Region = if (absent) .{ .startLine = row.line } else try places.finding(row);
    var fixes: ?[1]Fix = null;
    // An edit is applied as it is written, so one that UTF-8 cannot hold is left to --fix.
    if (row.edit_text) |text| if (!absent and std.unicode.utf8ValidateSlice(text)) {
        const replacement: Replacement = .{ .deletedRegion = try places.replaced(row), .insertedContent = .{ .text = .{ .bytes = text } } };
        fixes = .{.{ .description = .{ .text = .{ .bytes = row.fix } }, .artifactChanges = .{.{ .artifactLocation = artifact, .replacements = .{replacement} }} }};
    };
    return .{
        .ruleId = row.rule,
        .ruleIndex = rule_index,
        .level = levelOf(row.severity),
        .message = .{ .text = .{ .bytes = row.message } },
        .locations = .{.{ .physicalLocation = .{ .artifactLocation = artifact, .region = region } }},
        .partialFingerprints = .{ .@"zanityIdentity/v1" = row.id },
        .baselineState = if (std.mem.eql(u8, row.classification, "unclassified")) null else row.classification,
        .fixes = fixes,
        .properties = .{ .fix = .{ .bytes = row.fix } },
    };
}

/// SARIF's word for a severity; it calls information a note.
fn levelOf(severity: []const u8) []const u8 {
    if (std.mem.eql(u8, severity, "information")) return "note";
    const known = std.mem.eql(u8, severity, "error") or std.mem.eql(u8, severity, "warning");
    if (severity.len == 0) assert.panic("a finding has no severity to write as a SARIF level", .{});
    if (!known) assert.panic("severity '{s}' has no SARIF level; say which one it is in levelOf()", .{severity});
    return severity;
}

test "information is a note, and a finding whose rule is gone keeps its name" {
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var places: Places = .{ .arena = arena, .io = std.testing.io, .buffer = &.{}, .directory = "/w", .root = "/w" };
    const row: PublishedFinding = .{ .path = "a.py", .line = 3, .column = 2, .severity = "information", .rule = "retired-rule", .message = "found", .fix = "fix it", .id = "abc", .classification = "absent" };
    var out: std.Io.Writer.Allocating = .init(arena);
    try renderSarif(arena, &out.writer, &.{row}, .{ .places = &places, .version = "1.0.0" });
    const Read = struct { runs: [1]struct { tool: struct { driver: struct { rules: [1]struct { id: []const u8, help: ?struct { text: []const u8 } = null } } }, results: [1]struct { level: []const u8, ruleIndex: usize } } };
    const log = try std.json.parseFromSliceLeaky(Read, arena, out.written(), .{ .ignore_unknown_fields = true });
    try std.testing.expectEqualStrings("note", log.runs[0].results[0].level);
    try std.testing.expectEqualStrings("retired-rule", log.runs[0].tool.driver.rules[0].id);
    try std.testing.expectEqual(null, log.runs[0].tool.driver.rules[0].help);
}
