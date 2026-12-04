//! Tests of the release gate on workflows written out in full: a release job with no tests before
//! it, with the tests in a job it needs, after always(), and after a successful workflow run.
const std = @import("std");
const assert = @import("assert.zig");
const memory = @import("memory.zig");
const Finding = @import("facts.zig").Finding;
const release = @import("release.zig");
const checkWorkflow = release.checkWorkflow;

/// The most findings one test workflow is checked for.
pub const max_test_findings = 8;

/// The findings checkWorkflow makes of `source` as .github/workflows/release.yml, kept in
/// `arena`. Both release test files check a workflow this one way, and differ only in what they
/// expect of the findings.
pub fn releaseFindingsOf(arena: std.mem.Allocator, source: []const u8) ![]const Finding {
    if (source.len == 0) assert.panic("checking an empty workflow; give the test a workflow to check", .{});
    var findings = try memory.Bounded(Finding).initBounded(arena, max_test_findings, "test findings");
    var text = try memory.Text.initText(arena, 1 << 16);
    _ = try checkWorkflow(.{ .findings = &findings, .text = &text }, ".github/workflows/release.yml", source, &.{});
    if (findings.len > max_test_findings) assert.panic("{d} findings kept in room for {d}; memory.Bounded must refuse the rest", .{ findings.len, max_test_findings });
    return findings.items();
}

/// Checks `source` and expects one finding per entry of `expected`, each message naming that
/// entry. release_fix_test.zig checks the edits the findings make instead.
fn expectFindingMessages(source: []const u8, expected: []const []const u8) !void {
    if (expected.len > max_test_findings) assert.panic("expecting {d} findings, past the {d} the test collects; raise max_test_findings", .{ expected.len, max_test_findings });
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const findings = try releaseFindingsOf(arena_state.allocator(), source);
    try std.testing.expectEqual(expected.len, findings.len);
    for (findings, expected) |finding, job| try std.testing.expect(std.mem.indexOf(u8, finding.message, job) != null);
}

test "a release job that needs no job running the tests is reported" {
    try expectFindingMessages(
        \\on: push
        \\jobs:
        \\  publish:
        \\    runs-on: ubuntu-latest
        \\    steps:
        \\      - run: npm publish
    , &.{"Job 'publish'"});
}

test "a workflow that only runs when called is judged through its callers, not on its own" {
    try expectFindingMessages(
        \\on:
        \\  workflow_call:
        \\    inputs:
        \\      version:
        \\        type: string
        \\jobs:
        \\  publish:
        \\    steps:
        \\      - run: npm publish
    , &.{});
}

test "a called workflow that another event also starts is still judged on its own" {
    try expectFindingMessages(
        \\on: [workflow_call, workflow_dispatch]
        \\jobs:
        \\  publish:
        \\    steps:
        \\      - run: npm publish
    , &.{"Job 'publish'"});
}

test "an image build releases only when its with: pushes the image" {
    try expectFindingMessages(
        \\jobs:
        \\  image:
        \\    steps:
        \\      - name: Build
        \\        uses: docker/build-push-action@v6
        \\        with:
        \\          tags:
        \\            - ghcr.io/example/app:latest
        \\          push: ${{ github.ref_type == 'tag' }}
        \\  build-only:
        \\    steps:
        \\      - uses: docker/build-push-action@v6
        \\        with:
        \\          push: false
        \\  later-step:
        \\    steps:
        \\      - uses: docker/build-push-action@v6
        \\      - uses: actions/upload-artifact@v4
        \\        with:
        \\          push: true
    , &.{"Job 'image'"});
}

test "monorepo and registry publish commands are releases" {
    try expectFindingMessages(
        \\jobs:
        \\  lerna:
        \\    steps:
        \\      - run: npx lerna publish from-git
        \\  workspace:
        \\    steps:
        \\      - run: pnpm -r publish --access public
        \\  hex:
        \\    steps:
        \\      - run: mix hex.publish --yes
    , &.{ "Job 'lerna'", "Job 'workspace'", "Job 'hex'" });
}

test "deploy commands and production environments are deploys, unless the job checks first" {
    try expectFindingMessages(
        \\jobs:
        \\  cluster:
        \\    steps:
        \\      - run: kubectl apply -f k8s/
        \\  infra:
        \\    environment:
        \\      name: prod
        \\      url: https://example.com
        \\    steps:
        \\      - run: ./deploy.sh
        \\  staging:
        \\    environment: staging
        \\    steps:
        \\      - run: ./deploy.sh
        \\  tested:
        \\    environment: production
        \\    steps:
        \\      - run: uv run pytest
        \\      - run: ./deploy.sh
    , &.{ "Job 'cluster' deploys with 'kubectl apply -f k8s/'", "Job 'infra' deploys to the 'prod' environment" });
}

test "a shell equality comparison before publishing is not a release check" {
    try expectFindingMessages(
        \\jobs:
        \\  publish:
        \\    steps:
        \\      - run: |
        \\          if [ "$GITHUB_EVENT_NAME" = workflow_run ]; then
        \\            echo "preparing release"
        \\          fi
        \\      - run: npm publish
    , &.{"Job 'publish'"});
}

test "a release job that needs the tests, directly or through another job, is not reported" {
    try expectFindingMessages(
        \\jobs:
        \\  test:
        \\    steps:
        \\      - run: zig build test
        \\  build:
        \\    needs: test
        \\    steps:
        \\      - run: zig build release
        \\  publish:
        \\    needs: [build]
        \\    steps:
        \\      - uses: softprops/action-gh-release@v2
    , &.{});
}

test "always() on a release job lets it run after the tests fail unless it requires their success" {
    try expectFindingMessages(
        \\jobs:
        \\  test:
        \\    uses: ./.github/workflows/ci.yml
        \\  publish:
        \\    needs:
        \\      - test
        \\    if: always()
        \\    steps:
        \\      - run: |
        \\          echo "check nothing"
        \\          cargo publish
        \\  publish-checked:
        \\    needs: test
        \\    if: >-
        \\      always() &&
        \\      needs.test.result == 'success'
        \\    steps:
        \\      - run: cargo publish
    , &.{"Job 'publish'"});
}

test "a release after a successful workflow run, or after the tests in the same job, is not reported" {
    try expectFindingMessages(
        \\on:
        \\  workflow_run:
        \\    workflows: [CI]
        \\jobs:
        \\  publish:
        \\    if: github.event.workflow_run.conclusion == 'success'
        \\    steps:
        \\      - run: gh release create v1
        \\  inline:
        \\    steps:
        \\      - run: pytest
        \\      - run: uv publish
        \\  untested:
        \\    if: github.event.workflow_run.conclusion != 'cancelled'
        \\    steps:
        \\      - uses: pypa/gh-action-pypi-publish@release/v1
    , &.{"Job 'untested'"});
}
