//! The rows a check publishes, one per finding, and what comparing them with a baseline found.

/// Hex characters in a finding's SHA-256 identity.
pub const id_hex_length = 64;

/// One finding as `--json` and `--plain` publish it. Lines and columns count from 1. When zanity
/// can fix it, the edit replaces bytes `edit_start` to `edit_end` of the file with `edit_text`.
pub const PublishedFinding = struct {
    path: []const u8,
    line: u32,
    column: u32,
    severity: []const u8,
    rule: []const u8,
    message: []const u8,
    fix: []const u8,
    matching_total: ?usize = null,
    next_offset: ?usize = null,
    edit_start: ?u32 = null,
    edit_end: ?u32 = null,
    edit_text: ?[]const u8 = null,
    id: []const u8 = "",
    classification: []const u8 = "unclassified",
};

/// What comparing a check's rows with a baseline found: how many are new, still there or gone,
/// and where the next page of matching rows starts.
pub const Review = struct {
    new: usize = 0,
    existing: usize = 0,
    resolved: usize = 0,
    matching: usize = 0,
    next: ?usize = null,
    new_counts: @import("report.zig").Counts = .{ .files = 0 },
};

/// What `zanity init` wrote, as `--json` and `--plain` publish it.
pub const InitRow = struct {
    path: []const u8,
    rules: usize,
    excluded: usize,
    /// Whether it wrote only the settings, with --minimal.
    minimal: bool,
};

/// What `zanity upgrade` did or, with --dry-run, would do, as `--json` and `--plain` publish it.
pub const UpgradeRow = struct {
    path: []const u8,
    from: []const u8,
    to: []const u8,
    /// `upgraded`, `current` when there is nothing newer, or `available` for a --dry-run.
    status: []const u8,
};

/// A label `zanity mark` recorded, as `--json` and `--plain` publish it.
pub const LabelRow = struct { path: []const u8, line: u32, rule: []const u8, unit: []const u8, probability: f64, real: bool };

/// An unlabelled answer to label, as `--json` and `--plain` publish it.
pub const ReviewRow = struct { path: []const u8, line: u32, rule: []const u8, unit: []const u8, probability: f64 };

/// One question's answers, or with --thresholds its precision and recall at one threshold.
pub const StatsRow = struct {
    rule: []const u8,
    answers: u32,
    fired: u32,
    /// Answers between unsure_low and unsure_high, where the model is unsure; a well-posed question has few.
    unsure: u32,
    confirmed: u32,
    not_a_problem: u32,
    /// With --thresholds: the threshold, and how precise and complete the question is there
    /// against the labels; 0 otherwise.
    threshold: f64 = 0,
    precision: f64 = 0,
    recall: f64 = 0,
};

pub const max_calibration_rows = 4096;
/// Keep command output alive in the workspace until the CLI has written it.
pub const CalibrationRows = struct {
    label: [1]LabelRow = undefined,
    review: [max_calibration_rows]ReviewRow = undefined,
    stats: [max_calibration_rows]StatsRow = undefined,
};
