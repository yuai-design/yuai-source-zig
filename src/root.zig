const std = @import("std");

pub const YuaiVmHandle = opaque {};

extern "c" fn yuai_compile(src_ptr: [*]const u8, src_len: usize, out_len: *usize) ?[*]u8;
extern "c" fn yuai_vm_init_with_target(
    bundle_ptr: [*]const u8,
    bundle_len: usize,
    route_json: [*:0]const u8,
    target_json: [*:0]const u8,
    out_batch_json: *?[*:0]u8,
) ?*YuaiVmHandle;
extern "c" fn yuai_vm_restore(
    bundle_ptr: [*]const u8,
    bundle_len: usize,
    snap_ptr: [*]const u8,
    snap_len: usize,
) ?*YuaiVmHandle;
extern "c" fn yuai_vm_dispatch(vm: *YuaiVmHandle, input_json: [*:0]const u8) ?[*:0]u8;
extern "c" fn yuai_vm_set_target(vm: *YuaiVmHandle, target_json: [*:0]const u8) ?[*:0]u8;
extern "c" fn yuai_vm_tree_json(vm: *const YuaiVmHandle) ?[*:0]u8;
extern "c" fn yuai_vm_snapshot(vm: *const YuaiVmHandle, out_len: *usize) ?[*]u8;
extern "c" fn yuai_vm_free(vm: *YuaiVmHandle) void;
extern "c" fn yuai_snapshot_sign(
    snap_ptr: [*]const u8,
    snap_len: usize,
    secret_ptr: [*]const u8,
    secret_len: usize,
    out_len: *usize,
) ?[*]u8;
extern "c" fn yuai_snapshot_verify(
    signed_ptr: [*]const u8,
    signed_len: usize,
    secret_ptr: [*]const u8,
    secret_len: usize,
    out_len: *usize,
) ?[*]u8;
extern "c" fn yuai_string_free(ptr: [*:0]u8) void;
extern "c" fn yuai_bytes_free(ptr: [*]u8, len: usize) void;

pub const default_route_json = "{\"path\":\"/\",\"params\":{}}";
pub const default_web_target_json =
    "{\"port\":\"web\",\"form\":\"desktop\",\"scheme\":\"light\",\"width\":1280,\"capabilities\":[\"hover\",\"pointer\",\"rich_layout\"]}";

pub fn compile(allocator: std.mem.Allocator, source: []const u8) ![]u8 {
    if (source.len == 0) return error.EmptySource;
    var out_len: usize = 0;
    const ptr = yuai_compile(source.ptr, source.len, &out_len) orelse return error.CompileFailed;
    defer yuai_bytes_free(ptr, out_len);
    return allocator.dupe(u8, ptr[0..out_len]);
}

pub fn signSnapshot(allocator: std.mem.Allocator, snapshot: []const u8, secret: []const u8) ![]u8 {
    if (snapshot.len == 0 or secret.len == 0) return error.InvalidInput;
    var out_len: usize = 0;
    const ptr = yuai_snapshot_sign(snapshot.ptr, snapshot.len, secret.ptr, secret.len, &out_len) orelse
        return error.SignFailed;
    defer yuai_bytes_free(ptr, out_len);
    return allocator.dupe(u8, ptr[0..out_len]);
}

pub fn verifySnapshot(allocator: std.mem.Allocator, signed: []const u8, secret: []const u8) ![]u8 {
    if (signed.len == 0 or secret.len == 0) return error.InvalidInput;
    var out_len: usize = 0;
    const ptr = yuai_snapshot_verify(signed.ptr, signed.len, secret.ptr, secret.len, &out_len) orelse
        return error.InvalidSignature;
    defer yuai_bytes_free(ptr, out_len);
    return allocator.dupe(u8, ptr[0..out_len]);
}

pub const InitResult = struct {
    vm: Vm,
    batch_json: []u8,
};

pub const Vm = struct {
    handle: ?*YuaiVmHandle,

    pub fn init(
        allocator: std.mem.Allocator,
        bundle: []const u8,
        route_json: [:0]const u8,
        target_json: [:0]const u8,
    ) !InitResult {
        if (bundle.len == 0) return error.EmptyBundle;
        var out_batch: ?[*:0]u8 = null;
        const h = yuai_vm_init_with_target(
            bundle.ptr,
            bundle.len,
            route_json.ptr,
            target_json.ptr,
            &out_batch,
        ) orelse return error.InitFailed;

        const batch_slice = if (out_batch) |p| blk: {
            defer yuai_string_free(p);
            break :blk try allocator.dupe(u8, std.mem.span(p));
        } else try allocator.dupe(u8, "");

        return .{
            .vm = .{ .handle = h },
            .batch_json = batch_slice,
        };
    }

    pub fn restore(bundle: []const u8, snap_bytes: []const u8) !Vm {
        const h = yuai_vm_restore(bundle.ptr, bundle.len, snap_bytes.ptr, snap_bytes.len) orelse
            return error.RestoreFailed;
        return .{ .handle = h };
    }

    pub fn deinit(self: *Vm) void {
        if (self.handle) |h| {
            yuai_vm_free(h);
            self.handle = null;
        }
    }

    pub fn dispatchJson(self: *Vm, allocator: std.mem.Allocator, input_json: []const u8) ![]u8 {
        const h = self.handle orelse return error.Closed;
        const z = try allocator.dupeZ(u8, input_json);
        defer allocator.free(z);
        const out = yuai_vm_dispatch(h, z.ptr) orelse return allocator.dupe(u8, "");
        defer yuai_string_free(out);
        return allocator.dupe(u8, std.mem.span(out));
    }

    pub fn setTargetJson(self: *Vm, allocator: std.mem.Allocator, target_json: []const u8) ![]u8 {
        const h = self.handle orelse return error.Closed;
        const z = try allocator.dupeZ(u8, target_json);
        defer allocator.free(z);
        const out = yuai_vm_set_target(h, z.ptr) orelse return allocator.dupe(u8, "");
        defer yuai_string_free(out);
        return allocator.dupe(u8, std.mem.span(out));
    }

    pub fn treeJson(self: *const Vm, allocator: std.mem.Allocator) ![]u8 {
        const h = self.handle orelse return error.Closed;
        const out = yuai_vm_tree_json(h) orelse return error.TreeFailed;
        defer yuai_string_free(out);
        return allocator.dupe(u8, std.mem.span(out));
    }

    pub fn snapshot(self: *const Vm, allocator: std.mem.Allocator) ![]u8 {
        const h = self.handle orelse return error.Closed;
        var out_len: usize = 0;
        const ptr = yuai_vm_snapshot(h, &out_len) orelse return error.SnapshotFailed;
        defer yuai_bytes_free(ptr, out_len);
        return allocator.dupe(u8, ptr[0..out_len]);
    }
};

test "end-to-end Zig source VM, snapshot signing, and restore" {
    const allocator = std.testing.allocator;
    const src =
        \\source Greeter {
        \\  query greeting(name: String) : String
        \\}
        \\
        \\component Main {
        \\  signal greeting => Greeter.greeting(name: "Zig")
        \\  render {
        \\    <Column>
        \\      {when greeting {
        \\        Ready(msg) => <Text>{msg}</Text>
        \\      }}
        \\    </Column>
        \\  }
        \\}
    ;

    const bundle = try compile(allocator, src);
    defer allocator.free(bundle);
    try std.testing.expect(bundle.len > 0);

    var init_res = try Vm.init(allocator, bundle, default_route_json, default_web_target_json);
    defer init_res.vm.deinit();
    defer allocator.free(init_res.batch_json);

    // Parse demand_id from initial batch
    const parsed = try std.json.parseFromSlice(std.json.Value, allocator, init_res.batch_json, .{});
    defer parsed.deinit();
    const demand_id = parsed.value.object.get("demands").?.array.items[0].object.get("demand_id").?.string;

    const payload = try std.json.Stringify.valueAlloc(allocator, .{
        .type = "data_result",
        .demand_id = demand_id,
        .ok = true,
        .value = "Hello Zig",
    }, .{});
    defer allocator.free(payload);

    const after = try init_res.vm.dispatchJson(allocator, payload);
    defer allocator.free(after);

    const tree = try init_res.vm.treeJson(allocator);
    defer allocator.free(tree);
    try std.testing.expect(std.mem.indexOf(u8, tree, "Hello Zig") != null);

    const snap = try init_res.vm.snapshot(allocator);
    defer allocator.free(snap);

    const signed = try signSnapshot(allocator, snap, "secret-key");
    defer allocator.free(signed);

    const verified = try verifySnapshot(allocator, signed, "secret-key");
    defer allocator.free(verified);
    try std.testing.expectEqualSlices(u8, snap, verified);

    var restored = try Vm.restore(bundle, verified);
    defer restored.deinit();
    const rtree = try restored.treeJson(allocator);
    defer allocator.free(rtree);
    try std.testing.expect(std.mem.indexOf(u8, rtree, "Hello Zig") != null);
}
