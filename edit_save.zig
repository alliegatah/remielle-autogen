const std = @import("std");
const rmpb = @import("rmpb");

const PlayerSave = rmpb.stable.PlayerSave;
const AvatarItemSave = rmpb.stable.AvatarItemSave;
const WeaponItemSave = rmpb.stable.WeaponItemSave;
const EquipItemSave = rmpb.stable.EquipItemSave;

// Protocol UID base for equipment (see logic.Properties.Equipment.Uid.base).
const equip_base: u32 = 0x02_00_00;

const TargetWeapon = struct { id: u32, refine: u32 };

const target_weapons = [_]TargetWeapon{
    .{ .id = 14163, .refine = 1 },
    .{ .id = 14164, .refine = 5 },
};

const TargetAvatar = struct { id: u32, disc_source: u32 };

const target_avatars = [_]TargetAvatar{
    .{ .id = 1641, .disc_source = 1171 }, // copy discs from Burnice
    .{ .id = 1631, .disc_source = 1521 }, // copy discs from Cissia
};

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const gpa = std.heap.page_allocator;
    var arena_impl = std.heap.ArenaAllocator.init(gpa);
    defer arena_impl.deinit();
    const arena = arena_impl.allocator();

    const cwd = std.Io.Dir.cwd();
    const file_path = "USD_666.bin";
    const backup_path = "USD_666.bin.bak";

    // 1. Backup
    const content = cwd.readFileAllocOptions(io, file_path, arena, .unlimited, .of(u8), null) catch |err| {
        std.debug.print("Failed to read {s}: {}\n", .{ file_path, err });
        return;
    };
    {
        const bfile = cwd.createFile(io, backup_path, .{}) catch |err| {
            std.debug.print("Failed to create backup {s}: {}\n", .{ backup_path, err });
            return;
        };
        defer bfile.close(io);
        var writer_buf: [4096]u8 = undefined;
        var fw = bfile.writer(io, &writer_buf);
        try fw.interface.writeAll(content);
        try fw.interface.flush();
    }
    std.debug.print("Created backup at {s}\n", .{backup_path});

    // 2. Decode
    const file = cwd.openFile(io, file_path, .{}) catch |err| {
        std.debug.print("Failed to open {s}: {}\n", .{ file_path, err });
        return;
    };
    var reader_buf: [4096]u8 = undefined;
    var fr = file.reader(io, &reader_buf);
    var save = rmpb.decode(.stable, PlayerSave, arena, &fr.interface) catch |err| {
        file.close(io);
        std.debug.print("Failed to decode PlayerSave: {}\n", .{err});
        return;
    };
    file.close(io);

    if (save.avatar == null) save.avatar = .{};
    if (save.weapon == null) save.weapon = .{};
    if (save.equip == null) save.equip = .{};
    const avatar_save = &save.avatar.?;
    const weapon_save = &save.weapon.?;
    const equip_save = &save.equip.?;

    var max_equip_uid: u32 = 0;
    for (equip_save.items.items) |it| {
        if (it.uid > max_equip_uid) max_equip_uid = it.uid;
    }
    var max_weapon_uid: u32 = 0;
    for (weapon_save.items.items) |it| {
        if (it.uid > max_weapon_uid) max_weapon_uid = it.uid;
    }

    // 3. Add avatars + copy discs
    for (target_avatars) |ta| {
        var existing: ?*AvatarItemSave = null;
        for (avatar_save.items.items) |*it| {
            if (it.id == ta.id) {
                existing = it;
                break;
            }
        }

        var source_equips: ?[]const u32 = null;
        for (avatar_save.items.items) |*it| {
            if (it.id == ta.disc_source) {
                source_equips = it.equipment_uids.items;
                break;
            }
        }

        var new_uids = std.ArrayList(u32).empty;
        if (source_equips) |uids| {
            for (uids) |suid| {
                if (suid < equip_base) continue; // .none or invalid
                const internal_uid = suid - equip_base;
                var src: ?*const EquipItemSave = null;
                for (equip_save.items.items) |*e| {
                    if (e.uid == internal_uid) {
                        src = e;
                        break;
                    }
                }
                if (src) |e| {
                    max_equip_uid += 1;
                    var ne = EquipItemSave{
                        .uid = max_equip_uid,
                        .id = e.id,
                        .level = e.level,
                        .star = e.star,
                    };
                    for (e.properties.items) |p| try ne.properties.append(arena, p);
                    try equip_save.items.append(arena, ne);
                    try new_uids.append(arena, max_equip_uid + equip_base);
                } else {
                    std.debug.print("  WARNING: equip uid {d} (internal {d}) not found\n", .{ suid, internal_uid });
                }
            }
        } else {
            std.debug.print("  WARNING: source avatar {d} not found\n", .{ta.disc_source});
        }

        if (existing) |a| {
            a.level = 60;
            a.rank = 6;
            a.talents = 0;
            a.mindscape_tab_state = 0;
            a.equipment_uids.clearRetainingCapacity();
            for (new_uids.items) |u| try a.equipment_uids.append(arena, u);
            std.debug.print("Updated avatar {d} (lv60 M0), {d} discs copied from {d}\n", .{ ta.id, new_uids.items.len, ta.disc_source });
        } else {
            var na = AvatarItemSave{
                .id = ta.id,
                .level = 60,
                .exp = 0,
                .rank = 6,
                .talents = 0,
                .mindscape_tab_state = 0,
                .show_weapon = 3,
            };
            const default_skills = [_]u32{ 12, 12, 12, 12, 12, 7, 12 };
            for (default_skills) |lvl| try na.skill_levels.append(arena, lvl);
            for (new_uids.items) |u| try na.equipment_uids.append(arena, u);
            try avatar_save.items.append(arena, na);
            std.debug.print("Added avatar {d} (lv60 M0), {d} discs copied from {d}\n", .{ ta.id, new_uids.items.len, ta.disc_source });
        }
    }

    // 4. Add W-Engines
    for (target_weapons) |tw| {
        var exists = false;
        for (weapon_save.items.items) |it| {
            if (it.id == tw.id and it.refine == tw.refine) {
                exists = true;
                break;
            }
        }
        if (exists) {
            std.debug.print("Already present: W-Engine {d} R{d}\n", .{ tw.id, tw.refine });
            continue;
        }
        max_weapon_uid += 1;
        try weapon_save.items.append(arena, .{
            .uid = max_weapon_uid,
            .id = tw.id,
            .level = 60,
            .star = 5,
            .refine = tw.refine,
        });
        std.debug.print("Added W-Engine {d} R{d} (UID {d})\n", .{ tw.id, tw.refine, max_weapon_uid });
    }

    // 5. Write
    {
        const outfile = cwd.createFile(io, file_path, .{}) catch |err| {
            std.debug.print("Failed to open {s} for writing: {}\n", .{ file_path, err });
            return;
        };
        defer outfile.close(io);
        var out_writer_buf: [4096]u8 = undefined;
        var fw2 = outfile.writer(io, &out_writer_buf);
        try rmpb.encode(.stable, &fw2.interface, save);
        try fw2.interface.flush();
    }
    std.debug.print("Saved {s} ({d} avatars, {d} weapons, {d} equips)\n", .{
        file_path,
        avatar_save.items.items.len,
        weapon_save.items.items.len,
        equip_save.items.items.len,
    });
}
