const std = @import("std");
const assert = std.debug.assert;
const Io = std.Io;
const Allocator = std.mem.Allocator;

/// positive delta time represented in seconds using a non-exhaustive enum.
pub const TimeDelta = enum(u64) {
    _,

    pub fn milliseconds(td: TimeDelta) u128 {
        return @as(u128, @intCast(@intFromEnum(td))) * 1000;
    }
};

/// TimeStamp repreesented in seconds using a non-exhaustive enum.
pub const TimeStamp = enum(u64) {
    end = std.math.maxInt(u64),
    _,

    /// Initialize from the hour, minute and second components.
    pub fn init(stamp: struct {
        hour: u8,
        minute: u8,
        second: u8,
    }) TimeStamp {
        const hour_u64: u64 = @intCast(stamp.hour);
        const minute_u64: u64 = @intCast(stamp.minute);
        const second_u64: u64 = @intCast(stamp.second);
        return @enumFromInt(hour_u64 * 60 * 60 + minute_u64 * 60 + second_u64);
    }

    /// Get the delta between two timestamps.
    /// Asserts that the delta is gte 0.
    pub fn delta(a: TimeStamp, b: TimeStamp) TimeDelta {
        // assert(a != .end and b != .end);
        const a_u64 = @intFromEnum(a);
        const b_u64 = @intFromEnum(b);
        assert(a_u64 >= b_u64);
        return @enumFromInt(a_u64 - b_u64);
    }

    pub fn order(a: TimeStamp, b: TimeStamp) std.math.Order {
        return std.math.order(@intFromEnum(a), @intFromEnum(b));
    }

    pub fn format_ass(ts: TimeStamp, w: *std.Io.Writer) error{WriteFailed}!void {
        // assert(ts != .end);
        if (ts == .end) {
            try w.print("9:99:99.000", .{});
            return;
        }
        try w.print("{d:01}:{d:02}:{d:02}.00", .{ ts.hour(), ts.minute(), ts.second() });
    }

    pub fn format(ts: TimeStamp, w: *std.Io.Writer) error{WriteFailed}!void {
        // assert(ts != .end);
        if (ts == .end) {
            try w.print("99:99:99,000", .{});
            return;
        }
        try w.print("{d:02}:{d:02}:{d:02},000", .{ ts.hour(), ts.minute(), ts.second() });
    }

    /// Get the total milliseconds
    pub fn milliseconds(ts: TimeStamp) u128 {
        assert(ts != .end);
        return @intFromEnum(ts) * 1000;
    }

    /// Get the hour component of the timestamp
    pub fn hour(ts: TimeStamp) u8 {
        assert(ts != .end);
        return @intCast(@intFromEnum(ts) / (60 * 60));
    }

    /// Get the minute component of the timestamp
    pub fn minute(ts: TimeStamp) u8 {
        assert(ts != .end);
        return @intCast((@intFromEnum(ts) / 60) % 60);
    }

    /// Get the second component of the timestamp
    pub fn second(ts: TimeStamp) u8 {
        assert(ts != .end);
        return @intCast(@intFromEnum(ts) % 60);
    }
};

pub const Message = struct {
    ts: TimeStamp,
    usr: []const u8,
    txt: []const u8,
};

pub const ParseError = Allocator.Error || error{ParseError};

pub fn allocParse(gpa: Allocator, str: [:0]const u8) ParseError![]Message {
    var message_list: std.ArrayList(Message) = .empty;
    errdefer message_list.deinit(gpa);

    var i: usize = 0;
    while (true) {
        if (i == str.len) break;

        if (str[i] != '[') return error.ParseError;
        i += 1;

        const hour_start = i;
        while (std.ascii.isDigit(str[i])) {
            i += 1;
        }
        const hour = std.fmt.parseInt(u8, str[hour_start..i], 10) catch return error.ParseError;

        if (str[i] != ':') return error.ParseError;
        i += 1;

        const minute_start = i;
        while (std.ascii.isDigit(str[i])) {
            i += 1;
        }
        const minute = std.fmt.parseInt(u8, str[minute_start..i], 10) catch return error.ParseError;

        if (str[i] != ':') return error.ParseError;
        i += 1;

        const second_start = i;
        while (std.ascii.isDigit(str[i])) {
            i += 1;
        }
        const second = std.fmt.parseInt(u8, str[second_start..i], 10) catch return error.ParseError;

        if (str[i] != ']') return error.ParseError;
        i += 1;

        if (str[i] != ' ') return error.ParseError;
        i += 1;

        const user_start = i;
        loop: switch (str[i]) {
            // Technically twitch usernames cannot start with an underscore.
            // But this isn't worth checking for.
            '_', '0'...'9', 'a'...'z', 'A'...'Z' => {
                i += 1;
                continue :loop str[i];
            },
            ':' => {},
            else => {
                return error.ParseError;
            },
        }
        const user = str[user_start..i];

        // Skip ':'
        i += 1;

        if (str[i] != ' ') return error.ParseError;
        i += 1;

        const text_start = i;
        loop: switch (str[i]) {
            '\n' => {},
            0 => {
                if (i < str.len) return error.ParseError;
            },
            else => {
                i += 1;
                continue :loop str[i];
            },
        }
        const text = str[text_start..i];

        // Skip '\n'
        i += 1;

        try message_list.append(gpa, .{
            .ts = .init(.{
                .hour = hour,
                .minute = minute,
                .second = second,
            }),
            .txt = text,
            .usr = user,
        });
    }

    return message_list.toOwnedSlice(gpa);
}

pub const Colour = struct {
    r: u8,
    b: u8,
    g: u8,

    pub const WHITE: Colour = .{ .r = 0xFF, .g = 0xFF, .b = 0xFF };
    pub const RED: Colour = .{ .r = 0xFF, .g = 0x00, .b = 0x00 };
    pub const GREEN: Colour = .{ .r = 0x00, .g = 0xFF, .b = 0x00 };
    pub const BLUE: Colour = .{ .r = 0x00, .g = 0x00, .b = 0xFF };

    /// intended usage: ("{f}", .{std.fmt.alt(Colour{}, .fmtRGB)})
    pub fn fmtRGB(c: Colour, w: *std.Io.Writer) error{WriteFailed}!void {
        try w.print("{x:02}{x:02}{x:02}", .{ c.r, c.g, c.b });
    }

    /// intended usage: ("{f}", .{std.fmt.alt(Colour{}, .fmtRGB)})
    pub fn fmtBGR(c: Colour, w: *std.Io.Writer) error{WriteFailed}!void {
        try w.print("{x:02}{x:02}{x:02}", .{ c.b, c.g, c.r });
    }
};

pub const StyleSpan = struct {
    start: usize,
    len: usize,
    style: usize,

    pub fn slice(span: StyleSpan, bytes: []const u8) []const u8 {
        return bytes[span.start .. span.start + span.len];
    }

    pub fn end(span: StyleSpan) usize {
        return span.start + span.len;
    }
};

pub const Line = struct {
    bytes: []const u8,
    styles: []const StyleSpan,

    pub fn deinit(line: *Line, gpa: Allocator) void {
        gpa.free(line.bytes);
        gpa.free(line.styles);
        line.* = undefined;
    }

    pub fn stylesOverRange(line: Line, start: usize, end: usize) []const StyleSpan {
        assert(start < end and end <= line.bytes.len);

        var i: usize = 0;
        while (i < line.styles.len and line.styles[i].end() < start) : (i += 1) {}

        var j: usize = i;
        while (j < line.styles.len and line.styles[j].start < end) : (j += 1) {}

        return line.styles[i..j];
    }

    pub fn split(
        line: Line,
        gpa: Allocator,
        max_len: usize,
    ) Allocator.Error![]Line {
        assert(max_len > 0);

        var lines: std.ArrayList(Line) = .empty;
        errdefer for (lines.items) |*l| l.deinit(gpa);
        errdefer lines.deinit(gpa);

        var current_index: usize = 0;

        while (current_index + max_len < line.bytes.len) {
            const start_index = current_index;
            current_index = start_index + max_len;
            while (current_index > start_index) {
                if (line.bytes[current_index] == ' ') break;
                current_index -= 1;
            } else current_index = start_index + max_len;

            const bytes = try gpa.dupe(u8, line.bytes[start_index..current_index]);
            errdefer gpa.free(bytes);

            var style_list: std.ArrayList(StyleSpan) = .empty;
            errdefer style_list.deinit(gpa);

            for (line.stylesOverRange(start_index, current_index)) |span| {
                const adjusted_start = @max(start_index, span.start);
                const adjusted_end = @min(current_index, span.end());

                try style_list.append(gpa, .{
                    .start = adjusted_start - start_index,
                    .len = adjusted_end - adjusted_start,
                    .style = span.style,
                });
            }

            try lines.append(gpa, .{
                .bytes = bytes,
                .styles = try style_list.toOwnedSlice(gpa),
            });
        }

        if (current_index <= line.bytes.len) {
            const start_index = current_index;
            current_index = line.bytes.len;

            const bytes = try gpa.dupe(u8, line.bytes[start_index..current_index]);
            errdefer gpa.free(bytes);

            var style_list: std.ArrayList(StyleSpan) = .empty;
            errdefer style_list.deinit(gpa);

            for (line.stylesOverRange(start_index, current_index)) |span| {
                const adjusted_start = @max(start_index, span.start);
                const adjusted_end = @min(current_index, span.end());

                try style_list.append(gpa, .{
                    .start = adjusted_start - start_index,
                    .len = adjusted_end - adjusted_start,
                    .style = span.style,
                });
            }

            try lines.append(gpa, .{
                .bytes = bytes,
                .styles = try style_list.toOwnedSlice(gpa),
            });
        }

        return lines.toOwnedSlice(gpa);
    }
};

pub const ChatWindow = struct {
    gpa: Allocator,

    text: std.ArrayList(Line),
    width: usize,
    height: usize,
    random: std.Random.DefaultPrng,

    /// Styles that should be used.
    /// Index 0 is reserved for text colour.
    /// Other indices are to be randomly selected as user name colours.
    styles: []const Colour = DEFAULT_STYLES,

    pub const DEFAULT_STYLES: []const Colour = &.{
        .WHITE,
        .{ .r = 0x00, .g = 0x00, .b = 0xFF },
        .{ .r = 0x8A, .g = 0x2B, .b = 0xE2 },
        .{ .r = 0xFF, .g = 0x00, .b = 0x00 },
        .{ .r = 0xFF, .g = 0x69, .b = 0xB4 },
        .{ .r = 0x1E, .g = 0x90, .b = 0xFF },
        .{ .r = 0x00, .g = 0x80, .b = 0x00 },
        .{ .r = 0x00, .g = 0xFF, .b = 0x7F },
        .{ .r = 0x22, .g = 0x22, .b = 0x22 },
        .{ .r = 0xDA, .g = 0xA5, .b = 0x20 },
        .{ .r = 0xFF, .g = 0x45, .b = 0x00 },
        .{ .r = 0x2E, .g = 0x8B, .b = 0x57 },
        .{ .r = 0x5F, .g = 0x9E, .b = 0xA0 },
        .{ .r = 0xD2, .g = 0x69, .b = 0x1E },
    };

    pub fn deinit(cw: *ChatWindow) void {
        for (cw.text.items) |*line| line.deinit(cw.gpa);
        cw.text.deinit(cw.gpa);
        cw.* = undefined;
    }

    pub fn fmtYTT(cw: ChatWindow, w: *std.Io.Writer) error{WriteFailed}!void {
        for (cw.text.items) |line| {
            for (line.styles) |span| {
                try w.print("<s p=\"{d}\">{s}</s>", .{
                    span.style,
                    span.slice(line.bytes),
                });
            }
        }
    }

    pub fn fmtASS(cw: ChatWindow, w: *std.Io.Writer) error{WriteFailed}!void {
        for (cw.text.items) |line| {
            for (line.styles) |span| {
                try w.print("{{\\c&HB{f}&}}{s}", .{
                    std.fmt.alt(cw.styles[span.style], .fmtBGR),
                    span.slice(line.bytes),
                });
            }
            try w.print("\\N", .{});
        }
    }

    pub fn addMessage(cw: *ChatWindow, msg: Message) !void {
        const style_index = (cw.random.next() % cw.styles[1..].len) + 1;

        const text = try std.mem.concat(cw.gpa, u8, &.{ msg.usr, ": ", msg.txt });
        defer cw.gpa.free(text);

        const spans: []const StyleSpan = &.{
            .{ .start = 0, .len = msg.usr.len + 2, .style = style_index },
            .{ .start = msg.usr.len + 2, .len = msg.txt.len, .style = 0 },
        };

        const line: Line = .{
            .bytes = text,
            .styles = spans,
        };

        const lines = try line.split(cw.gpa, cw.width);
        errdefer for (lines) |*l| l.deinit(cw.gpa);
        defer cw.gpa.free(lines);

        try cw.text.appendSlice(cw.gpa, lines);

        while (cw.text.items.len > cw.height) {
            cw.text.items[0].deinit(cw.gpa);
            _ = cw.text.orderedRemove(0);
        }
    }
};

pub const RenderArgs = struct {
    simultaneous: usize,
    width: usize,
};

pub fn renderYTT(
    gpa: Allocator,
    w: *std.Io.Writer,
    messages: []const Message,
    args: RenderArgs,
) !void {
    try w.writeAll(
        \\<?xml version="1.0" encoding="utf-8" ?>
        \\<timedtext format="3">
        \\
    );

    var window: ChatWindow = .{
        .gpa = gpa,
        .text = .empty,
        .width = args.width,
        .height = args.simultaneous,
        .random = .init(@bitCast(std.time.timestamp())),
    };
    defer window.deinit();

    try w.writeAll("<head>\n");
    for (window.styles, 0..) |s, i| {
        try w.print("\t<pen id=\"{d}\" fc=#{f} fo=\"254\">", .{
            i, std.fmt.alt(s, .fmtRGB),
        });
    }
    try w.writeAll("</head>\n");

    try w.writeAll("<body>\n");
    var position_id: usize = 0;
    var it: ChunkIterator = .{ .src = messages };
    var maybe_current = it.next();
    while (maybe_current) |current| {
        const maybe_next = it.next();
        defer maybe_current = maybe_next;

        for (current) |m| try window.addMessage(m);

        const start = current[0].ts;
        const end = if (maybe_next) |next| next[0].ts else TimeStamp.end;

        position_id += 1;

        try w.print("\t<p t=\"{d}\" d=\"{d}\" wp=\"{d}\">{f}</p>\n", .{
            start.milliseconds(),
            end.delta(start).milliseconds(),
            position_id,
            std.fmt.alt(window, .fmtYTT),
        });
    }
    try w.writeAll("</body>\n");
}

pub fn renderASS(
    gpa: Allocator,
    w: *std.Io.Writer,
    messages: []const Message,
    args: RenderArgs,
) !void {
    try w.writeAll(
        \\[Script Info]
        \\Title: Sample Styled Subtitle
        \\Original Script: Author Name
        \\ScriptType: v4.00
        \\Collisions: Normal
        \\PlayDepth: 0
        \\
        \\[V4+ Styles]
        \\Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, TertiaryColour, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, AlphaLevel, Encoding
        \\Style: Chat, Arial, 10, &H00FFFFFF, &H00000000, &H00000000, 1, 1.0, 0.0, 2, 10, 10, 10, 0, 1
        \\
        \\[Events]
        \\
    );

    var window: ChatWindow = .{
        .gpa = gpa,
        .text = .empty,
        .width = args.width,
        .height = args.simultaneous,
        .random = .init(@bitCast(std.time.timestamp())),
    };
    defer window.deinit();

    var it: ChunkIterator = .{ .src = messages };
    var maybe_current = it.next();
    while (maybe_current) |current| {
        const maybe_next = it.next();
        defer maybe_current = maybe_next;

        for (current) |m| try window.addMessage(m);

        const start = current[0].ts;
        const end = if (maybe_next) |next| next[0].ts else TimeStamp.end;

        try w.print("Dialogue: Marked=0,{f},{f},Chat,,0,0,0,,{{\\an7}}{f}\n", .{
            std.fmt.alt(start, .format_ass),
            std.fmt.alt(end, .format_ass),
            std.fmt.alt(window, .fmtASS),
        });
    }
}

const MsgAlt = struct {
    messages: []const Message,
    pub fn format(ma: MsgAlt, w: *std.Io.Writer) error{WriteFailed}!void {
        for (ma.messages) |msg| {
            try w.print("{s}: {s}\n", .{ msg.usr, msg.txt });
        }
    }
};

pub fn renderSRT(
    _: Allocator,
    w: *std.Io.Writer,
    messages: []const Message,
    args: RenderArgs,
) !void {
    var it: ChunkIterator = .{ .src = messages };
    var chunk_number: usize = 0;

    var maybe_current = it.next();
    while (maybe_current) |current| {
        const maybe_next = it.next();
        defer maybe_current = maybe_next;

        const start = current[0].ts;
        const end = if (maybe_next) |next| next[0].ts else TimeStamp.end;

        chunk_number += 1;
        try w.print("{d}\n{f} --> {f}\n{f}\n", .{
            chunk_number,
            start,
            end,
            MsgAlt{ .messages = current[0..@min(current.len, args.simultaneous)] },
        });
    }
}

// Iterates over chunks
// A chunk is just a set of messages which have the same TimeStamp
pub const ChunkIterator = struct {
    /// Messages. Sorted by timestamp
    src: []const Message,
    /// first index of next chunk being considered.
    src_i: usize = 0,

    /// Gets the next chunk.
    /// Asserts that the chunk is in sorted order.
    /// A chunk is guaranteed to have non-zero length.
    pub fn next(it: *ChunkIterator) ?[]const Message {
        if (it.src_i >= it.src.len) return null;

        const start = it.src_i;
        const chunk_ts = it.src[start].ts;

        var end: usize = start + 1;

        for (it.src[start + 1 ..], start + 1..) |m, src_j| {
            assert(TimeStamp.order(chunk_ts, m.ts) != .gt);
            if (@intFromEnum(m.ts.delta(chunk_ts)) > 0) break;
            end = src_j + 1;
        }

        it.src_i = end;
        return it.src[start..end];
    }
};
