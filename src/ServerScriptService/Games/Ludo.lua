-- Dash Home (game id "ludo") — server module.
-- Original race-to-home board game: roll a 6 to leave base, race 51 squares round
-- the ring, climb your home lane, bonk rivals back to base. All names/art original.

local TweenService = game:GetService("TweenService")
local Debris = game:GetService("Debris")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Rules = require(Shared:WaitForChild("Rules"):WaitForChild("LudoRules"))

-- Tuning ---------------------------------------------------------------------
local CELL = 10.5 -- studs per grid cell (15 cells ≈ 158 studs)
local SLAB_SIZE = 165
local TILE_TOP = 2.5 -- y of tile surface (local to origin)
local PAWN_Y = 3.1 -- pivot height of a pawn (centre of its base disc)
local PLATFORM_H = 8
local PLATFORM_OFFSET = 96
local TURN_TIME = 15
local MATCH_CAP = 15 * 60
local HOP_TIME = 0.22
local FINISH_SCALE = 0.55
local STACK_SCALE = 0.7

local WHITE = Color3.fromRGB(255, 255, 255)
local CREAM = Color3.fromRGB(250, 245, 225)
local GOLD = Color3.fromRGB(255, 200, 40)
local RED = Color3.fromRGB(255, 70, 70)
local GREEN = Color3.fromRGB(60, 220, 120)

local SEAT_COLORS = Config.SeatColors

local Game = {}
Game.__index = Game

-- Helpers --------------------------------------------------------------------

local function cellLocal(c: number, r: number, y: number): Vector3
	return Vector3.new((c - 7) * CELL, y, (r - 7) * CELL)
end

-- direction (sx,sz) of the corner where seat's platform sits
local function seatDir(seat: number)
	local sx, sz = -1, -1
	for _ = 2, seat do
		sx, sz = -sz, sx
	end
	return sx, sz
end

local function newPart(parent: Instance?, props: { [string]: any })
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanTouch = false
	p.CastShadow = false
	p.Material = Enum.Material.SmoothPlastic
	for k, v in pairs(props) do
		(p :: any)[k] = v
	end
	p.Parent = parent
	return p
end

-- vertical cylinder; `cf` is the centre (axis made vertical)
local function vcyl(parent: Instance?, name: string, height: number, diam: number, cf: CFrame, color: Color3, material: Enum.Material?)
	local p = Instance.new("Part")
	p.Name = name
	p.Shape = Enum.PartType.Cylinder
	p.Size = Vector3.new(height, diam, diam)
	p.CFrame = cf * CFrame.Angles(0, 0, math.pi / 2)
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	p.Anchored = true
	p.CanCollide = false
	p.CanTouch = false
	p.CastShadow = false
	p.Parent = parent
	return p
end

local function ball(parent: Instance?, name: string, diam: number, cf: CFrame, color: Color3, material: Enum.Material?)
	local p = Instance.new("Part")
	p.Name = name
	p.Shape = Enum.PartType.Ball
	p.Size = Vector3.new(diam, diam, diam)
	p.CFrame = cf
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	p.Anchored = true
	p.CanCollide = false
	p.CanTouch = false
	p.CastShadow = false
	p.Parent = parent
	return p
end

local function luminance(c: Color3): number
	return 0.299 * c.R + 0.587 * c.G + 0.114 * c.B
end

local function darker(c: Color3, amt: number): Color3
	return c:Lerp(Color3.new(0, 0, 0), amt)
end

local function lighter(c: Color3, amt: number): Color3
	return c:Lerp(Color3.new(1, 1, 1), amt)
end

-- Die face data: value, outward normal, tangent a, tangent b
local FACES = {
	{ 1, Vector3.new(0, 1, 0), Vector3.new(1, 0, 0), Vector3.new(0, 0, 1) },
	{ 6, Vector3.new(0, -1, 0), Vector3.new(1, 0, 0), Vector3.new(0, 0, 1) },
	{ 2, Vector3.new(0, 0, 1), Vector3.new(1, 0, 0), Vector3.new(0, 1, 0) },
	{ 5, Vector3.new(0, 0, -1), Vector3.new(1, 0, 0), Vector3.new(0, 1, 0) },
	{ 3, Vector3.new(1, 0, 0), Vector3.new(0, 0, 1), Vector3.new(0, 1, 0) },
	{ 4, Vector3.new(-1, 0, 0), Vector3.new(0, 0, 1), Vector3.new(0, 1, 0) },
}
local PIPS = {
	[1] = { { 0, 0 } },
	[2] = { { -1, -1 }, { 1, 1 } },
	[3] = { { -1, -1 }, { 0, 0 }, { 1, 1 } },
	[4] = { { -1, -1 }, { -1, 1 }, { 1, -1 }, { 1, 1 } },
	[5] = { { -1, -1 }, { -1, 1 }, { 1, -1 }, { 1, 1 }, { 0, 0 } },
	[6] = { { -1, -1 }, { -1, 0 }, { -1, 1 }, { 1, -1 }, { 1, 0 }, { 1, 1 } },
}
-- rotation that brings the face showing `value` to the top
local HALF = math.pi / 2
local FACE_ROT = {
	[1] = CFrame.new(),
	[6] = CFrame.Angles(math.pi, 0, 0),
	[2] = CFrame.Angles(-HALF, 0, 0),
	[5] = CFrame.Angles(HALF, 0, 0),
	[3] = CFrame.Angles(0, 0, HALF),
	[4] = CFrame.Angles(0, 0, -HALF),
}

-- Construction ---------------------------------------------------------------

function Game.new(ctx)
	local self = setmetatable({}, Game)
	self.ctx = ctx
	self.n = math.min(#ctx.seats, 4)
	self.rng = ctx.rng or Random.new()
	self.origin = ctx.origin
	self.folder = ctx.folder
	self.destroyed = false
	self.started = false
	self.over = false
	self.timeUp = false
	self.conns = {}
	self.pawns = {}
	self.models = {}
	self.restCF = {}
	self.restScale = {}
	self.homeSlot = {}
	self.homeCount = {}
	self.place = {}
	self.finishOrder = {}
	self.bouncing = {}
	self.fx = {}
	self.legalSet = {}
	self.phase = "idle"
	self.turn = 1
	self.sixes = 0
	self.rollRequested = false
	self.chosen = nil
	for s = 1, self.n do
		self.pawns[s] = { -1, -1, -1, -1 }
		self.models[s] = {}
		self.restCF[s] = {}
		self.restScale[s] = { 1, 1, 1, 1 }
		self.homeSlot[s] = {}
		self.homeCount[s] = 0
	end
	self:BuildBoard()
	self:BuildPlatforms()
	self:BuildPawns()
	self:BuildDie()
	return self
end

function Game:SeatColor(seat: number): Color3
	local s = self.ctx.seats[seat]
	return (s and s.color) or SEAT_COLORS[seat] or WHITE
end

function Game:SeatName(seat: number): string
	local s = self.ctx.seats[seat]
	return (s and s.name) or ("Player " .. tostring(seat))
end

function Game:IsHuman(seat: number): boolean
	local s = self.ctx.seats[seat]
	return s ~= nil and s.player ~= nil and not s.isBot
end

function Game:BuildBoard()
	local f = self.folder
	local o = self.origin

	newPart(f, {
		Name = "Ground",
		Size = Vector3.new(560, 2, 560),
		CFrame = o * CFrame.new(0, -1, 0),
		Color = Color3.fromRGB(30, 26, 58),
		CanCollide = true,
	})
	newPart(f, {
		Name = "BoardSlab",
		Size = Vector3.new(SLAB_SIZE, 2, SLAB_SIZE),
		CFrame = o * CFrame.new(0, 1, 0),
		Color = Color3.fromRGB(24, 22, 48),
		CanCollide = true,
	})
	-- neon edge strips, one colour per side
	local half = SLAB_SIZE / 2 - 1
	local edges = {
		{ Vector3.new(SLAB_SIZE, 1.2, 2), Vector3.new(0, 2.6, -half), 1 },
		{ Vector3.new(2, 1.2, SLAB_SIZE), Vector3.new(half, 2.6, 0), 2 },
		{ Vector3.new(SLAB_SIZE, 1.2, 2), Vector3.new(0, 2.6, half), 3 },
		{ Vector3.new(2, 1.2, SLAB_SIZE), Vector3.new(-half, 2.6, 0), 4 },
	}
	for i, e in ipairs(edges) do
		newPart(f, {
			Name = "Edge" .. i,
			Size = e[1],
			CFrame = o * CFrame.new(e[2]),
			Color = SEAT_COLORS[e[3]],
			Material = Enum.Material.Neon,
		})
	end

	local tileSize = CELL - 1
	local function tile(name: string, c: number, r: number, color: Color3)
		return newPart(f, {
			Name = name,
			Size = Vector3.new(tileSize, 0.5, tileSize),
			CFrame = o * CFrame.new(cellLocal(c, r, TILE_TOP - 0.25)),
			Color = color,
		})
	end

	-- ring
	for abs = 0, Rules.TRACK_LEN - 1 do
		local cell = Rules.TrackCells[abs + 1]
		local color = CREAM
		local isStart = abs % Rules.START_SPACING == 0
		if isStart then
			color = SEAT_COLORS[abs // Rules.START_SPACING + 1] or CREAM
		end
		local t = tile("Tile" .. abs, cell[1], cell[2], color)
		if Rules.SAFE[abs] then
			local sg = Instance.new("SurfaceGui")
			sg.Face = Enum.NormalId.Top
			sg.CanvasSize = Vector2.new(100, 100)
			sg.LightInfluence = 0
			sg.Parent = t
			local l = Instance.new("TextLabel")
			l.Size = UDim2.fromScale(1, 1)
			l.BackgroundTransparency = 1
			l.Text = isStart and "▶" or "⭐"
			l.TextScaled = true
			l.Font = Enum.Font.GothamBlack
			l.TextColor3 = isStart and WHITE or Color3.fromRGB(240, 170, 0)
			l.Parent = sg
		end
	end

	-- home lanes + base blocks
	for s = 1, 4 do
		local color = SEAT_COLORS[s]
		for pos = Rules.LANE_FIRST, Rules.FINISH - 1 do
			local c, r = Rules.CellOf(s, pos)
			tile("Lane" .. s .. "_" .. pos, c, r, lighter(color, 0.15))
		end
		local bc, br = Rules.BaseCenter(s)
		newPart(f, {
			Name = "Base" .. s,
			Size = Vector3.new(6 * CELL - 1.5, 0.5, 6 * CELL - 1.5),
			CFrame = o * CFrame.new(cellLocal(bc, br, TILE_TOP - 0.25)),
			Color = darker(color, 0.1),
		})
		vcyl(f, "BaseInner" .. s, 0.2, 6 * CELL - 14, o * CFrame.new(cellLocal(bc, br, TILE_TOP + 0.1)), lighter(color, 0.45))
		for i = 1, 4 do
			local c, r = Rules.BaseSlot(s, i)
			vcyl(f, "Slot" .. s .. "_" .. i, 0.3, 7.2, o * CFrame.new(cellLocal(c, r, TILE_TOP + 0.2)), darker(color, 0.35))
		end
		-- the corner cell of the central 3x3 gets the seat colour
		local cc, cr = Rules.Rotate(6, 6, s - 1)
		tile("Corner" .. s, cc, cr, color)
	end

	-- glowing goal
	local goal = vcyl(f, "GoalGlow", 0.3, 11, o * CFrame.new(cellLocal(7, 7, TILE_TOP + 0.15)), GOLD, Enum.Material.Neon)
	local light = Instance.new("PointLight")
	light.Color = GOLD
	light.Range = 40
	light.Brightness = 3
	light.Parent = goal
	TweenService:Create(goal, TweenInfo.new(0.9, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { Transparency = 0.45 }):Play()
	local spark = newPart(f, {
		Name = "GoalSparkles",
		Size = Vector3.new(1, 1, 1),
		CFrame = o * CFrame.new(cellLocal(7, 7, TILE_TOP + 4)),
		Transparency = 1,
	})
	local em = Instance.new("ParticleEmitter")
	em.Rate = 8
	em.Lifetime = NumberRange.new(1.2, 2)
	em.Speed = NumberRange.new(4, 9)
	em.SpreadAngle = Vector2.new(180, 180)
	em.Size = NumberSequence.new(1.2, 0)
	em.LightEmission = 1
	em.Color = ColorSequence.new(GOLD, WHITE)
	em.Parent = spark
end

function Game:BuildPlatforms()
	local f = self.folder
	local o = self.origin
	self.standCF = {}
	for s = 1, self.n do
		local sx, sz = seatDir(s)
		local color = self:SeatColor(s)
		local cx, cz = sx * PLATFORM_OFFSET, sz * PLATFORM_OFFSET
		newPart(f, {
			Name = "Platform" .. s,
			Size = Vector3.new(26, PLATFORM_H, 26),
			CFrame = o * CFrame.new(cx, PLATFORM_H / 2, cz),
			Color = darker(color, 0.45),
			CanCollide = true,
		})
		newPart(f, {
			Name = "PlatformTop" .. s,
			Size = Vector3.new(26.5, 0.6, 26.5),
			CFrame = o * CFrame.new(cx, PLATFORM_H + 0.3, cz),
			Color = color,
			Material = Enum.Material.Neon,
			CanCollide = true,
		})
		local tag = newPart(f, {
			Name = "NameTag" .. s,
			Size = Vector3.new(1, 1, 1),
			CFrame = o * CFrame.new(cx, PLATFORM_H + 14, cz),
			Transparency = 1,
		})
		local bb = Instance.new("BillboardGui")
		bb.Size = UDim2.fromOffset(240, 50)
		bb.AlwaysOnTop = true
		bb.LightInfluence = 0
		bb.MaxDistance = 400
		bb.Adornee = tag
		bb.Parent = tag
		local l = Instance.new("TextLabel")
		l.Size = UDim2.fromScale(1, 1)
		l.BackgroundTransparency = 1
		l.Text = self:SeatName(s)
		l.TextScaled = true
		l.Font = Enum.Font.FredokaOne
		l.TextColor3 = color
		l.Parent = bb
		local st = Instance.new("UIStroke")
		st.Thickness = 2.5
		st.Color = Color3.fromRGB(15, 12, 28)
		st.Parent = l
		self.standCF[s] = o * CFrame.lookAt(Vector3.new(cx, PLATFORM_H + 3.6, cz), Vector3.new(0, PLATFORM_H + 3.6, 0))
	end
end

function Game:PawnLocal(seat: number, i: number, pos: number): Vector3
	if pos == -1 then
		local c, r = Rules.BaseSlot(seat, i)
		return cellLocal(c, r, PAWN_Y)
	elseif pos >= Rules.FINISH then
		local slot = self.homeSlot[seat][i] or i
		local qx, qz = -2.6, -2.6
		for _ = 2, seat do
			qx, qz = -qz, qx
		end
		local ox = ((slot - 1) % 2 - 0.5) * 2.4
		local oz = (math.floor((slot - 1) / 2) - 0.5) * 2.4
		return Vector3.new(qx + ox, PAWN_Y + 0.1, qz + oz)
	end
	local c, r = Rules.CellOf(seat, pos)
	return cellLocal(c, r, PAWN_Y)
end

-- world CFrame for a local position; pawns face the board centre
function Game:PoseCF(lp: Vector3): CFrame
	if math.sqrt(lp.X * lp.X + lp.Z * lp.Z) < 0.5 then
		return self.origin * CFrame.new(lp)
	end
	return self.origin * CFrame.lookAt(lp, Vector3.new(0, lp.Y, 0))
end

function Game:BuildPawn(seat: number, i: number)
	local ctx = self.ctx
	local color = self:SeatColor(seat)
	local tok = ctx.getCosmetic(seat, "token")
	local tokId = (tok and tok.id) or "pawn"
	local accent = (tok and tok.color) or WHITE
	local model = Instance.new("Model")
	model.Name = string.format("Pawn_%d_%d", seat, i)
	model:SetAttribute("Seat", seat)
	model:SetAttribute("Pawn", i)

	local at = function(y: number)
		return CFrame.new(0, y, 0)
	end
	local base = vcyl(model, "Base", 1.2, 4.6, at(0), color)
	vcyl(model, "Collar", 0.5, 3.4, at(0.85), accent)
	vcyl(model, "Body", 2.4, 2.4, at(2.3), color)
	local head = ball(model, "Head", 3.0, at(4.7), color)
	ball(model, "EyeL", 0.55, CFrame.new(-0.65, 4.9, -1.3), Color3.fromRGB(20, 20, 30))
	ball(model, "EyeR", 0.55, CFrame.new(0.65, 4.9, -1.3), Color3.fromRGB(20, 20, 30))
	if tokId == "tophat" then
		vcyl(model, "Brim", 0.35, 4.0, at(6.1), accent)
		vcyl(model, "Hat", 2.2, 2.4, at(7.3), accent)
		vcyl(model, "Band", 0.5, 2.5, at(6.7), color)
	elseif tokId == "crown" then
		vcyl(model, "CrownBase", 1.0, 2.8, at(6.5), accent, Enum.Material.Neon)
		for _, sp in ipairs({ { 1.1, 1.1 }, { -1.1, 1.1 }, { 1.1, -1.1 }, { -1.1, -1.1 } }) do
			ball(model, "Spike", 0.9, CFrame.new(sp[1], 7.3, sp[2]), accent, Enum.Material.Neon)
		end
	end

	-- little number so the UI buttons map to pawns
	local bb = Instance.new("BillboardGui")
	bb.Size = UDim2.fromOffset(34, 34)
	bb.StudsOffset = Vector3.new(0, 2.6, 0)
	bb.AlwaysOnTop = true
	bb.LightInfluence = 0
	bb.MaxDistance = 300
	bb.Adornee = head
	bb.Parent = head
	local l = Instance.new("TextLabel")
	l.Size = UDim2.fromScale(1, 1)
	l.BackgroundTransparency = 1
	l.Text = tostring(i)
	l.TextScaled = true
	l.Font = Enum.Font.FredokaOne
	l.TextColor3 = WHITE
	l.Parent = bb
	local st = Instance.new("UIStroke")
	st.Thickness = 2
	st.Color = Color3.fromRGB(15, 12, 28)
	st.Parent = l

	local cd = Instance.new("ClickDetector")
	cd.MaxActivationDistance = 1000
	cd.Parent = model
	table.insert(
		self.conns,
		cd.MouseClick:Connect(function(plr)
			self:TryChoose(plr, seat, i)
		end)
	)

	-- pivot = centre of the base disc. The base is the PrimaryPart so the
	-- model-parented ClickDetector has a reference part; the explicit
	-- WorldPivot below keeps the pivot at the disc centre regardless.
	base.Name = "Base"
	model.PrimaryPart = base
	model.WorldPivot = CFrame.new(0, 0, 0)
	local cf = self:PoseCF(self:PawnLocal(seat, i, -1))
	model:PivotTo(cf)
	model.Parent = self.folder
	self.models[seat][i] = model
	self.restCF[seat][i] = cf
	self.restScale[seat][i] = 1
end

function Game:BuildPawns()
	for s = 1, self.n do
		for i = 1, 4 do
			self:BuildPawn(s, i)
		end
	end
end

function Game:BuildDie()
	local model = Instance.new("Model")
	model.Name = "Die"
	local body = newPart(model, {
		Name = "Body",
		Size = Vector3.new(8, 8, 8),
		CFrame = CFrame.new(),
		Color = Color3.fromRGB(245, 245, 240),
	})
	self.dieBody = body
	self.diePips = {}
	for _, face in ipairs(FACES) do
		local value, n, a, b = face[1], face[2], face[3], face[4]
		for _, uv in ipairs(PIPS[value]) do
			local pos = n * 3.9 + a * (uv[1] * 2.2) + b * (uv[2] * 2.2)
			local pip = ball(model, "Pip", 1.3, CFrame.new(pos), Color3.fromRGB(30, 30, 40))
			table.insert(self.diePips, pip)
		end
	end
	model.PrimaryPart = body
	self.dieHome = self.origin * CFrame.new(0, TILE_TOP + 17, 0)
	self.dieYaw = 0
	self.dieValue = 1
	model:PivotTo(self.dieHome)
	model.Parent = self.folder
	self.die = model
end

-- Utilities --------------------------------------------------------------------

function Game:Broadcast(msg: string, payload: any)
	if not self.destroyed then
		self.ctx.broadcast(msg, payload)
	end
end

function Game:Banner(text: string, color: Color3?, seconds: number?)
	self:Broadcast("banner", { text = text, color = color or GOLD, seconds = seconds or 1.6 })
end

function Game:Sfx(name: string)
	self:Broadcast("sfx", { name = name })
end

function Game:SendState()
	local arr = {}
	for s = 1, self.n do
		local p = self.pawns[s]
		arr[s] = { p[1], p[2], p[3], p[4] }
	end
	self:Broadcast("state", { pawns = arr })
end

-- Blocking frame-by-frame animation; fn(alpha 0..1), normally ends with fn(1).
-- If destroyed mid-animation it returns early WITHOUT fn(1): callers must
-- check self.destroyed right after calling Animate before touching models.
function Game:Animate(duration: number, fn: (number) -> ())
	local t0 = os.clock()
	while not self.destroyed do
		local a = (os.clock() - t0) / duration
		if a >= 1 then
			fn(1)
			return
		end
		fn(a)
		task.wait()
	end
end

function Game:FloatText(localPos: Vector3, text: string, color: Color3, big: boolean?)
	local anchor = newPart(self.folder, {
		Name = "FloatText",
		Size = Vector3.new(1, 1, 1),
		CFrame = self.origin * CFrame.new(localPos),
		Transparency = 1,
	})
	local bb = Instance.new("BillboardGui")
	bb.Size = big and UDim2.fromOffset(360, 120) or UDim2.fromOffset(240, 80)
	bb.AlwaysOnTop = true
	bb.LightInfluence = 0
	bb.MaxDistance = 600
	bb.Adornee = anchor
	bb.Parent = anchor
	local l = Instance.new("TextLabel")
	l.Size = UDim2.fromScale(1, 1)
	l.BackgroundTransparency = 1
	l.Text = text
	l.TextScaled = true
	l.Font = Enum.Font.FredokaOne
	l.TextColor3 = color
	l.Parent = bb
	local st = Instance.new("UIStroke")
	st.Thickness = 4
	st.Color = Color3.fromRGB(15, 12, 28)
	st.Parent = l
	TweenService:Create(anchor, TweenInfo.new(1.5, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { CFrame = anchor.CFrame + Vector3.new(0, 16, 0) }):Play()
	local fade = TweenInfo.new(0.7, Enum.EasingStyle.Quad, Enum.EasingDirection.In, 0, false, 0.9)
	TweenService:Create(l, fade, { TextTransparency = 1 }):Play()
	TweenService:Create(st, fade, { Transparency = 1 }):Play()
	Debris:AddItem(anchor, 2)
end

function Game:Sparkle(localPos: Vector3, color: Color3, count: number)
	local p = newPart(self.folder, {
		Name = "Sparkle",
		Size = Vector3.new(1, 1, 1),
		CFrame = self.origin * CFrame.new(localPos),
		Transparency = 1,
	})
	local e = Instance.new("ParticleEmitter")
	e.Rate = 0
	e.Lifetime = NumberRange.new(0.8, 1.5)
	e.Speed = NumberRange.new(16, 34)
	e.SpreadAngle = Vector2.new(180, 180)
	e.Size = NumberSequence.new(1.8, 0)
	e.LightEmission = 1
	e.Acceleration = Vector3.new(0, -30, 0)
	e.Color = ColorSequence.new(color, WHITE)
	e.Parent = p
	e:Emit(count)
	Debris:AddItem(p, 2.5)
end

-- Pawn movement -----------------------------------------------------------------

function Game:HopTo(seat: number, i: number, toCF: CFrame, toScale: number, height: number, dur: number)
	local model = self.models[seat][i]
	local fromCF = self.restCF[seat][i]
	local fromS = self.restScale[seat][i]
	self:Animate(dur, function(t)
		local pos = fromCF.Position:Lerp(toCF.Position, t) + Vector3.new(0, height * 4 * t * (1 - t), 0)
		local rot = fromCF.Rotation:Lerp(toCF.Rotation, t)
		model:PivotTo(CFrame.new(pos) * rot)
		local s = fromS + (toScale - fromS) * t
		model:ScaleTo(s * (1 + 0.18 * math.sin(math.pi * t)))
	end)
	if self.destroyed then
		return
	end
	self.restCF[seat][i] = toCF
	self.restScale[seat][i] = toScale
	-- landing squash
	self:Animate(0.12, function(t)
		model:ScaleTo(toScale * (1 - 0.16 * math.sin(math.pi * t)))
	end)
	if self.destroyed then
		return
	end
	model:ScaleTo(toScale)
end

function Game:LaunchHome(seat: number, i: number)
	local model = self.models[seat][i]
	local fromCF = self.restCF[seat][i]
	local fromS = self.restScale[seat][i]
	local toCF = self:PoseCF(self:PawnLocal(seat, i, -1))
	self:Animate(1.1, function(t)
		local pos = fromCF.Position:Lerp(toCF.Position, t) + Vector3.new(0, 48 * 4 * t * (1 - t), 0)
		local rot = fromCF.Rotation:Lerp(toCF.Rotation, t)
		local spin = CFrame.Angles(t * math.pi * 2, t * math.pi * 6, 0)
		model:PivotTo(CFrame.new(pos) * spin * rot)
		model:ScaleTo(fromS + (1 - fromS) * t)
	end)
	if self.destroyed then
		return
	end
	model:PivotTo(toCF)
	self.restCF[seat][i] = toCF
	self.restScale[seat][i] = 1
	self:Animate(0.15, function(t)
		model:ScaleTo(1 - 0.18 * math.sin(math.pi * t))
	end)
	if self.destroyed then
		return
	end
	model:ScaleTo(1)
	self:Sfx("pop")
end

-- Spread pawns that share a square and shrink finished ones into the goal.
function Game:Layout()
	local groups = {}
	local slotIdx = {}
	for s = 1, self.n do
		for i = 1, 4 do
			local pos = self.pawns[s][i]
			if pos >= 0 and pos < Rules.FINISH then
				local c, r = Rules.CellOf(s, pos)
				local key = c * 100 + r
				local g = groups[key]
				if not g then
					g = {}
					groups[key] = g
				end
				table.insert(g, { s, i })
				slotIdx[s * 10 + i] = #g
			end
		end
	end
	local moves = {}
	for s = 1, self.n do
		for i = 1, 4 do
			local pos = self.pawns[s][i]
			local lp = self:PawnLocal(s, i, pos)
			local scale = 1
			if pos == Rules.FINISH then
				scale = FINISH_SCALE
			elseif pos >= 0 then
				local c, r = Rules.CellOf(s, pos)
				local g = groups[c * 100 + r]
				if g and #g > 1 then
					local ang = (slotIdx[s * 10 + i] / #g) * math.pi * 2
					lp = lp + Vector3.new(math.cos(ang) * 2.6, 0, math.sin(ang) * 2.6)
					scale = STACK_SCALE
				end
			end
			local cf = self:PoseCF(lp)
			local fromCF = self.restCF[s][i]
			local fromS = self.restScale[s][i]
			if (fromCF.Position - cf.Position).Magnitude > 0.05 or math.abs(fromS - scale) > 0.01 then
				table.insert(moves, { model = self.models[s][i], s = s, i = i, fromCF = fromCF, toCF = cf, fromS = fromS, toS = scale })
			end
		end
	end
	if #moves == 0 then
		return
	end
	self:Animate(0.2, function(t)
		for _, m in ipairs(moves) do
			m.model:PivotTo(m.fromCF:Lerp(m.toCF, t))
			m.model:ScaleTo(m.fromS + (m.toS - m.fromS) * t)
		end
	end)
	if self.destroyed then
		return
	end
	for _, m in ipairs(moves) do
		self.restCF[m.s][m.i] = m.toCF
		self.restScale[m.s][m.i] = m.toS
	end
end

-- Selection visuals ---------------------------------------------------------------

function Game:ClearSelection()
	for _, inst in ipairs(self.fx) do
		inst:Destroy()
	end
	self.fx = {}
	for _, e in pairs(self.bouncing) do
		local model = self.models[e.seat][e.pawn]
		if model then
			model:PivotTo(self.restCF[e.seat][e.pawn])
		end
	end
	self.bouncing = {}
	self.legalSet = {}
end

function Game:ShowSelection(seat: number, legal, roll: number)
	self:ClearSelection()
	local color = self:SeatColor(seat)
	local infos = {}
	for _, i in ipairs(legal) do
		local pos = self.pawns[seat][i]
		local np = (pos == -1) and 0 or (pos + roll)
		local cap = #Rules.Victims(self.pawns, seat, np) > 0
		table.insert(infos, { pawn = i, from = pos, to = np, cap = cap, home = np == Rules.FINISH })
		self.legalSet[i] = true
		local model = self.models[seat][i]
		local hl = Instance.new("Highlight")
		hl.Adornee = model
		hl.FillColor = color
		hl.FillTransparency = 0.5
		hl.OutlineColor = WHITE
		hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
		hl.Parent = model
		table.insert(self.fx, hl)
		-- selection ring under the pawn
		local rest = self.restCF[seat][i]
		local ring = vcyl(self.folder, "SelRing", 0.3, 8, CFrame.new(rest.Position.X, self.origin.Position.Y + TILE_TOP + 0.45, rest.Position.Z), color, Enum.Material.Neon)
		ring.Transparency = 0.2
		table.insert(self.fx, ring)
		-- destination marker
		local c, r = Rules.CellOf(seat, np)
		local dest = vcyl(self.folder, "DestMarker", 0.3, 7, self.origin * CFrame.new(cellLocal(c, r, TILE_TOP + 0.5)), cap and RED or (np == Rules.FINISH and GOLD or WHITE), Enum.Material.Neon)
		dest.Transparency = 0.3
		TweenService:Create(dest, TweenInfo.new(0.45, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { Transparency = 0.8 }):Play()
		table.insert(self.fx, dest)
		self.bouncing[seat * 10 + i] = { seat = seat, pawn = i }
	end
	return infos
end

function Game:BounceLoop()
	while not self.destroyed do
		local t = os.clock()
		for _, e in pairs(self.bouncing) do
			local model = self.models[e.seat][e.pawn]
			local cf = self.restCF[e.seat][e.pawn]
			if model and cf then
				local h = math.abs(math.sin(t * 6)) * 2.4
				model:PivotTo(CFrame.new(0, h, 0) * cf)
			end
		end
		task.wait()
	end
end

-- Input -----------------------------------------------------------------------------

function Game:TryChoose(player: Player, seatIndex: any, pawn: any)
	if self.destroyed or self.phase ~= "move" then
		return
	end
	if type(seatIndex) ~= "number" or seatIndex ~= self.turn then
		return
	end
	local s = self.ctx.seats[seatIndex]
	if not s or s.player ~= player or s.isBot then
		return
	end
	if type(pawn) ~= "number" or pawn ~= pawn then
		return
	end
	pawn = math.floor(pawn)
	if not self.legalSet[pawn] then
		return
	end
	self.chosen = pawn
end

function Game:OnAction(player, seatIndex, action, data)
	if self.destroyed or self.over then
		return
	end
	if type(seatIndex) ~= "number" then
		return
	end
	local s = self.ctx.seats[seatIndex]
	if not s or s.player ~= player or s.isBot then
		return
	end
	if action == "roll" then
		if self.phase == "roll" and self.turn == seatIndex then
			self.rollRequested = true
		end
	elseif action == "move" then
		if type(data) == "table" then
			self:TryChoose(player, seatIndex, data.pawn)
		end
	end
end

function Game:OnPlayerLeft(player, seatIndex)
	-- MatchService flipped the seat to a bot; the turn loop reads seat state live.
end

-- Dice ----------------------------------------------------------------------------------

function Game:RollDie(seat: number, value: number)
	local ctx = self.ctx
	local item = ctx.getCosmetic(seat, "dice")
	local color = (item and item.color) or Color3.fromRGB(245, 245, 240)
	self.dieBody.Color = color
	local pipColor = luminance(color) > 0.5 and Color3.fromRGB(30, 30, 40) or Color3.fromRGB(250, 250, 250)
	for _, p in ipairs(self.diePips) do
		p.Color = pipColor
	end
	self:Broadcast("rollstart", { seat = seat })
	local yaw = self.rng:NextNumber(0, math.pi * 2)
	local final = CFrame.Angles(0, yaw, 0) * FACE_ROT[value]
	local nx = self.rng:NextInteger(1, 3)
	local ny = self.rng:NextInteger(2, 4)
	local nz = self.rng:NextInteger(1, 3)
	local home = self.dieHome.Position
	local die = self.die
	self:Animate(1.3, function(t)
		local h = 20 * 4 * t * (1 - t)
		local e = 1 - (1 - t) * (1 - t)
		local rot = CFrame.Angles(nx * math.pi * 2 * e, ny * math.pi * 2 * e, nz * math.pi * 2 * e)
		die:PivotTo(CFrame.new(home + Vector3.new(0, h, 0)) * rot * final)
	end)
	if self.destroyed then
		return
	end
	die:PivotTo(CFrame.new(home) * final)
	self.dieValue = value
	self:Sfx("dice")
	self:FloatText(Vector3.new(0, TILE_TOP + 28, 0), tostring(value), self:SeatColor(seat), true)
	task.wait(0.35)
end

-- Move execution -----------------------------------------------------------------------

function Game:ExecuteMove(seat: number, pawn: number, roll: number)
	self:ClearSelection()
	local from = self.pawns[seat][pawn]
	local to = (from == -1) and 0 or (from + roll)

	if from == -1 then
		self:Sfx("swoosh")
		local lp = self:PawnLocal(seat, pawn, 0)
		self:HopTo(seat, pawn, self:PoseCF(lp), 1, 12, 0.5)
	else
		for p = from + 1, to do
			if self.destroyed then
				return false, false
			end
			if p == Rules.FINISH then
				self.homeCount[seat] += 1
				self.homeSlot[seat][pawn] = self.homeCount[seat]
			end
			local lp = self:PawnLocal(seat, pawn, p)
			self:HopTo(seat, pawn, self:PoseCF(lp), (p == Rules.FINISH) and FINISH_SCALE or 1, 4, HOP_TIME)
			self:Sfx("pop")
		end
	end
	if self.destroyed then
		return false, false
	end
	self.pawns[seat][pawn] = to

	-- captures
	local victims = Rules.Victims(self.pawns, seat, to)
	local captured = #victims > 0
	if captured then
		local lp = self:PawnLocal(seat, pawn, to)
		for _, v in ipairs(victims) do
			self.pawns[v.seat][v.pawn] = -1
		end
		self:Sfx("hit")
		self:FloatText(lp + Vector3.new(0, 8, 0), "BONK!", RED, true)
		self:Sparkle(lp + Vector3.new(0, 3, 0), RED, 40)
		self:Banner("BONK!", RED, 1.4)
		self:Broadcast("bonk", { seat = seat })
		local pending = #victims
		for _, v in ipairs(victims) do
			task.spawn(function()
				self:LaunchHome(v.seat, v.pawn)
				pending -= 1
			end)
		end
		while pending > 0 and not self.destroyed do
			task.wait()
		end
	end

	local homed = (to == Rules.FINISH)
	if homed then
		local lp = self:PawnLocal(seat, pawn, to)
		self:Sparkle(lp + Vector3.new(0, 4, 0), self:SeatColor(seat), 60)
		self:Sparkle(lp + Vector3.new(0, 8, 0), GOLD, 40)
		self:FloatText(lp + Vector3.new(0, 10, 0), "HOME!", GREEN, true)
		self:Banner("HOME!", GREEN, 1.4)
		self:Sfx("coin")
	end
	if self.destroyed then
		return captured, homed
	end
	self:Layout()
	self:SendState()
	return captured, homed
end

-- Turn flow --------------------------------------------------------------------------------

function Game:WaitHuman(seat: number, duration: number, cond: () -> boolean): boolean
	local deadline = os.clock() + duration
	while not self.destroyed and os.clock() < deadline and self:IsHuman(seat) do
		if cond() then
			return true
		end
		task.wait(0.1)
	end
	return cond()
end

function Game:PlayTurn(seat: number): boolean
	local human = self:IsHuman(seat)
	self.phase = "roll"
	self.rollRequested = false
	self.chosen = nil
	self.legalSet = {}
	self:Broadcast("turn", { seat = seat, phase = "roll", duration = TURN_TIME })
	if human then
		self:WaitHuman(seat, TURN_TIME, function()
			return self.rollRequested
		end)
	else
		task.wait(self.rng:NextNumber(0.7, 1.3))
	end
	if self.destroyed then
		return false
	end

	self.phase = "rolling"
	local roll = self.rng:NextInteger(1, 6)
	self:RollDie(seat, roll)
	if self.destroyed then
		return false
	end
	self:Broadcast("rolled", { seat = seat, value = roll })

	if roll == 6 then
		self.sixes += 1
	else
		self.sixes = 0
	end
	if self.sixes >= 3 then
		self:Banner("THREE SIXES! TURN LOST", RED, 1.8)
		self.sixes = 0
		task.wait(1.2)
		return false
	end

	local legal = Rules.LegalMoves(self.pawns, seat, roll)
	if #legal == 0 then
		self:Banner("NO MOVES!", Color3.fromRGB(200, 200, 230), 1.0)
		task.wait(1.0)
		return roll == 6
	end
	if roll == 6 then
		self:Banner("SIX! ROLL AGAIN", GOLD, 1.3)
	end

	local pawn
	if #legal == 1 then
		self:ShowSelection(seat, legal, roll)
		task.wait(0.7)
		pawn = legal[1]
	else
		local infos = self:ShowSelection(seat, legal, roll)
		self.phase = "move"
		self:Broadcast("turn", { seat = seat, phase = "move", roll = roll, duration = TURN_TIME, legal = infos })
		if human then
			self:WaitHuman(seat, TURN_TIME, function()
				return self.chosen ~= nil
			end)
			pawn = self.chosen
		else
			task.wait(self.rng:NextNumber(0.8, 1.4))
		end
		if pawn == nil then
			pawn = Rules.ChooseBot(self.pawns, seat, roll, legal, self.rng)
		end
	end
	if self.destroyed then
		return false
	end

	self.phase = "moving"
	self:ExecuteMove(seat, pawn, roll)
	if self.destroyed then
		return false
	end

	if self.homeCount[seat] >= 4 and not self.place[seat] then
		table.insert(self.finishOrder, seat)
		self.place[seat] = #self.finishOrder
		self:Banner(self:SeatName(seat) .. " IS HOME FREE! #" .. self.place[seat], self:SeatColor(seat), 2.2)
		self:Broadcast("place", { seat = seat, place = self.place[seat] })
		task.wait(0.8)
		return false
	end
	return roll == 6
end

function Game:NextTurn()
	self.sixes = 0
	for _ = 1, self.n do
		self.turn = self.turn % self.n + 1
		if not self.place[self.turn] then
			return
		end
	end
end

function Game:IsFinished(): boolean
	return self.timeUp or #self.finishOrder >= math.max(1, self.n - 1)
end

function Game:Run()
	self.turn = self.rng:NextInteger(1, self.n)
	while not self.destroyed and not self.over do
		if self:IsFinished() then
			break
		end
		local seat = self.turn
		if self.place[seat] then
			self:NextTurn()
		else
			local extra = self:PlayTurn(seat)
			if self.destroyed then
				return
			end
			if self:IsFinished() then
				break
			end
			if not extra then
				self:NextTurn()
			end
		end
	end
	if not self.destroyed then
		self:EndMatch()
	end
end

function Game:EndMatch()
	if self.over then
		return
	end
	self.over = true
	self.phase = "over"
	self:ClearSelection()
	local ranking = {}
	local placed = {}
	for _, s in ipairs(self.finishOrder) do
		table.insert(ranking, s)
		placed[s] = true
	end
	local rest = {}
	for s = 1, #self.ctx.seats do
		if not placed[s] then
			table.insert(rest, s)
		end
	end
	table.sort(rest, function(a, b)
		local pa = self.pawns[a] and Rules.Progress(self.pawns, a) or 0
		local pb = self.pawns[b] and Rules.Progress(self.pawns, b) or 0
		if pa ~= pb then
			return pa > pb
		end
		return a < b
	end)
	for _, s in ipairs(rest) do
		table.insert(ranking, s)
	end
	local winner = ranking[1]
	self:Broadcast("winner", { seat = winner, name = self:SeatName(winner) })
	self:Sfx("win")
	-- victory hops
	if self.models[winner] then
		for i = 1, 4 do
			task.spawn(function()
				for _ = 1, 3 do
					if self.destroyed then
						return
					end
					self:HopTo(winner, i, self.restCF[winner][i], self.restScale[winner][i], 8, 0.4)
				end
			end)
		end
		self:Sparkle(Vector3.new(0, TILE_TOP + 8, 0), self:SeatColor(winner), 120)
	end
	task.wait(3.5)
	if not self.destroyed then
		self.ctx.finish(ranking)
	end
end

-- Contract -------------------------------------------------------------------------------------

function Game:Start()
	if self.started or self.destroyed then
		return
	end
	self.started = true
	for s = 1, #self.ctx.seats do
		if self.standCF[s] then
			self.ctx.teleport(s, self.standCF[s])
			self.ctx.setMovement(s, false)
		end
	end
	self:SendState()
	task.spawn(function()
		self:BounceLoop()
	end)
	self.capThread = task.delay(MATCH_CAP, function()
		self.timeUp = true
	end)
	task.spawn(function()
		task.wait(1.8)
		if not self.destroyed then
			self:Run()
		end
	end)
end

function Game:Destroy()
	self.destroyed = true
	for _, c in ipairs(self.conns) do
		c:Disconnect()
	end
	self.conns = {}
	if self.capThread then
		pcall(task.cancel, self.capThread)
		self.capThread = nil
	end
end

return Game
