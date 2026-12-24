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
local Progression = require(Shared:WaitForChild("Progression"))
local GamesFolder = script.Parent:WaitForChild("Games")
local HubFolder = script.Parent:WaitForChild("Hub")
local Rewards = require(HubFolder:WaitForChild("Rewards"))
local Flow = require(HubFolder:WaitForChild("Flow"))
local Seasonal = require(HubFolder:WaitForChild("Seasonal"))
local Santa = require(HubFolder:WaitForChild("Santa"))
-- same neon rule as the server, for parts the game clients build locally
require(Shared:WaitForChild("Style")).TameNeon(workspace)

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
local coinRow, coinLabel = UI.CoinText(statBox, "0", 30, { Size = UDim2.new(1, 0, 0, 36) })
coinRow:FindFirstChildOfClass("UIListLayout").HorizontalAlignment = Enum.HorizontalAlignment.Left
coinLabel.TextColor3 = C.Gold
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
sideButtons.Position = UDim2.new(0, 16, 0.5, -175)
sideButtons.Size = UDim2.fromOffset(130, 450)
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
local dailyBtn = sideButton("🎁 REWARDS", C.Purple, "daily")
dailyBtn.TextSize = 18
local storeBtn = sideButton("💎 STORE", C.Gold, "robux")
UI.Shine(storeBtn, 2)
local storeBadge = UI.Ribbon(storeBtn, "OFFER!", C.Red)
storeBadge.Visible = false

-- Invite friends: Roblox's own invite prompt. The server pays both players
-- 100 coins the first time a friend joins them (ShopService.FriendBonus).
local SocialService = game:GetService("SocialService")
local inviteBtn = UI.Button(sideButtons, "💌 INVITE", C.Blue, function()
	local ok, can = pcall(function()
		return SocialService:CanSendGameInviteAsync(player)
	end)
	if not ok or not can then
		UI.Toast("Invites aren't available on this account right now.", C.Red)
		return
	end
	local opts = Instance.new("ExperienceInviteOptions")
	opts.PromptMessage = "Invite friends! You BOTH get 100 coins when a friend joins you."
	pcall(function()
		SocialService:PromptGameInvite(player, opts)
	end)
end, { Size = UDim2.fromOffset(130, 54), TextSize = 22, LayoutOrder = 98 })
inviteBtn.BackgroundColor3 = Color3.fromRGB(236, 72, 153)

-- Fireworks Launcher pass: a launch button that only shows for owners
local fireworksBtn = UI.Button(sideButtons, "🎆 BOOM!", C.Red, function()
	request("Fireworks")
end, { Size = UDim2.fromOffset(130, 54), TextSize = 22, LayoutOrder = 99, Visible = false })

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

-- join a queue from any menu
local closePanels -- forward
local function join(gameId: string?)
	local res = gameId and request("JoinQueue", { gameId = gameId }) or request("QuickPlay")
	if res.ok then
		closePanels()
		local g = Config.GetGame(gameId or res.gameId)
		if g then
			UI.Toast(("%s %s — get ready!"):format(g.icon, g.name), C.Green)
		end
	end
end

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
	Size = UDim2.fromOffset(680, 112),
	Visible = false,
	BackgroundColor3 = C.PanelLight,
})
local queueText = UI.Label(queueBar, "", 22, {
	Position = UDim2.fromOffset(16, 0),
	Size = UDim2.new(1, -330, 0, 66),
	TextXAlignment = Enum.TextXAlignment.Left,
})
-- waiting time is a good moment to learn the rules
local queueTip = UI.Label(queueBar, "", 16, {
	Position = UDim2.fromOffset(16, 66),
	Size = UDim2.new(1, -32, 0, 40),
	TextXAlignment = Enum.TextXAlignment.Left,
	Font = UI.BodyFont,
	TextColor3 = C.Yellow,
})
UI.Button(queueBar, "PLAY NOW", C.Green, function()
	request("StartNow")
end, { Position = UDim2.new(1, -310, 0, 10), Size = UDim2.fromOffset(150, 48), TextSize = 20 })
UI.Button(queueBar, "LEAVE", C.Red, function()
	request("LeaveQueue")
end, { Position = UDim2.new(1, -150, 0, 10), Size = UDim2.fromOffset(136, 48), TextSize = 20 })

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
	local status = q.countdown >= 0 and ("starts in %ds"):format(q.countdown) or "waiting..."
	queueText.Text = ("%s %s  •  %d/%d  •  %s"):format(g.icon, g.name, q.count, q.max, status)
	local how = Progression.HowTo[mine]
	queueTip.Text = how and ("How to play: %s.  %s."):format(how.steps[1], how.steps[2]) or ""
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
	-- Clicking outside the box closes the menu. Frames let clicks through to
	-- the button behind them, so an invisible button fills the box and eats them.
	local blocker = Instance.new("TextButton")
	blocker.Name = "Blocker"
	blocker.Text = ""
	blocker.AutoButtonColor = false
	blocker.BackgroundTransparency = 1
	blocker.Size = UDim2.fromScale(1, 1)
	blocker.ZIndex = 0
	blocker.Parent = box
	dim.Activated:Connect(function()
		dim.Visible = false
	end)
	local sizeLimit = Instance.new("UISizeConstraint")
	sizeLimit.MaxSize = Vector2.new(w, h)
	sizeLimit.Parent = box
	box.Size = UDim2.new(0.94, 0, 0.88, 0)
	UI.Label(box, title, 40, { Position = UDim2.fromOffset(0, 8), Size = UDim2.new(1, 0, 0, 48), TextColor3 = C.Gold })
	UI.Button(box, "X", C.Red, function()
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
grid(playBody, 270, 232)
-- one big button for "just get me into a game"
playBody.Position = UDim2.fromOffset(16, 132)
playBody.Size = UDim2.new(1, -32, 1, -146)
UI.Button(playBody.Parent, "⚡ QUICK PLAY  —  jump straight into a game", C.Green, function()
	join(nil)
end, { Position = UDim2.fromOffset(28, 66), Size = UDim2.new(1, -56, 0, 56), TextSize = 25 })
local playCards = {}
for i, g in ipairs(Config.Games) do
	local how = Progression.HowTo[g.id]
	-- short games first: easiest for new players
	local card = UI.Panel(playBody, { LayoutOrder = (how and how.minutes or 50) * 10 + i, BackgroundColor3 = g.color:Lerp(C.Panel, 0.55) })
	UI.Label(card, g.icon, 50, { Size = UDim2.new(1, 0, 0, 56), Position = UDim2.fromOffset(0, 4) })
	UI.Label(card, g.name, 23, { Size = UDim2.new(1, -12, 0, 28), Position = UDim2.fromOffset(6, 60) })
	UI.Label(card, g.tagline, 15, { Size = UDim2.new(1, -16, 0, 38), Position = UDim2.fromOffset(8, 88), Font = UI.BodyFont, TextColor3 = C.Text })
	UI.Label(card, Progression.LengthText(g.id), 15, { Size = UDim2.new(1, 0, 0, 20), Position = UDim2.fromOffset(0, 128), Font = UI.BodyFont, TextColor3 = C.Muted })
	local count = UI.Label(card, "", 15, { Size = UDim2.new(1, 0, 0, 20), Position = UDim2.fromOffset(0, 148), Font = UI.BodyFont, TextColor3 = C.Yellow })
	UI.Button(card, "PLAY", C.Green, function()
		join(g.id)
	end, { Size = UDim2.new(1, -24, 0, 46), Position = UDim2.new(0, 12, 1, -56), TextSize = 23 })
	UI.Button(card, "?", C.Blue, function()
		Flow.Rules(g.id)
	end, { Size = UDim2.fromOffset(38, 38), Position = UDim2.new(1, -46, 0, 8), TextSize = 22 })
	-- top-left tag: today's quest game, or a game they haven't tried yet
	local tag = UI.Label(card, "", 14, { Size = UDim2.fromOffset(74, 24), Position = UDim2.fromOffset(10, 10), BackgroundTransparency = 0, Visible = false })
	UI.Corner(tag, 8)
	playCards[g.id] = { count = count, tag = tag }
end

local function refreshPlayCards()
	local questGame = nil
	for _, q in ipairs(profile and profile.quests and profile.quests.list or {}) do
		if q.kind == "game" and q.progress < q.goal then
			questGame = q.game
		end
	end
	for id, c in pairs(playCards) do
		local q = queueState.queues[id]
		if q then
			if q.countdown >= 0 then
				c.count.Text = ("%d/%d joined  •  starts in %ds"):format(q.count, q.max, q.countdown)
			elseif (q.playing or 0) > 0 then
				c.count.Text = ("%d playing now"):format(q.playing)
			else
				c.count.Text = "Starts right away with bots"
			end
		end
		local isNew = profile and profile.playedBy and not profile.playedBy[id]
		c.tag.Visible = questGame == id or isNew == true
		c.tag.Text = questGame == id and "🎯 QUEST" or "NEW"
		c.tag.BackgroundColor3 = questGame == id and C.Orange or C.Purple
	end
end

-- ---------------------------------------------------------------- SHOP
local shopBody = makeModal("shop", "SHOP", 900, 620)
local SLOT_NAMES = {
	{ "cardBack", "🃏 Card Backs" },
	{ "dice", "🎲 Dice" },
	{ "chessSet", "♟️ Chess Sets" },
	{ "gunSkin", "🔫 Revolvers" },
	{ "token", "🎩 Tokens" },
	{ "trail", "✨ Trails" },
	{ "title", "🏷️ Titles" },
}
local shopSlot = "cardBack"
local renderShop -- forward

-- Deal of the Day banner (top of the shop)
local dealBox = UI.Panel(shopBody, {
	Size = UDim2.new(1, -10, 0, 104),
	BackgroundColor3 = Color3.new(1, 1, 1),
})
UI.Gradient(dealBox, Color3.fromRGB(255, 140, 40), Color3.fromRGB(220, 50, 140))
UI.Shine(dealBox, 2)
local dealContent = Instance.new("Frame")
dealContent.BackgroundTransparency = 1
dealContent.Size = UDim2.fromScale(1, 1)
dealContent.Parent = dealBox

local shopTabs = Instance.new("Frame")
shopTabs.BackgroundTransparency = 1
shopTabs.Position = UDim2.fromOffset(0, 116)
shopTabs.Size = UDim2.new(1, 0, 0, 44)
shopTabs.Parent = shopBody
local shopList = Instance.new("Frame")
shopList.BackgroundTransparency = 1
shopList.Position = UDim2.fromOffset(0, 172)
shopList.Size = UDim2.new(1, 0, 0, 10)
shopList.AutomaticSize = Enum.AutomaticSize.Y
shopList.Parent = shopBody
grid(shopList, 190, 236)
UI.List(shopTabs, 6, true)
local tabButtons = {}
for i, s in ipairs(SLOT_NAMES) do
	tabButtons[s[1]] = UI.Button(shopTabs, s[2], C.PanelLight, function()
		shopSlot = s[1]
		renderShop()
	end, { Size = UDim2.fromOffset(118, 40), TextSize = 15, LayoutOrder = i })
end

local function serverNow(): number
	if not profile then
		return os.time()
	end
	return profile.serverTime + (os.clock() - (profile._receivedAt or os.clock()))
end

-- round swatch showing an item's colours (or an icon for titles)
local function swatch(parent: Instance, item, slot: string, size: number, pos: UDim2)
	local sw = Instance.new("Frame")
	sw.Size = UDim2.fromOffset(size, size)
	sw.Position = pos
	sw.BackgroundColor3 = item.color or C.PanelLight
	sw.Parent = parent
	UI.Corner(sw, size)
	UI.Stroke(sw, C.Dark, 3)
	if item.color2 then
		sw.BackgroundColor3 = Color3.new(1, 1, 1)
		local g = Instance.new("UIGradient")
		g.Color = ColorSequence.new(item.color, item.color2)
		g.Rotation = 45
		g.Parent = sw
	end
	if slot == "title" then
		UI.Label(sw, "🏷️", size * 0.5, { Size = UDim2.fromScale(1, 1) })
	elseif slot == "trail" and item.id ~= "none" then
		UI.Label(sw, "✨", size * 0.45, { Size = UDim2.fromScale(1, 1) })
	end
	return sw
end

local function buyItem(slot: string, item, price: number)
	if profile and profile.coins < price then
		Flow.NeedCoins(price - profile.coins)
		return
	end
	local res = request("BuyCosmetic", { slot = slot, id = item.id })
	if res.ok then
		UI.Sound("coin")
		UI.Confetti(60)
		UI.Banner("NEW " .. item.name:upper() .. "!", Config.RarityOf(item).color, 1.6)
	end
end

local function renderDeal()
	clear(dealContent)
	local slot, item, price, secondsLeft = Config.DailyDeal(math.floor(serverNow()))
	UI.Ribbon(dealContent, ("-%d%%"):format(math.floor(Config.DealDiscount * 100 + 0.5)), C.Red)
	swatch(dealContent, item, slot, 76, UDim2.fromOffset(16, 14))
	UI.Label(dealContent, "⚡ DEAL OF THE DAY", 20, { Position = UDim2.fromOffset(108, 8), Size = UDim2.new(0.5, 0, 0, 24), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = C.Yellow })
	UI.Label(dealContent, item.name, 30, { Position = UDim2.fromOffset(108, 32), Size = UDim2.new(0.5, 0, 0, 34), TextXAlignment = Enum.TextXAlignment.Left })
	local rarity = Config.RarityOf(item)
	UI.Label(dealContent, ("%s  •  was %s coins  •  new deal in %dh %dm"):format(rarity.name, UI.Comma(item.price), secondsLeft // 3600, (secondsLeft % 3600) // 60), 15, {
		Position = UDim2.fromOffset(108, 68),
		Size = UDim2.new(0.6, 0, 0, 22),
		TextXAlignment = Enum.TextXAlignment.Left,
		Font = UI.BodyFont,
	})
	local owned = profile and profile.owned[slot] and profile.owned[slot][item.id]
	if owned then
		UI.Button(dealContent, "OWNED", C.PanelLight, nil, { Size = UDim2.fromOffset(190, 56), Position = UDim2.new(1, -206, 0.5, -28) })
	else
		local afford = profile and profile.coins >= price
		UI.PriceButton(dealContent, price, afford and C.Green or C.Red, function()
			buyItem(slot, item, price)
		end, { Size = UDim2.fromOffset(190, 56), Position = UDim2.new(1, -206, 0.5, -28), TextSize = 26 })
	end
end

function renderShop()
	clear(shopList)
	if not profile then
		return
	end
	renderDeal()
	for slot, b in pairs(tabButtons) do
		b.BackgroundColor3 = slot == shopSlot and C.Blue or C.PanelLight
	end
	local dealSlot, dealItem, dealPrice = Config.DailyDeal(math.floor(serverNow()))
	local eventOn = Config.EventActive(serverNow())
	for i, item in ipairs(Config.Cosmetics[shopSlot]) do
		local owned = profile.owned[shopSlot] and profile.owned[shopSlot][item.id]
		if item.event and not eventOn and not owned then
			continue -- limited item, event over
		end
		local equipped = profile.equipped[shopSlot] == item.id
		local rarity = Config.RarityOf(item)
		local card = UI.Panel(shopList, { LayoutOrder = (item.event and eventOn) and i - 100 or i, BackgroundColor3 = Color3.new(1, 1, 1) })
		UI.Gradient(card, rarity.color:Lerp(C.Panel, 0.55), C.Panel)
		local stroke = card:FindFirstChildOfClass("UIStroke")
		if stroke then
			stroke.Color = equipped and C.Green or rarity.color
			stroke.Thickness = 4
		end
		if rarity.name == "LEGENDARY" or rarity.name == "EXCLUSIVE" or rarity.name == "EPIC" then
			UI.Shine(card, rarity.name == "EPIC" and 4 or 2)
		end
		UI.Label(card, rarity.name, 14, { Position = UDim2.fromOffset(0, 6), Size = UDim2.new(1, 0, 0, 18), TextColor3 = rarity.color })
		local sw = swatch(card, item, shopSlot, 84, UDim2.new(0.5, -42, 0, 28))
		if rarity.name == "LEGENDARY" or rarity.name == "EXCLUSIVE" then
			task.spawn(function()
				while sw.Parent do
					UI.Pop(sw, 1.08)
					task.wait(1.4)
				end
			end)
		end
		UI.Label(card, item.name, 20, { Position = UDim2.fromOffset(4, 118), Size = UDim2.new(1, -8, 0, 48) })
		if item.event then
			UI.Label(card, eventOn and "❄️ " .. Config.Event.endsText or "❄️ Limited", 14, {
				Position = UDim2.fromOffset(4, 163),
				Size = UDim2.new(1, -8, 0, 17),
				TextColor3 = Color3.fromRGB(170, 225, 255),
			})
		end
		local isDeal = dealSlot == shopSlot and dealItem.id == item.id
		local price = isDeal and dealPrice or item.price
		if isDeal and not owned then
			UI.Ribbon(card, "DEAL", C.Red)
		end
		local props = { Size = UDim2.new(1, -20, 0, 44), Position = UDim2.new(0, 10, 1, -54), TextSize = 18 }
		if equipped then
			UI.Button(card, "EQUIPPED", C.PanelLight, nil, props)
		elseif owned then
			UI.Button(card, "EQUIP", C.Blue, function()
				request("Equip", { slot = shopSlot, id = item.id })
			end, props)
		elseif item.levelOnly then
			UI.Button(card, "⭐ LEVEL " .. item.levelOnly, C.PanelLight, function()
				openPanel("daily")
				Rewards.SetTab("levels")
			end, props)
		elseif item.eventReward then
			UI.Button(card, "🎁 GIFT HUNT", C.Purple, function()
				openPanel("news")
			end, props)
		elseif item.robuxOnly then
			UI.Button(card, "💎 STORE / SPIN", C.Purple, function()
				openPanel("robux")
			end, props)
		else
			UI.PriceButton(card, price, (profile.coins >= price) and C.Green or C.Red, function()
				buyItem(shopSlot, item, price)
			end, props)
		end
	end
end

-- ---------------------------------------------------------------- ROBUX STORE
local robuxBody = makeModal("robux", "💎 STORE", 900, 640)
UI.List(robuxBody, 14).VerticalAlignment = Enum.VerticalAlignment.Top
UI.Padding(robuxBody, 10)

local BASE_RATE = Monetization.Products.Coins500.coins / Monetization.Products.Coins500.price
local SPIN_RATE = Monetization.Products.Spin1.price

local function section(text: string, order: number)
	UI.Label(robuxBody, text, 26, { LayoutOrder = order, Size = UDim2.new(1, 0, 0, 32), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = C.Gold })
end

local function cardRow(order: number, cellW: number, cellH: number)
	local f = Instance.new("Frame")
	f.BackgroundTransparency = 1
	f.LayoutOrder = order
	f.Size = UDim2.new(1, -10, 0, 0)
	f.AutomaticSize = Enum.AutomaticSize.Y
	f.Parent = robuxBody
	local g = grid(f, cellW, cellH)
	g.CellPadding = UDim2.fromOffset(16, 16)
	return f
end

local function robuxButton(parent: Instance, price: number, onClick: () -> (), props)
	return UI.Button(parent, "R$ " .. UI.Comma(price), C.Green, onClick, props)
end

-- a little pile of coins: more coins for bigger packs
local function coinPile(parent: Instance, count: number, y: number)
	local pile = Instance.new("Frame")
	pile.BackgroundTransparency = 1
	pile.AnchorPoint = Vector2.new(0.5, 0)
	pile.Position = UDim2.new(0.5, 0, 0, y)
	pile.Size = UDim2.fromOffset(120, 70)
	pile.Parent = parent
	local spots = { { 0, 0 }, { -26, 10 }, { 26, 10 }, { -13, -14 }, { 13, -14 }, { 0, -28 } }
	for i = 1, math.min(count, #spots) do
		local s = spots[i]
		UI.Coin(pile, 44, { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, s[1], 0.6, s[2]), ZIndex = 2 + i })
	end
	return pile
end

local function renderRobux()
	clear(robuxBody)
	local order = 1

	-- STARTER PACK hero (one time only)
	local starter = Monetization.Products.StarterPack
	local boughtStarter = profile and profile.bought and profile.bought.StarterPack
	local noSpins = profile and profile.noPaidRandom
	if starter and not boughtStarter and not noSpins then
		local worth = math.floor(starter.coins / BASE_RATE + starter.spins * SPIN_RATE)
		local hero = UI.Panel(robuxBody, { LayoutOrder = order, Size = UDim2.new(1, -10, 0, 170), BackgroundColor3 = Color3.new(1, 1, 1) })
		order += 1
		UI.Gradient(hero, Color3.fromRGB(120, 60, 255), Color3.fromRGB(255, 70, 160))
		local st = hero:FindFirstChildOfClass("UIStroke")
		if st then
			st.Color = C.Gold
			st.Thickness = 4
		end
		UI.Shine(hero, 1.5)
		UI.Ribbon(hero, "ONE TIME ONLY", C.Red)
		local gift = UI.Label(hero, "🎁", 80, { Position = UDim2.fromOffset(14, 30), Size = UDim2.fromOffset(110, 110) })
		task.spawn(function()
			while gift.Parent do
				UI.Pop(gift, 1.15)
				task.wait(1.2)
			end
		end)
		UI.Label(hero, "STARTER PACK", 40, { Position = UDim2.fromOffset(136, 10), Size = UDim2.new(0.55, 0, 0, 46), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = C.Yellow })
		UI.Label(hero, table.concat(starter.contents, "  +  "), 18, { Position = UDim2.fromOffset(136, 60), Size = UDim2.new(0.58, 0, 0, 50), TextXAlignment = Enum.TextXAlignment.Left, Font = UI.BodyFont })
		UI.Label(hero, ("Coins + spins alone cost R$ %d separately — save %d%%!"):format(worth, math.floor((1 - starter.price / worth) * 100)), 16, {
			Position = UDim2.fromOffset(136, 114),
			Size = UDim2.new(0.58, 0, 0, 40),
			TextXAlignment = Enum.TextXAlignment.Left,
			TextColor3 = Color3.fromRGB(190, 255, 200),
		})
		local buy = robuxButton(hero, starter.price, function()
			request("PromptProduct", { key = "StarterPack" })
		end, { Size = UDim2.fromOffset(190, 64), Position = UDim2.new(1, -210, 0.5, -26), TextSize = 30 })
		task.spawn(function()
			while buy.Parent do
				task.wait(2)
				UI.Pop(buy, 1.1)
			end
		end)
	end

	-- COIN PACKS
	section("💰 COIN PACKS", order)
	order += 1
	local coinRow = cardRow(order, 196, 250)
	order += 1
	for i, key in ipairs({ "Coins500", "Coins1500", "Coins5000", "Coins12000" }) do
		local prod = Monetization.Products[key]
		local card = UI.Panel(coinRow, { LayoutOrder = i, BackgroundColor3 = Color3.new(1, 1, 1) })
		UI.Gradient(card, Color3.fromRGB(70, 60, 130):Lerp(C.Gold, i * 0.1), C.Panel)
		if prod.badge then
			local st = card:FindFirstChildOfClass("UIStroke")
			if st then
				st.Color = C.Gold
				st.Thickness = 4
			end
			UI.Shine(card, 2)
		end
		coinPile(card, i + (i > 2 and i - 2 or 0), 18)
		UI.Label(card, UI.Comma(prod.coins), 34, { Position = UDim2.fromOffset(0, 100), Size = UDim2.new(1, 0, 0, 40), TextColor3 = C.Gold })
		local bonus = math.floor((prod.coins / prod.price / BASE_RATE - 1) * 100 + 0.5)
		UI.Label(card, bonus > 0 and ("+%d%% BONUS"):format(bonus) or "coins", 18, { Position = UDim2.fromOffset(0, 142), Size = UDim2.new(1, 0, 0, 24), TextColor3 = bonus > 0 and C.Green or C.Muted })
		if prod.badge then
			UI.Ribbon(card, prod.badge, prod.badge == "BEST VALUE" and C.Red or C.Orange)
		end
		robuxButton(card, prod.price, function()
			request("PromptProduct", { key = key })
		end, { Size = UDim2.new(1, -24, 0, 50), Position = UDim2.new(0, 12, 1, -62), TextSize = 22 })
	end

	-- GAME PASSES
	section("⭐ GAME PASSES — yours forever", order)
	order += 1
	local passRow = cardRow(order, 404, 206)
	order += 1
	local passKeys = {}
	for key in pairs(Monetization.Passes) do
		table.insert(passKeys, key)
	end
	table.sort(passKeys, function(a, b)
		return (Monetization.Passes[a].order or 99) < (Monetization.Passes[b].order or 99)
	end)
	for i, key in ipairs(passKeys) do
		local pass = Monetization.Passes[key]
		local owned = profile and profile.passes and profile.passes[key]
		local color = pass.color or C.Purple
		local card = UI.Panel(passRow, { LayoutOrder = i, BackgroundColor3 = Color3.new(1, 1, 1) })
		UI.Gradient(card, color:Lerp(C.Panel, 0.25), color:Lerp(C.Dark, 0.65))
		UI.Shine(card, 3 + i * 0.4)
		local icon = UI.Label(card, pass.icon or "⭐", 56, { Position = UDim2.fromOffset(10, 20), Size = UDim2.fromOffset(90, 90) })
		task.spawn(function()
			task.wait(i * 0.2)
			while icon.Parent do
				UI.Pop(icon, 1.12)
				task.wait(2)
			end
		end)
		UI.Label(card, pass.name, 28, { Position = UDim2.fromOffset(108, 10), Size = UDim2.new(1, -118, 0, 34), TextXAlignment = Enum.TextXAlignment.Left })
		UI.Label(card, "• " .. table.concat(pass.perks, "\n• "), 15, {
			Position = UDim2.fromOffset(108, 46),
			Size = UDim2.new(1, -118, 0, 90),
			TextXAlignment = Enum.TextXAlignment.Left,
			TextYAlignment = Enum.TextYAlignment.Top,
			Font = UI.BodyFont,
		})
		if key == "VIP" and not owned then
			UI.Ribbon(card, "MOST POPULAR", C.Red)
		end
		local props = { Size = UDim2.new(1, -24, 0, 50), Position = UDim2.new(0, 12, 1, -60), TextSize = 22 }
		if owned then
			UI.Button(card, "OWNED", C.PanelLight, nil, props)
		else
			robuxButton(card, pass.price, function()
				request("PromptPass", { key = key })
			end, props)
		end
	end

	-- LUCKY SPINS
	if not noSpins then
		section("🎡 LUCKY SPINS", order)
		order += 1
		local spinRow = cardRow(order, 260, 200)
		order += 1
		for i, key in ipairs({ "Spin1", "Spin5", "Spin12" }) do
			local prod = Monetization.Products[key]
			local card = UI.Panel(spinRow, { LayoutOrder = i, BackgroundColor3 = Color3.new(1, 1, 1) })
			UI.Gradient(card, Color3.fromRGB(255, 150, 40):Lerp(C.Panel, 0.4), C.Panel)
			UI.Label(card, "🎡", 50, { Position = UDim2.fromOffset(0, 10), Size = UDim2.new(1, 0, 0, 60) })
			UI.Label(card, prod.name, 26, { Position = UDim2.fromOffset(0, 74), Size = UDim2.new(1, 0, 0, 32) })
			local save = math.floor((1 - prod.price / (prod.spins * SPIN_RATE)) * 100 + 0.5)
			if save > 0 then
				UI.Label(card, ("SAVE %d%%"):format(save), 18, { Position = UDim2.fromOffset(0, 106), Size = UDim2.new(1, 0, 0, 24), TextColor3 = C.Green })
			end
			if prod.badge then
				UI.Ribbon(card, prod.badge, C.Red)
				UI.Shine(card, 2)
			end
			robuxButton(card, prod.price, function()
				request("PromptProduct", { key = key })
			end, { Size = UDim2.new(1, -24, 0, 48), Position = UDim2.new(0, 12, 1, -58), TextSize = 22 })
		end
	end

	-- tip jar
	local tip = Monetization.Products.Tip
	local tipRow = UI.Panel(robuxBody, { LayoutOrder = order, Size = UDim2.new(1, -10, 0, 64) })
	UI.Label(tipRow, "🙏 " .. tip.name .. " — keeps new games coming!", 20, { Position = UDim2.fromOffset(16, 0), Size = UDim2.new(0.7, 0, 1, 0), TextXAlignment = Enum.TextXAlignment.Left })
	robuxButton(tipRow, tip.price, function()
		request("PromptProduct", { key = "Tip" })
	end, { Size = UDim2.fromOffset(150, 46), Position = UDim2.new(1, -166, 0.5, -23), TextSize = 20 })
end

-- ---------------------------------------------------------------- SPIN
local spinBody = makeModal("spin", "🎡 LUCKY SPIN", 760, 620)
local wheelHolder = Instance.new("Frame")
wheelHolder.BackgroundTransparency = 1
wheelHolder.Size = UDim2.fromOffset(340, 340)
wheelHolder.Position = UDim2.fromOffset(10, 10)
wheelHolder.Parent = spinBody
local prizes = Monetization.SpinPrizes
local wheel = UI.PieWheel(wheelHolder, UI.WheelSegments(prizes), { Size = UDim2.fromScale(1, 1) })
-- pointer: a gold diamond poking down into the wheel (the ▼ glyph doesn't render)
local pointer = Instance.new("Frame")
pointer.AnchorPoint = Vector2.new(0.5, 0.5)
pointer.Position = UDim2.new(0.5, 0, 0, 0)
pointer.Size = UDim2.fromOffset(30, 30)
pointer.Rotation = 45
pointer.BackgroundColor3 = C.Gold
pointer.ZIndex = 5
pointer.Parent = wheelHolder
UI.Corner(pointer, 4)
UI.Stroke(pointer, C.Dark, 3)
local oddsFrame = Instance.new("Frame")
oddsFrame.BackgroundTransparency = 1
oddsFrame.Position = UDim2.fromOffset(375, 10)
oddsFrame.Size = UDim2.new(1, -385, 0, 300)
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
local spinInfo = UI.Label(spinBody, "", 20, { Position = UDim2.fromOffset(0, 360), Size = UDim2.new(1, 0, 0, 28) })
local spinning = false
local spinGo = UI.Button(spinBody, "SPIN!", C.Orange, nil, { Position = UDim2.new(0.5, -110, 0, 396), Size = UDim2.fromOffset(220, 64), TextSize = 32 })
local buySpins = UI.Button(spinBody, "Buy spins 💎", C.Gold, function()
	openPanel("robux")
end, { Position = UDim2.new(0.5, -90, 0, 470), Size = UDim2.fromOffset(180, 44), TextSize = 18 })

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
	buySpins.Visible = not profile.noPaidRandom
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

-- ---------------------------------------------------------------- REWARDS
Rewards.Init({
	hud = hud,
	makeModal = makeModal,
	request = request,
	join = join,
	getProfile = function()
		return profile
	end,
	serverNow = serverNow,
	openPanel = function(name)
		openPanel(name)
	end,
	closePanels = function()
		closePanels()
	end,
	setDot = function(n: number)
		dailyDot.Visible = n > 0
		dailyDot.Text = tostring(n)
	end,
	isOpen = function()
		return panels.daily ~= nil and panels.daily.dim.Visible
	end,
})

-- ---------------------------------------------------------------- WHAT'S NEW
-- Shown once per Config.Version to returning players, and from the gift hunt
-- pill any time.
local newsBody = makeModal("news", Config.UpdateTitle, 780, 560)
do
	local newsList = Instance.new("Frame")
	newsList.BackgroundTransparency = 1
	newsList.Size = UDim2.new(1, -8, 0, 0)
	newsList.AutomaticSize = Enum.AutomaticSize.Y
	newsList.Parent = newsBody
	UI.List(newsList, 10).VerticalAlignment = Enum.VerticalAlignment.Top
	UI.Padding(newsList, 4)
	for i, note in ipairs(Config.UpdateNotes) do
		local row = UI.Panel(newsList, { LayoutOrder = i, Size = UDim2.new(1, -8, 0, 86), BackgroundColor3 = C.PanelLight })
		UI.Label(row, note.icon, 40, { Position = UDim2.fromOffset(8, 0), Size = UDim2.new(0, 64, 1, 0) })
		UI.Label(row, note.title, 24, { Position = UDim2.fromOffset(84, 6), Size = UDim2.new(1, -96, 0, 30), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = C.Gold })
		UI.Label(row, note.text, 16, { Position = UDim2.fromOffset(84, 36), Size = UDim2.new(1, -96, 0, 44), TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top, Font = UI.BodyFont })
	end
	UI.Button(newsList, "LET'S GO!", C.Green, function()
		-- the daily reward normally pops up on joining; show it after the news
		if Rewards.DailyReady() then
			openPanel("daily")
		else
			closePanels()
		end
	end, { LayoutOrder = 20, Size = UDim2.fromOffset(240, 54), TextSize = 24 })
end

-- Santa's surprise visits: countdown pill + odds/info modal ("santa").
Santa.Init({
	hud = hud,
	UI = UI,
	colors = C,
	makeModal = makeModal,
	openPanel = function(name)
		openPanel(name)
	end,
	join = join,
	request = request,
})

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
		Rewards.PickTab()
		Rewards.Render()
	elseif name == "play" then
		refreshPlayCards()
	end
end

function closePanels()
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
	coinLabel.Text = UI.Comma(p.coins)
	UI.Pop(coinLabel, 1.1)
	storeBadge.Visible = not (p.bought and p.bought.StarterPack)
	fireworksBtn.Visible = (p.passes and p.passes.Fireworks) == true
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

	Seasonal.Start(p.serverTime)
	Seasonal.ApplyGifts(p.winterGifts)
	refreshSpinInfo()
	Rewards.Refresh()
	storeBadge.Visible = storeBadge.Visible and not p.noPaidRandom
	if panels.shop.dim.Visible then
		renderShop()
	end
	if panels.robux.dim.Visible then
		renderRobux()
	end
	if panels.play.dim.Visible then
		refreshPlayCards()
	end
end

-- ===================================================================== matches
local active = nil -- { module, ctx, started, pending }
-- The Leave button lives in the Roblox top bar (next to the menu/chat
-- buttons) so it never sits on top of a game's own corner buttons. Built
-- without UI.Screen because the top bar is too short for the auto-scaler.
local matchHUD = Instance.new("ScreenGui")
do
	local pg = player:WaitForChild("PlayerGui")
	local old = pg:FindFirstChild("MatchHUD")
	if old then
		old:Destroy()
	end
	matchHUD.Name = "MatchHUD"
	matchHUD.ResetOnSpawn = false
	matchHUD.DisplayOrder = 30
	matchHUD.ScreenInsets = Enum.ScreenInsets.TopbarSafeInsets
	matchHUD.Parent = pg
end
matchHUD.Enabled = false
local leaveBtn = UI.Button(matchHUD, "🚪 Leave", C.Red, nil, {
	AnchorPoint = Vector2.new(0, 0.5),
	Position = UDim2.new(0, 6, 0.5, 0),
	Size = UDim2.new(0, 130, 1, -10),
	TextSize = 18,
})
local leaveLimit = Instance.new("UISizeConstraint")
leaveLimit.MaxSize = Vector2.new(130, 44)
leaveLimit.Parent = leaveBtn
local confirmLeave = false
leaveBtn.Activated:Connect(function()
	if not confirmLeave then
		confirmLeave = true
		leaveBtn.Text = "Tap again!"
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
	Seasonal.SetInHub(visible)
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
	Flow.CloseResults()
	Flow.CloseMenus()
	stopActive()
	setHubVisible(false)
	local a = { started = false, pending = {}, module = nil }
	active = a
	if info.showRules then
		-- first time in this game: the server waits for GOT IT (or the timer)
		Flow.Rules(info.gameId, info.rulesTime, function()
			request("Ready")
		end)
	else
		UI.Banner(info.gameName, C.Gold, 1.5)
	end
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

Flow.Init({
	request = request,
	join = join,
	openPanel = function(name)
		openPanel(name)
	end,
	promptVIP = promptVIP,
})

-- After a few matches, ask once (ever) to favourite the game. No reward is
-- offered for it: Roblox doesn't allow paying for favourites.
local function maybeAskFavorite()
	if not profile or profile.askedFavorite or profile.played < 3 or active then
		return
	end
	profile.askedFavorite = true
	request("AskedFavorite")
	pcall(function()
		game:GetService("AvatarEditorService"):PromptSetFavorite(game.PlaceId, Enum.AvatarItemType.Asset, true)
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
	elseif msg == "GiftFound" then
		UI.Sound("win", 0.4)
		UI.Confetti(30)
		UI.Toast(("🎁 Gift %d of %d!  +%d coins"):format(payload.count, payload.total, payload.coins), C.Green)
	elseif msg == "Celebrate" then
		UI.Banner(payload.text, C.Gold, 2.5)
		UI.Confetti(150)
		UI.Sound("win")
	elseif msg == "SantaStatus" or msg == "SantaWarn" or msg == "SantaArrive" or msg == "SantaCollected" then
		Santa.OnEvent(msg, payload)
	elseif msg == "MatchStart" then
		startMatch(payload)
	elseif msg == "MatchEnd" then
		Flow.CloseRules()
		stopActive()
		matchHUD.Enabled = false
		Flow.Results(payload)
	elseif msg == "BackToHub" then
		Flow.CloseResults()
		if not active then
			setHubVisible(true)
			task.delay(2, maybeAskFavorite)
		end
	elseif msg == "MatchAborted" then
		Flow.CloseRules()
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
		end
	end
end)

-- Compact chat window: smaller box and text so it doesn't cover the HUD.
task.spawn(function()
	local TextChatService = game:GetService("TextChatService")
	local win = TextChatService:WaitForChild("ChatWindowConfiguration", 10) :: ChatWindowConfiguration?
	if win then
		win.HeightScale = 0.55
		win.WidthScale = 0.75
		win.TextSize = 13
		win.BackgroundTransparency = 0.45
	end
	local bar = TextChatService:WaitForChild("ChatInputBarConfiguration", 10) :: ChatInputBarConfiguration?
	if bar then
		bar.TextSize = 13
		bar.BackgroundTransparency = 0.3
	end
end)

-- Slowly turn the lobby's Lucky Spin wheel (done locally: smooth, no network).
task.spawn(function()
	local RunService = game:GetService("RunService")
	local hubFolder = workspace:WaitForChild("Hub", 30)
	local model = hubFolder and hubFolder:WaitForChild("SpinWheel", 30)
	if not model then
		return
	end
	local faces = {}
	for _, d in ipairs(model:GetDescendants()) do
		if d.Name == "PieWheel" and d:IsA("GuiObject") then
			table.insert(faces, d)
		end
	end
	if #faces == 0 then
		task.wait(3)
		for _, d in ipairs(model:GetDescendants()) do
			if d.Name == "PieWheel" and d:IsA("GuiObject") then
				table.insert(faces, d)
			end
		end
	end
	local angle = 0
	RunService.RenderStepped:Connect(function(dt)
		angle = (angle + dt * 25) % 360
		for _, f in ipairs(faces) do
			-- the back face is seen mirrored, so turn it the other way
			f.Rotation = (f:FindFirstAncestor("FaceBack") and -angle or angle)
		end
	end)
end)

-- Welcome: new players go straight to picking a first game; returning
-- players see what they can claim today.
task.spawn(function()
	local t0 = os.clock()
	while not profile and os.clock() - t0 < 20 do
		task.wait(0.2)
	end
	task.wait(1.2)
	if not profile or active or queueState.mine ~= "" then
		return
	end
	if profile.played == 0 then
		Flow.Welcome()
	elseif profile.seenUpdate ~= Config.Version then
		openPanel("news")
		request("SeenUpdate")
	elseif Rewards.DailyReady() then
		openPanel("daily")
	else
		UI.Banner("WELCOME BACK!", C.Gold, 2)
	end
end)
