-- Client bootstrap: hub HUD + menus, queue bar, results screen, and routing
-- of match events to the per-game client modules in ./Games.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local MarketplaceService = game:GetService("MarketplaceService")
local StarterGui = game:GetService("StarterGui")

local player = Players.LocalPlayer
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Monetization = require(Shared:WaitForChild("Monetization"))
local Net = require(Shared:WaitForChild("Net"))
local UI = require(Shared:WaitForChild("UIKit"))
local GamesFolder = script.Parent:WaitForChild("Games")

local HubEvent = Net.Get("HubEvent")
local HubRequest = Net.Get("HubRequest")
local GameEvent = Net.Get("GameEvent")
local GameAction = Net.Get("GameAction")

local C = UI.Colors
local profile = nil
local queueState = { queues = {}, mine = "" }

local function request(name: string, data: any?)
	local ok, res = pcall(function()
		return HubRequest:InvokeServer(name, data)
	end)
	if not ok or type(res) ~= "table" then
		return { ok = false }
	end
	if not res.ok and res.msg then
		UI.Toast(res.msg, C.Red)
	end
	return res
end

-- ===================================================================== HUD
local hud = UI.Screen("HubHUD", 10)

local statBox = UI.Panel(hud, {
	Position = UDim2.fromOffset(16, 60),
	Size = UDim2.fromOffset(250, 110),
})
UI.Padding(statBox, 10)
local coinLabel = UI.Label(statBox, "🪙 0", 30, { Size = UDim2.new(1, 0, 0, 36), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = C.Gold })
local levelLabel = UI.Label(statBox, "Level 1", 20, { Position = UDim2.fromOffset(0, 40), Size = UDim2.new(1, 0, 0, 24), TextXAlignment = Enum.TextXAlignment.Left })
local xpBack = Instance.new("Frame")
xpBack.Position = UDim2.fromOffset(0, 68)
xpBack.Size = UDim2.new(1, 0, 0, 16)
xpBack.BackgroundColor3 = C.Dark
xpBack.Parent = statBox
UI.Corner(xpBack, 8)
local xpFill = Instance.new("Frame")
xpFill.Size = UDim2.fromScale(0, 1)
xpFill.BackgroundColor3 = C.Green
xpFill.Parent = xpBack
UI.Corner(xpFill, 8)

local sideButtons = Instance.new("Frame")
sideButtons.BackgroundTransparency = 1
sideButtons.Position = UDim2.new(0, 16, 0.5, -150)
sideButtons.Size = UDim2.fromOffset(130, 380)
sideButtons.Parent = hud
UI.List(sideButtons, 10)

local panels = {}
local openPanel -- forward

local function sideButton(text: string, color: Color3, panel: string)
	local b = UI.Button(sideButtons, text, color, function()
		openPanel(panel)
	end, { Size = UDim2.fromOffset(130, 54), TextSize = 22 })
	return b
end

local playBtn = sideButton("▶ PLAY", C.Green, "play")
sideButton("🛒 SHOP", C.Blue, "shop")
local spinBtn = sideButton("🎡 SPIN", C.Orange, "spin")
local dailyBtn = sideButton("🎁 DAILY", C.Purple, "daily")
sideButton("💎 STORE", C.Gold, "robux")

-- little "!" bubble on buttons that have something to claim
local function notifyDot(btn: GuiObject)
	local d = Instance.new("TextLabel")
	d.Name = "Dot"
	d.Size = UDim2.fromOffset(26, 26)
	d.Position = UDim2.new(1, -14, 0, -10)
	d.BackgroundColor3 = C.Red
	d.Text = "!"
	d.Font = UI.Font
	d.TextSize = 20
	d.TextColor3 = C.Text
	d.Visible = false
	d.Parent = btn
	UI.Corner(d, 13)
	UI.Stroke(d, C.Dark, 2)
	return d
end
local spinDot = notifyDot(spinBtn)
local dailyDot = notifyDot(dailyBtn)

-- Pulse the PLAY button so new players know where to go.
task.spawn(function()
	while playBtn.Parent do
		UI.Pop(playBtn, 1.08)
		task.wait(1.8)
	end
end)

-- ============================================================ queue bar
local queueBar = UI.Panel(hud, {
	AnchorPoint = Vector2.new(0.5, 1),
	Position = UDim2.new(0.5, 0, 1, -24),
	Size = UDim2.fromOffset(620, 74),
	Visible = false,
	BackgroundColor3 = C.PanelLight,
})
local queueText = UI.Label(queueBar, "", 22, {
	Position = UDim2.fromOffset(16, 0),
	Size = UDim2.new(1, -330, 1, 0),
	TextXAlignment = Enum.TextXAlignment.Left,
})
UI.Button(queueBar, "PLAY NOW", C.Green, function()
	request("StartNow")
end, { Position = UDim2.new(1, -310, 0.5, -24), Size = UDim2.fromOffset(150, 48), TextSize = 20 })
UI.Button(queueBar, "LEAVE", C.Red, function()
	request("LeaveQueue")
end, { Position = UDim2.new(1, -150, 0.5, -24), Size = UDim2.fromOffset(136, 48), TextSize = 20 })

local function refreshQueueBar()
	local mine = queueState.mine
	if mine == "" or not mine then
		queueBar.Visible = false
		return
	end
	local g = Config.GetGame(mine)
	local q = queueState.queues[mine]
	if not g or not q then
		queueBar.Visible = false
		return
	end
	if not queueBar.Visible then
		queueBar.Visible = true
		UI.Pop(queueBar)
	end
	local status = q.countdown >= 0 and ("starting in %ds — bots fill empty seats"):format(q.countdown) or "waiting..."
	queueText.Text = ("%s %s  •  %d/%d  •  %s"):format(g.icon, g.name, q.count, q.max, status)
end

-- ============================================================ modal panels
local modalGui = UI.Screen("HubPanels", 20)

local function makeModal(name: string, title: string, w: number, h: number)
	local dim = Instance.new("TextButton")
	dim.Name = name
	dim.Text = ""
	dim.AutoButtonColor = false
	dim.BackgroundColor3 = Color3.new(0, 0, 0)
	dim.BackgroundTransparency = 0.45
	dim.Size = UDim2.fromScale(1, 1)
	dim.Visible = false
	dim.Parent = modalGui
	local box = UI.Panel(dim, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(w, h),
	})
	local sizeLimit = Instance.new("UISizeConstraint")
	sizeLimit.MaxSize = Vector2.new(w, h)
	sizeLimit.Parent = box
	box.Size = UDim2.new(0.94, 0, 0.88, 0)
	UI.Label(box, title, 40, { Position = UDim2.fromOffset(0, 8), Size = UDim2.new(1, 0, 0, 48), TextColor3 = C.Gold })
	UI.Button(box, "✕", C.Red, function()
		dim.Visible = false
	end, { Size = UDim2.fromOffset(48, 48), Position = UDim2.new(1, -58, 0, 10), TextSize = 26 })
	local body = Instance.new("ScrollingFrame")
	body.Name = "Body"
	body.BackgroundTransparency = 1
	body.BorderSizePixel = 0
	body.Position = UDim2.fromOffset(16, 66)
	body.Size = UDim2.new(1, -32, 1, -80)
	body.ScrollBarThickness = 8
	body.AutomaticCanvasSize = Enum.AutomaticSize.Y
	body.CanvasSize = UDim2.new()
	body.Parent = box
	panels[name] = { dim = dim, box = box, body = body }
	return body
end

local function clear(frame: Instance)
	for _, c in ipairs(frame:GetChildren()) do
		if not c:IsA("UIListLayout") and not c:IsA("UIGridLayout") and not c:IsA("UIPadding") then
			c:Destroy()
		end
	end
end

local function grid(body: Instance, cellW: number, cellH: number)
	local g = Instance.new("UIGridLayout")
	g.CellSize = UDim2.fromOffset(cellW, cellH)
	g.CellPadding = UDim2.fromOffset(12, 12)
	g.HorizontalAlignment = Enum.HorizontalAlignment.Center
	g.SortOrder = Enum.SortOrder.LayoutOrder
	g.Parent = body
	return g
end

-- ---------------------------------------------------------------- PLAY
local playBody = makeModal("play", "PICK A GAME", 900, 600)
grid(playBody, 270, 220)
local playCards = {}
for i, g in ipairs(Config.Games) do
	local card = UI.Panel(playBody, { LayoutOrder = i, BackgroundColor3 = g.color:Lerp(C.Panel, 0.55) })
	UI.Label(card, g.icon, 54, { Size = UDim2.new(1, 0, 0, 60), Position = UDim2.fromOffset(0, 4) })
	UI.Label(card, g.name, 24, { Size = UDim2.new(1, -12, 0, 30), Position = UDim2.fromOffset(6, 62) })
	UI.Label(card, g.tagline, 15, { Size = UDim2.new(1, -16, 0, 40), Position = UDim2.fromOffset(8, 92), Font = UI.BodyFont, TextColor3 = C.Muted })
	local count = UI.Label(card, "0 in queue", 16, { Size = UDim2.new(1, 0, 0, 20), Position = UDim2.fromOffset(0, 134), Font = UI.BodyFont, TextColor3 = C.Yellow })
	UI.Button(card, "JOIN", C.Green, function()
		local res = request("JoinQueue", { gameId = g.id })
		if res.ok then
			panels.play.dim.Visible = false
			UI.Toast("Queued for " .. g.name .. "!", C.Green)
		end
	end, { Size = UDim2.new(1, -24, 0, 44), Position = UDim2.new(0, 12, 1, -54), TextSize = 22 })
	playCards[g.id] = count
end

local function refreshPlayCards()
	for id, label in pairs(playCards) do
		local q = queueState.queues[id]
		if q then
			label.Text = q.countdown >= 0 and ("%d/%d • starting in %ds"):format(q.count, q.max, q.countdown) or ("%d/%d in queue"):format(q.count, q.max)
		end
	end
end

-- ---------------------------------------------------------------- SHOP
local shopBody = makeModal("shop", "SHOP", 900, 620)
local SLOT_NAMES = {
	{ "cardBack", "🃏 Card Backs" },
	{ "dice", "🎲 Dice" },
	{ "chessSet", "♞ Chess Sets" },
	{ "gunSkin", "🔫 Revolvers" },
	{ "token", "🎩 Tokens" },
	{ "trail", "✨ Trails" },
	{ "title", "🏷️ Titles" },
}
local shopSlot = "cardBack"
local renderShop -- forward

local shopTabs = Instance.new("Frame")
shopTabs.BackgroundTransparency = 1
shopTabs.Size = UDim2.new(1, 0, 0, 44)
shopTabs.LayoutOrder = 0
shopTabs.Parent = shopBody
local shopList = Instance.new("Frame")
shopList.BackgroundTransparency = 1
shopList.Position = UDim2.fromOffset(0, 54)
shopList.Size = UDim2.new(1, 0, 0, 10)
shopList.AutomaticSize = Enum.AutomaticSize.Y
shopList.Parent = shopBody
grid(shopList, 190, 200)
UI.List(shopTabs, 6, true)
for i, s in ipairs(SLOT_NAMES) do
	UI.Button(shopTabs, s[2], C.PanelLight, function()
		shopSlot = s[1]
		renderShop()
	end, { Size = UDim2.fromOffset(118, 40), TextSize = 15, LayoutOrder = i })
end

function renderShop()
	clear(shopList)
	if not profile then
		return
	end
	for i, item in ipairs(Config.Cosmetics[shopSlot]) do
		local owned = profile.owned[shopSlot] and profile.owned[shopSlot][item.id]
		local equipped = profile.equipped[shopSlot] == item.id
		local card = UI.Panel(shopList, { LayoutOrder = i, BackgroundColor3 = equipped and C.PanelLight or C.Panel })
		local swatch = Instance.new("Frame")
		swatch.Size = UDim2.fromOffset(80, 80)
		swatch.Position = UDim2.new(0.5, -40, 0, 12)
		swatch.BackgroundColor3 = item.color or C.Muted
		swatch.Parent = card
		UI.Corner(swatch, 40)
		UI.Stroke(swatch, C.Dark, 3)
		if item.color2 then
			local half = Instance.new("Frame")
			half.Size = UDim2.fromScale(0.5, 1)
			half.Position = UDim2.fromScale(0.5, 0)
			half.BackgroundColor3 = item.color2
			half.BorderSizePixel = 0
			half.Parent = swatch
		end
		UI.Label(card, item.name, 20, { Position = UDim2.fromOffset(0, 96), Size = UDim2.new(1, 0, 0, 26) })
		local btnText, btnColor, action
		if equipped then
			btnText, btnColor = "EQUIPPED", C.PanelLight
		elseif owned then
			btnText, btnColor = "EQUIP", C.Blue
			action = function()
				request("Equip", { slot = shopSlot, id = item.id })
			end
		elseif item.robuxOnly then
			btnText, btnColor = "💎 STORE/SPIN", C.Gold
			action = function()
				openPanel("robux")
			end
		else
			btnText, btnColor = "🪙 " .. UI.Comma(item.price), (profile.coins >= item.price) and C.Green or C.Red
			action = function()
				local res = request("BuyCosmetic", { slot = shopSlot, id = item.id })
				if res.ok then
					UI.Sound("coin")
					UI.Confetti(40)
					UI.Toast("Bought " .. item.name .. "!", C.Green)
				end
			end
		end
		UI.Button(card, btnText, btnColor, action, { Size = UDim2.new(1, -20, 0, 44), Position = UDim2.new(0, 10, 1, -54), TextSize = 18 })
	end
end

-- ---------------------------------------------------------------- ROBUX STORE
local robuxBody = makeModal("robux", "💎 STORE", 900, 620)
UI.List(robuxBody, 10)
local function renderRobux()
	clear(robuxBody)
	UI.Label(robuxBody, "GAME PASSES — forever perks", 24, { LayoutOrder = 1, TextColor3 = C.Gold })
	local order = 2
	local passKeys = { "VIP", "DoubleXP", "GoldenGun", "CrownToken", "RainbowTrail" }
	for _, key in ipairs(passKeys) do
		local pass = Monetization.Passes[key]
		local owned = profile and profile.passes and profile.passes[key]
		local row = UI.Panel(robuxBody, { LayoutOrder = order, Size = UDim2.new(1, -10, 0, 86), BackgroundColor3 = owned and C.PanelLight or C.Panel })
		order += 1
		UI.Label(row, pass.name, 26, { Position = UDim2.fromOffset(16, 6), Size = UDim2.new(0.6, 0, 0, 30), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = C.Gold })
		UI.Label(row, table.concat(pass.perks, " • "), 15, { Position = UDim2.fromOffset(16, 40), Size = UDim2.new(0.68, 0, 0, 40), TextXAlignment = Enum.TextXAlignment.Left, Font = UI.BodyFont, TextColor3 = C.Muted })
		UI.Button(row, owned and "OWNED ✓" or ("R$ " .. pass.price), owned and C.PanelLight or C.Green, function()
			if not owned then
				request("PromptPass", { key = key })
			end
		end, { Size = UDim2.fromOffset(170, 52), Position = UDim2.new(1, -186, 0.5, -26) })
	end
	UI.Label(robuxBody, "COINS & SPINS", 24, { LayoutOrder = order, TextColor3 = C.Gold })
	order += 1
	local productKeys = { "Coins500", "Coins1500", "Coins5000", "Spin1", "Spin5", "Tip" }
	for _, key in ipairs(productKeys) do
		local prod = Monetization.Products[key]
		local row = UI.Panel(robuxBody, { LayoutOrder = order, Size = UDim2.new(1, -10, 0, 64) })
		order += 1
		UI.Label(row, prod.name .. (prod.badge and ("  [" .. prod.badge .. "]") or ""), 24, { Position = UDim2.fromOffset(16, 0), Size = UDim2.new(0.6, 0, 1, 0), TextXAlignment = Enum.TextXAlignment.Left })
		UI.Button(row, "R$ " .. prod.price, C.Green, function()
			request("PromptProduct", { key = key })
		end, { Size = UDim2.fromOffset(150, 46), Position = UDim2.new(1, -166, 0.5, -23) })
	end
end

-- ---------------------------------------------------------------- SPIN
local spinBody = makeModal("spin", "🎡 LUCKY SPIN", 760, 620)
local wheelHolder = Instance.new("Frame")
wheelHolder.BackgroundTransparency = 1
wheelHolder.Size = UDim2.fromOffset(300, 300)
wheelHolder.Position = UDim2.fromOffset(10, 10)
wheelHolder.Parent = spinBody
local wheel = Instance.new("Frame")
wheel.Size = UDim2.fromScale(1, 1)
wheel.BackgroundColor3 = C.Dark
wheel.Parent = wheelHolder
UI.Corner(wheel, 150)
UI.Stroke(wheel, C.Gold, 6)
local segColors = { C.Red, C.Blue, C.Green, C.Yellow, C.Purple, C.Orange, C.Gold, Color3.fromRGB(0, 200, 200) }
local prizes = Monetization.SpinPrizes
for i, prize in ipairs(prizes) do
	local angle = (i - 1) * (360 / #prizes)
	local holder = Instance.new("Frame")
	holder.BackgroundTransparency = 1
	holder.AnchorPoint = Vector2.new(0.5, 0.5)
	holder.Position = UDim2.fromScale(0.5, 0.5)
	holder.Size = UDim2.fromScale(1, 1)
	holder.Rotation = angle
	holder.Parent = wheel
	local seg = Instance.new("TextLabel")
	seg.AnchorPoint = Vector2.new(0.5, 1)
	seg.Position = UDim2.fromScale(0.5, 0.5)
	seg.Size = UDim2.fromOffset(70, 140)
	seg.BackgroundColor3 = segColors[((i - 1) % #segColors) + 1]
	seg.Text = prize.label
	seg.TextWrapped = true
	seg.TextSize = 13
	seg.Font = UI.Font
	seg.TextColor3 = C.Text
	seg.TextYAlignment = Enum.TextYAlignment.Top
	seg.Parent = holder
	UI.Corner(seg, 10)
	UI.Stroke(seg, C.Dark, 2)
end
local pointer = UI.Label(wheelHolder, "▼", 44, { AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 0, 14), Size = UDim2.fromOffset(50, 50), TextColor3 = C.Gold })
pointer.ZIndex = 5
local oddsFrame = Instance.new("Frame")
oddsFrame.BackgroundTransparency = 1
oddsFrame.Position = UDim2.fromOffset(340, 10)
oddsFrame.Size = UDim2.new(1, -350, 0, 300)
oddsFrame.Parent = spinBody
UI.List(oddsFrame, 2).VerticalAlignment = Enum.VerticalAlignment.Top
UI.Label(oddsFrame, "Odds", 22, { LayoutOrder = 0, TextColor3 = C.Gold })
do
	local total = 0
	for _, p in ipairs(prizes) do
		total += p.weight
	end
	for i, p in ipairs(prizes) do
		UI.Label(oddsFrame, ("%s — %.1f%%"):format(p.label, p.weight / total * 100), 16, { LayoutOrder = i, Font = UI.BodyFont, Size = UDim2.new(1, 0, 0, 22), TextXAlignment = Enum.TextXAlignment.Left })
	end
end
local spinInfo = UI.Label(spinBody, "", 20, { Position = UDim2.fromOffset(0, 330), Size = UDim2.new(1, 0, 0, 28) })
local spinning = false
local spinGo = UI.Button(spinBody, "SPIN!", C.Orange, nil, { Position = UDim2.new(0.5, -110, 0, 370), Size = UDim2.fromOffset(220, 64), TextSize = 32 })
UI.Button(spinBody, "Buy spins 💎", C.Gold, function()
	openPanel("robux")
end, { Position = UDim2.new(0.5, -90, 0, 446), Size = UDim2.fromOffset(180, 44), TextSize = 18 })

local function freeSpinReady()
	if not profile then
		return false, 0
	end
	local elapsed = profile.serverTime - profile.lastFreeSpin + (os.clock() - (profile._receivedAt or os.clock()))
	local wait = Monetization.FreeSpinHours * 3600 - elapsed
	return wait <= 0, math.max(0, wait)
end

local function refreshSpinInfo()
	if not profile then
		return
	end
	local ready, wait = freeSpinReady()
	if ready then
		spinInfo.Text = "FREE SPIN READY! 🎉"
	else
		spinInfo.Text = ("Spins: %d  •  next free spin in %dh %dm"):format(profile.spins, wait // 3600, (wait % 3600) // 60)
	end
	spinDot.Visible = ready or profile.spins > 0
end

spinGo.Activated:Connect(function()
	if spinning then
		return
	end
	spinning = true
	local res = request("Spin")
	if not res.ok then
		spinning = false
		return
	end
	UI.Sound("swoosh")
	local seg = 360 / #prizes
	local target = 360 * 6 - ((res.index - 1) * seg) + math.random(-12, 12)
	wheel.Rotation = wheel.Rotation % 360
	local tw = TweenService:Create(wheel, TweenInfo.new(4, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), { Rotation = target })
	tw:Play()
	tw.Completed:Wait()
	UI.Banner(res.label, C.Gold, 2)
	UI.Confetti(100)
	UI.Sound("win")
	spinning = false
end)

-- ---------------------------------------------------------------- DAILY
local dailyBody = makeModal("daily", "🎁 DAILY REWARD", 820, 420)
local dailyRow = Instance.new("Frame")
dailyRow.BackgroundTransparency = 1
dailyRow.Size = UDim2.new(1, 0, 0, 150)
dailyRow.Parent = dailyBody
UI.List(dailyRow, 8, true)
local dailyInfo = UI.Label(dailyBody, "", 20, { Position = UDim2.fromOffset(0, 170), Size = UDim2.new(1, 0, 0, 28) })
UI.Button(dailyBody, "CLAIM!", C.Green, function()
	local res = request("ClaimDaily")
	if res.ok then
		UI.Banner(("+%d COINS!"):format(res.coins), C.Gold)
		UI.Confetti(80)
		UI.Sound("win")
	end
end, { Position = UDim2.new(0.5, -110, 0, 216), Size = UDim2.fromOffset(220, 64), TextSize = 32 })

local function dailyReady()
	if not profile then
		return false, 0
	end
	local elapsed = profile.serverTime - profile.lastDaily + (os.clock() - (profile._receivedAt or os.clock()))
	return elapsed >= 20 * 3600, math.max(0, 20 * 3600 - elapsed)
end

local function renderDaily()
	clear(dailyRow)
	if not profile then
		return
	end
	local streak = profile.streak
	for day, coins in ipairs(Config.Rewards.dailyStreak) do
		local done = ((streak - 1) % 7) + 1 >= day and streak > 0
		local box = UI.Panel(dailyRow, { Size = UDim2.fromOffset(98, 130), LayoutOrder = day, BackgroundColor3 = done and C.Green or (day == 7 and C.Gold or C.PanelLight) })
		UI.Label(box, "Day " .. day, 18, { Position = UDim2.fromOffset(0, 8), Size = UDim2.new(1, 0, 0, 24) })
		UI.Label(box, day == 7 and "💰" or "🪙", 36, { Position = UDim2.fromOffset(0, 36), Size = UDim2.new(1, 0, 0, 44) })
		UI.Label(box, tostring(coins), 22, { Position = UDim2.fromOffset(0, 88), Size = UDim2.new(1, 0, 0, 28) })
	end
	local ready, wait = dailyReady()
	dailyInfo.Text = ready and ("Streak: %d day(s) — claim now! (VIP = 2x)"):format(streak) or ("Next reward in %dh %dm"):format(wait // 3600, (wait % 3600) // 60)
	dailyDot.Visible = ready
end

-- ---------------------------------------------------------------- VIP shortcut
local function promptVIP()
	local pass = Monetization.Passes.VIP
	if pass.id ~= 0 then
		MarketplaceService:PromptGamePassPurchase(player, pass.id)
	else
		openPanel("robux")
	end
end

function openPanel(name: string)
	if name == "vip" then
		if profile and profile.passes and profile.passes.VIP then
			UI.Toast("Welcome back, VIP 👑", C.Gold)
		else
			promptVIP()
		end
		return
	end
	for key, p in pairs(panels) do
		p.dim.Visible = key == name
	end
	local p = panels[name]
	if not p then
		return
	end
	UI.Pop(p.box, 0.85)
	UI.Sound("swoosh", 0.3)
	if name == "shop" then
		renderShop()
	elseif name == "robux" then
		renderRobux()
	elseif name == "spin" then
		refreshSpinInfo()
	elseif name == "daily" then
		renderDaily()
	elseif name == "play" then
		refreshPlayCards()
	end
end

local function closePanels()
	for _, p in pairs(panels) do
		p.dim.Visible = false
	end
end

-- ===================================================================== profile
local lastCoins = nil
local function applyProfile(p)
	p._receivedAt = os.clock()
	profile = p
	if lastCoins and p.coins > lastCoins then
		UI.Sound("coin")
		local gain = UI.Label(hud, "+" .. UI.Comma(p.coins - lastCoins), 28, {
			Position = UDim2.fromOffset(180, 60),
			Size = UDim2.fromOffset(120, 34),
			TextColor3 = C.Gold,
		})
		TweenService:Create(gain, TweenInfo.new(1.2), { Position = UDim2.fromOffset(180, 20), TextTransparency = 1 }):Play()
		task.delay(1.3, function()
			gain:Destroy()
		end)
	end
	lastCoins = p.coins
	coinLabel.Text = "🪙 " .. UI.Comma(p.coins)
	UI.Pop(coinLabel, 1.1)
	local vipTag = (p.passes and p.passes.VIP) and "  👑 VIP" or ""
	levelLabel.Text = ("Level %d  •  %d wins%s"):format(p.level, p.totalWins, vipTag)
	TweenService:Create(xpFill, TweenInfo.new(0.5), { Size = UDim2.fromScale(math.clamp(p.xp / p.xpNeeded, 0, 1), 1) }):Play()

	-- VIP door opens for VIPs (local collision only)
	local hub = workspace:FindFirstChild("Hub")
	local lounge = hub and hub:FindFirstChild("VIPLounge")
	local door = lounge and lounge:FindFirstChild("VIPDoor")
	if door and door:IsA("BasePart") then
		door.CanCollide = not (p.passes and p.passes.VIP)
	end

	refreshSpinInfo()
	local ready = dailyReady()
	dailyDot.Visible = ready
	if panels.shop.dim.Visible then
		renderShop()
	end
	if panels.robux.dim.Visible then
		renderRobux()
	end
	if panels.daily.dim.Visible then
		renderDaily()
	end
end

-- ===================================================================== matches
local active = nil -- { module, ctx, started, pending }
local matchHUD = UI.Screen("MatchHUD", 30)
matchHUD.Enabled = false
local leaveBtn = UI.Button(matchHUD, "🚪 Leave", C.Red, nil, {
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.new(1, -16, 0, 60),
	Size = UDim2.fromOffset(110, 40),
	TextSize = 18,
})
local confirmLeave = false
leaveBtn.Activated:Connect(function()
	if not confirmLeave then
		confirmLeave = true
		leaveBtn.Text = "Sure? Tap again"
		task.delay(3, function()
			confirmLeave = false
			leaveBtn.Text = "🚪 Leave"
		end)
		return
	end
	confirmLeave = false
	leaveBtn.Text = "🚪 Leave"
	request("Forfeit")
end)

local function setHubVisible(visible: boolean)
	hud.Enabled = visible
	if not visible then
		closePanels()
	end
	matchHUD.Enabled = not visible
end

local function restoreCamera()
	local cam = workspace.CurrentCamera
	cam.CameraType = Enum.CameraType.Custom
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if hum then
		cam.CameraSubject = hum
	end
end

local function stopActive()
	if not active then
		return
	end
	local a = active
	active = nil
	if a.module and a.module.Stop then
		local ok, err = pcall(a.module.Stop)
		if not ok then
			warn("[ClientMain] Stop error", err)
		end
	end
	restoreCamera()
	pcall(function()
		StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Backpack, true)
	end)
end

local function startMatch(info)
	stopActive()
	setHubVisible(false)
	local a = { started = false, pending = {}, module = nil }
	active = a
	UI.Banner(info.gameName, C.Gold, 1.5)
	local ms = GamesFolder:FindFirstChild(info.clientModule)
	if not ms then
		warn("[ClientMain] missing client module", info.clientModule)
		return
	end
	local ok, mod = pcall(require, ms)
	if not ok then
		warn("[ClientMain] require failed", info.clientModule, mod)
		return
	end
	a.module = mod
	local ctx = {
		gameId = info.gameId,
		matchId = info.matchId,
		seatIndex = info.seatIndex,
		seats = info.seats,
		origin = info.origin,
		folder = info.folder,
		UI = UI,
		send = function(action: string, data: any)
			GameAction:FireServer(action, data)
		end,
	}
	a.ctx = ctx
	local okStart, err = pcall(mod.Start, ctx)
	if not okStart then
		warn("[ClientMain] Start error", info.clientModule, err)
	end
	a.started = true
	for _, ev in ipairs(a.pending) do
		local okEv, errEv = pcall(mod.OnEvent, ev[1], ev[2])
		if not okEv then
			warn("[ClientMain] OnEvent error", ev[1], errEv)
		end
	end
	a.pending = {}
end

GameEvent.OnClientEvent:Connect(function(msg, payload)
	local a = active
	if not a then
		return
	end
	if not a.started or not a.module then
		table.insert(a.pending, { msg, payload })
		return
	end
	local ok, err = pcall(a.module.OnEvent, msg, payload)
	if not ok then
		warn("[ClientMain] OnEvent error", msg, err)
	end
end)

-- ---------------------------------------------------------------- results
local function showResults(r)
	local g = UI.Screen("Results", 40)
	local dim = Instance.new("Frame")
	dim.Size = UDim2.fromScale(1, 1)
	dim.BackgroundColor3 = Color3.new(0, 0, 0)
	dim.BackgroundTransparency = 0.4
	dim.Parent = g
	local box = UI.Panel(dim, { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(560, 520) })
	local placeText = r.place == 1 and "🏆 YOU WIN! 🏆" or r.place == 2 and "🥈 2ND PLACE" or r.place == 3 and "🥉 3RD PLACE" or ("#%d"):format(r.place)
	UI.Label(box, placeText, 46, { Position = UDim2.fromOffset(0, 14), Size = UDim2.new(1, 0, 0, 56), TextColor3 = r.place == 1 and C.Gold or C.Text })
	UI.Label(box, r.gameName, 22, { Position = UDim2.fromOffset(0, 70), Size = UDim2.new(1, 0, 0, 28), TextColor3 = C.Muted })
	local list = Instance.new("Frame")
	list.BackgroundTransparency = 1
	list.Position = UDim2.fromOffset(30, 108)
	list.Size = UDim2.new(1, -60, 0, 230)
	list.Parent = box
	UI.List(list, 6).VerticalAlignment = Enum.VerticalAlignment.Top
	for i, s in ipairs(r.standings) do
		local row = UI.Panel(list, { LayoutOrder = i, Size = UDim2.new(1, 0, 0, 34), BackgroundColor3 = s.color:Lerp(C.Panel, 0.5) })
		UI.Label(row, ("#%d  %s%s"):format(s.place, s.name, s.isBot and " 🤖" or ""), 20, { Size = UDim2.fromScale(1, 1), Position = UDim2.fromOffset(12, 0), TextXAlignment = Enum.TextXAlignment.Left })
	end
	local coinsL = UI.Label(box, "+0 🪙", 38, { Position = UDim2.fromOffset(0, 350), Size = UDim2.new(1, 0, 0, 44), TextColor3 = C.Gold })
	UI.Label(box, ("+%d XP%s"):format(r.xp, r.vip and "   (VIP 2x coins!)" or ""), 24, { Position = UDim2.fromOffset(0, 396), Size = UDim2.new(1, 0, 0, 30), TextColor3 = C.Green })
	if not r.vip then
		UI.Button(box, "👑 Get VIP for 2x coins", C.Gold, promptVIP, { Position = UDim2.new(0.5, -150, 0, 440), Size = UDim2.fromOffset(300, 50), TextSize = 20 })
	end
	UI.Pop(box, 0.6)
	if r.place == 1 then
		UI.Confetti(140)
		UI.Sound("win")
	end
	task.spawn(function()
		local steps = 30
		for i = 1, steps do
			coinsL.Text = ("+%d 🪙"):format(math.floor(r.coins * i / steps))
			task.wait(0.03)
		end
		UI.Pop(coinsL, 1.3)
		if r.levelsGained and r.levelsGained > 0 then
			task.wait(0.6)
			UI.Banner("LEVEL UP!", C.Green, 2)
			UI.Sound("win")
		end
	end)
	task.delay(7, function()
		g:Destroy()
	end)
end

-- ===================================================================== hub events
HubEvent.OnClientEvent:Connect(function(msg, payload)
	if msg == "Profile" then
		applyProfile(payload)
	elseif msg == "Queues" then
		queueState = payload
		refreshQueueBar()
		if panels.play.dim.Visible then
			refreshPlayCards()
		end
	elseif msg == "QueuedFromPad" then
		local g = Config.GetGame(payload.gameId)
		if g then
			UI.Toast("Queued for " .. g.name .. "! " .. g.icon, g.color)
		end
	elseif msg == "OpenPanel" then
		if not active then
			openPanel(payload.panel)
		end
	elseif msg == "Toast" then
		local color = payload.kind == "good" and C.Green or payload.kind == "bad" and C.Red or C.PanelLight
		UI.Toast(payload.text, color)
	elseif msg == "Celebrate" then
		UI.Banner(payload.text, C.Gold, 2.5)
		UI.Confetti(150)
		UI.Sound("win")
	elseif msg == "MatchStart" then
		startMatch(payload)
	elseif msg == "MatchEnd" then
		stopActive()
		showResults(payload)
		task.delay(7, function()
			if not active then
				setHubVisible(true)
			end
		end)
	elseif msg == "MatchAborted" then
		stopActive()
		setHubVisible(true)
	end
end)

-- Request the profile after connecting the event listener. The initial
-- server push can arrive before the hub UI has finished loading.
task.spawn(function()
	for _ = 1, 3 do
		if profile then
			return
		end
		local result = request("GetProfile")
		if result.ok then
			return
		end
		task.wait(2)
	end
end)

-- refresh timers on the spin/daily dots once a minute
task.spawn(function()
	while true do
		task.wait(30)
		if profile then
			refreshSpinInfo()
			dailyDot.Visible = (dailyReady())
		end
	end
end)

-- Welcome!
task.delay(2, function()
	UI.Banner("WELCOME TO GAME NIGHT!", C.Gold, 2.2)
	task.wait(2.4)
	UI.Toast("Step on a glowing portal or press ▶ PLAY", C.Green, 4)
end)
