-- Central game registry + economy tuning. Shared by server and client.
-- All game names, characters, places and card names here are ORIGINAL (no
-- trademarked board-game names) — see COPYRIGHT_NOTES.md.

local Config = {}

Config.GameName = "Bigman Game Night"

-- Each entry: a queueable mode in the hub.
--   serverModule / clientModule: module names under ServerScriptService.Games
--   and StarterPlayerScripts.Games.
--   minHumans: humans needed before the countdown starts.
--   maxPlayers: seats at the table (bots fill empty seats if botFill).
Config.Games = {
	{
		id = "deadeye",
		name = "Deadeye Shootout",
		tagline = "Outdraw. Take cover. Last cowboy standing.",
		color = Color3.fromRGB(245, 158, 11),
		icon = "🤠",
		serverModule = "DeadEye",
		clientModule = "DeadEyeClient",
		minHumans = 1,
		maxPlayers = 4,
		botFill = true,
		countdown = 12,
	},
	{
		id = "colorcrash",
		name = "Color Crash",
		tagline = "Match colours, stack +2s, shout CRASH!",
		color = Color3.fromRGB(239, 68, 68),
		icon = "🃏",
		serverModule = "ColorCrash",
		clientModule = "ColorCrashClient",
		minHumans = 1,
		maxPlayers = 4,
		botFill = true,
		countdown = 12,
	},
	{
		id = "ludo",
		name = "Dash Home",
		tagline = "Roll, race and bonk your mates back to base.",
		color = Color3.fromRGB(34, 197, 94),
		icon = "🎲",
		serverModule = "Ludo",
		clientModule = "LudoClient",
		minHumans = 1,
		maxPlayers = 4,
		botFill = true,
		countdown = 12,
	},
	{
		id = "chess",
		name = "Giant Chess",
		tagline = "Command life-size pieces on a giant board.",
		color = Color3.fromRGB(148, 163, 184),
		icon = "♞",
		serverModule = "Chess",
		clientModule = "ChessClient",
		minHumans = 1,
		maxPlayers = 2,
		botFill = true,
		countdown = 10,
	},
	{
		id = "manor",
		name = "Mystery at Mallow Manor",
		tagline = "Search the mansion. Question suspects. Solve it first.",
		color = Color3.fromRGB(168, 85, 247),
		icon = "🔍",
		serverModule = "Manor",
		clientModule = "ManorClient",
		minHumans = 1,
		maxPlayers = 6,
		botFill = true,
		countdown = 15,
	},
	{
		id = "realty",
		name = "Realty Rumble",
		tagline = "Buy the block, build towers, bankrupt your friends.",
		color = Color3.fromRGB(59, 130, 246),
		icon = "🏙️",
		serverModule = "Realty",
		clientModule = "RealtyClient",
		minHumans = 1,
		maxPlayers = 4,
		botFill = true,
		countdown = 15,
	},
}

function Config.GetGame(id: string)
	for _, g in ipairs(Config.Games) do
		if g.id == id then
			return g
		end
	end
	return nil
end

-- Economy ------------------------------------------------------------------
Config.Rewards = {
	-- coins by finishing place (index = place). Last place still gets something.
	placeCoins = { 100, 60, 40, 25, 20, 15 },
	placeXP = { 120, 80, 60, 45, 40, 35 },
	vsBotMultiplier = 0.5, -- rewards scaled when every opponent was a bot
	dailyStreak = { 50, 75, 100, 150, 200, 300, 500 }, -- day 7 = jackpot, then loops
	startingCoins = 250,
}

-- XP needed to go from level L to L+1
function Config.XPForLevel(level: number): number
	return 100 + (level - 1) * 40
end

Config.BotNames = {
	"Rusty Bot", "Captain Byte", "Dicey Dee", "Lucky Lou", "Sir Clank", "Pixel Pete",
	"Gizmo Gail", "Turbo Tim", "Madame Meeple", "Robo Rita", "Clanky Kate", "Beep Boop Bob",
}

-- Cosmetics -----------------------------------------------------------------
-- slot -> list of items. price in coins (0 = default/free). robuxOnly items
-- come from game passes / spin wheel. Games read the equipped id of a seat via
-- ctx.getCosmetic(seat, slot) and look up colors here.
Config.Cosmetics = {
	cardBack = {
		{ id = "classic", name = "Classic Red", price = 0, color = Color3.fromRGB(200, 40, 40) },
		{ id = "midnight", name = "Midnight", price = 500, color = Color3.fromRGB(20, 24, 60) },
		{ id = "gold", name = "Gold Foil", price = 2500, color = Color3.fromRGB(230, 180, 40) },
		{ id = "neon", name = "Neon Wave", price = 0, color = Color3.fromRGB(0, 255, 200), robuxOnly = true },
	},
	dice = {
		{ id = "white", name = "Ivory", price = 0, color = Color3.fromRGB(245, 245, 240) },
		{ id = "ruby", name = "Ruby", price = 400, color = Color3.fromRGB(180, 20, 50) },
		{ id = "emerald", name = "Emerald", price = 400, color = Color3.fromRGB(20, 160, 80) },
		{ id = "galaxy", name = "Galaxy", price = 0, color = Color3.fromRGB(90, 40, 200), robuxOnly = true },
	},
	chessSet = {
		{ id = "classic", name = "Marble", price = 0, color = Color3.fromRGB(240, 240, 235), color2 = Color3.fromRGB(35, 35, 40) },
		{ id = "wood", name = "Oak & Walnut", price = 800, color = Color3.fromRGB(222, 184, 135), color2 = Color3.fromRGB(92, 51, 23) },
		{ id = "crystal", name = "Crystal", price = 3000, color = Color3.fromRGB(180, 230, 255), color2 = Color3.fromRGB(120, 60, 200) },
	},
	gunSkin = {
		{ id = "iron", name = "Iron", price = 0, color = Color3.fromRGB(90, 90, 95) },
		{ id = "brass", name = "Brass", price = 600, color = Color3.fromRGB(200, 160, 60) },
		{ id = "bone", name = "Bone Grip", price = 1200, color = Color3.fromRGB(235, 225, 200) },
		{ id = "golden", name = "Golden Gun", price = 0, color = Color3.fromRGB(255, 200, 0), robuxOnly = true },
	},
	token = { -- board token / pawn colour accent + hat for Dash Home and Realty
		{ id = "pawn", name = "Pawn", price = 0, color = Color3.fromRGB(255, 255, 255) },
		{ id = "tophat", name = "Top Hat", price = 700, color = Color3.fromRGB(30, 30, 30) },
		{ id = "crown", name = "Crown", price = 0, color = Color3.fromRGB(255, 215, 0), robuxOnly = true },
	},
	trail = {
		{ id = "none", name = "None", price = 0, color = Color3.fromRGB(255, 255, 255) },
		{ id = "sparkle", name = "Sparkle", price = 1000, color = Color3.fromRGB(255, 240, 150) },
		{ id = "fire", name = "Fire", price = 2000, color = Color3.fromRGB(255, 90, 20) },
		{ id = "rainbow", name = "Rainbow", price = 0, color = Color3.fromRGB(255, 0, 200), robuxOnly = true },
	},
	title = {
		{ id = "none", name = "No Title", price = 0 },
		{ id = "rookie", name = "Rookie", price = 0 },
		{ id = "shark", name = "Card Shark", price = 1500 },
		{ id = "tycoon", name = "Tycoon", price = 2500 },
		{ id = "detective", name = "Ace Detective", price = 2500 },
		{ id = "legend", name = "Game Night Legend", price = 0, robuxOnly = true },
	},
}

Config.DefaultEquipped = {
	cardBack = "classic",
	dice = "white",
	chessSet = "classic",
	gunSkin = "iron",
	token = "pawn",
	trail = "none",
	title = "rookie",
}

function Config.GetCosmetic(slot: string, id: string)
	local list = Config.Cosmetics[slot]
	if not list then
		return nil
	end
	for _, item in ipairs(list) do
		if item.id == id then
			return item
		end
	end
	return list[1]
end

-- Seat colours used by every board game (seat 1..6)
Config.SeatColors = {
	Color3.fromRGB(239, 68, 68), -- red
	Color3.fromRGB(59, 130, 246), -- blue
	Color3.fromRGB(34, 197, 94), -- green
	Color3.fromRGB(250, 204, 21), -- yellow
	Color3.fromRGB(168, 85, 247), -- purple
	Color3.fromRGB(249, 115, 22), -- orange
}
Config.SeatColorNames = { "Red", "Blue", "Green", "Yellow", "Purple", "Orange" }

-- Where arenas live. Each running match gets its own slot far from the hub.
Config.ArenaOrigin = Vector3.new(0, 0, 3000)
Config.ArenaSpacing = 900
Config.MaxArenas = 24

return Config
