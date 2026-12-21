# AGENTS.md — handoff for any AI coding tool (Codex, Gemini, OpenCode, Cursor, Claude…)

Read this first, then `ARCHITECTURE.md` (the game-module contract — follow it
exactly), then `README.md` (player-facing overview + monetization setup).

## What this is
**Bigman Game Night** — a Roblox experience in Luau, built from code (no
uploaded assets). A neon hub plaza with a queue portal per game; bots fill
empty seats; coins/XP/levels, cosmetic shop, Robux passes/products, lucky
spin, daily streak, VIP lounge. Six games, all with ORIGINAL names (see
`COPYRIGHT_NOTES.md` — never use UNO/Ludo/Cluedo/Clue/Monopoly names or their
characters/street names/card names in player-facing text).

Origin: the owner's website "bigmanai" (repo at
`C:\Users\theas\OneDrive\Documents\Default Project\ai-phone`). Deadeye
Shootout comes from its `deadeye.html` (owner's own IP). Do NOT read or copy
anything else from that folder — it holds private runtime data.

## Build / check (Windows, PowerShell; Python is `py`, not `python`)
```powershell
py build_place.py            # src/ -> BigmanGameNight.rbxlx (open in Roblox Studio, press F5)
py tools\check_lua.py src    # structural Luau check: block/bracket balance + deprecated wait/spawn/delay
```
There is no Luau compiler or Roblox runtime on this PC. `check_lua.py` is NOT a
full parser — real verification = open the .rbxlx in Roblox Studio, Play
(F5) and Test → Clients and Servers (2–4 players), watch the Output window.
`default.project.json` also works with Rojo if installed.

**Encoding gotcha:** files are UTF-8 with emoji. Do NOT rewrite files with
Windows PowerShell `Get-Content`/`Set-Content` (it corrupts emoji into `ðŸ…`
mojibake). Use your editor/file tools or Python with `encoding="utf-8"`.

## Naming → Roblox instance
`X.server.lua` = Script, `X.client.lua` = LocalScript, `X.lua` = ModuleScript,
folders = Folder. `src/StarterPlayer/StarterPlayerScripts` → StarterPlayerScripts.

## Status (21 Dec 2026)
| Part | Files | Status |
|---|---|---|
| Core: Config, Monetization, Net, UIKit | `src/ReplicatedStorage/Shared/*.lua` | done |
| Services: Data, Match (queues/bots/arenas/rewards), Shop (receipts, spin, daily), HubWorld | `src/ServerScriptService/Services/` | done |
| Hub client (HUD, play menu, queue bar, shop, store, spin, daily, results, match routing) | `ClientMain.client.lua` | done |
| Dash Home (ludo) | `Games/Ludo*.lua`, `Rules/LudoRules.lua` | done (agent-written, untested in Studio) |
| Color Crash (colorcrash) | `Games/ColorCrash*.lua`, `Rules/ColorCrashRules.lua` | done (untested in Studio) |
| Giant Chess (chess) | `Games/Chess*.lua`, `Rules/ChessRules.lua`, `Rules/ChessBot.lua` | done (untested; bot speed unknown) |
| Deadeye Shootout (deadeye) | `Games/DeadEye*.lua`, `Rules/DeadEyeData.lua` | done (untested). Mouse is locked in-match: hold Alt to click UI. Has an extra "gang raid" 30 s into each shootout — remove the `_spawnGang` call in `_runRound` to disable |
| Mystery at Mallow Manor (manor) | `Games/Manor*.lua`, `Rules/ManorRules.lua` | done (untested in Studio) — `ManorClient.lua` written 21 Dec: walk-around HUD, auto notebook (hand/shown/whispers/ruled-outs + manual ⭐/❌ marks), suggest/show/accuse pickers. Accuse UI is gated to standing at the Grand Hall envelope (prompt also opens it via `OpenAccuse`) |
| Realty Rumble (realty) | `Games/Realty*.lua`, `Rules/RealtyBoard.lua` | done (untested). Check in Studio: tile text orientation, anchored-avatar hopping |

A game whose module is missing doesn't crash the hub: MatchService toasts
"coming soon" and cancels the match.

21 Dec review pass (all six games read end-to-end; fixes applied, checker
clean, place rebuilt — still untested in Studio): ColorCrash drawn-card leak
+ CRASH deadline + swap window; Ludo pawn PrimaryPart; Manor server-side
envelope/passage proximity + skipRoom deadline + bot-accuse rescue; Realty
panel UIListLayout wipe, auction bid escrow + 30 s cap, bench width; Chess
destroyed guards, piece-rebuild sweep, animation backlog, draw-offer expiry;
DeadEye shot-origin cover check, outlaw friendly-fire block, true head-part
headshots, directionless-dodge block, takeover persona names.

## Next steps (in order)
1. Finish any IN-PROGRESS game above: each needs `ServerScriptService/Games/<Name>.lua`
   AND `StarterPlayer/StarterPlayerScripts/Games/<Name>Client.lua` per ARCHITECTURE.md.
   Read the partial files fully before continuing them; don't restart from scratch.
2. Review each game file end-to-end for: undefined variables, wrong Roblox APIs,
   connections not disconnected in Destroy/Stop, loops without `self.destroyed`
   checks, RemoteEvent-unsafe payloads, leaking hidden info (hands/solution) to clients.
3. `py tools\check_lua.py src` → 0 issues, then `py build_place.py`.
4. Play-test in Studio; fix runtime errors from the Output window.
5. Monetization: owner pastes real pass/product IDs into
   `src/ReplicatedStorage/Shared/Monetization.lua` after publishing (see README).

## Rules for whoever continues
- Keep the contract in ARCHITECTURE.md; core files (Config, Net, UIKit,
  Services, ClientMain) change only for genuine cross-game needs.
- `task.wait/spawn/delay` only. Server is authoritative; validate all client input.
- Paid perks stay cosmetic/reward boosts (no pay-to-win). Paid random items must show odds.
- Ask the owner before publishing to Roblox or changing anything on the bigmanai site.
