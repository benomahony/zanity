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

    addBench(b, build_info);
    const repo_root = b.path(".");

    // `zig build test` is the fast loop: the code's own tests, with no zanity binary to build.
    const unit = b.addRunArtifact(b.addTest(.{ .root_module = module(b, "src/tests.zig", target, test_optimize) }));
    unit.setCwd(repo_root);
    unit.has_side_effects = true;
    // The same check CI runs first, so an unformatted file fails here before it is pushed.
    const fmt = b.addFmt(.{ .paths = &.{ b.path("build.zig"), b.path("build.zig.zon"), b.path("src"), b.path("languages") }, .check = true });
    const test_step = b.step("test", "Check formatting and run the unit tests");
    test_step.dependOn(&fmt.step);
    test_step.dependOn(&unit.step);
    // The site's pages are written from README.md and src/rules.zig, so a page edited by hand
    // fails here instead of in the Docs workflow, which rewrites it.
    const docs = b.addSystemCommand(&.{ "python3", "docs/sync.py", "--check" });
    docs.setCwd(repo_root);
    docs.has_side_effects = true;
    test_step.dependOn(&docs.step);

    // `zig build test-integration` runs the built zanity: the golden fixtures, the CLI, and
    // zanity checking its own source, which must pass every rule.
    const integration_module = module(b, "src/integration.zig", target, test_optimize);
    const options = b.addOptions();
    options.addOptionPathUntracked("zanity", .{ .relative = .{ .base = .install_bin, .sub_path = b.fmt("zanity{s}", .{target.result.exeFileExt()}) } });
    integration_module.addOptions("paths", options);
    // Its runner prints each test's time and the slowest tests, so a slow CI run shows its cause.
    const integration = b.addRunArtifact(b.addTest(.{ .root_module = integration_module, .test_runner = .{ .path = b.path("src/test_runner.zig"), .mode = .simple } }));
    integration.step.dependOn(b.getInstallStep());
    integration.setCwd(repo_root);
    integration.has_side_effects = true;
    // Under a coding agent, check would speak to it; the tests expect the output anyone else gets.
    integration.removeEnvironmentVariable("AI_AGENT");
    b.step("test-integration", "Run the built zanity end to end, on the golden fixtures and on its own source").dependOn(&integration.step);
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

fn module(b: *std.Build, root: []const u8, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode) *std.Build.Module {
    if (std.mem.eql(u8, root, "src/query_analysis_gen.zig")) std.debug.panic("{s} is query_analysis_gen, which cannot import the analysis it writes; build it with baseModule()", .{root});
    const mod = baseModule(b, root, target, optimize);
    mod.addOptions("profile_options", profileOptions(b, .{}));
    mod.addAnonymousImport("query_analysis", .{ .root_source_file = queryAnalysis(b) });
    if (mod.import_table.get("query_analysis") == null) std.debug.panic("{s} has no query_analysis import to compile its queries with", .{root});
    return mod;
}

fn addBench(b: *std.Build, build_info: *std.Build.Step.Options) void {
    // `zig build bench` always measures optimised builds: a Debug zanity fills its buffers and
    // keeps every safety check, so its timings say nothing about a release.
    if (b.top_level_steps.contains("bench")) std.debug.panic("the build registered bench twice", .{});
    const version_options = build_info.contents.items;
    if (version_options.len == 0) std.debug.panic("Bench needs version build options", .{});
    const bench = b.addRunArtifact(b.addExecutable(.{ .name = "bench", .root_module = module(b, "src/bench.zig", b.graph.host, .ReleaseFast) }));
    const profile_rules = b.option(bool, "profile-rules", "Report direct rule CPU and paired cold marginal costs instead of the normal benchmark") orelse false;
    const fast = b.addExecutable(.{ .name = "zanity", .root_module = module(b, "src/main.zig", b.graph.host, .ReleaseFast) });
    fast.root_module.addOptions("build_info", build_info);
    if (profile_rules) fast.root_module.addOptions("profile_options", profileOptions(b, .{ .offline = true }));
    bench.addArtifactArg(fast);
    bench.addArg(b.graph.zig_exe);
    if (profile_rules) {
        const debug_profile = b.addExecutable(.{ .name = "zanity-bench-debug", .root_module = module(b, "src/main.zig", b.graph.host, .Debug) });
        debug_profile.root_module.addOptions("build_info", build_info);
        debug_profile.root_module.addOptions("profile_options", profileOptions(b, .{ .instrument = true, .offline = true }));
        bench.addPrefixedArtifactArg("--profile-debug=", debug_profile);
    }
    if (b.option([]const u8, "corpus", "The directory zig build bench checks; Zig's standard library by default")) |corpus| bench.addArg(b.fmt("--corpus={s}", .{corpus}));
    if (b.option([]const u8, "compare", "A branch, tag or commit zig build bench builds and measures beside this one")) |ref| bench.addArg(b.fmt("--compare={s}", .{ref}));
    if (b.option([]const u8, "rules", "The rules zig build bench's zanity check runs, as --rules takes them; all by default")) |list| bench.addArg(b.fmt("--rules={s}", .{list}));
    if (b.option([]const u8, "language", "Benchmark only the named language (for example zig or python)")) |lang| bench.addArg(b.fmt("--language={s}", .{lang}));
    if (b.option([]const u8, "junit", "An existing JUnit XML report for -Dprofile-rules; relative to the checkout")) |path| bench.addArg(b.fmt("--junit={s}", .{path}));
    if (b.option([]const u8, "profile-service", "Profile inference or semantic requests against an explicitly supplied loopback fixture")) |service| bench.addArg(b.fmt("--profile-service={s}", .{service}));
    if (b.option([]const u8, "profile-endpoint", "A numeric http://127.0.0.1:PORT fixture endpoint for the service profile")) |url| bench.addArg(b.fmt("--profile-endpoint={s}", .{url}));
    bench.has_side_effects = true;
    b.step("bench", "Time zanity check and its peak memory, cold and warm, against the fastest this machine could parse the corpus").dependOn(&bench.step);
}

const ProfileOptions = struct { instrument: bool = false, offline: bool = false };

fn profileOptions(b: *std.Build, profile: ProfileOptions) *std.Build.Step.Options {
    const profiling = b.addOptions();
    const contents = &profiling.contents;
    if (contents.items.len != 0) std.debug.panic("fresh Bench profile options already have {d} bytes", .{contents.items.len});
    profiling.addOption(bool, "enabled", profile.instrument);
    profiling.addOption(bool, "offline", profile.offline);
    if (contents.items.len == 0) std.debug.panic("writing Bench profile enabled={any} produced an empty option module", .{profile.instrument});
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
