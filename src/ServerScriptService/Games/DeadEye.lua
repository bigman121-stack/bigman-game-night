-- Deadeye Shootout (server). Free-for-all western duel, best of 3 rounds.
-- Round = FACEOFF (frozen on marks, "STEADY...", random delay, "DRAW!")
--       -> SHOOTOUT (move, cover, crouch, dodge, Deadeye) until one cowboy stands
--          or the 90 s timer ends (then most HP wins).
-- Server-authoritative: every shot is validated and raycast here. HP is our own
-- number per seat; characters never die (we ragdoll them with PlatformStand).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Debris = game:GetService("Debris")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local D = require(Shared:WaitForChild("Rules"):WaitForChild("DeadEyeData"))

local Game = {}
Game.__index = Game

-- Colours ------------------------------------------------------------------
local C = {
	sand = Color3.fromRGB(222, 184, 135),
	dirt = Color3.fromRGB(170, 120, 78),
	wood = Color3.fromRGB(122, 84, 52),
	darkWood = Color3.fromRGB(82, 55, 34),
	plank = Color3.fromRGB(150, 108, 70),
	crate = Color3.fromRGB(176, 128, 74),
	hay = Color3.fromRGB(226, 196, 92),
	cactus = Color3.fromRGB(70, 140, 70),
	mesa = Color3.fromRGB(184, 98, 60),
	mesaDark = Color3.fromRGB(150, 75, 48),
	window = Color3.fromRGB(40, 32, 28),
	gold = Color3.fromRGB(255, 205, 90),
	iron = Color3.fromRGB(60, 60, 64),
}

local SKIN = {
	Color3.fromRGB(255, 220, 185),
	Color3.fromRGB(234, 184, 146),
	Color3.fromRGB(198, 140, 100),
	Color3.fromRGB(141, 95, 66),
	Color3.fromRGB(96, 64, 44),
}

-- Helpers ------------------------------------------------------------------
local function validVec(v: any, maxMag: number): boolean
	if typeof(v) ~= "Vector3" then
		return false
	end
	if v.X ~= v.X or v.Y ~= v.Y or v.Z ~= v.Z then
		return false
	end
	local m = v.Magnitude
	return m == m and m < maxMag
end

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function newAgent(id: number)
	return {
		id = id,
		seat = nil,
		isBot = true,
		isOutlaw = false,
		player = nil,
		userId = 0,
		name = "?",
		color = Color3.new(1, 1, 1),
		hp = D.MAX_HP,
		maxHp = D.MAX_HP,
		alive = true,
		ammo = D.CYLINDER,
		maxAmmo = D.CYLINDER,
		reloadUntil = 0,
		lastShot = 0,
		crouchMode = false,
		peekUntil = 0,
		poseLow = false,
		armUp = false,
		meter = 0,
		deShots = 0,
		deUntil = 0,
		dodgeReadyAt = 0,
		invulnUntil = 0,
		stunUntil = 0,
		tooEarly = false,
		drew = false,
		markedUntil = 0,
		deathTime = 0,
		hurtBarked = false,
		dmgDealt = 0,
		roundDmg = 0,
		roundsWon = 0,
		kills = 0,
		botModel = nil,
		persona = nil,
		orig = nil,
		origModel = nil,
		spread = 4,
		burst = 1,
		interval = 0.25,
		dmgMult = 1,
		style = "cover",
		prefMax = 40,
		speed = 14,
		reactMin = 0.45,
		reactMax = 0.65,
		lastCF = nil,
		ai = {
			state = "move",
			dest = nil,
			destIdx = 0,
			busyUntil = 0,
			retargetAt = 0,
			target = nil,
			peeks = 0,
			maxPeeks = 2,
			moveUntil = 0,
		},
	}
end

-- Construction -------------------------------------------------------------
function Game.new(ctx)
	local self = setmetatable({}, Game)
	self.ctx = ctx
	self.rng = ctx.rng or Random.new()
	self.origin = ctx.origin
	self.destroyed = false
	self.finished = false
	self.conns = {}
	self.phase = "SETUP"
	self.roundId = 0
	self.round = 0
	self.agents = {} -- seat agents in seat order
	self.bySeat = {}
	self.byId = {}
	self.outlaws = {}
	self.nextOutlaw = 0
	self.covers = {}
	self.firstDraw = nil
	self.drawClock = 0
	self.gangBoss = nil

	self.map = Instance.new("Folder")
	self.map.Name = "Map"
	self.map.Parent = ctx.folder
	self.botFolder = Instance.new("Folder")
	self.botFolder.Name = "Bots"
	self.botFolder.Parent = ctx.folder

	self:_buildArena()
	self:_buildMarks(#ctx.seats)

	-- personas for bot seats (shuffled bosses)
	local personas = table.clone(D.BOSSES)
	for i = #personas, 2, -1 do
		local j = self.rng:NextInteger(1, i)
		personas[i], personas[j] = personas[j], personas[i]
	end
	local pi = 0
	for i, seat in ipairs(ctx.seats) do
		local idx = seat.index or i
		local a = newAgent(idx)
		a.seat = idx
		a.isBot = seat.isBot == true
		a.player = seat.player
		a.userId = seat.userId or 0
		a.name = seat.name or ("Cowboy " .. idx)
		a.color = seat.color or Color3.new(1, 1, 1)
		a.markIndex = i
		if a.isBot then
			pi += 1
			self:_applyPersona(a, personas[((pi - 1) % #personas) + 1])
			a.name = a.persona.name
		end
		table.insert(self.agents, a)
		self.bySeat[idx] = a
		self.byId[idx] = a
	end

	for _, a in ipairs(self.agents) do
		if a.isBot then
			self:_spawnBotModel(a, self.marks[a.markIndex])
		end
	end
	return self
end

function Game:_applyPersona(a, p)
	a.persona = p
	a.reactMin, a.reactMax = p.react[1], p.react[2]
	a.spread = p.spread
	a.burst = p.burst
	a.interval = (p.interval > 0) and p.interval or 0.25
end

function Game:_cf(x: number, y: number, z: number, ry: number?): CFrame
	return self.origin * CFrame.new(x, y, z) * CFrame.Angles(0, ry or 0, 0)
end

function Game:_w(x: number, y: number, z: number): Vector3
	return (self.origin * CFrame.new(x, y, z)).Position
end

function Game:_part(size: Vector3, cf: CFrame, color: Color3, material: Enum.Material?, extra: { [string]: any }?): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	if extra then
		for k, v in pairs(extra) do
			(p :: any)[k] = v
		end
	end
	p.Parent = self.map
	return p
end

local function signText(part: BasePart, text: string, textColor: Color3, bg: Color3?, face: Enum.NormalId?)
	local sg = Instance.new("SurfaceGui")
	sg.Face = face or Enum.NormalId.Front
	sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	sg.PixelsPerStud = 30
	sg.LightInfluence = 0.3
	sg.Parent = part
	local tl = Instance.new("TextLabel")
	tl.Size = UDim2.fromScale(1, 1)
	tl.BackgroundTransparency = bg and 0 or 1
	if bg then
		tl.BackgroundColor3 = bg
	end
	tl.Text = text
	tl.Font = Enum.Font.Antique
	tl.TextScaled = true
	tl.TextColor3 = textColor
	tl.TextStrokeTransparency = 0.4
	tl.Parent = sg
	return tl
end

-- Arena --------------------------------------------------------------------
function Game:_addCover(x: number, z: number, r: number)
	table.insert(self.covers, { pos = self:_w(x, 0, z), r = r })
end

function Game:_crates(x: number, z: number, ry: number)
	local cf = self:_cf(x, 0, z, ry)
	for i = -1, 1, 2 do
		local c = self:_part(Vector3.new(4, 4, 4), cf * CFrame.new(i * 2.05, 2, 0) * CFrame.Angles(0, math.rad(i * 3), 0), C.crate, Enum.Material.WoodPlanks)
		c.Name = "Crate"
	end
	-- a small crate on one end (decor + taller corner)
	self:_part(Vector3.new(2.6, 2.6, 2.6), cf * CFrame.new(3, 5.3, 0.4) * CFrame.Angles(0, math.rad(20), 0), C.crate, Enum.Material.WoodPlanks)
	self:_addCover(x, z, 4.5)
end

function Game:_barrels(x: number, z: number)
	local cf = self:_cf(x, 0, z)
	for i, off in ipairs({ Vector3.new(-1.6, 0, 0), Vector3.new(1.6, 0, 0.3), Vector3.new(0, 0, -2.4) }) do
		local b = self:_part(Vector3.new(4, 3.1, 3.1), cf * CFrame.new(off + Vector3.new(0, 2, 0)) * CFrame.Angles(0, 0, math.rad(90)), C.wood, Enum.Material.Wood, { Shape = Enum.PartType.Cylinder })
		b.Name = "Barrel" .. i
		for _, h in ipairs({ 0.9, 3.1 }) do
			self:_part(Vector3.new(0.25, 3.25, 3.25), cf * CFrame.new(off + Vector3.new(0, h, 0)) * CFrame.Angles(0, 0, math.rad(90)), C.iron, Enum.Material.Metal, { Shape = Enum.PartType.Cylinder, CanCollide = false, CanQuery = false })
		end
	end
	self:_addCover(x, z, 3.6)
end

function Game:_hay(x: number, z: number, ry: number)
	local cf = self:_cf(x, 0, z, ry)
	self:_part(Vector3.new(6, 3.9, 3.2), cf * CFrame.new(0, 1.95, 0), C.hay, Enum.Material.Grass)
	self:_part(Vector3.new(3, 2, 2.6), cf * CFrame.new(1.4, 4.9, 0.2) * CFrame.Angles(0, math.rad(8), 0), C.hay, Enum.Material.Grass)
	self:_addCover(x, z, 4)
end

function Game:_wagon(x: number, z: number, ry: number, covered: boolean?)
	local cf = self:_cf(x, 0, z, ry)
	self:_part(Vector3.new(11, 1.2, 4.6), cf * CFrame.new(0, 0.9, 0), C.darkWood, Enum.Material.Wood) -- skirt (blocks shots under bed)
	self:_part(Vector3.new(11, 0.6, 5), cf * CFrame.new(0, 1.8, 0), C.wood, Enum.Material.WoodPlanks)
	self:_part(Vector3.new(11, 1.8, 0.3), cf * CFrame.new(0, 3, 2.35), C.plank, Enum.Material.WoodPlanks)
	self:_part(Vector3.new(11, 1.8, 0.3), cf * CFrame.new(0, 3, -2.35), C.plank, Enum.Material.WoodPlanks)
	self:_part(Vector3.new(0.3, 1.8, 5), cf * CFrame.new(5.35, 3, 0), C.plank, Enum.Material.WoodPlanks)
	self:_part(Vector3.new(0.3, 1.8, 5), cf * CFrame.new(-5.35, 3, 0), C.plank, Enum.Material.WoodPlanks)
	for _, wx in ipairs({ -3.6, 3.6 }) do
		for _, wz in ipairs({ -2.8, 2.8 }) do
			self:_part(Vector3.new(0.4, 3.2, 3.2), cf * CFrame.new(wx, 1.6, wz) * CFrame.Angles(0, math.rad(90), 0), C.darkWood, Enum.Material.Wood, { Shape = Enum.PartType.Cylinder, CanCollide = false })
		end
	end
	self:_part(Vector3.new(5, 0.3, 0.3), cf * CFrame.new(8, 1.4, 0), C.darkWood, Enum.Material.Wood, { CanCollide = false })
	if covered then
		for i = -2, 2 do
			self:_part(Vector3.new(1.6, 0.3, 5.4), cf * CFrame.new(i * 2.2, 6.2, 0), Color3.fromRGB(235, 228, 205), Enum.Material.Fabric)
		end
		self:_part(Vector3.new(10, 2.6, 0.2), cf * CFrame.new(0, 4.9, 2.6), Color3.fromRGB(235, 228, 205), Enum.Material.Fabric)
		self:_part(Vector3.new(10, 2.6, 0.2), cf * CFrame.new(0, 4.9, -2.6), Color3.fromRGB(235, 228, 205), Enum.Material.Fabric)
	end
	self:_addCover(x, z, 6)
end

function Game:_cactus(x: number, z: number, h: number)
	local cf = self:_cf(x, 0, z, self.rng:NextNumber(0, math.pi * 2))
	self:_part(Vector3.new(h, 1.6, 1.6), cf * CFrame.new(0, h / 2, 0) * CFrame.Angles(0, 0, math.rad(90)), C.cactus, Enum.Material.Grass, { Shape = Enum.PartType.Cylinder })
	self:_part(Vector3.new(1.8, 1.8, 1.8), cf * CFrame.new(0, h, 0), C.cactus, Enum.Material.Grass, { Shape = Enum.PartType.Ball })
	local arm = h * 0.35
	self:_part(Vector3.new(1.6, 1.1, 1.1), cf * CFrame.new(1.2, h * 0.45, 0) * CFrame.Angles(0, 0, 0), C.cactus, Enum.Material.Grass, { Shape = Enum.PartType.Cylinder })
	self:_part(Vector3.new(arm, 1.1, 1.1), cf * CFrame.new(1.8, h * 0.45 + arm / 2, 0) * CFrame.Angles(0, 0, math.rad(90)), C.cactus, Enum.Material.Grass, { Shape = Enum.PartType.Cylinder })
	self:_part(Vector3.new(1.4, 1.0, 1.0), cf * CFrame.new(-1.1, h * 0.62, 0), C.cactus, Enum.Material.Grass, { Shape = Enum.PartType.Cylinder })
	self:_part(Vector3.new(arm * 0.8, 1.0, 1.0), cf * CFrame.new(-1.6, h * 0.62 + arm * 0.4, 0) * CFrame.Angles(0, 0, math.rad(90)), C.cactus, Enum.Material.Grass, { Shape = Enum.PartType.Cylinder })
end

function Game:_building(x: number, side: number, w: number, h: number, name: string, wall: Color3, trim: Color3)
	-- B frame: origin at the facade base, -Z faces the street.
	local B = self:_cf(x, 0, side * 34, side == 1 and 0 or math.pi)
	local d = 20
	self:_part(Vector3.new(w, h, d), B * CFrame.new(0, h / 2, d / 2), wall, Enum.Material.WoodPlanks)
	-- false front parapet
	self:_part(Vector3.new(w, 4, 0.8), B * CFrame.new(0, h + 2, 0.4), wall, Enum.Material.WoodPlanks)
	self:_part(Vector3.new(w + 0.6, 0.6, 1.2), B * CFrame.new(0, h + 4.2, 0.4), trim, Enum.Material.Wood)
	-- door + windows
	self:_part(Vector3.new(5, 7, 0.4), B * CFrame.new(0, 3.5, -0.15), C.window, Enum.Material.Wood)
	self:_part(Vector3.new(5.8, 0.5, 0.6), B * CFrame.new(0, 7.2, -0.2), trim, Enum.Material.Wood)
	for _, wx in ipairs({ -w / 4 - 1, w / 4 + 1 }) do
		self:_part(Vector3.new(4.5, 4, 0.3), B * CFrame.new(wx, 4.2, -0.12), Color3.fromRGB(255, 200, 120), Enum.Material.Neon, { Transparency = 0.35 })
		self:_part(Vector3.new(5.2, 0.4, 0.6), B * CFrame.new(wx, 6.3, -0.2), trim, Enum.Material.Wood)
		self:_part(Vector3.new(5.2, 0.4, 0.6), B * CFrame.new(wx, 2.1, -0.2), trim, Enum.Material.Wood)
		self:_part(Vector3.new(4, 3.4, 0.25), B * CFrame.new(wx, h - 7, -0.12), C.window, Enum.Material.Glass, { Transparency = 0.2 })
	end
	-- sign
	local sign = self:_part(Vector3.new(math.min(w * 0.75, 24), 3.4, 0.5), B * CFrame.new(0, h - 2.6, -0.5), trim, Enum.Material.Wood)
	signText(sign, name, C.gold)
	-- porch roof + posts
	self:_part(Vector3.new(w, 0.4, 6.4), B * CFrame.new(0, 9, -3.2) * CFrame.Angles(math.rad(-6), 0, 0), trim, Enum.Material.WoodPlanks)
	for _, px in ipairs({ -w / 2 + 0.6, w / 2 - 0.6 }) do
		self:_part(Vector3.new(0.6, 9, 0.6), B * CFrame.new(px, 4.5, -5.8), C.darkWood, Enum.Material.Wood)
	end
	-- lantern
	local lan = self:_part(Vector3.new(0.7, 1, 0.7), B * CFrame.new(w / 2 - 2.5, 7.4, -0.8), Color3.fromRGB(255, 180, 80), Enum.Material.Neon, { CanCollide = false, CanQuery = false })
	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(255, 170, 90)
	light.Range = 18
	light.Brightness = 1.4
	light.Parent = lan
	return B
end

function Game:_poster(B: CFrame, ox: number, title: string, reward: string)
	local p = self:_part(Vector3.new(2.6, 3.4, 0.1), B * CFrame.new(ox, 4.6, -0.3), Color3.fromRGB(232, 210, 160), Enum.Material.SmoothPlastic, { CanCollide = false })
	signText(p, "WANTED\n" .. title .. "\n" .. reward, Color3.fromRGB(70, 40, 20))
end

function Game:_buildArena()
	-- ground + street + boardwalks
	self:_part(Vector3.new(600, 2, 600), self:_cf(0, -1, 0), C.sand, Enum.Material.Sand)
	self:_part(Vector3.new(214, 0.2, 58), self:_cf(0, 0.1, 0), C.dirt, Enum.Material.Ground)
	for _, side in ipairs({ 1, -1 }) do
		self:_part(Vector3.new(200, 0.6, 6), self:_cf(0, 0.3, side * 31), C.plank, Enum.Material.WoodPlanks)
		-- invisible walls in front of the facades (players stay on the street)
		self:_part(Vector3.new(220, 40, 2), self:_cf(0, 20, side * 35.5), C.sand, nil, { Transparency = 1, CanQuery = false, Name = "Wall" })
	end
	for _, ex in ipairs({ -101, 101 }) do
		self:_part(Vector3.new(2, 40, 74), self:_cf(ex, 20, 0), C.sand, nil, { Transparency = 1, CanQuery = false, Name = "Wall" })
	end

	-- storefronts (north: +z, south: -z)
	local saloon = self:_building(-62, 1, 34, 20, "SALOON", Color3.fromRGB(150, 70, 50), C.darkWood)
	self:_building(-18, 1, 26, 24, "BANK", Color3.fromRGB(196, 170, 130), Color3.fromRGB(110, 90, 70))
	self:_building(22, 1, 28, 26, "HOTEL", Color3.fromRGB(120, 140, 150), C.darkWood)
	self:_building(62, 1, 24, 18, "UNDERTAKER", Color3.fromRGB(80, 70, 70), Color3.fromRGB(40, 35, 35))
	local jail = self:_building(-60, -1, 30, 18, "SHERIFF & JAIL", Color3.fromRGB(170, 150, 110), C.darkWood)
	self:_building(-20, -1, 26, 20, "GENERAL STORE", Color3.fromRGB(110, 140, 90), C.darkWood)
	local gun = self:_building(18, -1, 24, 18, "GUNSMITH", Color3.fromRGB(120, 80, 60), Color3.fromRGB(50, 40, 30))
	self:_building(58, -1, 32, 16, "STABLES", Color3.fromRGB(160, 100, 60), C.darkWood)

	-- wanted posters of the six bosses
	local B = D.BOSSES
	self:_poster(jail, -6, B[1].name, "$100")
	self:_poster(jail, 6, B[2].name, "$250")
	self:_poster(saloon, -7, B[3].name, "$400")
	self:_poster(saloon, 7, B[4].name, "$600")
	self:_poster(gun, -5.5, B[5].name, "$800")
	self:_poster(gun, 5.5, B[6].name, "$1000")

	-- jail bars window
	for i = -2, 2 do
		self:_part(Vector3.new(0.2, 4, 0.2), jail * CFrame.new(-9 + i * 0.8, 4.2, -0.4), C.iron, Enum.Material.Metal, { CanCollide = false, CanQuery = false })
	end

	-- cover (centre radius ~22 stays open for the faceoff)
	self:_crates(-28, 10, 0.2)
	self:_crates(28, -10, -0.2)
	self:_barrels(-26, -14)
	self:_barrels(26, 14)
	self:_hay(0, 24, 0)
	self:_hay(0, -24, 0)
	self:_wagon(-50, 0, math.rad(90), false)
	self:_wagon(50, 0, math.rad(90), false)
	self:_crates(-45, 18, 0)
	self:_crates(45, -18, 0)
	self:_hay(-48, -18, 0.3)
	self:_hay(48, 18, -0.3)
	self:_barrels(-70, 8)
	self:_barrels(70, -8)
	self:_crates(-72, -16, 0.5)
	self:_crates(72, 16, -0.5)
	self:_barrels(-18, -22)
	self:_crates(18, 22, 0.1)
	self:_wagon(-88, 4, 0.15, true)
	self:_wagon(88, -4, -0.15, true)

	-- hitching posts & troughs (decor, low)
	for _, hx in ipairs({ -40, -5, 35, 80 }) do
		for _, side in ipairs({ 1, -1 }) do
			local cf = self:_cf(hx, 0, side * 26.5)
			self:_part(Vector3.new(6, 0.3, 0.3), cf * CFrame.new(0, 2.6, 0), C.darkWood, Enum.Material.Wood, { CanQuery = false })
			self:_part(Vector3.new(0.4, 2.6, 0.4), cf * CFrame.new(-2.8, 1.3, 0), C.darkWood, Enum.Material.Wood, { CanQuery = false })
			self:_part(Vector3.new(0.4, 2.6, 0.4), cf * CFrame.new(2.8, 1.3, 0), C.darkWood, Enum.Material.Wood, { CanQuery = false })
		end
	end

	-- water tower beyond the east end
	local wt = self:_cf(120, 0, 30)
	for _, lx in ipairs({ -4, 4 }) do
		for _, lz in ipairs({ -4, 4 }) do
			self:_part(Vector3.new(0.8, 22, 0.8), wt * CFrame.new(lx, 11, lz), C.darkWood, Enum.Material.Wood)
		end
	end
	self:_part(Vector3.new(10, 11, 11), wt * CFrame.new(0, 27, 0) * CFrame.Angles(0, 0, math.rad(90)), C.wood, Enum.Material.WoodPlanks, { Shape = Enum.PartType.Cylinder })
	self:_part(Vector3.new(2, 12, 12), wt * CFrame.new(0, 33, 0) * CFrame.Angles(0, 0, math.rad(90)), C.darkWood, Enum.Material.Wood, { Shape = Enum.PartType.Cylinder })

	-- cacti
	local cactusSpots = {
		{ -115, -20 }, { -125, 25 }, { 110, -30 }, { 130, 10 }, { -80, 75 }, { -20, 80 }, { 40, 72 },
		{ 95, 85 }, { -60, -78 }, { 0, -85 }, { 55, -75 }, { -140, -60 }, { 150, 60 }, { 140, -70 },
	}
	for _, s in ipairs(cactusSpots) do
		self:_cactus(s[1], s[2], self.rng:NextNumber(7, 12))
	end

	-- desert mesas on the horizon
	local mesas = {
		{ 0, 270, 90, 50, 40 }, { -150, 250, 70, 64, 36 }, { 160, 240, 80, 40, 42 },
		{ -260, 80, 40, 56, 70 }, { 260, -60, 46, 48, 80 }, { -120, -260, 90, 38, 40 },
		{ 120, -265, 70, 60, 36 }, { 255, 150, 40, 34, 60 },
	}
	for _, m in ipairs(mesas) do
		local mx, mz, mw, mh, md = m[1], m[2], m[3], m[4], m[5]
		self:_part(Vector3.new(mw, mh, md), self:_cf(mx, mh / 2, mz), C.mesa, Enum.Material.Sandstone)
		self:_part(Vector3.new(mw * 1.15, mh * 0.35, md * 1.15), self:_cf(mx, mh * 0.175, mz), C.mesaDark, Enum.Material.Sandstone)
		self:_part(Vector3.new(mw * 0.9, 2, md * 0.9), self:_cf(mx, mh + 1, mz), Color3.fromRGB(205, 120, 70), Enum.Material.Sandstone)
	end

	-- setting sun (parts only: no global Lighting change)
	local sun = self:_part(Vector3.new(70, 70, 70), self:_cf(-60, 120, 295), Color3.fromRGB(255, 160, 70), Enum.Material.Neon, { Shape = Enum.PartType.Ball, CanCollide = false, CanQuery = false })
	sun.Name = "Sun"
	self:_part(Vector3.new(100, 100, 2), self:_cf(-60, 120, 298), Color3.fromRGB(255, 120, 60), Enum.Material.Neon, { Transparency = 0.75, CanCollide = false, CanQuery = false, Shape = Enum.PartType.Block })

	-- tumbleweeds
	self.tumbleweeds = {}
	for _ = 1, 3 do
		local t = self:_part(Vector3.new(2.6, 2.6, 2.6), self:_cf(-120, 1.3, 0), Color3.fromRGB(160, 120, 70), Enum.Material.Grass, {
			Shape = Enum.PartType.Ball,
			CanCollide = false,
			CanQuery = false,
			CanTouch = false,
			Transparency = 0.2,
		})
		table.insert(self.tumbleweeds, t)
	end
end

function Game:_buildMarks(n: number)
	self.marks = {}
	local centre = self:_w(0, 0, 0)
	for i = 1, n do
		local ang = (i - 1) * 2 * math.pi / n
		local pos = self:_w(16 * math.cos(ang), 0, 16 * math.sin(ang))
		self.marks[i] = CFrame.lookAt(pos + Vector3.new(0, 3, 0), centre + Vector3.new(0, 3, 0))
		local seat = self.ctx.seats[i]
		local col = (seat and seat.color) or Color3.new(1, 1, 1)
		self:_part(Vector3.new(0.2, 5, 5), CFrame.new(pos + Vector3.new(0, 0.25, 0)) * CFrame.Angles(0, 0, math.rad(90)), col, Enum.Material.Neon, {
			Shape = Enum.PartType.Cylinder,
			CanCollide = false,
			CanQuery = false,
			Transparency = 0.3,
			Name = "Mark" .. i,
		})
	end
end

function Game:_tumbleLoop()
	task.spawn(function()
		while not self.destroyed do
			for _, t in ipairs(self.tumbleweeds) do
				if self.destroyed or not t.Parent then
					return
				end
				if self.rng:NextNumber() < 0.5 then
					local dirSign = self.rng:NextNumber() < 0.5 and 1 or -1
					local z = self.rng:NextNumber(-24, 24)
					t.CFrame = self:_cf(-115 * dirSign, 1.3, z)
					local dur = self.rng:NextNumber(9, 14)
					TweenService:Create(t, TweenInfo.new(dur, Enum.EasingStyle.Linear), {
						CFrame = self:_cf(115 * dirSign, 1.3, z + self.rng:NextNumber(-10, 10)) * CFrame.Angles(0, 0, math.rad(170 * dirSign)),
					}):Play()
				end
			end
			task.wait(self.rng:NextNumber(5, 9))
		end
	end)
end

-- Rigs & gear --------------------------------------------------------------
local function weldTo(part: BasePart, to: BasePart)
	local w = Instance.new("WeldConstraint")
	w.Part0 = to
	w.Part1 = part
	w.Parent = part
end

local function gearPart(gear: Instance, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material, shape: Enum.PartType?): Part
	local p = Instance.new("Part")
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material
	p.Anchored = false
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Massless = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	if shape then
		p.Shape = shape
	end
	p.Parent = gear
	return p
end

function Game:_gunColor(a)
	if a.seat then
		local ok, item = pcall(self.ctx.getCosmetic, a.seat, "gunSkin")
		if ok and type(item) == "table" and typeof(item.color) == "Color3" then
			return item.color
		end
	end
	return Color3.fromRGB(90, 90, 95)
end

function Game:_equip(a, model: Model)
	local old = model:FindFirstChild("DeadEyeGear")
	if old then
		old:Destroy()
	end
	local gear = Instance.new("Model")
	gear.Name = "DeadEyeGear"
	gear.Parent = model

	local hand = model:FindFirstChild("RightHand") or model:FindFirstChild("Right Arm")
	if hand and hand:IsA("BasePart") then
		local gc = a.isOutlaw and Color3.fromRGB(70, 70, 75) or self:_gunColor(a)
		local grip = Color3.fromRGB(95, 60, 35)
		local hcf = hand.CFrame
		local parts = {
			gearPart(gear, Vector3.new(0.26, 0.7, 0.4), hcf * CFrame.new(0, -0.25, 0.12) * CFrame.Angles(math.rad(-15), 0, 0), grip, Enum.Material.Wood),
			gearPart(gear, Vector3.new(0.42, 0.5, 0.42), hcf * CFrame.new(0, -0.6, -0.22), gc, Enum.Material.Metal),
			gearPart(gear, Vector3.new(0.22, 1.3, 0.22), hcf * CFrame.new(0, -1.3, -0.26), gc, Enum.Material.Metal),
			gearPart(gear, Vector3.new(0.12, 0.3, 0.3), hcf * CFrame.new(0, -0.55, 0.05), gc, Enum.Material.Metal),
		}
		local muzzle = gearPart(gear, Vector3.new(0.2, 0.2, 0.2), hcf * CFrame.new(0, -2, -0.26), gc, Enum.Material.Metal)
		muzzle.Name = "Muzzle"
		muzzle.Transparency = 1
		table.insert(parts, muzzle)
		for _, p in ipairs(parts) do
			weldTo(p, hand)
		end
	end

	local head = model:FindFirstChild("Head")
	if head and head:IsA("BasePart") then
		local hatCol = Color3.fromRGB(110, 75, 40)
		if a.persona and a.persona.hat then
			hatCol = Color3.fromRGB(a.persona.hat[1], a.persona.hat[2], a.persona.hat[3])
		elseif a.isOutlaw then
			hatCol = Color3.fromRGB(35, 30, 30)
		end
		local top = head.CFrame * CFrame.new(0, head.Size.Y / 2, 0)
		local rot = CFrame.Angles(0, 0, math.rad(90))
		local brim = gearPart(gear, Vector3.new(0.18, 2.9, 2.9), top * CFrame.new(0, 0.02, 0) * rot, hatCol, Enum.Material.Fabric, Enum.PartType.Cylinder)
		local crown = gearPart(gear, Vector3.new(1.0, 1.35, 1.35), top * CFrame.new(0, 0.5, 0) * rot, hatCol, Enum.Material.Fabric, Enum.PartType.Cylinder)
		local band = gearPart(gear, Vector3.new(0.22, 1.4, 1.4), top * CFrame.new(0, 0.18, 0) * rot, a.color, Enum.Material.SmoothPlastic, Enum.PartType.Cylinder)
		brim.Name = "HatBrim"
		weldTo(brim, head)
		weldTo(crown, head)
		weldTo(band, head)
		if a.isOutlaw then
			local bandana = gearPart(gear, Vector3.new(head.Size.X * 1.02, head.Size.Y * 0.4, head.Size.Z * 1.02), head.CFrame * CFrame.new(0, -head.Size.Y * 0.25, 0), Color3.fromRGB(170, 30, 30), Enum.Material.Fabric)
			weldTo(bandana, head)
		end
	end
	-- fresh pose capture for this model
	a.orig = nil
	a.origModel = nil
	a.poseLow = false
	a.armUp = false
end

function Game:_fallbackRig(a, shirt: Color3, pants: Color3, skin: Color3): Model
	local m = Instance.new("Model")
	local function bp(name, size, offset, color)
		local p = Instance.new("Part")
		p.Name = name
		p.Size = size
		p.Color = color
		p.CanCollide = false
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		p.CFrame = CFrame.new(offset)
		p.Parent = m
		return p
	end
	local hrp = bp("HumanoidRootPart", Vector3.new(2, 2, 1), Vector3.new(0, 3, 0), shirt)
	hrp.Transparency = 1
	hrp.CanCollide = true
	local torso = bp("UpperTorso", Vector3.new(2, 2, 1), Vector3.new(0, 3.2, 0), shirt)
	local head = bp("Head", Vector3.new(1.2, 1.2, 1.2), Vector3.new(0, 4.8, 0), skin)
	local hand = bp("RightHand", Vector3.new(0.6, 1.8, 0.6), Vector3.new(1.4, 3, 0), shirt)
	local legL = bp("LeftLowerLeg", Vector3.new(0.9, 2, 0.9), Vector3.new(-0.5, 1, 0), pants)
	local legR = bp("RightLowerLeg", Vector3.new(0.9, 2, 0.9), Vector3.new(0.5, 1, 0), pants)
	for _, p in ipairs({ torso, head, hand, legL, legR }) do
		weldTo(p, hrp)
		p.Massless = true
	end
	local hum = Instance.new("Humanoid")
	hum.RigType = Enum.HumanoidRigType.R15
	hum.HipHeight = 2
	hum.Parent = m
	m.PrimaryPart = hrp
	return m
end

function Game:_spawnBotModel(a, cf: CFrame)
	local skin = SKIN[self.rng:NextInteger(1, #SKIN)]
	local shirt = a.isOutlaw and Color3.fromRGB(90, 60, 45) or a.color
	local pants = a.isOutlaw and Color3.fromRGB(50, 45, 40) or Color3.fromRGB(70, 50, 35)
	local model: Model? = nil
	local ok, res = pcall(function()
		local desc = Instance.new("HumanoidDescription")
		desc.HeadColor = skin
		desc.TorsoColor = shirt
		desc.LeftArmColor = shirt
		desc.RightArmColor = shirt
		desc.LeftLegColor = pants
		desc.RightLegColor = pants
		return Players:CreateHumanoidModelFromDescription(desc, Enum.HumanoidRigType.R15)
	end)
	if ok and typeof(res) == "Instance" and res:IsA("Model") then
		model = res
	else
		model = self:_fallbackRig(a, shirt, pants, skin)
	end
	if self.destroyed then
		(model :: Model):Destroy()
		return nil
	end
	local m = model :: Model
	m.Name = "Agent_" .. a.id
	local hum = m:FindFirstChildOfClass("Humanoid")
	if hum then
		hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
		hum.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
		hum.BreakJointsOnDeath = false
		hum.WalkSpeed = a.speed
		pcall(function()
			hum:SetStateEnabled(Enum.HumanoidStateType.Dead, false)
		end)
	end
	m:PivotTo(cf)
	m.Parent = self.botFolder
	a.botModel = m
	self:_equip(a, m)
	local hrp = m:FindFirstChild("HumanoidRootPart")
	if hrp and hrp:IsA("BasePart") then
		pcall(function()
			hrp:SetNetworkOwner(nil)
		end)
	end
	-- simple walk/idle animation (Roblox default R15 ids; fail silently)
	if hum then
		local animator = hum:FindFirstChildOfClass("Animator")
		if not animator then
			animator = Instance.new("Animator")
			animator.Parent = hum
		end
		local function load(id: string)
			local anim = Instance.new("Animation")
			anim.AnimationId = id
			local okL, track = pcall(function()
				return (animator :: Animator):LoadAnimation(anim)
			end)
			return okL and track or nil
		end
		local idle = load("rbxassetid://507766388")
		local walk = load("rbxassetid://507777826")
		if idle then
			idle.Looped = true
			idle:Play()
		end
		if walk then
			walk.Looped = true
			local conn = hum.Running:Connect(function(speed)
				if speed > 0.5 then
					if not walk.IsPlaying then
						walk:Play(0.15)
					end
					walk:AdjustSpeed(math.clamp(speed / 14, 0.5, 1.6))
				elseif walk.IsPlaying then
					walk:Stop(0.2)
				end
			end)
			table.insert(self.conns, conn)
		end
	end
	return m
end

-- Model accessors ----------------------------------------------------------
function Game:_model(a): Model?
	if a.botModel then
		if a.botModel.Parent then
			return a.botModel
		end
		return nil
	end
	if a.player then
		local ch = a.player.Character
		if ch and ch.Parent then
			return ch
		end
	end
	return nil
end

function Game:_hum(a): Humanoid?
	local m = self:_model(a)
	return m and m:FindFirstChildOfClass("Humanoid") or nil
end

function Game:_hrp(a): BasePart?
	local m = self:_model(a)
	local p = m and m:FindFirstChild("HumanoidRootPart")
	if p and p:IsA("BasePart") then
		return p
	end
	return nil
end

function Game:_head(a): BasePart?
	local m = self:_model(a)
	local p = m and m:FindFirstChild("Head")
	if p and p:IsA("BasePart") then
		return p
	end
	return nil
end

function Game:_eye(a, standing: boolean?): Vector3?
	local h = self:_head(a)
	if not h then
		return nil
	end
	local pos = h.Position
	if standing and a.poseLow then
		pos += Vector3.new(0, D.CROUCH_DROP, 0)
	end
	return pos
end

function Game:_muzzle(a): Vector3?
	local m = self:_model(a)
	local gear = m and m:FindFirstChild("DeadEyeGear")
	local mz = gear and gear:FindFirstChild("Muzzle")
	if mz and mz:IsA("BasePart") then
		return mz.Position
	end
	return self:_eye(a)
end

function Game:_allAgents()
	local list = table.clone(self.agents)
	for _, o in ipairs(self.outlaws) do
		table.insert(list, o)
	end
	return list
end

function Game:_agentFromPart(part: Instance)
	for _, a in ipairs(self:_allAgents()) do
		local m = self:_model(a)
		if m and part:IsDescendantOf(m) then
			return a
		end
	end
	return nil
end

-- Poses (crouch = lower HipHeight + bend legs; arm raised while drawn) ---------
local JOINTS = {
	{ "RightUpperArm", "RightShoulder" },
	{ "LeftUpperLeg", "LeftHip" },
	{ "RightUpperLeg", "RightHip" },
	{ "LeftLowerLeg", "LeftKnee" },
	{ "RightLowerLeg", "RightKnee" },
}

function Game:_capture(a, model: Model, hum: Humanoid)
	local joints = {}
	for _, jn in ipairs(JOINTS) do
		local p = model:FindFirstChild(jn[1])
		local j = p and p:FindFirstChild(jn[2])
		if j and j:IsA("Motor6D") then
			joints[jn[2]] = { j = j, c0 = j.C0 }
		end
	end
	a.orig = { hip = hum.HipHeight, joints = joints }
	a.origModel = model
	a.poseLow = false
	a.armUp = false
end

function Game:_applyPose(a)
	local model = self:_model(a)
	if not model then
		return
	end
	local hum = model:FindFirstChildOfClass("Humanoid")
	if not hum then
		return
	end
	if not a.orig or a.origModel ~= model then
		self:_capture(a, model, hum)
	end
	local orig = a.orig
	local now = os.clock()
	local low = a.alive and a.crouchMode and now >= a.peekUntil
	local armUp = a.alive and (self.phase == "DRAW" or self.phase == "SHOOTOUT")
	if low ~= a.poseLow then
		a.poseLow = low
		hum.HipHeight = low and math.max(0.3, orig.hip - D.CROUCH_DROP) or orig.hip
		local bends = {
			LeftHip = CFrame.Angles(math.rad(75), 0, 0),
			RightHip = CFrame.Angles(math.rad(75), 0, 0),
			LeftKnee = CFrame.Angles(math.rad(-105), 0, 0),
			RightKnee = CFrame.Angles(math.rad(-105), 0, 0),
		}
		for name, rot in pairs(bends) do
			local j = orig.joints[name]
			if j and j.j.Parent then
				j.j.C0 = low and (j.c0 * rot) or j.c0
			end
		end
	end
	if armUp ~= a.armUp then
		a.armUp = armUp
		local j = orig.joints.RightShoulder
		if j and j.j.Parent then
			j.j.C0 = armUp and (j.c0 * CFrame.Angles(math.rad(90), 0, 0)) or j.c0
		end
	end
	-- movement speed
	if a.botModel then
		hum.WalkSpeed = low and 7 or a.speed
	elseif a.player and a.seat and self.phase == "SHOOTOUT" and a.alive and now >= a.stunUntil then
		hum.WalkSpeed = low and D.CROUCH_WALK or D.WALK
	end
end

function Game:_restorePose(a)
	local model = a.origModel
	if not a.orig or not model or not model.Parent then
		return
	end
	local hum = model:FindFirstChildOfClass("Humanoid")
	if hum then
		hum.HipHeight = a.orig.hip
		hum.PlatformStand = false
	end
	for _, j in pairs(a.orig.joints) do
		if j.j.Parent then
			j.j.C0 = j.c0
		end
	end
	a.poseLow = false
	a.armUp = false
end

function Game:_peek(a)
	a.peekUntil = os.clock() + D.PEEK_TIME
	self:_applyPose(a)
	local rid = self.roundId
	task.delay(D.PEEK_TIME + 0.05, function()
		if not self.destroyed and self.roundId == rid then
			self:_applyPose(a)
		end
	end)
end

function Game:_face(a, pos: Vector3)
	local hrp = self:_hrp(a)
	local hum = self:_hum(a)
	if not hrp or not a.botModel then
		return
	end
	if hum then
		hum.AutoRotate = false
	end
	local p = hrp.Position
	local target = Vector3.new(pos.X, p.Y, pos.Z)
	if (target - p).Magnitude > 0.1 then
		hrp.CFrame = CFrame.lookAt(p, target)
	end
end

-- Messaging ---------------------------------------------------------------
function Game:_bark(a, text: string?)
	if text and text ~= "" then
		self.ctx.broadcast("bark", { id = a.id, text = text })
	end
end

function Game:_syncMeter(a)
	if a.seat and not a.isBot then
		self.ctx.send(a.seat, "meter", { v = a.meter, on = a.deShots > 0, s = a.deShots })
	end
end

function Game:_syncAmmo(a)
	if a.seat and not a.isBot then
		self.ctx.send(a.seat, "ammo", { n = a.ammo, rl = os.clock() < a.reloadUntil })
	end
end

function Game:_winsArray()
	local w = {}
	for i, a in ipairs(self.agents) do
		w[i] = a.roundsWon
	end
	return w
end

function Game:_agentInfo(a)
	return {
		id = a.id,
		name = a.name,
		color = a.color,
		isBot = a.isBot,
		outlaw = a.isOutlaw,
		userId = a.userId or 0,
		maxHp = a.maxHp,
		hp = a.hp,
	}
end

-- Shooting ----------------------------------------------------------------
function Game:_rayParams(exclude)
	local list: { Instance } = { self.map }
	for _, b in ipairs(self:_allAgents()) do
		if b ~= exclude and b.alive then
			local m = self:_model(b)
			if m then
				table.insert(list, m)
			end
		end
	end
	local rp = RaycastParams.new()
	rp.FilterType = Enum.RaycastFilterType.Include
	rp.FilterDescendantsInstances = list
	rp.IgnoreWater = true
	return rp
end

function Game:_los(a, t, standing: boolean?): boolean
	local o = self:_eye(a, standing)
	local th = self:_head(t)
	if not o or not th then
		return false
	end
	local dir = th.Position - o
	if dir.Magnitude < 0.5 then
		return true
	end
	local res = workspace:Raycast(o, dir.Unit * (dir.Magnitude + 2), self:_rayParams(a))
	if not res then
		return false
	end
	local m = self:_model(t)
	return m ~= nil and res.Instance:IsDescendantOf(m)
end

function Game:_isEnemy(a, b): boolean
	if a == b or not b.alive then
		return false
	end
	if a.isOutlaw and b.isOutlaw then
		return false
	end
	return true
end

function Game:_deadeyeTarget(a, origin: Vector3, dir: Vector3)
	local best, bestAng = nil, math.rad(D.DEADEYE_CONE)
	for _, b in ipairs(self:_allAgents()) do
		if self:_isEnemy(a, b) then
			local h = self:_head(b)
			if h then
				local to = h.Position - origin
				if to.Magnitude > 0.5 and to.Magnitude < D.RANGE then
					local ang = math.acos(math.clamp(to.Unit:Dot(dir), -1, 1))
					if ang < bestAng then
						local res = workspace:Raycast(origin, to.Unit * (to.Magnitude + 1), self:_rayParams(a))
						local m = self:_model(b)
						if res and m and res.Instance:IsDescendantOf(m) then
							best, bestAng = h, ang
						end
					end
				end
			end
		end
	end
	return best
end

function Game:_spread(dir: Vector3, deg: number): Vector3
	local r = math.rad(deg)
	local cf = CFrame.lookAt(Vector3.zero, dir)
	local a1 = (self.rng:NextNumber() - 0.5) * 2 * r
	local a2 = (self.rng:NextNumber() - 0.5) * 2 * r
	return (cf * CFrame.Angles(a1, a2, 0)).LookVector
end

-- opts: { dmgMult = number?, drawBonus = boolean? }
function Game:_fire(a, origin: Vector3, dir: Vector3, opts)
	opts = opts or {}
	local now = os.clock()
	a.ammo -= 1
	a.lastShot = now

	local isDE = false
	if a.deShots > 0 and now < a.deUntil then
		local h = self:_deadeyeTarget(a, origin, dir)
		if h then
			dir = (h.Position - origin).Unit
		end
		isDE = true
		a.deShots -= 1
	end

	local res = workspace:Raycast(origin, dir * D.RANGE, self:_rayParams(a))
	local endPos = res and res.Position or (origin + dir * D.RANGE)
	local victim, head = nil, false
	if res then
		victim = self:_agentFromPart(res.Instance)
		if victim then
			local h = self:_head(victim)
			-- a real headshot means the Head part itself was hit (hats/gear are
			-- CanQuery=false, so they don't intercept; hair/accessories count
			-- as body hits)
			head = (h ~= nil) and (res.Instance == h)
		end
	end

	local payload = {
		f = a.id,
		o = self:_muzzle(a) or origin,
		p = endPos,
		h = 0,
		hd = false,
		dm = 0,
		hp = 0,
		de = isDE,
		dg = false,
		mk = false,
		k = false,
	}
	local killed = false
	-- fellow outlaws are not enemies (see _isEnemy): shots into them are blocked
	if victim and victim.alive and victim ~= a and not (a.isOutlaw and victim.isOutlaw) then
		payload.h = victim.id
		if now < victim.invulnUntil then
			payload.dg = true
			payload.hp = victim.hp
		else
			local dmg = D.BODY_DMG * (opts.dmgMult or 1)
			if head then
				dmg *= D.HEAD_MULT
			end
			if isDE then
				dmg *= D.DEADEYE_MULT
			end
			if opts.drawBonus then
				dmg *= D.DRAW_BONUS
				victim.markedUntil = now + D.MARK_TIME
				payload.mk = true
			elseif now < victim.markedUntil then
				dmg *= D.MARK_MULT
			end
			dmg = math.max(1, math.floor(dmg + 0.5))
			dmg = math.min(dmg, victim.hp)
			victim.hp -= dmg
			a.dmgDealt += dmg
			a.roundDmg += dmg
			payload.hd = head
			payload.dm = dmg
			payload.hp = victim.hp
			if victim.hp <= 0 then
				killed = true
				payload.k = true
			end
			if not a.isOutlaw then
				a.meter = math.min(100, a.meter + (head and D.METER_HEAD or D.METER_HIT) + (killed and D.METER_KILL or 0))
			end
		end
	end
	if isDE and a.deShots <= 0 then
		a.deShots = 0
		a.deUntil = 0
	end
	self.ctx.broadcast("shot", payload)
	self:_syncMeter(a)

	if victim and payload.dm > 0 then
		if killed then
			self:_down(victim, a, head)
		else
			if victim.persona and not victim.hurtBarked and victim.hp < victim.maxHp * 0.5 then
				victim.hurtBarked = true
				self:_bark(victim, victim.persona.hurt)
			end
			-- bots sometimes dodge-roll after taking a hit
			if victim.botModel and self.phase == "SHOOTOUT" and self.rng:NextNumber() < 0.3 then
				task.delay(0.12, function()
					if not self.destroyed and victim.alive then
						local hrp = self:_hrp(victim)
						if hrp then
							local side = hrp.CFrame.RightVector * (self.rng:NextNumber() < 0.5 and 1 or -1)
							self:_dodge(victim, side)
						end
					end
				end)
			end
		end
	end
end

function Game:_startReload(a)
	local now = os.clock()
	if not a.alive or now < a.reloadUntil or a.ammo >= a.maxAmmo then
		return
	end
	a.reloadUntil = now + D.RELOAD_TIME
	self:_syncAmmo(a)
	local rid = self.roundId
	task.delay(D.RELOAD_TIME, function()
		if self.destroyed or self.roundId ~= rid or not a.alive then
			return
		end
		a.ammo = a.maxAmmo
		a.reloadUntil = 0
		self:_syncAmmo(a)
	end)
end

function Game:_dodge(a, dir: Vector3): boolean
	local now = os.clock()
	if not a.alive or self.phase ~= "SHOOTOUT" or now < a.dodgeReadyAt or now < a.stunUntil then
		return false
	end
	-- a directionless dodge (e.g. {} from a modified sender) must not grant
	-- cooldown + i-frames for doing nothing
	if flat(dir).Magnitude < 0.5 then
		return false
	end
	a.dodgeReadyAt = now + D.DODGE_COOLDOWN
	a.invulnUntil = now + D.DODGE_IFRAMES
	if a.crouchMode then
		a.crouchMode = false
		self:_applyPose(a)
		if a.seat and not a.isBot then
			self.ctx.send(a.seat, "crouch", { on = false })
		end
	end
	self.ctx.broadcast("dodge", { id = a.id })
	if a.botModel then
		local hrp = self:_hrp(a)
		local d = flat(dir)
		if hrp and d.Magnitude > 0.1 then
			local att = Instance.new("Attachment")
			att.Parent = hrp
			local lv = Instance.new("LinearVelocity")
			lv.Attachment0 = att
			lv.RelativeTo = Enum.ActuatorRelativeTo.World
			lv.VelocityConstraintMode = Enum.VelocityConstraintMode.Line
			lv.LineDirection = d.Unit
			lv.LineVelocity = D.DODGE_SPEED
			lv.MaxForce = 1e6
			lv.Parent = hrp
			Debris:AddItem(lv, D.DODGE_TIME)
			Debris:AddItem(att, D.DODGE_TIME)
		end
	end
	return true
end

function Game:_endDeadeye(a)
	a.deShots = 0
	a.deUntil = 0
	self:_syncMeter(a)
end

function Game:_activateDeadeye(a): boolean
	if not a.alive or self.phase ~= "SHOOTOUT" or a.meter < 100 or a.deShots > 0 then
		return false
	end
	a.meter = 0
	a.deShots = D.DEADEYE_SHOTS
	a.deUntil = os.clock() + D.DEADEYE_TIME
	self:_syncMeter(a)
	self.ctx.broadcast("deadeye", { id = a.id })
	return true
end

function Game:_registerDraw(a, rt: number, opts)
	a.drew = true
	local first = false
	if not self.firstDraw then
		self.firstDraw = a.id
		first = true
		opts.drawBonus = true
	end
	self.ctx.broadcast("reaction", { id = a.id, rt = rt, first = first })
end

function Game:_down(v, killer, head: boolean?)
	if not v.alive then
		return
	end
	v.alive = false
	v.hp = 0
	v.deathTime = os.clock()
	v.crouchMode = false
	v.peekUntil = 0
	v.deShots = 0
	if killer and killer ~= v then
		killer.kills += 1
	end
	self:_applyPose(v)
	local hum = self:_hum(v)
	if hum then
		hum.PlatformStand = true
	end
	local hrp = self:_hrp(v)
	if hrp and v.botModel then
		hrp.AssemblyAngularVelocity = Vector3.new(self.rng:NextNumber(-6, 6), 0, self.rng:NextNumber(-6, 6))
		hrp.AssemblyLinearVelocity = hrp.CFrame.LookVector * -12 + Vector3.new(0, 10, 0)
	end
	if v.seat and not v.isBot then
		self.ctx.setMovement(v.seat, false)
	end
	self.ctx.broadcast("down", { id = v.id, by = killer and killer.id or 0, hd = head == true })
	if v.persona then
		self:_bark(v, v.persona.death)
	end
	if v.isOutlaw then
		local m = v.botModel
		task.delay(3, function()
			if m and m.Parent then
				m:Destroy()
			end
		end)
	end
end

-- Bot AI ------------------------------------------------------------------
function Game:_pickTarget(a)
	local hrp = self:_hrp(a)
	if not hrp then
		return nil
	end
	local best, bestScore = nil, math.huge
	for _, b in ipairs(self:_allAgents()) do
		if self:_isEnemy(a, b) and not (a.isOutlaw and b.isOutlaw) then
			local bh = self:_hrp(b)
			if bh then
				local score = (bh.Position - hrp.Position).Magnitude + self.rng:NextNumber(0, 8)
				if self:_los(a, b, true) then
					score -= 25
				end
				if b.isOutlaw then
					score += 10
				end
				if score < bestScore then
					best, bestScore = b, score
				end
			end
		end
	end
	return best
end

function Game:_pickCover(a, tpos: Vector3)
	local hrp = self:_hrp(a)
	if not hrp then
		return nil, 0
	end
	local best, bestIdx, bestScore = nil, 0, math.huge
	for i, c in ipairs(self.covers) do
		local away = flat(c.pos - tpos)
		local dT = away.Magnitude
		if dT > 10 and i ~= a.ai.destIdx then
			local spot = c.pos + away.Unit * (c.r + 1.8)
			local taken = false
			for _, o in ipairs(self:_allAgents()) do
				if o ~= a and o.alive and o.ai.destIdx == i then
					taken = true
				end
			end
			local score = flat(spot - hrp.Position).Magnitude + math.abs(dT - 30) * 0.6 + self.rng:NextNumber(0, 6)
			if taken then
				score += 50
			end
			if score < bestScore then
				best, bestIdx, bestScore = spot, i, score
			end
		end
	end
	return best, bestIdx
end

function Game:_aimPoint(a, t): Vector3?
	local th = self:_head(t)
	local tr = self:_hrp(t)
	if not th or not tr then
		return nil
	end
	local p
	if t.poseLow or self.rng:NextNumber() < 0.2 then
		p = th.Position
	else
		p = tr.Position + Vector3.new(0, 0.6, 0)
	end
	local vel = tr.AssemblyLinearVelocity
	return p + flat(vel) * 0.08
end

function Game:_botAttack(a, t)
	local now = os.clock()
	local rid = self.roundId
	local hum = self:_hum(a)
	local hrp = self:_hrp(a)
	local th = self:_hrp(t)
	if not hum or not hrp or not th then
		return
	end
	hum:MoveTo(hrp.Position)
	local burst = math.min(a.burst, math.max(1, a.ammo))
	local busy = D.TELEGRAPH + (burst - 1) * a.interval
	a.peekUntil = now + busy + 0.7
	self:_applyPose(a)
	self:_face(a, th.Position)
	self.ctx.broadcast("tele", { f = a.id, t = t.id, d = D.TELEGRAPH })
	a.ai.busyUntil = now + busy + self.rng:NextNumber(0.6, 1.1)
	task.delay(D.TELEGRAPH, function()
		for i = 1, burst do
			if self.destroyed or self.roundId ~= rid or not a.alive or self.phase ~= "SHOOTOUT" then
				return
			end
			if a.ammo <= 0 or os.clock() < a.stunUntil then
				break
			end
			if not t.alive then
				break
			end
			local origin = self:_eye(a, true)
			local aim = self:_aimPoint(a, t)
			if origin and aim and (aim - origin).Magnitude > 0.5 then
				self:_face(a, aim)
				local extra = 0
				local tr = self:_hrp(t)
				if tr and flat(tr.AssemblyLinearVelocity).Magnitude > 8 then
					extra = 1.5
				end
				self:_fire(a, origin, self:_spread((aim - origin).Unit, a.spread + extra), { dmgMult = a.dmgMult })
			end
			if i < burst then
				task.wait(a.interval)
			end
		end
		if a.ammo <= 0 then
			self:_startReload(a)
		end
		task.delay(0.75, function()
			if not self.destroyed and self.roundId == rid then
				self:_applyPose(a)
			end
		end)
	end)
end

function Game:_botThink(a, now: number)
	if not a.alive or not a.botModel or not a.botModel.Parent then
		return
	end
	local ai = a.ai
	if now < ai.busyUntil or now < a.stunUntil then
		return
	end
	local hum = self:_hum(a)
	local hrp = self:_hrp(a)
	if not hum or not hrp then
		return
	end

	if not a.isOutlaw and a.meter >= 100 and a.deShots <= 0 then
		if self:_activateDeadeye(a) then
			self:_bark(a, "Deadeye!")
		end
	end

	local t = ai.target
	if not t or not t.alive or now >= ai.retargetAt then
		t = self:_pickTarget(a)
		ai.target = t
		ai.retargetAt = now + self.rng:NextNumber(2, 3.5)
	end
	if not t then
		hum:MoveTo(hrp.Position)
		ai.busyUntil = now + 0.5
		return
	end
	local tr = self:_hrp(t)
	if not tr then
		ai.target = nil
		return
	end
	local tpos = tr.Position

	if a.ammo <= 0 then
		self:_startReload(a)
		if a.style ~= "rush" and not a.crouchMode then
			a.crouchMode = true
			self:_applyPose(a)
		end
		ai.busyUntil = now + 0.4
		return
	end

	if a.style == "rush" then
		hum.AutoRotate = true
		local dist = flat(tpos - hrp.Position).Magnitude
		if dist > a.prefMax or not self:_los(a, t, true) then
			hum:MoveTo(tpos + Vector3.new(self.rng:NextNumber(-4, 4), 0, self.rng:NextNumber(-4, 4)))
			ai.busyUntil = now + 0.35
		else
			self:_botAttack(a, t)
		end
		return
	end

	if ai.state == "move" then
		if not ai.dest then
			local spot, idx = self:_pickCover(a, tpos)
			ai.dest, ai.destIdx = spot, idx
			ai.moveUntil = now + 6
		end
		if ai.dest then
			if a.crouchMode then
				a.crouchMode = false
				self:_applyPose(a)
			end
			hum.AutoRotate = true
			hum:MoveTo(ai.dest)
			local d = flat(hrp.Position - ai.dest).Magnitude
			if d < 2.5 or now > ai.moveUntil then
				ai.state = "cover"
				ai.dest = nil
				a.crouchMode = true
				self:_applyPose(a)
				hum:MoveTo(hrp.Position)
				self:_face(a, tpos)
				ai.busyUntil = now + self.rng:NextNumber(0.5, 1.4)
			elseif self.rng:NextNumber() < 0.06 and self:_los(a, t, true) then
				-- opportunistic shot on the move
				self:_botAttack(a, t)
			else
				ai.busyUntil = now + 0.25
			end
		else
			self:_botAttack(a, t)
		end
		return
	end

	-- in cover: peek and shoot, or relocate
	if self:_los(a, t, true) then
		self:_botAttack(a, t)
		ai.peeks += 1
		if ai.peeks >= ai.maxPeeks then
			ai.state = "move"
			ai.peeks = 0
			ai.maxPeeks = self.rng:NextInteger(2, 3)
		end
	else
		ai.state = "move"
		ai.dest = nil
		ai.retargetAt = 0
	end
end

function Game:_botDraw(a)
	local rid = self.roundId
	local react = self.rng:NextNumber(a.reactMin, a.reactMax)
	local teleStart = math.max(0.05, react - 0.3)
	task.delay(teleStart, function()
		if self.destroyed or self.roundId ~= rid or not a.alive or self.phase ~= "DRAW" then
			return
		end
		local t = self:_pickTarget(a)
		local tr = t and self:_hrp(t)
		if not t or not tr then
			return
		end
		self:_face(a, tr.Position)
		self.ctx.broadcast("tele", { f = a.id, t = t.id, d = react - teleStart })
		if a.persona then
			self:_bark(a, a.persona.drawBark)
		end
		task.wait(react - teleStart)
		if self.destroyed or self.roundId ~= rid or not a.alive or not t.alive then
			return
		end
		if self.phase ~= "DRAW" and self.phase ~= "SHOOTOUT" then
			return
		end
		local origin = self:_eye(a, true)
		local aim = self:_aimPoint(a, t)
		if not origin or not aim or (aim - origin).Magnitude < 0.5 then
			return
		end
		local opts = { dmgMult = a.dmgMult }
		if not a.drew and self.phase == "DRAW" then
			self:_registerDraw(a, react, opts)
		end
		self:_fire(a, origin, self:_spread((aim - origin).Unit, a.spread), opts)
		a.ai.busyUntil = os.clock() + self.rng:NextNumber(0.3, 0.8)
	end)
end

-- Outlaw gang -------------------------------------------------------------
function Game:_spawnGang()
	local boss = self.gangBoss or D.BOSSES[1]
	local count = (#self.agents >= 4) and 3 or 2
	local rid = self.roundId
	local infos = {}
	local list = {}
	for i = 1, count do
		self.nextOutlaw += 1
		local kind = D.GANG_ORDER[((i - 1) % #D.GANG_ORDER) + 1]
		local g = D.GANG[kind]
		local o = newAgent(100 + self.nextOutlaw)
		o.isOutlaw = true
		o.name = boss.short .. "'s " .. g.label
		o.color = Color3.fromRGB(120, 40, 30)
		o.hp = g.hp
		o.maxHp = g.hp
		o.ammo = g.cyl
		o.maxAmmo = g.cyl
		o.spread = g.spread
		o.burst = g.burst
		o.interval = (g.interval > 0) and g.interval or 0.25
		o.dmgMult = g.dmg / D.BODY_DMG
		o.style = g.style
		o.prefMax = g.prefMax
		o.speed = g.speed
		o.ai.busyUntil = os.clock() + 1.5
		table.insert(list, o)
		table.insert(infos, self:_agentInfo(o))
	end
	self.ctx.broadcast("gang", { gang = boss.gang, boss = boss.name, list = infos })
	task.spawn(function()
		for i, o in ipairs(list) do
			if self.destroyed or self.roundId ~= rid then
				return
			end
			local ex = (i % 2 == 0) and 94 or -94
			local cf = self:_cf(ex, 3, self.rng:NextNumber(-14, 14))
			cf = CFrame.lookAt(cf.Position, self:_w(0, 3, 0))
			local m = self:_spawnBotModel(o, cf)
			if not m then
				return
			end
			if self.destroyed or self.roundId ~= rid then
				m:Destroy()
				return
			end
			self.byId[o.id] = o
			table.insert(self.outlaws, o)
		end
	end)
end

function Game:_clearOutlaws()
	for _, o in ipairs(self.outlaws) do
		o.alive = false
		if o.botModel and o.botModel.Parent then
			o.botModel:Destroy()
		end
		self.byId[o.id] = nil
	end
	table.clear(self.outlaws)
end

-- Round flow --------------------------------------------------------------
function Game:_aliveSeats()
	local list = {}
	for _, a in ipairs(self.agents) do
		if a.alive then
			table.insert(list, a)
		end
	end
	return list
end

function Game:_resetForRound()
	self.roundId += 1
	self.phase = "RESET"
	self.firstDraw = nil
	self:_clearOutlaws()
	for _, a in ipairs(self.agents) do
		a.hp = D.MAX_HP
		a.alive = true
		a.ammo = D.CYLINDER
		a.reloadUntil = 0
		a.lastShot = 0
		a.crouchMode = false
		a.peekUntil = 0
		a.stunUntil = 0
		a.tooEarly = false
		a.drew = false
		a.invulnUntil = 0
		a.markedUntil = 0
		a.deShots = 0
		a.deUntil = 0
		a.dodgeReadyAt = 0
		a.roundDmg = 0
		a.hurtBarked = false
		a.ai.state = "move"
		a.ai.dest = nil
		a.ai.destIdx = 0
		a.ai.busyUntil = 0
		a.ai.target = nil
		a.ai.peeks = 0
		local mark = self.marks[a.markIndex]
		local hum = self:_hum(a)
		if hum then
			hum.PlatformStand = false
		end
		if a.botModel then
			local hrp = self:_hrp(a)
			if hrp then
				hrp.AssemblyLinearVelocity = Vector3.zero
				hrp.AssemblyAngularVelocity = Vector3.zero
			end
			a.botModel:PivotTo(mark)
			if hum then
				hum.AutoRotate = true
				hum:MoveTo(mark.Position)
			end
		elseif a.player and a.seat then
			self.ctx.teleport(a.seat, mark)
			self.ctx.setMovement(a.seat, false)
		end
		self:_applyPose(a)
		self:_syncAmmo(a)
		self:_syncMeter(a)
	end
end

function Game:_runRound(n: number, roundTime: number)
	self.round = n
	self:_resetForRound()
	local rid = self.roundId
	local hps = {}
	for i, a in ipairs(self.agents) do
		hps[i] = a.hp
	end
	self.ctx.broadcast("round", { n = n, wins = self:_winsArray(), hp = hps })
	task.wait(2.6)
	if self.destroyed then
		return
	end

	-- FACEOFF -------------------------------------------------------------
	self.phase = "FACEOFF"
	self.ctx.broadcast("faceoff", { n = n })
	local barkDelay = 0.3
	for _, a in ipairs(self.agents) do
		if a.isBot and a.persona then
			local who = a
			task.delay(barkDelay, function()
				if not self.destroyed and self.roundId == rid and self.phase == "FACEOFF" then
					self:_bark(who, who.persona.taunt)
				end
			end)
			barkDelay += 0.9
		end
	end
	task.wait(1.5 + self.rng:NextNumber(2, 5))
	if self.destroyed then
		return
	end

	-- DRAW ----------------------------------------------------------------
	self.phase = "DRAW"
	self.drawClock = os.clock()
	for _, a in ipairs(self.agents) do
		if a.tooEarly then
			a.stunUntil = self.drawClock + D.STUN_TIME
		end
		self:_applyPose(a) -- raise gun arms
	end
	self.ctx.broadcast("draw", { t = workspace:GetServerTimeNow() })
	for _, a in ipairs(self.agents) do
		if a.isBot and a.alive then
			self:_botDraw(a)
		end
	end
	task.wait(D.DRAW_WINDOW)
	if self.destroyed then
		return
	end

	-- SHOOTOUT ------------------------------------------------------------
	self.phase = "SHOOTOUT"
	local startClock = os.clock()
	local endClock = startClock + roundTime
	self.ctx.broadcast("shootout", { ends = workspace:GetServerTimeNow() + roundTime })
	for _, a in ipairs(self.agents) do
		if a.alive and a.player and a.seat then
			local wait = a.stunUntil - os.clock()
			if wait > 0 then
				local who = a
				task.delay(wait, function()
					if not self.destroyed and self.roundId == rid and who.alive and self.phase == "SHOOTOUT" and who.player then
						self.ctx.setMovement(who.seat, true)
						self:_applyPose(who)
					end
				end)
			else
				self.ctx.setMovement(a.seat, true)
			end
		end
		self:_applyPose(a)
	end

	local gangDone = false
	local timeUp = false
	while not self.destroyed do
		local now = os.clock()
		local alive = self:_aliveSeats()
		if #alive <= 1 then
			break
		end
		if now >= endClock then
			timeUp = true
			break
		end
		if not gangDone and now - startClock >= D.GANG_AT and #alive >= 2 then
			gangDone = true
			self:_spawnGang()
		end
		for _, a in ipairs(self:_allAgents()) do
			if a.alive then
				if a.deShots > 0 and now >= a.deUntil then
					self:_endDeadeye(a)
				end
				if a.botModel then
					self:_botThink(a, now)
				elseif a.player then
					local hrp = self:_hrp(a)
					if hrp then
						a.lastCF = hrp.CFrame
					end
				end
			end
		end
		task.wait(0.15)
	end
	if self.destroyed then
		return
	end

	-- ROUND END -------------------------------------------------------------
	self.phase = "END"
	local alive = self:_aliveSeats()
	local winner = nil
	local reason = "last"
	if #alive == 1 then
		winner = alive[1]
	elseif #alive == 0 then
		local latest = -1
		for _, a in ipairs(self.agents) do
			if a.deathTime > latest then
				latest = a.deathTime
				winner = a
			end
		end
	else
		reason = "time"
		table.sort(alive, function(x, y)
			if x.hp ~= y.hp then
				return x.hp > y.hp
			end
			return x.roundDmg > y.roundDmg
		end)
		local top, second = alive[1], alive[2]
		if top.hp == second.hp and top.roundDmg == second.roundDmg then
			winner = nil
			reason = "draw"
		else
			winner = top
		end
	end
	if not timeUp and #alive == 0 then
		reason = "last"
	end
	if winner then
		winner.roundsWon += 1
	end
	for _, a in ipairs(self.agents) do
		if a.player and a.seat then
			self.ctx.setMovement(a.seat, false)
		end
		local hum = self:_hum(a)
		local hrp = self:_hrp(a)
		if a.botModel and hum and hrp then
			hum:MoveTo(hrp.Position)
		end
		a.crouchMode = false
		self:_applyPose(a)
	end
	self.ctx.broadcast("roundEnd", { w = winner and winner.id or 0, wins = self:_winsArray(), reason = reason })
	if winner and winner.persona then
		self:_bark(winner, winner.persona.taunt)
	end
	task.wait(3.5)
end

function Game:_ranking()
	local list = table.clone(self.agents)
	table.sort(list, function(x, y)
		if x.roundsWon ~= y.roundsWon then
			return x.roundsWon > y.roundsWon
		end
		if x.dmgDealt ~= y.dmgDealt then
			return x.dmgDealt > y.dmgDealt
		end
		if x.kills ~= y.kills then
			return x.kills > y.kills
		end
		return x.seat < y.seat
	end)
	local r = {}
	for _, a in ipairs(list) do
		table.insert(r, a.seat)
	end
	return r
end

function Game:_matchLoop()
	local startClock = os.clock()
	local n = 0
	while not self.destroyed do
		n += 1
		self.gangBoss = D.BOSSES[self.rng:NextInteger(1, #D.BOSSES)]
		local remaining = D.MATCH_CAP - (os.clock() - startClock)
		local roundTime = math.clamp(remaining - 10, 30, D.ROUND_TIME)
		self:_runRound(n, roundTime)
		if self.destroyed then
			return
		end
		local champ = false
		for _, a in ipairs(self.agents) do
			if a.roundsWon >= D.WINS_NEEDED then
				champ = true
			end
		end
		if champ or n >= D.MAX_ROUNDS or os.clock() - startClock >= D.MATCH_CAP - 40 then
			break
		end
	end
	if self.destroyed or self.finished then
		return
	end
	local ranking = self:_ranking()
	self.phase = "OVER"
	local champ = self.bySeat[ranking[1]]
	self.ctx.broadcast("final", { w = champ and champ.id or 0, wins = self:_winsArray() })
	if champ and champ.persona then
		self:_bark(champ, champ.persona.taunt)
	end
	task.wait(3)
	if self.destroyed or self.finished then
		return
	end
	self.finished = true
	self.ctx.finish(ranking)
end

-- Contract ----------------------------------------------------------------
function Game:Start()
	if self.destroyed then
		return
	end
	local infos = {}
	for _, a in ipairs(self.agents) do
		table.insert(infos, self:_agentInfo(a))
	end
	self.ctx.broadcast("init", { agents = infos, wins = self:_winsArray() })

	for _, a in ipairs(self.agents) do
		if a.player then
			local plr = a.player
			local agent = a
			if plr.Character then
				self:_equip(agent, plr.Character)
			end
			table.insert(
				self.conns,
				plr.CharacterAdded:Connect(function(ch)
					task.wait(0.3)
					if self.destroyed or agent.player ~= plr or not ch.Parent then
						return
					end
					self:_equip(agent, ch)
					self.ctx.teleport(agent.seat, self.marks[agent.markIndex])
					local canMove = self.phase == "SHOOTOUT" and agent.alive and os.clock() >= agent.stunUntil
					self.ctx.setMovement(agent.seat, canMove)
					self:_applyPose(agent)
				end)
			)
		end
	end
	self:_tumbleLoop()
	task.spawn(function()
		self:_matchLoop()
	end)
end

function Game:OnAction(player: Player, seatIndex: number, action: any, data: any)
	if self.destroyed then
		return
	end
	local a = self.bySeat[seatIndex]
	if not a or a.isBot or a.player ~= player or type(action) ~= "string" then
		return
	end
	local now = os.clock()

	if action == "fire" then
		if not a.alive then
			return
		end
		if self.phase == "FACEOFF" then
			if not a.tooEarly then
				a.tooEarly = true
				self.ctx.broadcast("early", { id = a.id })
			end
			return
		end
		if self.phase ~= "DRAW" and self.phase ~= "SHOOTOUT" then
			return
		end
		if now < a.stunUntil or now - a.lastShot < D.SERVER_MIN_INTERVAL or now < a.reloadUntil then
			return
		end
		if a.ammo <= 0 then
			self:_startReload(a)
			return
		end
		if type(data) ~= "table" or not validVec(data.o, 1e6) or not validVec(data.d, 1e6) then
			return
		end
		local dir: Vector3 = data.d
		if dir.Magnitude < 0.5 then
			return
		end
		dir = dir.Unit
		local head = self:_head(a)
		if not head then
			return
		end
		local origin: Vector3 = data.o
		if (origin - head.Position).Magnitude > D.ORIGIN_TOLERANCE then
			origin = head.Position
		else
			-- within tolerance, but the claimed origin must be reachable from
			-- the real head without passing through cover: otherwise a sender
			-- could park the origin just past a thin crate/barrel and shoot
			-- straight through it
			local toOrigin = origin - head.Position
			local dist = toOrigin.Magnitude
			if dist > 0.5 then
				local seg = workspace:Raycast(head.Position, toOrigin.Unit * dist, self:_rayParams(a))
				if seg and seg.Distance < dist - 0.5 then
					origin = head.Position
				end
			end
		end
		if a.poseLow then
			origin += Vector3.new(0, D.CROUCH_DROP, 0)
		end
		if a.crouchMode then
			self:_peek(a)
		end
		local opts = {}
		if self.phase == "DRAW" and not a.drew then
			local serverRt = now - self.drawClock
			local rt = serverRt
			if type(data.rt) == "number" and data.rt == data.rt then
				rt = math.clamp(data.rt, math.max(0.08, serverRt - 0.3), math.max(0.08, serverRt))
			end
			self:_registerDraw(a, rt, opts)
		end
		self:_fire(a, origin, dir, opts)
		self:_syncAmmo(a)
		if a.ammo <= 0 then
			self:_startReload(a)
		end
	elseif action == "reload" then
		if self.phase == "DRAW" or self.phase == "SHOOTOUT" then
			self:_startReload(a)
		end
	elseif action == "crouch" then
		if type(data) == "table" and type(data.on) == "boolean" and a.alive and self.phase == "SHOOTOUT" then
			a.crouchMode = data.on
			self:_applyPose(a)
		end
		self.ctx.send(a.seat, "crouch", { on = a.crouchMode })
	elseif action == "dodge" then
		local dir = Vector3.zero
		if type(data) == "table" and validVec(data.dir, 1e4) then
			dir = data.dir
		end
		if not self:_dodge(a, dir) then
			self.ctx.send(a.seat, "dodgeFail", {})
		end
	elseif action == "deadeye" then
		self:_activateDeadeye(a)
	end
end

function Game:OnPlayerLeft(player: Player, seatIndex: number)
	local a = self.bySeat[seatIndex]
	if not a then
		return
	end
	a.isBot = true
	a.player = nil
	a.orig = nil
	a.origModel = nil
	a.poseLow = false
	a.armUp = false
	self:_applyPersona(a, D.BOSSES[self.rng:NextInteger(1, #D.BOSSES)])
	-- the takeover boss acts under its own persona name, not the departed
	-- player's (matches how initial bots are named)
	a.name = a.persona.name
	self.ctx.broadcast("takeover", { id = a.id, name = a.name })
	if self.destroyed then
		return
	end
	-- lastCF is only refreshed during SHOOTOUT; outside it, spawn on the mark
	local cf = (self.phase == "SHOOTOUT" and a.lastCF) or self.marks[a.markIndex]
	local rid = self.roundId
	task.spawn(function()
		local m = self:_spawnBotModel(a, cf)
		if not m or self.destroyed then
			return
		end
		if self.roundId ~= rid and self.marks[a.markIndex] then
			m:PivotTo(self.marks[a.markIndex])
		end
		self:_applyPose(a)
		if not a.alive then
			local hum = m:FindFirstChildOfClass("Humanoid")
			if hum then
				hum.PlatformStand = true
			end
		end
	end)
end

function Game:Destroy()
	if self.destroyed then
		return
	end
	self.destroyed = true
	for _, c in ipairs(self.conns) do
		c:Disconnect()
	end
	table.clear(self.conns)
	for _, a in ipairs(self.agents) do
		if a.player then
			local ch = a.player.Character
			if ch then
				local gear = ch:FindFirstChild("DeadEyeGear")
				if gear then
					gear:Destroy()
				end
				local hum = ch:FindFirstChildOfClass("Humanoid")
				if hum then
					hum.PlatformStand = false
				end
			end
			self:_restorePose(a)
		end
	end
end

return Game
