# Game Night (Roblox)

A Roblox party hub built on the games from bigmanai. You spawn in a neon plaza
with a glowing queue portal for each game. Step on a portal or press **▶ PLAY**
to queue. If nobody else joins, bots fill the empty seats when the countdown
ends, so you never wait long.

| Portal | Game | Players |
|---|---|---|
| 🤠 | **Deadeye Shootout**: faceoff quick-draw, then a cover shootout on a western main street. Best of 3. | 2–4 |
| 🃏 | **Color Crash**: colour/number shedding card game. Stack Draw 2s, play Swap cards, shout CRASH! on your last card. | 2–4 |
| 🎲 | **Dash Home**: race 4 pawns home on a giant board and bonk your rivals back to base. | 2–4 |
| ♞ | **Giant Chess**: full chess with life-size statues, clocks, and a real engine bot. | 2 |
| 🔍 | **Mystery at Mallow Manor**: walk a spooky manor, question suspects, grab clue sparkles, and solve the case first. | up to 6 |
| ❓ | **Trivia Showdown**: buzz in fast, quick answers score big. | up to 6 |
| 🌿 | **Hide & Seek Garden**: disguise as a garden prop while seekers hunt you. | up to 6 |
| 🧱 | **Stack Attack**: stack blocks as high as you can without toppling the tower. | up to 4 |
| 🏙️ | **Realty Rumble**: buy streets, build towers, run live auctions, trade, and bankrupt your friends. | 2–4 |
| 🦹 | **Present Heist**: raid a snowy village for presents, snatch rivals' sacks and raid sleighs — whoever banks the most presents wins. | up to 6 |

**Winter Game Night** runs until 5 January 2027: a snowy plaza, 8 hidden presents
to find every day, and limited winter items in the shop. It switches itself off.

**Santa's surprise visits** (also until 5 January 2027): every 5 minutes Santa
flies around the plaza on his sleigh and drops waves of free parachute presents.
Each present can be opened once per player (up to 30 per visit), so everyone gets
their own share. Most drops are small coin/XP treats — rare and normally
Robux-only cosmetics have low, exact odds shown in the Santa menu (click the
countdown pill at the top or the plaza Santa board). Free only, never sold for Robux.
Playtime gifts in **REWARDS** also arrive more often: 8 milestones from 2 minutes
of play, including Lucky Spins.

## Open it in Roblox Studio

1. Double-click **`BigmanGameNight.rbxlx`** to open it in Roblox Studio.
2. Press **Play** (F5) to test solo against bots.
3. To test multiplayer, go to **Test → Clients and Servers**, pick 2–4 players, and press **Start**.
4. To save progress (coins, levels) while testing, go to **File → Publish to Roblox**, then
   **Game Settings → Security → Enable Studio Access to API Services**.
   Until you do this, data is only kept in memory and you'll see a harmless warning.

If you edit the Luau code in `src/`, rebuild the place file:

```powershell
py build_place.py
```

You can also use Rojo: `default.project.json` is included, so `rojo serve` works.

## Making money (Robux)

Everything is set up in one file: **`src/ReplicatedStorage/Shared/Monetization.lua`**.

1. Publish the place (**File → Publish to Roblox**).
2. Open the **Creator Dashboard**, go to your experience, then **Monetization**:
   - **Passes**: create *VIP*, *2x XP*, *Golden Gun*, *Royal Crown* and *Rainbow Trail*.
   - **Developer Products**: create the coin packs, spin packs and *Tip the Dev*.
3. Paste each ID into `Monetization.lua` (replace the `0`s), rebuild, and publish again.
   Until you add an ID, that item shows "Coming soon!" in the shop.

Ways the game earns:

- **VIP pass**: 2x coins every match, a gold VIP tag, the VIP lounge (the door only lets VIPs through) and an exclusive card back. The results screen promotes it after every match.
- **2x XP pass** plus three cosmetic passes (Golden Gun, Royal Crown token with Galaxy dice, Rainbow Trail).
- **Coin packs** (500 / 1,500 / 5,000) for the cosmetic shop.
- **Lucky Spin**: you get one free spin every 20 hours, and players can buy more. The odds are shown next to the wheel, which Roblox requires for paid random items. Duplicate prizes turn into coins.
- **Daily login streak** (7 days, then the jackpot repeats) keeps players coming back.
- **Retention loops**: levels, XP and coin rewards for every match, a top-winners leaderboard, trails you can show off in the hub, and titles.
- Paid perks are **cosmetic or reward boosts only**. They never make you better in a match, which keeps the game fair and inside Roblox's rules.

Also turn on **Premium Payouts** in the dashboard. It pays out automatically based on how long Premium players spend in your game.

## Project layout

See `ARCHITECTURE.md`. In short:

- `src/ServerScriptService/Services`: data saving, matchmaking and bots, shop and receipts, the hub world
- `src/ServerScriptService/Games`: one server module per game
- `src/StarterPlayer/StarterPlayerScripts`: the hub UI (`ClientMain`) and one client module per game
- `src/ReplicatedStorage/Shared`: config, monetization, remotes, UI kit and rules logic

To add a new game, add an entry to `Config.Games`, then write `Games/<Name>.lua` and
`Games/<Name>Client.lua` following the contract in ARCHITECTURE.md. The hub
picks it up automatically, including its portal, queue and rewards.
