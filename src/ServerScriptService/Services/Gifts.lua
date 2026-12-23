-- Free gifts from the owner, keyed by Roblox user ID. Server-only: this file
-- lives in ServerScriptService, so players can't read it.
--   passes    = true  -> every game pass perk, for as long as the entry exists
--   products  = {...} -> each listed product once, ever (saved on the profile
--                        under `giftsPaid[id]`; use a new `id` to gift again)
-- Only the owner decides who goes in here.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Monetization = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Monetization"))

local Gifts = {}

local EVERYTHING = {
	"StarterPack",
	"Coins500", "Coins1500", "Coins5000", "Coins12000",
	"Spin1", "Spin5", "Spin12",
}

-- The real list is private and is NOT in this repo. Publishing a build made
-- from this copy would take gifted passes away: ask the owner for it first.
-- Example: [userId] = { id = "gift-name", passes = true, products = EVERYTHING },
Gifts.List = {}

function Gifts.HasPass(userId: number, key: string): boolean
	local gift = Gifts.List[userId]
	return gift ~= nil and gift.passes == true and Monetization.Passes[key] ~= nil
end

-- Pays the one-time part into a loaded profile. Returns coins, spins when it
-- paid something, or nil when there is no gift or it was already paid.
function Gifts.Pay(userId: number, p): (number?, number?)
	local gift = Gifts.List[userId]
	if not gift or not gift.products or p.giftsPaid[gift.id] then
		return nil, nil
	end
	p.giftsPaid[gift.id] = true
	local coins, spins = 0, 0
	for _, key in ipairs(gift.products) do
		local product = Monetization.Products[key]
		if product then
			coins += product.coins or 0
			spins += product.spins or 0
			for slot, itemId in pairs(product.items or {}) do
				p.owned[slot] = p.owned[slot] or {}
				p.owned[slot][itemId] = true
				-- put it on only if they haven't picked something themselves
				if p.equipped[slot] == nil or p.equipped[slot] == "none" then
					p.equipped[slot] = itemId
				end
			end
			if product.once then
				p.bought[key] = true
			end
		end
	end
	p.coins += coins
	p.spins += spins
	return coins, spins
end

return Gifts
