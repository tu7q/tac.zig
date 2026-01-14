const std = @import("std");
const Allocator = std.mem.Allocator;
const tac = @import("tac");
const clap = @import("clap");

pub const Format = enum {
    ass,
    srt,
    ytt,
};

pub fn main() !void {
    var gpa_impl: std.heap.DebugAllocator(.{}) = .init;
    defer _ = gpa_impl.deinit();
    const gpa = gpa_impl.allocator();

    const parsers = comptime .{
        .str = clap.parsers.string,
        .fmt = clap.parsers.enumeration(Format),
        .int = clap.parsers.int(u8, 10),
    };

    const params = comptime clap.parseParamsComptime(
        \\-h, --help               Display this help and exit
        \\-c                       Clobber output file if exists
        \\-f, --format <fmt>       Output format, one of .ass, .srt, .ytt
        \\-s,--simultaneous <int>  Takes different meaning depending on output format.
        \\                          For .srt it means the max number of chatters
        \\                          allowed on screen at once. For .ass and .ytt it
        \\                          means the the number of lines.
        \\-w, --width <int>        Max width of text-area, used by .ytt and .ass
        \\<str>                    Input file path
        \\<str>                    Output file path
    );

    var diag = clap.Diagnostic{};
    var res = clap.parse(clap.Help, &params, &parsers, .{
        .allocator = gpa,
        .diagnostic = &diag,
    }) catch |err| {
        try diag.reportToFile(.stderr(), err);
        return err;
    };
    defer res.deinit();

    if (res.args.help != 0) {
        try clap.helpToFile(.stdout(), clap.Help, &params, .{});
        return;
    }

    if (res.positionals[0] == null and res.positionals[1] == null) {
        std.log.err("both input and ouput file path's must be specified", .{});
        return;
    }

    const input_file = try allocReadFile(gpa, res.positionals[0].?);
    defer gpa.free(input_file);

    const messages = try tac.allocParse(gpa, input_file);
    // Given a properlly formatted chat this should be unecessary.
    // But just in case make sure that it is ordered correctly.
    std.mem.sort(tac.Message, messages, {}, struct {
        pub fn lessThan(_: void, a: tac.Message, b: tac.Message) bool {
            return a.ts.order(b.ts) == .lt;
        }
    }.lessThan);
    defer gpa.free(messages);

    const format = res.args.format orelse blk: {
        inline for (std.meta.tags(Format)) |fmt| {
            const suffix = try std.mem.concat(gpa, u8, &.{ ".", @tagName(fmt) });
            defer gpa.free(suffix);
            if (std.mem.endsWith(u8, res.positionals[1].?, suffix)) {
                break :blk fmt;
            }
        } else {
            std.log.err("Could not determine format from output file name and a format was not provided", .{});
            return;
        }
    };

    const output_file = try std.fs.cwd().createFile(res.positionals[1].?, .{
        .exclusive = res.args.c == 0,
    });
    var buf: [1024]u8 = undefined;
    var ofwriter = output_file.writer(&buf);

    const render_args: tac.RenderArgs = .{
        .simultaneous = res.args.simultaneous orelse switch (format) {
            .srt => 3,
            .ytt, .ass => 10,
        },
        .width = res.args.width orelse switch (format) {
            // SRT doesn't use the width property.
            .srt => undefined,
            .ytt, .ass => 20,
        },
    };

    switch (format) {
        .ass => try tac.renderASS(gpa, &ofwriter.interface, messages, render_args),
        .srt => try tac.renderSRT(gpa, &ofwriter.interface, messages, render_args),
        .ytt => try tac.renderYTT(gpa, &ofwriter.interface, messages, render_args),
    }

    try (&ofwriter.interface).flush();
}

pub fn allocReadFile(gpa: Allocator, file_path: []const u8) ![:0]const u8 {
    var file = try std.fs.cwd().openFile(file_path, .{});
    defer file.close();

    var buffer: [1024]u8 = undefined;
    var file_reader = file.readerStreaming(&buffer);
    const reader = &file_reader.interface;

    var allocating = try std.Io.Writer.Allocating.initCapacity(
        gpa,
        if (file.stat()) |stat| stat.size else |_| 0,
    );
    _ = try reader.streamRemaining(&allocating.writer);

    return allocating.toOwnedSliceSentinel(0);
}
