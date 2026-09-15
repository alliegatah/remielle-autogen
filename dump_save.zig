const std = @import("std");
const rmpb = @import("rmpb");

const PlayerSave = rmpb.stable.PlayerSave;

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const gpa = std.heap.page_allocator;
    var arena_impl = std.heap.ArenaAllocator.init(gpa);
    defer arena_impl.deinit();
    const arena = arena_impl.allocator();

    const cwd = std.Io.Dir.cwd();
    const args = init.minimal.args.toSlice(arena) catch &[_][]const u8{};
    const file_path = if (args.len > 1) args[1] else "USD_666.bin";
    std.debug.print("=== file: {s} (argc={d}) ===\n", .{ file_path, args.len });

    const file = cwd.openFile(io, file_path, .{}) catch |err| {
        std.debug.print("Failed to open {s}: {}\n", .{ file_path, err });
        return;
    };
    var reader_buf: [4096]u8 = undefined;
    var fr = file.reader(io, &reader_buf);
    const save = rmpb.decode(.stable, PlayerSave, arena, &fr.interface) catch |err| {
        file.close(io);
        std.debug.print("Failed to decode PlayerSave: {}\n", .{err});
        return;
    };
    file.close(io);

    std.debug.print("=== basic ===\n", .{});
    if (save.basic) |b| {
        std.debug.print("level={d} avatar_id={d} control_avatar_id={d} guise_id={d} guise_skin={d}\n", .{ b.level, b.avatar_id, b.control_avatar_id, b.control_guise_avatar_id, b.control_guise_avatar_skin_id });
    }
    std.debug.print("=== sections: buddy={} hall={} main_city_time={} quick_team={} player_accessory={} ===\n", .{
        save.buddy != null, save.hall != null, save.main_city_time != null, save.quick_team != null, save.player_accessory != null,
    });

    std.debug.print("=== avatars ({d}) ===\n", .{if (save.avatar) |a| a.items.items.len else 0});
    if (save.avatar) |a| {
        for (a.items.items) |it| {
            std.debug.print("id={d} lv={d} rank={d} talents={d} mindscape={d} awake_avail={} awake_en={} awake_id={d} awake_mat={d} show_weapon={d} weapon_uid={d} equips=[", .{
                it.id, it.level, it.rank, it.talents, it.mindscape_tab_state, it.awake_available, it.awake_enabled, it.awake_id, it.awake_material_count, it.show_weapon, it.weapon_uid,
            });
            for (it.equipment_uids.items, 0..) |u, idx| {
                if (idx != 0) std.debug.print(",", .{});
                std.debug.print("{d}", .{u});
            }
            std.debug.print("] skills=", .{});
            for (it.skill_levels.items, 0..) |s, idx| {
                if (idx != 0) std.debug.print(",", .{});
                std.debug.print("{d}", .{s});
            }
            std.debug.print("\n", .{});
        }
    }

    std.debug.print("=== weapons ({d}) ===\n", .{if (save.weapon) |w| w.items.items.len else 0});
    if (save.weapon) |w| {
        for (w.items.items) |it| {
            std.debug.print("uid={d} id={d} lv={d} star={d} refine={d}\n", .{ it.uid, it.id, it.level, it.star, it.refine });
        }
    }

    std.debug.print("=== equips ({d}) ===\n", .{if (save.equip) |e| e.items.items.len else 0});
    if (save.equip) |e| {
        for (e.items.items) |it| {
            std.debug.print("uid={d} id={d} lv={d} star={d} props={d}\n", .{ it.uid, it.id, it.level, it.star, it.properties.items.len });
        }
    }

    const base: u32 = 0x02_00_00;
    const detail_ids = [_]u32{ 1611, 1641, 1631, 1571, 1391, 1361, 1141 };
    std.debug.print("=== build details ===\n", .{});
    if (save.avatar) |a| {
        for (a.items.items) |it| {
            var wanted = false;
            for (detail_ids) |d| if (d == it.id) {
                wanted = true;
                break;
            };
            if (!wanted) continue;
            std.debug.print("avatar {d} equips={d}:\n", .{ it.id, it.equipment_uids.items.len });
            for (it.equipment_uids.items) |pu| {
                if (pu < base) continue;
                const iu = pu - base;
                if (save.equip) |e| {
                    for (e.items.items) |*eq| {
                        if (eq.uid == iu) {
                            std.debug.print("  uid={d} id={d} lv={d} star={d} props=", .{ eq.uid, eq.id, eq.level, eq.star });
                            for (eq.properties.items) |p| std.debug.print("({d},{d},{d}) ", .{ p.key, p.base_value, p.add_value });
                            std.debug.print("\n", .{});
                        }
                    }
                }
            }
        }
    }
}
