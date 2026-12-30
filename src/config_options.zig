//! The descriptions and starter examples for config. Readers own validation;
//! writers choose how to format these definitions, not what the settings say.
const std = @import("std");
const config = @import("config.zig");
const infer = @import("infer.zig");

pub const Value = union(enum) {
    boolean: bool,
    integer: u32,
    decimal: f64,
    string: []const u8,
    strings: []const []const u8,
};

pub const Option = struct {
    key: []const u8,
    doc: []const u8,
    example: Value,
    written: bool = false,
    minimal: bool = false,
    rule_catalogue: bool = false,
    default: ?Value = null,
    minimum: ?u32 = null,
    maximum: ?u32 = null,
    exclusive_minimum: ?u32 = null,
    min_length: ?u32 = null,
    pattern: ?[]const u8 = null,
};

pub const Category = struct {
    path: []const []const u8,
    doc: []const u8,
    options: []const Option,
    example_only: bool = false,
    minimal: bool = false,
};

pub const RootKey = enum { rules, select, disable, exclude };
pub const InferKey = enum { enabled, url, model, api_key_env, concurrency, threshold, max_request_bytes };
pub const Table = enum { root, rules, infer, semantic, paths, vocabulary, synonyms, term, scope, questions, limits };
pub const ScopeKey = enum { include, forbidden };
pub const contexts_key = "contexts";
pub const all_rules = "all";

pub const exclude: Option = .{
    .key = @tagName(RootKey.exclude),
    .doc = "Paths to skip, in .gitignore syntax, relative to this file. Zanity also skips paths ignored by Git, dot directories and build output.",
    .example = .{ .strings = &.{ "vendor/", "tests/fixtures/" } },
};

pub const rule_selection: Category = .{
    .path = &.{@tagName(Table.rules)},
    .doc = "Which rules run. The older top-level list works as select.",
    .minimal = true,
    .options = &.{
        .{ .key = @tagName(RootKey.select), .doc = "Run these rules instead of the defaults. \"all\" runs every rule, as zanity check --production does. --rules overrides it for one run.", .example = .{ .strings = &.{all_rules} }, .written = true, .minimal = true },
        .{ .key = @tagName(RootKey.disable), .doc = "Rules to switch off everywhere. Add a rule ID here to disable it.", .example = .{ .strings = &.{} }, .written = true, .minimal = true, .rule_catalogue = true },
    },
};

pub const server_url = "http://127.0.0.1:8009";
pub const server_model = "kev-latest";
pub const server_key_env = "KEV_API_KEY";

pub const inference: Category = .{
    .path = &.{@tagName(Table.infer)},
    .doc = "The System One server zanity check --infer asks and how hard. It sends the source of the units it asks about and caches the answers.",
    .options = &.{
        .{ .key = @tagName(InferKey.enabled), .doc = "Whether every check asks the model, as if run with --infer.", .example = .{ .boolean = true }, .default = .{ .boolean = false } },
        .{ .key = @tagName(InferKey.url), .doc = "The System One server to ask, such as a local Kev. Defaults to TYPESAFE_BASE_URL, then TypeSafe's API.", .example = .{ .string = server_url }, .pattern = "^https?://" },
        .{ .key = @tagName(InferKey.model), .doc = "The model to ask. Defaults to TYPESAFE_DEFAULT_MODEL, then jev-latest.", .example = .{ .string = server_model }, .min_length = 1 },
        .{ .key = @tagName(InferKey.api_key_env), .doc = "The environment variable holding the API key, which only TypeSafe's API requires. Defaults to TYPESAFE_API_KEY.", .example = .{ .string = server_key_env }, .min_length = 1 },
        .{ .key = @tagName(InferKey.concurrency), .doc = std.fmt.comptimePrint("Requests sent to the model at once. From 1 to {d}.", .{config.max_concurrency}), .example = .{ .integer = infer.default_concurrency }, .written = true, .minimum = 1, .maximum = config.max_concurrency },
        .{ .key = @tagName(InferKey.threshold), .doc = "How sure the model must be for a judgement to become a finding. Above 0 and at most 1; 0.9 reports only what it is at least 90% sure of.", .example = .{ .decimal = infer.default_threshold }, .written = true, .exclusive_minimum = 0, .maximum = 1 },
        .{ .key = @tagName(InferKey.max_request_bytes), .doc = "The most bytes one request may carry, counting the unit's source once for each question it asks, as a System One server does. Set it a little under your server's limit: units are asked in batches that fit, and a unit whose single question does not fit is named and not asked. Unset, requests are not limited.", .example = .{ .integer = 250000 }, .minimum = 1, .maximum = std.math.maxInt(u32) },
    },
};

pub const paths: Category = .{
    .path = &.{ @tagName(Table.paths), "tests/e2e/" },
    .doc = "Rules that don't report in some files, one table per pattern. Patterns use .gitignore syntax and are relative to this file.",
    .options = &.{.{
        .key = @tagName(RootKey.disable),
        .doc = "Rules that don't report in matching files. End-to-end tests can deliberately start processes, read files, or use the network.",
        .example = .{ .strings = &.{ "process-in-test", "filesystem-in-test", "network-in-test" } },
    }},
    .example_only = true,
};

pub const vocabulary: Category = .{
    .path = &.{@tagName(Table.vocabulary)},
    .doc = "The project's words for things. Names using a banned word or an alias of the word the project settled on are reported.",
    .options = &.{.{
        .key = @tagName(ScopeKey.forbidden),
        .doc = "Words no name may use.",
        .example = .{ .strings = &.{ "util", "manager" } },
    }},
    .example_only = true,
};

pub const vocabulary_synonyms: Category = .{
    .path = &.{ @tagName(Table.vocabulary), @tagName(Table.synonyms) },
    .doc = "Each key is a canonical word; its list holds the aliases it replaces.",
    .options = &.{.{ .key = "customer", .doc = "", .example = .{ .strings = &.{ "client", "user" } } }},
    .example_only = true,
};

pub const scope_include_doc = "The files it covers, in .gitignore syntax, relative to this file.";
pub const scope_forbidden_doc = "Words no name in it may use.";
pub const contexts: Category = .{
    .path = &.{ contexts_key, "billing" },
    .doc = "Bounded contexts with words of their own. They apply after domains, and each may define its own Customer.",
    .options = &.{
        .{ .key = @tagName(ScopeKey.include), .doc = scope_include_doc, .example = .{ .strings = &.{"src/billing/**"} } },
        .{ .key = @tagName(ScopeKey.forbidden), .doc = scope_forbidden_doc, .example = .{ .strings = &.{"discount"} } },
    },
    .example_only = true,
};

pub const context_synonyms: Category = .{
    .path = &.{ contexts.path[0], contexts.path[1], @tagName(Table.synonyms) },
    .doc = vocabulary_synonyms.doc,
    .options = &.{.{ .key = "invoice", .doc = "", .example = .{ .strings = &.{ "bill", "statement" } } }},
    .example_only = true,
};

/// Starter order; keep the potentially long rule list below the other settings.
pub const starter_categories = [_]Category{ inference, paths, vocabulary, vocabulary_synonyms, contexts, context_synonyms, rule_selection };
