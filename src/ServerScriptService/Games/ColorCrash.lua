-- Color Crash (server). Original colour/number shedding card game.
-- Server is authoritative: hands are only ever sent to their owner, everyone
-- else just gets card counts.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")
local Debris = game:GetService("Debris")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Rules = require(Shared:WaitForChild("Rules"):WaitForChild("ColorCrashRules"))

local TABLE_TOP = 5 -- table surface height above the ground
local TABLE_R = 14
local SEAT_R = 18.5
local HAND_R = 9.5
local CARD_SIZE = Vector3.new(4, 0.1, 5.6)
local BACK_SIZE = Vector3.new(2.4, 0.08, 3.4)
local MAX_SHOWN = 10

local Game = {}
Game.__index = Game

-- helpers -------------------------------------------------------------------

local function mkPart(parent, props)
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Material = Enum.Material.SmoothPlastic
	for k, v in pairs(props) do
		p[k] = v
	end
	p.Parent = parent
	return p
end

-- Flat (or vertical) cylinder. `height` is the thickness along world Y.
local function mkDisc(parent, center, diameter, height, props)
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.Shape = Enum.PartType.Cylinder
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Material = Enum.Material.SmoothPlastic
	p.Size = Vector3.new(height, diameter, diameter)
	p.CFrame = CFrame.new(center) * CFrame.Angles(0, 0, math.pi / 2)
	for k, v in pairs(props) do
		p[k] = v
	end
	p.Parent = parent
	return p
end

local function copyCard(c)
	return { id = c.id, color = c.color, kind = c.kind, n = c.n }
end

local function tween(obj, t, props)
	TweenService:Create(obj, TweenInfo.new(t, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), props):Play()
end

-- construction --------------------------------------------------------------

function Game.new(ctx)
	local self = setmetatable({}, Game)
	self.ctx = ctx
	self.seats = ctx.seats
	self.n = #ctx.seats
	self.rng = ctx.rng or Random.new()
	self.destroyed = false
	self.finished = false
	self.locked = true
	self.hands = {}
	for i = 1, self.n do
		self.hands[i] = {}
	end
	self.crash = {}
	self.crashSeq = 0
	self.drawPile = {}
	self.discard = {}
	self.top = nil
	self.curColor = "R"
	self.dir = 1
	self.turn = 1
	self.pending = 0
	self.drew = false
	self.drawnId = nil
	self.turnId = 0
	self.endClock = os.clock() + Rules.MAX_TIME
	self.center = ctx.origin.Position
	self.ground = ctx.origin.Position.Y
	self.pileParts = {}
	self.handParts = {}
	self.chairs = {}
	self.tags = {}
	self.arrows = {}
	self.arrowAngle = 0
	self.arrowBurst = 0
	self.backColors = {}
	for i = 1, self.n do
		local ok, item = pcall(ctx.getCosmetic, i, "cardBack")
		if ok and type(item) == "table" and item.color then
			self.backColors[i] = item.color
		else
			self.backColors[i] = Config.Cosmetics.cardBack[1].color
		end
	end
	self:BuildWorld()
	return self
end

function Game:SeatPoint(i, radius)
	local d = Rules.SeatDir(self.ctx.origin, i, self.n)
	return self.center + d * radius, d
end

function Game:DrawPilePos()
	local a = math.pi / self.n
	local d = self.ctx.origin:VectorToWorldSpace(Vector3.new(math.sin(a), 0, math.cos(a)))
	local p = self.center + d * 7.5
	return Vector3.new(p.X, self.ground + TABLE_TOP + 0.2, p.Z)
end

function Game:BuildWorld()
	local folder = self.ctx.folder
	local g = self.ground
	local c = self.center

	-- floor
	mkDisc(folder, Vector3.new(c.X, g - 1, c.Z), 160, 2, {
		Name = "Floor",
		Color = Color3.fromRGB(26, 22, 46),
		CanCollide = true,
	})
	mkDisc(folder, Vector3.new(c.X, g + 0.05, c.Z), 74, 0.1, {
		Name = "FloorRing",
		Color = Color3.fromRGB(110, 80, 255),
		Material = Enum.Material.Neon,
	})
	mkDisc(folder, Vector3.new(c.X, g + 0.1, c.Z), 70, 0.1, {
		Name = "FloorInner",
		Color = Color3.fromRGB(34, 28, 62),
	})

	-- pillars
	for k = 0, 5 do
		local a = k / 6 * math.pi * 2 + 0.5
		local px = c.X + math.sin(a) * 46
		local pz = c.Z + math.cos(a) * 46
		local col = Rules.ColorRGB[Rules.COLORS[(k % 4) + 1]]
		mkDisc(folder, Vector3.new(px, g + 15, pz), 5, 30, {
			Name = "Pillar",
			Color = Color3.fromRGB(40, 34, 70),
			CanCollide = true,
		})
		mkDisc(folder, Vector3.new(px, g + 29, pz), 6, 1.2, {
			Name = "PillarCap",
			Color = col,
			Material = Enum.Material.Neon,
		})
		mkDisc(folder, Vector3.new(px, g + 1, pz), 6, 1.2, {
			Name = "PillarBase",
			Color = col,
			Material = Enum.Material.Neon,
		})
	end

	-- light + sign
	local lamp = mkPart(folder, {
		Name = "Lamp",
		Size = Vector3.new(1, 1, 1),
		Transparency = 1,
		CFrame = CFrame.new(c.X, g + 34, c.Z),
	})
	local light = Instance.new("PointLight")
	light.Range = 100
	light.Brightness = 1.4
	light.Color = Color3.fromRGB(255, 240, 255)
	light.Parent = lamp
	local signBB = Instance.new("BillboardGui")
	signBB.Size = UDim2.fromOffset(520, 110)
	signBB.StudsOffset = Vector3.new(0, 0, 0)
	signBB.AlwaysOnTop = false
	signBB.MaxDistance = 400
	signBB.Adornee = lamp
	signBB.Parent = lamp
	local signL = Instance.new("TextLabel")
	signL.Size = UDim2.fromScale(1, 1)
	signL.BackgroundTransparency = 1
	signL.Text = "COLOR CRASH"
	signL.Font = Enum.Font.FredokaOne
	signL.TextScaled = true
	signL.TextColor3 = Color3.fromRGB(255, 220, 90)
	signL.Parent = signBB
	local signS = Instance.new("UIStroke")
	signS.Thickness = 4
	signS.Color = Color3.fromRGB(30, 10, 60)
	signS.Parent = signL

	-- table
	mkDisc(folder, Vector3.new(c.X, g + TABLE_TOP / 2, c.Z), 6, TABLE_TOP, {
		Name = "TablePedestal",
		Color = Color3.fromRGB(40, 34, 70),
		CanCollide = true,
	})
	self.rim = mkDisc(folder, Vector3.new(c.X, g + TABLE_TOP - 0.5, c.Z), TABLE_R * 2 + 2, 1.0, {
		Name = "TableRim",
		Color = Rules.ColorRGB.W,
		Material = Enum.Material.Neon,
	})
	mkDisc(folder, Vector3.new(c.X, g + TABLE_TOP - 0.45, c.Z), TABLE_R * 2, 1.1, {
		Name = "TableFelt",
		Color = Color3.fromRGB(20, 84, 78),
	})
	self.colorDisc = mkDisc(folder, Vector3.new(c.X, g + TABLE_TOP + 0.16, c.Z), 9.6, 0.12, {
		Name = "ColorDisc",
		Color = Rules.ColorRGB.W,
		Material = Enum.Material.Neon,
	})

	-- chairs + tags
	for i = 1, self.n do
		local pos, d = self:SeatPoint(i, SEAT_R)
		local seatPos = Vector3.new(pos.X, g + 2.4, pos.Z)
		local look = Vector3.new(c.X, g + 2.4, c.Z)
		local scf = CFrame.lookAt(seatPos, look)
		local s = Instance.new("Seat")
		s.Name = "Chair" .. i
		s.Anchored = true
		s.CanCollide = true
		s.Size = Vector3.new(4, 0.8, 4)
		s.CFrame = scf
		s.Color = Color3.fromRGB(46, 40, 80)
		s.Material = Enum.Material.SmoothPlastic
		s.TopSurface = Enum.SurfaceType.Smooth
		s.BottomSurface = Enum.SurfaceType.Smooth
		s.Parent = folder
		local seatColor = self.seats[i].color or Config.SeatColors[i] or Color3.new(1, 1, 1)
		local back = mkPart(folder, {
			Name = "ChairBack" .. i,
			Size = Vector3.new(4.4, 4.5, 0.6),
			CFrame = scf * CFrame.new(0, 2.5, 2.2),
			Color = Color3.fromRGB(46, 40, 80),
			CanCollide = true,
		})
		local strip = mkPart(folder, {
			Name = "ChairStrip" .. i,
			Size = Vector3.new(4.4, 0.35, 0.7),
			CFrame = scf * CFrame.new(0, 4.8, 2.2),
			Color = seatColor,
			Material = Enum.Material.Neon,
		})
		mkDisc(folder, Vector3.new(pos.X, g + 1, pos.Z), 1.6, 2, {
			Name = "ChairLeg" .. i,
			Color = Color3.fromRGB(30, 26, 54),
			CanCollide = true,
		})
		local glow = mkDisc(folder, Vector3.new(pos.X, g + 0.2, pos.Z), 6.4, 0.2, {
			Name = "ChairGlow" .. i,
			Color = Color3.fromRGB(60, 56, 90),
			Material = Enum.Material.Neon,
		})
		self.chairs[i] = { seat = s, glow = glow, strip = strip, back = back, color = seatColor }
		self:BuildTag(i, Vector3.new(pos.X, g + 7.2, pos.Z), seatColor)
		if self.seats[i].isBot then
			self:SpawnBotRig(i, scf)
		end
	end

	-- draw pile
	local dp = self:DrawPilePos()
	for k = 1, 10 do
		mkPart(folder, {
			Name = "DrawPile",
			Size = BACK_SIZE * 1.3,
			CFrame = CFrame.new(dp + Vector3.new(0, k * 0.1, 0)) * CFrame.Angles(0, k * 0.07, 0),
			Color = self.backColors[1],
		})
	end
	local dpTag = mkPart(folder, {
		Name = "DrawPileTag",
		Size = Vector3.new(1, 1, 1),
		Transparency = 1,
		CFrame = CFrame.new(dp + Vector3.new(0, 4, 0)),
	})
	local dbb = Instance.new("BillboardGui")
	dbb.Size = UDim2.fromOffset(140, 40)
	dbb.AlwaysOnTop = true
	dbb.Adornee = dpTag
	dbb.Parent = dpTag
	local dl = Instance.new("TextLabel")
	dl.Size = UDim2.fromScale(1, 1)
	dl.BackgroundTransparency = 1
	dl.Text = "DRAW PILE"
	dl.Font = Enum.Font.FredokaOne
	dl.TextScaled = true
	dl.TextColor3 = Color3.new(1, 1, 1)
	dl.Parent = dbb
	local dls = Instance.new("UIStroke")
	dls.Thickness = 2
	dls.Color = Color3.fromRGB(20, 16, 40)
	dls.Parent = dl

	self:BuildArrows()

	self.hbConn = RunService.Heartbeat:Connect(function(dt)
		if self.destroyed then
			return
		end
		self.arrowBurst = self.arrowBurst * math.max(0, 1 - 3 * dt)
		self.arrowAngle += self.dir * (0.7 + self.arrowBurst) * dt
		local m = self.arrows[self.dir]
		if m and m.model.Parent then
			m.model:PivotTo(CFrame.new(m.center) * CFrame.Angles(0, self.arrowAngle, 0))
		end
	end)
end

function Game:BuildTag(i, pos, seatColor)
	local anchor = mkPart(self.ctx.folder, {
		Name = "HeadTag" .. i,
		Size = Vector3.new(1, 1, 1),
		Transparency = 1,
		CFrame = CFrame.new(pos),
	})
	local bb = Instance.new("BillboardGui")
	bb.Size = UDim2.fromOffset(170, 72)
	bb.AlwaysOnTop = true
	bb.MaxDistance = 300
	bb.Adornee = anchor
	bb.Parent = anchor
	local frame = Instance.new("Frame")
	frame.Size = UDim2.fromScale(1, 1)
	frame.BackgroundColor3 = Color3.fromRGB(24, 20, 44)
	frame.BackgroundTransparency = 0.2
	frame.BorderSizePixel = 0
	frame.Parent = bb
	local fc = Instance.new("UICorner")
	fc.CornerRadius = UDim.new(0, 14)
	fc.Parent = frame
	local fs = Instance.new("UIStroke")
	fs.Thickness = 3
	fs.Color = seatColor
	fs.Parent = frame
	local nameL = Instance.new("TextLabel")
	nameL.BackgroundTransparency = 1
	nameL.Size = UDim2.fromScale(1, 0.38)
	nameL.Position = UDim2.fromScale(0, 0.04)
	nameL.Font = Enum.Font.FredokaOne
	nameL.TextScaled = true
	nameL.Text = self.seats[i].name or ("Seat " .. i)
	nameL.TextColor3 = Color3.new(1, 1, 1)
	nameL.Parent = frame
	local countL = Instance.new("TextLabel")
	countL.BackgroundTransparency = 1
	countL.Size = UDim2.fromScale(1, 0.55)
	countL.Position = UDim2.fromScale(0, 0.42)
	countL.Font = Enum.Font.FredokaOne
	countL.TextScaled = true
	countL.Text = "7"
	countL.TextColor3 = seatColor
	countL.Parent = frame
	local cs = Instance.new("UIStroke")
	cs.Thickness = 2
	cs.Color = Color3.fromRGB(15, 12, 28)
	cs.Parent = countL
	self.tags[i] = { stroke = fs, count = countL, name = nameL, color = seatColor }
end

function Game:BuildArrows()
	local c = self.center
	local center = Vector3.new(c.X, self.ground + TABLE_TOP + 9, c.Z)
	local R = 11
	local tip = -1.5
	local sinB = math.sin(math.rad(40))
	local cosB = math.cos(math.rad(40))
	for _, sign in ipairs({ 1, -1 }) do
		local model = Instance.new("Model")
		model.Name = sign == 1 and "ArrowForward" or "ArrowBackward"
		local pivot = mkPart(model, {
			Name = "Pivot",
			Size = Vector3.new(1, 1, 1),
			Transparency = 1,
			CFrame = CFrame.new(center),
		})
		model.PrimaryPart = pivot
		local parts = {}
		for k = 0, 3 do
			local a = k / 4 * math.pi * 2
			local pos = center + Vector3.new(math.sin(a), 0, math.cos(a)) * R
			local tangent = Vector3.new(math.cos(a), 0, -math.sin(a)) * sign
			local base = CFrame.lookAt(pos, pos + tangent)
			local function bar(size, cf)
				parts[#parts + 1] = mkPart(model, {
					Name = "ArrowBar",
					Size = size,
					CFrame = cf,
					Color = Rules.ColorRGB.W,
					Material = Enum.Material.Neon,
					Transparency = 1,
				})
			end
			bar(Vector3.new(0.7, 0.7, 4), base)
			bar(Vector3.new(0.7, 0.7, 2.6), base * CFrame.new(sinB * 1.3, 0, tip + cosB * 1.3) * CFrame.Angles(0, math.rad(40), 0))
			bar(Vector3.new(0.7, 0.7, 2.6), base * CFrame.new(-sinB * 1.3, 0, tip + cosB * 1.3) * CFrame.Angles(0, -math.rad(40), 0))
		end
		model.Parent = self.ctx.folder
		self.arrows[sign] = { model = model, parts = parts, center = center }
	end
	self:SetArrowVisible()
end

function Game:SetArrowVisible()
	for sign, a in pairs(self.arrows) do
		local t = (sign == self.dir) and 0.1 or 1
		for _, p in ipairs(a.parts) do
			p.Transparency = t
		end
	end
end

function Game:SpawnBotRig(i, seatCF)
	task.spawn(function()
		local s = self.seats[i]
		local tint = self.chairs[i] and self.chairs[i].color or Color3.new(1, 1, 1)
		local okD, desc = pcall(function()
			return Instance.new("HumanoidDescription")
		end)
		if not okD or not desc then
			return
		end
		pcall(function()
			desc.HeadColor = Color3.fromRGB(245, 205, 170)
			desc.TorsoColor = tint
			desc.LeftArmColor = Color3.fromRGB(245, 205, 170)
			desc.RightArmColor = Color3.fromRGB(245, 205, 170)
			desc.LeftLegColor = Color3.fromRGB(40, 40, 60)
			desc.RightLegColor = Color3.fromRGB(40, 40, 60)
		end)
		local ok, model = pcall(function()
			return Players:CreateHumanoidModelFromDescription(desc, Enum.HumanoidRigType.R15)
		end)
		if not ok or not model then
			return
		end
		if self.destroyed then
			model:Destroy()
			return
		end
		model.Name = "Bot_" .. tostring(s.name)
		local hum = model:FindFirstChildOfClass("Humanoid")
		if hum then
			hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
		end
		model.Parent = self.ctx.folder
		local seatTop = self.ground + 2.8
		local pos = Vector3.new(seatCF.Position.X, seatTop + 1.4, seatCF.Position.Z)
		local look = Vector3.new(self.center.X, pos.Y, self.center.Z)
		pcall(function()
			model:PivotTo(CFrame.lookAt(pos, look))
		end)
		-- seated pose
		pcall(function()
			for _, side in ipairs({ "Left", "Right" }) do
				local hip = model:FindFirstChild(side .. "Hip", true)
				local knee = model:FindFirstChild(side .. "Knee", true)
				if hip then
					hip.Transform = CFrame.Angles(math.rad(90), 0, 0)
				end
				if knee then
					knee.Transform = CFrame.Angles(math.rad(-90), 0, 0)
				end
			end
		end)
		for _, d in ipairs(model:GetDescendants()) do
			if d:IsA("BasePart") then
				d.Anchored = true
				d.CanCollide = false
			end
		end
	end)
end

-- visuals -------------------------------------------------------------------

function Game:FloatText(text, colorKey)
	if self.destroyed then
		return
	end
	local c = self.center
	local start = Vector3.new(c.X, self.ground + TABLE_TOP + 14, c.Z)
	local p = mkPart(self.ctx.folder, {
		Name = "FloatText",
		Size = Vector3.new(1, 1, 1),
		Transparency = 1,
		CFrame = CFrame.new(start),
	})
	local bb = Instance.new("BillboardGui")
	bb.Size = UDim2.fromOffset(560, 110)
	bb.AlwaysOnTop = true
	bb.Adornee = p
	bb.Parent = p
	local l = Instance.new("TextLabel")
	l.Size = UDim2.fromScale(1, 1)
	l.BackgroundTransparency = 1
	l.Text = text
	l.Font = Enum.Font.FredokaOne
	l.TextScaled = true
	l.TextColor3 = Rules.ColorRGB[colorKey or "Y"] or Color3.new(1, 1, 1)
	l.Parent = bb
	local st = Instance.new("UIStroke")
	st.Thickness = 4
	st.Color = Color3.fromRGB(20, 16, 40)
	st.Parent = l
	tween(p, 1.6, { Position = start + Vector3.new(0, 6, 0) })
	task.delay(1.0, function()
		if l.Parent then
			tween(l, 0.6, { TextTransparency = 1 })
			tween(st, 0.6, { Transparency = 1 })
		end
	end)
	Debris:AddItem(p, 2)
end

function Game:Banner(text, colorKey, shake, floatText)
	self:Broadcast("banner", { text = text, color = colorKey or "Y", shake = shake and true or false })
	self:FloatText(floatText or text, colorKey)
end

function Game:SpinArrows()
	self.arrowBurst = 16
	self:SetArrowVisible()
end

function Game:RefreshVisuals()
	if self.destroyed then
		return
	end
	local col = Rules.ColorRGB[self.curColor] or Rules.ColorRGB.W
	if self.lastShownColor ~= self.curColor then
		self.lastShownColor = self.curColor
		tween(self.rim, 0.4, { Color = col })
		tween(self.colorDisc, 0.4, { Color = col })
		for _, a in pairs(self.arrows) do
			for _, p in ipairs(a.parts) do
				tween(p, 0.4, { Color = col })
			end
		end
	end
	for i = 1, self.n do
		local chair = self.chairs[i]
		local active = (i == self.turn) and not self.finished
		chair.glow.Color = active and chair.color or Color3.fromRGB(60, 56, 90)
		chair.glow.Size = active and Vector3.new(0.4, 8, 8) or Vector3.new(0.2, 6.4, 6.4)
		local tag = self.tags[i]
		tag.count.Text = tostring(#self.hands[i])
		tag.stroke.Color = active and Color3.fromRGB(255, 220, 60) or tag.color
		tag.stroke.Thickness = active and 6 or 3
		self:LayoutHandParts(i)
	end
end

function Game:LayoutHandParts(i)
	local list = self.handParts[i]
	if not list then
		list = {}
		self.handParts[i] = list
	end
	local want = math.min(#self.hands[i], MAX_SHOWN)
	while #list < want do
		local p = mkPart(self.ctx.folder, {
			Name = "HandCard" .. i,
			Size = BACK_SIZE,
			Color = self.backColors[i],
		})
		list[#list + 1] = p
	end
	while #list > want do
		local p = table.remove(list)
		p:Destroy()
	end
	local base, d = self:SeatPoint(i, HAND_R)
	local tangent = Vector3.new(d.Z, 0, -d.X)
	local y = self.ground + TABLE_TOP + 0.2
	local m = #list
	for j, p in ipairs(list) do
		local off = j - (m + 1) / 2
		local pos = Vector3.new(base.X, y + j * 0.03, base.Z) + tangent * off * 1.0 + d * (off * off * 0.06)
		local look = Vector3.new(self.center.X, pos.Y, self.center.Z)
		p.CFrame = CFrame.lookAt(pos, look) * CFrame.Angles(0, -off * 0.09, 0)
	end
end

function Game:FlyCard(card, fromSeat)
	if self.destroyed then
		return
	end
	local folder = self.ctx.folder
	local p = Instance.new("Part")
	p.Name = "PileCard"
	p.Anchored = true
	p.CanCollide = false
	p.Size = CARD_SIZE
	p.Color = Color3.new(1, 1, 1)
	p.Material = Enum.Material.SmoothPlastic
	local sg = Instance.new("SurfaceGui")
	sg.Face = Enum.NormalId.Top
	sg.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
	sg.CanvasSize = Vector2.new(400, 560)
	sg.LightInfluence = 0
	sg.Parent = p
	Rules.BuildFace(sg, card)

	local startPos
	if fromSeat then
		local b = self:SeatPoint(fromSeat, HAND_R)
		startPos = Vector3.new(b.X, self.ground + TABLE_TOP + 1.5, b.Z)
	else
		startPos = self:DrawPilePos() + Vector3.new(0, 1.5, 0)
	end
	local baseY = self.ground + TABLE_TOP + 0.25
	local yaw0 = self.rng:NextNumber() * math.pi * 2
	local yaw1 = (self.rng:NextNumber() - 0.5) * 0.9
	p.CFrame = CFrame.new(startPos) * CFrame.Angles(0, yaw0, 0)
	p.Parent = folder

	self.pileParts[#self.pileParts + 1] = p
	if #self.pileParts > 10 then
		local old = table.remove(self.pileParts, 1)
		old:Destroy()
		for _, q in ipairs(self.pileParts) do
			if q:GetAttribute("Landed") then
				q.CFrame = q.CFrame - Vector3.new(0, 0.1, 0)
			end
		end
	end

	task.spawn(function()
		local dur = 0.5
		local t0 = os.clock()
		while true do
			if self.destroyed or not p.Parent then
				return
			end
			local a = (os.clock() - t0) / dur
			if a >= 1 then
				break
			end
			local e = a * a * (3 - 2 * a)
			local idx = table.find(self.pileParts, p) or #self.pileParts
			local endPos = Vector3.new(self.center.X, baseY + idx * 0.1, self.center.Z)
			local pos = startPos:Lerp(endPos, e) + Vector3.new(0, math.sin(a * math.pi) * 7, 0)
			p.CFrame = CFrame.new(pos) * CFrame.Angles(0, yaw0 + (yaw1 - yaw0) * e, 0)
			task.wait()
		end
		if self.destroyed or not p.Parent then
			return
		end
		local idx = table.find(self.pileParts, p) or #self.pileParts
		p.CFrame = CFrame.new(self.center.X, baseY + idx * 0.1, self.center.Z) * CFrame.Angles(0, yaw1, 0)
		p:SetAttribute("Landed", true)
	end)
end

-- Little card backs flying from the draw pile into someone's hand.
function Game:FlyBacks(seat, count)
	for k = 1, math.min(count, 4) do
		task.spawn(function()
			task.wait((k - 1) * 0.12)
			if self.destroyed then
				return
			end
			local from = self:DrawPilePos() + Vector3.new(0, 1, 0)
			local b = self:SeatPoint(seat, HAND_R)
			local to = Vector3.new(b.X, self.ground + TABLE_TOP + 0.4, b.Z)
			local p = mkPart(self.ctx.folder, {
				Name = "FlyBack",
				Size = BACK_SIZE,
				Color = self.backColors[seat],
				CFrame = CFrame.new(from),
			})
			local t0 = os.clock()
			local dur = 0.4
			while true do
				if self.destroyed or not p.Parent then
					break
				end
				local a = (os.clock() - t0) / dur
				if a >= 1 then
					break
				end
				local e = a * a * (3 - 2 * a)
				p.CFrame = CFrame.new(from:Lerp(to, e) + Vector3.new(0, math.sin(a * math.pi) * 4, 0)) * CFrame.Angles(0, a * 6, 0)
				task.wait()
			end
			if p.Parent then
				p:Destroy()
			end
		end)
	end
end

function Game:Confetti()
	local c = self.center
	local p = mkPart(self.ctx.folder, {
		Name = "ConfettiEmitter",
		Size = Vector3.new(24, 1, 24),
		Transparency = 1,
		CFrame = CFrame.new(c.X, self.ground + TABLE_TOP + 16, c.Z),
	})
	local pe = Instance.new("ParticleEmitter")
	pe.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	pe.Rate = 0
	pe.Lifetime = NumberRange.new(2, 3.5)
	pe.Speed = NumberRange.new(4, 14)
	pe.SpreadAngle = Vector2.new(180, 180)
	pe.Acceleration = Vector3.new(0, -14, 0)
	pe.Size = NumberSequence.new(1.2, 0.6)
	pe.RotSpeed = NumberRange.new(-200, 200)
	pe.LightEmission = 0.6
	pe.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Rules.ColorRGB.R),
		ColorSequenceKeypoint.new(0.33, Rules.ColorRGB.B),
		ColorSequenceKeypoint.new(0.66, Rules.ColorRGB.G),
		ColorSequenceKeypoint.new(1, Rules.ColorRGB.Y),
	})
	pe.Parent = p
	pe:Emit(120)
	Debris:AddItem(p, 5)
end

-- messaging -----------------------------------------------------------------

function Game:Broadcast(msg, payload)
	if self.destroyed then
		return
	end
	self.ctx.broadcast(msg, payload)
end

function Game:SendHand(seat)
	local s = self.seats[seat]
	if self.destroyed or not s or s.isBot then
		return
	end
	local cards = {}
	for i, c in ipairs(self.hands[seat]) do
		cards[i] = copyCard(c)
	end
	self.ctx.send(seat, "hand", { cards = cards })
end

-- forSeat (optional): only that seat (the player who just drew) receives the
-- real drawnId. Card ids are assigned deterministically in Rules.BuildDeck(),
-- so broadcasting drawnId would reveal the drawn card to every opponent.
function Game:StatePayload(forSeat)
	local counts = {}
	for i = 1, self.n do
		counts[i] = #self.hands[i]
	end
	local drawnId = 0
	if forSeat and forSeat == self.turn and self.drew then
		drawnId = self.drawnId or 0
	end
	return {
		counts = counts,
		top = self.top and copyCard(self.top) or nil,
		color = self.curColor,
		dir = self.dir,
		turn = self.turn,
		pending = self.pending,
		drew = self.drew,
		drawnId = drawnId,
		deck = #self.drawPile,
	}
end

function Game:BroadcastState()
	self:Broadcast("state", self:StatePayload())
	if self.drew and self.turn then
		local personal = self:StatePayload(self.turn)
		if personal.drawnId ~= 0 then
			self.ctx.send(self.turn, "state", personal)
		end
	end
	self:RefreshVisuals()
end

-- cards ---------------------------------------------------------------------

function Game:EnsureDeck()
	if #self.drawPile > 0 then
		return
	end
	if #self.discard <= 1 then
		return
	end
	local top = table.remove(self.discard)
	local pile = self.discard
	self.discard = { top }
	Rules.Shuffle(pile, self.rng)
	self.drawPile = pile
	self:Broadcast("reshuffle", {})
	self:FloatText("RESHUFFLE!", "B")
end

function Game:ClearCrash(seat)
	if self.crash[seat] then
		self.crash[seat] = nil
		self:Broadcast("catchClear", { seat = seat })
	end
end

function Game:DrawCards(seat, count)
	local hand = self.hands[seat]
	local drawn = {}
	for _ = 1, count do
		self:EnsureDeck()
		local c = table.remove(self.drawPile)
		if not c then
			break
		end
		hand[#hand + 1] = c
		drawn[#drawn + 1] = c
	end
	self:ClearCrash(seat)
	self:SendHand(seat)
	if #drawn > 0 then
		self:FlyBacks(seat, #drawn)
		self:Broadcast("draw", { seat = seat, count = #drawn })
	end
	return drawn
end

-- turn flow -----------------------------------------------------------------

function Game:Advance(steps)
	self.turn = Rules.NextSeat(self.turn, self.dir, self.n, steps)
end

function Game:BeginTurn()
	if self.destroyed or self.finished then
		return
	end
	if os.clock() >= self.endClock then
		self:Finish(nil)
		return
	end
	self.turnId += 1
	self.locked = false
	self.drew = false
	self.drawnId = nil
	local id = self.turnId
	local seat = self.turn
	self:BroadcastState()
	self:Broadcast("turn", { seat = seat, time = Rules.TURN_TIME })
	task.spawn(function()
		local s = self.seats[seat]
		if s.isBot then
			task.wait(0.9 + self.rng:NextNumber() * 0.9)
			if self.destroyed or self.finished or self.turnId ~= id then
				return
			end
			self:BotTurn(seat, id, false)
		else
			local deadline = os.clock() + Rules.TURN_TIME
			while os.clock() < deadline do
				task.wait(0.25)
				if self.destroyed or self.finished or self.turnId ~= id then
					return
				end
				if self.seats[seat].isBot then
					return -- left mid-turn; OnPlayerLeft restarts the turn
				end
			end
			if self.destroyed or self.finished or self.turnId ~= id then
				return
			end
			self:Broadcast("notice", { text = tostring(s.name) .. " is AFK - auto-playing!" })
			self:BotTurn(seat, id, true)
		end
	end)
end

function Game:EndTurn(steps)
	self.turnId += 1
	self.drew = false
	self.drawnId = nil
	self.locked = true
	self:Advance(steps)
	local id = self.turnId
	task.delay(0.5, function()
		if self.destroyed or self.finished or self.turnId ~= id then
			return
		end
		self:BeginTurn()
	end)
end

function Game:Play(seat, cardId, color, target, auto)
	if self.destroyed or self.finished or self.locked then
		return false
	end
	if seat ~= self.turn then
		return false, "Not your turn"
	end
	local hand = self.hands[seat]
	local idx
	for i, c in ipairs(hand) do
		if c.id == cardId then
			idx = i
			break
		end
	end
	if not idx then
		return false, "You don't have that card"
	end
	local card = hand[idx]
	if self.drew and card.id ~= self.drawnId then
		return false, "Play the card you drew, or PASS"
	end
	if not Rules.CanPlay(card, self.top, self.curColor, self.pending) then
		return false, "You can't play that card"
	end
	if card.color == "W" and not Rules.IsColor(color) then
		return false, "Pick a colour"
	end
	local targetSeat
	if card.kind == "swap" then
		if type(target) ~= "number" or target == seat or not self.hands[target] then
			return false, "Pick a player to swap with"
		end
		targetSeat = target
	end

	table.remove(hand, idx)
	self:ClearCrash(seat)
	self.discard[#self.discard + 1] = card
	self.top = card
	if card.color == "W" then
		self.curColor = color
	else
		self.curColor = card.color
	end
	self.drew = false
	self.drawnId = nil
	self.turnId += 1
	self.locked = true
	self:Broadcast("play", { seat = seat, card = copyCard(card), color = self.curColor, target = targetSeat })
	self:FlyCard(card, seat)
	self:SendHand(seat)

	if #hand == 0 then
		self:BroadcastState()
		self:Finish(seat)
		return true
	end
	local kind = card.kind
	if #hand == 1 and kind ~= "swap" then
		self:OpenCrashWindow(seat, auto or self.seats[seat].isBot)
	end

	local steps = 1
	local myName = tostring(self.seats[seat].name)
	if kind == "freeze" then
		steps = 2
		local v = Rules.NextSeat(seat, self.dir, self.n, 1)
		self:Banner("FROZEN!", "B", false, tostring(self.seats[v].name) .. " is FROZEN!")
	elseif kind == "flip" then
		self.dir = -self.dir
		self:SpinArrows()
		if self.n == 2 then
			steps = 2
		end
		self:Banner("FLIP!", "G", false)
	elseif kind == "draw2" then
		self.pending += 2
		self:Banner("+" .. tostring(self.pending) .. "!", "R", self.pending >= 6)
	elseif kind == "rainbow4" then
		local v = Rules.NextSeat(seat, self.dir, self.n, 1)
		self:DrawCards(v, 4)
		steps = 2
		self:Banner("+4!", self.curColor, true, tostring(self.seats[v].name) .. " draws 4!")
	elseif kind == "swap" then
		local mine = self.hands[seat]
		self.hands[seat] = self.hands[targetSeat]
		self.hands[targetSeat] = mine
		self:ClearCrash(seat)
		self:ClearCrash(targetSeat)
		self:SendHand(seat)
		self:SendHand(targetSeat)
		self:Banner("SWAP!", "Y", false, myName .. " <> " .. tostring(self.seats[targetSeat].name))
		if #self.hands[seat] == 1 then
			self:OpenCrashWindow(seat, auto or self.seats[seat].isBot)
		end
		if #self.hands[targetSeat] == 1 then
			self:OpenCrashWindow(targetSeat, self.seats[targetSeat].isBot)
		end
	elseif kind == "rainbow" then
		self:Banner(string.upper(Rules.ColorNames[self.curColor]) .. "!", self.curColor, false)
	end
	self:BroadcastState()
	self:EndTurn(steps)
	return true
end

function Game:Draw(seat)
	if self.destroyed or self.finished or self.locked then
		return false
	end
	if seat ~= self.turn then
		return false, "Not your turn"
	end
	if self.pending > 0 then
		local k = self.pending
		self.pending = 0
		self:DrawCards(seat, k)
		self:Banner("DRAW " .. tostring(k), "R", false, tostring(self.seats[seat].name) .. " draws " .. tostring(k))
		self:BroadcastState()
		self:EndTurn(1)
		return true
	end
	if self.drew then
		return false, "You already drew - play it or PASS"
	end
	local drawn = self:DrawCards(seat, 1)
	local c = drawn[1]
	if not c then
		self:EndTurn(1)
		return true
	end
	self.drew = true
	self.drawnId = c.id
	self:BroadcastState()
	if not Rules.CanPlay(c, self.top, self.curColor, 0) then
		local id = self.turnId
		task.delay(0.9, function()
			if self.destroyed or self.finished or self.turnId ~= id or self.turn ~= seat then
				return
			end
			self:EndTurn(1)
		end)
	end
	return true
end

function Game:Pass(seat)
	if self.destroyed or self.finished or self.locked then
		return false
	end
	if seat ~= self.turn or not self.drew then
		return false, "You can only pass after drawing"
	end
	self:EndTurn(1)
	return true
end

-- crash / catch -------------------------------------------------------------

function Game:OpenCrashWindow(seat, auto)
	self.crashSeq += 1
	local wid = self.crashSeq
	self.crash[seat] = { id = wid, deadline = os.clock() + Rules.CRASH_WINDOW, called = false }
	self:Broadcast("crashWindow", { seat = seat, time = Rules.CRASH_WINDOW })
	if auto then
		if self.rng:NextNumber() < 0.9 then
			task.delay(0.8 + self.rng:NextNumber() * 1.6, function()
				if self.destroyed or self.finished then
					return
				end
				self:CallCrash(seat, wid)
			end)
		end
	end
	task.delay(Rules.CRASH_WINDOW + 0.05, function()
		if self.destroyed or self.finished then
			return
		end
		local w = self.crash[seat]
		if not w or w.id ~= wid or w.called or #self.hands[seat] ~= 1 then
			return
		end
		self:Broadcast("catchable", { seat = seat })
		for j = 1, self.n do
			if j ~= seat and self.seats[j].isBot and self.rng:NextNumber() < 0.85 then
				task.delay(1 + self.rng:NextNumber() * 1.5, function()
					if self.destroyed or self.finished then
						return
					end
					self:Catch(j, seat)
				end)
			end
		end
	end)
end

function Game:CallCrash(seat, wid)
	if self.destroyed or self.finished then
		return false
	end
	local w = self.crash[seat]
	if not w or w.called or (wid and w.id ~= wid) or #self.hands[seat] ~= 1 then
		return false
	end
	if os.clock() >= w.deadline then
		return false
	end
	w.called = true
	self.crash[seat] = nil
	self:Broadcast("crashCalled", { seat = seat })
	self:Broadcast("catchClear", { seat = seat })
	self:Banner("CRASH!", "R", false, tostring(self.seats[seat].name) .. ": CRASH!")
	return true
end

function Game:Catch(by, target)
	if self.destroyed or self.finished then
		return false
	end
	if type(target) ~= "number" or by == target or not self.hands[target] then
		return false
	end
	local w = self.crash[target]
	if not w or w.called or os.clock() < w.deadline or #self.hands[target] ~= 1 then
		return false
	end
	self.crash[target] = nil
	self:Broadcast("catchClear", { seat = target })
	self:DrawCards(target, 2)
	self:Broadcast("caught", { seat = target, by = by })
	self:Banner("CAUGHT!", "Y", false, tostring(self.seats[target].name) .. " forgot CRASH! +2")
	self:BroadcastState()
	return true
end

-- bots ----------------------------------------------------------------------

function Game:BotChoose(seat)
	local hand = self.hands[seat]
	local nextSeat = Rules.NextSeat(seat, self.dir, self.n, 1)
	local nextCount = #self.hands[nextSeat]
	local minOpp = math.huge
	for j = 1, self.n do
		if j ~= seat then
			minOpp = math.min(minOpp, #self.hands[j])
		end
	end
	local counts = {}
	for _, c in ipairs(hand) do
		if c.color ~= "W" then
			counts[c.color] = (counts[c.color] or 0) + 1
		end
	end
	local best, bestScore
	for _, c in ipairs(hand) do
		if Rules.CanPlay(c, self.top, self.curColor, self.pending) then
			local sc = self.rng:NextNumber() * 0.5
			local k = c.kind
			if #hand == 1 then
				sc += 100
			end
			if k == "num" then
				sc += 3 + (counts[c.color] or 0) * 0.3 + c.n * 0.05
			elseif k == "freeze" or k == "draw2" then
				sc += 2 + (nextCount <= 2 and 5 or 0)
			elseif k == "flip" then
				sc += 2
			elseif k == "swap" then
				if #hand >= minOpp + 3 then
					sc += 7
				else
					sc -= 2
				end
			elseif k == "rainbow" then
				sc += (#hand <= 2) and 8 or -3
			elseif k == "rainbow4" then
				sc += (#hand <= 2 or nextCount <= 2) and 8 or -4
			end
			if not best or sc > bestScore then
				best = c
				bestScore = sc
			end
		end
	end
	return best
end

function Game:BotPickColor(seat, played)
	local counts = { R = 0, B = 0, G = 0, Y = 0 }
	for _, c in ipairs(self.hands[seat]) do
		if c.color ~= "W" and c.id ~= played.id then
			counts[c.color] += 1
		end
	end
	local bestC, bestN = nil, -1
	for _, col in ipairs(Rules.COLORS) do
		local v = counts[col] + self.rng:NextNumber() * 0.5
		if v > bestN then
			bestN = v
			bestC = col
		end
	end
	return bestC or Rules.COLORS[self.rng:NextInteger(1, 4)]
end

function Game:BotPickSwapTarget(seat)
	local best, bestN
	for j = 1, self.n do
		if j ~= seat then
			local v = #self.hands[j] + self.rng:NextNumber() * 0.5
			if not best or v < bestN then
				best = j
				bestN = v
			end
		end
	end
	return best
end

function Game:BotPlay(seat, card, auto)
	local color, target
	if card.color == "W" then
		color = self:BotPickColor(seat, card)
	end
	if card.kind == "swap" then
		target = self:BotPickSwapTarget(seat)
	end
	local ok = self:Play(seat, card.id, color, target, auto)
	if not ok and not self.finished and not self.destroyed and seat == self.turn and not self.drew then
		self:Draw(seat)
	end
end

-- Plays one whole turn for a bot (or for an AFK human).
function Game:BotTurn(seat, id, afk)
	local function stale()
		return self.destroyed or self.finished or self.turnId ~= id
	end
	if stale() or self.turn ~= seat then
		return
	end
	if not self.drew then
		local card = self:BotChoose(seat)
		if card then
			self:BotPlay(seat, card, afk)
			return
		end
		self:Draw(seat)
		if stale() or not self.drew then
			return
		end
		task.wait(0.8)
		if stale() then
			return
		end
	end
	local drawn
	for _, c in ipairs(self.hands[seat]) do
		if c.id == self.drawnId then
			drawn = c
			break
		end
	end
	if drawn and Rules.CanPlay(drawn, self.top, self.curColor, 0) then
		self:BotPlay(seat, drawn, afk)
	else
		self:Pass(seat)
	end
end

-- lifecycle -----------------------------------------------------------------

function Game:Start()
	if self.destroyed then
		return
	end
	self.endClock = os.clock() + Rules.MAX_TIME

	for i, s in ipairs(self.seats) do
		if not s.isBot and s.player then
			local cf = self.chairs[i].seat.CFrame * CFrame.new(0, 3.5, 0)
			self.ctx.teleport(i, cf)
			self.ctx.setMovement(i, false)
			task.delay(0.6, function()
				if self.destroyed then
					return
				end
				pcall(function()
					local char = s.player and s.player.Character
					local hum = char and char:FindFirstChildOfClass("Humanoid")
					if hum and hum.Sit == false then
						self.chairs[i].seat:Sit(hum)
					end
				end)
			end)
		end
	end

	-- deck + deal
	self.drawPile = Rules.BuildDeck()
	Rules.Shuffle(self.drawPile, self.rng)
	for i = 1, self.n do
		for _ = 1, Rules.START_HAND do
			local c = table.remove(self.drawPile)
			local h = self.hands[i]
			h[#h + 1] = c
		end
	end
	local first
	for _ = 1, 300 do
		local c = table.remove(self.drawPile)
		if c.kind == "num" then
			first = c
			break
		end
		table.insert(self.drawPile, 1, c)
	end
	first = first or table.remove(self.drawPile)
	self.discard = { first }
	self.top = first
	self.curColor = first.color == "W" and Rules.COLORS[self.rng:NextInteger(1, 4)] or first.color
	self:FlyCard(first, nil)

	for i = 1, self.n do
		self:SendHand(i)
		self:FlyBacks(i, 4)
	end
	self:BroadcastState()
	self:Banner("COLOR CRASH!", "Y", false)

	task.delay(Rules.MAX_TIME + 2, function()
		if not self.destroyed and not self.finished then
			self:Finish(nil)
		end
	end)

	task.delay(2.2, function()
		if self.destroyed or self.finished then
			return
		end
		self.turn = self.rng:NextInteger(1, self.n)
		self:BeginTurn()
	end)
end

function Game:Finish(winner)
	if self.finished or self.destroyed then
		return
	end
	self.finished = true
	self.turnId += 1
	self.locked = true
	local order = {}
	local pts = {}
	for i = 1, self.n do
		order[i] = i
		local p = 0
		for _, c in ipairs(self.hands[i]) do
			p += Rules.CardPoints(c)
		end
		pts[i] = p
	end
	table.sort(order, function(a, b)
		local wa = (a == winner) and 0 or 1
		local wb = (b == winner) and 0 or 1
		if wa ~= wb then
			return wa < wb
		end
		local ca, cb = #self.hands[a], #self.hands[b]
		if ca ~= cb then
			return ca < cb
		end
		if pts[a] ~= pts[b] then
			return pts[a] < pts[b]
		end
		return a < b
	end)
	local w = winner or order[1]
	self:Broadcast("win", { seat = w, timeUp = winner == nil })
	self:FloatText(tostring(self.seats[w].name) .. " WINS!", "Y")
	self:Confetti()
	self:RefreshVisuals()
	task.delay(4, function()
		if self.destroyed then
			return
		end
		self.ctx.finish(order)
	end)
end

function Game:OnAction(player, seat, action, data)
	if self.destroyed or self.finished then
		return
	end
	if type(action) ~= "string" or type(seat) ~= "number" or not self.hands[seat] then
		return
	end
	local seatInfo = self.seats[seat]
	if not seatInfo or seatInfo.player ~= player or seatInfo.isBot then
		return
	end
	if type(data) ~= "table" then
		data = {}
	end
	local ok, reason
	if action == "play" then
		local id = data.cardId
		if type(id) ~= "number" then
			return
		end
		local color = data.color
		if type(color) ~= "string" then
			color = nil
		end
		local target = data.target
		if type(target) == "number" then
			target = math.floor(target)
		else
			target = nil
		end
		ok, reason = self:Play(seat, id, color, target, false)
	elseif action == "draw" then
		ok, reason = self:Draw(seat)
	elseif action == "pass" then
		ok, reason = self:Pass(seat)
	elseif action == "crash" then
		ok = self:CallCrash(seat)
	elseif action == "catch" then
		local t = data.target
		if type(t) ~= "number" then
			return
		end
		ok = self:Catch(seat, math.floor(t))
	end
	if ok == false and reason then
		self.ctx.send(seat, "notice", { text = reason })
	end
end

function Game:OnPlayerLeft(player, seatIndex)
	if self.destroyed or self.finished then
		return
	end
	if seatIndex == self.turn and not self.locked then
		self:BeginTurn() -- bot logic takes over immediately
	end
end

function Game:Destroy()
	self.destroyed = true
	if self.hbConn then
		self.hbConn:Disconnect()
		self.hbConn = nil
	end
end

return Game
