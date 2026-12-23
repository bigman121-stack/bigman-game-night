-- Deadeye Shootout (client): over-shoulder camera, aiming, HUD, juice.
-- The server owns HP / ammo / hits; this module predicts only cosmetic stuff
-- (muzzle flash, recoil, local ammo tick) and renders what the server says.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local ContextActionService = game:GetService("ContextActionService")
local TweenService = game:GetService("TweenService")
local SoundService = game:GetService("SoundService")
local Debris = game:GetService("Debris")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local D = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Rules"):WaitForChild("DeadEyeData"))

local LocalPlayer = Players.LocalPlayer

local C = {}
local S: any = nil

local RENDER_NAME = "DeadEyeCamera"
local ACTIONS = { "DE_Fire", "DE_Aim", "DE_Reload", "DE_Crouch", "DE_Deadeye", "DE_Dodge" }

-- Built-in Roblox sounds (missing ones simply stay silent).
local SND = {
	shot = "rbxasset://sounds/Rocket shot.wav",
	shot2 = "rbxasset://sounds/snap.wav",
	reload = "rbxasset://sounds/clickfast.wav",
	empty = "rbxasset://sounds/clickfast.wav",
	heart = "rbxasset://sounds/collide.wav",
	hit = "rbxasset://sounds/hit.wav",
	draw = "rbxasset://sounds/unsheath.wav",
	whoosh = "rbxasset://sounds/swoosh.wav",
	warn = "rbxasset://sounds/electronicpingshort.wav",
	win = "rbxasset://sounds/victory.wav",
	bad = "rbxasset://sounds/uuhhh.mp3",
}

local COL = {
	red = Color3.fromRGB(231, 76, 60),
	gold = Color3.fromRGB(255, 200, 40),
	tracer = Color3.fromRGB(255, 226, 140),
	deTracer = Color3.fromRGB(255, 90, 40),
	white = Color3.new(1, 1, 1),
	dark = Color3.fromRGB(15, 12, 28),
	sand = Color3.fromRGB(214, 180, 130),
}

-- Small helpers ------------------------------------------------------------
local function playSound(id: string, vol: number?, speed: number?, at: Vector3?)
	local s = Instance.new("Sound")
	s.SoundId = id
	s.Volume = vol or 0.5
	s.PlaybackSpeed = speed or 1
	if at then
		local att = Instance.new("Attachment")
		att.WorldPosition = at
		att.Parent = workspace.Terrain
		s.RollOffMaxDistance = 260
		s.RollOffMinDistance = 12
		s.Parent = att
		Debris:AddItem(att, 4)
	else
		s.Parent = SoundService
		Debris:AddItem(s, 4)
	end
	s:Play()
end

local function myChar(): Model?
	return LocalPlayer.Character
end

local function myHum(): Humanoid?
	local ch = myChar()
	return ch and ch:FindFirstChildOfClass("Humanoid") or nil
end

local function myHRP(): BasePart?
	local ch = myChar()
	local p = ch and ch:FindFirstChild("HumanoidRootPart")
	if p and p:IsA("BasePart") then
		return p
	end
	return nil
end

local function myHead(): BasePart?
	local ch = myChar()
	local p = ch and ch:FindFirstChild("Head")
	if p and p:IsA("BasePart") then
		return p
	end
	return nil
end

local function agentModel(id: number): Model?
	if not S then
		return nil
	end
	local info = S.agents[id]
	if not info then
		return nil
	end
	if not info.isBot and info.userId and info.userId > 0 then
		local plr = Players:GetPlayerByUserId(info.userId)
		if plr and plr.Character then
			return plr.Character
		end
	end
	local folder = S.ctx.folder
	local bots = folder and folder:FindFirstChild("Bots")
	local m = bots and bots:FindFirstChild("Agent_" .. id)
	if m and m:IsA("Model") then
		return m
	end
	return nil
end

local function modelPart(m: Model?, name: string): BasePart?
	local p = m and m:FindFirstChild(name)
	if p and p:IsA("BasePart") then
		return p
	end
	return nil
end

local function muzzlePos(m: Model?): Vector3?
	local gear = m and m:FindFirstChild("DeadEyeGear")
	local mz = gear and gear:FindFirstChild("Muzzle")
	if mz and mz:IsA("BasePart") then
		return mz.Position
	end
	local h = modelPart(m, "Head")
	return h and h.Position or nil
end

local function agentName(id: number): string
	local info = S and S.agents[id]
	return info and info.name or "?"
end

local function agentColor(id: number): Color3
	local info = S and S.agents[id]
	return info and info.color or COL.white
end

local function fxPart(size: Vector3, cf: CFrame, color: Color3, shape: Enum.PartType?): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Material = Enum.Material.Neon
	p.Color = color
	if shape then
		p.Shape = shape
	end
	p.Size = size
	p.CFrame = cf
	p.Parent = S.fx
	return p
end

-- Effects ------------------------------------------------------------------
local function tracer(o: Vector3, p: Vector3, color: Color3, width: number)
	local dist = (p - o).Magnitude
	if dist < 0.2 then
		return
	end
	local part = fxPart(Vector3.new(width, width, dist), CFrame.lookAt(o, p) * CFrame.new(0, 0, -dist / 2), color)
	part.Transparency = 0.1
	TweenService:Create(part, TweenInfo.new(0.22), { Transparency = 1, Size = Vector3.new(width * 0.3, width * 0.3, dist) }):Play()
	Debris:AddItem(part, 0.3)
end

local function muzzleFlash(pos: Vector3)
	local f = fxPart(Vector3.new(0.9, 0.9, 0.9), CFrame.new(pos), Color3.fromRGB(255, 220, 120), Enum.PartType.Ball)
	local l = Instance.new("PointLight")
	l.Color = Color3.fromRGB(255, 190, 90)
	l.Range = 14
	l.Brightness = 4
	l.Parent = f
	TweenService:Create(f, TweenInfo.new(0.08), { Size = Vector3.new(1.8, 1.8, 1.8), Transparency = 1 }):Play()
	Debris:AddItem(f, 0.1)
end

local function puff(pos: Vector3, color: Color3, size: number)
	local p = fxPart(Vector3.new(size, size, size), CFrame.new(pos), color, Enum.PartType.Ball)
	p.Material = Enum.Material.SmoothPlastic
	p.Transparency = 0.2
	TweenService:Create(p, TweenInfo.new(0.4, Enum.EasingStyle.Quad), { Size = Vector3.new(size * 3, size * 3, size * 3), Transparency = 1 }):Play()
	Debris:AddItem(p, 0.45)
end

local function floatText(pos: Vector3, text: string, color: Color3, big: boolean?)
	local anchor = fxPart(Vector3.new(0.2, 0.2, 0.2), CFrame.new(pos), color)
	anchor.Transparency = 1
	local bb = Instance.new("BillboardGui")
	bb.Size = UDim2.fromOffset(big and 220 or 140, big and 64 or 44)
	bb.StudsOffset = Vector3.new(0, 1, 0)
	bb.AlwaysOnTop = true
	bb.LightInfluence = 0
	bb.MaxDistance = 300
	bb.Parent = anchor
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Size = UDim2.fromScale(1, 1)
	l.Font = Enum.Font.FredokaOne
	l.TextScaled = true
	l.Text = text
	l.TextColor3 = color
	l.TextStrokeTransparency = 0
	l.TextStrokeColor3 = COL.dark
	l.Parent = bb
	TweenService:Create(bb, TweenInfo.new(0.9, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { StudsOffset = Vector3.new((math.random() - 0.5) * 2, 4, 0) }):Play()
	TweenService:Create(l, TweenInfo.new(0.5, Enum.EasingStyle.Quad, Enum.EasingDirection.In, 0, false, 0.45), { TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
	Debris:AddItem(anchor, 1)
end

local function flashModel(m: Model?, color: Color3)
	if not m then
		return
	end
	local h = Instance.new("Highlight")
	h.Adornee = m
	h.FillColor = color
	h.FillTransparency = 0.25
	h.OutlineTransparency = 1
	h.DepthMode = Enum.HighlightDepthMode.Occluded
	h.Parent = S.fx
	Debris:AddItem(h, 0.12)
end

local function addShake(amount: number)
	S.shake = math.min(2, S.shake + amount)
end

local function edgeFlash(color: Color3, strength: number)
	local v = S.ui.vignette
	v.Color = color
	v.Transparency = 1 - strength
	TweenService:Create(v, TweenInfo.new(0.45), { Transparency = 1 }):Play()
end

-- HUD ----------------------------------------------------------------------
local function setBar(fill: Frame, frac: number)
	frac = math.clamp(frac, 0, 1)
	TweenService:Create(fill, TweenInfo.new(0.15), { Size = UDim2.fromScale(frac, 1) }):Play()
	fill.BackgroundColor3 = Color3.fromRGB(231, 76, 60):Lerp(Color3.fromRGB(46, 204, 113), frac)
end

local function updateMyHP()
	local hp = S.hp[S.myId] or 0
	setBar(S.ui.hpFill, hp / D.MAX_HP)
	S.ui.hpText.Text = tostring(math.max(0, math.floor(hp))) .. " HP"
end

local function updateAmmo()
	for i, b in ipairs(S.ui.bullets) do
		b.BackgroundColor3 = (i <= S.ammo) and COL.gold or Color3.fromRGB(60, 55, 80)
	end
	if S.reloading then
		S.ui.ammoText.Text = "RELOADING..."
		S.ui.ammoText.TextColor3 = COL.red
	elseif S.ammo <= 0 then
		S.ui.ammoText.Text = "EMPTY — press R"
		S.ui.ammoText.TextColor3 = COL.red
	else
		S.ui.ammoText.Text = S.ammo .. " / " .. D.CYLINDER
		S.ui.ammoText.TextColor3 = COL.white
	end
end

local function updateMeter()
	local ui = S.ui
	ui.deFill.Size = UDim2.fromScale(math.clamp(S.meter / 100, 0, 1), 1)
	if S.deOn then
		ui.deText.Text = "DEADEYE " .. string.rep("● ", S.deShots)
		ui.deText.TextColor3 = COL.red
	elseif S.meter >= 100 then
		ui.deText.Text = "DEADEYE READY — Q"
		ui.deText.TextColor3 = COL.gold
	else
		ui.deText.Text = "DEADEYE " .. math.floor(S.meter) .. "%"
		ui.deText.TextColor3 = Color3.fromRGB(230, 220, 190)
	end
end

local function updateHeader()
	for i, id in ipairs(S.order) do
		local pip = S.ui.pips[id]
		if pip then
			local w = S.wins[i] or 0
			pip.stars.Text = string.rep("⭐", w) .. string.rep("⚪", math.max(0, D.WINS_NEEDED - w))
		end
	end
	S.ui.roundText.Text = S.round > 0 and ("ROUND " .. S.round) or "DEADEYE SHOOTOUT"
end

local function killFeed(text: string, color: Color3)
	local feed = S.ui.feed
	local f = Instance.new("Frame")
	f.Size = UDim2.new(1, 0, 0, 30)
	f.BackgroundColor3 = Color3.fromRGB(20, 16, 30)
	f.BackgroundTransparency = 0.25
	f.BorderSizePixel = 0
	f.LayoutOrder = -math.floor(os.clock() * 100)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 8)
	corner.Parent = f
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Size = UDim2.new(1, -12, 1, 0)
	l.Position = UDim2.fromOffset(6, 0)
	l.Font = Enum.Font.GothamBold
	l.TextSize = 16
	l.TextXAlignment = Enum.TextXAlignment.Right
	l.TextColor3 = color
	l.Text = text
	l.Parent = f
	f.Parent = feed
	S.ctx.UI.Pop(f, 1.1)
	Debris:AddItem(f, 6)
	local frames = {}
	for _, ch in ipairs(feed:GetChildren()) do
		if ch:IsA("Frame") then
			table.insert(frames, ch)
		end
	end
	if #frames > 5 then
		table.sort(frames, function(a, b)
			return a.LayoutOrder > b.LayoutOrder
		end)
		frames[1]:Destroy()
	end
end

local function showHitmarker(head: boolean, kill: boolean)
	local hm = S.ui.hitmarker
	local col = kill and COL.red or (head and Color3.fromRGB(255, 120, 60) or COL.white)
	for _, line in ipairs(hm:GetChildren()) do
		if line:IsA("Frame") then
			line.BackgroundColor3 = col
			line.BackgroundTransparency = 0
			TweenService:Create(line, TweenInfo.new(0.3), { BackgroundTransparency = 1 }):Play()
		end
	end
	S.ctx.UI.Pop(hm, kill and 1.8 or 1.35)
end

local function buildUI()
	local UI = S.ctx.UI
	local gui = UI.Screen("DeadEyeUI", 10)
	S.gui = gui
	local ui = {}
	S.ui = ui

	-- letterbox for the faceoff
	ui.boxTop = Instance.new("Frame")
	ui.boxTop.BackgroundColor3 = Color3.new(0, 0, 0)
	ui.boxTop.BorderSizePixel = 0
	ui.boxTop.Size = UDim2.fromScale(1, 0)
	ui.boxTop.Parent = gui
	ui.boxBot = ui.boxTop:Clone()
	ui.boxBot.AnchorPoint = Vector2.new(0, 1)
	ui.boxBot.Position = UDim2.fromScale(0, 1)
	ui.boxBot.Parent = gui

	-- incoming / damage edge glow
	local vf = Instance.new("Frame")
	vf.BackgroundTransparency = 1
	vf.AnchorPoint = Vector2.new(0.5, 0.5)
	vf.Position = UDim2.fromScale(0.5, 0.5)
	vf.Size = UDim2.new(1, -36, 1, -36)
	vf.Parent = gui
	local vs = Instance.new("UIStroke")
	vs.Thickness = 36
	vs.Color = COL.red
	vs.Transparency = 1
	vs.Parent = vf
	ui.vignette = vs

	-- header
	local header = UI.Panel(gui, {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 10),
		Size = UDim2.fromOffset(460, 86),
		BackgroundColor3 = Color3.fromRGB(70, 42, 26),
	})
	ui.roundText = UI.Label(header, "DEADEYE SHOOTOUT", 22, { Position = UDim2.fromOffset(0, 4), Size = UDim2.new(1, 0, 0, 26), TextColor3 = COL.gold })
	ui.timer = UI.Label(header, "", 18, { Position = UDim2.fromOffset(0, 28), Size = UDim2.new(1, 0, 0, 20) })
	local pipRow = Instance.new("Frame")
	pipRow.BackgroundTransparency = 1
	pipRow.Position = UDim2.fromOffset(8, 50)
	pipRow.Size = UDim2.new(1, -16, 0, 32)
	pipRow.Parent = header
	UI.List(pipRow, 6, true)
	ui.pips = {}
	for i, id in ipairs(S.order) do
		local info = S.agents[id]
		local pip = Instance.new("Frame")
		pip.Size = UDim2.fromOffset(104, 32)
		pip.BackgroundColor3 = info.color
		pip.BackgroundTransparency = 0.35
		pip.LayoutOrder = i
		pip.Parent = pipRow
		UI.Corner(pip, 8)
		local nm = info.name
		if #nm > 11 then
			nm = string.sub(nm, 1, 10) .. "…"
		end
		local nameL = UI.Label(pip, nm, 12, { Size = UDim2.new(1, 0, 0, 16), Position = UDim2.fromOffset(0, 0) })
		local stars = UI.Label(pip, "⚪⚪", 14, { Size = UDim2.new(1, 0, 0, 16), Position = UDim2.fromOffset(0, 15), TextColor3 = COL.gold })
		ui.pips[id] = { frame = pip, name = nameL, stars = stars }
	end

	-- my HP + Deadeye
	local hpPanel = UI.Panel(gui, {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 16, 1, -16),
		Size = UDim2.fromOffset(300, 104),
		BackgroundColor3 = Color3.fromRGB(70, 42, 26),
	})
	UI.Label(hpPanel, agentName(S.myId), 18, { Position = UDim2.fromOffset(12, 6), Size = UDim2.new(1, -24, 0, 22), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = agentColor(S.myId) })
	local hpBg = Instance.new("Frame")
	hpBg.BackgroundColor3 = Color3.fromRGB(30, 22, 18)
	hpBg.BorderSizePixel = 0
	hpBg.Position = UDim2.fromOffset(12, 32)
	hpBg.Size = UDim2.new(1, -24, 0, 26)
	hpBg.Parent = hpPanel
	UI.Corner(hpBg, 8)
	ui.hpFill = Instance.new("Frame")
	ui.hpFill.BorderSizePixel = 0
	ui.hpFill.Size = UDim2.fromScale(1, 1)
	ui.hpFill.BackgroundColor3 = Color3.fromRGB(46, 204, 113)
	ui.hpFill.Parent = hpBg
	UI.Corner(ui.hpFill, 8)
	ui.hpText = UI.Label(hpBg, "100 HP", 16, { Size = UDim2.fromScale(1, 1), ZIndex = 3 })
	local deBg = hpBg:Clone()
	for _, ch in ipairs(deBg:GetChildren()) do
		if not ch:IsA("UICorner") then
			ch:Destroy()
		end
	end
	deBg.Position = UDim2.fromOffset(12, 66)
	deBg.Size = UDim2.new(1, -24, 0, 26)
	deBg.Parent = hpPanel
	ui.deFill = Instance.new("Frame")
	ui.deFill.BorderSizePixel = 0
	ui.deFill.Size = UDim2.fromScale(0, 1)
	ui.deFill.BackgroundColor3 = COL.gold
	ui.deFill.Parent = deBg
	UI.Corner(ui.deFill, 8)
	ui.deText = UI.Label(deBg, "DEADEYE 0%", 15, { Size = UDim2.fromScale(1, 1), ZIndex = 3 })

	-- ammo
	local ammoPanel = UI.Panel(gui, {
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -16, 1, -16),
		Size = UDim2.fromOffset(250, 104),
		BackgroundColor3 = Color3.fromRGB(70, 42, 26),
	})
	local row = Instance.new("Frame")
	row.BackgroundTransparency = 1
	row.Position = UDim2.fromOffset(10, 10)
	row.Size = UDim2.new(1, -20, 0, 36)
	row.Parent = ammoPanel
	UI.List(row, 8, true)
	ui.bullets = {}
	for i = 1, D.CYLINDER do
		local b = Instance.new("Frame")
		b.Size = UDim2.fromOffset(24, 36)
		b.BackgroundColor3 = COL.gold
		b.LayoutOrder = i
		b.Parent = row
		UI.Corner(b, 10)
		UI.Stroke(b, COL.dark, 2)
		table.insert(ui.bullets, b)
	end
	ui.ammoText = UI.Label(ammoPanel, "6 / 6", 18, { Position = UDim2.fromOffset(0, 48), Size = UDim2.new(1, 0, 0, 22) })
	ui.dodgeText = UI.Label(ammoPanel, "ROLL [F] ready", 14, { Position = UDim2.fromOffset(0, 74), Size = UDim2.new(1, 0, 0, 20), TextColor3 = Color3.fromRGB(200, 230, 255) })

	-- kill feed
	local feed = Instance.new("Frame")
	feed.BackgroundTransparency = 1
	feed.AnchorPoint = Vector2.new(1, 0)
	feed.Position = UDim2.new(1, -16, 0, 110)
	feed.Size = UDim2.fromOffset(330, 200)
	feed.Parent = gui
	local fl = Instance.new("UIListLayout")
	fl.Padding = UDim.new(0, 4)
	fl.SortOrder = Enum.SortOrder.LayoutOrder
	fl.HorizontalAlignment = Enum.HorizontalAlignment.Right
	fl.Parent = feed
	ui.feed = feed

	-- crosshair
	local ch = Instance.new("Frame")
	ch.BackgroundTransparency = 1
	ch.AnchorPoint = Vector2.new(0.5, 0.5)
	ch.Position = UDim2.fromScale(0.5, 0.5)
	ch.Size = UDim2.fromOffset(40, 40)
	ch.Parent = gui
	ui.cross = ch
	ui.crossLines = {}
	local defs = {
		{ UDim2.new(0.5, 0, 0, 0), UDim2.fromOffset(2, 12), Vector2.new(0.5, 0) },
		{ UDim2.new(0.5, 0, 1, 0), UDim2.fromOffset(2, 12), Vector2.new(0.5, 1) },
		{ UDim2.new(0, 0, 0.5, 0), UDim2.fromOffset(12, 2), Vector2.new(0, 0.5) },
		{ UDim2.new(1, 0, 0.5, 0), UDim2.fromOffset(12, 2), Vector2.new(1, 0.5) },
		{ UDim2.fromScale(0.5, 0.5), UDim2.fromOffset(4, 4), Vector2.new(0.5, 0.5) },
	}
	for _, d in ipairs(defs) do
		local l = Instance.new("Frame")
		l.BorderSizePixel = 0
		l.BackgroundColor3 = COL.white
		l.Position = d[1]
		l.Size = d[2]
		l.AnchorPoint = d[3]
		l.Parent = ch
		local st = Instance.new("UIStroke")
		st.Thickness = 1
		st.Color = COL.dark
		st.Parent = l
		table.insert(ui.crossLines, l)
	end
	local hm = Instance.new("Frame")
	hm.BackgroundTransparency = 1
	hm.AnchorPoint = Vector2.new(0.5, 0.5)
	hm.Position = UDim2.fromScale(0.5, 0.5)
	hm.Size = UDim2.fromOffset(36, 36)
	hm.Parent = gui
	for _, rot in ipairs({ 45, -45 }) do
		local l = Instance.new("Frame")
		l.BorderSizePixel = 0
		l.AnchorPoint = Vector2.new(0.5, 0.5)
		l.Position = UDim2.fromScale(0.5, 0.5)
		l.Size = UDim2.fromOffset(34, 3)
		l.Rotation = rot
		l.BackgroundTransparency = 1
		l.BackgroundColor3 = COL.white
		l.Parent = hm
	end
	ui.hitmarker = hm

	ui.status = UI.Label(gui, "", 18, {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0.5, 34),
		Size = UDim2.fromOffset(420, 24),
		TextColor3 = Color3.fromRGB(255, 230, 180),
	})
	ui.steady = UI.Label(gui, "STEADY...", 54, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.28),
		Size = UDim2.fromScale(0.8, 0.1),
		TextScaled = true,
		TextColor3 = Color3.fromRGB(255, 230, 190),
		Visible = false,
	})
	ui.hint = UI.Label(gui, "", 16, {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -130),
		Size = UDim2.fromOffset(600, 20),
		TextColor3 = Color3.fromRGB(230, 220, 200),
	})
	ui.spectate = UI.Label(gui, "", 18, {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -100),
		Size = UDim2.fromOffset(600, 24),
		TextColor3 = Color3.fromRGB(200, 200, 255),
		Visible = false,
	})

	updateAmmo()
	updateMeter()
	updateMyHP()
	updateHeader()
end

-- Billboards (names + HP over every cowboy) ---------------------------------
local function ensureBillboard(id: number)
	if id == S.myId then
		return
	end
	local info = S.agents[id]
	if not info then
		return
	end
	local bb = S.boards[id]
	if not bb then
		bb = Instance.new("BillboardGui")
		bb.Name = "DE_" .. id
		bb.Size = UDim2.fromOffset(150, 46)
		bb.StudsOffset = Vector3.new(0, 3.4, 0)
		bb.AlwaysOnTop = true
		bb.LightInfluence = 0
		bb.MaxDistance = 220
		bb.Parent = S.bbFolder
		local nm = Instance.new("TextLabel")
		nm.BackgroundTransparency = 1
		nm.Size = UDim2.new(1, 0, 0, 22)
		nm.Font = Enum.Font.FredokaOne
		nm.TextScaled = true
		nm.Text = info.name
		nm.TextColor3 = info.outlaw and Color3.fromRGB(255, 120, 90) or info.color
		nm.TextStrokeTransparency = 0
		nm.Parent = bb
		local bg = Instance.new("Frame")
		bg.Name = "Bg"
		bg.BorderSizePixel = 0
		bg.BackgroundColor3 = Color3.fromRGB(30, 22, 18)
		bg.Position = UDim2.new(0.1, 0, 0, 26)
		bg.Size = UDim2.new(0.8, 0, 0, 10)
		bg.Parent = bb
		local fill = Instance.new("Frame")
		fill.Name = "Fill"
		fill.BorderSizePixel = 0
		fill.Size = UDim2.fromScale(1, 1)
		fill.BackgroundColor3 = Color3.fromRGB(46, 204, 113)
		fill.Parent = bg
		S.boards[id] = bb
	end
	local m = agentModel(id)
	local head = modelPart(m, "Head")
	if bb.Adornee ~= head then
		bb.Adornee = head
	end
	local bg = bb:FindFirstChild("Bg")
	local fill = bg and bg:FindFirstChild("Fill")
	if fill and fill:IsA("Frame") then
		local frac = (S.hp[id] or 0) / math.max(1, info.maxHp or D.MAX_HP)
		fill.Size = UDim2.fromScale(math.clamp(frac, 0, 1), 1)
		fill.BackgroundColor3 = Color3.fromRGB(231, 76, 60):Lerp(Color3.fromRGB(46, 204, 113), math.clamp(frac, 0, 1))
	end
	bb.Enabled = S.aliveMap[id] ~= false
end

local function refreshBoards()
	for id in pairs(S.agents) do
		ensureBillboard(id)
	end
	for id, bb in pairs(S.boards) do
		if not S.agents[id] then
			bb:Destroy()
			S.boards[id] = nil
		end
	end
end

local function speech(id: number, text: string)
	local m = agentModel(id)
	local head = modelPart(m, "Head")
	if not head then
		S.ctx.UI.Toast(agentName(id) .. ": “" .. text .. "”", Color3.fromRGB(90, 60, 40), 2.5)
		return
	end
	local bb = Instance.new("BillboardGui")
	bb.Size = UDim2.fromOffset(260, 56)
	bb.StudsOffset = Vector3.new(0, 6, 0)
	bb.AlwaysOnTop = true
	bb.LightInfluence = 0
	bb.MaxDistance = 200
	bb.Adornee = head
	bb.Parent = S.bbFolder
	local f = Instance.new("TextLabel")
	f.Size = UDim2.fromScale(1, 1)
	f.BackgroundColor3 = Color3.fromRGB(250, 240, 220)
	f.TextColor3 = Color3.fromRGB(60, 35, 20)
	f.Font = Enum.Font.GothamBold
	f.TextScaled = true
	f.Text = "“" .. text .. "”"
	f.Parent = bb
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 12)
	corner.Parent = f
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, 8)
	pad.PaddingRight = UDim.new(0, 8)
	pad.PaddingTop = UDim.new(0, 4)
	pad.PaddingBottom = UDim.new(0, 4)
	pad.Parent = f
	S.ctx.UI.Pop(f, 1.3)
	Debris:AddItem(bb, 2.8)
end

-- Camera / aim ---------------------------------------------------------------
local function faceCentre()
	local hrp = myHRP()
	if not hrp then
		return
	end
	local d = S.ctx.origin.Position - hrp.Position
	d = Vector3.new(d.X, 0, d.Z)
	if d.Magnitude > 0.1 then
		d = d.Unit
		S.yaw = math.atan2(-d.X, -d.Z)
		S.pitch = -0.04
	end
end

local function aimData(): (Vector3?, Vector3?)
	local cam = workspace.CurrentCamera
	local head = myHead()
	if not head then
		return nil, nil
	end
	local vp = cam.ViewportSize
	local ray = cam:ViewportPointToRay(vp.X / 2, vp.Y / 2)
	local startDist = math.max(0, (head.Position - ray.Origin):Dot(ray.Direction))
	local start = ray.Origin + ray.Direction * startDist
	S.aimParams.FilterDescendantsInstances = { myChar() or S.fx, S.fx }
	local res = workspace:Raycast(start, ray.Direction * D.RANGE, S.aimParams)
	local point = res and res.Position or (start + ray.Direction * D.RANGE)
	local origin = head.Position
	local dir = point - origin
	if dir.Magnitude < 0.5 then
		dir = ray.Direction
	end
	return origin, dir.Unit
end

local function aliveIds(): { number }
	local list = {}
	for _, id in ipairs(S.order) do
		if id ~= S.myId and S.aliveMap[id] ~= false then
			table.insert(list, id)
		end
	end
	return list
end

local function cycleSpectate()
	local list = aliveIds()
	if #list == 0 then
		S.spectate = nil
		return
	end
	local idx = table.find(list, S.spectate or -1) or 0
	S.spectate = list[(idx % #list) + 1]
	S.ui.spectate.Text = "SPECTATING " .. agentName(S.spectate) .. "  ·  click / tap FIRE to switch"
end

local function onRender(dt: number)
	if not S then
		return
	end
	local cam = workspace.CurrentCamera
	if cam.CameraType ~= Enum.CameraType.Scriptable then
		cam.CameraType = Enum.CameraType.Scriptable
	end
	-- hold Alt to free the mouse (menus / leave button); otherwise lock for aiming
	local freeMouse = UserInputService:IsKeyDown(Enum.KeyCode.LeftAlt)
	if UserInputService.MouseEnabled then
		UserInputService.MouseBehavior = freeMouse and Enum.MouseBehavior.Default or Enum.MouseBehavior.LockCenter
		UserInputService.MouseIconEnabled = freeMouse
	end
	local md = freeMouse and Vector2.zero or UserInputService:GetMouseDelta()
	local sens = S.aiming and 0.0022 or 0.0035
	if S.deOn then
		sens *= 0.75
	end
	S.yaw -= md.X * sens + S.touchDelta.X * 0.007
	S.pitch -= md.Y * sens + S.touchDelta.Y * 0.007
	S.touchDelta = Vector2.zero
	if S.padLook.Magnitude > 0.15 then
		S.yaw -= S.padLook.X * dt * 3
		S.pitch += S.padLook.Y * dt * 2
	end
	S.pitch = math.clamp(S.pitch, -1.2, 1.0)

	-- who are we looking at?
	local subject: Model? = nil
	if S.alive then
		subject = myChar()
	else
		if S.spectate and S.aliveMap[S.spectate] == false then
			cycleSpectate()
		end
		subject = S.spectate and agentModel(S.spectate) or myChar()
	end
	local hrp = modelPart(subject, "HumanoidRootPart")
	if hrp then
		local focus = hrp.Position + Vector3.new(0, 2, 0)
		local rot = CFrame.Angles(0, S.yaw, 0) * CFrame.Angles(S.pitch, 0, 0)
		local offset = Vector3.new(2.4, 0.8, 9)
		if S.aiming then
			offset = Vector3.new(1.9, 0.5, 5.2)
		elseif S.phase == "FACEOFF" then
			offset = Vector3.new(2.6, 0.6, 7.5)
		end
		local desired = (CFrame.new(focus) * rot * CFrame.new(offset)).Position
		local diff = desired - focus
		S.camParams.FilterDescendantsInstances = { subject :: Instance, S.fx, myChar() or S.fx }
		local res = workspace:Raycast(focus, diff, S.camParams)
		local camPos = desired
		if res then
			camPos = focus + diff.Unit * math.max(0.5, (res.Position - focus).Magnitude - 0.4)
		end
		local cf = CFrame.new(camPos) * rot
		if S.shake > 0 then
			local s = S.shake
			cf *= CFrame.Angles((math.random() - 0.5) * 0.03 * s, (math.random() - 0.5) * 0.03 * s, 0)
			S.shake = math.max(0, S.shake - dt * 3)
		end
		cam.CFrame = cf
	end
	local targetFov = S.deOn and 56 or (S.aiming and 55 or 70)
	cam.FieldOfView += (targetFov - cam.FieldOfView) * math.min(1, dt * 10)

	-- shift-lock style: character faces where the camera looks
	if S.alive then
		local mh = myHRP()
		local hum = myHum()
		if mh and hum and not hum.PlatformStand then
			hum.AutoRotate = false
			mh.CFrame = CFrame.new(mh.Position) * CFrame.Angles(0, S.yaw, 0)
		end
	end

	-- HUD text
	local now = os.clock()
	if S.endsAt and S.phase == "SHOOTOUT" then
		local left = math.max(0, S.endsAt - workspace:GetServerTimeNow())
		S.ui.timer.Text = string.format("%d:%02d", math.floor(left / 60), math.floor(left % 60))
		S.ui.timer.TextColor3 = left < 15 and COL.red or COL.white
	elseif S.phase == "FACEOFF" then
		S.ui.timer.Text = "FACEOFF — don't touch that trigger"
		S.ui.timer.TextColor3 = COL.white
	elseif S.phase == "DRAW" then
		S.ui.timer.Text = "DRAW!"
		S.ui.timer.TextColor3 = COL.red
	else
		S.ui.timer.Text = ""
	end
	local status = ""
	if not S.alive then
		status = ""
	elseif now < S.stunUntil then
		status = "STUNNED!"
	elseif now < S.incomingUntil then
		status = "INCOMING! roll or duck!"
	elseif S.reloading then
		status = "reloading..."
	elseif S.crouch then
		status = "CROUCHED — fire to pop up"
	end
	S.ui.status.Text = status
	local cd = S.dodgeReadyAt - now
	S.ui.dodgeText.Text = cd > 0 and string.format("ROLL %.1fs", cd) or "ROLL [F] ready"
	local crossCol = S.deOn and COL.red or COL.white
	for _, l in ipairs(S.ui.crossLines) do
		l.BackgroundColor3 = crossCol
		l.Visible = S.alive
	end
end

-- Actions ------------------------------------------------------------------
local function requestReload()
	if not S or not S.alive or S.reloading or S.ammo >= D.CYLINDER then
		return
	end
	S.ctx.send("reload", {})
end

local function doFire()
	if not S then
		return
	end
	if not S.alive then
		cycleSpectate()
		return
	end
	local now = os.clock()
	if S.phase == "FACEOFF" then
		local o, d = aimData()
		if o and d then
			S.ctx.send("fire", { o = o, d = d })
		end
		return
	end
	if S.phase ~= "DRAW" and S.phase ~= "SHOOTOUT" then
		return
	end
	if now < S.stunUntil or S.reloading then
		return
	end
	if S.ammo <= 0 then
		playSound(SND.empty, 0.6, 1.8)
		requestReload()
		return
	end
	if now - S.lastFire < D.FIRE_INTERVAL then
		return
	end
	local o, d = aimData()
	if not o or not d then
		return
	end
	S.lastFire = now
	local payload: { [string]: any } = { o = o, d = d }
	if S.phase == "DRAW" and not S.drewLocal then
		S.drewLocal = true
		payload.rt = now - S.drawAt
	end
	S.ctx.send("fire", payload)
	S.ammo -= 1
	updateAmmo()
	addShake(0.45)
	S.pitch += 0.015
	local mp = muzzlePos(myChar())
	if mp then
		muzzleFlash(mp)
	end
	playSound(SND.shot, 0.7, 1.7)
	playSound(SND.shot2, 0.4, 0.7)
	S.ctx.UI.Pop(S.ui.cross, 1.5)
	if S.ammo <= 0 then
		task.delay(0.25, requestReload)
	end
end

local function toggleCrouch()
	if not S or not S.alive or S.phase ~= "SHOOTOUT" then
		return
	end
	S.crouch = not S.crouch
	S.ctx.send("crouch", { on = S.crouch })
	playSound(SND.whoosh, 0.25, 1.4)
end

local function doDodge()
	if not S or not S.alive or S.phase ~= "SHOOTOUT" then
		return
	end
	local now = os.clock()
	if now < S.dodgeReadyAt or now < S.stunUntil then
		return
	end
	local hum = myHum()
	local hrp = myHRP()
	if not hum or not hrp or hum.PlatformStand then
		return
	end
	local dir = hum.MoveDirection
	dir = Vector3.new(dir.X, 0, dir.Z)
	if dir.Magnitude < 0.1 then
		dir = CFrame.Angles(0, S.yaw, 0).RightVector
	end
	dir = dir.Unit
	S.dodgeReadyAt = now + D.DODGE_COOLDOWN
	S.crouch = false
	S.ctx.send("dodge", { dir = dir })
	local att = Instance.new("Attachment")
	att.Parent = hrp
	local lv = Instance.new("LinearVelocity")
	lv.Attachment0 = att
	lv.RelativeTo = Enum.ActuatorRelativeTo.World
	lv.VelocityConstraintMode = Enum.VelocityConstraintMode.Line
	lv.LineDirection = dir
	lv.LineVelocity = D.DODGE_SPEED
	lv.MaxForce = 1e6
	lv.Parent = hrp
	Debris:AddItem(lv, D.DODGE_TIME)
	Debris:AddItem(att, D.DODGE_TIME)
	playSound(SND.whoosh, 0.6, 1)
	workspace.CurrentCamera.FieldOfView += 8
	puff(hrp.Position - Vector3.new(0, 2.5, 0), COL.sand, 1.6)
end

local function doDeadeye()
	if not S or not S.alive or S.phase ~= "SHOOTOUT" then
		return
	end
	if S.meter >= 100 and not S.deOn then
		S.ctx.send("deadeye", {})
	end
end

local function setDeadeyeFx(on: boolean)
	if not S then
		return
	end
	local ti = TweenInfo.new(0.35)
	if on then
		S.deCC.Enabled = true
		TweenService:Create(S.deCC, ti, { Saturation = -0.65, Contrast = 0.25 }):Play()
		TweenService:Create(S.blur, ti, { Size = 3 }):Play()
		playSound(SND.draw, 0.7, 0.6)
		playSound(SND.heart, 0.9, 0.4)
	else
		TweenService:Create(S.deCC, ti, { Saturation = 0, Contrast = 0 }):Play()
		TweenService:Create(S.blur, ti, { Size = 0 }):Play()
	end
end

local function bindInputs()
	local function handler(name: string, state: Enum.UserInputState, _input: InputObject)
		if not S then
			return Enum.ContextActionResult.Pass
		end
		if name == "DE_Aim" then
			S.aiming = (state == Enum.UserInputState.Begin)
			return Enum.ContextActionResult.Sink
		end
		if state ~= Enum.UserInputState.Begin then
			return Enum.ContextActionResult.Sink
		end
		if name == "DE_Fire" then
			doFire()
		elseif name == "DE_Reload" then
			requestReload()
		elseif name == "DE_Crouch" then
			toggleCrouch()
		elseif name == "DE_Deadeye" then
			doDeadeye()
		elseif name == "DE_Dodge" then
			doDodge()
		end
		return Enum.ContextActionResult.Sink
	end
	local P = Enum.ContextActionPriority.High.Value
	ContextActionService:BindActionAtPriority("DE_Fire", handler, true, P, Enum.UserInputType.MouseButton1, Enum.KeyCode.ButtonR2)
	ContextActionService:BindActionAtPriority("DE_Aim", handler, false, P, Enum.UserInputType.MouseButton2, Enum.KeyCode.ButtonL2)
	ContextActionService:BindActionAtPriority("DE_Reload", handler, true, P, Enum.KeyCode.R, Enum.KeyCode.ButtonX)
	ContextActionService:BindActionAtPriority("DE_Crouch", handler, true, P, Enum.KeyCode.V, Enum.KeyCode.C, Enum.KeyCode.ButtonB)
	ContextActionService:BindActionAtPriority("DE_Deadeye", handler, true, P, Enum.KeyCode.Q, Enum.KeyCode.ButtonY)
	ContextActionService:BindActionAtPriority("DE_Dodge", handler, true, P, Enum.KeyCode.F, Enum.KeyCode.Space, Enum.KeyCode.ButtonR1)
	local titles = { DE_Fire = "FIRE", DE_Reload = "RELOAD", DE_Crouch = "CROUCH", DE_Deadeye = "DEADEYE", DE_Dodge = "ROLL" }
	local pos = {
		DE_Fire = UDim2.new(0.1, 0, 0.05, 0),
		DE_Reload = UDim2.new(0.55, 0, -0.3, 0),
		DE_Crouch = UDim2.new(-0.3, 0, 0.35, 0),
		DE_Deadeye = UDim2.new(0.1, 0, -0.5, 0),
		DE_Dodge = UDim2.new(-0.3, 0, -0.1, 0),
	}
	for name, t in pairs(titles) do
		pcall(function()
			ContextActionService:SetTitle(name, t)
			ContextActionService:SetPosition(name, pos[name])
		end)
	end

	table.insert(
		S.conns,
		UserInputService.InputChanged:Connect(function(input, processed)
			if not S then
				return
			end
			if input.UserInputType == Enum.UserInputType.Touch and not processed then
				S.touchDelta += Vector2.new(input.Delta.X, input.Delta.Y)
			elseif input.KeyCode == Enum.KeyCode.Thumbstick2 then
				S.padLook = Vector2.new(input.Position.X, input.Position.Y)
			end
		end)
	)
end

-- Faceoff heartbeat ----------------------------------------------------------
local function heartbeatLoop()
	local mine = S
	task.spawn(function()
		local interval = 0.95
		while S == mine and S.phase == "FACEOFF" do
			playSound(SND.heart, 0.9, 0.45)
			addShake(0.06)
			task.wait(interval)
			interval = math.max(0.42, interval - 0.07)
		end
	end)
end

local function letterbox(on: boolean)
	local ti = TweenInfo.new(0.5, Enum.EasingStyle.Quad)
	local h = on and 0.11 or 0
	TweenService:Create(S.ui.boxTop, ti, { Size = UDim2.fromScale(1, h) }):Play()
	TweenService:Create(S.ui.boxBot, ti, { Size = UDim2.fromScale(1, h) }):Play()
end

local function telegraph(fromId: number, toId: number, dur: number)
	local fm = agentModel(fromId)
	local tm = agentModel(toId)
	local o = muzzlePos(fm)
	local th = modelPart(tm, "Head")
	if not o or not th then
		return
	end
	dur = math.clamp(dur, 0.05, 1.5)
	local glint = fxPart(Vector3.new(0.6, 0.6, 0.6), CFrame.new(o), Color3.fromRGB(255, 255, 230), Enum.PartType.Ball)
	local l = Instance.new("PointLight")
	l.Color = Color3.fromRGB(255, 80, 60)
	l.Range = 10
	l.Brightness = 3
	l.Parent = glint
	TweenService:Create(glint, TweenInfo.new(dur / 2, Enum.EasingStyle.Sine, Enum.EasingDirection.Out, 0, true), { Size = Vector3.new(1.8, 1.8, 1.8) }):Play()
	local dist = (th.Position - o).Magnitude
	if dist > 0.5 then
		local line = fxPart(Vector3.new(0.08, 0.08, dist), CFrame.lookAt(o, th.Position) * CFrame.new(0, 0, -dist / 2), Color3.fromRGB(255, 40, 40))
		line.Transparency = 0.7
		TweenService:Create(line, TweenInfo.new(dur), { Transparency = 0.05, Size = Vector3.new(0.18, 0.18, dist) }):Play()
		Debris:AddItem(line, dur + 0.02)
	end
	Debris:AddItem(glint, dur + 0.05)
	if toId == S.myId and S.alive then
		edgeFlash(Color3.fromRGB(255, 60, 40), 0.55)
		playSound(SND.warn, 0.5, 1.6)
		S.incomingUntil = os.clock() + dur + 0.3
	end
end

-- Contract -----------------------------------------------------------------
function C.Start(ctx)
	if S then
		C.Stop()
	end
	S = {
		ctx = ctx,
		conns = {},
		myId = ctx.seatIndex,
		agents = {},
		order = {},
		hp = {},
		wins = {},
		aliveMap = {},
		boards = {},
		phase = "WAIT",
		round = 0,
		alive = true,
		ammo = D.CYLINDER,
		reloading = false,
		crouch = false,
		meter = 0,
		deOn = false,
		deShots = 0,
		dodgeReadyAt = 0,
		lastFire = 0,
		stunUntil = 0,
		incomingUntil = 0,
		early = false,
		drewLocal = false,
		drawAt = 0,
		yaw = 0,
		pitch = -0.05,
		aiming = false,
		shake = 0,
		touchDelta = Vector2.zero,
		padLook = Vector2.zero,
		spectate = nil,
		endsAt = nil,
	}
	for i, seat in ipairs(ctx.seats) do
		local id = seat.index or i
		S.agents[id] = {
			id = id,
			name = seat.name or ("Cowboy " .. id),
			color = seat.color or COL.white,
			isBot = seat.isBot == true,
			userId = seat.userId or 0,
			maxHp = D.MAX_HP,
			outlaw = false,
		}
		table.insert(S.order, id)
		S.hp[id] = D.MAX_HP
		S.wins[i] = 0
	end

	S.fx = Instance.new("Folder")
	S.fx.Name = "DeadEyeFX"
	S.fx.Parent = workspace
	S.bbFolder = Instance.new("Folder")
	S.bbFolder.Name = "DeadEyeBoards"
	S.bbFolder.Parent = LocalPlayer:WaitForChild("PlayerGui")

	S.aimParams = RaycastParams.new()
	S.aimParams.FilterType = Enum.RaycastFilterType.Exclude
	S.aimParams.IgnoreWater = true
	S.camParams = RaycastParams.new()
	S.camParams.FilterType = Enum.RaycastFilterType.Exclude
	S.camParams.IgnoreWater = true

	buildUI()

	local cam = workspace.CurrentCamera
	S.oldFov = cam.FieldOfView
	cam.CameraType = Enum.CameraType.Scriptable
	UserInputService.MouseIconEnabled = false
	-- warm western grade (camera-local, removed in Stop)
	local cc = Instance.new("ColorCorrectionEffect")
	cc.TintColor = Color3.fromRGB(255, 238, 214)
	cc.Saturation = 0.12
	cc.Contrast = 0.08
	cc.Parent = cam
	S.cc = cc
	local deCC = Instance.new("ColorCorrectionEffect")
	deCC.TintColor = Color3.fromRGB(255, 205, 150)
	deCC.Saturation = 0
	deCC.Contrast = 0
	deCC.Enabled = false
	deCC.Parent = cam
	S.deCC = deCC
	local blur = Instance.new("BlurEffect")
	blur.Size = 0
	blur.Parent = cam
	S.blur = blur

	faceCentre()
	RunService:BindToRenderStep(RENDER_NAME, Enum.RenderPriority.Camera.Value + 1, onRender)
	bindInputs()

	local mine = S
	task.spawn(function()
		while S == mine do
			refreshBoards()
			task.wait(0.5)
		end
	end)
	S.ui.hint.Text = "WASD move · Mouse aim · LMB fire · RMB zoom · R reload · V/C crouch · F/Space roll · Q Deadeye"
end

function C.OnEvent(msg: string, p: any)
	if not S then
		return
	end
	local UI = S.ctx.UI
	if type(p) ~= "table" then
		p = {}
	end

	if msg == "init" then
		for _, info in ipairs(p.agents or {}) do
			local a = S.agents[info.id]
			if a then
				a.name = info.name
				a.isBot = info.isBot
				a.userId = info.userId or a.userId
				a.maxHp = info.maxHp or D.MAX_HP
				local pip = S.ui.pips[info.id]
				if pip then
					local nm = info.name
					if #nm > 11 then
						nm = string.sub(nm, 1, 10) .. "…"
					end
					pip.name.Text = nm
				end
			end
		end
		for i, w in ipairs(p.wins or {}) do
			S.wins[i] = w
		end
		updateHeader()
	elseif msg == "round" then
		S.round = p.n or (S.round + 1)
		S.phase = "RESET"
		S.alive = true
		S.ammo = D.CYLINDER
		S.reloading = false
		S.crouch = false
		S.stunUntil = 0
		S.early = false
		S.drewLocal = false
		S.spectate = nil
		S.endsAt = nil
		S.dodgeReadyAt = 0
		if S.deOn then
			S.deOn = false
			setDeadeyeFx(false)
		end
		for id, a in pairs(S.agents) do
			if a.outlaw then
				S.agents[id] = nil
				S.hp[id] = nil
				S.aliveMap[id] = nil
			end
		end
		for i, id in ipairs(S.order) do
			S.hp[id] = (p.hp and p.hp[i]) or D.MAX_HP
			S.aliveMap[id] = true
		end
		for i, w in ipairs(p.wins or {}) do
			S.wins[i] = w
		end
		S.ui.spectate.Visible = false
		local hum = myHum()
		if hum then
			hum.PlatformStand = false
		end
		updateAmmo()
		updateMyHP()
		updateMeter()
		updateHeader()
		refreshBoards()
		local final = false
		for _, w in ipairs(S.wins) do
			if w >= D.WINS_NEEDED - 1 then
				final = true
			end
		end
		UI.Banner(final and ("ROUND " .. S.round .. " — MATCH POINT!") or ("ROUND " .. S.round), COL.gold, 1.8)
		playSound(SND.draw, 0.5, 0.8)
		task.delay(0.4, function()
			if S then
				faceCentre()
			end
		end)
	elseif msg == "faceoff" then
		S.phase = "FACEOFF"
		faceCentre()
		letterbox(true)
		S.ui.steady.Visible = true
		S.ui.steady.Text = "STEADY..."
		UI.Pop(S.ui.steady, 1.3)
		S.ui.hint.Text = "Wait for DRAW! — firing early gets you stunned"
		heartbeatLoop()
	elseif msg == "draw" then
		S.phase = "DRAW"
		S.drawAt = os.clock()
		if S.early then
			S.stunUntil = os.clock() + D.STUN_TIME
		end
		S.ui.steady.Visible = false
		letterbox(false)
		UI.Banner("DRAW!", COL.red, 0.9)
		playSound(SND.shot, 0.9, 0.6)
		playSound(SND.draw, 0.8, 1.2)
		addShake(0.8)
		S.ui.hint.Text = ""
	elseif msg == "early" then
		if p.id == S.myId then
			S.early = true
			S.stunUntil = math.huge
			UI.Banner("TOO EARLY!", COL.red, 1.2)
			playSound(SND.bad, 0.6)
		else
			UI.Toast(agentName(p.id) .. " flinched — TOO EARLY!", Color3.fromRGB(120, 40, 40), 2)
		end
	elseif msg == "reaction" then
		local rt = type(p.rt) == "number" and p.rt or 0
		local txt = string.format("%.3fs", rt)
		if p.first then
			UI.Banner("FASTEST DRAW  " .. agentName(p.id) .. "  " .. txt .. "!", COL.gold, 1.6)
		else
			UI.Toast(agentName(p.id) .. " drew in " .. txt, Color3.fromRGB(70, 50, 30), 2.2)
		end
		local m = agentModel(p.id)
		local head = modelPart(m, "Head")
		if head then
			floatText(head.Position + Vector3.new(0, 2, 0), txt, p.first and COL.gold or COL.white, true)
		end
	elseif msg == "shootout" then
		S.phase = "SHOOTOUT"
		S.endsAt = p.ends
		S.ui.hint.Text = "Take cover! V crouch · F roll · Q Deadeye when the meter is full"
		task.delay(5, function()
			if S and S.phase == "SHOOTOUT" then
				S.ui.hint.Text = ""
			end
		end)
	elseif msg == "shot" then
		local from = p.f
		if typeof(p.o) ~= "Vector3" or typeof(p.p) ~= "Vector3" then
			return
		end
		local o: Vector3 = p.o
		local hitPos: Vector3 = p.p
		local fm = agentModel(from)
		local mz = muzzlePos(fm) or o
		tracer(mz, hitPos, p.de and COL.deTracer or COL.tracer, p.de and 0.3 or 0.16)
		if from ~= S.myId then
			muzzleFlash(mz)
			playSound(SND.shot, 0.8, 1.6, mz)
		end
		if p.h and p.h ~= 0 then
			local vm = agentModel(p.h)
			if p.dg then
				floatText(hitPos, "DODGED!", Color3.fromRGB(140, 220, 255))
			else
				S.hp[p.h] = p.hp
				flashModel(vm, p.hd and Color3.fromRGB(255, 80, 60) or COL.white)
				floatText(hitPos, (p.hd and "HEADSHOT " or "") .. tostring(p.dm), p.hd and Color3.fromRGB(255, 90, 60) or Color3.fromRGB(255, 230, 120), p.hd)
				puff(hitPos, Color3.fromRGB(170, 30, 30), 0.5)
				if p.mk then
					floatText(hitPos + Vector3.new(0, 1.5, 0), "MARKED!", COL.red, true)
				end
				if p.h == S.myId then
					updateMyHP()
					edgeFlash(COL.red, p.hd and 0.85 or 0.6)
					addShake(p.hd and 1.2 or 0.7)
					playSound(SND.hit, 0.8, 0.8)
				end
				if from == S.myId then
					showHitmarker(p.hd == true, p.k == true)
					playSound(SND.hit, 0.6, p.hd and 1.6 or 1.2)
				end
				ensureBillboard(p.h)
			end
		else
			puff(hitPos, COL.sand, 0.6)
		end
	elseif msg == "tele" then
		telegraph(p.f, p.t, type(p.d) == "number" and p.d or D.TELEGRAPH)
	elseif msg == "down" then
		S.aliveMap[p.id] = false
		S.hp[p.id] = 0
		local killer = p.by or 0
		local text
		if killer ~= 0 then
			text = agentName(killer) .. (p.hd and "  🎯  " or "  🔫  ") .. agentName(p.id)
		else
			text = agentName(p.id) .. " bit the dust"
		end
		killFeed(text, killer ~= 0 and agentColor(killer) or COL.white)
		if p.id == S.myId then
			S.alive = false
			S.crouch = false
			updateMyHP()
			if S.deOn then
				S.deOn = false
				setDeadeyeFx(false)
			end
			UI.Banner("YOU'RE DOWN!", COL.red, 1.6)
			playSound(SND.bad, 0.7)
			local hum = myHum()
			local hrp = myHRP()
			if hum then
				hum.PlatformStand = true
			end
			if hrp then
				hrp:ApplyImpulse(hrp.CFrame.LookVector * -hrp.AssemblyMass * 20 + Vector3.new(0, hrp.AssemblyMass * 15, 0))
			end
			S.spectate = killer ~= 0 and S.aliveMap[killer] ~= false and S.agents[killer] and not S.agents[killer].outlaw and killer or nil
			if not S.spectate then
				cycleSpectate()
			end
			S.ui.spectate.Visible = true
			if S.spectate then
				S.ui.spectate.Text = "SPECTATING " .. agentName(S.spectate) .. "  ·  click / tap FIRE to switch"
			end
		elseif killer == S.myId then
			UI.Banner(p.hd and "HEADSHOT KILL!" or "KILL!", COL.gold, 1.1)
			showHitmarker(true, true)
		end
		local m = agentModel(p.id)
		local head = modelPart(m, "Head")
		if head then
			floatText(head.Position + Vector3.new(0, 1.5, 0), "💀", COL.white, true)
		end
		ensureBillboard(p.id)
	elseif msg == "dodge" then
		local m = agentModel(p.id)
		local hrp = modelPart(m, "HumanoidRootPart")
		if hrp then
			puff(hrp.Position - Vector3.new(0, 2.5, 0), COL.sand, 1.4)
		end
	elseif msg == "deadeye" then
		if p.id ~= S.myId then
			UI.Toast(agentName(p.id) .. " went DEADEYE!", Color3.fromRGB(140, 40, 30), 2)
			local m = agentModel(p.id)
			if m then
				local h = Instance.new("Highlight")
				h.Adornee = m
				h.FillColor = Color3.fromRGB(255, 80, 40)
				h.FillTransparency = 0.6
				h.OutlineColor = COL.gold
				h.Parent = S.fx
				Debris:AddItem(h, 2)
			end
		end
	elseif msg == "meter" then
		local wasOn = S.deOn
		S.meter = type(p.v) == "number" and p.v or S.meter
		S.deOn = p.on == true
		S.deShots = type(p.s) == "number" and p.s or 0
		updateMeter()
		if S.deOn and not wasOn then
			setDeadeyeFx(true)
			UI.Banner("DEADEYE!", COL.red, 1)
		elseif wasOn and not S.deOn then
			setDeadeyeFx(false)
		end
		if S.meter >= 100 and not S.deOn then
			UI.Pop(S.ui.deText, 1.3)
		end
	elseif msg == "ammo" then
		local wasReloading = S.reloading
		S.ammo = type(p.n) == "number" and p.n or S.ammo
		S.reloading = p.rl == true
		if S.reloading and not wasReloading then
			playSound(SND.reload, 0.6, 0.8)
		elseif wasReloading and not S.reloading then
			playSound(SND.reload, 0.7, 1.3)
			for _, b in ipairs(S.ui.bullets) do
				UI.Pop(b, 1.3)
			end
		end
		updateAmmo()
	elseif msg == "crouch" then
		S.crouch = p.on == true
	elseif msg == "dodgeFail" then
		-- server refused the roll (cooldown/phase); nothing to undo but the cooldown display
		S.dodgeReadyAt = math.min(S.dodgeReadyAt, os.clock() + 0.3)
	elseif msg == "bark" then
		if type(p.text) == "string" then
			speech(p.id, p.text)
		end
	elseif msg == "gang" then
		for _, info in ipairs(p.list or {}) do
			S.agents[info.id] = {
				id = info.id,
				name = info.name,
				color = info.color or COL.red,
				isBot = true,
				userId = 0,
				maxHp = info.maxHp or 50,
				outlaw = true,
			}
			S.hp[info.id] = info.hp or info.maxHp or 50
			S.aliveMap[info.id] = true
		end
		UI.Banner("THE " .. string.upper(tostring(p.gang or "GANG")) .. " RIDES IN!", COL.red, 2)
		UI.Toast("Outlaws shoot everyone — drop them for Deadeye!", Color3.fromRGB(120, 50, 30), 3)
		playSound(SND.warn, 0.7, 0.6)
		refreshBoards()
	elseif msg == "roundEnd" then
		S.phase = "END"
		S.endsAt = nil
		S.crouch = false
		for i, w in ipairs(p.wins or {}) do
			S.wins[i] = w
		end
		updateHeader()
		if S.deOn then
			S.deOn = false
			setDeadeyeFx(false)
		end
		local w = p.w or 0
		if w == S.myId then
			UI.Banner("ROUND WON!", COL.gold, 2)
			UI.Confetti(60)
			playSound(SND.win, 0.6)
		elseif w ~= 0 then
			UI.Banner(agentName(w) .. " TAKES THE ROUND", agentColor(w), 2)
		else
			UI.Banner("DEAD HEAT — NO WINNER", COL.white, 2)
		end
		if p.reason == "time" then
			UI.Toast("Time! Most HP standing takes it.", Color3.fromRGB(70, 50, 30), 2.5)
		end
	elseif msg == "final" then
		S.phase = "OVER"
		for i, w in ipairs(p.wins or {}) do
			S.wins[i] = w
		end
		updateHeader()
		local w = p.w or 0
		if w == S.myId then
			UI.Banner("YOU'RE THE DEADEYE!", COL.gold, 2.6)
			UI.Confetti(120)
			playSound(SND.win, 0.8)
		elseif w ~= 0 then
			UI.Banner(agentName(w) .. " IS THE DEADEYE", agentColor(w), 2.6)
		end
	elseif msg == "takeover" then
		local a = S.agents[p.id]
		if a then
			a.isBot = true
			-- the takeover boss uses its own persona name: update pip + billboard
			if type(p.name) == "string" and p.name ~= "" then
				a.name = p.name
				local pip = S.ui and S.ui.pips[p.id]
				if pip and pip.name then
					local nm = p.name
					if #nm > 11 then
						nm = string.sub(nm, 1, 10) .. "…"
					end
					pip.name.Text = nm
				end
				local bb = S.boards[p.id]
				if bb then
					local nmLab = bb:FindFirstChildOfClass("TextLabel")
					if nmLab then
						nmLab.Text = p.name
					end
				end
			end
		end
	end
end

function C.Stop()
	if not S then
		return
	end
	local s = S
	S = nil
	pcall(function()
		RunService:UnbindFromRenderStep(RENDER_NAME)
	end)
	for _, name in ipairs(ACTIONS) do
		ContextActionService:UnbindAction(name)
	end
	for _, c in ipairs(s.conns) do
		c:Disconnect()
	end
	for _, inst in ipairs({ s.gui, s.bbFolder, s.fx, s.cc, s.deCC, s.blur }) do
		if inst then
			inst:Destroy()
		end
	end
	UserInputService.MouseBehavior = Enum.MouseBehavior.Default
	UserInputService.MouseIconEnabled = true
	local cam = workspace.CurrentCamera
	cam.CameraType = Enum.CameraType.Custom
	cam.FieldOfView = s.oldFov or 70
	local hum = myHum()
	if hum then
		hum.AutoRotate = true
		hum.PlatformStand = false
		cam.CameraSubject = hum
	end
end

return C
