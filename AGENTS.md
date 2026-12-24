# AGENTS.md — handoff for any AI coding tool (Codex, Gemini, OpenCode, Cursor, Claude…)

Read this first, then `ARCHITECTURE.md` (the game-module contract — follow it
exactly), then `README.md` (player-facing overview + monetization setup).

## What this is
**Game Night** — a Roblox experience in Luau, built from code (no
uploaded assets). A neon hub plaza with a queue portal per game; bots fill
empty seats; coins/XP/levels, cosmetic shop, Robux passes/products, lucky
spin, daily streak, VIP lounge. Ten games, all with ORIGINAL names (see
`COPYRIGHT_NOTES.md` — never use UNO/Ludo/Cluedo/Clue/Monopoly names or their
characters/street names/card names in player-facing text).

Origin: the owner's website "bigmanai" (repo at
`private, on the owner's PC`). Deadeye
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

## Status (23 Dec 2026)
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
| Trivia Showdown (trivia) | `Games/Trivia*.lua`, `Rules/TriviaQuestions.lua` | done (untested). Players can walk during questions; stepping on answer pads counts as an answer |
| Hide & Seek Garden (hidegarden) | `Games/HideGarden*.lua`, `Rules/HideGardenRules.lua` | done (untested). Min 2 humans. Bot seeker may get stuck in the hedge maze |
| Stack Attack (stackattack) | `Games/StackAttack*.lua`, `Rules/StackAttackRules.lua` | done (untested). Physics/topple rule needs play-testing |
| Realty Rumble (realty) | `Games/Realty*.lua`, `Rules/RealtyBoard.lua` | done (untested). Check in Studio: tile text orientation, anchored-avatar hopping |
| Present Heist (presentheist) | `Games/PresentHeist*.lua`, `Rules/PresentHeistRules.lua` | done 24 Dec (untested in Studio). 1–6 seats, `botFill = true`, `countdown = 12`, `quick = true` |
| Santa surprise visits (hub) | `Services/SantaWorld.lua`, `Hub/Santa.lua` | done 24 Dec (untested in Studio). Hub-only, free, auto-stops with Winter event |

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

21 Dec store + lobby pass (untested in Studio): TextChatService added to the
place (build_place.py, default.project.json); 🪙/✕/▼/★ glyphs replaced
because Roblox fonts can't draw them — use `UI.Coin`, `UI.CoinText`,
`UI.PriceButton` for coin prices. Store redesign in ClientMain (Starter Pack
one-time product, coin-pack bonus % computed from prices, pass cards, spin
packs); coin shop has rarity tiers (`Config.RarityOf`) and a real Deal of the
Day (`Config.DailyDeal`, server honours the price). New passes Fireworks +
NeonAura and products StarterPack/Coins12000/Spin12 in Monetization.lua (ids 0).
Lobby attractions in `Services/HubFun.lua`: hub coins (150/h cap), Sky Climb
obby, launch pads, dance floor, ball pit, fireworks show, speed strips.

Owner wanted LESS neon, not none: `Shared/Style.lua` `TameNeon(workspace)` runs
on server (Main) and client (ClientMain); large Neon parts stay Neon but their
colour is dimmed to `Style.NeonDim` (0.6), tracked by a replicated attribute so
it never dims twice. Thin neon lines are untouched. Player-facing name is "Game Night".

Small screens: `UI.Screen` puts every GUI in a "Root" frame scaled by
`UI.ScaleFor` (design size 1100x620, min 0.4) and uses CoreUISafeInsets.
Children parented to the ScreenGui are moved into Root on the next frame, so
look things up with `FindFirstChild(name, true)` and use `UI.VirtualSize(gui)`
instead of `gui.AbsoluteSize`. Don't add per-game UIScales. The match Leave
button sits in the Roblox top bar (TopbarSafeInsets).

Look & feel (owner: "tacky/amateur" is not OK): prefer dark Metal frames with
thin neon accent strips over solid neon parts. Spin wheels (menu + lobby) use
`UI.PieWheel` (true pie wedges via CanvasGroup + two UIGradients); the lobby
wheel faces spawn and is turned client-side in ClientMain. SurfaceGui text:
TextScaled caps at 100px, so use a low PixelsPerStud on big boards
(`surfaceText(..., pps)` in HubWorld).

Plaza layout (HubWorld): spawn (0,46) sits in the mouth of a horseshoe of
portals (radius 50 round the fountain at (0,8)) in three wings set by
`CATEGORIES` (Action / Board Games / Party). Quick Play pad in front of spawn
joins the busiest queue; busiest portal shows "HOT". VIP Skybox floats at
(0,44,-84) with VIP-only elevators (server checks `HasPass`), throne, seats,
a 200-coin chest every 4h (`profile.vipChest`), and kicks non-VIPs out.
`ShopService.ApplyNameplate` shows title + gold crowned name for VIPs (sized
in studs so it shrinks with zoom). Market (Shop, Daily, Spin, Coin Bank) is a
tight arc just behind the spawn at z 70-82, all facing the spawn.

Lucky Spin wheel labels (`UI.PieWheel`): do NOT go back to TextScaled. It
measured during the menu's pop-in animation and left the text ~1/3 size.
Each label sets TextSize itself from its box (AbsoluteSize ÷ ancestor
UIScale), with TextScaled only as a fallback until it can measure.

Mallow Manor (ManorClient): a mini map (left) + big map (M / tap it) drawn from
`ManorRules.ROOMS` rects, with live detective dots (players via userId, bots
via `MallowManor/Detective_<seat>`), a gold ring on whose turn it is, and the
clue spot. The manor was deliberately calmed down: lightning every 45–90 s
with one soft flash, no suspect glow lights or item sparkles, smaller puffs,
and world signs sized in studs on a dark backing. Keep it that way.

INVITE side button (ClientMain) opens Roblox's SocialService invite prompt.
`ShopService.FriendBonus` pays both players 100 coins when someone joins a
server with a Roblox friend already in it — once per friend pair ever
(`profile.friendBonus[userId]`), so it can't be farmed.

Retention + onboarding (22 Dec): all tuning is in `Shared/Progression.lua`
(daily quests, playtime gifts, level rewards, first-match bonuses, and the
how-to-play text/length for every game). A NEW GAME NEEDS a `HowTo` entry there.
- `Services/ProgressService.lua` counts and pays everything server-side. Days
  roll over at 00:00 UTC (`ensureDay`, also run before every `DataService.Push`).
  Claimed flags use string keys because DataStores dislike sparse arrays.
- `StarterPlayerScripts/Hub/Rewards.lua` = REWARDS menu (panel name is still
  "daily") + quest tracker. `Hub/Flow.lua` = first-visit welcome, rules card,
  results screen, not-enough-coins helper.
- Rules card: on someone's first match of a game the server holds
  `session:Start` until they send `Ready` (max 20 s solo, 10 s with others).
- Results: `AfterMatch {next = "lobby"|"quick"|gameId}`. The match closes when
  every human has chosen, or after 14 s. `closeMatch` runs `session:Destroy`
  BEFORE sending players home. Clients leave results on the `BackToHub` event.
- `MatchService.QuickPlay`: busiest queue, else a short (`quick`) game that is
  new to the player. A lone player's countdown is capped at 5 s.
- `levelOnly = N` cosmetics are free level rewards and can never be bought.
- Policy: `DataService.PaidRandomRestricted` (PolicyService) hides and blocks
  every Robux product containing spins where Roblox restricts paid random
  items. It assumes restricted until Roblox answers. Don't remove it.
- Analytics: onboarding funnel (5 steps) + `MatchFinished` custom event, seen in
  Creator Dashboard > Analytics.
- The favourite prompt shows once ever and must never be rewarded.
- Owner gifts: `Services/Gifts.lua` (server only) lists user IDs who get passes
  and one-time products free. `DataService.HasPass` checks it first; `Gifts.Pay`
  pays coins/spins once per gift `id` (`giftsPaid` on the profile). Only add
  someone when the owner asks.
- Payouts: `Config.placeCoins` {100,70,50,40,30,25}, `vsBotMultiplier` 0.75.
- Menus close on an outside click. ClientMain puts an invisible `Blocker`
  button in the box, because Frames let clicks fall through to the closer.
- Published 22 Dec. Text in the store page's WHAT'S NEW block is kept in
  PUBLISH_CHECKLIST.md; edit it in Studio > File > Experience Settings.
- Not play-tested yet: 2+ real players, phone layout, CLAIM ALL levels, lobby
  coin quest, day rollover, NEW GAME / LOBBY buttons, favourite prompt.

Winter event (23 Dec, ends 6 Jan 2027 00:00 UTC): ported by hand from a
separate Claude cloud session that worked on an old copy of the game.
- Settings: `Config.Event`. Items tagged `event = true` sell only until
  `endsAt` (server checks too) and are hidden afterwards unless owned.
  `eventReward = true` items are never sold. Event items are kept out of the
  Deal of the Day and sit last in their list (bots pick from the first three).
- `Services/WinterWorld.lua`: snow, giant tree, snowmen, event board, and 8
  presents a day picked from `SPOTS`. Main runs it in a pcall. HubWorld names
  `Floor`, `FountainWater`, `FountainJet` and `TreeLeaves` for the recolour.
- Gift hunt pay: `ProgressService.CollectHuntGift`, saved in
  `profile.winterGifts` (NOT `profile.gifts`, which is the playtime gifts).
- `Hub/Seasonal.lua`: snowfall (hub only), tree lights, hides found presents.
- What's-new screen: `Config.Version` / `UpdateTitle` / `UpdateNotes`, shown once
  per version to returning players (`profile.seenUpdate`). Bump Version per update.
- After 5 Jan nothing needs doing in code. Do refresh the store page text and
  `UpdateNotes`.
- Name tags are hidden in Deadeye and Hide & Seek (`HIDE_NAMEPLATES` in
  MatchService) because they gave away hiding players.
- Published 23 Dec with the page title "Game Night ❄️ WINTER UPDATE 🎲 9 Party Games".
  New 24 Dec titles are in PUBLISH_CHECKLIST.md (after 5 Jan use
  "Game Night 🎲 10 Party Games").
- Tested in Studio: all 19 spots clear and walkable, all 8 presents pay once,
  title granted, trail shows on purchase, tag hidden in a Deadeye match.

Store-page art (icon, 10 thumbnails, 16 item icons) is in `art/`, made by
`tools/make_art.py`; see PUBLISH_CHECKLIST §8 for where each one is uploaded.

Santa + Present Heist update (24 Dec, built locally — still untested in Studio):
- `Config.Version` bumped to `"santa-heist-2026"` (`UpdateTitle` / `UpdateNotes` updated).
  `Config.Games` now has 10 entries; `presentheist` is appended (NOT in a CATEGORIES
  wing), so `HubWorld.Build` places its portal at `extras[1]` (118°).
- Present Heist (`presentheist`): "steal the most presents" mode in snowy **Pinemist
  Village**. Original name on purpose — NEVER use Grinch/Whoville/Dr. Seuss names,
  characters or quotes in player-facing text, store text or art (see COPYRIGHT_NOTES.md).
  - Grab loose/gold presents (gold = 3) and walk into YOUR sleigh ring to bank them.
    Banked = score; carried sack can be stolen (`E` / STEAL button, or raid rival
    sleigh rings). `Q` / DASH button bursts forward. FINAL HEIST at 45 s left doubles steals.
  - Server module `Games/PresentHeist.lua`, client `Games/PresentHeistClient.lua`,
    tuning `Rules/PresentHeistRules.lua`. Humans are frozen in `Game.new` until the
    `play` phase after `Start`'s 5 s intro. Bots are moved with `Humanoid:MoveTo` +
    `PathfindingService` (`ctx.teleport` is a no-op for bots). Leavers' seats turn into
    bot rigs `HeistBot_<seat>` in `ctx.folder/Rigs` (their `ctx.seats` isBot on clients
    does not update, so `PresentHeistClient` falls back to the rig lookup).
  - `presentheist` is in `HIDE_NAMEPLATES` in MatchService because it draws its own
    sack-count overhead tags. `HowTo.presentheist` exists in `Progression.lua`.
- Santa surprise visits (`Config.Santa`, `Services/SantaWorld.lua` server, `Hub/Santa.lua` client):
  - Runs in the main hub only while `isActive()` (`Config.Santa.enabled` and, since
    `onlyDuringEvent = true`, `Config.EventActive(os.time())` — so it stops automatically
    on 6 Jan 2027 00:00 UTC unless `onlyDuringEvent` is set false).
  - Cadence: `interval = 300` s start-to-start, `firstDelay = 25` s on a fresh server
    (so Studio F5 tests see Santa within ~25 s), `warnBefore = 30` s warning toast.
    Sleigh (Santa + 3 reindeer, red nose light) circles the plaza for `duration = 75` s
    and drops `dropCount = 54` presents in 9 waves over `dropWindow = 52` s onto
    `Config.Santa.dropSpots` (all verified clear of portals/stalls/props).
  - Per-player gifts (same model as the winter gift hunt): each drop can be collected
    ONCE PER PLAYER (`maxPerPlayer = 30` per visit anti-farm cap). Server walks players
    near landed drops and rolls loot ON SERVER at pickup only. Server sends
    `SantaCollected` to that player; client hides that present locally
    (`Hub/Santa.lua` `setHidden`). Drop IDs are `v<visitSeq>_<n>` (never reused).
  - Odds (`Config.Santa.loot`, weights sum to 1000): 15c 38%, 30c 26%, 60c 14%, 40 XP 10%,
    150c 7%, 1 Spin 3%, 400c 1.4%, unowned coin-shop item 0.4% (300c if own all),
    unowned Robux-only EXCLUSIVE cosmetic 0.2%. Exact percentages are shown in the
    `santa` modal (opened by clicking the top-centre Santa countdown pill or the plaza
    Santa board ProximityPrompt, which fires `HubEvent` `"OpenPanel"` `{panel="santa"}`).
    The world board sits at `(25, 0, 23)` (right of spawn beside the fountain, mirroring
    Winter's left board at `(-25, 0, 23)` and facing spawn) — moved from `(-22, 0, 58)`
    on owner request because it blocked the Shop stall. Board text uses fixed pixel
    offsets/sizes + `UITextSizeConstraint.MaxTextSize` directly on the SurfaceGui
    (40 px/stud) and only rewrites `Text` when it changes — never put `TextScaled` rows
    in a tiny crowded UIListLayout on SurfaceGuis.
    All FREE (never sold for Robux -> not paid random items; Lucky Spin policy untouched).
  - Wiring: `Main.server.lua` calls `SantaWorld.Init` inside `pcall` and routes
    `santaHandlers` (`GetSantaStatus`) through `HubRequest`. `ClientMain.client.lua`
    calls `Santa.Init` and routes `SantaStatus` / `SantaWarn` / `SantaArrive` /
    `SantaCollected` `HubEvent`s to `Santa.OnEvent`. Client pill lives on `HubHUD`
    (so it hides automatically in matches via `hud.Enabled`).
  - Playtime gifts in `Progression.P.Gifts` expanded from 5 to 8 milestones (2, 5, 8,
    12, 16, 22, 30, 40 min, some with spins). Server and Rewards UI iterate the array
    dynamically with string claim keys, so old claims stay valid.
  - Reminder for `string.format`: never put a literal `%` (like "100% FREE") in a string
    that goes through `:format` / `string.format` without escaping `%%` (or concatenate).
- Verification done 24 Dec: `py tools\check_lua.py src` = 0 issues on 52 files, official
  `luau-compile.exe --binary` = 0 syntax errors on all 52 files, literal-`%` format check
  clean, end-to-end contract/UIKit/DataService/ShopService review done. **Still NOT
  play-tested in Roblox Studio (F5 / multi-client) — do that before publishing.**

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
