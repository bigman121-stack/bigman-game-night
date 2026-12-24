-- Client side of Santa's surprise visits: a countdown pill in the hub HUD, the
-- "santa" odds/info menu (opened from the pill or the plaza board), hiding the
-- presents this player has already opened (each gift is per-player), and juicy
-- reward popups where each present was unwrapped.

local TweenService = game:GetService("TweenService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))

local Santa = {}

local d = nil -- deps: hud, makeModal, openPanel, join, request
local body = nil
local pill = nil
local statusBig, statusSub = nil, nil

local collected: { [string]: boolean } = {}
local modelById: { [string]: Instance } = {}
local origTrans = setmetatable({}, { __mode = "k" }) -- weak keys: destroyed parts GC freely

local state = {
	phase = "waiting", -- "waiting" | "warn" | "here" | "off"
	nextIn = Config.Santa.interval,
	endsIn = 0,
	receivedAt = os.clock(),
}

local function fmtClock(sec: number): string
	local s = math.max(0, math.ceil(sec))
	return string.format("%d:%02d", s // 60, s % 60)
end

local function pctText(weight: number, total: number): string
	local pct = (weight / math.max(total, 1)) * 100
	local s = string.format("%.1f", pct)
	s = s:gsub("%.0$", "")
	return s .. "%"
end

local function applyStatus(p)
	if type(p) ~= "table" or type(p.phase) ~= "string" then
		return
	end
	state.phase = p.phase
	state.nextIn = tonumber(p.nextIn) or 0
	state.endsIn = tonumber(p.endsIn) or 0
	state.receivedAt = os.clock()
end

local function refreshClocks()
	if not pill or not pill.Parent then
		return
	end
	local elapsed = os.clock() - state.receivedAt
	local C = d.colors
	if state.phase == "off" then
		pill.Visible = false
		if statusBig then
			statusBig.Text = "❄️ Santa's visits are on holiday!"
			statusSub.Text = "His visits run during Winter Game Night."
		end
		return
	end
	pill.Visible = true
	if state.phase == "here" then
		local left = math.max(0, state.endsIn - elapsed)
		pill.Text = ("🎅 SANTA'S HERE!  %s"):format(fmtClock(left))
		pill.BackgroundColor3 = C.Green
		if statusBig then
			statusBig.Text = "🎅 SANTA IS HERE RIGHT NOW!"
			statusBig.TextColor3 = C.Green
			statusSub.Text = left > 0 and ("He flies off in %s — walk over gifts to open them!"):format(fmtClock(left)) or "Santa is flying home — grab the presents he left behind!"
		end
	elseif state.phase == "warn" then
		local left = math.max(0, state.nextIn - elapsed)
		pill.Text = ("🎅 Santa incoming!  %s"):format(fmtClock(left))
		pill.BackgroundColor3 = Color3.fromRGB(215, 55, 65)
		if statusBig then
			statusBig.Text = "🎅 SANTA IS ON HIS WAY!"
			statusBig.TextColor3 = Color3.fromRGB(255, 110, 110)
			statusSub.Text = ("Arriving in about %s! Get into the plaza!"):format(fmtClock(left))
		end
	else
		local left = math.max(0, state.nextIn - elapsed)
		pill.Text = ("🎅 Santa visit in %s"):format(fmtClock(left))
		pill.BackgroundColor3 = C.PanelLight
		if statusBig then
			statusBig.Text = ("🎅 Next surprise visit: %s"):format(fmtClock(left))
			statusBig.TextColor3 = C.Gold
			statusSub.Text = ("Santa visits every %d minutes in the main lobby."):format(math.floor((Config.Santa.interval or 300) / 60))
		end
	end
end

local function buildModal()
	body = d.makeModal("santa", "🎅 SANTA'S GIFT DROPS", 820, 600)
	local box = body.Parent :: Frame
	body.Position = UDim2.fromOffset(16, 68)
	body.Size = UDim2.new(1, -32, 1, -84)

	local content = Instance.new("Frame")
	content.BackgroundTransparency = 1
	content.Size = UDim2.new(1, -8, 0, 0)
	content.AutomaticSize = Enum.AutomaticSize.Y
	content.Parent = body
	d.UI.List(content, 10).VerticalAlignment = Enum.VerticalAlignment.Top
	d.UI.Padding(content, 4)

	local C = d.colors

	-- Status card
	local head = d.UI.Panel(content, { LayoutOrder = 1, Size = UDim2.new(1, -8, 0, 108), BackgroundColor3 = Color3.fromRGB(42, 26, 38) })
	statusBig = d.UI.Label(head, "🎅 Next surprise visit", 32, { Position = UDim2.fromOffset(12, 10), Size = UDim2.new(1, -24, 0, 44), TextColor3 = C.Gold })
	statusSub = d.UI.Label(head, "", 18, { Position = UDim2.fromOffset(12, 58), Size = UDim2.new(1, -24, 0, 40), Font = d.UI.BodyFont, TextColor3 = C.Muted })

	-- How it works
	local how = d.UI.Panel(content, { LayoutOrder = 2, Size = UDim2.new(1, -8, 0, 156), BackgroundColor3 = C.PanelLight })
	d.UI.Label(how, "🎄  Santa circles the plaza on his sleigh and drops waves of parachute presents.", 19, { Position = UDim2.fromOffset(16, 8), Size = UDim2.new(1, -28, 0, 42), Font = d.UI.BodyFont, TextXAlignment = Enum.TextXAlignment.Left })
	d.UI.Label(how, "🎁  Walk over a gift to unwrap it — every player gets their own share of each gift!", 19, { Position = UDim2.fromOffset(16, 52), Size = UDim2.new(1, -28, 0, 42), Font = d.UI.BodyFont, TextXAlignment = Enum.TextXAlignment.Left })
	d.UI.Label(how, "✨  Lots of small treats, and low odds for rare and EXCLUSIVE cosmetics:", 19, { Position = UDim2.fromOffset(16, 98), Size = UDim2.new(1, -28, 0, 44), Font = d.UI.BodyFont, TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = C.Yellow })

	-- Odds list (exact percentages from Config.Santa.loot weights).
	d.UI.Label(content, "🎲  ODDS PER PRESENT", 23, { LayoutOrder = 3, Size = UDim2.new(1, -8, 0, 30), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = C.Gold })
	local total = 0
	for _, entry in ipairs(Config.Santa.loot) do
		total += entry.weight
	end
	for i, entry in ipairs(Config.Santa.loot) do
		local rar = Config.Rarities[entry.rarity] or Config.Rarities[1]
		local isPool = entry.kind == "pool"
		local row = d.UI.Panel(content, { LayoutOrder = 3 + i, Size = UDim2.new(1, -8, 0, isPool and 78 or 56), BackgroundColor3 = C.Panel })
		local badge = d.UI.Label(row, rar.name, 14, { Position = UDim2.fromOffset(12, 12), Size = UDim2.fromOffset(122, 32), BackgroundTransparency = 0, BackgroundColor3 = C.Dark, TextColor3 = rar.color })
		d.UI.Corner(badge, 8)
		d.UI.Label(row, entry.label, 22, { Position = UDim2.fromOffset(148, isPool and 6 or 12), Size = UDim2.new(1, -310, 0, 32), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = entry.rarity >= 3 and rar.color or C.Text })
		if isPool then
			local sub = entry.pool == "exclusive"
				and "Normally Robux-only! Only items you don't already own."
				or "Random coin-shop item you don't own yet (300 coins if you own all)."
			d.UI.Label(row, sub, 14, { Position = UDim2.fromOffset(148, 40), Size = UDim2.new(1, -280, 0, 28), Font = d.UI.BodyFont, TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = C.Muted })
		end
		d.UI.Label(row, pctText(entry.weight, total), 24, { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -16, 0, isPool and 22 or 14), Size = UDim2.fromOffset(108, 32), TextXAlignment = Enum.TextXAlignment.Right, TextColor3 = rar.color })
	end

	-- Rules note + buttons
	d.UI.Label(content, "100% FREE — no Robux needed! You can open up to " .. tostring(Config.Santa.maxPerPlayer) .. " presents per Santa visit so everyone gets a turn.", 15, {
		LayoutOrder = 50, Size = UDim2.new(1, -8, 0, 38), Font = d.UI.BodyFont, TextColor3 = C.Muted,
	})
	d.UI.Button(content, "🦹  PLAY PRESENT HEIST — STEAL THE MOST PRESENTS!", C.Green, function()
		d.join("presentheist")
	end, { LayoutOrder = 51, Size = UDim2.new(1, -8, 0, 64), TextSize = 24 })
	d.UI.Button(content, "❄️  Winter Gift Hunt & Limited Items", C.Blue, function()
		d.openPanel("news")
	end, { LayoutOrder = 52, Size = UDim2.new(1, -8, 0, 50), TextSize = 20 })
	local _ = box
end

local function setHidden(model: Instance)
	for _, desc in ipairs(model:GetDescendants()) do
		if desc:IsA("BasePart") then
			if origTrans[desc] == nil then
				origTrans[desc] = desc.Transparency
			end
			desc.Transparency = 1
			desc.CanTouch = false
		elseif desc:IsA("ParticleEmitter") or desc:IsA("PointLight") then
			desc.Enabled = false
		end
	end
end

local function floatReward(pos: Vector3, text: string, color: Color3)
	if typeof(pos) ~= "Vector3" then
		return
	end
	local att = Instance.new("Attachment")
	att.Name = "SantaRewardPopup"
	att.Parent = workspace.Terrain
	att.WorldPosition = pos
	local bb = Instance.new("BillboardGui")
	bb.Size = UDim2.fromOffset(320, 50)
	bb.AlwaysOnTop = true
	bb.LightInfluence = 0
	bb.MaxDistance = 120
	bb.StudsOffset = Vector3.new(0, 2, 0)
	bb.Parent = att
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Size = UDim2.fromScale(1, 1)
	l.Text = text
	l.TextScaled = true
	l.Font = Enum.Font.FredokaOne
	l.TextColor3 = color
	l.Parent = bb
	local st = Instance.new("UIStroke")
	st.Thickness = 3
	st.Color = Color3.fromRGB(20, 14, 30)
	st.Parent = l
	TweenService:Create(bb, TweenInfo.new(1.5, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { StudsOffset = Vector3.new(0, 9, 0) }):Play()
	task.delay(0.95, function()
		if l.Parent then
			TweenService:Create(l, TweenInfo.new(0.5), { TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
		end
	end)
	task.delay(1.55, function()
		if att.Parent then
			att:Destroy()
		end
	end)
end

local function watchDrops()
	task.spawn(function()
		local hub = workspace:WaitForChild("Hub", 30)
		local drops = hub and hub:WaitForChild("SantaDrops", 30)
		if not drops then
			return
		end
		drops.ChildAdded:Connect(function(ch)
			modelById[ch.Name] = ch
			if collected[ch.Name] then
				task.defer(setHidden, ch)
			end
		end)
		drops.ChildRemoved:Connect(function(ch)
			if modelById[ch.Name] == ch then
				modelById[ch.Name] = nil
			end
		end)
		for _, ch in ipairs(drops:GetChildren()) do
			modelById[ch.Name] = ch
			if collected[ch.Name] then
				setHidden(ch)
			end
		end
	end)
end

-- Returns true if msg was a Santa hub message.
function Santa.OnEvent(msg: string, payload: any): boolean
	if msg == "SantaStatus" then
		applyStatus(payload)
		return true
	elseif msg == "SantaWarn" then
		if d and d.hud.Enabled then
			local secs = type(payload) == "table" and tonumber(payload.seconds) or 30
			d.UI.Toast(("🎅 Santa's on his way! Arriving in ~%ds — head to the plaza!"):format(math.ceil(secs)), Color3.fromRGB(215, 55, 65), 3.5)
			d.UI.Sound("swoosh", 0.4)
		end
		return true
	elseif msg == "SantaArrive" then
		if d and d.hud.Enabled then
			d.UI.Banner("🎅 SANTA'S HERE! GRAB THE GIFTS!", Color3.fromRGB(255, 205, 70), 2.6)
			d.UI.Confetti(70)
			d.UI.Sound("win", 0.45)
		end
		return true
	elseif msg == "SantaCollected" then
		if type(payload) ~= "table" or type(payload.id) ~= "string" then
			return true
		end
		collected[payload.id] = true
		local m = modelById[payload.id]
		if m and m.Parent then
			setHidden(m)
		end
		local col = typeof(payload.color) == "Color3" and payload.color or Color3.new(1, 1, 1)
		floatReward(payload.pos, payload.label or "Gift!", col)
		local rar = tonumber(payload.rarity) or 1
		if payload.big or rar >= 3 then
			d.UI.Sound("win", 0.4)
		else
			d.UI.Sound("coin", 0.45)
		end
		if payload.big or rar >= 4 then
			d.UI.Banner("🎁 " .. tostring(payload.label or "Rare gift!") .. "!", col, 2.6)
			d.UI.Confetti(90)
		end
		return true
	end
	return false
end

function Santa.Init(deps)
	d = deps
	buildModal()
	pill = d.UI.Button(d.hud, "🎅 Santa visit", d.colors.PanelLight, function()
		d.openPanel("santa")
	end, {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 10),
		Size = UDim2.fromOffset(310, 44),
		TextSize = 20,
		Visible = false,
	})
	watchDrops()

	task.spawn(function()
		task.wait(1.5)
		if d.request then
			local res = d.request("GetSantaStatus")
			if res and res.ok and type(res.status) == "table" then
				applyStatus(res.status)
			end
		end
	end)

	task.spawn(function()
		while pill and pill.Parent do
			refreshClocks()
			task.wait(0.5)
		end
	end)
end

return Santa
