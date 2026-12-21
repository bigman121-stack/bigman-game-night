-- Monetization + economy endpoints:
--   Robux: game passes (PromptGamePassPurchaseFinished) and developer products
--   (ProcessReceipt, idempotent via a receipts DataStore).
--   Coins: cosmetic shop buy/equip, daily streak reward, lucky spin wheel.

local Players = game:GetService("Players")
local MarketplaceService = game:GetService("MarketplaceService")
local DataStoreService = game:GetService("DataStoreService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Monetization = require(Shared:WaitForChild("Monetization"))
local Net = require(Shared:WaitForChild("Net"))

local ShopService = {}
local DataService

local receiptStore: DataStore? = nil
pcall(function()
	receiptStore = DataStoreService:GetDataStore("GameNightReceipts_v1")
end)

local function toast(player: Player, text: string, kind: string?)
	Net.Get("HubEvent"):FireClient(player, "Toast", { text = text, kind = kind or "info" })
end

local function grantProduct(player: Player, key: string, product)
	if product.coins then
		DataService.AddCoins(player, product.coins)
		toast(player, ("+%d coins! Thanks for the support 💛"):format(product.coins), "good")
	end
	if product.spins then
		local p = DataService.Get(player)
		p.spins += product.spins
		toast(player, ("+%d Lucky Spin%s!"):format(product.spins, product.spins > 1 and "s" or ""), "good")
	end
	if key == "Tip" then
		toast(player, "You legend. Thanks for the tip! 🙏", "good")
	end
	DataService.Push(player)
end

local function processReceipt(receiptInfo)
	local player = Players:GetPlayerByUserId(receiptInfo.PlayerId)
	if not player or not DataService.Get(player) then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	local key, product = Monetization.ProductById(receiptInfo.ProductId)
	if not key then
		warn("[ShopService] unknown product", receiptInfo.ProductId)
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	-- Idempotency: never grant the same purchase twice.
	if receiptStore then
		local already = false
		local ok = pcall(function()
			(receiptStore :: DataStore):UpdateAsync(receiptInfo.PurchaseId, function(old)
				if old then
					already = true
					return nil
				end
				return true
			end)
		end)
		if not ok then
			return Enum.ProductPurchaseDecision.NotProcessedYet
		end
		if already then
			return Enum.ProductPurchaseDecision.PurchaseGranted
		end
	end
	grantProduct(player, key, product)
	DataService.Save(player)
	return Enum.ProductPurchaseDecision.PurchaseGranted
end

local function rollSpin()
	local total = 0
	for _, prize in ipairs(Monetization.SpinPrizes) do
		total += prize.weight
	end
	local r = math.random() * total
	for i, prize in ipairs(Monetization.SpinPrizes) do
		r -= prize.weight
		if r <= 0 then
			return i, prize
		end
	end
	return #Monetization.SpinPrizes, Monetization.SpinPrizes[#Monetization.SpinPrizes]
end

local handlers = {}

function handlers.BuyCosmetic(player: Player, data)
	if type(data) ~= "table" or type(data.slot) ~= "string" or type(data.id) ~= "string" then
		return { ok = false }
	end
	local list = Config.Cosmetics[data.slot]
	if not list then
		return { ok = false }
	end
	local item
	for _, it in ipairs(list) do
		if it.id == data.id then
			item = it
		end
	end
	if not item or item.robuxOnly then
		return { ok = false, msg = "Not for sale with coins" }
	end
	if DataService.Owns(player, data.slot, data.id) then
		return { ok = false, msg = "Already owned" }
	end
	local p = DataService.Get(player)
	if p.coins < item.price then
		return { ok = false, msg = "Not enough coins" }
	end
	DataService.AddCoins(player, -item.price)
	DataService.GiveItem(player, data.slot, data.id)
	DataService.Equip(player, data.slot, data.id)
	DataService.Push(player)
	return { ok = true }
end

function handlers.Equip(player: Player, data)
	if type(data) ~= "table" or type(data.slot) ~= "string" or type(data.id) ~= "string" then
		return { ok = false }
	end
	local ok = DataService.Equip(player, data.slot, data.id)
	DataService.Push(player)
	if ok and data.slot == "trail" then
		ShopService.ApplyTrail(player)
	end
	return { ok = ok }
end

function handlers.ClaimDaily(player: Player)
	local p = DataService.Get(player)
	local now = os.time()
	local since = now - p.lastDaily
	if since < 20 * 3600 then
		return { ok = false, msg = "Come back later!", nextIn = 20 * 3600 - since }
	end
	if since > 48 * 3600 then
		p.streak = 0 -- missed a day: streak resets
	end
	p.streak += 1
	local list = Config.Rewards.dailyStreak
	local reward = list[((p.streak - 1) % #list) + 1]
	if DataService.HasPass(player, "VIP") then
		reward *= 2
	end
	p.lastDaily = now
	DataService.AddCoins(player, reward)
	DataService.Push(player)
	return { ok = true, coins = reward, streak = p.streak }
end

function handlers.Spin(player: Player)
	local p = DataService.Get(player)
	local now = os.time()
	local free = now - p.lastFreeSpin >= Monetization.FreeSpinHours * 3600
	if not free and p.spins <= 0 then
		return { ok = false, msg = "No spins left" }
	end
	if free then
		p.lastFreeSpin = now
	else
		p.spins -= 1
	end
	local index, prize = rollSpin()
	-- duplicate cosmetic -> convert to coins
	local label = prize.label
	if prize.kind == "coins" then
		DataService.AddCoins(player, prize.amount)
	elseif prize.kind == "xp" then
		DataService.AddXP(player, prize.amount)
	elseif prize.kind == "cosmetic" then
		if DataService.Owns(player, prize.slot, prize.item) then
			DataService.AddCoins(player, 750)
			label = prize.label .. " (dupe → 750 coins)"
		else
			DataService.GiveItem(player, prize.slot, prize.item)
		end
	end
	-- Deliver the result after the client's wheel animation.
	task.delay(4.2, function()
		if player.Parent then
			DataService.Push(player)
		end
	end)
	return { ok = true, index = index, label = label }
end

function handlers.PromptPass(player: Player, data)
	local pass = type(data) == "table" and Monetization.Passes[data.key]
	if not pass or pass.id == 0 then
		return { ok = false, msg = "Coming soon!" }
	end
	MarketplaceService:PromptGamePassPurchase(player, pass.id)
	return { ok = true }
end

function handlers.PromptProduct(player: Player, data)
	local product = type(data) == "table" and Monetization.Products[data.key]
	if not product or product.id == 0 then
		return { ok = false, msg = "Coming soon!" }
	end
	MarketplaceService:PromptProductPurchase(player, product.id)
	return { ok = true }
end

function handlers.Leaderboard()
	return { ok = true, top = ShopService.cachedTop or {} }
end

-- Trails are the visible flex in the hub.
function ShopService.ApplyTrail(player: Player)
	local char = player.Character
	if not char then
		return
	end
	local old = char:FindFirstChild("GameNightTrail")
	if old then
		old:Destroy()
	end
	for _, n in ipairs({ "TrailA0", "TrailA1" }) do
		local a = char:FindFirstChild(n, true)
		if a then
			a:Destroy()
		end
	end
	local id = DataService.GetEquipped(player, "trail")
	if id == "none" then
		return
	end
	local root = char:FindFirstChild("HumanoidRootPart")
	if not root then
		return
	end
	local item = Config.GetCosmetic("trail", id)
	local a0 = Instance.new("Attachment")
	a0.Name = "TrailA0"
	a0.Position = Vector3.new(0, 1, 0)
	a0.Parent = root
	local a1 = Instance.new("Attachment")
	a1.Name = "TrailA1"
	a1.Position = Vector3.new(0, -1, 0)
	a1.Parent = root
	local t = Instance.new("Trail")
	t.Name = "GameNightTrail"
	t.Attachment0 = a0
	t.Attachment1 = a1
	t.Lifetime = 0.6
	t.LightEmission = 0.6
	t.Transparency = NumberSequence.new(0.2, 1)
	if id == "rainbow" then
		t.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 0, 0)),
			ColorSequenceKeypoint.new(0.25, Color3.fromRGB(255, 200, 0)),
			ColorSequenceKeypoint.new(0.5, Color3.fromRGB(0, 255, 100)),
			ColorSequenceKeypoint.new(0.75, Color3.fromRGB(0, 120, 255)),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(200, 0, 255)),
		})
	else
		t.Color = ColorSequence.new(item.color)
	end
	t.Parent = char
end

function ShopService.Init(dataService)
	DataService = dataService
	MarketplaceService.ProcessReceipt = processReceipt

	MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player, passId, purchased)
		if not purchased then
			return
		end
		local key = Monetization.PassById(passId)
		if key then
			DataService.GrantPass(player, key)
			toast(player, "Unlocked " .. Monetization.Passes[key].name .. "! 🎉", "good")
			Net.Get("HubEvent"):FireClient(player, "Celebrate", { text = Monetization.Passes[key].name .. " UNLOCKED!" })
			if key == "RainbowTrail" then
				DataService.Equip(player, "trail", "rainbow")
				ShopService.ApplyTrail(player)
			end
		end
	end)

	Players.PlayerAdded:Connect(function(player)
		player.CharacterAdded:Connect(function()
			task.wait(0.5)
			if DataService.WaitFor(player) then
				ShopService.ApplyTrail(player)
			end
		end)
	end)

	-- leaderboard cache (OrderedDataStore calls are rate-limited)
	task.spawn(function()
		while true do
			local ok, top = pcall(DataService.TopWins, 10)
			if ok then
				ShopService.cachedTop = top
			end
			task.wait(90)
		end
	end)

	return handlers
end

return ShopService
