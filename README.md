# Network Crash Guards

PAYDAY 2 SuperBLT mod. Blocks network messages from other players that would crash the game, ignores heist changes from anyone but the host, and fixes a few vanilla bugs that crash the game or leave it stuck on the loading screen.

Client-side and local: nobody else needs the mod, and it never sends anything vanilla wouldn't.

## Install

Copy the `Network Crash Guards` folder into `PAYDAY 2/mods/`. Requires [SuperBLT](https://superblt.znix.xyz/).

Also on Nexus Mods: https://www.nexusmods.com/payday2/mods/1015

## What it does

### Crash guards

| File | Vanilla problem | What the mod does |
|---|---|---|
| `lua/outfit.lua` | `NetworkPeer:_reload_outfit` loads another player's outfit without checking its ids. An unknown mask material or pattern is indexed straight away (`tweak_data.blackmarket.materials[id].texture`); a weapon id gets `_npc` appended and an unknown one ends up in `Idstring(nil)`; an unknown mask crashes once it is shown. | Parses the string like vanilla (`unpack_outfit_from_string`, `mask_blueprint_from_outfit_string`) and drops it if the mask, mask material, mask pattern or a weapon is unknown. A weapon must exist and have its `_npc` twin, which every vanilla weapon has. BeardLib swaps custom items for vanilla ones before sending, so modded players' outfits pass. Mask colors aren't checked (vanilla doesn't index them there). |
| `lua/shotgun_push.lua` | `_do_shotgun_push` calls `unit:movement():get_action(1)` on any unit with a movement extension, but only `CopMovement` (and classes built on it) has `get_action`. Player husks (`HuskPlayerMovement`) and turrets (`SentryGunMovement`) don't, so a push on another player or a turret crashes. | Drops pushes on units whose movement extension has no `get_action`. Props (no movement extension) are skipped by vanilla already. |
| `lua/teammate_progress.lua` | `HUDManager:teammate_progress` indexes `tweak_data.interaction` (type 1) and `tweak_data.equipments` (type 2, when enabled) without checks and animates with the timer. | Drops messages with an unknown interaction or equipment id, or no timer. Other types only leave the text empty in vanilla and pass. |
| `lua/game_settings.lua` | `sync_game_settings` and `sync_stage_settings` are host-to-client, but vanilla applies them from any player. A bad one sets the level to nil mid-game, and the host then crashes natively on the next drop-in. BeardLib's custom-heist sync on the mod chat channel has the same gap: for a heist you don't have, it shows a "Custom Heist Alert" download prompt with a heist and download source chosen by the sender ("No" disconnects) and, in the same handler, applies the settings right away (`continue_sync()` runs without waiting for the answer). That is how a fake heist set my level to nil and crashed my game. | Accepts `sync_game_settings`, `sync_stage_settings`, `BeardLib_sync_game_settings`, `BeardLib_sync_stage_settings` and `BeardLib_lobby_sync_update_level_id` only from the host. BeardLib passes the real sender to the vanilla handlers, so the host's custom-heist sync still goes through. |
| `lua/timer_jam.lua` | `TimerGui:_set_jammed(false)` crashes on `math.floor(nil)` when the timer never started on our side (after a drop-in). | Runs vanilla with a stand-in time of 0 for the screen text; the unjam itself still goes through. |
| `lua/server_list_refresh.lua` | The server list sets up two callbacks that use `active_menu()` with no nil check and stay registered: the lobby search result (`logic:refresh_node`) and the Steam players-online count (`renderer._node_gui_stack`). A result arriving during a menu switch crashes. | Skips the redraw when no menu is open; the search still finishes. |
| `lua/lootscreen_peer_id.lua` | If the host never sends our `join_request_reply` but loads us in anyway, our peer id stays 0. Every leave rebuilds the loot screen, which indexes the panel for our peer id (1-4 only) and crashes. | Shows an out-of-range peer id as slot 1 on the loot screen. The real id is untouched. |

When a message is blocked, a one-time local chat line shows per sender and kind ("Crash guard: Blocked a crashing outfit from ..." or "Blocked a heist change (only the host can change the heist) from ..."). Nothing is sent to other players.

### Stuck loading screen

| File | Vanilla problem | What the mod does |
|---|---|---|
| `lua/late_peer_link.lua` | A teammate introduced by the host (`peer_handshake`) only gets a connection if the host link's protocol is known, which `join_request_reply` sets. If the introduction arrives first, the teammate never gets a connection, and `is_ready_to_close` blocks both loading and leaving: endless loading screen. | When the join reply arrives, opens the missing connection the same way `peer_handshake` would have and sends `connection_established`, the same messages vanilla sends for every other teammate. |

The join refusal and "Failed joining game" fixes that were here up to 1.10 moved to [Lobby & Join Fixes](https://github.com/JP-mercier/payday2-lobby-join-fixes) (formerly Matchmaking Fixes) in 2.0.0.

## Configuration

`NetworkCrashGuards.repair_late_peer_links` at the top of `lua/late_peer_link.lua` (default `true`). Set it to `false` to only log the stuck teammate.

The guards have no switch. Each one acts only on data vanilla would crash on, except `game_settings.lua`, which blocks every heist change that doesn't come from the host (the host is the only player who sends them). To disable a guard anyway, remove its hook from `mod.txt`.

## Logs

Everything the mod blocks or fixes is written to `logs/guards.log` in the mod folder (with the sender's name and Steam id), since the BLT log is overwritten on every game start. A player who keeps sending the same bad message gets 10 lines, then one line per 100 messages. Past 256 KB the log starts over and the previous one is kept as `guards.old.log`.

## Limitations

- Each guard covers one known crash. A different malformed message still crashes the game.
- The guards stop crashes caused by bad data; they don't kick the sender.
- Line numbers in crash reports don't match the decompiled source; the hooks target functions, not lines.
- The loot screen guard covers a case seen once and has not run in game yet.

## License

MIT, see [LICENSE](LICENSE).
