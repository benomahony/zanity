//! What --infer tells the user once its requests are done: how many units it asked about, each
//! unit a size kept from being asked, and why and what to do when a request failed.
const assert = @import("assert.zig");
const infer = @import("infer.zig");
const Inference = infer.Inference;

/// Says on stderr how many units --infer had questions about and how many it asked, unless
/// -q, then names each unit whose questions went unasked for their size: over [infer]
/// max_request_bytes alone, or refused by the server, with the setting to change and to what.
pub fn summarise(inference: *Inference, ctx: anytype) !void {
    const stats = inference.stats;
    if (stats.asked > stats.functions) assert.panic("--infer asked about {d} of {d} functions; askAll() must count only queued functions as asked", .{ stats.asked, stats.functions });
    if (stats.seconds < 0) assert.panic("--infer took {d} seconds; measure the time with the .awake clock, which never runs backwards", .{stats.seconds});
    if (!ctx.quiet and stats.functions > 0) try ctx.diagnostic(try inference.json.format("zanity: --infer had questions about {d} {s}: {d} answered from the store, {d} asked of {s} in {d}m{d:0>2}s.", .{
        stats.functions,
        if (stats.functions == 1) "function" else "functions",
        stats.functions - stats.asked,
        stats.asked,
        inference.client.model,
        @divTrunc(stats.seconds, 60),
        @as(u64, @intCast(@mod(stats.seconds, 60))),
    }));
    for (inference.jobs.items()) |job| {
        const unit = job.unit;
        if (job.over_cap_questions > 0) {
            const cap = inference.max_request_bytes orelse assert.panic("{s}: '{s}' left {d} questions over a cap, but [infer] max_request_bytes is unset; askFrom() skips questions only under a cap", .{ unit.path, unit.name, job.over_cap_questions });
            try ctx.diagnostic(try inference.json.format("zanity: '{s}' in {s} needs {d} bytes for a single question, over max_request_bytes = {d}, so {d} of its questions were not asked; raise max_request_bytes under [infer] in zanity.toml if your server takes more, or split it.", .{ unit.name, unit.path, job.over_cap_bytes, cap, job.over_cap_questions }));
        }
        const err = job.failed orelse continue;
        if (!job.too_large) assert.panic("{s}: '{s}' failed with {t} but the run went on; askAll() stops at any failure but a unit too large to send", .{ unit.path, unit.name, err });
        if (job.refused_questions == 0) assert.panic("{s}: '{s}' was refused as too large with no questions counted; askFrom() records the refused request's questions and bytes", .{ unit.path, unit.name });
        const refused = .{ inference.client.model, unit.name, unit.path, job.refused_questions, job.refused_bytes };
        try ctx.diagnostic(try if (inference.max_request_bytes) |cap|
            inference.json.format("zanity: {s} refused '{s}' in {s} as too large for one request ({d} questions, {d} bytes) under max_request_bytes = {d}, so its questions were not asked; lower max_request_bytes under [infer] in zanity.toml below {d}, or split it.", refused ++ .{ cap, job.refused_bytes })
        else
            inference.json.format("zanity: {s} refused '{s}' in {s} as too large for one request ({d} questions, {d} bytes), so its questions were not asked; set max_request_bytes under [infer] in zanity.toml below {d} to send smaller batches, or split it.", refused ++ .{job.refused_bytes}));
    }
}
