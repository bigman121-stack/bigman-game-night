-- Stack Attack (game id "stackattack") — server module.
-- Original turn-based stacking game on a floating sky island. Each player has a
-- crane claw that swings over a shared tower; release to drop a real physics
-- block. Blocks still standing after settling score; toppling the tower costs
-- a point and resets the platform. 3 minutes or 40 blocks, then rank by score.

local TweenService = game:GetService("TweenService")
local Debris = game:GetService("Debris")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Rules = require(Shared:WaitForChild("Rules"):WaitForChild("StackAttackRules"))

-- Tuning ---------------------------------------------------------------------
local RANGE = Rules.RANGE
local PAD_TOP = Rules.PAD_TOP
local PAD_SIZE = Rules.PAD_SIZE
local CLAW_PARK_DIST = 22
local CLAW_PARK_Y = 34
local CLAW_ABOVE = 11 -- hub height above the tower top while aiming
local SLIDE_SPEED = 14 -- studs/s for a steered claw
local WIND_PUSH = 6.5 -- studs/s while a gust blows
local WIND_TIME = 0.7
local WIND_MAX = 4
local KILL_Y = -30 -- blocks below origin.Y - 30 are destroyed
local TOWER_R = 9 -- horizontal radius that still counts as "on the tower"
local MAX_R = 40 -- nothing physical may wander further than this
local DEBRIS_LIFE = 4
local BOT_GIVE_UP = 2.5
local HIST_TIME = 0.4 -- seconds of claw history kept for lag compensation

local WHITE = Color3.fromRGB(255, 255, 255)
local GOLD = Color3.fromRGB(255, 200, 40)
local RED = Color3.fromRGB(255, 70, 70)
local GREEN = Color3.fromRGB(70, 225, 120)
local PINK = Color3.fromRGB(244, 114, 182)
local CYAN = Color3.fromRGB(80, 220, 255)
local DARK = Color3.fromRGB(15, 12, 28)

local SEAT_COLORS = Config.SeatColors

local Game = {}
Game.__index = Game

-- Helpers --------------------------------------------------------------------

local function newPart(parent: Instance?, props: { [string]: any }): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanTouch = false
	p.CanQuery = false
	p.CastShadow = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Material = Enum.Material.SmoothPlastic
	for k, v in pairs(props) do
		(p :: any)[k] = v
	end
	p.Parent = parent
	return p
end

-- vertical cylinder; `cf` is the centre (axis made vertical)
local function vcyl(parent: Instance?, name: string, height: number, diam: number, cf: CFrame, color: Color3, material: Enum.Material?): Part
	return newPart(parent, {
		Name = name,
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(height, diam, diam),
		CFrame = cf * CFrame.Angles(0, 0, math.pi / 2),
		Color = color,
		Material = material or Enum.Material.SmoothPlastic,
	})
end

local function ball(parent: Instance?, name: string, diam: number, cf: CFrame, color: Color3, material: Enum.Material?): Part
	return newPart(parent, {
		Name = name,
		Shape = Enum.PartType.Ball,
		Size = Vector3.new(diam, diam, diam),
		CFrame = cf,
		Color = color,
		Material = material or Enum.Material.SmoothPlastic,
	})
end

local function lighter(c: Color3, amt: number): Color3
	return c:Lerp(WHITE, amt)
end

local function darker(c: Color3, amt: number): Color3
	return c:Lerp(Color3.new(0, 0, 0), amt)
end

local function smooth(t: number): number
	return t * t * (3 - 2 * t)
end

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
	self.conns = {}
	self.phase = "idle"
	self.turn = 1
	self.scores = {}
	self.combos = {}
	self.placed = {}
	for s = 1, self.n do
		self.scores[s] = 0
		self.combos[s] = 0
		self.placed[s] = 0
	end
	self.blocks = {} -- { part, seat, state = "tower" | "debris", t }
	self.held = nil
	self.heldDrop = 0
	self.drops = 0
	self.towerCount = 0
	self.towerTop = PAD_TOP
	self.startTime = os.clock()
	self.nextWind = math.huge
	self.nextKind = Rules.PickKind(self.rng)
	-- claw state for the active turn
	self.clawBase = 0
	self.clawOffset = 0
	self.sweepPhase = 0
	self.swayT = 0
	self.windOff = 0
	self.windPush = 0
	self.windPushUntil = 0
	self.manualTarget = nil
	self.releaseRequested = false
	self.releaseX = nil
	self.lastSlide = 0
	self.clawHist = {}
	self.claws = {}
	self.lamps = {}
	self.buttons = {}
	self.standCF = {}
	self:BuildArena()
	self:BuildBalconies()
	self:BuildClaws()
	return self
end

function Game:W(lp: Vector3): CFrame
	return self.origin * CFrame.new(lp)
end

function Game:Local(p: Vector3): Vector3
	return self.origin:PointToObjectSpace(p)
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

function Game:BuildArena()
	local f = self.folder
	local rng = self.rng

	-- floating grassy island
	vcyl(f, "IslandTop", 4, 130, self:W(Vector3.new(0, -2, 0)), Color3.fromRGB(110, 210, 90), Enum.Material.Grass).CanCollide = true
	vcyl(f, "IslandRim", 1.2, 131, self:W(Vector3.new(0, -0.9, 0)), Color3.fromRGB(150, 235, 120), Enum.Material.SmoothPlastic)
	for i = 1, 5 do
		local d = 128 - i * 22
		local shade = Color3.fromRGB(150 - i * 12, 105 - i * 8, 70 - i * 6)
		vcyl(f, "IslandRock" .. i, 8, d, self:W(Vector3.new(0, -4 - (i - 0.5) * 8, 0)), shade, Enum.Material.Rock)
	end
	ball(f, "IslandTip", 16, self:W(Vector3.new(0, -46, 0)), Color3.fromRGB(80, 60, 45), Enum.Material.Rock)

	-- invisible safety net far below so stray characters do not fall forever
	newPart(f, {
		Name = "SafetyNet",
		Size = Vector3.new(400, 2, 400),
		CFrame = self:W(Vector3.new(0, KILL_Y - 6, 0)),
		Transparency = 1,
		CanCollide = true,
	})

	-- trees + flowers (placed between the balconies)
	for i = 0, 3 do
		local a = math.pi / 4 + i * math.pi / 2
		local p = Vector3.new(math.sin(a) * 50, 0, math.cos(a) * 50)
		vcyl(f, "Trunk", 10, 2.4, self:W(p + Vector3.new(0, 5, 0)), Color3.fromRGB(120, 80, 45), Enum.Material.Wood)
		ball(f, "Leaves", 11, self:W(p + Vector3.new(0, 12, 0)), Color3.fromRGB(60, 180, 80), Enum.Material.Grass)
		ball(f, "Leaves", 8, self:W(p + Vector3.new(2.5, 16, 1)), Color3.fromRGB(90, 205, 95), Enum.Material.Grass)
	end
	local flowerColors = { PINK, GOLD, WHITE, Color3.fromRGB(170, 120, 255) }
	for _ = 1, 26 do
		local a = rng:NextNumber(0, math.pi * 2)
		local r = rng:NextNumber(14, 60)
		local p = Vector3.new(math.sin(a) * r, 0.5, math.cos(a) * r)
		ball(f, "Flower", rng:NextNumber(0.8, 1.4), self:W(p), flowerColors[rng:NextInteger(1, #flowerColors)], Enum.Material.Neon)
	end

	-- the tower pillar + platform (anchored)
	local pillarH = PAD_TOP - 1.5
	vcyl(f, "Pillar", pillarH, 7, self:W(Vector3.new(0, pillarH / 2, 0)), Color3.fromRGB(245, 240, 250), Enum.Material.Marble)
	for i = 1, 3 do
		vcyl(f, "PillarRing", 0.6, 7.4, self:W(Vector3.new(0, i * pillarH / 4, 0)), PINK, Enum.Material.Neon)
	end
	self.pad = newPart(f, {
		Name = "Pad",
		Size = Vector3.new(PAD_SIZE, 1.5, PAD_SIZE),
		CFrame = self:W(Vector3.new(0, PAD_TOP - 0.75, 0)),
		Color = Color3.fromRGB(255, 170, 210),
		Material = Enum.Material.SmoothPlastic,
		CanCollide = true,
		CanQuery = true,
		CustomPhysicalProperties = PhysicalProperties.new(2, 1, 0, 1, 1),
	})
	self.padColor = self.pad.Color
	local half = PAD_SIZE / 2 + 0.2
	local rims = {
		{ Vector3.new(PAD_SIZE + 0.8, 0.6, 0.4), Vector3.new(0, PAD_TOP - 0.5, -half) },
		{ Vector3.new(PAD_SIZE + 0.8, 0.6, 0.4), Vector3.new(0, PAD_TOP - 0.5, half) },
		{ Vector3.new(0.4, 0.6, PAD_SIZE + 0.8), Vector3.new(-half, PAD_TOP - 0.5, 0) },
		{ Vector3.new(0.4, 0.6, PAD_SIZE + 0.8), Vector3.new(half, PAD_TOP - 0.5, 0) },
	}
	for _, r in ipairs(rims) do
		newPart(f, { Name = "PadRim", Size = r[1], CFrame = self:W(r[2]), Color = CYAN, Material = Enum.Material.Neon })
	end
	-- "perfect" bullseye (non-colliding decal-thin disc)
	self.bullseye = vcyl(f, "Bullseye", 0.06, Rules.PERFECT_DIST * 2, self:W(Vector3.new(0, PAD_TOP + 0.03, 0)), GOLD, Enum.Material.Neon)
	vcyl(f, "BullRing", 0.04, 3, self:W(Vector3.new(0, PAD_TOP + 0.02, 0)), WHITE, Enum.Material.SmoothPlastic).Transparency = 0.4

	-- clouds drifting around the island
	for _ = 1, 18 do
		local a = rng:NextNumber(0, math.pi * 2)
		local r = rng:NextNumber(90, 220)
		local c = Vector3.new(math.sin(a) * r, rng:NextNumber(-50, 70), math.cos(a) * r)
		local bob = rng:NextNumber(2, 5)
		local dur = rng:NextNumber(3, 6)
		for _ = 1, rng:NextInteger(3, 5) do
			local off = Vector3.new(rng:NextNumber(-10, 10), rng:NextNumber(-2, 3), rng:NextNumber(-6, 6))
			local b = ball(f, "Cloud", rng:NextNumber(10, 18), self:W(c + off), WHITE, Enum.Material.SmoothPlastic)
			b.Transparency = 0.08
			TweenService:Create(b, TweenInfo.new(dur, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), {
				CFrame = b.CFrame + Vector3.new(0, bob, 0),
			}):Play()
		end
	end

	-- rainbow arc in the distance
	local bands = {
		Color3.fromRGB(255, 80, 80),
		Color3.fromRGB(255, 160, 60),
		Color3.fromRGB(255, 230, 80),
		Color3.fromRGB(90, 220, 110),
		Color3.fromRGB(80, 160, 255),
		Color3.fromRGB(170, 100, 255),
	}
	local SEGS = 18
	for b, col in ipairs(bands) do
		local radius = 120 - b * 5
		local segLen = math.pi * radius / SEGS + 0.6
		for i = 0, SEGS - 1 do
			local t = (i + 0.5) / SEGS * math.pi
			local p = Vector3.new(math.cos(t) * radius, math.sin(t) * radius - 20, -190)
			local seg = newPart(f, {
				Name = "Rainbow",
				Size = Vector3.new(segLen, 5, 1),
				CFrame = self:W(p) * CFrame.Angles(0, 0, t + math.pi / 2),
				Color = col,
				Material = Enum.Material.Neon,
			})
			seg.Transparency = 0.35
		end
	end
end

function Game:BuildBalconies()
	local f = self.folder
	for s = 1, self.n do
		local dir = Rules.SeatDir(s)
		local rot = Rules.SeatRot(s)
		local color = self:SeatColor(s)
		local P = dir * Rules.BALCONY_DIST + Vector3.new(0, Rules.BALCONY_Y, 0)
		local base = self.origin * CFrame.new(P) * rot -- faces the tower; X = right

		newPart(f, {
			Name = "Balcony" .. s,
			Size = Vector3.new(12, 1, 9),
			CFrame = base * CFrame.new(0, -0.5, 0),
			Color = lighter(color, 0.35),
			CanCollide = true,
		})
		newPart(f, {
			Name = "BalconyStripe" .. s,
			Size = Vector3.new(12.2, 0.4, 9.2),
			CFrame = base * CFrame.new(0, -1.1, 0),
			Color = color,
			Material = Enum.Material.Neon,
		})
		vcyl(f, "BalconyPost" .. s, Rules.BALCONY_Y - 1, 3, self.origin * CFrame.new(P + dir * 1.5 - Vector3.new(0, Rules.BALCONY_Y / 2 + 0.5, 0)), Color3.fromRGB(245, 240, 250), Enum.Material.Marble)
		-- glass walls (front faces the tower: -Z in base space)
		local walls = {
			{ Vector3.new(12, 3, 0.3), CFrame.new(0, 1.5, -4.4) },
			{ Vector3.new(12, 3, 0.3), CFrame.new(0, 1.5, 4.4) },
			{ Vector3.new(0.3, 3, 9), CFrame.new(-5.9, 1.5, 0) },
			{ Vector3.new(0.3, 3, 9), CFrame.new(5.9, 1.5, 0) },
		}
		for _, w in ipairs(walls) do
			local g = newPart(f, {
				Name = "Glass",
				Size = w[1],
				CFrame = base * w[2],
				Color = Color3.fromRGB(200, 240, 255),
				Material = Enum.Material.Glass,
				CanCollide = true,
			})
			g.Transparency = 0.6
			newPart(f, {
				Name = "Rail",
				Size = Vector3.new(w[1].X + 0.2, 0.35, w[1].Z + 0.2),
				CFrame = base * w[2] * CFrame.new(0, 1.6, 0),
				Color = color,
				Material = Enum.Material.Neon,
			})
		end
		-- big drop button on a pedestal in front of the player (decor + feedback)
		newPart(f, {
			Name = "ButtonStand",
			Size = Vector3.new(1.6, 2.6, 1.6),
			CFrame = base * CFrame.new(0, 1.3, -3),
			Color = Color3.fromRGB(60, 60, 80),
			CanCollide = true,
		})
		local btnCF = base * CFrame.new(0, 2.75, -3)
		local btn = vcyl(f, "DropButton" .. s, 0.5, 1.4, btnCF, RED, Enum.Material.Neon)
		self.buttons[s] = { part = btn, cf = btn.CFrame }
		-- turn lamp on a pole
		newPart(f, {
			Name = "LampPole",
			Size = Vector3.new(0.4, 7, 0.4),
			CFrame = base * CFrame.new(5.5, 3.5, 4),
			Color = Color3.fromRGB(60, 60, 80),
		})
		local lamp = ball(f, "TurnLamp" .. s, 1.8, base * CFrame.new(5.5, 7.4, 4), color, Enum.Material.SmoothPlastic)
		lamp.Transparency = 0.3
		local light = Instance.new("PointLight")
		light.Color = color
		light.Range = 18
		light.Brightness = 3
		light.Enabled = false
		light.Parent = lamp
		self.lamps[s] = { part = lamp, light = light }

		-- name tag
		local tag = newPart(f, {
			Name = "NameTag" .. s,
			Size = Vector3.new(1, 1, 1),
			CFrame = base * CFrame.new(0, 9, 2),
			Transparency = 1,
		})
		local bb = Instance.new("BillboardGui")
		bb.Size = UDim2.fromOffset(220, 46)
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
		st.Color = DARK
		st.Parent = l

		self.standCF[s] = self.origin * CFrame.lookAt(P + dir * 1.5 + Vector3.new(0, 3, 0), Vector3.new(0, Rules.BALCONY_Y + 3, 0))
	end
end

function Game:BuildClaws()
	for s = 1, self.n do
		local color = self:SeatColor(s)
		local model = Instance.new("Model")
		model.Name = "Claw" .. s
		local hub = newPart(model, {
			Name = "Hub",
			Size = Vector3.new(3.2, 1.2, 3.2),
			Color = color,
			Material = Enum.Material.Metal,
		})
		local cap = ball(model, "Cap", 2.2, CFrame.new(), lighter(color, 0.4), Enum.Material.SmoothPlastic)
		local cable = newPart(model, {
			Name = "Cable",
			Size = Vector3.new(0.3, 60, 0.3),
			Color = Color3.fromRGB(50, 50, 60),
			Material = Enum.Material.Metal,
		})
		local balloon = ball(model, "Balloon", 7, CFrame.new(), lighter(color, 0.2), Enum.Material.SmoothPlastic)
		local pl = newPart(model, { Name = "ProngL", Size = Vector3.new(0.5, 3, 2.4), Color = Color3.fromRGB(70, 70, 85), Material = Enum.Material.Metal })
		local pr = newPart(model, { Name = "ProngR", Size = Vector3.new(0.5, 3, 2.4), Color = Color3.fromRGB(70, 70, 85), Material = Enum.Material.Metal })
		local guide = newPart(model, {
			Name = "Guide",
			Size = Vector3.new(0.2, 40, 0.2),
			Color = color,
			Material = Enum.Material.Neon,
		})
		guide.Transparency = 1
		local light = Instance.new("PointLight")
		light.Color = color
		light.Range = 14
		light.Brightness = 2
		light.Parent = hub
		model.PrimaryPart = hub
		model.Parent = self.folder
		local claw = {
			model = model,
			hub = hub,
			cap = cap,
			cable = cable,
			balloon = balloon,
			pl = pl,
			pr = pr,
			guide = guide,
			grip = 1.6,
			open = 0,
			localCF = CFrame.new(),
		}
		self.claws[s] = claw
		self:PlaceClaw(s, self:ParkCF(s), 0)
	end
end

function Game:ParkCF(seat: number): CFrame
	local y = math.max(CLAW_PARK_Y, self.towerTop + CLAW_ABOVE)
	return CFrame.new(Rules.SeatDir(seat) * CLAW_PARK_DIST + Vector3.new(0, y, 0)) * Rules.SeatRot(seat)
end

function Game:AimCF(seat: number, offset: number): CFrame
	return CFrame.new(Rules.SlideAxis(seat) * offset + Vector3.new(0, self.towerTop + CLAW_ABOVE, 0)) * Rules.SeatRot(seat)
end

-- Positions every claw part from a local CFrame. open: 0 = gripping, 1 = open.
function Game:PlaceClaw(seat: number, localCF: CFrame, open: number)
	local claw = self.claws[seat]
	if not claw then
		return
	end
	claw.localCF = localCF
	claw.open = open
	local cf = self.origin * localCF
	local g = claw.grip + 0.3
	claw.hub.CFrame = cf
	claw.cap.CFrame = cf * CFrame.new(0, 0.9, 0)
	claw.cable.CFrame = cf * CFrame.new(0, 30.6, 0)
	claw.balloon.CFrame = cf * CFrame.new(0, 63, 0)
	claw.pl.CFrame = cf * CFrame.new(-g, -0.6, 0) * CFrame.Angles(0, 0, -open * 0.6) * CFrame.new(0, -1.5, 0)
	claw.pr.CFrame = cf * CFrame.new(g, -0.6, 0) * CFrame.Angles(0, 0, open * 0.6) * CFrame.new(0, -1.5, 0)
	claw.guide.CFrame = cf * CFrame.new(0, -20.6, 0)
end

function Game:HoldBlock(seat: number)
	local claw = self.claws[seat]
	if self.held and claw then
		self.held.CFrame = self.origin * claw.localCF * CFrame.new(0, -self.heldDrop, 0)
	end
end

function Game:SetLamp(active: number?)
	for s, l in pairs(self.lamps) do
		local on = (s == active)
		l.part.Material = on and Enum.Material.Neon or Enum.Material.SmoothPlastic
		l.part.Transparency = on and 0 or 0.3
		l.light.Enabled = on
	end
	for s, c in pairs(self.claws) do
		c.guide.Transparency = (s == active) and 0.65 or 1
	end
end

-- Utilities --------------------------------------------------------------------

function Game:Broadcast(msg: string, payload: any)
	if not self.destroyed then
		self.ctx.broadcast(msg, payload)
	end
end

function Game:Sfx(name: string)
	self:Broadcast("sfx", { name = name })
end

function Game:SendState()
	local scores, combos, placed = {}, {}, {}
	for s = 1, self.n do
		scores[s] = self.scores[s]
		combos[s] = self.combos[s]
		placed[s] = self.placed[s]
	end
	self:Broadcast("state", {
		scores = scores,
		combos = combos,
		placed = placed,
		drops = self.drops,
		maxDrops = Rules.MAX_BLOCKS,
		timeLeft = math.max(0, Rules.MATCH_TIME - (os.clock() - self.startTime)),
		tower = self.towerCount,
		towerTop = self.towerTop,
		bank = Rules.BANK_HEIGHT,
	})
end

-- Blocking frame-by-frame animation; returns early (without fn(1)) if destroyed.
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
	if self.destroyed then
		return
	end
	local anchor = newPart(self.folder, {
		Name = "FloatText",
		Size = Vector3.new(1, 1, 1),
		CFrame = self:W(localPos),
		Transparency = 1,
	})
	local bb = Instance.new("BillboardGui")
	bb.Size = big and UDim2.fromOffset(360, 110) or UDim2.fromOffset(230, 70)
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
	st.Color = DARK
	st.Parent = l
	TweenService:Create(anchor, TweenInfo.new(1.5, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { CFrame = anchor.CFrame + Vector3.new(0, 10, 0) }):Play()
	local fade = TweenInfo.new(0.6, Enum.EasingStyle.Quad, Enum.EasingDirection.In, 0, false, 1)
	TweenService:Create(l, fade, { TextTransparency = 1 }):Play()
	TweenService:Create(st, fade, { Transparency = 1 }):Play()
	Debris:AddItem(anchor, 2)
end

function Game:Sparkle(localPos: Vector3, color: Color3, count: number, color2: Color3?)
	if self.destroyed then
		return
	end
	local p = newPart(self.folder, {
		Name = "Sparkle",
		Size = Vector3.new(1, 1, 1),
		CFrame = self:W(localPos),
		Transparency = 1,
	})
	local e = Instance.new("ParticleEmitter")
	e.Rate = 0
	e.Lifetime = NumberRange.new(0.8, 1.6)
	e.Speed = NumberRange.new(14, 30)
	e.SpreadAngle = Vector2.new(180, 180)
	e.Size = NumberSequence.new(1.4, 0)
	e.LightEmission = 0.8
	e.Acceleration = Vector3.new(0, -30, 0)
	e.Rotation = NumberRange.new(0, 360)
	e.RotSpeed = NumberRange.new(-200, 200)
	e.Color = ColorSequence.new(color, color2 or WHITE)
	e.Parent = p
	e:Emit(count)
	Debris:AddItem(p, 2.5)
end

function Game:Poof(part: BasePart)
	if self.destroyed or not part.Parent then
		return
	end
	local lp = self:Local(part.Position)
	if lp.Y > KILL_Y + 2 then
		self:Sparkle(lp, part.Color, 12)
	end
end

function Game:Shockwave(y: number, color: Color3)
	if self.destroyed then
		return
	end
	local ring = vcyl(self.folder, "Shockwave", 0.3, 4, self:W(Vector3.new(0, y, 0)), color, Enum.Material.Neon)
	ring.Transparency = 0.2
	TweenService:Create(ring, TweenInfo.new(0.6, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = Vector3.new(0.3, 36, 36),
		Transparency = 1,
	}):Play()
	Debris:AddItem(ring, 0.7)
end

-- Block helpers ---------------------------------------------------------------

function Game:MakeBlock(seat: number, kind): Part
	local item = self.ctx.getCosmetic(seat, "dice")
	local accent = (item and item.color) or WHITE
	local p = Instance.new("Part")
	p.Name = "Block"
	p.Size = kind.size
	p.Color = self:SeatColor(seat):Lerp(accent, kind.tint)
	p.Material = kind.material
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.CustomPhysicalProperties = PhysicalProperties.new(kind.density, kind.friction, kind.elasticity, 1, 1)
	p.Anchored = true
	p.CanCollide = true
	p.CanTouch = false
	p.CastShadow = true
	p:SetAttribute("Seat", seat)
	p:SetAttribute("Kind", kind.id)
	local sb = Instance.new("SelectionBox")
	sb.Adornee = p
	sb.Color3 = accent
	sb.LineThickness = 0.07
	sb.SurfaceTransparency = 1
	sb.Parent = p
	p.Parent = self.folder
	return p
end

-- Half-height of a (possibly rotated) block, measured on the arena's up axis.
function Game:HalfHeight(part: BasePart): number
	local rel = self.origin:ToObjectSpace(part.CFrame)
	local sz = part.Size
	return 0.5 * (math.abs(rel.RightVector.Y) * sz.X + math.abs(rel.UpVector.Y) * sz.Y + math.abs(rel.LookVector.Y) * sz.Z)
end

function Game:IsStanding(part: BasePart): boolean
	if not part.Parent then
		return false
	end
	local lp = self:Local(part.Position)
	if lp.Y < PAD_TOP - 0.2 then
		return false
	end
	if Vector2.new(lp.X, lp.Z).Magnitude > TOWER_R then
		return false
	end
	if part.AssemblyLinearVelocity.Magnitude > 4 then
		return false
	end
	return true
end

function Game:RecalcTower()
	local count, top = 0, PAD_TOP
	for _, e in ipairs(self.blocks) do
		if e.state == "tower" and e.part.Parent then
			count += 1
			local lp = self:Local(e.part.Position)
			top = math.max(top, lp.Y + self:HalfHeight(e.part))
		end
	end
	self.towerCount = count
	self.towerTop = math.min(top, PAD_TOP + 60)
end

-- Silently retire tower blocks that slid off between turns (so the next dropper
-- is not blamed for them).
function Game:SweepFallen()
	local now = os.clock()
	for _, e in ipairs(self.blocks) do
		if e.state == "tower" and not self:IsStanding(e.part) then
			e.state = "debris"
			e.t = now
		end
	end
end

-- Destroy every block still sitting on/near the platform (after a topple/bank).
function Game:ClearPad(withPoof: boolean)
	local keep = {}
	for _, e in ipairs(self.blocks) do
		local p = e.part
		local removed = false
		if p.Parent then
			local lp = self:Local(p.Position)
			if lp.Y > PAD_TOP - 3 and Vector2.new(lp.X, lp.Z).Magnitude < TOWER_R + 3 then
				if withPoof then
					self:Sparkle(lp, p.Color, 16, GOLD)
				end
				p:Destroy()
				removed = true
			end
		else
			removed = true
		end
		if not removed then
			table.insert(keep, e)
		end
	end
	self.blocks = keep
end

function Game:CleanupLoop()
	while not self.destroyed do
		local now = os.clock()
		local keep = {}
		for _, e in ipairs(self.blocks) do
			local p = e.part
			local alive = p.Parent ~= nil
			if alive then
				local lp = self:Local(p.Position)
				local r = Vector2.new(lp.X, lp.Z).Magnitude
				if lp.Y < KILL_Y or r > MAX_R or (e.state == "debris" and now - e.t > DEBRIS_LIFE) then
					self:Poof(p)
					p:Destroy()
					alive = false
				end
			end
			if alive then
				table.insert(keep, e)
			end
		end
		self.blocks = keep
		task.wait(0.25)
	end
end

function Game:FreshPlatform()
	if self.destroyed then
		return
	end
	local pad = self.pad
	pad.Color = WHITE
	TweenService:Create(pad, TweenInfo.new(0.8, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Color = self.padColor }):Play()
	self:Shockwave(PAD_TOP + 0.2, CYAN)
	self:Sparkle(Vector3.new(0, PAD_TOP + 2, 0), CYAN, 40, PINK)
	self:FloatText(Vector3.new(0, PAD_TOP + 8, 0), "FRESH PLATFORM", CYAN, false)
end

-- Wind -------------------------------------------------------------------------

function Game:WindGust(seat: number)
	self.nextWind = os.clock() + self.rng:NextNumber(17, 23)
	local dir = (self.rng:NextInteger(0, 1) == 0) and -1 or 1
	self.windPush = dir * WIND_PUSH
	self.windPushUntil = os.clock() + WIND_TIME
	self:Broadcast("wind", { dir = dir, seat = seat })
	self:Sfx("swoosh")
	-- visual wind streaks blowing along this crane's rail
	local axis = Rules.SlideAxis(seat)
	local rot = Rules.SeatRot(seat)
	local fwd = Rules.SeatDir(seat)
	for _ = 1, 16 do
		local y = self.rng:NextNumber(PAD_TOP - 4, self.towerTop + CLAW_ABOVE + 10)
		local depth = self.rng:NextNumber(-14, 14)
		local start = axis * (-dir * self.rng:NextNumber(28, 40)) + fwd * depth + Vector3.new(0, y, 0)
		local len = self.rng:NextNumber(6, 12)
		local streak = newPart(self.folder, {
			Name = "WindStreak",
			Size = Vector3.new(len, 0.15, 0.15),
			CFrame = self.origin * CFrame.new(start) * rot,
			Color = WHITE,
			Material = Enum.Material.Neon,
		})
		streak.Transparency = 0.3
		local dur = self.rng:NextNumber(0.6, 1.0)
		TweenService:Create(streak, TweenInfo.new(dur, Enum.EasingStyle.Linear), {
			CFrame = self.origin * CFrame.new(start + axis * (dir * 70)) * rot,
			Transparency = 1,
		}):Play()
		Debris:AddItem(streak, dur + 0.1)
	end
end

-- Claw movement (one frame) ------------------------------------------------------

function Game:StepClaw(seat: number, dt: number)
	if self.manualTarget then
		local d = self.manualTarget - self.clawBase
		local step = SLIDE_SPEED * dt
		if math.abs(d) <= step then
			self.clawBase = self.manualTarget
		else
			self.clawBase += step * math.sign(d)
		end
		self.swayT += dt
	else
		self.sweepPhase += Rules.ClawSpeed(self.towerCount) * dt
		self.clawBase = RANGE * math.sin(self.sweepPhase)
	end
	if os.clock() < self.windPushUntil then
		self.windOff = math.clamp(self.windOff + self.windPush * dt, -WIND_MAX, WIND_MAX)
	else
		self.windOff *= math.exp(-0.8 * dt)
	end
	local sway = 0
	if self.manualTarget then
		sway = Rules.SwayAmp(self.towerCount) * math.sin(self.swayT * 2.3)
	end
	self.clawOffset = math.clamp(self.clawBase + self.windOff + sway, -(RANGE + WIND_MAX), RANGE + WIND_MAX)
	-- short history of real claw positions (lag compensation for "release")
	local now = os.clock()
	table.insert(self.clawHist, { t = now, x = self.clawOffset })
	while #self.clawHist > 0 and now - self.clawHist[1].t > HIST_TIME do
		table.remove(self.clawHist, 1)
	end
	self:PlaceClaw(seat, self:AimCF(seat, self.clawOffset), 0)
	self:HoldBlock(seat)
end

function Game:BotPickTarget(seat: number): number
	local axis = Rules.SlideAxis(seat)
	local best, bestY = nil, -math.huge
	for _, e in ipairs(self.blocks) do
		if e.state == "tower" and e.part.Parent then
			local lp = self:Local(e.part.Position)
			if lp.Y > bestY then
				bestY = lp.Y
				best = lp
			end
		end
	end
	local topProj = 0
	if best then
		topProj = Vector3.new(best.X, 0, best.Z):Dot(axis)
	end
	return Rules.BotTarget(self.rng, self.towerCount, topProj)
end

-- Turn flow --------------------------------------------------------------------------

function Game:PlayTurn(seat: number)
	local kindIdx = self.nextKind
	self.nextKind = Rules.PickKind(self.rng)
	local kind = Rules.Kinds[kindIdx]
	local nextKind = Rules.Kinds[self.nextKind]
	local claw = self.claws[seat]
	if not claw then
		return
	end

	-- reset per-turn claw state
	self.manualTarget = nil
	self.releaseRequested = false
	self.releaseX = nil
	self.clawHist = {}
	self.windOff = 0
	self.windPushUntil = 0
	self.swayT = 0
	self.clawBase = self.rng:NextNumber(-RANGE, RANGE) * 0.6
	self.sweepPhase = math.asin(math.clamp(self.clawBase / RANGE, -1, 1))
	self.clawOffset = self.clawBase

	claw.grip = kind.size.X / 2
	self.held = self:MakeBlock(seat, kind)
	self.heldDrop = 0.9 + kind.size.Y / 2
	self:SetLamp(seat)

	-- fly in from the parking spot
	self.phase = "fly"
	self:Broadcast("turn", {
		seat = seat,
		kind = kind.id,
		kindName = kind.name,
		kindDesc = kind.desc,
		nextKind = nextKind.id,
		nextName = nextKind.name,
	})
	local fromCF = claw.localCF
	local toCF = self:AimCF(seat, self.clawOffset)
	self:Animate(0.7, function(t)
		self:PlaceClaw(seat, fromCF:Lerp(toCF, smooth(t)), 0)
		self:HoldBlock(seat)
	end)
	if self.destroyed then
		return
	end

	-- aim
	self.phase = "aim"
	local deadline = os.clock() + Rules.TURN_TIME
	self:Broadcast("aim", { seat = seat, duration = Rules.TURN_TIME, range = RANGE })
	local botMode = not self:IsHuman(seat)
	local botReady = os.clock() + self.rng:NextNumber(0.8, 1.6)
	local botTarget: number? = nil
	local botGiveUp = math.huge
	local last = os.clock()
	while not self.destroyed do
		local now = os.clock()
		local dt = math.min(now - last, 0.1)
		last = now
		if self.releaseRequested then
			break
		end
		if not botMode and (not self:IsHuman(seat) or now >= deadline) then
			-- AFK timeout or the player left: bot logic takes over
			botMode = true
			botReady = (now >= deadline) and now or (now + self.rng:NextNumber(0.8, 1.6))
		end
		if botMode and now >= botReady then
			if not botTarget then
				botTarget = self:BotPickTarget(seat)
				botGiveUp = now + BOT_GIVE_UP
			end
			local bt = botTarget :: number
			-- bots lean against the wind
			self.manualTarget = Rules.Clamp(bt - self.windOff)
			if math.abs(self.clawOffset - bt) < 0.15 or now >= botGiveUp then
				break
			end
		end
		if now >= self.nextWind then
			self:WindGust(seat)
		end
		self:StepClaw(seat, dt)
		task.wait()
	end
	if self.destroyed then
		return
	end
	if self.releaseX then
		self.clawOffset = self.releaseX
		self:PlaceClaw(seat, self:AimCF(seat, self.clawOffset), 0)
		self:HoldBlock(seat)
	end

	-- release!
	self.phase = "drop"
	self:SweepFallen()
	local block = self.held :: Part
	self.held = nil
	local entry = { part = block, seat = seat, state = "tower", t = os.clock() }
	table.insert(self.blocks, entry)
	block.Anchored = false
	pcall(function()
		block:SetNetworkOwner(nil)
	end)
	block.AssemblyLinearVelocity = Vector3.new(0, -4, 0)
	self.drops += 1
	self:Broadcast("drop", { seat = seat, x = self.clawOffset })
	self:Sfx("swoosh")
	local btn = self.buttons[seat]
	if btn then
		TweenService:Create(btn.part, TweenInfo.new(0.1, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, 0, true), {
			CFrame = btn.cf * CFrame.new(-0.25, 0, 0),
		}):Play()
	end
	local openCF = claw.localCF
	task.spawn(function()
		self:Animate(0.25, function(t)
			self:PlaceClaw(seat, openCF, t)
		end)
	end)

	-- wait for it to land
	local t0 = os.clock()
	while not self.destroyed do
		task.wait(0.1)
		local el = os.clock() - t0
		if not block.Parent then
			break
		end
		local v = block.AssemblyLinearVelocity.Magnitude
		if (el > 0.6 and v < 1.5) or el > 3.5 then
			break
		end
	end
	if self.destroyed then
		return
	end
	if block.Parent and self:Local(block.Position).Y > PAD_TOP - 1 then
		self:Sfx(kind.density > 2 and "hit" or "pop")
	end

	-- settle
	self.phase = "settle"
	self:Broadcast("settle", { seat = seat, duration = Rules.SETTLE_TIME })
	task.wait(Rules.SETTLE_TIME)
	if self.destroyed then
		return
	end
	self:Evaluate(seat, entry)
	if self.destroyed then
		return
	end

	-- claw flies home
	local backFrom = claw.localCF
	local backTo = self:ParkCF(seat)
	self:Animate(0.5, function(t)
		self:PlaceClaw(seat, backFrom:Lerp(backTo, smooth(t)), 1 - t)
	end)
	self:SetLamp(nil)
end

function Game:Evaluate(seat: number, entry)
	local block: BasePart = entry.part
	local newOk = self:IsStanding(block)
	local prevFallen, standing = 0, 0
	local now = os.clock()
	for _, e in ipairs(self.blocks) do
		if e ~= entry and e.state == "tower" then
			if self:IsStanding(e.part) then
				standing += 1
			else
				prevFallen += 1
				e.state = "debris"
				e.t = now
			end
		end
	end
	local color = self:SeatColor(seat)
	local topLocal = Vector3.new(0, self.towerTop + 4, 0)

	local toppled = prevFallen >= 2 or (prevFallen >= 1 and prevFallen * 2 >= prevFallen + standing)
	if toppled then
		self.scores[seat] -= 1
		self.combos[seat] = 0
		for _, e in ipairs(self.blocks) do
			if e.state == "tower" or e == entry then
				e.state = "debris"
				e.t = now
				local p = e.part
				if p.Parent and not p.Anchored then
					local lp = self:Local(p.Position)
					local out = Vector3.new(lp.X, 0, lp.Z)
					out = (out.Magnitude > 0.1) and out.Unit or Vector3.new(1, 0, 0)
					local worldOut = self.origin:VectorToWorldSpace(out * self.rng:NextNumber(10, 18) + Vector3.new(0, self.rng:NextNumber(8, 16), 0))
					p.AssemblyLinearVelocity = worldOut
				end
			end
		end
		self:Broadcast("result", { seat = seat, kind = "topple", points = -1, combo = 0, score = self.scores[seat] })
		self:Sfx("hit")
		self:FloatText(topLocal, "TOPPLED! -1", RED, true)
		self:Sparkle(Vector3.new(0, PAD_TOP + 4, 0), RED, 50, GOLD)
		self:Shockwave(PAD_TOP + 0.5, RED)
		task.wait(1.6)
		if self.destroyed then
			return
		end
		self:ClearPad(true)
		self:RecalcTower()
		self:FreshPlatform()
		self:SendState()
		task.wait(0.6)
		return
	end

	if newOk then
		local lp = self:Local(block.Position)
		local dist = Vector2.new(lp.X, lp.Z).Magnitude
		local perfect = dist < Rules.PERFECT_DIST
		local pts = 1
		self.combos[seat] += 1
		local combo = self.combos[seat]
		local comboBonus = (combo % Rules.COMBO_EVERY == 0)
		if perfect then
			pts += 1
		end
		if comboBonus then
			pts += 1
		end
		self.scores[seat] += pts
		self.placed[seat] += 1
		self:RecalcTower()
		local landLocal = Vector3.new(lp.X, lp.Y + 3, lp.Z)
		if perfect then
			self:FloatText(landLocal + Vector3.new(0, 3, 0), "PERFECT! +" .. pts, GOLD, true)
			self:Sparkle(lp, GOLD, 40, color)
			self:Shockwave(lp.Y - self:HalfHeight(block), GOLD)
			self.bullseye.Transparency = 0
			TweenService:Create(self.bullseye, TweenInfo.new(0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, 3, true), { Transparency = 0.8 }):Play()
			self:Sfx("coin")
		else
			self:FloatText(landLocal, "+" .. pts, color, false)
			self:Sparkle(lp, color, 14)
		end
		if comboBonus then
			self:FloatText(landLocal + Vector3.new(0, 7, 0), "COMBO x" .. combo .. "!", Color3.fromRGB(255, 140, 40), false)
		end
		if prevFallen > 0 then
			self:FloatText(landLocal + Vector3.new(0, -3, 0), "Wobble! one fell", Color3.fromRGB(200, 200, 230), false)
		end
		self:Broadcast("result", {
			seat = seat,
			kind = perfect and "perfect" or "stand",
			points = pts,
			combo = combo,
			comboBonus = comboBonus,
			knocked = prevFallen,
			score = self.scores[seat],
		})

		-- a sky-high tower is banked for a bonus and the platform resets
		if self.towerCount >= Rules.BANK_HEIGHT then
			self.scores[seat] += Rules.BANK_BONUS
			self:Broadcast("result", { seat = seat, kind = "bank", points = Rules.BANK_BONUS, combo = combo, score = self.scores[seat] })
			self:FloatText(Vector3.new(0, self.towerTop + 6, 0), "SKY HIGH! +" .. Rules.BANK_BONUS, CYAN, true)
			self:Sfx("win")
			task.wait(1.2)
			if self.destroyed then
				return
			end
			self:ClearPad(true)
			self:RecalcTower()
			self:FreshPlatform()
		end
	else
		entry.state = "debris"
		entry.t = now
		self.combos[seat] = 0
		self:RecalcTower()
		self:FloatText(topLocal, "MISS!", Color3.fromRGB(200, 200, 230), true)
		self:Broadcast("result", { seat = seat, kind = "miss", points = 0, combo = 0, knocked = prevFallen, score = self.scores[seat] })
		self:Sfx("bad")
	end
	self:SendState()
	task.wait(0.4)
end

function Game:IsFinished(): boolean
	return (os.clock() - self.startTime) >= Rules.MATCH_TIME or self.drops >= Rules.MAX_BLOCKS
end

function Game:Run()
	self.turn = self.rng:NextInteger(1, self.n)
	while not self.destroyed and not self.over do
		if self:IsFinished() then
			break
		end
		self:PlayTurn(self.turn)
		if self.destroyed then
			return
		end
		self:SendState()
		self.turn = self.turn % self.n + 1
	end
	if not self.destroyed then
		self:EndMatch()
	end
end

function Game:Ranking()
	local order = {}
	for s = 1, #self.ctx.seats do
		table.insert(order, s)
	end
	table.sort(order, function(a, b)
		local sa, sb = self.scores[a] or -math.huge, self.scores[b] or -math.huge
		if sa ~= sb then
			return sa > sb
		end
		local pa, pb = self.placed[a] or 0, self.placed[b] or 0
		if pa ~= pb then
			return pa > pb
		end
		return a < b
	end)
	return order
end

function Game:EndMatch()
	if self.over then
		return
	end
	self.over = true
	self.phase = "over"
	self:SetLamp(nil)
	local ranking = self:Ranking()
	local winner = ranking[1]
	self:SendState()
	self:Broadcast("winner", { seat = winner, name = self:SeatName(winner), score = self.scores[winner] or 0 })
	self:Sfx("win")
	-- 3D confetti over the tower
	local palette = { RED, GOLD, GREEN, CYAN, PINK, self:SeatColor(winner) }
	for i = 1, #palette do
		local a = i / #palette * math.pi * 2
		self:Sparkle(Vector3.new(math.cos(a) * 6, self.towerTop + 10, math.sin(a) * 6), palette[i], 40, WHITE)
	end
	self:FloatText(Vector3.new(0, self.towerTop + 16, 0), self:SeatName(winner) .. " WINS!", self:SeatColor(winner), true)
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
	self.startTime = os.clock()
	self.nextWind = self.startTime + self.rng:NextNumber(14, 20)
	self:SendState()
	task.spawn(function()
		self:CleanupLoop()
	end)
	task.spawn(function()
		task.wait(1.5)
		if not self.destroyed then
			self:Run()
		end
	end)
end

function Game:OnAction(player, seatIndex, action, data)
	if self.destroyed or self.over then
		return
	end
	if type(seatIndex) ~= "number" or type(action) ~= "string" then
		return
	end
	local s = self.ctx.seats[seatIndex]
	if not s or s.player ~= player or s.isBot then
		return
	end
	if seatIndex ~= self.turn or self.phase ~= "aim" then
		return
	end
	local x: number? = nil
	if type(data) == "table" then
		local v = data.x
		if type(v) == "number" and v == v and math.abs(v) < 1000 then
			x = Rules.Clamp(v)
		end
	end
	if action == "slide" then
		local now = os.clock()
		if now - self.lastSlide < 0.03 then
			return
		end
		self.lastSlide = now
		if x then
			self.manualTarget = x
		end
	elseif action == "release" then
		-- lag compensation: accept the client's x only if the server claw really
		-- was there within the last HIST_TIME seconds
		if x then
			for _, h in ipairs(self.clawHist) do
				if math.abs(h.x - x) <= 0.35 then
					self.releaseX = x
					break
				end
			end
		end
		self.releaseRequested = true
	end
end

function Game:OnPlayerLeft(player, seatIndex)
	-- MatchService flipped the seat to a bot; the aim loop checks IsHuman live.
end

function Game:Destroy()
	self.destroyed = true
	for _, c in ipairs(self.conns) do
		c:Disconnect()
	end
	self.conns = {}
	self.held = nil
	self.blocks = {}
end

return Game
