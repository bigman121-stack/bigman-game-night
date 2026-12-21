-- ======================================================================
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
		id = 0,
		name = "VIP",
		price = 299,
		perks = { "2x coins from every match", "Gold name + VIP tag", "VIP lounge in the hub", "Exclusive Neon card back" },
	},
	DoubleXP = {
		id = 0,
		name = "2x XP",
		price = 149,
		perks = { "Level up twice as fast", "Unlock titles sooner" },
	},
	GoldenGun = {
		id = 0,
		name = "Golden Gun",
		price = 199,
		perks = { "Golden revolver skin in Deadeye Shootout", "Gold muzzle flash" },
		grants = { gunSkin = "golden" },
	},
	CrownToken = {
		id = 0,
		name = "Royal Crown",
		price = 99,
		perks = { "Crown token in Dash Home & Realty Rumble", "Galaxy dice" },
		grants = { token = "crown", dice = "galaxy" },
	},
	RainbowTrail = {
		id = 0,
		name = "Rainbow Trail",
		price = 79,
		perks = { "Rainbow trail in the hub" },
		grants = { trail = "rainbow" },
	},
}

-- Developer Products (consumable, can be bought repeatedly)
Monetization.Products = {
	Coins500 = { id = 0, name = "500 Coins", price = 49, coins = 500 },
	Coins1500 = { id = 0, name = "1,500 Coins", price = 129, coins = 1500, badge = "POPULAR" },
	Coins5000 = { id = 0, name = "5,000 Coins", price = 399, coins = 5000, badge = "BEST VALUE" },
	Spin1 = { id = 0, name = "1 Lucky Spin", price = 25, spins = 1 },
	Spin5 = { id = 0, name = "5 Lucky Spins", price = 99, spins = 5 },
	-- Shortcut for impatient players: tips/donation board in the hub.
	Tip = { id = 0, name = "Tip the Dev", price = 10 },
}

-- Lucky Spin wheel. Roblox rules: paid random items must show odds — the
-- client shows these weights as percentages next to the wheel.
Monetization.SpinPrizes = {
	{ kind = "coins", amount = 50, weight = 35, label = "50 Coins" },
	{ kind = "coins", amount = 150, weight = 25, label = "150 Coins" },
	{ kind = "coins", amount = 500, weight = 10, label = "500 Coins" },
	{ kind = "xp", amount = 200, weight = 15, label = "200 XP" },
	{ kind = "cosmetic", slot = "cardBack", item = "neon", weight = 5, label = "Neon Card Back" },
	{ kind = "cosmetic", slot = "trail", item = "rainbow", weight = 4, label = "Rainbow Trail" },
	{ kind = "cosmetic", slot = "title", item = "legend", weight = 3, label = "Legend Title" },
	{ kind = "coins", amount = 2500, weight = 3, label = "JACKPOT 2,500" },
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
