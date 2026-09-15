const std = @import("std");
const rmpb = @import("rmpb");
const data = @import("autogen_data.zig");

const PlayerSave = rmpb.stable.PlayerSave;
const AvatarItemSave = rmpb.stable.AvatarItemSave;
const WeaponItemSave = rmpb.stable.WeaponItemSave;
const EquipItemSave = rmpb.stable.EquipItemSave;

const equip_base: u32 = 0x02_00_00;
const weapon_base: u32 = 0x01_00_00;

// The game server keys weapons/equipment by their position in the list: it stores
// `uids[i] = item.uid` and, when a control command (create-equip/create-weapon)
// adds a new item, it uses `uid = count` (the next index). It then looks the uid
// up with `findScalar` and *overwrites* a match instead of appending.
//
// That means a save is only "ctl compatible" when every item's uid equals its
// index (0-based), exactly like a fresh server save plus control commands. The
// helpers below normalize the basis and assign new uids by index.
fn normalizeWeapons(
    arena: std.mem.Allocator,
    weapons: *std.ArrayList(WeaponItemSave),
    avatars: *std.ArrayList(AvatarItemSave),
) !void {
    var remap = std.AutoHashMap(u32, u32).init(arena);
    for (weapons.items, 0..) |*w, i| {
        const old = w.uid;
        const new: u32 = @intCast(i);
        w.uid = new;
        if (old != new) try remap.put(old, new);
    }
    if (remap.count() == 0) return;

    for (avatars.items) |*a| {
        if (a.weapon_uid >= weapon_base) {
            if (remap.get(a.weapon_uid - weapon_base)) |new|
                a.weapon_uid = weapon_base + new;
        }
    }
}

fn normalizeEquips(
    arena: std.mem.Allocator,
    equips: *std.ArrayList(EquipItemSave),
    avatars: *std.ArrayList(AvatarItemSave),
) !void {
    var remap = std.AutoHashMap(u32, u32).init(arena);
    for (equips.items, 0..) |*e, i| {
        const old = e.uid;
        const new: u32 = @intCast(i);
        e.uid = new;
        if (old != new) try remap.put(old, new);
    }
    if (remap.count() == 0) return;

    for (avatars.items) |*a| {
        for (a.equipment_uids.items) |*uid| {
            if (uid.* >= equip_base) {
                if (remap.get(uid.* - equip_base)) |new|
                    uid.* = equip_base + new;
            }
        }
    }
}

fn addEquip(
    arena: std.mem.Allocator,
    list: *std.ArrayList(EquipItemSave),
    spec: data.EquipSpec,
) !u32 {
    const uid: u32 = @intCast(list.items.len);
    var e = EquipItemSave{ .uid = uid, .id = spec.id, .level = 15, .star = 5 };
    for (spec.props) |p| {
        if (p.key != 0)
            try e.properties.append(arena, .{ .key = p.key, .base_value = p.base, .add_value = p.add });
    }
    try list.append(arena, e);
    return uid;
}

fn addWeapon(
    arena: std.mem.Allocator,
    list: *std.ArrayList(WeaponItemSave),
    id: u32,
    refine: u32,
) !u32 {
    const uid: u32 = @intCast(list.items.len);
    try list.append(arena, .{
        .uid = uid,
        .id = id,
        .level = 60,
        .star = 5,
        .refine = refine,
    });
    return uid;
}

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const gpa = std.heap.page_allocator;
    var arena_impl = std.heap.ArenaAllocator.init(gpa);
    defer arena_impl.deinit();
    const arena = arena_impl.allocator();

    const cwd = std.Io.Dir.cwd();
    const args = init.minimal.args.toSlice(arena) catch &[_][]const u8{};
    const in_path = if (args.len > 1) args[1] else "autogen_template.bin";
    const out_path = if (args.len > 2) args[2] else "USD_666.bin";

    const file = cwd.openFile(io, in_path, .{}) catch |err| {
        std.debug.print("Failed to open {s}: {}\n", .{ in_path, err });
        return;
    };
    var reader_buf: [65536]u8 = undefined;
    var fr = file.reader(io, &reader_buf);
    var save = rmpb.decode(.stable, PlayerSave, arena, &fr.interface) catch |err| {
        file.close(io);
        std.debug.print("Failed to decode {s}: {}\n", .{ in_path, err });
        return;
    };
    file.close(io);

    if (save.avatar == null) save.avatar = .{};
    if (save.weapon == null) save.weapon = .{};
    if (save.equip == null) save.equip = .{};
    const avatars = &save.avatar.?;
    const weapons = &save.weapon.?;
    const equips = &save.equip.?;

    try normalizeWeapons(arena, &weapons.items, &avatars.items);
    try normalizeEquips(arena, &equips.items, &avatars.items);

    var seen = std.AutoHashMap(u32, void).init(arena);
    for (data.agents) |ab| {
        const gop = try seen.getOrPut(ab.avatar_id);
        if (gop.found_existing) {
            std.debug.print("WARN: duplicate build for avatar {d}; later row wins\n", .{ab.avatar_id});
        }

        var target: ?*AvatarItemSave = null;
        for (avatars.items.items) |*a| {
            if (a.id == ab.avatar_id) {
                target = a;
                break;
            }
        }
        if (target == null) {
            std.debug.print("WARN: avatar {d} not in save; skipped\n", .{ab.avatar_id});
            continue;
        }
        const a = target.?;
        a.level = 60;
        a.rank = 6;
        a.talents = ab.mindscape;
        a.mindscape_tab_state = 0;

        // Potential (Special Awaken). Enable it and set level 6 (max) for every
        // agent that has an entry in AvatarSpecialAwakenTemplateTb.zon. This also
        // makes the `mod-avatar-meta ... awakening ...` control command effective.
        if (ab.awake_id != 0) {
            a.awake_available = true;
            a.awake_enabled = true;
            a.awake_id = ab.awake_id;
            a.awake_material_count = 0;
        }

        const weapon_uid = try addWeapon(arena, &weapons.items, ab.weapon_id, ab.refine);
        a.weapon_uid = weapon_base + weapon_uid;

        a.equipment_uids.clearRetainingCapacity();
        for (ab.equips) |ei| {
            const uid = try addEquip(arena, &equips.items, data.equips[ei]);
            try a.equipment_uids.append(arena, equip_base + uid);
        }
    }

    for (data.extra_equip_sets) |set| {
        for (set) |ei| {
            _ = try addEquip(arena, &equips.items, data.equips[ei]);
        }
    }

    for (data.extra_weapons) |w| {
        var n: u32 = 0;
        while (n < w.quantity) : (n += 1) {
            _ = try addWeapon(arena, &weapons.items, w.id, w.refine);
        }
    }

    const outfile = cwd.createFile(io, out_path, .{}) catch |err| {
        std.debug.print("Failed to create {s}: {}\n", .{ out_path, err });
        return;
    };
    defer outfile.close(io);
    var out_buf: [65536]u8 = undefined;
    var fw = outfile.writer(io, &out_buf);
    try rmpb.encode(.stable, &fw.interface, save);
    try fw.interface.flush();

    std.debug.print("wrote {s}: avatars={d} weapons={d} equips={d}\n", .{
        out_path,
        avatars.items.items.len,
        weapons.items.items.len,
        equips.items.items.len,
    });
}
