import os
import zipfile, re, json
import xml.etree.ElementTree as ET

# All paths are resolved relative to this script so the tool can live anywhere
# (it is normally copied into the root of a Remielle checkout).
ROOT = os.path.dirname(os.path.abspath(__file__))

XLSX = os.path.join(ROOT, "Builds for autogen.xlsx")
CONFIG = os.path.join(ROOT, "config.json")
OUT = os.path.join(ROOT, "autogen_data.zig")

cfg = json.load(open(CONFIG, encoding="utf-8"))
stat_by_name = {s["name"].lower(): s for s in cfg["stats"]}

# Valid weapon ids come from the server's asset table; weapon.Id is an *exhaustive*
# enum, so any unknown id makes gamesv panic (@enumFromInt) while loading the save.
FILECFG = os.path.join(ROOT, "assets", "filecfg")
WEAPON_ZON = os.path.join(FILECFG, "WeaponTemplateTb.zon")
EQUIP_ZON = os.path.join(FILECFG, "EquipmentTemplateTb.zon")
AWAKEN_ZON = os.path.join(FILECFG, "AvatarSpecialAwakenTemplateTb.zon")


def load_ids(path):
    txt = open(path, encoding="utf-8").read()
    return set(int(m) for m in re.findall(r"item_id = (\d+)", txt))


def load_awaken_max(path):
    # Potential / Special Awaken: id = avatar_id * 100 + level (level 0..5, i.e. 1..6).
    # Returns the highest (level 6) awaken id available for each avatar that has it.
    txt = open(path, encoding="utf-8").read()
    result = {}
    for m in re.finditer(r"\.id = (\d+),\s*\.avatar_id = (\d+)", txt):
        awaken_id = int(m.group(1))
        avatar_id = int(m.group(2))
        if result.get(avatar_id, 0) < awaken_id:
            result[avatar_id] = awaken_id
    return result


valid_weapon_ids = load_ids(WEAPON_ZON)
valid_equip_ids = load_ids(EQUIP_ZON)
awaken_max = load_awaken_max(AWAKEN_ZON)


def norm(s):
    return (s or "").strip().lower().replace("\u2019", "'")


set_prefix = {norm(k): v for k, v in cfg["disks"].items()}

# Config stat names, in the sheet's column order.
STAT_ORDER = ["Crit DMG", "Crit Rate", "ATK%", "Flat ATK", "HP%", "Flat HP", "DEF%", "Flat DEF", "Flat PEN", "Anomaly Proficiency"]

COL_MAP = {
    "CDMG": "Crit DMG", "CRIT Rate": "Crit Rate", "CRIT RATE": "Crit Rate",
    "ATK%": "ATK%", "ATK": "Flat ATK", "HP%": "HP%", "HP": "Flat HP",
    "DEF%": "DEF%", "DEF": "Flat DEF", "PEN": "Flat PEN", "PEN ": "Flat PEN",
    "AP": "Anomaly Proficiency",
}
MAIN_MAP = {
    "AP": "Anomaly Proficiency", "FIRE DMG%": "Fire", "AM": "Anomaly Mastery",
    "ER": "Energy Regen", "CRIT RATE": "Crit Rate", "CRIT DMG": "Crit DMG",
    "CRIT DMG%": "Crit DMG", "HP%": "HP%", "ATK%": "ATK%", "DEF%": "DEF%",
    "PEN RATIO": "PEN Ratio", "ELECTRIC DMG%": "Electric", "ETHER DMG%": "Ether",
    "PHYSICAL DMG%": "Physical", "ICE DMG%": "Ice", "WIND DMG%": "Wind", "IMPACT": "Impact",
}

NS = {"m": "http://schemas.openxmlformats.org/spreadsheetml/2006/main"}
z = zipfile.ZipFile(XLSX)
shared = []
if "xl/sharedStrings.xml" in z.namelist():
    root = ET.fromstring(z.read("xl/sharedStrings.xml"))
    for si in root.findall("m:si", NS):
        shared.append("".join(t.text or "" for t in si.iter("{http://schemas.openxmlformats.org/spreadsheetml/2006/main}t")))

wb = ET.fromstring(z.read("xl/workbook.xml"))
rels = ET.fromstring(z.read("xl/_rels/workbook.xml.rels"))
relmap = {r.get("Id"): r.get("Target") for r in rels}
sheet_targets = {}
for sh in wb.find("m:sheets", NS):
    t = relmap[sh.get("{http://schemas.openxmlformats.org/officeDocument/2006/relationships}id")]
    if not t.startswith("xl/"):
        t = "xl/" + t.lstrip("/")
    sheet_targets[sh.get("name")] = t


def col_to_num(col):
    n = 0
    for ch in col:
        n = n * 26 + (ord(ch) - 64)
    return n


def read_sheet(name):
    root = ET.fromstring(z.read(sheet_targets[name]))
    data = root.find("m:sheetData", NS)
    rows, maxrow = {}, 0
    for row in data.findall("m:row", NS):
        r = int(row.get("r")); maxrow = max(maxrow, r); cells = {}
        for c in row.findall("m:c", NS):
            m = re.match(r"([A-Z]+)(\d+)", c.get("r"))
            col = col_to_num(m.group(1)); t = c.get("t"); v = c.find("m:v", NS)
            if v is None or v.text is None:
                isel = c.find("m:is", NS)
                val = "".join(x.text or "" for x in isel.iter("{http://schemas.openxmlformats.org/spreadsheetml/2006/main}t")) if isel is not None else ""
            elif t == "s":
                val = shared[int(v.text)]
            else:
                val = v.text
            cells[col] = val
        rows[r] = cells
    return [[str(rows.get(r, {}).get(cc, "")).strip() for cc in range(1, (max(rows.get(r, {1: 0}).keys()) if rows.get(r) else 1) + 1)] for r in range(1, maxrow + 1)]


def build_discs(stats, slot4, slot5, slot6, set4, set2):
    for s in (set4, set2):
        if norm(s) not in set_prefix:
            raise SystemExit(f"Unknown set '{s}'")
    rem = {k: stats.get(k, 0) for k in STAT_ORDER}
    discs = []
    for slot in range(1, 7):
        prefix = set_prefix[norm(set4)] if slot <= 4 else set_prefix[norm(set2)]
        item_id = prefix * 100 + 40 + slot
        if item_id not in valid_equip_ids:
            raise SystemExit(f"Disc id {item_id} (set={set4 if slot <= 4 else set2}, slot={slot}) is not in EquipmentTemplateTb.zon")
        if slot == 1:
            main = "Flat HP"
        elif slot == 2:
            main = "Flat ATK"
        elif slot == 3:
            main = "Flat DEF"
        else:
            label = (slot4, slot5, slot6)[slot - 4]
            key = label.strip().upper()
            if key not in MAIN_MAP:
                raise SystemExit(f"Unknown main stat '{label}' for slot {slot}")
            main = MAIN_MAP[key]
        ms = stat_by_name[main.lower()]
        if ms.get("mainValue") is None:
            raise SystemExit(f"'{main}' cannot be a main stat (slot {slot})")
        props = [(ms["id"], ms["mainValue"], 0)]
        subs = 0
        for s in STAT_ORDER:
            if subs >= 4:
                break
            if rem[s] > 0:
                chunk = min(6, rem[s]); rem[s] -= chunk
                sub = stat_by_name[s.lower()]
                props.append((sub["id"], sub["subValue"], chunk))
                subs += 1
        props += [(0, 0, 0)] * (5 - len(props))
        discs.append((item_id, props))
    leftover = {k: v for k, v in rem.items() if v > 0}
    if leftover:
        raise SystemExit(f"Could not place all rolls within 6 discs: {leftover}")
    return discs


agents_header = read_sheet("Agents")[0]
agents = []
for row in read_sheet("Agents")[1:]:
    if len(row) < 21 or not row[0] or not re.match(r"^\d+$", row[2]):
        continue
    stats = {}
    for i in range(10):
        key = COL_MAP[agents_header[3 + i].strip()]
        v = row[3 + i]
        stats[key] = int(v) if v else 0
    agents.append({
        "name": row[0], "id": int(row[2]),
        "slot4": row[13], "slot5": row[14], "slot6": row[15],
        "set4": row[16], "set2": row[17],
        "mindscape": int(row[18]) if row[18] else 0,
        "weapon": int(row[19]) if row[19] else 0,
        "refine": int(row[20]) if row[20] else 1,
        "awake_id": awaken_max.get(int(row[2]), 0),
        "stats": stats,
    })

extra_discs = []
dc_header = read_sheet("Additional Disc Configs")[0]
for row in read_sheet("Additional Disc Configs")[1:]:
    if len(row) < 16 or not re.match(r"^\d+$", row[0]):
        continue
    stats = {}
    for i in range(10):
        key = COL_MAP[dc_header[1 + i].strip()]
        stats[key] = int(row[1 + i]) if row[1 + i] else 0
    extra_discs.append({"quantity": int(row[0]), "slot4": row[11], "slot5": row[12], "slot6": row[13], "set4": row[14], "set2": row[15], "stats": stats})

extra_weapons = []
for row in read_sheet("Additional W-Engines")[1:]:
    if len(row) < 3 or not re.match(r"^\d+$", row[0]) or not re.match(r"^\d+$", row[1]):
        continue
    extra_weapons.append({"quantity": int(row[0]), "id": int(row[1]), "refine": int(row[2]) if row[2] else 1})

for a in agents:
    if a["weapon"] and a["weapon"] not in valid_weapon_ids:
        raise SystemExit(f"Agent {a['name']} (id {a['id']}) uses unknown W-Engine id {a['weapon']} (not in WeaponTemplateTb.zon)")

kept = []
for w in extra_weapons:
    if w["id"] not in valid_weapon_ids:
        print(f"WARNING: skipping Additional W-Engine id {w['id']} x{w['quantity']} (not in WeaponTemplateTb.zon)")
        continue
    kept.append(w)
extra_weapons = kept

equips, equip_index, agent_builds = [], {}, []


def add_equip(item_id, props):
    key = (item_id, tuple(props))
    if key not in equip_index:
        equip_index[key] = len(equips); equips.append((item_id, props))
    return equip_index[key]


for a in agents:
    discs = build_discs(a["stats"], a["slot4"], a["slot5"], a["slot6"], a["set4"], a["set2"])
    agent_builds.append((a["id"], a["mindscape"], a["weapon"], a["refine"], a["awake_id"], [add_equip(i, p) for (i, p) in discs]))

extra_equip_sets = []
for d in extra_discs:
    discs = build_discs(d["stats"], d["slot4"], d["slot5"], d["slot6"], d["set4"], d["set2"])
    idxs = [add_equip(i, p) for (i, p) in discs]
    extra_equip_sets.extend([idxs] * d["quantity"])

with open(OUT, "w", encoding="utf-8") as f:
    f.write("// AUTO-GENERATED by gen_build_data.py - do not edit\n")
    f.write("pub const Prop = struct { key: u32, base: u32, add: u32 };\n")
    f.write("pub const EquipSpec = struct { id: u32, props: [5]Prop };\n")
    f.write("pub const AgentBuild = struct { avatar_id: u32, mindscape: u32, weapon_id: u32, refine: u32, awake_id: u32, equips: [6]u32 };\n")
    f.write("pub const ExtraWeapon = struct { id: u32, refine: u32, quantity: u32 };\n\n")
    f.write("pub const equips = [_]EquipSpec{\n")
    for (item_id, props) in equips:
        ps = ", ".join(f".{{ .key = {k}, .base = {b}, .add = {ad} }}" for (k, b, ad) in props)
        f.write(f"    .{{ .id = {item_id}, .props = .{{ {ps} }} }},\n")
    f.write("};\n\n")
    f.write("pub const agents = [_]AgentBuild{\n")
    for (aid, ms, wid, ref, awk, idxs) in agent_builds:
        f.write(f"    .{{ .avatar_id = {aid}, .mindscape = {ms}, .weapon_id = {wid}, .refine = {ref}, .awake_id = {awk}, .equips = .{{ {', '.join(map(str, idxs))} }} }},\n")
    f.write("};\n\n")
    f.write("pub const extra_equip_sets = [_][6]u32{\n")
    for idxs in extra_equip_sets:
        f.write(f"    .{{ {', '.join(map(str, idxs))} }},\n")
    f.write("};\n\n")
    f.write("pub const extra_weapons = [_]ExtraWeapon{\n")
    for w in extra_weapons:
        f.write(f"    .{{ .id = {w['id']}, .refine = {w['refine']}, .quantity = {w['quantity']} }},\n")
    f.write("};\n")

print(f"agents={len(agents)} unique_equip_specs={len(equips)} extra_equip_sets={len(extra_equip_sets)} extra_weapon_rows={len(extra_weapons)}")
print(f"total extra discs={sum(len(s) for s in extra_equip_sets)}")

# sanity: print Claret build
for a in agents:
    if a["id"] == 1611:
        for disc in build_discs(a["stats"], a["slot4"], a["slot5"], a["slot6"], a["set4"], a["set2"]):
            print(disc[0], [(k, b, ad) for (k, b, ad) in disc[1] if k])
