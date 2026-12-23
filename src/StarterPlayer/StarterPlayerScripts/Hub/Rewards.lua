-- REWARDS menu (daily streak + quests, playtime gifts, level rewards) and the
-- small quest tracker on the right of the hub HUD. Display only: the server
-- (ProgressService / ShopService) counts and pays everything.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Progression = require(Shared:WaitForChild("Progression"))
local UI = require(Shared:WaitForChild("UIKit"))
local Seasonal = require(script.Parent:WaitForChild("Seasonal"))
local C = UI.Colors
local LEFT = Enum.TextXAlignment.Left

local Rewards = {}

local DAILY_WAIT = 20 * 3600
local d -- dependencies from ClientMain (see Init)
local body, content, tabButtons, tracker, trackerBody, giftPill, huntPill
local tab = "today"
local giftLabels = {} -- index -> button showing its countdown
local shownReady = -1

local function profile()
	return d.getProfile()
end

local function clock(s: number): string
	s = math.max(0, math.ceil(s))
	if s >= 3600 then
		return ("%dh %dm"):format(s // 3600, (s % 3600) // 60)
	end
	return ("%d:%02d"):format(s // 60, s % 60)
end

local function secondsPlayed(): number
	local p = profile()
	if not p or not p.gifts then
		return 0
	end
	return (p.gifts.seconds or 0) + (os.clock() - (p._receivedAt or os.clock()))
end

function Rewards.DailyReady(): (boolean, number)
	local p = profile()
	if not p then
		return false, 0
	end
	local elapsed = d.serverNow() - p.lastDaily
	return elapsed >= DAILY_WAIT, math.max(0, DAILY_WAIT - elapsed)
end

local function questReady(q): boolean
	return not q.claimed and q.progress >= q.goal
end

local function giftReady(i: number): boolean
	local p = profile()
	return p ~= nil and p.gifts ~= nil and not p.gifts.claimed[tostring(i)] and secondsPlayed() >= Progression.Gifts[i].minutes * 60
end

local function levelReady(r): boolean
	local p = profile()
	return p ~= nil and p.level >= r.level and not p.levelClaimed[tostring(r.level)]
end

-- how many things can be claimed: today, gifts, levels
local function counts(): (number, number, number)
	local p = profile()
	if not p or not p.quests or not p.quests.list then
		return 0, 0, 0
	end
	local a, b, c = 0, 0, 0
	if Rewards.DailyReady() then
		a += 1
	end
	for _, q in ipairs(p.quests.list) do
		if questReady(q) then
			a += 1
		end
	end
	for i in ipairs(Progression.Gifts) do
		if giftReady(i) then
			b += 1
		end
	end
	for _, r in ipairs(Progression.Levels) do
		if levelReady(r) then
			c += 1
		end
	end
	return a, b, c
end

local claiming = false
local function claim(name: string, data, text: ((any) -> string)?)
	if claiming then
		return
	end
	claiming = true
	local res = d.request(name, data)
	claiming = false
	if res.ok then
		UI.Sound("win", 0.4)
		UI.Confetti(60)
		UI.Toast("🎉 " .. (text and text(res) or res.text or "Claimed!"), C.Green, 3.5)
	end
end

local function progressBar(parent: Instance, frac: number, pos: UDim2, size: UDim2, color: Color3?)
	local back = Instance.new("Frame")
	back.Position = pos
	back.Size = size
	back.BackgroundColor3 = C.Dark
	back.BorderSizePixel = 0
	back.Parent = parent
	UI.Corner(back, 8)
	local fill = Instance.new("Frame")
	fill.Size = UDim2.fromScale(math.clamp(frac, 0, 1), 1)
	fill.BackgroundColor3 = color or C.Green
	fill.BorderSizePixel = 0
	fill.Parent = back
	UI.Corner(fill, 8)
	return back
end

local function heading(text: string, order: number)
	UI.Label(content, text, 24, { LayoutOrder = order, Size = UDim2.new(1, -20, 0, 30), TextXAlignment = LEFT, TextColor3 = C.Gold })
end

local function row(order: number, height: number, props)
	props = props or {}
	props.LayoutOrder = order
	props.Size = UDim2.new(1, -20, 0, height)
	return UI.Panel(content, props)
end

-- ------------------------------------------------------------------ TODAY
local function renderToday(p)
	heading("🔥 Daily streak", 1)
	local days = Instance.new("Frame")
	days.BackgroundTransparency = 1
	days.LayoutOrder = 2
	days.Size = UDim2.new(1, -20, 0, 104)
	days.Parent = content
	UI.List(days, 8, true)
	local ready, wait = Rewards.DailyReady()
	local streak = p.streak
	-- missing a day (48 h) restarts the streak, same rule as the server
	if ready and d.serverNow() - p.lastDaily > 48 * 3600 then
		streak = 0
	end
	local done = streak == 0 and 0 or ((streak - 1) % 7) + 1
	if ready and done == 7 then
		done = 0
	end
	for day, coins in ipairs(Config.Rewards.dailyStreak) do
		local isNext = ready and day == done + 1
		local box = UI.Panel(days, {
			Size = UDim2.new(1 / 7, -8, 1, -6),
			LayoutOrder = day,
			BackgroundColor3 = day <= done and C.Green:Lerp(C.Dark, 0.35) or (day == 7 and C.Gold:Lerp(C.Dark, 0.3) or C.PanelLight),
		})
		if isNext then
			local st = box:FindFirstChildOfClass("UIStroke")
			if st then
				st.Color = C.Gold
				st.Thickness = 4
			end
		end
		UI.Label(box, "Day " .. day, 17, { Position = UDim2.fromOffset(0, 5), Size = UDim2.new(1, 0, 0, 20) })
		if day <= done then
			UI.Label(box, "✅", 28, { Position = UDim2.fromOffset(0, 28), Size = UDim2.new(1, 0, 0, 36) })
		else
			UI.Coin(box, 32, { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 30) })
		end
		UI.Label(box, tostring(coins), 20, { Position = UDim2.fromOffset(0, 68), Size = UDim2.new(1, 0, 0, 24) })
	end
	if ready then
		local amount = Config.Rewards.dailyStreak[done + 1] * (p.passes.VIP and 2 or 1)
		UI.Button(content, ("CLAIM %d COINS%s"):format(amount, p.passes.VIP and "  (VIP 2x)" or ""), C.Green, function()
			claim("ClaimDaily", nil, function(res)
				return ("+%d coins! Day %d streak"):format(res.coins, res.streak)
			end)
		end, { LayoutOrder = 3, Size = UDim2.fromOffset(300, 50), TextSize = 22 })
	else
		UI.Label(content, "Next daily reward in " .. clock(wait), 18, { LayoutOrder = 3, Size = UDim2.new(1, -20, 0, 24), Font = UI.BodyFont, TextColor3 = C.Muted })
	end

	local left = 86400 - (math.floor(d.serverNow()) % 86400)
	heading("🎯 Daily quests  —  new ones in " .. clock(left), 4)
	for i, q in ipairs(p.quests.list) do
		local claimable = questReady(q)
		local r = row(4 + i, 66, { BackgroundColor3 = q.claimed and C.Panel or C.PanelLight })
		UI.Label(r, q.text, 21, { Position = UDim2.fromOffset(16, 4), Size = UDim2.new(1, -210, 0, 28), TextXAlignment = LEFT, TextColor3 = q.claimed and C.Muted or C.Text })
		progressBar(r, q.progress / q.goal, UDim2.fromOffset(16, 40), UDim2.new(0.36, 0, 0, 14))
		UI.Label(r, ("%d / %d"):format(q.progress, q.goal), 16, { Position = UDim2.new(0.36, 26, 0, 34), Size = UDim2.fromOffset(60, 26), Font = UI.BodyFont, TextXAlignment = LEFT })
		UI.Label(r, "🎁 " .. Progression.RewardText(q), 16, { Position = UDim2.new(0.36, 90, 0, 34), Size = UDim2.new(0.64, -290, 0, 26), Font = UI.BodyFont, TextXAlignment = LEFT, TextColor3 = C.Yellow })
		local props = { Size = UDim2.fromOffset(150, 46), Position = UDim2.new(1, -164, 0.5, -23), TextSize = 20 }
		if q.claimed then
			UI.Label(r, "✅ DONE", 20, props)
		elseif claimable then
			UI.Button(r, "CLAIM!", C.Green, function()
				claim("ClaimQuest", { index = i })
			end, props)
		elseif q.kind == "coin" then
			UI.Button(r, "GO", C.Blue, function()
				d.closePanels()
				UI.Toast("Run around the lobby and grab the gold coins!", C.Gold, 4)
			end, props)
		else
			UI.Button(r, "PLAY", C.Blue, function()
				if q.kind == "game" then
					d.join(q.game)
				else
					d.openPanel("play")
				end
			end, props)
		end
	end
	UI.Label(content, p.quests.bonusPaid and "✅ All quests done — you got a free Lucky Spin!" or "Finish all 3 for a free Lucky Spin 🎡", 19, {
		LayoutOrder = 9,
		Size = UDim2.new(1, -20, 0, 30),
		TextColor3 = C.Orange,
	})
end

-- ------------------------------------------------------------------ GIFTS
local function renderGifts(p)
	UI.Label(content, "Free gifts just for playing today. Lobby and matches both count!", 19, { LayoutOrder = 1, Size = UDim2.new(1, -20, 0, 30), Font = UI.BodyFont, TextColor3 = C.Muted })
	for i, g in ipairs(Progression.Gifts) do
		local claimed = p.gifts.claimed[tostring(i)]
		local r = row(1 + i, 66, { BackgroundColor3 = claimed and C.Panel or C.PanelLight })
		UI.Label(r, "🎁", 38, { Position = UDim2.fromOffset(12, 8), Size = UDim2.fromOffset(50, 50) })
		UI.Label(r, Progression.RewardText(g), 23, { Position = UDim2.fromOffset(76, 6), Size = UDim2.new(1, -260, 0, 30), TextXAlignment = LEFT, TextColor3 = claimed and C.Muted or C.Yellow })
		UI.Label(r, ("Play for %d minutes"):format(g.minutes), 16, { Position = UDim2.fromOffset(76, 36), Size = UDim2.new(1, -260, 0, 22), TextXAlignment = LEFT, Font = UI.BodyFont, TextColor3 = C.Muted })
		local props = { Size = UDim2.fromOffset(150, 46), Position = UDim2.new(1, -164, 0.5, -23), TextSize = 20 }
		if claimed then
			UI.Label(r, "✅ DONE", 20, props)
		else
			giftLabels[i] = UI.Button(r, "", C.PanelLight, function()
				if giftReady(i) then
					claim("ClaimGift", { index = i })
				end
			end, props)
		end
	end
end

local function refreshGiftTimers()
	for i, b in pairs(giftLabels) do
		if b.Parent then
			local left = Progression.Gifts[i].minutes * 60 - secondsPlayed()
			b.Text = left <= 0 and "CLAIM!" or clock(left)
			b.BackgroundColor3 = left <= 0 and C.Green or C.Panel
		end
	end
end

-- ----------------------------------------------------------------- LEVELS
local function renderLevels(p)
	local head = row(0, 84, { BackgroundColor3 = C.PanelLight })
	UI.Label(head, "Level " .. p.level, 28, { Position = UDim2.fromOffset(16, 6), Size = UDim2.fromOffset(180, 36), TextXAlignment = LEFT, TextColor3 = C.Gold })
	progressBar(head, p.xp / p.xpNeeded, UDim2.fromOffset(16, 50), UDim2.new(1, -250, 0, 18))
	UI.Label(head, ("%d / %d XP to level %d"):format(p.xp, p.xpNeeded, p.level + 1), 17, { Position = UDim2.fromOffset(190, 12), Size = UDim2.new(1, -420, 0, 26), Font = UI.BodyFont, TextXAlignment = LEFT })
	local _, _, ready = counts()
	if ready > 0 then
		UI.Button(head, "CLAIM ALL", C.Green, function()
			claim("ClaimLevels")
		end, { Size = UDim2.fromOffset(190, 52), Position = UDim2.new(1, -206, 0.5, -26), TextSize = 22 })
	else
		UI.Label(head, "Finish matches to level up", 17, { Size = UDim2.fromOffset(190, 52), Position = UDim2.new(1, -206, 0.5, -26), Font = UI.BodyFont, TextColor3 = C.Muted })
	end
	for i, r in ipairs(Progression.Levels) do
		local claimed = p.levelClaimed[tostring(r.level)]
		local isReady = levelReady(r)
		-- claimed rewards sink to the bottom so what's next is always in view
		local line = row(claimed and 100 + i or i, 58, { BackgroundColor3 = isReady and C.Green:Lerp(C.Panel, 0.5) or C.Panel })
		UI.Label(line, "LV " .. r.level, 22, { Position = UDim2.fromOffset(12, 0), Size = UDim2.new(0, 76, 1, 0), TextColor3 = claimed and C.Muted or C.Gold })
		if r.item then
			local item = Config.GetCosmetic(r.item.slot, r.item.id)
			local sw = Instance.new("Frame")
			sw.Size = UDim2.fromOffset(38, 38)
			sw.Position = UDim2.new(0, 98, 0.5, -19)
			sw.BackgroundColor3 = item.color2 and Color3.new(1, 1, 1) or item.color or C.PanelLight
			sw.Parent = line
			UI.Corner(sw, 19)
			UI.Stroke(sw, C.Dark, 2)
			if item.color2 then
				local g = Instance.new("UIGradient")
				g.Color = ColorSequence.new(item.color, item.color2)
				g.Rotation = 45
				g.Parent = sw
			elseif r.item.slot == "title" then
				UI.Label(sw, "🏷️", 20, { Size = UDim2.fromScale(1, 1) })
			end
		elseif r.coins then
			UI.Coin(line, 34, { Position = UDim2.new(0, 100, 0.5, -17) })
		else
			UI.Label(line, "🎡", 30, { Position = UDim2.new(0, 98, 0.5, -20), Size = UDim2.fromOffset(40, 40) })
		end
		local kind = r.item and ({ title = " title", dice = " dice", cardBack = " card back", trail = " trail", gunSkin = " revolver", chessSet = " chess set" })[r.item.slot] or ""
		UI.Label(line, Progression.RewardText(r) .. kind, 21, { Position = UDim2.fromOffset(152, 0), Size = UDim2.new(1, -330, 1, 0), TextXAlignment = LEFT, TextColor3 = claimed and C.Muted or C.Text })
		UI.Label(line, claimed and "✅ DONE" or isReady and "READY!" or ("🔒 Level %d"):format(r.level), 18, { Position = UDim2.new(1, -170, 0, 0), Size = UDim2.new(0, 156, 1, 0), TextColor3 = isReady and C.Green or C.Muted })
	end
end

function Rewards.Render()
	local p = profile()
	if not p or not p.quests or not p.quests.list then
		return
	end
	for _, c in ipairs(content:GetChildren()) do
		if c:IsA("GuiObject") then
			c:Destroy()
		end
	end
	giftLabels = {}
	local a, b, c = counts()
	local n = { today = a, gifts = b, levels = c }
	for key, btn in pairs(tabButtons) do
		btn.BackgroundColor3 = key == tab and C.Blue or C.PanelLight
		btn.Text = btn:GetAttribute("Label") .. (n[key] > 0 and ("  (%d)"):format(n[key]) or "")
	end
	if tab == "today" then
		renderToday(p)
	elseif tab == "gifts" then
		renderGifts(p)
		refreshGiftTimers()
	else
		renderLevels(p)
	end
end

function Rewards.SetTab(name: string)
	tab = name
	body.CanvasPosition = Vector2.zero
	Rewards.Render()
end

-- opens on whichever tab has something to claim
function Rewards.PickTab()
	local a, b, c = counts()
	tab = a > 0 and "today" or b > 0 and "gifts" or c > 0 and "levels" or "today"
	body.CanvasPosition = Vector2.zero
end

-- ---------------------------------------------------------------- tracker
local function renderTracker()
	local p = profile()
	if not p or not p.quests or not p.quests.list then
		return
	end
	tracker.Visible = true
	for _, c in ipairs(trackerBody:GetChildren()) do
		if c:IsA("GuiObject") then
			c:Destroy()
		end
	end
	local function line(order: number, text: string, frac: number, status: string, color: Color3)
		local f = Instance.new("Frame")
		f.BackgroundTransparency = 1
		f.LayoutOrder = order
		f.Size = UDim2.new(1, 0, 0, 38)
		f.Parent = trackerBody
		UI.Label(f, text, 15, { Size = UDim2.new(1, -52, 0, 22), TextXAlignment = LEFT, TextWrapped = false, TextTruncate = Enum.TextTruncate.AtEnd, TextColor3 = color })
		UI.Label(f, status, 15, { Position = UDim2.new(1, -52, 0, 0), Size = UDim2.fromOffset(52, 22), TextXAlignment = Enum.TextXAlignment.Right, TextColor3 = color })
		progressBar(f, frac, UDim2.fromOffset(0, 25), UDim2.new(1, 0, 0, 8))
	end
	if p.played == 0 then
		line(0, ("First match: +%d coins"):format(Progression.FirstEverBonus), 0, "0/1", C.Gold)
	end
	for i, q in ipairs(p.quests.list) do
		if q.claimed then
			line(i, q.text, 1, "✅", C.Muted)
		elseif questReady(q) then
			line(i, q.text, 1, "CLAIM", C.Green)
		else
			line(i, q.text, q.progress / q.goal, ("%d/%d"):format(q.progress, q.goal), C.Text)
		end
	end
end

local function refreshPill()
	local p = profile()
	if not p or not p.gifts or not p.gifts.claimed then
		return
	end
	local text, color = "🎁 All gifts claimed today", C.Panel
	for i, g in ipairs(Progression.Gifts) do
		if giftReady(i) then
			text, color = "🎁 FREE GIFT READY!", C.Green
			break
		elseif not p.gifts.claimed[tostring(i)] then
			text, color = "🎁 Free gift in " .. clock(g.minutes * 60 - secondsPlayed()), C.PanelLight
			break
		end
	end
	giftPill.Text = text
	giftPill.BackgroundColor3 = color

	huntPill.Visible = Config.EventActive(d.serverNow())
	local found, total = Seasonal.FoundCount(p.winterGifts), Config.Event.giftsPerDay
	huntPill.Text = found >= total and "❄️ Gift hunt done today!" or ("❄️ Gift hunt  %d / %d"):format(found, total)
end

-- number of things to claim (for the red dot on the REWARDS button)
function Rewards.Ready(): number
	local a, b, c = counts()
	return a + b + c
end

function Rewards.Refresh()
	renderTracker()
	refreshPill()
	d.setDot(Rewards.Ready())
	if d.isOpen() then
		Rewards.Render()
	end
end

-- deps: hud, makeModal, request, openPanel, closePanels, join, getProfile,
--       serverNow, setDot(count), isOpen()
function Rewards.Init(deps)
	d = deps
	body = d.makeModal("daily", "🎁 REWARDS", 860, 600)
	local box = body.Parent :: Frame
	body.Position = UDim2.fromOffset(16, 122)
	body.Size = UDim2.new(1, -32, 1, -136)
	content = Instance.new("Frame")
	content.BackgroundTransparency = 1
	content.Size = UDim2.fromScale(1, 0)
	content.AutomaticSize = Enum.AutomaticSize.Y
	content.Parent = body
	UI.List(content, 8).VerticalAlignment = Enum.VerticalAlignment.Top
	UI.Padding(content, 4)

	local tabs = Instance.new("Frame")
	tabs.BackgroundTransparency = 1
	tabs.Position = UDim2.fromOffset(16, 64)
	tabs.Size = UDim2.new(1, -32, 0, 50)
	tabs.Parent = box
	UI.List(tabs, 10, true)
	tabButtons = {}
	for i, t in ipairs({ { "today", "🎯 TODAY" }, { "gifts", "⏰ FREE GIFTS" }, { "levels", "⭐ LEVEL REWARDS" } }) do
		local b = UI.Button(tabs, t[2], C.PanelLight, function()
			Rewards.SetTab(t[1])
		end, { Size = UDim2.new(1 / 3, -10, 0, 44), TextSize = 19, LayoutOrder = i })
		b:SetAttribute("Label", t[2])
		tabButtons[t[1]] = b
	end

	-- quest tracker: the whole card opens the REWARDS menu
	tracker = Instance.new("Frame")
	tracker.Name = "QuestTracker"
	tracker.BackgroundTransparency = 1
	tracker.AnchorPoint = Vector2.new(1, 0.5)
	tracker.Position = UDim2.new(1, -16, 0.5, 0)
	tracker.Size = UDim2.fromOffset(250, 0)
	tracker.AutomaticSize = Enum.AutomaticSize.Y
	tracker.Visible = false
	tracker.Parent = d.hud
	UI.List(tracker, 8).VerticalAlignment = Enum.VerticalAlignment.Top
	local card = Instance.new("TextButton")
	card.Text = ""
	card.AutoButtonColor = false
	card.BackgroundColor3 = C.Panel
	card.BackgroundTransparency = 0.12
	card.LayoutOrder = 1
	card.Size = UDim2.new(1, 0, 0, 0)
	card.AutomaticSize = Enum.AutomaticSize.Y
	card.Parent = tracker
	UI.Corner(card, 16)
	UI.Stroke(card, C.Dark, 3)
	UI.Padding(card, 12)
	card.Activated:Connect(function()
		d.openPanel("daily")
	end)
	trackerBody = Instance.new("Frame")
	trackerBody.BackgroundTransparency = 1
	trackerBody.Position = UDim2.fromOffset(0, 28)
	trackerBody.Size = UDim2.new(1, 0, 0, 0)
	trackerBody.AutomaticSize = Enum.AutomaticSize.Y
	trackerBody.Parent = card
	UI.List(trackerBody, 4).VerticalAlignment = Enum.VerticalAlignment.Top
	UI.Label(card, "🎯 TODAY'S QUESTS", 18, { Size = UDim2.new(1, 0, 0, 24), TextXAlignment = LEFT, TextColor3 = C.Gold })
	giftPill = UI.Button(tracker, "", C.PanelLight, function()
		d.openPanel("daily")
		Rewards.SetTab("gifts")
	end, { LayoutOrder = 2, Size = UDim2.new(1, 0, 0, 40), TextSize = 17 })
	-- winter gift hunt progress; opens the event page
	huntPill = UI.Button(tracker, "", Color3.fromRGB(56, 132, 220), function()
		d.openPanel("news")
	end, { LayoutOrder = 3, Size = UDim2.new(1, 0, 0, 40), TextSize = 17, Visible = false })

	task.spawn(function()
		while true do
			task.wait(1)
			if profile() then
				refreshPill()
				refreshGiftTimers()
				local n = Rewards.Ready()
				if n ~= shownReady then
					if n > shownReady and shownReady >= 0 and d.hud.Enabled then
						UI.Pop(giftPill, 1.12)
					end
					shownReady = n
					d.setDot(n)
				end
			end
		end
	end)
end

return Rewards
