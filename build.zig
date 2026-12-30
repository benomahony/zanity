const std = @import("std");
const manifest = @import("languages/manifest.zig");

pub fn build(b: *std.Build) void {
    if (manifest.entries.len == 0) std.debug.panic("languages/manifest.zon lists no languages; zanity needs at least one grammar", .{});
    if (manifest.tables.len == 0) std.debug.panic("languages/tables.zon has no name tables; every ecosystem in manifest.zon needs one", .{});
    const target = b.standardTargetOptions(.{});
    // Without -Doptimize, the installed zanity is ReleaseSafe, as fast as a release, so
    // `./zig-out/bin/zanity` is never a slow Debug build; the tests build Debug, which compiles quickest.
    const chosen = b.option(std.builtin.OptimizeMode, "optimize", "Optimisation mode; the installed zanity defaults to ReleaseSafe and the tests to Debug");
    const optimize = chosen orelse .safe;
    const test_optimize = chosen orelse .debug;

    const strip = b.option(bool, "strip", "Leave debug info out of the binary, as release builds do") orelse false;
    // The release workflow passes the version it is about to tag; any other build is a dev build.
    const version = b.option([]const u8, "version", "The version zanity --version reports, as a release sets it") orelse "dev";

    const exe = b.addExecutable(.{ .name = "zanity", .root_module = module(b, "src/main.zig", target, optimize) });
    exe.root_module.strip = strip;
    const build_info = b.addOptions();
    build_info.addOption([]const u8, "version", version);
    exe.root_module.addOptions("build_info", build_info);
    b.installArtifact(exe);

    addRelease(b, build_info);

    addRepoFileStep(b, .{ .step = "schema", .program = "src/schema.zig", .output = "zanity.schema.json", .description = "Write zanity.schema.json, the schema editors check zanity.toml against" });
    addRepoFileStep(b, .{ .step = "coverage", .program = "src/coverage.zig", .output = "tests/golden/untested.txt", .description = "Write tests/golden/untested.txt, the rules each language runs with no golden case yet", .reads_repo = true });

    const run = b.addRunArtifact(exe);
    run.step.dependOn(b.getInstallStep());
    run.addPassthruArgs();
    b.step("run", "Run zanity").dependOn(&run.step);

    // `zig build bench` measures zanity as released, ReleaseSafe: a Debug zanity fills its buffers
    // and keeps every safety check, so its timings say nothing about a release. -Dzanity measures
    // a zanity already built, such as a release's, so the bench compiles only itself.
    const harness = b.addExecutable(.{ .name = "bench", .root_module = module(b, "src/bench.zig", target, .ReleaseFast) });
    b.step("bench-tool", "Install the bench harness alone, to run on corpora with a zanity built elsewhere").dependOn(&b.addInstallArtifact(harness, .{}).step);
    const bench = b.addRunArtifact(harness);
    const profile_rules = b.option(bool, "profile-rules", "Report direct rule CPU and paired cold marginal costs instead of the normal benchmark") orelse false;
    if (b.option([]const u8, "zanity", "A zanity already built for zig build bench to measure, such as a release's, instead of building one")) |built| {
        if (profile_rules) std.debug.panic("-Dprofile-rules times rules in a zanity built with profiling; omit -Dzanity={s}", .{built});
        bench.addArg(built);
    } else {
        const measured = b.addExecutable(.{ .name = "zanity", .root_module = module(b, "src/main.zig", target, .ReleaseSafe) });
        measured.root_module.addOptions("build_info", build_info);
        if (profile_rules) measured.root_module.addOptions("profile_options", profileOptions(b, true));
        bench.addArtifactArg(measured);
    }
    bench.addArg(b.graph.zig_exe);
    if (profile_rules) bench.addArg("--profile-rules=yes");
    if (b.option([]const u8, "corpus", "The directory zig build bench checks; Zig's standard library by default")) |corpus| bench.addArg(b.fmt("--corpus={s}", .{corpus}));
    if (b.option([]const u8, "compare", "A branch, tag or commit zig build bench builds and measures beside this one")) |ref| bench.addArg(b.fmt("--compare={s}", .{ref}));
    if (b.option([]const u8, "compare-zanity", "A zanity already built at -Dcompare's ref, such as its release, for zig build bench to measure instead of building it")) |built| bench.addArg(b.fmt("--compare-zanity={s}", .{built}));
    if (b.option([]const u8, "rules", "The rules zig build bench's zanity check runs, as --rules takes them; all by default")) |list| bench.addArg(b.fmt("--rules={s}", .{list}));
    if (b.option([]const u8, "language", "Benchmark only the named language (for example zig or python)")) |lang| bench.addArg(b.fmt("--language={s}", .{lang}));
    bench.has_side_effects = true;
    b.step("bench", "Time zanity check and its peak memory, cold and warm, against the fastest this machine could parse the corpus").dependOn(&bench.step);
    const repo_root = b.path(".");

    // `zig build test` is the fast loop: the code's own tests, with no zanity binary to build.
    const unit = b.addRunArtifact(b.addTest(.{ .root_module = unitModule(b, target, test_optimize) }));
    unit.setCwd(repo_root);
    unit.has_side_effects = true;
    unit.producer.?.root_module.addAnonymousImport("coverage_baseline", .{ .root_source_file = b.path("tests/golden/untested.txt") });
    // The same check CI runs first, so an unformatted file fails here before it is pushed.
    const fmt = b.addFmt(.{ .paths = &.{ b.path("build.zig"), b.path("build.zig.zon"), b.path("src"), b.path("languages") }, .check = true });
    const test_step = b.step("test", "Check formatting and run the unit tests");
    test_step.dependOn(&fmt.step);
    test_step.dependOn(&unit.step);
    // `zig build test-integration` runs a zanity built like the tests: the golden fixtures, the
    // CLI, and zanity checking its own source, which must pass every rule. A release build is one
    // LLVM compile of all of zanity that any edit repeats, so the tests run a Debug one by default.
    const tested = if (test_optimize == optimize) exe else b.addExecutable(.{ .name = "zanity", .root_module = module(b, "src/main.zig", target, test_optimize) });
    if (tested != exe) tested.root_module.addOptions("build_info", build_info);
    const integration = addIntegrationTests(b, tested, target, test_optimize);
    addCi(b, test_step, integration, tested);
    addRealProjects(b, tested);
}

/// Embed repository inputs and freshly rendered pages for the consistency tests.
fn unitModule(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode) *std.Build.Module {
    const unit_module = module(b, "src/tests.zig", target, optimize);
    const assets = [_][]const u8{
        "catalogue/catalogue.json",
        "catalogue/questions.json",
    };
    const generate_docs = b.addSystemCommand(&.{ "python3", "docs/sync.py", "--output-dir" });
    generate_docs.setCwd(b.path("."));
    // The small renderer discovers rule and fixture inputs itself. Generate fresh for each test build.
    generate_docs.has_side_effects = true;
    const docs = generate_docs.addOutputDirectoryArg2("zanity-reference", .{});
    const pages = [_][]const u8{ "rules.smd", "test-checks.smd", "understanding.smd" };
    for (pages) |page| unit_module.addAnonymousImport(b.fmt("docs/content/{s}", .{page}), .{
        .root_source_file = docs.path(b, page),
    });
    const examples = [_][]const u8{ "swallowed", "test_total", "query" };
    const suffixes = [_][]const u8{ ".py", "_ok.py", ".expected" };
    const before = unit_module.import_table.count();
    for (assets) |path| {
        if (unit_module.import_table.contains(path)) std.debug.panic("consistency asset '{s}' would replace an existing unit test import", .{path});
        unit_module.addAnonymousImport(path, .{ .root_source_file = b.path(path) });
    }
    for (examples) |example| {
        for (suffixes) |suffix| {
            const path = b.fmt("tests/golden/docs/{s}{s}", .{ example, suffix });
            unit_module.addAnonymousImport(path, .{ .root_source_file = b.path(path) });
        }
    }
    const added = assets.len + examples.len * suffixes.len;
    if (unit_module.import_table.count() != before + added) std.debug.panic("expected to add {d} distinct consistency asset imports; check for duplicate paths", .{added});
    return unit_module;
}

/// The platforms a release ships for. Linux builds link musl statically, so one binary runs on
/// any distribution.
const release_targets = [_]struct { name: []const u8, query: std.Target.Query }{
    .{ .name = "linux-x86_64", .query = .{ .cpu_arch = .x86_64, .os_tag = .linux, .abi = .musl } },
    .{ .name = "linux-aarch64", .query = .{ .cpu_arch = .aarch64, .os_tag = .linux, .abi = .musl } },
    .{ .name = "macos-x86_64", .query = .{ .cpu_arch = .x86_64, .os_tag = .macos } },
    .{ .name = "macos-aarch64", .query = .{ .cpu_arch = .aarch64, .os_tag = .macos } },
    .{ .name = "windows-x86_64", .query = .{ .cpu_arch = .x86_64, .os_tag = .windows } },
};

/// `zig build release`: a stripped ReleaseSafe binary for every platform in release_targets, in
/// zig-out/release as zanity-<os>-<arch>. The names carry no version, so the latest release always
/// has the same download URLs. ReleaseSafe keeps bounds and overflow checks, so a bug stops with a
/// message instead of silently checking the wrong thing.
/// A file kept in the repo but written by zanity's own code, so it can't drift from the code.
const RepoFile = struct {
    step: []const u8,
    program: []const u8,
    output: []const u8,
    description: []const u8,
    /// Whether the program reads the repo, as the untested list reads the manifest and golden
    /// cases. It then runs from the repo root, and always reruns, because the files it reads are
    /// outside the build graph.
    reads_repo: bool = false,
};

/// Adds `zig build <step>`, which builds the file's program for this machine, runs it and copies
/// what it prints over the committed file.
fn addRepoFileStep(b: *std.Build, file: RepoFile) void {
    if (b.top_level_steps.contains(file.step)) std.debug.panic("zig build {s} is added twice; add each repo file's step once from build()", .{file.step});
    if (file.output.len == 0 or std.fs.path.isAbsolute(file.output)) std.debug.panic("zig build {s} writes '{s}'; name a path inside the repo", .{ file.step, file.output });
    const program = b.addExecutable(.{ .name = file.step, .root_module = module(b, file.program, b.graph.host, .Debug) });
    const run = b.addRunArtifact(program);
    if (file.reads_repo) {
        run.setCwd(b.path("."));
        run.has_side_effects = true;
    }
    const write = b.addUpdateSourceFiles();
    write.addCopyFileToSource(run.captureStdOut(.{}), file.output);
    b.step(file.step, file.description).dependOn(&write.step);
}

fn addRelease(b: *std.Build, build_info: *std.Build.Step.Options) void {
    const only = b.option([]const u8, "platform", "Build only this release platform, such as linux-x86_64; the release workflow builds each on its own runner");
    const release = b.step("release", "Build every released platform into zig-out/release");
    for (release_targets) |platform| {
        if (only) |name| if (!std.mem.eql(u8, name, platform.name)) continue;
        const target = b.resolveTargetQuery(platform.query);
        const resolved = target.result;
        const os = @tagName(resolved.os.tag);
        if (!std.mem.startsWith(u8, platform.name, os)) std.debug.panic("the release platform '{s}' builds for {s}, so its download would be misnamed; start its name in release_targets with '{s}-'", .{ platform.name, os, os });
        const exe = b.addExecutable(.{ .name = "zanity", .root_module = module(b, "src/main.zig", target, .ReleaseSafe) });
        exe.root_module.strip = true;
        exe.root_module.addOptions("build_info", build_info);
        const install = b.addInstallArtifact(exe, .{
            .dest_dir = .{ .override = .{ .custom = "release" } },
            .dest_sub_path = b.fmt("zanity-{s}{s}", .{ platform.name, target.result.exeFileExt() }),
            .pdb_dir = .disabled,
        });
        release.dependOn(&install.step);
    }
    const installs = release.dependencies.items;
    if (only) |name| if (installs.len != 1) std.debug.panic("-Dplatform={s} matches {d} release platforms; name one from release_targets, such as linux-x86_64", .{ name, installs.len });
    if (only == null and installs.len != release_targets.len) std.debug.panic("the release step builds {d} binaries for {d} platforms; add each platform's install step once", .{ installs.len, release_targets.len });
}

/// Vendored C (tree-sitter and the grammars) is built optimised and without UBSan in every mode:
/// in a Debug build, compiling the queries alone took over a second per language.
const no_coverage = "-fno-sanitize-coverage=trace-pc-guard,trace-cmp,inline-8bit-counters,pc-table,trace-div,trace-gep,trace-loads,trace-stores";

var query_analysis: ?std.Build.LazyPath = null;

/// The output of one build step, added the first time a module asks for it, that runs a host
/// tool and hands every module compiling zanity the file it writes. It depends only on languages/,
/// so every target shares the one step.
fn queryAnalysis(b: *std.Build) std.Build.LazyPath {
    if (query_analysis) |path| return path;
    if (manifest.entries.len == 0) std.debug.panic("languages/manifest.zon lists no languages, so there are no queries to analyse", .{});
    const generator_module = baseModule(b, "src/query_analysis_gen.zig", b.graph.host, .Debug);
    if (generator_module.import_table.get("query_analysis") != null) std.debug.panic("query_analysis_gen imports the analysis it writes; build it with baseModule()", .{});
    const generator = b.addExecutable(.{ .name = "query_analysis_gen", .root_module = generator_module });
    const path = b.addRunArtifact(generator).addOutputFileArg("query_analysis.zig");
    query_analysis = path;
    return path;
}

/// The only runtime executable and checked-in assets used by the integration modules.
fn addIntegrationTests(b: *std.Build, exe: *std.Build.Step.Compile, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode) *std.Build.Step {
    if (exe.kind != .exe) std.debug.panic("integration tests require the built zanity executable, not a {t}", .{exe.kind});
    const integration_module = module(b, "src/integration.zig", target, optimize);
    const options = b.addOptions();
    options.addOptionPath("zanity", exe.getEmittedBin());
    const zanity_cli = b.createModule(.{ .root_source_file = b.path("src/integration_zanity.zig") });
    const paths = options.createModule();
    zanity_cli.addImport("paths", paths);
    integration_module.addImport("paths", paths);
    integration_module.addImport("zanity_cli", zanity_cli);
    integration_module.addAnonymousImport("committed_schema", .{ .root_source_file = b.path("zanity.schema.json") });
    const suite = b.addOptions();
    suite.addOption(bool, "slow_tests", b.option(bool, "slow-tests", "Also run the integration tests too slow for the pre-push hook, as CI does") orelse false);
    integration_module.addImport("suite", suite.createModule());
    const lua_test = b.createModule(.{ .root_source_file = b.path("tests/integration/fixed_assertions_test.zig"), .target = target, .optimize = optimize });
    lua_test.addImport("zanity_cli", zanity_cli);
    lua_test.addAnonymousImport("lua_assertions", .{ .root_source_file = b.path("tests/fixtures/fix/assertions.lua") });
    if (integration_module.import_table.get("zanity_cli") != zanity_cli) std.debug.panic("integration tests must import the build-owned zanity module at {*}", .{zanity_cli});
    // Its runner prints each test's time and the slowest tests, so a slow CI run shows its cause.
    const integration_tests = b.addTest(.{ .root_module = integration_module, .test_runner = .{ .path = b.path("src/test_runner.zig"), .mode = .simple } });
    const step = b.step("test-integration", "Run the built zanity end to end, on the golden fixtures and on its own source");
    // One process per core, each taking every shards-th test, so the run lasts as long as its
    // slowest shard rather than the sum of every test.
    const shards = std.Thread.getCpuCount() catch |err| std.debug.panic("could not count the CPUs to shard the integration tests across ({t})", .{err});
    const summary = b.addRunArtifact(integration_tests);
    summary.setName("integration tests summary");
    summary.addArg("--summarize");
    for (0..shards) |index| {
        const shard = b.addRunArtifact(integration_tests);
        shard.setName(b.fmt("integration tests, shard {d} of {d}", .{ index + 1, shards }));
        shard.addArgs(&.{ "--shard", b.fmt("{d}/{d}", .{ index, shards }) });
        shard.setCwd(b.path("."));
        // Checked rather than inherited stdio: a step that inherits it holds the build's stderr
        // lock for its whole run, which would run the shards one at a time.
        shard.expectExitCode(0);
        shard.has_side_effects = true;
        // Normal output goes to captured stdout so stderr stays empty on pass; AI_AGENT is
        // stripped in integration_zanity instead of mutating env_map here, which would snapshot
        // the host environment into the build configuration and print it on failed_command.
        summary.addFileArg(shard.captureStdOut(.{}));
    }
    summary.has_side_effects = true;
    step.dependOn(&summary.step);
    // The external fixture test is its own root so Zig actually discovers and runs it.
    const lua_probe = b.addRunArtifact(b.addTest(.{ .root_module = lua_test }));
    lua_probe.setCwd(b.path("."));
    lua_probe.has_side_effects = true;
    step.dependOn(&lua_probe.step);
    return step;
}

/// The generated files, each checked by the script that writes it, and the parity floors.
const generated_checks = [_]struct { name: []const u8, argv: []const []const u8 }{
    .{ .name = "catalogue.json is current", .argv = &.{ "python3", "catalogue/sync.py", "--check" } },
    .{ .name = "TRIAGE.md is current", .argv = &.{ "python3", "catalogue/triage.py", "--check" } },
    .{ .name = "comparison pages are current", .argv = &.{ "python3", "bench/parity/page.py", "--check" } },
    .{ .name = "parity coverage holds its floors", .argv = &.{ "python3", "bench/parity/ratchet.py" } },
    .{ .name = "parity page, ratchet and score tests", .argv = &.{ "python3", "-m", "unittest", "bench.parity.test_page", "bench.parity.test_ratchet", "bench.parity.test_score" } },
};

/// `zig build real-projects`: checks the project files of real repositories with the zanity the tests
/// use, so CI compiles nothing more for it. Apart from `ci`, as it downloads them.
fn addRealProjects(b: *std.Build, zanity: *std.Build.Step.Compile) void {
    if (zanity.kind != .exe) std.debug.panic("zig build real-projects runs the zanity executable, not a {t}", .{zanity.kind});
    if (b.top_level_steps.contains("real-projects")) std.debug.panic("zig build real-projects is added twice; add it once from build()", .{});
    const check = b.addSystemCommand(&.{"scripts/check-real-projects"});
    check.addArtifactArg(zanity);
    check.has_side_effects = true;
    b.step("real-projects", "Check the project files of real repositories, failing if zanity crashes on one").dependOn(&check.step);
}

/// `zig build ci`: everything a commit must pass, the one gate CI and the pre-push hook both run.
/// The tests, zanity checking every file in the repository with every rule as a user's CI would,
/// and the generated files. -Dsemantic adds --semantic, which needs the embeddings server that
/// scripts/semantic-server starts.
fn addCi(b: *std.Build, tests: *std.Build.Step, integration: *std.Build.Step, zanity: *std.Build.Step.Compile) void {
    if (zanity.kind != .exe) std.debug.panic("zig build ci checks the repository with the zanity executable, not a {t}", .{zanity.kind});
    if (b.top_level_steps.contains("ci")) std.debug.panic("zig build ci is added twice; add it once from build()", .{});
    const semantic = b.option(bool, "semantic", "zig build ci also checks with --semantic, against the server scripts/semantic-server starts") orelse false;
    const ci = b.step("ci", "Run everything CI runs: the tests, zanity's check of its own repository and the generated files");
    const own = b.step("self-check", "Check this repository with zanity, and that its generated files are current");
    ci.dependOn(tests);
    ci.dependOn(integration);
    ci.dependOn(own);
    const self_check = b.addRunArtifact(zanity);
    self_check.setCwd(b.path("."));
    self_check.addArgs(&.{ "check", ".", "--production", "--fail-on", "warning", "--plain" });
    if (semantic) self_check.addArg("--semantic");
    // Checked, so it runs alongside the tests rather than holding the stderr lock, and rerun
    // every time, since the repository it reads is not among the step's inputs.
    self_check.expectExitCode(0);
    self_check.expectStdOutEqual("");
    self_check.expectStdErrMatch("no issues found");
    self_check.has_side_effects = true;
    own.dependOn(&self_check.step);
    for (generated_checks) |generated| {
        const check = b.addSystemCommand(generated.argv);
        check.setCwd(b.path("."));
        check.setName(generated.name);
        own.dependOn(&check.step);
    }
}

fn module(b: *std.Build, root: []const u8, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode) *std.Build.Module {
    if (std.mem.eql(u8, root, "src/query_analysis_gen.zig")) std.debug.panic("{s} is query_analysis_gen, which cannot import the analysis it writes; build it with baseModule()", .{root});
    const mod = baseModule(b, root, target, optimize);
    mod.addOptions("profile_options", profileOptions(b, false));
    mod.addAnonymousImport("query_analysis", .{ .root_source_file = queryAnalysis(b) });
    if (std.mem.eql(u8, root, "src/tests.zig")) addArchitectureInputs(b, mod) catch |err| {
        std.debug.panic("cannot collect the architecture test sources: {t}", .{err});
    };
    if (mod.import_table.get("query_analysis") == null) std.debug.panic("{s} has no query_analysis import to compile its queries with", .{root});
    return mod;
}

/// Embed the exact source corpus the architecture tests use, including files added after a build.
fn addArchitectureInputs(b: *std.Build, test_module: *std.Build.Module) !void {
    if (test_module.import_table.contains("architecture_inputs")) std.debug.panic("architecture inputs are already registered on the unit test module", .{});
    var paths: ArchitecturePaths = .{};
    try paths.keep("build.zig");
    for ([_][]const u8{ "src", "languages" }) |directory| try appendArchitectureSources(b, &paths, directory);
    if (paths.len < 3) std.debug.panic("architecture input discovery found {d} files; expected build.zig and source files", .{paths.len});
    const names = paths.names[0..paths.len];
    std.mem.sort([]const u8, names, {}, architecturePathLess);
    for (names) |path| test_module.addAnonymousImport(path, .{ .root_source_file = b.path(path) });
    const options = b.addOptions();
    options.addOption([]const []const u8, "paths", names);
    test_module.addOptions("architecture_inputs", options);
}

const ArchitecturePaths = struct {
    names: [512][]const u8 = undefined,
    bytes: [128 * 1024]u8 = undefined,
    len: usize = 0,
    used: usize = 0,

    fn keep(self: *ArchitecturePaths, path: []const u8) !void {
        if (path.len == 0) std.debug.panic("cannot embed an architecture file with an empty path", .{});
        if (self.len > self.names.len or self.used > self.bytes.len) std.debug.panic("architecture paths are past storage ({d} names, {d} bytes)", .{ self.len, self.used });
        if (self.len == self.names.len or path.len > self.bytes.len - self.used) return error.ArchitectureSourceLimitExceeded;
        const stored = self.bytes[self.used..][0..path.len];
        @memcpy(stored, path);
        self.names[self.len] = stored;
        self.len += 1;
        self.used += path.len;
    }
};

fn architecturePathLess(_: void, first: []const u8, second: []const u8) bool {
    if (first.len == 0) std.debug.panic("first architecture path is empty; not comparable with '{s}'", .{second});
    if (second.len == 0) std.debug.panic("second architecture path is empty; not comparable with '{s}'", .{first});
    return std.mem.order(u8, first, second) == .lt;
}

fn appendArchitectureSources(b: *std.Build, paths: *ArchitecturePaths, relative: []const u8) !void {
    if (relative.len == 0) std.debug.panic("architecture source directory cannot be the whole build root", .{});
    const io = b.graph.io;
    var dir = try b.root.openDir(io, relative, .{ .iterate = true });
    defer dir.close(io);
    var walker = try dir.walk(b.allocator);
    defer walker.deinit();
    b.dependOnDirectoryContents(b.path(relative));
    const before = paths.len;
    var path_buffer: [std.Io.Dir.max_path_bytes]u8 = undefined;
    while (try walker.next(io)) |entry| {
        if (entry.kind != .directory and (entry.kind != .file or !std.mem.endsWith(u8, entry.basename, ".zig"))) continue;
        const path = try std.fmt.bufPrint(&path_buffer, "{s}/{s}", .{ relative, entry.path });
        std.mem.replaceScalar(u8, path, '\\', '/');
        if (entry.kind == .directory) {
            b.dependOnDirectoryContents(b.path(path));
            continue;
        }
        try paths.keep(path);
    }
    if (paths.len == before) std.debug.panic("architecture source directory '{s}' contained no Zig files", .{relative});
}

fn profileOptions(b: *std.Build, enabled: bool) *std.Build.Step.Options {
    const profiling = b.addOptions();
    const contents = &profiling.contents;
    if (contents.items.len != 0) std.debug.panic("fresh Bench profile options already have {d} bytes", .{contents.items.len});
    profiling.addOption(bool, "enabled", enabled);
    if (contents.items.len == 0) std.debug.panic("writing Bench profile enabled={any} produced an empty option module", .{enabled});
    return profiling;
}

fn baseModule(b: *std.Build, root: []const u8, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode) *std.Build.Module {
    const cli = b.dependency("zclig", .{ .target = target, .optimize = optimize }).module("zclig");
    const adapters = b.createModule(.{
        .root_source_file = b.path("languages/adapters.zig"),
        .target = target,
        .optimize = optimize,
    });
    const mod = b.createModule(.{
        .root_source_file = b.path(root),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .imports = &.{
            .{ .name = "adapters", .module = adapters },
            .{ .name = "zclig", .module = cli },
            .{ .name = "tai", .module = b.dependency("tai", .{ .target = target, .optimize = optimize }).module("tai") },
        },
    });
    if (!std.mem.endsWith(u8, root, ".zig")) std.debug.panic("module root '{s}' is not a .zig file", .{root});
    if (!std.mem.startsWith(u8, root, "src/")) std.debug.panic("module root '{s}' is outside src/; zanity's modules live there", .{root});
    mod.addCSourceFile(.{
        .file = b.path("src/query_analysis.c"),
        .flags = &.{ "-std=c11", "-O2", "-fno-sanitize=undefined", "-D_POSIX_C_SOURCE=200112L", "-D_DEFAULT_SOURCE", "-D_DARWIN_C_SOURCE", no_coverage },
    });
    const sqlite = b.dependency("sqlite", .{});
    mod.addCSourceFile(.{
        .file = sqlite.path("sqlite3.c"),
        .flags = &.{ "-O2", "-fno-sanitize=undefined", "-DSQLITE_THREADSAFE=1", "-DSQLITE_ENABLE_MEMSYS5", "-DSQLITE_DEFAULT_MEMSTATUS=0", "-DSQLITE_DQS=0", "-DSQLITE_OMIT_LOAD_EXTENSION", no_coverage },
    });
    const libyaml = b.dependency("libyaml", .{});
    mod.addCSourceFiles(.{
        .root = libyaml.path("src"),
        .files = &.{ "api.c", "parser.c", "reader.c", "scanner.c" },
        .flags = &.{ "-O2", "-DYAML_DECLARE_STATIC", "-DYAML_VERSION_MAJOR=0", "-DYAML_VERSION_MINOR=2", "-DYAML_VERSION_PATCH=5", "-DYAML_VERSION_STRING=\"0.2.5\"", no_coverage },
    });
    mod.addCSourceFile(.{ .file = b.path("src/config_yaml_events.c"), .flags = &.{ "-DYAML_DECLARE_STATIC", no_coverage } });
    mod.addIncludePath(libyaml.path("include"));
    mod.addIncludePath(sqlite.path("."));
    mod.addIncludePath(b.path("vendor/tree-sitter/include"));
    mod.addIncludePath(b.path("vendor/tree-sitter/src"));
    for (manifest.entries) |entry| {
        const dir = b.fmt("languages/{s}/grammar", .{entry.name});
        const flags: []const []const u8 = &.{ "-std=c11", "-O2", "-fno-sanitize=undefined", no_coverage };
        mod.addCSourceFile(.{ .file = b.path(b.fmt("{s}/parser.c", .{dir})), .flags = flags });
        if (entry.scanner) mod.addCSourceFile(.{ .file = b.path(b.fmt("{s}/scanner.c", .{dir})), .flags = flags });
        mod.addIncludePath(b.path(dir));
    }
    return mod;
}
