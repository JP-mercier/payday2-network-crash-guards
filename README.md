# Network Crash Guards

PAYDAY 2 SuperBLT mod. Drops malformed network messages from other players that would crash the game, ignores game settings changes from anyone but the host, and fixes a few vanilla bugs that crash the game or leave it stuck on the loading screen.

Client-side and local: nobody else needs the mod, and it never sends anything vanilla wouldn't.

## Install

Copy the `Network Crash Guards` folder into `PAYDAY 2/mods/`. Requires [SuperBLT](https://superblt.znix.xyz/).

## What it does

### Crash guards

| File | Vanilla problem | What the mod does |
|---|---|---|
| `lua/outfit.lua` | A peer's outfit string goes to the engine unchecked. Unknown or shifted mask/weapon ids crash with an access violation while the units load. | Parses the string like `BlackMarketManager:unpack_outfit_from_string` and drops it if a mask or weapon id is unknown. |
| `lua/shotgun_push.lua` | `_do_shotgun_push` calls `unit:movement():get_action(1)` after only an `alive()` check, so a push on a player husk, turret or prop crashes. | Drops pushes on units without `get_action`. |
| `lua/teammate_progress.lua` | `HUDManager:teammate_progress` indexes `tweak_data.interaction` / `tweak_data.equipments` without checks and needs a timer. | Drops messages with unknown ids or no timer. |
| `lua/game_settings.lua` | `sync_game_settings` is host-to-client, but vanilla applies it from any peer. A client can set the host's level and difficulty to nil mid-game, and the next drop-in crashes the host natively. BeardLib's custom-heist sync on the mod chat channel has the same gap and shows a "Custom Heist Alert" download prompt with a heist and download source chosen by the sender ("No" disconnects). | Accepts `sync_game_settings`, `BeardLib_sync_game_settings`, `BeardLib_sync_stage_settings` and `BeardLib_lobby_sync_update_level_id` only from the host. |
| `lua/timer_jam.lua` | `TimerGui:_set_jammed(false)` crashes on `math.floor(nil)` when the timer never started on our side (after a drop-in). | Runs vanilla with a stand-in time of 0 for the screen text; the unjam itself still goes through. |
| `lua/server_list_refresh.lua` | The server list's `search_lobby` callback calls `active_menu().logic:refresh_node` with no nil check and stays registered, so a search finishing during a menu switch crashes. | Skips the list redraw when no menu is open; the search still finishes. |
| `lua/lootscreen_peer_id.lua` | If the host never sends our `join_request_reply` but loads us in anyway, our peer id stays 0. Every leave rebuilds the loot screen, which indexes the panel for our peer id (1-4 only) and crashes. | Shows an out-of-range peer id as slot 1 on the loot screen. The real id is untouched. |

When a message is dropped, a one-time local chat line ("Crash guard: Blocked a crashing ... from ...") shows per sender and kind. Nothing is sent to other players.

### Stuck loading screen

| File | Vanilla problem | What the mod does |
|---|---|---|
| `lua/late_peer_link.lua` | A teammate introduced by the host (`peer_handshake`) only gets a connection if the host link's protocol is known, which `join_request_reply` sets. If the introduction arrives first, the teammate never gets a connection, and `is_ready_to_close` blocks both loading and leaving: endless loading screen. | When the join reply arrives, opens the missing connection the same way `peer_handshake` would have and sends `connection_established`, the same messages vanilla sends for every other teammate. |

The join refusal and "Failed joining game" fixes that were here up to 1.10 moved to [Matchmaking Fixes](https://github.com/JP-mercier/payday2-matchmaking-fixes) in 2.0.0.

## Configuration

`NetworkCrashGuards.repair_late_peer_links` at the top of `lua/late_peer_link.lua` (default `true`). Set it to `false` to only log the stuck teammate.

The guards have no switch: each one only acts on data that would crash the game. To disable one anyway, remove its hook from `mod.txt`.

## Logs

Everything the mod drops or fixes is written to `logs/guards.log` in the mod folder (with the sender's name and Steam id), since the BLT log is overwritten on every game start. Past 256 KB it starts over and the previous one is kept as `guards.old.log`.

## Limitations

- Each guard covers one known crash. A different malformed message still crashes the game.
- The guards stop crashes caused by bad data; they don't kick the sender.
- Line numbers in crash reports don't match the decompiled source; the hooks target functions, not lines.
- The loot screen guard covers a case seen once and has not run in game yet.

## License

MIT, see [LICENSE](LICENSE).
