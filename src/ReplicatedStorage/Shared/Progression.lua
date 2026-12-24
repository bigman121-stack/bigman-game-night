-- Reasons to come back: daily quests, free playtime gifts, level rewards,
-- first-match bonuses, and the "how to play" cards. Tuning only — the server
-- logic is ServerScriptService/Services/ProgressService.lua and the menus are
-- StarterPlayerScripts/Hub/*.lua. Everything here is FREE to earn.

local Config = require(script.Parent:WaitForChild("Config"))

local P = {}

P.FirstEverBonus = 250 -- coins for finishing your very first match
P.FirstTodayBonus = 100 -- coins for the first match you finish each day
P.AllQuestsSpins = 1 -- Lucky Spins for finishing all three daily quests

-- A reward is { coins=, xp=, spins=, item={slot=,id=} } (any mix).
function P.RewardText(r): string
	local bits = {}
	if r.coins then
		table.insert(bits, ("%d coins"):format(r.coins))
	end
	if r.xp then
		table.insert(bits, ("%d XP"):format(r.xp))
	end
	if r.spins then
		table.insert(bits, r.spins == 1 and "1 Lucky Spin" or ("%d Lucky Spins"):format(r.spins))
	end
	if r.item then
		local item = Config.GetCosmetic(r.item.slot, r.item.id)
		table.insert(bits, item and item.name or "New item")
	end
	return table.concat(bits, " + ")
end

-- ------------------------------------------------------------ playtime gifts
-- Minutes played TODAY (lobby + matches, all servers), resets 00:00 UTC.
P.Gifts = {
	{ minutes = 2, coins = 60 },
	{ minutes = 5, coins = 90, xp = 40 },
	{ minutes = 8, spins = 1 },
	{ minutes = 12, coins = 120 },
	{ minutes = 16, coins = 90, spins = 1 },
	{ minutes = 22, coins = 180, xp = 60 },
	{ minutes = 30, spins = 2 },
	{ minutes = 40, coins = 350, xp = 150 },
}

-- ------------------------------------------------------------ level rewards
-- Items here are `levelOnly` in Config.Cosmetics: they can't be bought.
P.Levels = {
	{ level = 2, coins = 100 },
	{ level = 3, spins = 1 },
	{ level = 4, item = { slot = "title", id = "regular" } },
	{ level = 5, item = { slot = "dice", id = "mint" } },
	{ level = 6, coins = 250 },
	{ level = 7, spins = 2 },
	{ level = 8, item = { slot = "cardBack", id = "bubblegum" } },
	{ level = 10, item = { slot = "trail", id = "party" } },
	{ level = 12, item = { slot = "title", id = "partystarter" } },
	{ level = 14, coins = 600 },
	{ level = 16, item = { slot = "gunSkin", id = "cobalt" } },
	{ level = 18, spins = 3 },
	{ level = 20, item = { slot = "chessSet", id = "jade" } },
	{ level = 23, coins = 1000 },
	{ level = 26, item = { slot = "trail", id = "eclipse" } },
	{ level = 30, item = { slot = "title", id = "halloffame" } },
}

-- ------------------------------------------------------------ daily quests
-- kinds: play | game | tophalf | win | different | coin
local EASY = {
	{ id = "play2", kind = "play", goal = 2, text = "Finish 2 matches", coins = 75, xp = 50 },
	{ id = "coin8", kind = "coin", goal = 8, text = "Grab 8 coins in the lobby", coins = 60, xp = 40 },
	{ id = "play3", kind = "play", goal = 3, text = "Finish 3 matches", coins = 90, xp = 60 },
}
local HARD = {
	{ id = "win1", kind = "win", goal = 1, text = "Win a match", coins = 150, xp = 100 },
	{ id = "top2", kind = "tophalf", goal = 2, text = "Finish in the top half twice", coins = 130, xp = 90 },
	{ id = "diff3", kind = "different", goal = 3, text = "Play 3 different games", coins = 140, xp = 90 },
}

-- Three quests per player per day: one easy, one "play this game", one harder.
function P.RollQuests(userId: number, day: number)
	local rng = Random.new((userId % 1000003) * 31 + day * 7919)
	local quick = {}
	for _, g in ipairs(Config.Games) do
		if P.HowTo[g.id] and P.HowTo[g.id].minutes <= 8 then
			table.insert(quick, g)
		end
	end
	local g = quick[rng:NextInteger(1, #quick)]
	local function fresh(q)
		local c = table.clone(q)
		c.progress = 0
		c.claimed = false
		return c
	end
	return {
		fresh(EASY[rng:NextInteger(1, #EASY)]),
		fresh({ id = "game_" .. g.id, kind = "game", game = g.id, goal = 1, text = "Play " .. g.name, coins = 100, xp = 60 }),
		fresh(HARD[rng:NextInteger(1, #HARD)]),
	}
end

-- ------------------------------------------------------------ how to play
-- minutes: rough length. quick = good for Quick Play and first-timers.
P.HowTo = {
	trivia = {
		minutes = 5, level = "Easy", quick = true,
		steps = { "Read the question on the big screen", "Tap an answer fast — quicker is worth more points", "Use your power-up once when it helps most" },
		keys = "Keys 1-4 or tap the answers",
	},
	stackattack = {
		minutes = 3, level = "Easy", quick = true,
		steps = { "Your crane swings over the tower", "Drop the block when it lines up with the middle", "Knock the tower over and you lose a point" },
		keys = "SPACE or DROP to release  •  A / D to steer",
	},
	colorcrash = {
		minutes = 6, level = "Easy", quick = true,
		steps = { "Play a card with the same colour or number", "Can't play? Draw a card", "Down to one card? Hit CRASH before you get caught" },
		keys = "Click or tap a card to play it",
	},
	deadeye = {
		minutes = 5, level = "Medium", quick = true,
		steps = { "Wait for DRAW! and then open fire", "Hide behind cover and reload when you're empty", "Last cowboy standing takes the round — best of 3" },
		keys = "Mouse aim + shoot  •  R reload  •  F roll  •  Q Deadeye",
	},
	hidegarden = {
		minutes = 4, level = "Easy", quick = true,
		steps = { "One seeker, everyone else hides as a garden prop", "Hiders: pick a prop, then stand very still", "Seeker: click the props that look wrong before time runs out" },
		keys = "Hide: 1-6 pick prop, F freeze  •  Seek: click or E to tag",
	},
	ludo = {
		minutes = 12, level = "Easy",
		steps = { "Roll a 6 to bring a pawn out of base", "Land on a rival to bonk them back to the start", "Get all four pawns home first" },
		keys = "SPACE to roll  •  click a glowing pawn to move",
	},
	manor = {
		minutes = 12, level = "Medium",
		steps = { "Walk into a room and make a suggestion", "Others secretly show you cards that rule things out", "Sure who, what and where? Accuse in the Grand Hall" },
		keys = "WASD to walk  •  M map  •  N notebook",
	},
	chess = {
		minutes = 10, level = "Hard",
		steps = { "Click a piece to see where it can move", "Click a glowing square to go there", "Trap the enemy king to win — watch your clock" },
		keys = "Click to move  •  C changes the camera",
	},
	realty = {
		minutes = 18, level = "Medium",
		steps = { "Roll, move and buy the places you land on", "Own a full colour set to build and charge more rent", "Stay out of debt — last one with money wins" },
		keys = "Use the buttons at the bottom of the screen",
	},
	presentheist = {
		minutes = 4, level = "Easy", quick = true,
		steps = { "Grab presents from the snowy village — gold ones are worth 3", "Carry them to YOUR sleigh ring to bank them safely", "Rob rivals' sacks or raid their sleighs — most banked wins!" },
		keys = "E or STEAL button to rob  •  Q or DASH button to dash",
	},
}

function P.LengthText(gameId: string): string
	local h = P.HowTo[gameId]
	return h and ("⏱ ~%d min  •  %s"):format(h.minutes, h.level) or ""
end

return P
