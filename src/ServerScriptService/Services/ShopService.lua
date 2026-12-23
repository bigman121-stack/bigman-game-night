-- Monetization + economy endpoints:
--   Robux: game passes (PromptGamePassPurchaseFinished) and developer products
--   (ProcessReceipt, idempotent via a receipts DataStore).
--   Coins: cosmetic shop buy/equip, daily streak reward, lucky spin wheel.

local Players = game:GetService("Players")
local MarketplaceService = game:GetService("MarketplaceService")
local DataStoreService = game:GetService("DataStoreService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Monetization = require(Shared:WaitForChild("Monetization"))
local Net = require(Shared:WaitForChild("Net"))

local ShopService = {}
local DataService

local RunService = game:GetService("RunService")
local grantedThisSession: { [string]: boolean } = {}
local receiptStore: DataStore? = nil
pcall(function()
	receiptStore = DataStoreService:GetDataStore("GameNightReceipts_v1")
end)

local function toast(player: Player, text: string, kind: string?)
	Net.Get("HubEvent"):FireClient(player, "Toast", { text = text, kind = kind or "info" })
end

local function grantProduct(player: Player, key: string, product)
	local p = DataService.Get(player)
	if product.coins then
		DataService.AddCoins(player, product.coins)
		toast(player, ("+%d coins! Thanks for the support 💛"):format(product.coins), "good")
	end
	if product.spins then
		p.spins += product.spins
		toast(player, ("+%d Lucky Spin%s!"):format(product.spins, product.spins > 1 and "s" or ""), "good")
	end
	if product.items then
		for slot, id in pairs(product.items) do
			DataService.GiveItem(player, slot, id)
			DataService.Equip(player, slot, id)
		end
		if product.items.trail then
			ShopService.ApplyTrail(player)
		end
	end
	if product.once then
		p.bought[key] = true
		Net.Get("HubEvent"):FireClient(player, "Celebrate", { text = product.name:upper() .. " UNLOCKED!" })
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
	if grantedThisSession[receiptInfo.PurchaseId] then
		return Enum.ProductPurchaseDecision.PurchaseGranted
	end
	-- In Studio without "Enable Studio Access to API Services" every DataStore
	-- call fails, which used to leave test purchases stuck forever. There we
	-- dedupe in memory only; live servers still require the DataStore.
	if receiptStore and not RunService:IsStudio() then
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
	grantedThisSession[receiptInfo.PurchaseId] = true
	grantProduct(player, key, product)
	pcall(DataService.Save, player)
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
	if not item or item.robuxOnly or item.levelOnly then
		return { ok = false, msg = "Not for sale with coins" }
	end
	if item.eventReward then
		return { ok = false, msg = "Find every gift in one day to earn this!" }
	end
	if item.event and not Config.EventActive(os.time()) then
		return { ok = false, msg = "This limited item has left the shop" }
	end
	if DataService.Owns(player, data.slot, data.id) then
		return { ok = false, msg = "Already owned" }
	end
	local price = item.price
	local dealSlot, dealItem, dealPrice = Config.DailyDeal(os.time())
	if dealSlot == data.slot and dealItem.id == item.id then
		price = dealPrice
	end
	local p = DataService.Get(player)
	if p.coins < price then
		return { ok = false, msg = "Not enough coins" }
	end
	DataService.AddCoins(player, -price)
	DataService.GiveItem(player, data.slot, data.id)
	DataService.Equip(player, data.slot, data.id)
	DataService.Push(player)
	ShopService.ShowEquipped(player, data.slot)
	return { ok = true }
end

function handlers.Equip(player: Player, data)
	if type(data) ~= "table" or type(data.slot) ~= "string" or type(data.id) ~= "string" then
		return { ok = false }
	end
	local ok = DataService.Equip(player, data.slot, data.id)
	DataService.Push(player)
	if ok then
		ShopService.ShowEquipped(player, data.slot)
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
	if product.spins and DataService.PaidRandomRestricted(player) then
		return { ok = false, msg = "Lucky Spins can't be bought in your region." }
	end
	local p = DataService.Get(player)
	if product.once and p.bought[data.key] then
		return { ok = false, msg = "You already own this!" }
	end
	MarketplaceService:PromptProductPurchase(player, product.id)
	return { ok = true }
end

-- Fireworks Launcher pass: a rocket from the player that bursts overhead.
local lastFirework: { [Player]: number } = {}
local BURST_COLORS = {
	Color3.fromRGB(255, 70, 90),
	Color3.fromRGB(255, 210, 60),
	Color3.fromRGB(80, 220, 255),
	Color3.fromRGB(140, 255, 120),
	Color3.fromRGB(200, 110, 255),
}

local function launchFirework(origin: Vector3)
	local color = BURST_COLORS[math.random(1, #BURST_COLORS)]
	local rocket = Instance.new("Part")
	rocket.Name = "Firework"
	rocket.Anchored = true
	rocket.CanCollide = false
	rocket.CanQuery = false
	rocket.Size = Vector3.new(0.6, 2, 0.6)
	rocket.Material = Enum.Material.Neon
	rocket.Color = color
	rocket.CFrame = CFrame.new(origin)
	rocket.Parent = workspace
	local att = Instance.new("Attachment")
	att.Parent = rocket
	local sparks = Instance.new("ParticleEmitter")
	sparks.Rate = 80
	sparks.Lifetime = NumberRange.new(0.3, 0.6)
	sparks.Speed = NumberRange.new(2, 5)
	sparks.SpreadAngle = Vector2.new(25, 25)
	sparks.Size = NumberSequence.new(0.5, 0)
	sparks.Color = ColorSequence.new(Color3.fromRGB(255, 230, 150))
	sparks.LightEmission = 1
	sparks.Parent = att
	local top = origin + Vector3.new(math.random(-6, 6), 45 + math.random(0, 15), math.random(-6, 6))
	local rise = TweenService:Create(rocket, TweenInfo.new(1.1, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { CFrame = CFrame.new(top) })
	rise:Play()
	rise.Completed:Wait()
	sparks.Enabled = false
	rocket.Transparency = 1
	local burst = Instance.new("ParticleEmitter")
	burst.Rate = 0
	burst.Lifetime = NumberRange.new(1.2, 1.8)
	burst.Speed = NumberRange.new(30, 40)
	burst.SpreadAngle = Vector2.new(180, 180)
	burst.Drag = 3
	burst.Acceleration = Vector3.new(0, -8, 0)
	burst.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1.2), NumberSequenceKeypoint.new(1, 0) })
	burst.Color = ColorSequence.new(color, Color3.new(1, 1, 1))
	burst.LightEmission = 1
	burst.Parent = att
	burst:Emit(140)
	local flash = Instance.new("PointLight")
	flash.Color = color
	flash.Range = 60
	flash.Brightness = 6
	flash.Parent = rocket
	TweenService:Create(flash, TweenInfo.new(1.2), { Brightness = 0 }):Play()
	local boom = Instance.new("Sound")
	boom.SoundId = "rbxasset://sounds/collide.wav"
	boom.Volume = 0.8
	boom.RollOffMaxDistance = 300
	boom.Parent = rocket
	boom:Play()
	task.delay(2.5, function()
		rocket:Destroy()
	end)
end

function handlers.Fireworks(player: Player)
	if not DataService.HasPass(player, "Fireworks") then
		return { ok = false, msg = "Get the Fireworks Launcher in the STORE!" }
	end
	local now = os.clock()
	if lastFirework[player] and now - lastFirework[player] < 6 then
		return { ok = false, msg = "Reloading..." }
	end
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root or root.Position.Z > Config.ArenaOrigin.Z - 500 then
		return { ok = false, msg = "Fireworks only work in the hub!" }
	end
	lastFirework[player] = now
	for i = 1, 3 do
		task.delay((i - 1) * 0.35, function()
			launchFirework(root.Position + Vector3.new(0, 3, 0))
		end)
	end
	return { ok = true }
end

-- Puts a newly equipped trail or title on the character straight away.
function ShopService.ShowEquipped(player: Player, slot: string)
	if slot == "trail" then
		ShopService.ApplyTrail(player)
	elseif slot == "title" then
		ShopService.ApplyNameplate(player)
	end
end

-- Overhead nameplate: equipped title + name; VIPs get a gold name and crown.
-- (This is what makes titles and VIP visible to everyone in the hub.)
function ShopService.ApplyNameplate(player: Player)
	local char = player.Character
	local head = char and char:FindFirstChild("Head")
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if not head or not hum then
		return
	end
	hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	local old = head:FindFirstChild("GNNameplate")
	if old then
		old:Destroy()
	end
	local vip = DataService.HasPass(player, "VIP")
	local titleId = DataService.GetEquipped(player, "title")
	local title = titleId ~= "none" and Config.GetCosmetic("title", titleId) or nil

	local bb = Instance.new("BillboardGui")
	bb.Name = "GNNameplate"
	-- sized in studs (scale), not pixels, so it shrinks as the camera zooms out
	bb.Size = UDim2.fromScale(7, 1.8)
	bb.StudsOffset = Vector3.new(0, 2.4, 0)
	bb.MaxDistance = 90
	bb.LightInfluence = 0
	-- MatchService hides it in games where it would give away your hiding place
	bb.Enabled = not player:GetAttribute("HideNameplate")
	bb.Parent = head
	local function line(text: string, y: number, h: number, color: Color3, font: Enum.Font)
		local l = Instance.new("TextLabel")
		l.BackgroundTransparency = 1
		l.Position = UDim2.fromScale(0, y)
		l.Size = UDim2.fromScale(1, h)
		l.Text = text
		l.TextScaled = true
		l.Font = font
		l.TextColor3 = color
		l.Parent = bb
		local s = Instance.new("UIStroke")
		s.Thickness = 2
		s.Color = Color3.fromRGB(20, 14, 30)
		s.Parent = l
		return l
	end
	if title and title.name then
		local rarity = Config.RarityOf(title)
		line(title.name, 0, 0.38, rarity.color, Enum.Font.GothamBold)
	end
	local name = player.DisplayName
	if vip then
		local l = line("👑 " .. name, 0.38, 0.62, Color3.fromRGB(255, 210, 70), Enum.Font.FredokaOne)
		local g = Instance.new("UIGradient")
		g.Color = ColorSequence.new(Color3.fromRGB(255, 245, 190), Color3.fromRGB(255, 180, 30))
		g.Rotation = 90
		g.Parent = l
	else
		line(name, 0.38, 0.62, Color3.new(1, 1, 1), Enum.Font.FredokaOne)
	end
end

-- Neon Aura pass: sparkles + glow around the avatar.
function ShopService.ApplyAura(player: Player)
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if not root or not DataService.HasPass(player, "NeonAura") then
		return
	end
	if root:FindFirstChild("NeonAura") then
		return
	end
	local att = Instance.new("Attachment")
	att.Name = "NeonAura"
	att.Parent = root
	local pe = Instance.new("ParticleEmitter")
	pe.Rate = 25
	pe.Lifetime = NumberRange.new(0.8, 1.4)
	pe.Speed = NumberRange.new(1, 3)
	pe.SpreadAngle = Vector2.new(180, 180)
	pe.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.5), NumberSequenceKeypoint.new(1, 0) })
	pe.Color = ColorSequence.new(Color3.fromRGB(190, 110, 255), Color3.fromRGB(80, 220, 255))
	pe.LightEmission = 1
	pe.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	pe.Parent = att
	local glow = Instance.new("PointLight")
	glow.Color = Color3.fromRGB(180, 110, 255)
	glow.Range = 12
	glow.Brightness = 1.5
	glow.Parent = root
	glow.Name = "NeonAuraGlow"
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
	elseif item.color2 then
		t.Color = ColorSequence.new(item.color, item.color2)
	else
		t.Color = ColorSequence.new(item.color)
	end
	t.Parent = char
end

-- Play-with-friends bonus (pairs with the client's INVITE button): when a
-- player joins a server where a Roblox friend already is, BOTH get coins —
-- once per friend pair, ever, so it can't be farmed by rejoining.
ShopService.FRIEND_BONUS = 100
function ShopService.FriendBonus(newcomer: Player)
	local pn = DataService.WaitFor(newcomer)
	if not pn then
		return
	end
	pn.friendBonus = pn.friendBonus or {}
	for _, other in ipairs(Players:GetPlayers()) do
		local po = other ~= newcomer and DataService.Get(other)
		if po and newcomer.Parent then
			local ok, isFriend = pcall(function()
				return newcomer:IsFriendsWith(other.UserId)
			end)
			po.friendBonus = po.friendBonus or {}
			local keyOther, keyNew = tostring(other.UserId), tostring(newcomer.UserId)
			if ok and isFriend and not pn.friendBonus[keyOther] and not po.friendBonus[keyNew] then
				pn.friendBonus[keyOther] = true
				po.friendBonus[keyNew] = true
				local amount = ShopService.FRIEND_BONUS
				DataService.AddCoins(newcomer, amount)
				DataService.AddCoins(other, amount)
				DataService.Push(newcomer)
				DataService.Push(other)
				toast(newcomer, ("👋 Playing with %s! +%d coins for you both"):format(other.DisplayName, amount), "good")
				toast(other, ("👋 %s joined you! +%d coins for you both"):format(newcomer.DisplayName, amount), "good")
			end
		end
	end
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
			elseif key == "NeonAura" then
				ShopService.ApplyAura(player)
			elseif key == "VIP" then
				ShopService.ApplyNameplate(player)
			elseif key == "Fireworks" then
				toast(player, "Press the FIREWORKS button to launch!", "good")
			end
		end
	end)

	local function onCharacter(player: Player)
		task.wait(0.5)
		if DataService.WaitFor(player) then
			ShopService.ApplyTrail(player)
			ShopService.ApplyAura(player)
			ShopService.ApplyNameplate(player)
		end
	end
	local function watch(player: Player)
		player.CharacterAdded:Connect(function()
			onCharacter(player)
		end)
		player:GetAttributeChangedSignal("HideNameplate"):Connect(function()
			local head = player.Character and player.Character:FindFirstChild("Head")
			local plate = head and head:FindFirstChild("GNNameplate")
			if plate and plate:IsA("BillboardGui") then
				plate.Enabled = not player:GetAttribute("HideNameplate")
			end
		end)
	end
	Players.PlayerAdded:Connect(function(player)
		watch(player)
		task.spawn(ShopService.FriendBonus, player)
	end)
	for _, player in ipairs(Players:GetPlayers()) do
		watch(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		lastFirework[player] = nil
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
