//! Canonical repository-relative paths for the orphan-artifact check. The write site supplies
//! its working directory explicitly; document links are relative to the document's directory.
const std = @import("std");
const assert = @import("assert.zig");

/// Resolve a literal target against a known repository-relative directory. Paths that leave
/// the repository, and path syntax whose meaning depends on the platform, are not candidates.
pub fn resolveArtifactPath(buffer: []u8, base: []const u8, target: []const u8) ?[]const u8 {
    if (buffer.len == 0) assert.panic("resolving an artifact path with no output space; reserve a path-sized buffer", .{});
    if (target.len == 0) return null;
    var used: usize = 0;
    for ([_][]const u8{ base, target }) |path| {
        if (std.mem.startsWith(u8, path, "/") or std.mem.indexOfAny(u8, path, "\\:\x00%") != null) return null;
        var parts = std.mem.tokenizeScalar(u8, path, '/');
        while (parts.next()) |part| {
            if (std.mem.eql(u8, part, ".")) continue;
            if (std.mem.eql(u8, part, "..")) {
                if (used == 0) return null;
                used = std.mem.lastIndexOfScalar(u8, buffer[0..used], '/') orelse 0;
                continue;
            }
            const separator: usize = @intFromBool(used > 0);
            if (part.len + separator > buffer.len - used) return null;
            if (separator != 0) buffer[used] = '/';
            used += separator;
            @memcpy(buffer[used..][0..part.len], part);
            used += part.len;
        }
    }
    if (used > buffer.len) assert.panic("artifact path used {d} bytes of a {d}-byte buffer", .{ used, buffer.len });
    return if (used == 0) null else buffer[0..used];
}

/// Resolve a Markdown/HTML reference relative to the file containing it, ignoring URI fragments
/// and query strings. A fragment that names only a point in the same document is not an artifact.
pub fn documentTarget(buffer: []u8, document: []const u8, destination: []const u8) ?[]const u8 {
    if (document.len == 0) assert.panic("resolving an artifact link without its document; use the document's repository path", .{});
    if (std.mem.endsWith(u8, document, "/")) assert.panic("'{s}' names a directory; resolve an artifact link from a document", .{document});
    if (std.mem.startsWith(u8, document, "/") or std.mem.indexOfAny(u8, document, "\\:\x00%") != null) return null;
    const end = std.mem.indexOfAny(u8, destination, "?#") orelse destination.len;
    var decoded: [std.fs.max_path_bytes]u8 = undefined;
    if (end > decoded.len) return null;
    const target = std.Uri.percentDecodeBackwards(&decoded, destination[0..end]);
    if (std.mem.startsWith(u8, target, "//")) return null;
    if (std.mem.startsWith(u8, target, "/")) return resolveArtifactPath(buffer, "", target[1..]);
    const directory = if (std.mem.lastIndexOfScalar(u8, document, '/')) |slash| document[0..slash] else "";
    return resolveArtifactPath(buffer, directory, target);
}

test "an artifact reference resolves by directory, not basename" {
    var left: [128]u8 = undefined;
    var right: [128]u8 = undefined;
    const written = resolveArtifactPath(&left, "part1", "images/./diagram.svg").?;
    try std.testing.expectEqualStrings("part1/images/diagram.svg", written);
    try std.testing.expectEqualStrings("part2/images/diagram.svg", documentTarget(&right, "part2/slides.md", "./images/diagram.svg").?);
    try std.testing.expectEqualStrings(written, documentTarget(&right, "part2/slides.md", "../part1/images/diagram.svg#panel").?);
    try std.testing.expectEqualStrings(written, documentTarget(&right, "part2/slides.md", "/part1/images/%64iagram.svg").?);
}

test "artifact paths reject external and escaping links" {
    var buffer: [32]u8 = undefined;
    try std.testing.expectEqual(null, documentTarget(&buffer, "part2/slides.md", "../../diagram.svg"));
    try std.testing.expectEqual(null, documentTarget(&buffer, "part2/slides.md", "https://example.org/diagram.svg"));
    try std.testing.expectEqual(null, documentTarget(&buffer, "part2/slides.md", "#overview"));
    try std.testing.expectEqual(null, resolveArtifactPath(&buffer, "", "/diagram.svg"));
    try std.testing.expectEqual(null, documentTarget(&buffer, "/slides.md", "diagram.svg"));
    try std.testing.expectEqual(null, documentTarget(&buffer, "slides.md", "%2e%2e/diagram.svg"));
    try std.testing.expectEqual(null, documentTarget(&buffer, "slides.md", "//example.org/diagram.svg"));
}

/// True when the document contains a recognized inline local link to this exact written path.
/// This only recognizes unescaped inline and reference-definition Markdown destinations and quoted HTML src/href attributes.
pub fn documentReferences(buffer: []u8, document: []const u8, text: []const u8, written: []const u8) bool {
    if (written.len == 0) assert.panic("looking for references to an empty artifact path; resolve the write target first", .{});
    if (buffer.len == 0) assert.panic("looking for artifact references with no path buffer", .{});
    for (0..text.len) |start| {
        const next = text[start..];
        const destination = inlineDestination(next) orelse continue;
        const canonical = documentTarget(buffer, document, destination) orelse continue;
        if (std.mem.eql(u8, canonical, written)) return true;
    }
    return false;
}

/// The destination of an inline link starting at this byte, without URL or title delimiters.
fn inlineDestination(text: []const u8) ?[]const u8 {
    if (text.len == 0) assert.panic("looking for a link at the end of a document; only test its actual bytes", .{});
    const markdown = std.mem.startsWith(u8, text, "](") or std.mem.startsWith(u8, text, "]:");
    const destination = if (markdown)
        std.mem.trimStart(u8, text[2..], " \t")
    else blk: {
        const attribute: usize = if (std.ascii.startsWithIgnoreCase(text, " src")) 4 else if (std.ascii.startsWithIgnoreCase(text, " href")) 5 else return null;
        const assignment = std.mem.trimStart(u8, text[attribute..], " \t\r\n");
        if (!std.mem.startsWith(u8, assignment, "=")) return null;
        break :blk std.mem.trimStart(u8, assignment[1..], " \t\r\n");
    };
    if (destination.len == 0) return null;
    const limit = switch (destination[0]) {
        '<' => ">\r\n",
        '"', '\'' => destination[0..1],
        else => if (markdown) ") \t\r\n" else return null,
    };
    const value = if (std.mem.indexOfScalar(u8, "<\"'", destination[0]) != null) destination[1..] else destination;
    const end = std.mem.indexOfAny(u8, value, limit) orelse return null;
    if (end > value.len) assert.panic("an artifact reference ends at {d} of {d} bytes", .{ end, value.len });
    return value[0..end];
}

test "references in a different directory consume the correct project artifacts" {
    const io = std.testing.io;
    var project = std.testing.tmpDir(.{});
    defer project.cleanup();
    try project.dir.createDirPath(io, "part1/images");
    try project.dir.createDirPath(io, "part2/images");
    for ([_][]const u8{ "part1/images/vertical-slice.svg", "part1/images/linked.svg", "part2/images/vertical-slice.svg" }) |path| {
        try project.dir.writeFile(io, .{ .sub_path = path, .data = "<svg/>" });
    }
    const document = "part2/deck.md";
    try project.dir.writeFile(io, .{
        .sub_path = document,
        .data = "![vertical slice](images/vertical-slice.svg)\n<img SRC = '../part1/images/linked.svg#detail'>\n",
    });
    var contents: [128]u8 = undefined;
    const deck = try project.dir.readFile(io, document, &contents);
    var path: [128]u8 = undefined;
    try std.testing.expect(documentReferences(&path, document, deck, "part2/images/vertical-slice.svg"));
    try std.testing.expect(!documentReferences(&path, document, deck, "part1/images/vertical-slice.svg"));
    try std.testing.expect(documentReferences(&path, document, deck, "part1/images/linked.svg"));
    try std.testing.expect(documentReferences(&path, document, "[diagram]: ../part1/images/linked.svg\n", "part1/images/linked.svg"));
}
