test {
    _ = @import("captures_test.zig");
    _ = @import("checker_test.zig");
    _ = @import("documentation_test.zig");
    _ = @import("test_timings.zig");
    _ = @import("test_parity.zig");
    _ = @import("language_parity_test.zig");
    _ = @import("language.zig");
    _ = @import("query_checks_test.zig");
    _ = @import("fuzz_test.zig");
    _ = @import("architecture_test.zig");
    _ = @import("naming.zig");
    _ = @import("name_words.zig");
    _ = @import("graph.zig");
    _ = @import("memory.zig");
    _ = @import("store.zig");
    _ = @import("store_test.zig");
    _ = @import("cache.zig");
    _ = @import("live.zig");
    _ = @import("config_test.zig");
    _ = @import("config_yaml.zig");
    _ = @import("ignore.zig");
    _ = @import("collect_test.zig");
    _ = @import("limit_buffers_test.zig");
    _ = @import("catalogue_test.zig");
    _ = @import("docs_test.zig");
    _ = @import("scope.zig");
    _ = @import("schema.zig");
    _ = @import("init.zig");
    _ = @import("assert.zig");
    _ = @import("connect.zig");
    _ = @import("main.zig");
    _ = @import("upgrade.zig");
    _ = @import("lsp.zig");
    _ = @import("lsp_protocol.zig");
    _ = @import("exchange.zig");
    _ = @import("fix_file.zig");
    _ = @import("telemetry.zig");
    _ = @import("twins.zig");
    _ = @import("passthrough.zig");
    _ = @import("release.zig");
    _ = @import("release_test.zig");
    _ = @import("release_fix_test.zig");
    _ = @import("release_checks.zig");
    _ = @import("rename.zig");
}

test "reports, triage and watching" {
    _ = @import("report_statistics.zig");
    _ = @import("report_json.zig");
    _ = @import("history.zig");
    _ = @import("triage.zig");
    _ = @import("watch.zig");
    _ = @import("watch_review.zig");
}

test "embedding, inference and search" {
    _ = @import("infer.zig");
    _ = @import("embed.zig");
    _ = @import("vectors.zig");
    _ = @import("semantic.zig");
    _ = @import("semantic_test.zig");
    _ = @import("intent.zig");
    _ = @import("term_meaning.zig");
    _ = @import("term_types.zig");
    _ = @import("term_docs.zig");
    _ = @import("body_calls.zig");
    _ = @import("cmd_search.zig");
    _ = @import("explanations.zig");
}
