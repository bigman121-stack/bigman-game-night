-- Central game registry + economy tuning. Shared by server and client.
-- All game names, characters, places and card names here are ORIGINAL (no
-- trademarked board-game names) — see COPYRIGHT_NOTES.md.

local Config = {}

Config.GameName = "Game Night"

-- "What's new" screen: returning players see UpdateNotes once per Version, so
-- bump Version with every update worth telling them about.
Config.Version = "winter-2026"
Config.UpdateTitle = "❄️ WINTER GAME NIGHT"
Config.UpdateNotes = {
	{ icon = "🎁", title = "Gift Hunt", text = "8 presents are hidden around the lobby every day. 25 coins each. Find all 8 for +200 coins and the Snow Scout title." },
	{ icon = "❄️", title = "Limited winter items", text = "Six new items in the SHOP until 5 January. Buy them with coins and keep them forever." },
	{ icon = "⛄", title = "Snowy lobby", text = "Giant tree, snowmen and falling snow all over the plaza." },
	{ icon = "🎯", title = "Daily quests and free gifts", text = "Three new quests every day, free gifts for playing, and rewards as you level up." },
}

-- Seasonal event. Everything tagged `event = true` below only sells (and the
-- hub only dresses up) until endsAt. Owned items are kept forever.
Config.Event = {
	name = "Winter Game Night",
	endsAt = 1799193600, -- 6 Jan 2027 00:00 UTC
	endsText = "Until 5 Jan",
	giftsPerDay = 8,
	giftCoins = 25,
	allGiftsCoins = 200,
	allGiftsTitle = "snowscout",
}

function Config.EventActive(now: number): boolean
	return now < Config.Event.endsAt
end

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
		icon = "♟️",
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
		id = "trivia",
		name = "Trivia Showdown",
		tagline = "Buzz in fast. Quick answers score big.",
		color = Color3.fromRGB(14, 165, 233),
		icon = "❓",
		serverModule = "Trivia",
		clientModule = "TriviaClient",
		minHumans = 1,
		maxPlayers = 6,
		botFill = true,
		countdown = 10,
	},
	{
		id = "hidegarden",
		name = "Hide & Seek Garden",
		tagline = "Disguise as a garden prop. Seekers hunt you down.",
		color = Color3.fromRGB(132, 204, 22),
		icon = "🌿",
		serverModule = "HideGarden",
		clientModule = "HideGardenClient",
		minHumans = 1, -- bots hide when nobody else is around
		maxPlayers = 6,
		botFill = true,
		countdown = 15,
	},
	{
		id = "stackattack",
		name = "Stack Attack",
		tagline = "Stack blocks as high as you can without toppling the tower.",
		color = Color3.fromRGB(244, 114, 182),
		icon = "🧱",
		serverModule = "StackAttack",
		clientModule = "StackAttackClient",
		minHumans = 1,
		maxPlayers = 4,
		botFill = true,
		countdown = 10,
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
	placeCoins = { 100, 70, 50, 40, 30, 25 },
	placeXP = { 120, 80, 60, 45, 40, 35 },
	vsBotMultiplier = 0.75, -- rewards scaled when every opponent was a bot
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
-- come from game passes / spin wheel. levelOnly = N items are free rewards for
-- reaching level N (Shared/Progression.lua) and can never be bought. Games read the equipped id of a seat via
-- ctx.getCosmetic(seat, slot) and look up colors here.
Config.Cosmetics = {
	cardBack = {
		{ id = "classic", name = "Classic Red", price = 0, color = Color3.fromRGB(200, 40, 40) },
		{ id = "midnight", name = "Midnight", price = 500, color = Color3.fromRGB(20, 24, 60) },
		{ id = "sunset", name = "Sunset Fade", price = 1200, color = Color3.fromRGB(255, 120, 60), color2 = Color3.fromRGB(200, 40, 140) },
		{ id = "gold", name = "Gold Foil", price = 2500, color = Color3.fromRGB(230, 180, 40) },
		{ id = "aurora", name = "Aurora", price = 4000, color = Color3.fromRGB(60, 255, 170), color2 = Color3.fromRGB(110, 60, 255) },
		{ id = "neon", name = "Neon Wave", price = 0, color = Color3.fromRGB(0, 255, 200), robuxOnly = true },
		{ id = "bubblegum", name = "Bubblegum", price = 0, levelOnly = 8, color = Color3.fromRGB(255, 150, 205), color2 = Color3.fromRGB(150, 120, 255) },
	},
	dice = {
		{ id = "white", name = "Ivory", price = 0, color = Color3.fromRGB(245, 245, 240) },
		{ id = "ruby", name = "Ruby", price = 400, color = Color3.fromRGB(180, 20, 50) },
		{ id = "emerald", name = "Emerald", price = 400, color = Color3.fromRGB(20, 160, 80) },
		{ id = "lava", name = "Lava Rock", price = 1500, color = Color3.fromRGB(255, 80, 0), color2 = Color3.fromRGB(60, 20, 10) },
		{ id = "galaxy", name = "Galaxy", price = 0, color = Color3.fromRGB(90, 40, 200), robuxOnly = true },
		{ id = "mint", name = "Fresh Mint", price = 0, levelOnly = 5, color = Color3.fromRGB(140, 240, 200) },
	},
	chessSet = {
		{ id = "classic", name = "Marble", price = 0, color = Color3.fromRGB(240, 240, 235), color2 = Color3.fromRGB(35, 35, 40) },
		{ id = "wood", name = "Oak & Walnut", price = 800, color = Color3.fromRGB(222, 184, 135), color2 = Color3.fromRGB(92, 51, 23) },
		{ id = "crystal", name = "Crystal", price = 3000, color = Color3.fromRGB(180, 230, 255), color2 = Color3.fromRGB(120, 60, 200) },
		{ id = "jade", name = "Jade & Onyx", price = 0, levelOnly = 20, color = Color3.fromRGB(120, 215, 160), color2 = Color3.fromRGB(25, 30, 40) },
	},
	gunSkin = {
		{ id = "iron", name = "Iron", price = 0, color = Color3.fromRGB(90, 90, 95) },
		{ id = "brass", name = "Brass", price = 600, color = Color3.fromRGB(200, 160, 60) },
		{ id = "bone", name = "Bone Grip", price = 1200, color = Color3.fromRGB(235, 225, 200) },
		{ id = "golden", name = "Golden Gun", price = 0, color = Color3.fromRGB(255, 200, 0), robuxOnly = true },
		{ id = "cobalt", name = "Cobalt", price = 0, levelOnly = 16, color = Color3.fromRGB(50, 90, 220) },
	},
	token = { -- board token / pawn colour accent + hat for Dash Home and Realty
		{ id = "pawn", name = "Pawn", price = 0, color = Color3.fromRGB(255, 255, 255) },
		{ id = "tophat", name = "Top Hat", price = 700, color = Color3.fromRGB(30, 30, 30) },
		{ id = "crown", name = "Crown", price = 0, color = Color3.fromRGB(255, 215, 0), robuxOnly = true },
	},
	trail = {
		{ id = "none", name = "None", price = 0, color = Color3.fromRGB(255, 255, 255) },
		{ id = "sparkle", name = "Sparkle", price = 1000, color = Color3.fromRGB(255, 240, 150) },
		{ id = "ice", name = "Frostbite", price = 1500, color = Color3.fromRGB(150, 230, 255), color2 = Color3.fromRGB(40, 120, 255) },
		{ id = "fire", name = "Fire", price = 2000, color = Color3.fromRGB(255, 90, 20), color2 = Color3.fromRGB(255, 220, 40) },
		{ id = "toxic", name = "Toxic Slime", price = 2500, color = Color3.fromRGB(120, 255, 40), color2 = Color3.fromRGB(20, 120, 20) },
		{ id = "galaxy", name = "Galaxy Swirl", price = 5000, color = Color3.fromRGB(150, 60, 255), color2 = Color3.fromRGB(255, 80, 200) },
		{ id = "rainbow", name = "Rainbow", price = 0, color = Color3.fromRGB(255, 0, 200), robuxOnly = true },
		{ id = "party", name = "Party Streamer", price = 0, levelOnly = 10, color = Color3.fromRGB(255, 210, 70), color2 = Color3.fromRGB(70, 200, 255) },
		{ id = "eclipse", name = "Eclipse", price = 0, levelOnly = 26, color = Color3.fromRGB(255, 140, 40), color2 = Color3.fromRGB(40, 20, 80) },
	},
	title = {
		{ id = "none", name = "No Title", price = 0 },
		{ id = "rookie", name = "Rookie", price = 0 },
		{ id = "nightowl", name = "Night Owl", price = 800 },
		{ id = "dicemaster", name = "Dice Master", price = 1200 },
		{ id = "shark", name = "Card Shark", price = 1500 },
		{ id = "tycoon", name = "Tycoon", price = 2500 },
		{ id = "detective", name = "Ace Detective", price = 2500 },
		{ id = "royalty", name = "Game Night Royalty", price = 7500 },
		{ id = "bigshot", name = "Big Shot", price = 0, robuxOnly = true },
		{ id = "legend", name = "Game Night Legend", price = 0, robuxOnly = true },
		{ id = "regular", name = "The Regular", price = 0, levelOnly = 4 },
		{ id = "partystarter", name = "Party Starter", price = 0, levelOnly = 12 },
		{ id = "halloffame", name = "Hall of Famer", price = 0, levelOnly = 30 },
	},
}

-- Winter event items (kept at the end of each list: bots only pick from the
-- first three). eventReward = earned from the gift hunt, never sold.
do
	local function add(slot: string, item)
		item.event = true
		table.insert(Config.Cosmetics[slot], item)
	end
	add("cardBack", { id = "frostbite", name = "Frostbite Cards", price = 750, color = Color3.fromRGB(125, 211, 252) })
	add("dice", { id = "peppermint", name = "Peppermint", price = 600, color = Color3.fromRGB(255, 120, 135) })
	add("chessSet", { id = "icecocoa", name = "Ice & Cocoa", price = 1500, color = Color3.fromRGB(190, 235, 255), color2 = Color3.fromRGB(84, 48, 32) })
	add("gunSkin", { id = "icicle", name = "Icicle", price = 900, color = Color3.fromRGB(165, 225, 255) })
	add("trail", { id = "snowfall", name = "Snowfall", price = 1200, color = Color3.fromRGB(225, 245, 255) })
	add("title", { id = "snowday", name = "Snow Day Champ", price = 1000 })
	add("title", { id = "snowscout", name = "Snow Scout", price = 0, eventReward = true })
end

-- Rarity is worked out from the coin price so every item gets a tier.
Config.Rarities = {
	{ name = "COMMON", color = Color3.fromRGB(170, 170, 190) },
	{ name = "RARE", color = Color3.fromRGB(60, 150, 255) },
	{ name = "EPIC", color = Color3.fromRGB(180, 80, 255) },
	{ name = "LEGENDARY", color = Color3.fromRGB(255, 190, 30) },
	{ name = "EXCLUSIVE", color = Color3.fromRGB(255, 70, 160) },
}

function Config.RarityOf(item)
	if item.levelOnly then
		return item.levelOnly >= 20 and Config.Rarities[4] or item.levelOnly >= 10 and Config.Rarities[3] or Config.Rarities[2]
	elseif item.robuxOnly or item.eventReward then
		return Config.Rarities[5]
	elseif item.price >= 2500 then
		return Config.Rarities[4]
	elseif item.price >= 1200 then
		return Config.Rarities[3]
	elseif item.price > 0 then
		return Config.Rarities[2]
	end
	return Config.Rarities[1]
end

-- Deal of the Day: one coin item at a real discount, the same for everyone,
-- changing at 00:00 UTC. Server and client both call this with os.time().
Config.DealDiscount = 0.35
function Config.DailyDeal(unixTime: number)
	local pool = {}
	for slot, list in pairs(Config.Cosmetics) do
		for _, item in ipairs(list) do
			if item.price >= 500 and not item.robuxOnly and not item.event then
				table.insert(pool, { slot = slot, item = item })
			end
		end
	end
	table.sort(pool, function(a, b)
		return a.slot .. a.item.id < b.slot .. b.item.id
	end)
	local day = unixTime // 86400
	local pick = pool[(day * 7919) % #pool + 1]
	local price = math.floor(pick.item.price * (1 - Config.DealDiscount) / 10) * 10
	return pick.slot, pick.item, price, (day + 1) * 86400 - unixTime
end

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
