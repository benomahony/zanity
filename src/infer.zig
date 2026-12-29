//! The inference tier. For each function and test, `check --infer` asks a decision model the
//! questions of the rules that no deterministic check can settle, skipping any a deterministic
//! check already answered there. The model is TypeSafe's Jev unless [infer] in zanity.toml names
//! another System One server, such as a local Kev. Answers are kept in a store by model, function
//! and question, so unchanged code is never asked about twice.
const std = @import("std");
const assert = @import("assert.zig");
const Io = std.Io;
const Allocator = std.mem.Allocator;
const tai = @import("tai");
const rules = @import("rules.zig");
const memory = @import("memory.zig");
const facts_module = @import("facts.zig");
const Unit = facts_module.Unit;
const Finding = facts_module.Finding;
const store = @import("store.zig");
const store_failure = @import("store_failure.zig");
const language = @import("language.zig");
const scope = @import("infer_questions.zig");
/// How often --infer progress is redrawn.
const progress_ms = 100;
/// A day of progress redraws, the longest one run is watched.
const max_progress_ticks = 24 * 60 * 60 * 1000 / progress_ms;

/// How sure the model must be before a judgement becomes a finding.
pub const default_threshold = 0.8;
/// Requests to the model at once when zanity.toml doesn't say.
pub const default_concurrency = 8;

/// Questions sent in one request; a unit with more is asked in several, each with the same state.
const max_request_questions = 64;

/// One question about one unit: the rule asking it, and its answer once known.
const AnswerSlot = struct { rule: *const rules.Rule, answer: ?f64 = null, known: bool = false };

/// A unit's questions, `count` slots from `first` in Inference.slots.
const Job = struct {
    unit: *const Unit,
    unit_hash: store.Digest,
    first: usize = 0,
    count: usize = 0,
    state: []const u8 = "",
    failed: ?anyerror = null,
    /// Whether the server refused the request for its size, which leaves the run going.
    too_large: bool = false,
    input_tokens: u64 = 0,
    output_tokens: u64 = 0,
    /// What the HTTP client recorded when a request failed. tai calls these its diagnostics; in
    /// zanity a diagnostic is a finding within one document, so the field says what it holds.
    client_errors: tai.Client.Diagnostics = .{},
};

/// Reports how many functions the model has answered for, while the answers arrive.
pub const Reporter = struct {
    state: *anyopaque,
    report: *const fn (state: *anyopaque, done: usize, total: usize) void,
};

/// What the last `judge` did: functions it had questions about, how many needed the model, and how long it took.
pub const Stats = struct { functions: usize = 0, asked: usize = 0, seconds: i64 = 0 };

/// Why the last `judge` failed, with the detail the server returned.
var failure: []const u8 = "";
/// What to do about `failure`.
var advice: []const u8 = "";

/// The diagnostic text and suggested recovery for the last failed operation.
pub fn failureMessage() struct { detail: []const u8, recovery: []const u8 } {
    if (failure.len == 0) assert.panic("the inference failure detail is '{s}'; record the failed operation before returning error.AskFailed", .{failure});
    if (advice.len == 0) assert.panic("the inference failure '{s}' has no recovery advice; record what the caller should do next", .{failure});
    return .{ .detail = failure, .recovery = advice };
}

/// Which System One server to ask, from [infer] in zanity.toml. Each unset field falls back to
/// TypeSafe's variable in `environ`, then to TypeSafe's API and model.
pub const Server = struct {
    environ: *const std.process.Environ.Map,
    url: ?[]const u8 = null,
    model: ?[]const u8 = null,
    /// The variable holding the key; only this one is read, so another server never gets TypeSafe's key.
    api_key_env: ?[]const u8 = null,

    pub fn keyVariable(server: Server) []const u8 {
        const name = server.api_key_env orelse tai.Client.env.api_key;
        if (name.len == 0) assert.panic("[infer] api_key_env is empty; config refuses an empty name", .{});
        if (server.api_key_env != null and !std.mem.eql(u8, name, server.api_key_env.?)) assert.panic("reading the key from {s} instead of api_key_env", .{name});
        return name;
    }
};

pub const Inference = struct {
    client: tai.Client,
    /// What answers are stored under: the model, and the server when it isn't TypeSafe's.
    model: []const u8,
    io: Io,
    store: store.Store,
    jobs: memory.Bounded(Job),
    slots: memory.Bounded(AnswerSlot),
    json: memory.Text,
    reporter: ?Reporter = null,
    concurrency: usize = default_concurrency,
    /// How sure the model must be for a judgement to become a finding; [infer] threshold sets it.
    threshold: f64 = default_threshold,
    answered: std.atomic.Value(usize) = .init(0),
    /// Set by the first reply from the server, a refusal for size included, so a failure after it
    /// is taken for one bad request and the run goes on.
    acked: std.atomic.Value(bool) = .init(false),
    /// Set when a request fails before the server has replied to any, or cannot connect after
    /// its retries, so the requests queued behind it are not sent to a server that is not there.
    stopped: std.atomic.Value(bool) = .init(false),
    stats: Stats = .{},
    /// Held while one request's answers are written, since requests share the store's statements.
    keeping: Io.Mutex = .init,
    /// Why keeping an answer failed, in SQLite's words; store_failure.failureReason() belongs to the worker that failed.
    keep_failure: [store_failure.max_failure_reason_bytes]u8 = undefined,
    keep_failure_len: usize = 0,

    /// Fails with `error.MissingApiKey` when asking TypeSafe's API and the key variable is not set.
    pub fn initInference(gpa: Allocator, io: Io, limits: memory.Limits, server: Server) !Inference {
        const environ = server.environ;
        if (limits.judgement_bytes == 0 or limits.store_bytes == 0) assert.panic("memory.Limits allows {d} bytes of --infer requests and a {d}-byte store; both must be above 0", .{ limits.judgement_bytes, limits.store_bytes });
        const client = try tai.Client.init(gpa, io, .{
            .api_key = present(environ, server.keyVariable()),
            .base_url = server.url orelse present(environ, tai.Client.env.base_url),
            .model = server.model orelse present(environ, tai.Client.env.default_model),
        });
        const remote = !std.mem.eql(u8, client.base_url, tai.Client.default_base_url);
        const inference: Inference = .{
            .client = client,
            .model = if (remote) try std.fmt.allocPrint(gpa, "{s}@{s}", .{ client.model, client.base_url }) else client.model,
            .io = io,
            .store = try .initStore(gpa, io, environ, limits.store_bytes),
            .jobs = try .initBounded(gpa, limits.functions, "functions to ask TypeSafe about"),
            .slots = try .initBounded(gpa, limits.questions, "questions --infer asks in one run"),
            .json = try .initText(gpa, limits.judgement_bytes),
        };
        if (inference.model.len < client.model.len) assert.panic("answers are stored under '{s}', shorter than the model '{s}'", .{ inference.model, client.model });
        if (client.model.len == 0) assert.panic("the System One client has no model name; answers are stored by model", .{});
        return inference;
    }

    /// Asks about every unit, then adds a finding for each rule the model is sure of.
    pub fn judge(self: *Inference, units: []const Unit, findings: *memory.Bounded(Finding), enabled: rules.RuleSet) !void {
        if (enabled.len == 0) assert.panic("--infer ran with no rules enabled; runCheck always enables at least one", .{});
        const before = findings.len;
        self.jobs.clear();
        self.slots.clear();
        self.json.used = 0;
        const started = Io.Timestamp.now(self.io, .awake);
        for (units) |*unit| try self.plan(unit, findings.items()[0..before], enabled);
        // A failed request still leaves every other answer worth keeping, so the next run resumes.
        const outcome = self.askAll();
        self.stats.seconds = started.durationTo(Io.Timestamp.now(self.io, .awake)).toSeconds();
        for (self.jobs.items()) |*job| if (job.failed == null) try self.reportConfidentAnswers(job, findings);
        try outcome;
        try self.keepRunInStore();
        if (findings.len < before) assert.panic("--infer removed findings: {d} before, {d} after; judge() must only add findings", .{ before, findings.len });
    }

    /// Queues the questions a unit still needs, answering what it can from the cache.
    fn plan(self: *Inference, unit: *const Unit, settled: []const Finding, enabled: rules.RuleSet) !void {
        if (unit.source.len == 0) assert.panic("{s}: function '{s}' has no source to ask about; facts.unit() must store the function's source when it records the unit", .{ unit.path, unit.name });
        var job: Job = .{ .unit = unit, .unit_hash = self.unitHash(unit), .first = self.slots.len };
        const target: Target = .{ .unit = unit, .unit_hash = job.unit_hash, .settled = settled, .enabled = enabled, .adapter = language.adapterNamed(unit.language) };
        for (&rules.all) |*builtin| {
            // zanity.toml may retune the question; its own questions follow zanity's.
            const rule = rules.customNamed(builtin.name) orelse builtin;
            try self.queue(target, rule);
        }
        for (rules.projectQuestions()) |*rule| if (rules.ruleIndex(rule.name) == null) try self.queue(target, rule);
        job.count = self.slots.len - job.first;
        if (job.count == 0) return;
        job.state = try self.stateOf(unit);
        try self.jobs.add(job);
        if (job.first + job.count > self.slots.len) assert.panic("{s}: '{s}' claims slots {d}..{d} of {d}; set the unit's slots from the pool in queue()", .{ unit.path, unit.name, job.first, job.first + job.count, self.slots.len });
    }

    /// The unit questions are queued about, and what decides whether each is asked.
    const Target = struct { unit: *const Unit, unit_hash: store.Digest, settled: []const Finding, enabled: rules.RuleSet, adapter: ?*const language.Adapter };

    /// Adds `rule`'s question about the target unit to the pool, with its answer when the store has one.
    fn queue(self: *Inference, target: Target, rule: *const rules.Rule) !void {
        const unit = target.unit;
        if (rule.name.len == 0) assert.panic("{s}: queueing a question with no name about '{s}'; give every rule with a question a name in rules.zig", .{ unit.path, unit.name });
        if (rule.question.len == 0 or !target.enabled.enabled(rule.name) or !scope.asked(rule.asks, unit) or scope.decided(target.settled, unit, rule)) return;
        if (target.adapter) |a| if (rules.ruleIndex(rule.name) != null and !language.applies(a, rule.name)) return;
        const answer = try self.store.cached(self.model, store.digest(&.{rule.question}), target.unit_hash);
        try self.slots.add(.{ .rule = rule, .answer = answer, .known = answer != null });
        if (self.slots.len == 0) assert.panic("{s}: queued '{s}' but the pool is empty; add the question to the pool in queue()", .{ unit.path, rule.name });
    }

    /// The slots holding a job's questions.
    fn slotsOf(self: *Inference, job: *const Job) []AnswerSlot {
        if (job.first + job.count > self.slots.len) assert.panic("{s}: '{s}' claims slots {d}..{d} of {d}; set the unit's slots from the pool in queue()", .{ job.unit.path, job.unit.name, job.first, job.first + job.count, self.slots.len });
        if (job.count == 0) assert.panic("{s}: '{s}' was queued with no questions; queue a unit only when a question applies to it", .{ job.unit.path, job.unit.name });
        return self.slots.items()[job.first..][0..job.count];
    }

    fn askAll(self: *Inference) !void {
        if (self.jobs.len > self.jobs.capacity()) assert.panic("{d} functions queued in room for {d}; raise memory.Limits for --infer functions, or check fewer files at once", .{ self.jobs.len, self.jobs.capacity() });
        var pending: usize = 0;
        var waiting: usize = 0;
        for (self.jobs.items()) |*job| {
            var missing: usize = 0;
            for (self.slotsOf(job)) |slot| missing += @intFromBool(slot.answer == null);
            pending += missing;
            waiting += @intFromBool(missing > 0);
        }
        self.stats = .{ .functions = self.jobs.len, .asked = waiting };
        if (pending == 0) return;
        self.answered.store(0, .monotonic);
        if (self.concurrency == 0) assert.panic("--infer would ask the model with no requests allowed at once; set [infer] concurrency in zanity.toml to at least 1", .{});
        var semaphore: Io.Semaphore = .{ .permits = self.concurrency };
        var group: Io.Group = .init;
        // The watcher needs its own thread from the start: `async` may defer a task until `await`,
        // which would show no progress until the requests queued ahead of it were done. Without a
        // spare thread it still runs, just late.
        if (self.reporter != null) group.concurrent(self.io, watch, .{ self, self.jobs.len }) catch
            group.async(self.io, watch, .{ self, self.jobs.len });
        for (self.jobs.items()) |*job| group.async(self.io, askOne, .{ self, job, &semaphore });
        try group.await(self.io);
        for (self.jobs.items()) |*job| {
            defer job.client_errors.deinit();
            const err = job.failed orelse continue;
            if (err == error.StoreUnavailable) {
                store_failure.restoreFailureReason(self.keep_failure[0..self.keep_failure_len]);
                return err;
            }
            job.too_large = tooLarge(job, err);
            if (job.too_large) continue;
            failure = try self.describe(job, err);
            advice = adviceFor(err);
            return error.AskFailed;
        }
        if (pending > self.slots.len) assert.panic("{d} unanswered questions in {d} queued; plan() queues each question once", .{ pending, self.slots.len });
    }

    /// Reports progress every 100 ms until every function is answered; the reporter decides what to redraw.
    fn watch(self: *Inference, total: usize) void {
        const reporter = self.reporter orelse assert.panic("watching --infer progress with no reporter; askAll only watches when one is set", .{});
        if (total == 0) assert.panic("watching progress over no functions; askAll() must start the watcher only when functions are queued", .{});
        if (total > self.jobs.len) assert.panic("watching {d} functions, but only {d} are queued; askAll() must pass the number of functions it queued", .{ total, self.jobs.len });
        for (0..max_progress_ticks) |_| {
            const done = self.answered.load(.monotonic);
            reporter.report(reporter.state, done, total);
            if (done == total) return;
            self.io.sleep(.fromMilliseconds(progress_ms), .awake) catch return;
        }
    }

    fn askOne(self: *Inference, job: *Job, semaphore: *Io.Semaphore) void {
        if (job.count == 0) assert.panic("{s}: queued '{s}' with no questions; plan() only queues functions with some", .{ job.unit.path, job.unit.name });
        if (job.failed != null) assert.panic("{s}: asking about '{s}' again after it failed; askAll() must ask about each function once", .{ job.unit.path, job.unit.name });
        defer _ = self.answered.fetchAdd(1, .monotonic);
        self.ask(job, semaphore) catch |err| {
            if (err == error.Stopped) return;
            job.failed = err;
            if (!self.acked.load(.acquire) or err == error.ConnectionFailed) self.stopped.store(true, .release);
        };
    }

    fn ask(self: *Inference, job: *Job, semaphore: *Io.Semaphore) !void {
        if (job.failed != null) assert.panic("{s}: asking about '{s}' after its request failed; stop asking about a unit once its request fails", .{ job.unit.path, job.unit.name });
        const slots = self.slotsOf(job);
        var start: usize = 0;
        for (0..slots.len) |_| {
            while (start < slots.len and (slots[start].answer != null or slots[start].known)) start += 1;
            if (start == slots.len) return;
            start = try self.askFrom(job, start, semaphore);
        }
        if (start < slots.len) assert.panic("{s}: '{s}' still has questions from slot {d} of {d} after asking each at most once; advance the slot past every answered question", .{ job.unit.path, job.unit.name, start, slots.len });
    }

    /// Asks up to max_request_questions unanswered questions from `start` in one request, and
    /// returns where the next request starts.
    fn askFrom(self: *Inference, job: *Job, start: usize, semaphore: *Io.Semaphore) !usize {
        const slots = self.slotsOf(job);
        if (start >= slots.len) assert.panic("{s}: asking from slot {d} of {d}; start from a slot inside the pool", .{ job.unit.path, start, slots.len });
        var questions: [max_request_questions]tai.NamedQuestion = undefined;
        var count: usize = 0;
        var next = start;
        while (next < slots.len and count < max_request_questions) : (next += 1) {
            const slot = slots[next];
            if (slot.answer != null or slot.known) continue;
            const rule = slot.rule;
            questions[count] = .{ .name = rule.name, .question = .{ .noul = .{ .instructions = .{ .text = rule.question } } } };
            count += 1;
        }
        if (count == 0) assert.panic("{s}: a request from slot {d} carried no questions; call askFrom() only for a unit with questions left", .{ job.unit.path, start });
        const sent = slots[start..next];
        semaphore.waitUncancelable(self.io);
        defer semaphore.post(self.io);
        if (self.stopped.load(.acquire)) return error.Stopped;
        var response = self.client.systemOne(.{ .state = .{ .raw = job.state }, .questions = questions[0..count] }, .{ .diagnostics = &job.client_errors }) catch |err| {
            job.failed = err;
            if (tooLarge(job, err)) self.acked.store(true, .release);
            if (!self.acked.load(.acquire) or err == error.ConnectionFailed) self.stopped.store(true, .release);
            return err;
        };
        defer response.deinit();
        self.acked.store(true, .release);
        const usage = response.value.usage;
        job.input_tokens += usage.input_tokens;
        job.output_tokens += usage.output_tokens;
        recordAnswers(sent, response.value.answers);
        try self.keep(job, sent);
        return next;
    }

    /// Puts each answer from one response in the slot of the question it answers, and marks
    /// the questions the response skipped known, so they are not asked again.
    fn recordAnswers(sent: []AnswerSlot, answers: anytype) void {
        if (sent.len == 0) assert.panic("recording answers into 0 slots; askFrom() sends at least one question", .{});
        for (sent) |slot| if (slot.answer != null and !slot.known) assert.panic("'{s}' already holds an answer that is not kept yet; each request starts at the slot after the last one sent", .{slot.rule.name});
        for (answers) |named| {
            const p = switch (named.answer) {
                .noul => |n| n.noul,
                else => continue,
            };
            for (sent) |*slot| {
                if (std.mem.eql(u8, slot.rule.name, named.name)) slot.answer = p;
            }
        }
        // A question the server didn't answer is left unanswered rather than asked forever.
        for (sent) |*slot| if (slot.answer == null) {
            slot.known = true;
        };
    }

    /// Stores the fresh answers from one response before its request ends, so a run that is
    /// interrupted or fails later keeps every answer it was sent.
    fn keep(self: *Inference, job: *const Job, sent: []const AnswerSlot) !void {
        const unit = job.unit;
        if (sent.len == 0 or sent.len > job.count) assert.panic("{s}: keeping {d} answers about '{s}', which has {d} questions; pass the slots one request asked", .{ unit.path, sent.len, unit.name, job.count });
        if (self.model.len == 0) assert.panic("keeping answers under no model; initInference() names it", .{});
        self.keeping.lockUncancelable(self.io);
        defer self.keeping.unlock(self.io);
        for (sent) |slot| {
            if (slot.known) continue;
            const p = slot.answer orelse assert.panic("{s}: '{s}' has an unanswered question for {s} that is not marked known; askFrom() marks every question the server skipped", .{ unit.path, unit.name, slot.rule.name });
            const answer: store.Answer = .{ .model = self.model, .question = store.digest(&.{slot.rule.question}), .unit = job.unit_hash, .language = unit.language, .source = unit.source, .probability = p };
            self.store.keepAnswer(answer) catch |err| {
                if (self.keep_failure_len == 0) {
                    const reason = store_failure.failureReason();
                    self.keep_failure_len = reason.len;
                    @memcpy(self.keep_failure[0..reason.len], reason);
                }
                return err;
            };
        }
    }

    /// Observes the model's answer to each of this job's questions about its unit, and reports a
    /// finding for each answer at or above its question's threshold unless the unit was labelled
    /// not a problem.
    fn reportConfidentAnswers(self: *Inference, job: *const Job, findings: *memory.Bounded(Finding)) !void {
        const unit = job.unit;
        if (job.failed) |err| assert.panic("{s}: reporting answers about '{s}' after the request failed with {t}; the caller must skip reportConfidentAnswers() when the job failed", .{ unit.path, unit.name, err });
        for (self.slotsOf(job)) |slot| {
            const rule = slot.rule;
            const p = slot.answer orelse continue;
            const question = store.digest(&.{rule.question});
            const threshold = rule.threshold orelse self.threshold;
            const fired = p >= threshold;
            try self.store.observe(.{ .path = unit.path, .rule = rule.name, .unit = job.unit_hash, .unit_name = unit.name, .line = unit.line + 1, .language = unit.language, .model = self.model, .question = question, .probability = p, .threshold = threshold, .fired = fired });
            if (!fired) continue;
            // Someone said this is not a problem for this unit, so it isn't reported again.
            if (try self.store.labelled(rule.name, job.unit_hash) == false) continue;
            // A catalogue question's judgement is a sentence of its own; the others follow the name.
            const sentence = rule.judgement.len > 0 and std.ascii.isUpper(rule.judgement[0]);
            const message = if (sentence)
                try self.json.format("In '{s}': {s} ({s} is {d:.0}% sure).", .{ unit.name, rule.judgement, self.client.model, p * 100 })
            else
                try self.json.format("'{s}' {s} ({s} is {d:.0}% sure).", .{ unit.name, rule.judgement, self.client.model, p * 100 });
            try findings.add(.{ .path = unit.path, .line = unit.line, .column = unit.column, .rule = rule.name, .message = message, .fix = unit.fix });
        }
        if (job.first + job.count > self.slots.len) assert.panic("{s}: recorded answers about '{s}' past the {d} queued questions", .{ unit.path, unit.name, self.slots.len });
    }

    /// Keeps a row for this run in the store, with the directory it ran in and the tokens it used.
    fn keepRunInStore(self: *Inference) !void {
        var input: u64 = 0;
        var output: u64 = 0;
        for (self.jobs.items()) |job| {
            input += job.input_tokens;
            output += job.output_tokens;
        }
        var buffer: [std.fs.max_path_bytes]u8 = undefined;
        const length = try Io.Dir.cwd().realPathFile(self.io, ".", &buffer);
        if (length == 0) assert.panic("the directory zanity runs in resolved to an empty path; realPath() must return at least '/'", .{});
        const s = self.stats;
        if (s.asked > s.functions) assert.panic("--infer asked about {d} of {d} functions; askAll() must count only queued functions as asked", .{ s.asked, s.functions });
        if (s.asked == 0 and input + output > 0) assert.panic("{d} tokens used with no function asked about; ask() must record usage only for a request it made", .{input + output});
        try self.store.keepRunTotals(.{ .path = buffer[0..length], .units = s.functions, .asked = s.asked, .cached = s.functions - s.asked, .input_tokens = input, .output_tokens = output });
    }

    /// The language and source identify a function; the model is kept alongside.
    fn unitHash(self: *const Inference, unit: *const Unit) store.Digest {
        if (self.model.len == 0) assert.panic("answers are stored under no model; initInference() names it", .{});
        if (unit.language.len == 0) assert.panic("{s}: unit '{s}' has no language; facts.unit() must record the file's language with each function", .{ unit.path, unit.name });
        return store.digest(&.{ unit.language, unit.source });
    }

    /// The request state: the language and the function's source, as JSON.
    fn stateOf(self: *Inference, unit: *const Unit) ![]const u8 {
        if (unit.language.len == 0) assert.panic("{s}: '{s}' has no language to tell the model; facts.unit() must record the file's language with each function", .{ unit.path, unit.name });
        const start = self.json.used;
        var writer: Io.Writer = .fixed(self.json.buffer[start..]);
        var json: std.json.Stringify = .{ .writer = &writer };
        const written = switch (unit.kind) {
            .function, .fixture, .@"test" => json.write(.{ .language = unit.language, .function = unit.source }),
            .file => json.write(.{ .language = unit.language, .file = unit.path, .source = unit.source }),
            .setting => json.write(.{ .file = unit.path, .line = unit.source }),
            .project => json.write(.{ .files = unit.source }),
            .cluster => json.write(.{ .language = unit.language, .repeated = unit.source }),
        };
        written catch {
            memory.setExceededLimit("bytes of --infer requests; raise memory.Limits.judgement_bytes");
            return error.LimitExceeded;
        };
        self.json.used += writer.end;
        if (writer.end <= unit.source.len) assert.panic("{s}: the request for '{s}' is {d} bytes, no longer than its {d}-byte source; stateOf() must include the whole source in the request", .{ unit.path, unit.name, writer.end, unit.source.len });
        return self.json.buffer[start..self.json.used];
    }

    /// Says on stderr how many units --infer had questions about and how many it asked, unless
    /// -q, then names each unit the server refused as too large, whose questions went unasked.
    pub fn summarise(self: *Inference, ctx: anytype) !void {
        const stats = self.stats;
        if (stats.asked > stats.functions) assert.panic("--infer asked about {d} of {d} functions; askAll() must count only queued functions as asked", .{ stats.asked, stats.functions });
        if (stats.seconds < 0) assert.panic("--infer took {d} seconds; measure the time with the .awake clock, which never runs backwards", .{stats.seconds});
        if (!ctx.quiet and stats.functions > 0) try ctx.diagnostic(try self.json.format("zanity: --infer had questions about {d} {s}: {d} answered from the store, {d} asked of {s} in {d}m{d:0>2}s.", .{
            stats.functions,
            if (stats.functions == 1) "function" else "functions",
            stats.functions - stats.asked,
            stats.asked,
            self.client.model,
            @divTrunc(stats.seconds, 60),
            @as(u64, @intCast(@mod(stats.seconds, 60))),
        }));
        for (self.jobs.items()) |job| {
            const err = job.failed orelse continue;
            if (!job.too_large) assert.panic("{s}: '{s}' failed with {t} but the run went on; askAll() stops at any failure but a unit too large to send", .{ job.unit.path, job.unit.name, err });
            const unit = job.unit;
            try ctx.diagnostic(try self.json.format("zanity: {s} refused '{s}' in {s} as too large for one request ({d} bytes), so its questions were not asked; split it into smaller files or functions to have them asked.", .{ self.client.model, unit.name, unit.path, unit.source.len }));
        }
    }

    fn describe(self: *Inference, job: *const Job, err: anyerror) ![]const u8 {
        if (job.failed == null) assert.panic("{s}: describing a failure ({t}) for '{s}', whose request succeeded; call describe() only for a job whose failed is set", .{ job.unit.path, err, job.unit.name });
        const d = job.client_errors;
        const status: u32 = if (d.status) |s| @backingInt(s) else 0;
        const detail = std.mem.trim(u8, d.body[0..@min(d.body.len, 300)], " \t\r\n");
        const text = try self.json.format("{s} at {s} could not judge '{s}' in {s}: {t} (HTTP {d}, {d} attempts){s}{s}", .{ self.client.model, self.client.base_url, job.unit.name, job.unit.path, err, status, d.attempts, if (detail.len > 0) ": " else "", detail });
        if (text.len == 0) assert.panic("describing a failed model call produced no text; describe() must write the error and the function, so check its format call", .{});
        return text;
    }
};

/// Whether the server refused a request for its size: HTTP 413, or Jev's max_tokens_exceeded.
fn tooLarge(job: *const Job, err: anyerror) bool {
    if (job.failed == null) assert.panic("{s}: asking whether '{s}' was too large to send, though its request succeeded; call tooLarge() only after a failed request", .{ job.unit.path, job.unit.name });
    const d = job.client_errors;
    if (d.status == .payload_too_large) return true;
    const named = std.mem.indexOf(u8, d.body, "-token") != null and std.mem.indexOf(u8, d.body, "limit") != null;
    const refused = err == error.BadRequest and (std.mem.indexOf(u8, d.body, "max_tokens_exceeded") != null or named);
    if (refused and d.status != .bad_request) assert.panic("{s}: '{s}' was refused as too large with HTTP {d}, not 400; tai reports BadRequest only for 400", .{ job.unit.path, job.unit.name, if (d.status) |s| @backingInt(s) else 0 });
    return refused;
}

/// What to do about a request that failed, by what the server or connection said.
fn adviceFor(err: anyerror) []const u8 {
    const text: []const u8 = switch (err) {
        error.Unauthorized, error.PermissionDenied => "Check the API key in TYPESAFE_API_KEY, or the variable [infer] api_key_env names, then run again; answers already received are cached.",
        error.ConnectionFailed => "Nothing answered at that address, so zanity stopped asking; start the server, or fix TYPESAFE_BASE_URL or [infer] url, then run again; answers already received are cached.",
        error.InvalidBaseUrl, error.NotFound => "Check TYPESAFE_BASE_URL, or [infer] url, and the network, then run again; answers already received are cached.",
        error.RateLimited, error.Overloaded => "The server is busy; wait, or lower [infer] concurrency in zanity.toml, then run again; answers already received are cached.",
        error.ServerError, error.RequestTimeout => "The server failed; run again later; answers already received are cached.",
        else => "The server refused the request; run again, and report it with the detail above if it happens twice. Answers already received are cached.",
    };
    if (text.len == 0) assert.panic("no advice for {t}; give every case in adviceFor() a sentence", .{err});
    if (!std.mem.endsWith(u8, text, ".")) assert.panic("the advice for {t} is not a sentence: '{s}'", .{ err, text });
    return text;
}

/// The variable's value, or null when it is unset or blank, as tai treats the environment, or
/// holds a line break, which no key or address does and which would split a request header.
pub fn present(environ: *const std.process.Environ.Map, name: []const u8) ?[]const u8 {
    if (name.len == 0) assert.panic("reading an unnamed environment variable; pass a name such as TYPESAFE_API_KEY", .{});
    const value = std.mem.trim(u8, environ.get(name) orelse return null, " \t\r\n");
    if (value.len == 0 or std.mem.indexOfAny(u8, value, "\r\n") != null) return null;
    if (std.mem.indexOfScalar(u8, name, '=') != null) assert.panic("reading the variable '{s}', whose name holds an equals sign; pass only the name", .{name});
    return value;
}
