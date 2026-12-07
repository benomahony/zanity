//! The JSON Schema for zanity.toml, so an editor can check the file and explain each setting as
//! you type. It is written from the rules and limits in the code, never by hand: `zig build
//! schema` writes zanity.schema.json, and a test fails when that file has fallen behind.
const std = @import("std");
const assert = @import("assert.zig");
const rules = @import("rules.zig");
const config = @import("config.zig");
const infer = @import("infer.zig");
const infer_settings = @import("infer_settings.zig");
const embed = @import("embed.zig");
const semantic = @import("semantic.zig");
/// The longest text quoted into the schema.
const max_quoted_bytes = 4096;

pub const url = "https://raw.githubusercontent.com/benomahony/zanity/main/zanity.schema.json";

pub fn main(init: std.process.Init) !void {
    // Room for the whole schema, so renderSchema() writes it before anything is flushed.
    var buffer: [1024 * 1024]u8 = undefined;
    var out: std.Io.File.Writer = .initStreaming(.stdout(), init.io, &buffer);
    try renderSchema(&out.interface);
    if (out.interface.end == 0) assert.panic("the schema came out empty; renderSchema() must write the whole schema", .{});
    try out.interface.flush();
    if (out.interface.end != 0) assert.panic("flushing the schema left {d} bytes unwritten; check that stdout is writable", .{out.interface.end});
}

/// Writes the JSON schema of zanity.toml: rules and exclude, every settings table, then the
/// shared definitions, so an editor can check the file as it is typed.
pub fn renderSchema(w: *std.Io.Writer) !void {
    if (rules.all.len == 0) assert.panic("rules.all is empty, so the schema would accept no rule names; add the rules back to src/rules.zig", .{});
    if (!(infer.default_threshold > 0 and infer.default_threshold <= 1)) assert.panic("infer.default_threshold is {d}, outside the (0, 1] the schema allows; set it between 0 and 1 in src/infer.zig", .{infer.default_threshold});
    try w.print(
        \\{{
        \\  "$schema": "http://json-schema.org/draft-07/schema#",
        \\  "$id": "{s}",
        \\  "title": "zanity.toml",
        \\  "description": "Settings for zanity check: which rules run, which files are skipped, and which model --infer asks.",
        \\  "type": "object",
        \\  "additionalProperties": false,
        \\  "properties": {{
        \\    "rules": {{
        \\      "description": "Which rules run: a [rules] table with select and disable. A list here, the older form, works as select.",
        \\      "oneOf": [
        \\        {{
        \\          "type": "object",
        \\          "additionalProperties": false,
        \\          "properties": {{
        \\            "select": {{
        \\              "description": "Run only these rules instead of the defaults. \"all\" is every rule, as zanity check --production runs. --rules on the command line overrides it.",
        \\              "type": "array",
        \\              "minItems": 1,
        \\              "uniqueItems": true,
        \\              "items": {{ "$ref": "#/definitions/ruleOrAll" }}
        \\            }},
        \\            "disable": {{
        \\              "description": "Rules to leave out of the selection, such as [\"duplicate-name\"].",
        \\              "type": "array",
        \\              "uniqueItems": true,
        \\              "items": {{ "$ref": "#/definitions/rule" }}
        \\            }}
        \\          }}
        \\        }},
        \\        {{
        \\          "type": "array",
        \\          "minItems": 1,
        \\          "uniqueItems": true,
        \\          "items": {{ "$ref": "#/definitions/ruleOrAll" }}
        \\        }}
        \\      ]
        \\    }},
        \\    "disable": {{
        \\      "description": "Rules to leave out of the selection, such as [\"duplicate-name\"]; the older form of [rules] disable.",
        \\      "type": "array",
        \\      "uniqueItems": true,
        \\      "items": {{ "$ref": "#/definitions/rule" }}
        \\    }},
        \\    "exclude": {{
        \\      "description": "Paths to skip, in .gitignore syntax, relative to this file, such as [\"vendor/\", \"tests/fixtures/**\"].",
        \\      "type": "array",
        \\      "maxItems": {d},
        \\      "items": {{ "type": "string", "minLength": 1 }}
        \\    }},
        \\
    , .{ url, config.max_excludes });
    try renderSettingsTables(w);
    try renderDefinitions(w);
}

const canonical_schema =
    \\    "canonical": {
    \\      "type": "object", "additionalProperties": false,
    \\      "properties": {
    \\        "http": {
    \\          "type": "object", "additionalProperties": false,
    \\          "properties": {
    \\            "use": { "type": "string", "minLength": 1 },
    \\            "forbid": { "type": "array", "items": { "type": "string", "minLength": 1 } },
    \\            "include": { "type": "string", "minLength": 1 },
    \\            "wrapper": { "type": "string", "minLength": 1 }
    \\          },
    \\          "dependencies": { "forbid": ["use", "include", "wrapper"] }
    \\        }
    \\      }
    \\    },
;

/// The [infer], [semantic], [questions], [paths."<pattern>"] and [vocabulary] tables.
fn renderSettingsTables(w: *std.Io.Writer) !void {
    try w.writeAll(canonical_schema ++ "\n");
    if (config.max_path_sections == 0) assert.panic("config.max_path_sections is 0, so no [paths] table could be written; raise it in src/config.zig", .{});
    try renderInferSchema(w);
    try renderSemantic(w);
    try renderQuestions(w);
    try w.print(
        \\    "paths": {{
        \\      "description": "Rules that don't report in some files, one table per pattern, such as [paths.\"tests/e2e/\"]. Patterns are .gitignore syntax, relative to this file.",
        \\      "type": "object",
        \\      "maxProperties": {d},
        \\      "propertyNames": {{ "minLength": 1 }},
        \\      "additionalProperties": {{
        \\        "type": "object",
        \\        "additionalProperties": false,
        \\        "properties": {{
        \\          "disable": {{
        \\            "description": "Rules that don't report in the files this pattern matches.",
        \\            "type": "array",
        \\            "uniqueItems": true,
        \\            "items": {{ "$ref": "#/definitions/rule" }}
        \\          }}
        \\        }}
        \\      }}
        \\    }},
        \\
    , .{config.max_path_sections});
    try renderVocabulary(w);
    try renderVocabularySchemaTypes(w);
    if (w.end == 0) assert.panic("rendered the settings tables into an empty writer; renderInferSchema() and the [paths] text must write", .{});
}

/// The JSON schema of the [infer] table, which System One server --infer asks and how hard, for
/// editors that check zanity.toml. init.zig writes the same settings as commented TOML.
fn renderInferSchema(w: *std.Io.Writer) !void {
    if (config.max_concurrency < infer.default_concurrency) assert.panic("the default concurrency {d} is above the most config allows, {d}; lower infer.default_concurrency or raise config.max_concurrency", .{ infer.default_concurrency, config.max_concurrency });
    if (!(infer.default_threshold > 0 and infer.default_threshold <= 1)) assert.panic("infer.default_threshold is {d}, outside the (0, 1] the schema allows; set it between 0 and 1 in src/infer.zig", .{infer.default_threshold});
    try w.writeAll(
        \\    "infer": {
        \\      "description": "Which System One server check --infer asks, and how hard.",
        \\      "type": "object",
        \\      "additionalProperties": false,
        \\      "properties": {
        \\
    );
    try infer_settings.writeInferSettings(w, writeSchemaSetting);
    try w.writeAll("      }\n    },");
}

/// One [infer] setting as a JSON schema property: its description, then its facets, with a comma
/// after every property but the last, as JSON requires.
fn writeSchemaSetting(w: *std.Io.Writer, setting: infer_settings.InferSetting, last: bool) anyerror!void {
    if (setting.schema.len == 0) assert.panic("[infer] {s} has no schema facets; give it at least its type", .{setting.key});
    for (setting.schema) |facet| if (std.mem.endsWith(u8, facet, ",")) assert.panic("[infer] {s}'s facet {s} ends in a comma; writeSchemaSetting() adds the commas between facets", .{ setting.key, facet });
    try w.print("        \"{s}\": {{\n          \"description\": \"{s}\",\n", .{ setting.key, setting.note });
    for (setting.schema, 0..) |facet, j| try w.print("          {s}{s}\n", .{ facet, if (j + 1 < setting.schema.len) "," else "" });
    try w.print("        }}{s}\n", .{if (last) "" else ","});
}

fn renderSemantic(w: *std.Io.Writer) !void {
    if (config.max_concurrency < embed.default_concurrency) assert.panic("the default [semantic] concurrency {d} is above the most config allows, {d}", .{ embed.default_concurrency, config.max_concurrency });
    if (config.max_embed_batch < embed.default_batch) assert.panic("the default [semantic] batch {d} is above the most config allows, {d}", .{ embed.default_batch, config.max_embed_batch });
    const t = semantic.default_thresholds;
    try w.print(
        \\
        \\    "semantic": {{
        \\      "description": "The OpenAI-compatible embeddings server check --semantic and zanity search call, and the score at which each embedding rule reports.",
        \\      "type": "object",
        \\      "additionalProperties": false,
        \\      "properties": {{
        \\        "enabled": {{
        \\          "description": "Whether every check embeds, as if run with --semantic.",
        \\          "type": "boolean",
        \\          "default": false
        \\        }},
        \\        "url": {{
        \\          "description": "The server whose POST /v1/embeddings is called, such as llama-server --embedding, LM Studio or TEI.",
        \\          "type": "string",
        \\          "pattern": "^https?://",
        \\          "default": "{s}"
        \\        }},
        \\        "model": {{
        \\          "description": "The model to ask for vectors.",
        \\          "type": "string",
        \\          "minLength": 1,
        \\          "default": "{s}"
        \\        }},
        \\        "api_key_env": {{
        \\          "description": "The environment variable holding a key, sent as a bearer token; none is sent when unset.",
        \\          "type": "string",
        \\          "minLength": 1
        \\        }},
        \\        "batch": {{
        \\          "description": "Texts sent in one request.",
        \\          "type": "integer",
        \\          "minimum": 1,
        \\          "maximum": {d},
        \\          "default": {d}
        \\        }},
        \\        "concurrency": {{
        \\          "description": "Requests sent at once.",
        \\          "type": "integer",
        \\          "minimum": 1,
        \\          "maximum": {d},
        \\          "default": {d}
        \\        }},
        \\        "near-synonym": {{ "description": "The mean cosine of a cluster of names that share no word at which near-synonym reports.", "type": "number", "exclusiveMinimum": 0, "maximum": 1, "default": {d} }},
        \\        "context-outlier": {{ "description": "How much nearer another context's centroid than its own a name must be for context-outlier to report.", "type": "number", "exclusiveMinimum": 0, "maximum": 1, "default": {d} }},
        \\        "semantic-coupling": {{ "description": "The cosine of two bodies in different files at which semantic-coupling reports.", "type": "number", "exclusiveMinimum": 0, "maximum": 1, "default": {d} }},
        \\        "intent-mismatch": {{ "description": "How much further one of a function's name, docstring and body must be from the other two than they are from each other for intent-mismatch to report.", "type": "number", "exclusiveMinimum": 0, "maximum": 1, "default": {d} }},
        \\        "term-meaning": {{ "description": "How much nearer another word's description than its own word's a documented function's docstring must sit for term-meaning to report.", "type": "number", "exclusiveMinimum": 0, "maximum": 1, "default": {d} }}
        \\      }}
        \\    }},
    , .{ embed.default_url, embed.default_model, config.max_embed_batch, embed.default_batch, config.max_concurrency, embed.default_concurrency, t.@"near-synonym", t.@"context-outlier", t.@"semantic-coupling", t.@"intent-mismatch", t.@"term-meaning" });
}

/// The [questions."<name>"] tables: questions --infer asks besides zanity's own, or retunes.
fn renderQuestions(w: *std.Io.Writer) !void {
    if (config.max_questions == 0) assert.panic("config.max_questions is 0, so no [questions] table could be written; raise it in src/config.zig", .{});
    const start = w.end;
    try w.print(
        \\    "questions": {{
        \\      "description": "Questions check --infer asks besides zanity's own, each a table named for its rule. Naming one of zanity's questions, such as cwe-15, retunes it instead: give only what changes.",
        \\      "type": "object",
        \\      "maxProperties": {d},
        \\      "additionalProperties": {{
        \\        "type": "object",
        \\        "additionalProperties": false,
        \\        "properties": {{
        \\          "question": {{ "description": "The yes or no question asked about each unit, such as \"Does the function charge a card without an idempotency key?\"", "type": "string", "minLength": 1 }},
        \\          "finding": {{ "description": "What a finding says, as a sentence, such as \"A card is charged without an idempotency key\".", "type": "string", "minLength": 1 }},
        \\          "fix": {{ "description": "How to fix what it finds.", "type": "string", "minLength": 1 }},
        \\          "severity": {{ "description": "How serious a finding is.", "enum": ["error", "warning", "information"], "default": "warning" }},
        \\          "asks": {{ "description": "What it is asked about: every function, functions that report errors, test fixtures and helpers, tests, each whole file, or the project's build and CI files.", "enum": ["function", "errors", "fixture", "test", "file", "project"], "default": "function" }},
        \\          "threshold": {{ "description": "How sure the model must be for this question to report; [infer] threshold when unset.", "type": "number", "exclusiveMinimum": 0, "maximum": 1 }}
        \\        }}
        \\      }}
        \\    }},
    , .{config.max_questions});
    if (w.end <= start) assert.panic("rendering the [questions] tables left the writer at byte {d}, where it started at {d}; renderQuestions() must write them", .{ w.end, start });
}

/// The [vocabulary] table and the [domains.<name>] and [contexts.<name>] tables.
fn renderVocabulary(w: *std.Io.Writer) !void {
    if (config.max_directional == 0) assert.panic("config.max_directional is 0, so [vocabulary] could give no word a direction; raise it in src/config.zig", .{});
    const start = w.end;
    try w.print(
        \\    "vocabulary": {{
        \\      "description": "The project's words for things: names using a banned word, or an alias of the word the project settled on, are reported.",
        \\      "type": "object",
        \\      "additionalProperties": false,
        \\      "properties": {{
        \\        "forbidden": {{ "$ref": "#/definitions/words", "description": "Words no name may use, such as [\"util\", \"manager\"]." }},
        \\        "directional": {{ "$ref": "#/definitions/words", "description": "Words that give a name a direction, so us_to_uk and uk_to_us aren't name drift.", "maxItems": {d} }},
        \\        "synonyms": {{ "$ref": "#/definitions/synonyms" }},
        \\        "terms": {{ "$ref": "#/definitions/terms" }}
        \\      }}
        \\    }},
        \\    "domains": {{ "$ref": "#/definitions/scopes", "description": "Parts of the code with words of their own, such as [domains.commerce]; contexts apply after them." }},
        \\    "contexts": {{ "$ref": "#/definitions/contexts", "description": "Bounded contexts with words of their own, such as [contexts.billing]; they apply after domains, and each may define its own Customer." }}
        \\  }},
        \\
    , .{config.max_directional});
    if (w.end <= start) assert.panic("rendering the vocabulary tables left the writer at byte {d}, where it started; renderVocabulary() must write them", .{w.end});
}

/// The reusable schema types the vocabulary tables point to with $ref: word lists, synonyms,
/// terms, and the domain and context tables. JSON Schema keeps them under "definitions", which
/// is the schema's word, not zanity's Definition of a name in source code.
fn renderVocabularySchemaTypes(w: *std.Io.Writer) !void {
    if (config.max_scopes == 0) assert.panic("config.max_scopes is 0, so no domain or context could be written; raise it in src/config.zig", .{});
    if (config.max_scope_globs == 0) assert.panic("config.max_scope_globs is 0, so a domain could include no files; raise it in src/config.zig", .{});
    try w.print(
        \\  "definitions": {{
        \\    "words": {{ "type": "array", "uniqueItems": true, "items": {{ "type": "string", "minLength": 1 }} }},
        \\    "synonyms": {{
        \\      "description": "The canonical word = the aliases it replaces, such as customer = [\"client\", \"user\"].",
        \\      "type": "object",
        \\      "additionalProperties": {{ "$ref": "#/definitions/words" }}
        \\    }},
        \\    "terms": {{
        \\      "description": "One table per word the project describes, such as [vocabulary.terms.customer]: what the word means, the aliases it replaces and the type that carries it.",
        \\      "type": "object",
        \\      "additionalProperties": {{
        \\        "type": "object",
        \\        "additionalProperties": false,
        \\        "properties": {{
        \\          "description": {{ "description": "What the project means by the word; term-meaning reports documented functions that use it in another sense.", "type": "string", "minLength": 1 }},
        \\          "synonyms": {{ "$ref": "#/definitions/words", "description": "The aliases the word replaces." }},
        \\          "type": {{ "description": "The type that carries the word's meaning, as the code declares it, such as \"Order\"; types whose names use the word, such as OrderLine, count as its own too.", "type": "string", "minLength": 1 }}
        \\        }}
        \\      }}
        \\    }},
        \\    "scopes": {{
        \\      "type": "object",
        \\      "maxProperties": {d},
        \\      "additionalProperties": {{
        \\        "type": "object",
        \\        "additionalProperties": false,
        \\        "properties": {{
        \\          "include": {{ "$ref": "#/definitions/words", "description": "The files it covers, in .gitignore syntax, relative to this file.", "maxItems": {d} }},
        \\          "forbidden": {{ "$ref": "#/definitions/words", "description": "Words no name in it may use." }},
        \\          "synonyms": {{ "$ref": "#/definitions/synonyms" }}
        \\        }}
        \\      }}
        \\    }},
        \\    "contexts": {{
        \\      "type": "object",
        \\      "maxProperties": {d},
        \\      "additionalProperties": {{
        \\        "type": "object",
        \\        "additionalProperties": false,
        \\        "properties": {{
        \\          "include": {{ "$ref": "#/definitions/words", "description": "The files it covers, in .gitignore syntax, relative to this file.", "maxItems": {d} }},
        \\          "exports": {{ "$ref": "#/definitions/words", "description": "The files other contexts may import from it, in .gitignore syntax, relative to this file; context-leak reports imports of its other files. Without it, nothing is checked.", "maxItems": {d} }},
        \\          "forbidden": {{ "$ref": "#/definitions/words", "description": "Words no name in it may use." }},
        \\          "synonyms": {{ "$ref": "#/definitions/synonyms" }}
        \\        }}
        \\      }}
        \\    }},
        \\
    , .{ config.max_scopes, config.max_scope_globs, config.max_scopes, config.max_scope_globs, config.max_scope_globs });
}

/// The names a rule list may hold: every rule, by name or NASA code, and "all".
fn renderDefinitions(w: *std.Io.Writer) !void {
    if (rules.all.len == 0) assert.panic("rules.all is empty, so the rule list in the schema would be empty; add the rules back to src/rules.zig", .{});
    const start = w.end;
    try w.writeAll(
        \\    "ruleOrAll": {
        \\      "anyOf": [
        \\        { "const": "all", "description": "Every rule, as zanity check --production runs." },
        \\        { "$ref": "#/definitions/rule" }
        \\      ]
        \\    },
        \\    "rule": {
        \\      "oneOf": [
        \\
    );
    try renderRuleNames(w);
    try w.writeAll(
        \\
        \\      ]
        \\    }
        \\  }
        \\}
        \\
    );
    if (w.end < start) assert.panic("writing the definitions moved the writer back from byte {d} to {d}; renderDefinitions() must only append", .{ start, w.end });
}

/// One entry per name a rule answers to, its name and its NASA code, each with what it flags.
fn renderRuleNames(w: *std.Io.Writer) !void {
    var written: usize = 0;
    for (rules.all) |rule| {
        try entry(w, written, rule.name, rule);
        written += 1;
        if (rule.alias.len == 0) continue;
        try entry(w, written, rule.alias, rule);
        written += 1;
    }
    if (written < rules.all.len) assert.panic("the schema lists {d} rule names for {d} rules; renderRuleNames() must write every rule's name", .{ written, rules.all.len });
    if (written > 2 * rules.all.len) assert.panic("the schema lists {d} rule names for {d} rules; a rule has at most a name and one alias", .{ written, rules.all.len });
}

fn entry(w: *std.Io.Writer, index: usize, name: []const u8, rule: rules.Rule) !void {
    if (name.len == 0) assert.panic("writing a schema entry for {s} with an empty name; give every rule in src/rules.zig a name", .{rule.name});
    if (rule.advice.len == 0) assert.panic("rule {s} has no advice for the schema to show; give it an .advice in src/rules.zig", .{rule.name});
    try w.writeAll(if (index == 0) "        { \"const\": " else ",\n        { \"const\": ");
    try quoted(w, name);
    try w.writeAll(", \"description\": ");
    var description: [512]u8 = undefined;
    const text = if (std.mem.eql(u8, name, rule.name))
        std.fmt.bufPrint(&description, "{t}, {s}. {s}", .{ rule.severity, rules.tier_descriptions.get(rule.tier), rule.advice }) catch rule.advice
    else
        std.fmt.bufPrint(&description, "The NASA code for {s}: {t}, {s}. {s}", .{ rule.name, rule.severity, rules.tier_descriptions.get(rule.tier), rule.advice }) catch rule.advice;
    try quoted(w, text);
    try w.writeAll(" }");
}

/// Writes `text` as a JSON string.
fn quoted(w: *std.Io.Writer, text: []const u8) !void {
    if (!std.unicode.utf8ValidateSlice(text)) assert.panic("'{s}' is not valid UTF-8, which JSON requires; fix that text in src/rules.zig", .{text});
    if (text.len > max_quoted_bytes) assert.panic("a {d}-byte string is going into the schema; shorten that rule's advice in src/rules.zig", .{text.len});
    try w.writeByte('"');
    for (text) |c| switch (c) {
        '"' => try w.writeAll("\\\""),
        '\\' => try w.writeAll("\\\\"),
        '\n' => try w.writeAll("\\n"),
        0...9, 11...0x1f => try w.print("\\u{x:0>4}", .{c}),
        else => try w.writeByte(c),
    };
    try w.writeByte('"');
}

test "a string with quotes, backslashes and control bytes comes out as valid JSON" {
    var out: std.Io.Writer.Allocating = .init(std.testing.allocator);
    defer out.deinit();
    try quoted(&out.writer, "say \"hi\"\\\n\x01");
    try std.testing.expectEqualStrings("\"say \\\"hi\\\"\\\\\\n\\u0001\"", out.written());
}
