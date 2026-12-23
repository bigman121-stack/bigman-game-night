-- ======================================================================
--  Experience: Game Night (universe 10792021325). IDs below are live.
--  MONETIZATION — the ONLY file you need to edit to start earning Robux.
--  1. Publish the place (File > Publish to Roblox).
--  2. Creator Dashboard > your experience > Monetization:
--       - create each Pass below, copy its ID into `id`
--       - create each Developer Product below, copy its ID into `id`
--  3. Re-publish. IDs left at 0 just show "Coming soon" in the shop.
--  Prices here are only what the shop UI displays — the real price is
--  whatever you set on the dashboard, so keep them in sync.
-- ======================================================================

local Monetization = {}

-- Game Passes (one-time purchase, permanent perks)
Monetization.Passes = {
	VIP = {
		id = 2132459972,
		name = "VIP",
		price = 299,
		icon = "👑",
		color = Color3.fromRGB(255, 190, 30),
		order = 1,
		perks = {
			"2x coins from every match",
			"2x daily rewards",
			"VIP Skybox + 200-coin chest every 4h",
			"Gold name + crown over your head",
			"Exclusive Neon card back",
		},
	},
	DoubleXP = {
		id = 2132334080,
		name = "2x XP",
		price = 149,
		icon = "⚡",
		color = Color3.fromRGB(60, 200, 255),
		order = 4,
		perks = { "Level up twice as fast", "Unlock titles sooner" },
	},
	Fireworks = {
		id = 2129108033,
		name = "Fireworks Launcher",
		price = 99,
		icon = "🎆",
		color = Color3.fromRGB(255, 80, 120),
		order = 2,
		perks = { "Launch fireworks anywhere in the hub", "Everyone sees your show!" },
	},
	NeonAura = {
		id = 2129156093,
		name = "Neon Aura",
		price = 129,
		icon = "🌟",
		color = Color3.fromRGB(170, 90, 255),
		order = 3,
		perks = { "Glowing sparkle aura around your avatar", "Shines in the hub for everyone to see" },
	},
	GoldenGun = {
		id = 2132519809,
		name = "Golden Gun",
		price = 199,
		icon = "🔫",
		color = Color3.fromRGB(230, 170, 30),
		order = 5,
		perks = { "Golden revolver skin in Deadeye Shootout", "Gold muzzle flash" },
		grants = { gunSkin = "golden" },
	},
	CrownToken = {
		id = 2128875869,
		name = "Royal Crown",
		price = 99,
		icon = "🎩",
		color = Color3.fromRGB(200, 60, 60),
		order = 6,
		perks = { "Crown token in Dash Home & Realty Rumble", "Galaxy dice" },
		grants = { token = "crown", dice = "galaxy" },
	},
	RainbowTrail = {
		id = 2130701829,
		name = "Rainbow Trail",
		price = 79,
		icon = "🌈",
		color = Color3.fromRGB(80, 200, 120),
		order = 7,
		perks = { "Rainbow trail in the hub" },
		grants = { trail = "rainbow" },
	},
}

-- Developer Products (consumable, can be bought repeatedly unless `once`).
-- The store works out each coin pack's "+% BONUS" from its coins per Robux
-- compared with the smallest pack, so the badges are always honest.
Monetization.Products = {
	-- One-time welcome bundle (the server refuses a second purchase).
	StarterPack = {
		id = 3749324898,
		name = "Starter Pack",
		price = 49,
		once = true,
		coins = 1500,
		spins = 3,
		items = { trail = "sparkle", title = "bigshot" },
		contents = { "1,500 coins", "3 Lucky Spins", "Sparkle trail", "Big Shot title" },
	},
	Coins500 = { id = 3749325009, name = "500 Coins", price = 49, coins = 500 },
	Coins1500 = { id = 3749325069, name = "1,500 Coins", price = 129, coins = 1500, badge = "POPULAR" },
	Coins5000 = { id = 3749325125, name = "5,000 Coins", price = 399, coins = 5000 },
	Coins12000 = { id = 3749325199, name = "12,000 Coins", price = 799, coins = 12000, badge = "BEST VALUE" },
	Spin1 = { id = 3749325250, name = "1 Lucky Spin", price = 25, spins = 1 },
	Spin5 = { id = 3749325296, name = "5 Lucky Spins", price = 99, spins = 5 },
	Spin12 = { id = 3749325359, name = "12 Lucky Spins", price = 199, spins = 12, badge = "BEST VALUE" },
	-- Shortcut for impatient players: tips/donation board in the hub.
	Tip = { id = 3749325424, name = "Tip the Dev", price = 10 },
}

-- Lucky Spin wheel. Roblox rules: paid random items must show odds — the
-- client shows these weights as percentages next to the wheel.
Monetization.SpinPrizes = {
	{ kind = "coins", amount = 50, weight = 35, label = "50 Coins", wheel = "50", sub = "COINS" },
	{ kind = "coins", amount = 150, weight = 25, label = "150 Coins", wheel = "150", sub = "COINS" },
	{ kind = "coins", amount = 500, weight = 10, label = "500 Coins", wheel = "500", sub = "COINS" },
	{ kind = "xp", amount = 200, weight = 15, label = "200 XP", wheel = "200", sub = "XP" },
	{ kind = "cosmetic", slot = "cardBack", item = "neon", weight = 5, label = "Neon Card Back", wheel = "NEON", sub = "CARD BACK" },
	{ kind = "cosmetic", slot = "trail", item = "rainbow", weight = 4, label = "Rainbow Trail", wheel = "RAINBOW", sub = "TRAIL" },
	{ kind = "cosmetic", slot = "title", item = "legend", weight = 3, label = "Legend Title", wheel = "LEGEND", sub = "TITLE" },
	{ kind = "coins", amount = 2500, weight = 3, label = "JACKPOT 2,500", wheel = "2,500", sub = "JACKPOT!" },
}

Monetization.FreeSpinHours = 20 -- one free spin every N hours

Monetization.VIPCoinMultiplier = 2
Monetization.DoubleXPMultiplier = 2

function Monetization.PassById(id: number)
	for key, p in pairs(Monetization.Passes) do
		if p.id == id and id ~= 0 then
			return key, p
		end
	end
	return nil, nil
end

function Monetization.ProductById(id: number)
	for key, p in pairs(Monetization.Products) do
		if p.id == id and id ~= 0 then
			return key, p
		end
	end
	return nil, nil
end

return Monetization
