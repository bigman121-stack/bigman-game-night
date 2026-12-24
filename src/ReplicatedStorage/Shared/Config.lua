-- Central game registry + economy tuning. Shared by server and client.
-- All game names, characters, places and card names here are ORIGINAL (no
-- trademarked board-game names) — see COPYRIGHT_NOTES.md.

local Config = {}

Config.GameName = "Game Night"

-- "What's new" screen: returning players see UpdateNotes once per Version, so
-- bump Version with every update worth telling them about.
Config.Version = "santa-heist-2026"
Config.UpdateTitle = "🎅 SANTA'S VISIT + PRESENT HEIST"
Config.UpdateNotes = {
	{ icon = "🎅", title = "Surprise Santa visits", text = "Santa flies over the lobby every 5 minutes dropping tons of free gifts! Everyone can grab each one — rare prizes have low odds (shown in the Santa menu)." },
	{ icon = "🦹", title = "New mode: Present Heist", text = "Steal presents from the village, rob rivals' sacks and raid sleighs. Whoever banks the most presents wins!" },
	{ icon = "🎁", title = "More free playtime gifts", text = "Free gifts in REWARDS now arrive much more often — 8 milestones starting after just 2 minutes of play, with Lucky Spins too." },
	{ icon = "❄️", title = "Winter Gift Hunt", text = "8 hidden presents around the lobby every day plus 6 limited winter items in the SHOP until 5 January." },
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

-- Surprise Santa visits in the main hub. Santa swoops in on his sleigh, drops a
-- shower of free parachute presents and leaves again. Every present can be
-- picked up ONCE PER PLAYER (just like the gift hunt), so big servers don't
-- starve anyone. Loot is weighted so most drops are small treats and the chance
-- of rare/exclusive items is low. All FREE — no Robux, no paid random items.
Config.Santa = {
	enabled = true,
	onlyDuringEvent = true, -- runs while the Winter Game Night event is live
	interval = 300, -- 5 minutes between visits (measured from visit start)
	firstDelay = 25, -- first visit of a fresh server (so Studio tests don't wait 5 min)
	warnBefore = 30, -- "Santa is coming" heads-up before each visit
	duration = 75, -- how long Santa stays circling and dropping presents
	dropCount = 54, -- total presents dropped per visit
	dropWindow = 52, -- seconds over which the presents fall
	maxPerPlayer = 30, -- max presents one player can collect per visit (anti-farm)
	giftLifetime = 70, -- seconds a landed gift stays (leftovers linger after he leaves)
	lingerAfter = 40, -- at least this long for uncollected gifts to stay after he leaves
	-- Verified clear floor positions (away from portals, stalls and props).
	dropSpots = {
		Vector3.new(0, 0, -22), Vector3.new(-25, 0, -12), Vector3.new(25, 0, -12),
		Vector3.new(-30, 0, 12), Vector3.new(30, 0, 12), Vector3.new(-22, 0, 30),
		Vector3.new(22, 0, 30), Vector3.new(-14, 0, -22), Vector3.new(14, 0, -22),
		Vector3.new(-62, 0, -8), Vector3.new(62, 0, -8), Vector3.new(-48, 0, 62),
		Vector3.new(48, 0, 62), Vector3.new(18, 0, 64), Vector3.new(0, 0, 60),
		Vector3.new(-34, 0, 42), Vector3.new(-60, 0, 100), Vector3.new(60, 0, 100),
		Vector3.new(0, 0, 112), Vector3.new(-24, 0, 104), Vector3.new(24, 0, 104),
		Vector3.new(-88, 0, 18), Vector3.new(88, 0, 18), Vector3.new(-92, 0, 62),
		Vector3.new(92, 0, 62), Vector3.new(-88, 0, -32), Vector3.new(88, 0, -32),
		Vector3.new(-80, 0, -52), Vector3.new(80, 0, -52), Vector3.new(-36, 0, -62),
		Vector3.new(36, 0, -62), Vector3.new(-105, 0, -62), Vector3.new(105, 0, -62),
		Vector3.new(-115, 0, 95), Vector3.new(115, 0, 95), Vector3.new(-115, 0, -110),
		Vector3.new(115, 0, -110),
	},
	-- Weights are integers out of 1000 (weight / 10 = exact % chance).
	-- rarity indexes Config.Rarities (1 COMMON .. 5 EXCLUSIVE).
	-- Chance of "something good" (rarity >= 4 or shop item drop) is deliberately low:
	--   Epic coin bag 1.4%, unowned shop item 0.4%, EXCLUSIVE cosmetic 0.2%.
	loot = {
		{ kind = "coins", amount = 15, weight = 380, rarity = 1, label = "15 Coins" },
		{ kind = "coins", amount = 30, weight = 260, rarity = 1, label = "30 Coins" },
		{ kind = "coins", amount = 60, weight = 140, rarity = 1, label = "60 Coins" },
		{ kind = "xp", amount = 40, weight = 100, rarity = 1, label = "40 XP" },
		{ kind = "coins", amount = 150, weight = 70, rarity = 2, label = "150 Coins" },
		{ kind = "spins", amount = 1, weight = 30, rarity = 2, label = "1 Lucky Spin" },
		{ kind = "coins", amount = 400, weight = 14, rarity = 3, label = "400 Coins" },
		{ kind = "pool", pool = "coin", weight = 4, rarity = 3, label = "Shop Cosmetic (unowned)" },
		{ kind = "pool", pool = "exclusive", weight = 2, rarity = 5, label = "EXCLUSIVE Cosmetic!" },
	},
	-- The "exclusive" pool: normally Robux-only cosmetics, unowned only.
	exclusiveItems = {
		{ slot = "trail", id = "rainbow" },
		{ slot = "cardBack", id = "neon" },
		{ slot = "title", id = "legend" },
		{ slot = "title", id = "bigshot" },
		{ slot = "gunSkin", id = "golden" },
		{ slot = "dice", id = "galaxy" },
		{ slot = "token", id = "crown" },
	},
}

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
	{
		id = "presentheist",
		name = "Present Heist",
		tagline = "Steal presents, raid sleighs. Most loot wins!",
		color = Color3.fromRGB(20, 184, 166),
		icon = "🦹",
		serverModule = "PresentHeist",
		clientModule = "PresentHeistClient",
		minHumans = 1,
		maxPlayers = 6,
		botFill = true,
		countdown = 12,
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
