# remielle-autogen

Offline save generator for **[Remielle](https://github.com/alliegatah/remielle-battlestats)**
(Zenless Zone Zero server emulator).

It turns a spreadsheet of agent builds into a ready-to-use `USD_666.bin` save,
including:

- **Potential (Special Awaken) level 6** for every agent that has a Potential
  table entry in the game files.
- **`ctl`-compatible UIDs.** Weapons and Drive Discs are stored with
  `uid == index` (0-based), exactly like a fresh server save. This is what makes
  live `zig build ctl -- create-equip` / `create-weapon` commands from
  **ZzzCtl** (or the terminal) actually append new items instead of silently
  overwriting an existing one.

## Background

The game server keys weapons/equipment by their position in the list, and a
control command assigns the new item `uid = count` (the next 0-based index).
If a save's items use 1-based (or otherwise non-index) UIDs, the server finds a
match for the new UID with `findScalar` and overwrites that item. The generator
normalizes every item to `uid == index` and remaps all avatar references, so ctl
commands work.

## Requirements

- [Zig 0.16.0](https://ziglang.org/download/)
- Python 3
- A Remielle checkout that contains `rmpb/` and the extracted `assets/filecfg/*.zon`
  files (the `alliegatah/remielle-battlestats` `0.1.x` branch has them)
- Windows / PowerShell (the orchestration script is PowerShell)

## Setup

1. Clone Remielle:

   ```powershell
   git clone -b 0.1.x https://github.com/alliegatah/remielle-battlestats.git
   cd remielle-battlestats
   ```

2. Copy **all files from this repo** into the root of that checkout (next to
   `build.zig`).

3. Add the build steps. Open `build.zig` and paste the contents of
   [`build.zig.additions`](build.zig.additions) inside `pub fn build(b: *Build) void`
   (after the `serve-all` step). This adds the `gen-save`, `dump-save` and
   `edit-save` commands.

4. Put a **fresh** save at `autogen_template.bin` (see
   [Refreshing the template](#refreshing-the-fresh-template)). One is already
   included, but you should regenerate it for your own client/server version.

## Usage

```powershell
.\autogen.ps1                 # generate USD_666.bin next to the script
.\autogen.ps1 -Install        # also copy it to Persistent\LocalStorage\USD_666.bin
.\autogen.ps1 -Template C:\saves\fresh.bin   # replace the fresh basis first
.\autogen.ps1 -Out C:\saves\my.bin           # choose the output path
```

Then, with the game server **stopped**, make sure the result is at
`Persistent/LocalStorage/USD_666.bin` (`-Install` does this for you) and launch
the server + client.

## Editing your builds

Everything is driven by **`Builds for autogen.xlsx`**:

- **Agents** — one row per agent: `Agent`, `Rank`, `ID`, the 10 substat counts,
  the three `slot4/5/6` main stats, the `4pc`/`2pc` sets, `Mindscape`,
  `W-Engine` and `Refinement`.
- **Additional Disc Configs** — extra disc sets (with a quantity).
- **Additional W-Engines** — extra W-Engines (with a quantity).

`config.json` provides the stat/disk/set ID mappings and is also the config used
by **ZzzCtl**.

Change the sheet, then re-run `.\autogen.ps1`.

## Refreshing the fresh template

`autogen_template.bin` must be a clean save created by *your* server (so the
UIDs, agent list and sections match your client version):

1. Stop the game server.
2. Delete `Persistent/LocalStorage/USD_666.bin` (and optionally the account in
   `sdk.db`) so a brand-new player is created.
3. Start the server, log in once, then log out / stop the server.
4. Copy `Persistent/LocalStorage/USD_666.bin` to `autogen_template.bin`, or pass
   it with `-Template`.

> `Persistent/` is git-ignored by Remielle; don't commit your personal save.

## Living with ctl

Once the generated save is loaded, `zig build ctl -- ...` (and ZzzCtl) work as
normal and append new weapons/discs. Notes:

- Agents that have Potential are unlocked at level 6. `mod-avatar-meta ...
  awakening ...` needs the save to have `awake_available`/`awake_enabled` set,
  which this generator does.
- If a server was already running when you regenerated the save, it will write
  its in-memory copy back on exit and clobber your changes — always stop the
  server first.

## Inspecting a save

```powershell
zig build dump-save -- path/to/USD_666.bin
```

Prints basics, avatars (level/rank/talents/Potential/weapon/equips), weapons and
discs.

## Files

| File | Purpose |
|---|---|
| `autogen.ps1` | Orchestrates the whole pipeline |
| `gen_build_data.py` | Reads the `.xlsx` + `config.json` + `.zon` files → `autogen_data.zig` |
| `gen_save.zig` | `autogen_template.bin` + `autogen_data.zig` → `USD_666.bin` |
| `dump_save.zig` | Debug: print a `PlayerSave` |
| `edit_save.zig` | Example offline save edit (add avatars/weapons, copy discs) |
| `autogen_data.zig` | Generated data consumed by `gen_save.zig` |
| `autogen_template.bin` | Fresh save used as the basis |
| `Builds for autogen.xlsx` | Your build spreadsheet |
| `config.json` | Stat/disc/set mappings (also ZzzCtl's config) |
| `create_all_disks.ps1` | Optional: batch `create-equip` commands for live ctl |
| `build.zig.additions` | The build steps to paste into `build.zig` |

## Credits / License

Derived from **Remielle** by the Remielle/xeondev team. Licensed under
**AGPL-3.0** — see [`LICENSE`](LICENSE).
