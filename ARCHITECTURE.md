# Game Night — architecture & game-module contract

A Roblox experience: a neon **hub plaza** with a queue portal per game. Players
step on a portal (or press PLAY in the menu), the queue fills (bots fill empty
seats after the countdown so nobody waits forever), and the match runs in its
own **arena** far from the hub. When it ends, everyone gets coins + XP and is
sent back to the hub.

Everything is built from code — no uploaded meshes/images required — so the
`.rbxlx` built by `build_place.py` opens and plays in Roblox Studio as-is.

## Layout (Rojo-style naming)

```
src/
  ReplicatedStorage/Shared/        ModuleScripts shared by server + client
    Config.lua                     game registry, rewards, cosmetics, seat colours
    Monetization.lua               game pass / dev product IDs, spin wheel
    Net.lua                        remotes (GameEvent, GameAction, HubEvent, HubRequest)
    UIKit.lua                      client UI helpers (buttons, toasts, banners, confetti)
    Rules/                         pure game logic modules (no Instances) — optional
  ServerScriptService/
    Main.server.lua                bootstraps services
    Services/                      DataService, MatchService, ShopService, HubWorld
    Games/<Name>.lua               ONE server module per game  (see contract)
  StarterPlayer/StarterPlayerScripts/
    ClientMain.client.lua          hub UI + routes match events to game clients
    Games/<Name>Client.lua         ONE client module per game  (see contract)
```

File naming: `X.server.lua` = Script, `X.client.lua` = LocalScript,
`X.lua` = ModuleScript, folders = Folder. Do not use `init.lua`.

Require paths:
- Shared: `require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("Config"))`
- Rules: `...Shared:WaitForChild("Rules"):WaitForChild("ChessRules")`

## Server game module contract — `ServerScriptService/Games/<Name>.lua`

```lua
local Game = {}
Game.__index = Game

function Game.new(ctx)          -- build arena, set up state. Don't start turns yet.
  local self = setmetatable({ctx = ctx}, Game)
  return self
end
function Game:Start() end       -- called after every client got MatchStart. Begin play.
function Game:OnAction(player, seatIndex, action, data) end
                                -- client -> server input. VALIDATE EVERYTHING
                                -- (is it their turn? legal move? types?). Never trust data.
function Game:OnPlayerLeft(player, seatIndex) end
                                -- MatchService has already set seat.isBot=true,
                                -- seat.player=nil. Let a bot take over that seat.
function Game:Destroy() end     -- stop loops/connections. ctx.folder is destroyed for you.
return Game
```

`ctx` given to `Game.new`:

| field | meaning |
|---|---|
| `ctx.gameId` | e.g. `"chess"` |
| `ctx.matchId` | number |
| `ctx.origin` | `CFrame` — arena centre on the ground (Y = 0 plane at `origin.Position.Y`). You own a free 600×600 stud area around it, up to 300 studs high. There is NO floor: build your own. |
| `ctx.folder` | `Folder` in `workspace.Arenas` — parent ALL parts/models you create here |
| `ctx.seats` | array `{index, name, isBot, player (Player or nil), userId (number or nil), color (Color3)}` in seat order. Humans first, then bots. Length = Config maxPlayers (chess = 2). |
| `ctx.send(seatIndex, msg, payload)` | GameEvent to that seat's human (no-op for bots) |
| `ctx.broadcast(msg, payload)` | GameEvent to every human in the match |
| `ctx.teleport(seatIndex, cframe)` | move that human's character (no-op for bots) |
| `ctx.setMovement(seatIndex, canMove)` | freeze/unfreeze a human (WalkSpeed/JumpPower) — board games usually freeze players on a seat/stand |
| `ctx.getCosmetic(seatIndex, slot)` | item table from `Config.Cosmetics[slot]` (has `.color`, sometimes `.color2`) |
| `ctx.finish(ranking)` | END the match. `ranking` = array of seat indices, winner first, every seat once. Call once. |
| `ctx.rng` | `Random` |

Payloads must be RemoteEvent-safe: plain tables, strings, numbers, booleans,
Vector3/CFrame/Color3, Instances that exist on both sides. No functions, no
mixed array/dict tables, no non-string dict keys other than array indices.

**Rules every game must follow**
- Bots: every seat can be a bot; bots must play sensibly (not just random) with
  small "thinking" delays (0.6–1.5 s) so it reads well.
- AFK: humans get a turn timer (show it!) — on timeout the bot logic plays for them.
- A match must always end: also cap total length (e.g. 15–25 min; then rank by score).
- Late joiners don't exist (seats are fixed at start). Leavers become bots.
- Use `task.spawn`/`task.delay`/`task.wait`, never `wait()`/`spawn()`/`delay()`.
- Guard every loop with a `self.destroyed` flag.
- Make it **juicy**: 3D world feedback (tweens, particles, sounds, camera moves,
  big floating text), not just UI. It should feel like a fun Roblox game.

## Client game module contract — `StarterPlayerScripts/Games/<Name>Client.lua`

```lua
local C = {}
function C.Start(ctx) end        -- build UI, camera etc.
function C.OnEvent(msg, payload) end   -- every GameEvent from your server module
function C.Stop() end            -- destroy UI, restore camera (CameraType = Custom,
                                 -- CameraSubject = humanoid), unbind inputs.
return C
```

Client `ctx`:

| field | meaning |
|---|---|
| `ctx.gameId`, `ctx.matchId` | |
| `ctx.seatIndex` | your seat |
| `ctx.seats` | array `{index, name, isBot, userId, color}` |
| `ctx.origin` | arena CFrame |
| `ctx.folder` | the arena Folder in workspace (may stream in — use WaitForChild for named children) |
| `ctx.send(action, data)` | fires GameAction to your server module |
| `ctx.UI` | the UIKit module |

ClientMain guarantees `Start` runs before any `OnEvent`, and calls `Stop` on
MatchEnd (then shows the shared results screen — don't build your own
end-of-match rewards screen, a short "winner" banner is fine).

## Ownership

Each game is owned by one agent and lives ONLY in its own files:
`Games/<Name>.lua`, `Games/<Name>Client.lua`, and optionally
`Shared/Rules/<Name>*.lua`. Never edit core files (Config, Net, UIKit,
Services, ClientMain) — if you need a core change, say so in your report.

| game id | display name | server / client module |
|---|---|---|
| deadeye | Deadeye Shootout | DeadEye / DeadEyeClient |
| colorcrash | Color Crash (shedding card game) | ColorCrash / ColorCrashClient |
| ludo | Dash Home (race board game) | Ludo / LudoClient |
| chess | Giant Chess | Chess / ChessClient |
| manor | Mystery at Mallow Manor (deduction) | Manor / ManorClient |
| realty | Realty Rumble (property trading) | Realty / RealtyClient |
| presentheist | Present Heist (steal & bank presents) | PresentHeist / PresentHeistClient |

## Copyright guardrails

No trademarked names or artwork: never "UNO", "Ludo King", "Cluedo", "Clue",
"Monopoly", "Mr. Monopoly", "Colonel Mustard", "Miss Scarlett", "Professor Plum",
"Mrs. Peacock", "Reverend Green", "Mrs. White", "Dr. Black", "Boardwalk",
"Park Place", "Mayfair", "Go to Jail", "Free Parking", "Chance",
"Community Chest", "Get Out of Jail Free". Invent original names, characters,
places and card texts. Chess and generic race/shedding/deduction/trading
mechanics are fine.
