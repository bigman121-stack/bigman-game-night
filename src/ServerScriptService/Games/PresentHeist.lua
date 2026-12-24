-- Present Heist — server module (authoritative).
-- Original winter village heist: whoever steals (banks) the most presents wins.
-- All names, places and characters are original (Pinemist Village) — see
-- COPYRIGHT_NOTES.md. Follows ARCHITECTURE.md game-module contract.

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local PathfindingService = game:GetService("PathfindingService")
local Debris = game:GetService("Debris")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local R = require(Shared:WaitForChild("Rules"):WaitForChild("PresentHeistRules"))

local Game = {}
Game.__index = Game

local C3 = Color3.fromRGB
local UP_CYL = CFrame.Angles(0, 0, math.pi / 2)
local SNOW = C3(232, 242, 255)
local GOLD = C3(255, 205, 55)
local RED = C3(215, 40, 55)

local SND_COIN = "rbxasset://sounds/electronicpingshort.wav"
local SND_PICK = "rbxasset://sounds/button.wav"
local SND_SWOOSH = "rbxasset://sounds/swoosh.wav"
local SND_WIN = "rbxasset://sounds/victory.wav"
local SND_BAD = "rbxasset://sounds/uuhhh.mp3"
local SND_HIT = "rbxasset://sounds/hit.wav"
local SND_CLICK = "rbxasset://sounds/clickfast.wav"

local GIFT_PALETTE = {
	C3(220, 48, 64), C3(38, 170, 95), C3(45, 115, 235), C3(240, 175, 40),
	C3(165, 85, 235), C3(235, 90, 170),
}

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function flatDist(a: Vector3, b: Vector3): number
	return (flat(a) - flat(b)).Magnitude
end

function Game.new(ctx)
	local self = setmetatable({}, Game)
	self.ctx = ctx
	self.rng = ctx.rng or Random.new()
	self.destroyed = false
	self.finished = false
	self.conns = {}
	self.phase = "ready" -- ready -> intro -> play -> over
	self.finalHeist = false
	self.aired = false
	self.minuteWarned = false
	self.groundY = ctx.origin.Position.Y
	self.originPos = ctx.origin.Position
	self.presents = {} -- array of present records
	self.presentById = {}
	self.nextPresentId = 0
	self.scoresDirty = true
	self.lastSync = 0
	self.leaderSeat = 0
	self.leaderBanked = 0

	local function folder(name: string): Folder
		local f = Instance.new("Folder")
		f.Name = name
		f.Parent = ctx.folder
		return f
	end
	self.arena = folder("Village")
	self.presentFolder = folder("Presents")
	self.rigFolder = folder("Rigs")
	self.fxFolder = folder("FX")
	self.stashFolder = folder("Stashes")

	self:_buildArena()
	self:_setupStashes()
	self:_setupAgents()
	self:_seedInitialPresents()

	return self
end

-- Position / instance helpers -----------------------------------------------

function Game:_w(x: number, y: number, z: number): Vector3
	return (self.ctx.origin * CFrame.new(x, y, z)).Position
end

function Game:_cf(x: number, y: number, z: number, ry: number?): CFrame
	return self.ctx.origin * CFrame.new(x, y, z) * CFrame.Angles(0, ry or 0, 0)
end

function Game:_part(size: Vector3, cf: CFrame, color: Color3, material: Enum.Material?, extra): Part
	local p = Instance.new("Part")
	p.Anchored = true
	if extra and extra.Shape then
		p.Shape = extra.Shape
	end
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	if extra then
		for k, v in pairs(extra) do
			if k ~= "Shape" then
				(p :: any)[k] = v
			end
		end
	end
	if not p.Parent then
		p.Parent = self.arena
	end
	return p
end

-- Upright cylinder with bottom centre at cfBottom.
function Game:_cyl(d: number, h: number, cfBottom: CFrame, color: Color3, material: Enum.Material?, solid: boolean?): Part
	return self:_part(Vector3.new(h, d, d), cfBottom * CFrame.new(0, h / 2, 0) * UP_CYL, color, material, { Shape = Enum.PartType.Cylinder, CanCollide = solid == true })
end

function Game:_light(parent: BasePart, color: Color3, range: number, brightness: number)
	local l = Instance.new("PointLight")
	l.Color = color
	l.Range = range
	l.Brightness = brightness
	l.Parent = parent
end

function Game:_charOf(a): Model?
	if a.isBot then
		return a.botModel
	elseif a.player then
		return a.player.Character
	end
	return nil
end

function Game:_root(a): BasePart?
	local m = self:_charOf(a)
	local r = m and m:FindFirstChild("HumanoidRootPart")
	if r and r:IsA("BasePart") then
		return r
	end
	return nil
end

function Game:_humanoid(a): Humanoid?
	local m = self:_charOf(a)
	return m and m:FindFirstChildOfClass("Humanoid") or nil
end

function Game:_pos(a): Vector3?
	local r = self:_root(a)
	if r then
		local p = r.Position
		a.lastPos = p
		if p.Y - self.groundY < 12 and math.abs(p.X - self.originPos.X) < 110 and math.abs(p.Z - self.originPos.Z) < 110 then
			a.lastSafePos = Vector3.new(p.X, self.groundY + 3.5, p.Z)
		end
		return p
	end
	return a.lastPos
end

-- Static model helper (all parts anchored, moved together with PivotTo).
function Game:_modelPart(m: Model, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material?, shape: Enum.PartType?): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	if shape then
		p.Shape = shape
	end
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	p.Parent = m
	return p
end

function Game:_makeGift(parent: Instance, size: number, boxColor: Color3, ribbonColor: Color3, parentModel: Model?): (Model, Part)
	local m = Instance.new("Model")
	m.Name = "Gift"
	local function add(sx: number, sy: number, sz: number, ox: number, oy: number, oz: number, col: Color3): Part
		return self:_modelPart(m, Vector3.new(sx, sy, sz) * size, CFrame.new(ox * size, oy * size, oz * size), col)
	end
	local box = add(2.8, 2.4, 2.8, 0, 0, 0, boxColor)
	add(3.05, 0.5, 3.05, 0, 1.3, 0, boxColor:Lerp(Color3.new(1, 1, 1), 0.16))
	add(2.9, 2.46, 0.48, 0, 0, 0, ribbonColor)
	add(0.48, 2.46, 2.9, 0, 0, 0, ribbonColor)
	add(3.12, 0.54, 0.48, 0, 1.3, 0, ribbonColor)
	add(0.48, 0.54, 3.12, 0, 1.3, 0, ribbonColor)
	for _, side in ipairs({ -1, 1 }) do
		local bow = add(1.1, 0.55, 0.42, side * 0.5, 1.85, 0, ribbonColor)
		bow.CFrame = CFrame.new(side * 0.5 * size, 1.85 * size, 0) * CFrame.Angles(0, 0, math.rad(side * 24))
	end
	m.PrimaryPart = box
	m.Parent = parentModel or parent
	return m, box
end

-- Arena: snowy Pinemist Village ----------------------------------------------

function Game:_tree(localX: number, localZ: number, scale: number)
	local base = self:_cf(localX, 0, localZ)
	self:_cyl(3.2 * scale, 6 * scale, base, C3(105, 70, 42), Enum.Material.Wood, true)
	local tiers = 5
	for i = 1, tiers do
		local d = (24 - (i - 1) * 4.4) * scale
		local y = (5 + (i - 1) * 4.6) * scale
		self:_cyl(d, 4.5 * scale, base * CFrame.new(0, y, 0), C3(28, 115 + i * 8, 68), Enum.Material.Grass, false)
		self:_cyl(d * 0.96, 0.5 * scale, base * CFrame.new(0, y + 4.5 * scale, 0), SNOW, Enum.Material.Snow, false)
	end
	local topY = (5 + tiers * 4.6) * scale
	local star = self:_part(Vector3.new(1.2, 5, 1.2) * scale, base * CFrame.new(0, topY + 2, 0), GOLD, Enum.Material.Neon, { CanCollide = false })
	local cross = self:_part(Vector3.new(4.2, 1.2, 1.2) * scale, base * CFrame.new(0, topY + 2, 0), GOLD, Enum.Material.Neon, { CanCollide = false })
	local _ = star
	local _ = cross
	self:_light(star, GOLD, 40, 2)
end

function Game:_cottage(angDeg: number)
	local ang = math.rad(angDeg)
	local localX, localZ = math.sin(ang) * 52, -math.cos(ang) * 52
	local ground = self:_w(localX, 0, localZ)
	local base = CFrame.lookAt(ground, Vector3.new(self.originPos.X, ground.Y, self.originPos.Z)) -- -Z points inward to village centre
	local wallCol = C3(128, 84, 54)
	local trim = C3(88, 56, 36)

	local function place(sx, sy, sz, ox, oy, oz, col, mat, solid)
		return self:_part(Vector3.new(sx, sy, sz), base * CFrame.new(ox, oy, oz), col, mat, { CanCollide = solid == true })
	end
	-- One solid core block per cottage = clean pathfinding around it, zero snagging.
	place(14, 8.5, 12, 0, 4.25, 0, wallCol, Enum.Material.WoodPlanks, true)
	place(14.6, 0.9, 12.6, 0, 0.45, 0, trim, Enum.Material.Stone, false)
	-- Roof slopes (above head height and non-collide so agents never catch eaves).
	for _, side in ipairs({ -1, 1 }) do
		local roof = self:_part(Vector3.new(9.6, 1.0, 14.4), base * CFrame.new(side * 3.9, 10.4, 0) * CFrame.Angles(0, 0, math.rad(-side * 32)), SNOW, Enum.Material.Snow, { CanCollide = false })
		local under = self:_part(Vector3.new(9.4, 0.6, 14.2), base * CFrame.new(side * 3.9, 9.8, 0) * CFrame.Angles(0, 0, math.rad(-side * 32)), C3(150, 35, 45), Enum.Material.SmoothPlastic, { CanCollide = false })
		local _ = roof
		local _ = under
	end
	place(1.0, 0.9, 14.4, 0, 12.6, 0, RED, Enum.Material.SmoothPlastic, false)
	place(2.2, 4.5, 2.2, 4.2, 12.4, 2.5, C3(120, 65, 55), Enum.Material.Brick, false)
	-- Door + wreath on inward face (-Z side of base)
	place(3.4, 5.6, 0.3, 0, 2.8, -6.1, trim, Enum.Material.WoodPlanks, false)
	place(0.5, 0.5, 0.3, 1.1, 2.8, -6.3, GOLD, Enum.Material.Metal, false)
	-- Hollow wreath ring look: green outer disc + door-brown inner disc.
	-- Cylinder height runs along X, so rotate 90 deg about Y to face -Z (the door).
	local wg = place(0.25, 2.1, 2.1, 0, 4.6, -6.32, C3(35, 145, 70), Enum.Material.Grass, false)
	wg.Shape = Enum.PartType.Cylinder
	wg.CFrame = base * CFrame.new(0, 4.6, -6.32) * CFrame.Angles(0, math.rad(90), 0)
	local wi = place(0.2, 1.2, 1.2, 0, 4.6, -6.42, trim, Enum.Material.SmoothPlastic, false)
	wi.Shape = Enum.PartType.Cylinder
	wi.CFrame = base * CFrame.new(0, 4.6, -6.42) * CFrame.Angles(0, math.rad(90), 0)
	place(0.4, 0.55, 0.7, 0, 3.6, -6.5, RED, Enum.Material.SmoothPlastic, false)
	-- Windows (warm glow)
	for _, ox in ipairs({ -4.6, 4.6 }) do
		place(2.8, 2.8, 0.25, ox, 4.8, -6.12, C3(255, 220, 140), Enum.Material.SmoothPlastic, false)
		place(3.3, 0.35, 0.45, ox, 3.3, -6.2, trim, Enum.Material.WoodPlanks, false)
		place(3.3, 0.35, 0.45, ox, 6.3, -6.2, trim, Enum.Material.WoodPlanks, false)
		self:_light(place(0.4, 0.4, 0.4, ox, 4.8, -6.8, C3(255, 210, 120), Enum.Material.SmoothPlastic, false), C3(255, 200, 110), 20, 1.5)
	end
	-- Present spawn points around porch & sides (clear of 14x12 core).
	local offs = {
		Vector3.new(-5.5, 0, -9.5), Vector3.new(5.5, 0, -9.5), Vector3.new(0, 0, -10.5),
		Vector3.new(-10, 0, -4), Vector3.new(10, 0, -4), Vector3.new(-10, 0, 4),
		Vector3.new(10, 0, 4), Vector3.new(-5, 0, 9), Vector3.new(5, 0, 9),
	}
	for _, o in ipairs(offs) do
		local wp = (base * CFrame.new(o)).Position
		table.insert(self.spawnPoints, Vector3.new(wp.X, self.groundY, wp.Z))
	end
end

function Game:_snowman(localX: number, localZ: number)
	local base = self:_cf(localX, 0, localZ)
	local function b(d, ox, oy, oz, col, mat)
		return self:_part(Vector3.new(d, d, d), base * CFrame.new(ox, oy, oz), col, mat, { Shape = Enum.PartType.Ball, CanCollide = false })
	end
	b(5, 0, 2.4, 0, SNOW, Enum.Material.Snow)
	b(3.8, 0, 5.8, 0, SNOW, Enum.Material.Snow)
	b(2.8, 0, 8.6, 0, SNOW, Enum.Material.Snow)
	b(0.4, -0.5, 8.9, -1.3, Color3.new(0, 0, 0), Enum.Material.SmoothPlastic)
	b(0.4, 0.5, 8.9, -1.3, Color3.new(0, 0, 0), Enum.Material.SmoothPlastic)
	local nose = self:_part(Vector3.new(0.35, 0.35, 1.4), base * CFrame.new(0, 8.4, -1.8), C3(255, 140, 40), nil, { CanCollide = false })
	local _ = nose
	self:_cyl(3.2, 0.4, base * CFrame.new(0, 9.8, 0), Color3.fromRGB(30, 30, 36), nil, false)
	self:_cyl(2.0, 1.8, base * CFrame.new(0, 10.2, 0), Color3.fromRGB(30, 30, 36), nil, false)
end

function Game:_lamp(localX: number, localZ: number)
	local base = self:_cf(localX, 0, localZ)
	self:_cyl(0.7, 12, base, C3(42, 45, 55), Enum.Material.Metal, false)
	local bulb = self:_part(Vector3.new(1.8, 1.8, 1.8), base * CFrame.new(0, 12.4, 0), C3(255, 235, 175), Enum.Material.Neon, { Shape = Enum.PartType.Ball, CanCollide = false })
	self:_light(bulb, C3(255, 215, 140), 32, 1.8)
end

function Game:_buildArena()
	self.spawnPoints = {}
	-- Snow floor (top surface at groundY).
	self:_cyl(234, 2, self:_cf(0, -2, 0), C3(216, 232, 250), Enum.Material.Snow, true)
	-- Decorative icy ring road + spokes (non-collide visual guides).
	self:_cyl(78, 0.06, self:_cf(0, 0, 0), C3(186, 210, 238), Enum.Material.Ice, false)
	self:_cyl(66, 0.08, self:_cf(0, 0, 0), C3(216, 232, 250), Enum.Material.Snow, false)

	-- Invisible boundary walls at +-110 (players and bots never fall off).
	for _, w in ipairs({
		{ Vector3.new(224, 60, 2), Vector3.new(0, 30, -110) },
		{ Vector3.new(224, 60, 2), Vector3.new(0, 30, 110) },
		{ Vector3.new(2, 60, 224), Vector3.new(-110, 30, 0) },
		{ Vector3.new(2, 60, 224), Vector3.new(110, 30, 0) },
	}) do
		self:_part(w[1], self:_cf(w[2].X, w[2].Y, w[2].Z), SNOW, Enum.Material.SmoothPlastic, { Transparency = 1, CanCollide = true, CanQuery = false })
	end
	-- Festive candy fence posts + thin string lights around the edge.
	local n = 32
	for i = 0, n - 1 do
		local a = (i / n) * math.pi * 2
		local x, z = math.cos(a) * 108, math.sin(a) * 108
		local col = (i % 2 == 0) and RED or Color3.new(1, 1, 1)
		self:_cyl(1.2, 7, self:_cf(x, 0, z), col, Enum.Material.SmoothPlastic, false)
		self:_part(Vector3.new(1.5, 1.5, 1.5), self:_cf(x, 7.5, z), GOLD, Enum.Material.Neon, { Shape = Enum.PartType.Ball, CanCollide = false })
		local a2 = ((i + 1) / n) * math.pi * 2
		local nx, nz = math.cos(a2) * 108, math.sin(a2) * 108
		local p1 = Vector3.new(x, 7.2, z)
		local p2 = Vector3.new(nx, 7.2, nz)
		local mid = (p1 + p2) / 2
		local len = (p2 - p1).Magnitude
		local bar = self:_part(Vector3.new(0.22, 0.22, len), CFrame.lookAt(self:_w(mid.X, mid.Y, mid.Z), self:_w(p2.X, p2.Y, p2.Z)), C3(255, 215, 90), Enum.Material.Neon, { CanCollide = false })
		local _ = bar
	end

	-- Big central town tree + present ring around it.
	self:_tree(0, 0, 1.15)
	for i = 1, 20 do
		local a = (i / 20) * math.pi * 2
		local r = (i % 2 == 0) and 8 or 13
		table.insert(self.spawnPoints, self:_w(math.cos(a) * r, 0, math.sin(a) * r))
	end

	-- 8 cottages on radius 52, offset 22.5 deg so radial lanes from sleighs are open.
	for k = 0, 7 do
		self:_cottage(22.5 + k * 45)
	end

	-- Extra spawn points on inner ring (r 32) and outer ring (r 68, between cottages).
	for i = 1, 12 do
		local a = (i / 12) * math.pi * 2
		table.insert(self.spawnPoints, self:_w(math.cos(a) * 32, 0, math.sin(a) * 32))
		local a2 = a + math.rad(15)
		table.insert(self.spawnPoints, self:_w(math.cos(a2) * 68, 0, math.sin(a2) * 68))
	end

	-- Scenery (non-collide so bots and players never snag on decor).
	self:_snowman(80, 0)
	self:_snowman(-80, 0)
	self:_snowman(0, 80)
	self:_snowman(0, -80)
	for i = 0, 11 do
		local a = (i / 12) * math.pi * 2 + math.rad(15)
		self:_lamp(math.cos(a) * 38, math.sin(a) * 38)
	end
	for i = 0, 5 do
		local a = (i / 6) * math.pi * 2 + math.rad(30)
		local lx, lz = math.cos(a) * 84, math.sin(a) * 84
		self:_cyl(4.5 * 0.8, 4.5, self:_cf(lx, 0, lz), C3(95, 62, 38), Enum.Material.Wood, false)
		self:_cyl(14, 4, self:_cf(lx, 4, lz), C3(32, 125, 70), Enum.Material.Grass, false)
		self:_cyl(10, 3.5, self:_cf(lx, 8, lz), C3(36, 135, 76), Enum.Material.Grass, false)
		self:_cyl(6, 3.5, self:_cf(lx, 11.5, lz), C3(42, 145, 82), Enum.Material.Grass, false)
		self:_cyl(14.2, 0.4, self:_cf(lx, 8, lz), SNOW, Enum.Material.Snow, false)
	end

	-- Gentle falling snow over the arena.
	local cloud = self:_part(Vector3.new(215, 1, 215), self:_cf(0, 74, 0), Color3.new(1, 1, 1), nil, { Transparency = 1, CanCollide = false, CanQuery = false })
	local pe = Instance.new("ParticleEmitter")
	pe.EmissionDirection = Enum.NormalId.Bottom
	pe.Rate = 170
	pe.Lifetime = NumberRange.new(6, 8)
	pe.Speed = NumberRange.new(7, 10)
	pe.SpreadAngle = Vector2.new(10, 10)
	pe.Size = NumberSequence.new(0.45)
	pe.Color = ColorSequence.new(SNOW)
	pe.Transparency = NumberSequence.new(0.15, 0.6)
	pe.LightEmission = 0.4
	pe.Parent = cloud
end

-- Sleighs (one per seat) -----------------------------------------------------

function Game:_setupStashes()
	self.stashes = {}
	local n = #self.ctx.seats
	local origin = Vector3.new(self.originPos.X, self.groundY, self.originPos.Z)
	for i = 1, n do
		local seat = self.ctx.seats[i]
		local ang = (i - 1) * (2 * math.pi / n)
		local dir = Vector3.new(math.sin(ang), 0, -math.cos(ang))
		local ringPos = origin + dir * 84
		local spawnPos = origin + dir * 76
		local spawnCF = CFrame.lookAt(spawnPos + Vector3.new(0, 3.5, 0), origin + Vector3.new(0, 3.5, 0))

		-- Floor drop-off ring (SmoothPlastic so TameNeon doesn't wash it).
		self:_cyl(23, 0.14, CFrame.new(ringPos - Vector3.new(0, 0.02, 0)), seat.color:Lerp(Color3.new(1, 1, 1), 0.25), Enum.Material.SmoothPlastic, false)
		self:_cyl(17.5, 0.2, CFrame.new(ringPos - Vector3.new(0, 0.01, 0)), C3(35, 40, 62), Enum.Material.SmoothPlastic, false)
		self:_cyl(16.5, 0.24, CFrame.new(ringPos), seat.color, Enum.Material.SmoothPlastic, false)

		-- Sleigh body sits just outside the ring so players walk into the ring freely.
		local sleighPos = origin + dir * 95
		local facing = CFrame.lookAt(sleighPos, origin)
		local sm = Instance.new("Model")
		sm.Name = "StashSleigh_" .. i
		sm.Parent = self.stashFolder
		local function sp(sx, sy, sz, ox, oy, oz, col, mat)
			return self:_modelPart(sm, Vector3.new(sx, sy, sz), facing * CFrame.new(ox, oy, oz), col, mat)
		end
		sp(8, 3.4, 13, 0, 2.2, 0, seat.color)
		sp(8.5, 0.5, 13.5, 0, 4.0, 0, GOLD, Enum.Material.Metal)
		sp(8, 5.5, 1.0, 0, 5.2, 6, seat.color)
		sp(8.5, 0.5, 1.2, 0, 8.1, 6, GOLD, Enum.Material.Metal)
		for _, side in ipairs({ -1, 1 }) do
			sp(0.6, 0.6, 15, side * 4.0, 0.4, 0, C3(160, 110, 60), Enum.Material.Metal)
			sp(0.6, 2.2, 0.6, side * 4.0, 1.2, -3, C3(160, 110, 60), Enum.Material.Metal)
		end
		-- Stack of banked loot visuals inside sleigh (appears as banked score grows).
		local lootBoxes = {}
		for g = 1, 6 do
			local gx = ((g - 1) % 2 == 0) and -1.8 or 1.8
			local gz = math.floor((g - 1) / 2) * 3.2 - 3
			local gm = self:_makeGift(self.stashFolder, 0.9, GIFT_PALETTE[((g + i) % #GIFT_PALETTE) + 1], SNOW)
			gm:PivotTo(facing * CFrame.new(gx, 3.4, gz))
			gm.Name = "LootBox_" .. g
			gm.Parent = sm
			for _, d in ipairs(gm:GetDescendants()) do
				if d:IsA("BasePart") then
					d.Transparency = 1
				end
			end
			table.insert(lootBoxes, { model = gm, shown = false })
		end

			-- Soft colored light beam high above each sleigh = super easy to spot home.
		-- (Cylinder height = X; UP_CYL stands it upright.)
		self:_cyl(1.4, 44, facing * CFrame.new(0, 2, 4), seat.color, Enum.Material.Neon, false).Transparency = 0.78

		-- Sign above sleigh with live banked score.
		local signAnchor = self:_part(Vector3.one, facing * CFrame.new(0, 12, 2), Color3.new(1, 1, 1), nil, { Transparency = 1 })
		local bb = Instance.new("BillboardGui")
		bb.Size = UDim2.fromOffset(250, 66)
		bb.StudsOffset = Vector3.new(0, 2, 0)
		bb.MaxDistance = 230
		bb.LightInfluence = 0
		bb.Parent = signAnchor
		local l1 = Instance.new("TextLabel")
		l1.BackgroundTransparency = 1
		l1.Size = UDim2.new(1, 0, 0.52, 0)
		l1.Text = seat.name .. "'s SLEIGH"
		l1.Font = Enum.Font.FredokaOne
		l1.TextScaled = true
		l1.TextColor3 = seat.color:Lerp(Color3.new(1, 1, 1), 0.45)
		l1.TextStrokeTransparency = 0.2
		l1.Parent = bb
		local l2 = Instance.new("TextLabel")
		l2.BackgroundTransparency = 1
		l2.Position = UDim2.new(0, 0, 0.5, 0)
		l2.Size = UDim2.new(1, 0, 0.5, 0)
		l2.Text = "🏠 0 banked"
		l2.Font = Enum.Font.FredokaOne
		l2.TextScaled = true
		l2.TextColor3 = GOLD
		l2.TextStrokeTransparency = 0.2
		l2.Parent = bb

		self.stashes[i] = { pos = ringPos, spawnCF = spawnCF, signLabel = l2, lastBankedText = "🏠 0 banked", lootBoxes = lootBoxes, lastShownLoot = 0 }
	end
end

-- Sack visual (welded to torso, massless, non-collide) & nameplate tag -------

function Game:_weldLocal(parentModel: Model, torso: BasePart, size: Vector3, offsetCF: CFrame, color: Color3, shape: Enum.PartType?): Part
	local p = Instance.new("Part")
	p.Anchored = false
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Massless = true
	p.Color = color
	p.Material = Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	if shape then
		p.Shape = shape
	end
	p.Size = size
	p.CFrame = torso.CFrame * offsetCF
	local w = Instance.new("WeldConstraint")
	w.Part0 = torso
	w.Part1 = p
	w.Parent = p
	p.Parent = parentModel
	return p
end

function Game:_clearSackVisual(a)
	if a.sackModel and a.sackModel.Parent then
		a.sackModel:Destroy()
	end
	a.sackModel = nil
	a.miniBoxes = {}
	if a.tagGui and a.tagGui.Parent then
		a.tagGui:Destroy()
	end
	a.tagGui = nil
	a.tagLabel = nil
end

function Game:_attachSackVisual(a)
	self:_clearSackVisual(a)
	local char = self:_charOf(a)
	if not char then
		return
	end
	local torso = char:FindFirstChild("UpperTorso") or char:FindFirstChild("Torso")
	local head = char:FindFirstChild("Head")
	if not (torso and torso:IsA("BasePart")) then
		return
	end

	local m = Instance.new("Model")
	m.Name = "HeistSack"
	-- Sack bag on back (+Z is behind a character) + seat-coloured trim.
	self:_weldLocal(m, torso, Vector3.new(3.1, 3.0, 2.5), CFrame.new(0, 0.3, 1.65), C3(145, 32, 42), Enum.PartType.Ball)
	-- Cylinder height is along X, so Size.X = band thickness (0.5) for a flat collar.
	self:_weldLocal(m, torso, Vector3.new(0.5, 2.2, 2.2), CFrame.new(0, 1.7, 1.65) * UP_CYL, a.color, Enum.PartType.Cylinder)
	-- Pyramid of 5 mini gift boxes that appear as sack fills.
	local offsets = {
		Vector3.new(-0.62, 2.4, 1.65), Vector3.new(0.62, 2.4, 1.65),
		Vector3.new(-0.58, 3.5, 1.65), Vector3.new(0.58, 3.5, 1.65),
		Vector3.new(0, 4.6, 1.65),
	}
	local thresholds = { 1, 4, 7, 10, 13 }
	for i = 1, 5 do
		local off = offsets[i]
		local col = GIFT_PALETTE[(i + a.seat) % #GIFT_PALETTE + 1]
		local b = self:_weldLocal(m, torso, Vector3.new(1.15, 1.15, 1.15), CFrame.new(off), col)
		local r = self:_weldLocal(m, torso, Vector3.new(1.2, 1.2, 0.3), CFrame.new(off), SNOW)
		table.insert(a.miniBoxes, { main = b, ribbon = r, at = thresholds[i] })
	end
	m.Parent = char
	a.sackModel = m
	a.sackLastCount = -1

	-- Overhead tag showing name + sack load (banked score shown on sleigh signs & HUD).
	if head and head:IsA("BasePart") then
		local bb = Instance.new("BillboardGui")
		bb.Name = "HeistTag"
		bb.Size = UDim2.fromOffset(220, 40)
		bb.StudsOffset = Vector3.new(0, 2.7, 0)
		bb.MaxDistance = 125
		bb.LightInfluence = 0
		bb.Parent = head
		local l = Instance.new("TextLabel")
		l.BackgroundTransparency = 1
		l.Size = UDim2.fromScale(1, 1)
		l.Font = Enum.Font.FredokaOne
		l.TextSize = 18
		l.TextColor3 = a.color:Lerp(Color3.new(1, 1, 1), 0.6)
		l.TextStrokeTransparency = 0.2
		l.Parent = bb
		a.tagGui = bb
		a.tagLabel = l
	end
	self:_updateSackVisual(a, true)
end

function Game:_updateSackVisual(a, force: boolean?)
	if a.sackLastCount == a.carried and not force then
		return
	end
	a.sackLastCount = a.carried
	for _, mb in ipairs(a.miniBoxes or {}) do
		local on = a.carried >= mb.at
		mb.main.Transparency = on and 0 or 1
		mb.ribbon.Transparency = on and 0 or 1
	end
end

function Game:_refreshTag(a, leaderSeat: number?)
	if not a.tagLabel then
		return
	end
	local crown = (leaderSeat and a.seat == leaderSeat) and "👑 " or ""
	local shortName = tostring(a.name or "Player")
	local okLen, charCount = pcall(utf8.len, shortName)
	if okLen and type(charCount) == "number" and charCount > 13 then
		local okOff, bytePos = pcall(utf8.offset, shortName, 14)
		if okOff and bytePos then
			shortName = shortName:sub(1, bytePos - 1)
		end
	end
	local txt = crown .. shortName .. "  🎒" .. a.carried
	if txt ~= a.tagLastText then
		a.tagLastText = txt
		a.tagLabel.Text = txt
	end
end

-- Bots & agents --------------------------------------------------------------

function Game:_fallbackRig(color: Color3): Model
	local m = Instance.new("Model")
	local function bp(name: string, size: Vector3, offset: Vector3, col: Color3): Part
		local p = Instance.new("Part")
		p.Name = name
		p.Size = size
		p.Color = col
		p.CanCollide = false
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		p.CFrame = CFrame.new(offset)
		p.Parent = m
		return p
	end
	local hrp = bp("HumanoidRootPart", Vector3.new(2, 2, 1), Vector3.new(0, 3, 0), color)
	hrp.Transparency = 1
	hrp.CanCollide = true
	local parts = {
		bp("UpperTorso", Vector3.new(2, 2, 1), Vector3.new(0, 3.2, 0), color),
		bp("Head", Vector3.new(1.2, 1.2, 1.2), Vector3.new(0, 4.8, 0), C3(255, 205, 170)),
		bp("LeftLowerLeg", Vector3.new(0.9, 2, 0.9), Vector3.new(-0.5, 1, 0), C3(60, 60, 70)),
		bp("RightLowerLeg", Vector3.new(0.9, 2, 0.9), Vector3.new(0.5, 1, 0), C3(60, 60, 70)),
	}
	for _, p in ipairs(parts) do
		local wc = Instance.new("WeldConstraint")
		wc.Part0 = hrp
		wc.Part1 = p
		wc.Parent = p
		p.Massless = true
	end
	local hum = Instance.new("Humanoid")
	hum.RigType = Enum.HumanoidRigType.R15
	hum.HipHeight = 2
	hum.Parent = m
	m.PrimaryPart = hrp
	return m
end

function Game:_spawnBotRig(a, cf: CFrame)
	if a.botModel and a.botModel.Parent then
		a.botModel:Destroy()
	end
	a.botModel = nil
	local model: Model? = nil
	local ok, res = pcall(function()
		local desc = Instance.new("HumanoidDescription")
		local skins = { C3(255, 205, 170), C3(234, 184, 146), C3(190, 140, 100), C3(120, 80, 55) }
		local skin = skins[self.rng:NextInteger(1, #skins)]
		desc.HeadColor = skin
		desc.LeftArmColor = skin
		desc.RightArmColor = skin
		desc.TorsoColor = a.color
		desc.LeftLegColor = C3(40, 48, 68)
		desc.RightLegColor = C3(40, 48, 68)
		return Players:CreateHumanoidModelFromDescription(desc, Enum.HumanoidRigType.R15)
	end)
	if ok and typeof(res) == "Instance" and res:IsA("Model") then
		model = res
	else
		model = self:_fallbackRig(a.color)
	end
	if self.destroyed then
		(model :: Model):Destroy()
		return
	end
	local m = model :: Model
	m.Name = "HeistBot_" .. a.seat
	m:SetAttribute("SeatIndex", a.seat)
	local hum = m:FindFirstChildOfClass("Humanoid")
	if hum then
		hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
		hum.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
		hum.BreakJointsOnDeath = false
		hum.WalkSpeed = a.botSpeed or 16.5
		hum.UseJumpPower = true
		hum.JumpPower = 50
	end
	m:PivotTo(cf)
	m.Parent = self.rigFolder
	a.botModel = m
	a.botPath = nil
	pcall(function()
		a.botPath = PathfindingService:CreatePath({ AgentRadius = 3, AgentHeight = 6, AgentCanJump = false })
	end)

	-- Bandit beanie + eye mask (original thief look, seat-coloured).
	local head = m:FindFirstChild("Head")
	if head and head:IsA("BasePart") then
		local hatM = Instance.new("Model")
		hatM.Name = "ThiefHat"
		self:_weldLocal(hatM, head, Vector3.new(1.55, 0.9, 1.55), CFrame.new(0, 0.65, 0), a.color)
		self:_weldLocal(hatM, head, Vector3.new(0.55, 0.55, 0.55), CFrame.new(0, 1.25, 0), SNOW, Enum.PartType.Ball)
		self:_weldLocal(hatM, head, Vector3.new(1.5, 0.45, 0.25), CFrame.new(0, 0.08, -0.74), Color3.fromRGB(28, 26, 34))
		hatM.Parent = m
	end
	self:_attachSackVisual(a)
end

function Game:_setupAgents()
	self.agents = {}
	local ctx = self.ctx
	for i, s in ipairs(ctx.seats) do
		local st = self.stashes[i]
		local a = {
			seat = i,
			name = s.name,
			color = s.color,
			isBot = s.isBot or not s.player,
			player = s.player,
			banked = 0,
			carried = 0,
			stolen = 0,
			collected = 0,
			nextStealAt = 0,
			nextRaidAt = 0,
			nextBankAt = 0,
			shieldUntil = 0,
			raidShieldUntil = 0,
			dashReadyAt = 0,
			wantedUntil = 0,
			botSpeed = 16 + self.rng:NextNumber(0, 1.8),
			lastPos = st.pos,
			lastSafePos = st.pos + Vector3.new(0, 3.5, 0),
			bot = {
				wps = {},
				wi = 1,
				planAt = 0,
				planning = false,
				planToken = 0,
				plannedGoal = nil,
				target = nil,
				thinkAt = 0,
				stuckRef = st.pos,
				stuckT = 0,
				nudgeUntil = 0,
				nudgePos = nil,
				depositAt = self.rng:NextInteger(7, 12),
				aggression = self.rng:NextNumber(0.35, 0.75),
				lastRaidBot = -999,
			},
		}
		self.agents[i] = a

		if a.player and not a.isBot then
			ctx.teleport(i, st.spawnCF)
			ctx.setMovement(i, false)
			self:_attachSackVisual(a)
			local plr = a.player
			table.insert(self.conns, plr.CharacterAdded:Connect(function()
				task.wait(0.6)
				if self.destroyed or self.finished or a.player ~= plr then
					return
				end
				local cf = a.lastSafePos or (st.pos + Vector3.new(0, 3.5, 0))
				self.ctx.teleport(a.seat, CFrame.new(cf))
				if self.phase == "play" then
					self.ctx.setMovement(a.seat, true)
					local hum = self:_humanoid(a)
					if hum then
						hum.WalkSpeed = R.BASE_WALK_SPEED
						hum.UseJumpPower = true
						hum.JumpPower = 50
					end
				else
					self.ctx.setMovement(a.seat, false)
				end
				self:_attachSackVisual(a)
			end))
		else
			self:_spawnBotRig(a, CFrame.new(st.pos + Vector3.new(0, 3.5, 0)))
		end
	end
end

-- FX helpers -----------------------------------------------------------------

function Game:_sound(pos: Vector3, id: string, volume: number?, maxDist: number?)
	local p = self:_part(Vector3.one, CFrame.new(pos), Color3.new(1, 1, 1), nil, { Transparency = 1, CanCollide = false, CanQuery = false, Parent = self.fxFolder })
	local s = Instance.new("Sound")
	s.SoundId = id
	s.Volume = volume or 0.5
	s.RollOffMaxDistance = maxDist or 140
	s.Parent = p
	s:Play()
	Debris:AddItem(p, 5)
end

function Game:_floatText(pos: Vector3, text: string, color: Color3, seconds: number?)
	local dur = seconds or 1.4
	local anchor = self:_part(Vector3.one, CFrame.new(pos), color, nil, { Transparency = 1, CanCollide = false, CanQuery = false, Parent = self.fxFolder })
	local bb = Instance.new("BillboardGui")
	bb.Size = UDim2.fromOffset(230, 46)
	bb.AlwaysOnTop = true
	bb.LightInfluence = 0
	bb.MaxDistance = 180
	bb.StudsOffset = Vector3.new(0, 2, 0)
	bb.Parent = anchor
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Size = UDim2.fromScale(1, 1)
	l.Text = text
	l.TextScaled = true
	l.Font = Enum.Font.FredokaOne
	l.TextColor3 = color
	l.TextStrokeTransparency = 0.2
	l.Parent = bb
	TweenService:Create(bb, TweenInfo.new(dur, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { StudsOffset = Vector3.new(0, 9, 0) }):Play()
	task.delay(dur * 0.55, function()
		if l.Parent then
			TweenService:Create(l, TweenInfo.new(dur * 0.45), { TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
		end
	end)
	Debris:AddItem(anchor, dur + 0.2)
end

function Game:_burst(pos: Vector3, color: Color3, count: number)
	local p = self:_part(Vector3.one, CFrame.new(pos), color, nil, { Transparency = 1, CanCollide = false, CanQuery = false, Parent = self.fxFolder })
	local pe = Instance.new("ParticleEmitter")
	pe.Enabled = false
	pe.Speed = NumberRange.new(8, 16)
	pe.Lifetime = NumberRange.new(0.45, 0.9)
	pe.SpreadAngle = Vector2.new(180, 180)
	pe.Size = NumberSequence.new(0.75, 0)
	pe.LightEmission = 0.6
	pe.Color = ColorSequence.new(color, Color3.new(1, 1, 1))
	pe.Parent = p
	pe:Emit(count or 24)
	Debris:AddItem(p, 2)
end

-- Push via LinearVelocity (replicates to client-controlled characters cleanly).
function Game:_impulse(a, vel: Vector3, dur: number)
	local root = self:_root(a)
	if not root then
		return
	end
	local att = root:FindFirstChild("RootAttachment") or root:FindFirstChildOfClass("Attachment")
	if not att then
		att = Instance.new("Attachment")
		att.Parent = root
	end
	local lv = Instance.new("LinearVelocity")
	lv.Attachment0 = att :: Attachment
	lv.RelativeTo = Enum.ActuatorRelativeTo.World
	lv.MaxForce = 5e5
	lv.VectorVelocity = vel
	lv.Parent = root
	task.delay(dur, function()
		if lv.Parent then
			lv:Destroy()
		end
	end)
end

-- Presents -------------------------------------------------------------------

function Game:_spawnPresent(isGold: boolean, groundPos: Vector3?, fromSky: boolean?)
	if self.destroyed or self.finished then
		return
	end
	local gp: Vector3
	if groundPos then
		gp = Vector3.new(groundPos.X, self.groundY, groundPos.Z)
	else
		local p = self.spawnPoints[self.rng:NextInteger(1, #self.spawnPoints)]
		gp = Vector3.new(p.X + self.rng:NextNumber(-2, 2), self.groundY, p.Z + self.rng:NextNumber(-2, 2))
	end
	self.nextPresentId += 1
	local id = self.nextPresentId
	local col = isGold and GOLD or GIFT_PALETTE[self.rng:NextInteger(1, #GIFT_PALETTE)]
	local m, box = self:_makeGift(self.presentFolder, isGold and 1.25 or 1, col, isGold and Color3.new(1, 1, 1) or GOLD)
	m.Name = "Present_" .. id
	if isGold then
		box.Material = Enum.Material.Metal
		local beam = self:_modelPart(m, Vector3.new(36, 1.1, 1.1), CFrame.new(0, 20, 0) * UP_CYL, GOLD, Enum.Material.Neon, Enum.PartType.Cylinder)
		beam.Transparency = 0.45
		local l = Instance.new("PointLight")
		l.Color = GOLD
		l.Range = 18
		l.Brightness = 2
		l.Parent = box
	end
	local pe = Instance.new("ParticleEmitter")
	pe.Rate = isGold and 14 or 5
	pe.Speed = NumberRange.new(1, 2.5)
	pe.Lifetime = NumberRange.new(0.7, 1.3)
	pe.Size = NumberSequence.new(0.5, 0)
	pe.LightEmission = 0.8
	pe.Color = ColorSequence.new(isGold and GOLD or Color3.new(1, 1, 1))
	pe.Parent = box

	local chute: any = nil
	local y = gp.Y + 1.4
	if fromSky then
		y = self.groundY + 48
		chute = Instance.new("Model")
		chute.Name = "Chute"
		chute.Parent = m
		local cCol = isGold and GOLD or (self.rng:NextNumber() < 0.5 and RED or Color3.new(1, 1, 1))
		self:_modelPart(chute, Vector3.new(7.5, 3.2, 7.5), CFrame.new(0, 8.2, 0), cCol, Enum.Material.SmoothPlastic, Enum.PartType.Ball)
		for k = 0, 3 do
			local ang = (k / 4) * math.pi * 2 + math.pi / 4
			local ox, oz = math.cos(ang) * 2.5, math.sin(ang) * 2.5
			self:_modelPart(chute, Vector3.new(0.1, 5.2, 0.1), CFrame.new(ox * 0.6, 4.5, oz * 0.6) * CFrame.Angles(oz * 0.06, 0, -ox * 0.06), Color3.new(1, 1, 1))
		end
	end

	m:PivotTo(CFrame.new(gp.X, y, gp.Z))
	local rec = {
		id = id,
		model = m,
		chute = chute,
		x = gp.X,
		z = gp.Z,
		y = y,
		groundY = gp.Y + 1.4,
		value = isGold and 3 or 1,
		isGold = isGold,
		landed = not fromSky,
		phase = self.rng:NextNumber(0, math.pi * 2),
	}
	table.insert(self.presents, rec)
	self.presentById[id] = rec
end

function Game:_removePresent(rec)
	local i = table.find(self.presents, rec)
	if i then
		table.remove(self.presents, i)
	end
	self.presentById[rec.id] = nil
	if rec.model and rec.model.Parent then
		rec.model:Destroy()
	end
end

function Game:_seedInitialPresents()
	for _ = 1, R.MAX_LOOSE do
		self:_spawnPresent(self.rng:NextNumber() < 0.08, nil, false)
	end
end

-- Core mechanics -------------------------------------------------------------

function Game:_trySteal(a, requestedTarget)
	if self.phase ~= "play" or self.finished or self.destroyed then
		return
	end
	local now = os.clock()
	if now < a.nextStealAt then
		return
	end
	local posA = self:_pos(a)
	if not posA then
		return
	end

	-- 1. Sleigh stash raid: standing inside a rival's ring with presents banked.
	local raidable = {}
	for j = 1, #self.stashes do
		local v = self.agents[j]
		if j ~= a.seat and v and v.banked >= 1 and flatDist(posA, self.stashes[j].pos) <= R.BANK_RADIUS + 1 then
			table.insert(raidable, v)
		end
	end
	if #raidable > 0 and now >= a.nextRaidAt then
		-- Prefer requested target's stash if they are one of the raidable ones.
		local victim = raidable[1]
		for _, v in ipairs(raidable) do
			if type(requestedTarget) == "number" and v.seat == requestedTarget then
				victim = v
				break
			end
		end
		if victim.raidShieldUntil > now then
			-- Stash briefly shielded; fall through to pickpocket instead.
		else
			if a.carried >= R.CARRY_CAP then
				a.nextStealAt = now + 0.5
				self.ctx.send(a.seat, "stealFail", { reason = "Sack full — bank your presents at your sleigh first!" })
				return
			end
			local take = math.min(victim.banked, R.STASH_RAID_AMOUNT, R.CARRY_CAP - a.carried)
			victim.banked -= take
			a.carried += take
			a.stolen += take
			a.nextRaidAt = now + R.STASH_RAID_COOLDOWN
			a.nextStealAt = now + R.STEAL_COOLDOWN
			victim.raidShieldUntil = now + R.STASH_RAID_SHIELD
			a.wantedUntil = now + R.WANTED_TIME
			self:_updateSackVisual(a, true)
			self:_updateSackVisual(victim, true)
			local raidPos = self.stashes[victim.seat].pos
			self:_burst(raidPos + Vector3.new(0, 3, 0), GOLD, 36)
			self:_floatText(posA + Vector3.new(0, 4, 0), "+" .. take .. " 🎁 RAID!", GOLD, 1.5)
			self:_sound(raidPos, SND_HIT, 0.9, 160)
			self.ctx.broadcast("stole", { seat = a.seat, victim = victim.seat, amount = take, kind = "stash" })
			self.scoresDirty = true
			return
		end
	end

	-- 2. Pickpocket a rival's sack.
	local candidates = {}
	for _, v in ipairs(self.agents) do
		if v.seat ~= a.seat and v.carried > 0 and now >= v.shieldUntil then
			local pv = self:_pos(v)
			if pv and flatDist(posA, pv) <= R.STEAL_RANGE then
				table.insert(candidates, { v = v, pos = pv, d = flatDist(posA, pv) })
			end
		end
	end
	if #candidates == 0 then
		a.nextStealAt = now + 0.45
		self.ctx.send(a.seat, "stealFail", { reason = "No one close enough to rob — get near a rival carrying presents!" })
		return
	end
	table.sort(candidates, function(x, y)
		return x.d < y.d
	end)
	local chosen = candidates[1]
	if type(requestedTarget) == "number" then
		for _, c in ipairs(candidates) do
			if c.v.seat == requestedTarget then
				chosen = c
				break
			end
		end
	end
	local victim = chosen.v
	if a.carried >= R.CARRY_CAP then
		a.nextStealAt = now + 0.5
		self.ctx.send(a.seat, "stealFail", { reason = "Sack full — bank your presents at your sleigh first!" })
		return
	end

	local amount = self.finalHeist and R.FINAL_STEAL_AMOUNT or R.STEAL_AMOUNT
	local take = math.min(victim.carried, amount, R.CARRY_CAP - a.carried)
	victim.carried -= take
	a.carried += take
	a.stolen += take
	a.nextStealAt = now + R.STEAL_COOLDOWN
	victim.shieldUntil = now + R.STEAL_SHIELD
	self:_updateSackVisual(a, true)
	self:_updateSackVisual(victim, true)

	-- Knockback shove on victim away from thief + snow poof.
	local pv = self:_pos(victim)
	if pv then
		local away = flat(posA - pv)
		local dir = away.Magnitude > 0.05 and away.Unit or Vector3.new(0, 0, 1)
		self:_impulse(victim, dir * 42 + Vector3.new(0, 14, 0), 0.16)
		self:_burst(pv + Vector3.new(0, 2, 0), SNOW, 20)
		self:_floatText(pv + Vector3.new(0, 3.5, 0), "-" .. take .. " 🎁", C3(255, 95, 95), 1.3)
		self:_sound(pv, SND_BAD, 0.75, 95)
	end
	self:_burst(posA + Vector3.new(0, 3, 0), a.color, 14)
	self:_floatText(posA + Vector3.new(0, 4.5, 0), "+" .. take .. " 🎁", C3(120, 255, 150), 1.3)
	self:_sound(posA, SND_SWOOSH, 0.8, 120)
	self.ctx.broadcast("stole", { seat = a.seat, victim = victim.seat, amount = take, kind = "sack" })
	self.scoresDirty = true
end

function Game:_tryDash(a)
	if self.phase ~= "play" or self.finished or self.destroyed then
		return
	end
	local now = os.clock()
	if now < a.dashReadyAt then
		return
	end
	a.dashReadyAt = now + R.DASH_COOLDOWN
	local root = self:_root(a)
	local hum = self:_humanoid(a)
	local dir = Vector3.new(0, 0, -1)
	if hum and hum.MoveDirection.Magnitude > 0.05 then
		dir = flat(hum.MoveDirection).Unit
	elseif root then
		dir = flat(root.CFrame.LookVector).Unit
	end
	if root then
		self:_burst(root.Position - Vector3.new(0, 2, 0), SNOW, 16)
	end
	self:_impulse(a, dir * 62 + Vector3.new(0, 8, 0), 0.2)
	self:_sound(root and root.Position or self.stashes[a.seat].pos, SND_SWOOSH, 0.7, 100)
	self.ctx.send(a.seat, "dashed", { cd = R.DASH_COOLDOWN })
end

function Game:_updateBanks(now: number)
	for _, a in ipairs(self.agents) do
		if a.carried > 0 and now >= a.nextBankAt then
			local p = self:_pos(a)
			if p and flatDist(p, self.stashes[a.seat].pos) <= R.BANK_RADIUS then
				local n = a.carried
				a.banked += n
				a.carried = 0
				a.nextBankAt = now + R.BANK_COOLDOWN
				self:_updateSackVisual(a, true)
				local stPos = self.stashes[a.seat].pos
				self:_burst(stPos + Vector3.new(0, 3, 0), a.color, 26)
				self:_floatText(stPos + Vector3.new(0, 4, 0), "+" .. n .. " BANKED!", GOLD, 1.4)
				self:_sound(stPos, SND_COIN, 0.7, 130)
				self.ctx.send(a.seat, "banked", { n = n, banked = a.banked })
				self.scoresDirty = true
			end
		end
	end
end

function Game:_updatePickups(dt: number, now: number)
	for i = #self.presents, 1, -1 do
		local rec = self.presents[i]
		if not rec.landed then
			rec.y = math.max(rec.groundY, rec.y - 13 * dt)
			rec.model:PivotTo(CFrame.new(rec.x, rec.y, rec.z) * CFrame.Angles(0, now * 1.4 + rec.phase, 0))
			if rec.y <= rec.groundY + 0.05 then
				rec.landed = true
				if rec.chute and rec.chute.Parent then
					rec.chute:Destroy()
				end
			end
		else
			for _, a in ipairs(self.agents) do
				if a.carried < R.CARRY_CAP then
					local p = self:_pos(a)
					if p and flatDist(p, Vector3.new(rec.x, rec.y, rec.z)) <= R.PICKUP_RADIUS and math.abs(p.Y - rec.y) < 8 then
						local take = math.min(rec.value, R.CARRY_CAP - a.carried)
						a.carried += take
						a.collected += take
						self:_updateSackVisual(a, true)
						local pPos = Vector3.new(rec.x, rec.y, rec.z)
						self:_burst(pPos, rec.isGold and GOLD or a.color, rec.isGold and 30 or 14)
						self:_floatText(pPos + Vector3.new(0, 1, 0), rec.isGold and "+3 GOLD!" or "+1 🎁", rec.isGold and GOLD or Color3.new(1, 1, 1), 1.0)
						self:_sound(pPos, rec.isGold and SND_COIN or SND_PICK, 0.5, 90)
						self:_removePresent(rec)
						self.scoresDirty = true
						break
					end
				end
			end
		end
	end
end

-- Bots -----------------------------------------------------------------------

function Game:_botTargetPos(a): Vector3?
	local t = a.bot.target
	if not t then
		return nil
	end
	if t.kind == "present" then
		local rec = self.presentById[t.presentId]
		if not rec or not rec.landed then
			a.bot.target = nil
			return nil
		end
		return Vector3.new(rec.x, self.groundY, rec.z)
	elseif t.kind == "rob" then
		local v = self.agents[t.seat]
		if not v or v.carried <= 0 then
			a.bot.target = nil
			return nil
		end
		local pv = self:_pos(v)
		return pv or t.pos
	end
	return t.pos
end

function Game:_botChoose(a, pos: Vector3, now: number)
	local left = math.max(0, (self.phaseEndClock or now) - now)
	local B = a.bot
	-- 1. Go bank when sack is full enough (or end is near).
	if a.carried >= B.depositAt or (left < 28 and a.carried >= 3) or a.carried >= R.CARRY_CAP then
		B.target = { kind = "bank", pos = self.stashes[a.seat].pos }
		return
	end
	-- 2. Rob a nearby loaded rival.
	if a.carried <= R.CARRY_CAP - 3 and now >= a.nextStealAt and self.rng:NextNumber() < B.aggression then
		local bestV, bestD = nil, 36
		for _, v in ipairs(self.agents) do
			if v.seat ~= a.seat and v.carried >= 4 and now >= v.shieldUntil then
				local pv = self:_pos(v)
				if pv then
					local d = flatDist(pos, pv)
					if d < bestD then
						bestD, bestV = d, v
					end
				end
			end
		end
		if bestV then
			B.target = { kind = "rob", seat = bestV.seat, pos = self:_pos(bestV) }
			return
		end
	end
	-- 3. Occasionally sneak in to raid a rich sleigh stash.
	if a.carried <= R.CARRY_CAP - 6 and now >= a.nextRaidAt and now - B.lastRaidBot > 28 and self.rng:NextNumber() < 0.14 then
		local bestS, bestD = nil, 55
		for j = 1, #self.stashes do
			local v = self.agents[j]
			if j ~= a.seat and v and v.banked >= 14 and now >= v.raidShieldUntil then
				local d = flatDist(pos, self.stashes[j].pos)
				if d < bestD then
					bestD, bestS = d, j
				end
			end
		end
		if bestS then
			B.target = { kind = "raid", seat = bestS, pos = self.stashes[bestS].pos }
			B.lastRaidBot = now
			return
		end
	end
	-- 4. Hunt loose presents (prefer gold + closer).
	local bestRec, bestScore = nil, math.huge
	for _, rec in ipairs(self.presents) do
		if rec.landed then
			local d = Vector3.new(pos.X - rec.x, 0, pos.Z - rec.z).Magnitude
			local score = d - (rec.isGold and 24 or 0) + self.rng:NextNumber(0, 12)
			if score < bestScore then
				bestScore, bestRec = score, rec
			end
		end
	end
	if bestRec then
		B.target = { kind = "present", presentId = bestRec.id, pos = Vector3.new(bestRec.x, self.groundY, bestRec.z) }
	else
		-- Nothing loose right now (air drop incoming): patrol around inner ring.
		local ang = self.rng:NextNumber(0, math.pi * 2)
		B.target = { kind = "roam", pos = self:_w(math.cos(ang) * 34, 0, math.sin(ang) * 34) }
	end
end

function Game:_planBotPath(a, target: Vector3)
	local B = a.bot
	if B.planning or not a.botPath then
		return
	end
	local now = os.clock()
	if now < B.planAt then
		return
	end
	B.planning = true
	B.planAt = now + 1.6
	B.plannedGoal = target
	local token = B.planToken + 1
	B.planToken = token
	local pathObj = a.botPath
	local from = Vector3.new(target.X, self.groundY + 3, target.Z)
	task.spawn(function()
		local ok = pcall(function()
			pathObj:ComputeAsync(a.lastPos, from)
		end)
		local wps = {}
		if ok and pathObj.Status == Enum.PathStatus.Success then
			for _, wp in ipairs(pathObj:GetWaypoints()) do
				table.insert(wps, wp.Position)
			end
		end
		if not self.destroyed and not self.finished and a.isBot and B.planToken == token then
			B.wps = wps
			B.wi = math.min(2, #wps)
		end
		B.planning = false
	end)
end

function Game:_botStep(a, now: number)
	if self.phase ~= "play" or self.finished or self.destroyed or not a.isBot then
		return
	end
	local hum = self:_humanoid(a)
	if not hum then
		return
	end
	if hum.Health <= 0 then
		hum.Health = hum.MaxHealth
	end
	local root = self:_root(a)
	if not root then
		return
	end
	local pos = root.Position
	a.lastPos = pos

	-- Keep bot speed stable.
	hum.WalkSpeed = a.botSpeed

	local B = a.bot
	if now >= B.thinkAt or not B.target then
		B.thinkAt = now + 0.45
		-- Validate current target is still worth chasing.
		local tp = self:_botTargetPos(a)
		local keep = false
		if B.target and tp then
			if B.target.kind == "bank" and a.carried > 0 then
				keep = true
			elseif B.target.kind == "rob" then
				keep = flatDist(pos, tp) < 48
			elseif B.target.kind == "raid" then
				local v = self.agents[B.target.seat]
				keep = v ~= nil and v.banked > 0 and flatDist(pos, tp) < 60
			else
				keep = true
			end
		end
		if not keep then
			self:_botChoose(a, pos, now)
		end
	end

	local target = self:_botTargetPos(a)
	if not target then
		self:_botChoose(a, pos, now)
		target = self:_botTargetPos(a)
	end
	if not target then
		hum:MoveTo(pos)
		return
	end

	local dGoal = flatDist(pos, target)
	-- Contextual actions.
	if B.target then
		if B.target.kind == "rob" and dGoal <= R.STEAL_RANGE * 0.82 then
			self:_trySteal(a, B.target.seat)
		elseif B.target.kind == "raid" and dGoal <= R.BANK_RADIUS * 0.7 then
			self:_trySteal(a, B.target.seat)
			B.target = nil
			return
		end
	end

	-- Opportunistic dash when escaping with loot or chasing close target.
	if now >= a.dashReadyAt and (a.carried >= 8 and dGoal > 22) and self.rng:NextNumber() < 0.03 then
		self:_tryDash(a)
	end

	-- Stuck check every 1.2s.
	if now - B.stuckT > 1.2 then
		if dGoal > 6 and flatDist(pos, B.stuckRef) < 1.8 then
			hum.Jump = true
			B.wps = {}
			B.planAt = 0
			B.nudgeUntil = now + 0.7
			B.nudgePos = pos + Vector3.new(self.rng:NextNumber(-10, 10), 0, self.rng:NextNumber(-10, 10))
		end
		B.stuckRef = pos
		B.stuckT = now
	end

	local moveGoal = target
	if B.nudgeUntil > now and B.nudgePos then
		moveGoal = B.nudgePos
	elseif dGoal > 16 then
		-- Use pathfinding waypoints for longer trips.
		if #B.wps == 0 or not B.plannedGoal or (flat(B.plannedGoal - target)).Magnitude > 11 then
			self:_planBotPath(a, target)
		end
		local wp = B.wps[B.wi]
		while wp and flatDist(pos, wp) < 4 and B.wi < #B.wps do
			B.wi += 1
			wp = B.wps[B.wi]
		end
		if wp then
			moveGoal = Vector3.new(wp.X, self.groundY + 3, wp.Z)
		end
	end

	-- Smooth MoveTo updates (avoid restarting path every tick; beat 8s timeout).
	if not B.lastMoveGoal or (flat(B.lastMoveGoal - moveGoal)).Magnitude > 1.8 or now - (B.lastMoveAt or 0) > 0.8 then
		B.lastMoveGoal = moveGoal
		B.lastMoveAt = now
		hum:MoveTo(moveGoal)
	end
end

-- Match loop & lifecycle -----------------------------------------------------

function Game:_broadcastScores(force: boolean?)
	local now = os.clock()
	if not force and (not self.scoresDirty) and now - self.lastSync < 0.5 then
		return
	end
	if not force and now - self.lastSync < 0.25 then
		return
	end
	self.lastSync = now
	self.scoresDirty = false

	local n = #self.agents
	local banked, carried, wanted = {}, {}, {}
	local bestSeat, bestBank = 0, -1
	for i = 1, n do
		local a = self.agents[i]
		banked[i] = a.banked
		carried[i] = a.carried
		wanted[i] = a.wantedUntil > now and true or false
		if a.banked > bestBank then
			bestBank = a.banked
			bestSeat = a.seat
		end
	end

	local leader = (bestBank > 0) and bestSeat or 0
	self.leaderSeat = leader
	for _, a in ipairs(self.agents) do
		self:_refreshTag(a, leader)
		local st = self.stashes[a.seat]
		local txt = "🏠 " .. a.banked .. " banked"
		if st and st.signLabel and txt ~= st.lastBankedText then
			st.lastBankedText = txt
			st.signLabel.Text = txt
		end
		if st and st.lootBoxes then
			local shown = a.banked > 0 and math.min(#st.lootBoxes, math.ceil(a.banked / 3)) or 0
			if shown ~= st.lastShownLoot then
				st.lastShownLoot = shown
				for idx, box in ipairs(st.lootBoxes) do
					local vis = idx <= shown
					for _, d in ipairs(box.model:GetDescendants()) do
						if d:IsA("BasePart") then
							d.Transparency = vis and 0 or 1
						end
					end
				end
			end
		end
	end

	local left = self.phase == "play" and math.max(0, (self.phaseEndClock or now) - now) or 0
	self.ctx.broadcast("sync", { left = left, banked = banked, carried = carried, wanted = wanted, leader = leader, final = self.finalHeist })
end

function Game:_restoreHumans()
	for _, a in ipairs(self.agents) do
		self:_clearSackVisual(a)
		if a.player and not a.isBot then
			local root = self:_root(a)
			if root then
				root.Anchored = false
			end
			pcall(function()
				self.ctx.setMovement(a.seat, true)
			end)
			local hum = self:_humanoid(a)
			if hum then
				hum.WalkSpeed = 16
				hum.UseJumpPower = true
				hum.JumpPower = 50
				hum.PlatformStand = false
				hum.Sit = false
			end
		end
	end
end

function Game:_finish(reason: string)
	if self.finished or self.destroyed then
		return
	end
	self.finished = true
	self.phase = "over"

	local sorted = {}
	for _, a in ipairs(self.agents) do
		local hum = a.isBot and self:_humanoid(a) or nil
		if hum then
			hum:MoveTo(self:_pos(a) or self.stashes[a.seat].pos)
		end
		table.insert(sorted, a)
	end
	table.sort(sorted, function(x, y)
		if x.banked ~= y.banked then
			return x.banked > y.banked
		end
		if x.stolen ~= y.stolen then
			return x.stolen > y.stolen
		end
		if x.collected ~= y.collected then
			return x.collected > y.collected
		end
		return x.seat < y.seat
	end)
	local ranking, standings = {}, {}
	for _, a in ipairs(sorted) do
		table.insert(ranking, a.seat)
		table.insert(standings, { seat = a.seat, banked = a.banked, stolen = a.stolen })
	end

	self:_restoreHumans()

	local winner = sorted[1]
	local wPos = self:_pos(winner) or self.stashes[winner.seat].pos
	self:_burst(wPos + Vector3.new(0, 4, 0), GOLD, 80)
	self:_burst(wPos + Vector3.new(0, 8, 0), winner.color, 60)
	self:_sound(wPos, SND_WIN, 1, 400)
	self:_floatText(wPos + Vector3.new(0, 6, 0), "🏆 " .. winner.name .. " WINS!", GOLD, 3.2)
	self.ctx.broadcast("result", { winnerSeat = winner.seat, standings = standings, reason = reason or "time" })

	task.delay(R.END_SHOW_TIME, function()
		if not self.destroyed then
			self.ctx.finish(ranking)
		end
	end)
end

function Game:_runMatch()
	local ctx = self.ctx
	-- Intro: 5 s to see your sleigh and scope out the village.
	self.phase = "intro"
	local stashList = {}
	for i = 1, #self.stashes do
		table.insert(stashList, { seat = i, pos = self.stashes[i].pos })
	end
	ctx.broadcast("setup", {
		playTime = R.PLAY_TIME,
		introTime = R.INTRO_TIME,
		carryCap = R.CARRY_CAP,
		stashes = stashList,
	})
	ctx.broadcast("phase", { phase = "intro", left = R.INTRO_TIME })
	task.wait(R.INTRO_TIME)
	if self.destroyed or self.finished then
		return
	end

	-- Go!
	self.phase = "play"
	self.phaseEndClock = os.clock() + R.PLAY_TIME
	for _, a in ipairs(self.agents) do
		if a.player and not a.isBot then
			ctx.setMovement(a.seat, true)
			local hum = self:_humanoid(a)
			if hum then
				hum.WalkSpeed = R.BASE_WALK_SPEED
				hum.UseJumpPower = true
				hum.JumpPower = 50
			end
		end
	end
	ctx.broadcast("phase", { phase = "play", left = R.PLAY_TIME })
	self:_broadcastScores(true)

	-- Central loop: pickups, banking, spawns, bots, HUD sync.
	local accBot = 0
	local accSpawn = 0
	while not self.destroyed and not self.finished do
		local dt = task.wait(0.2)
		if self.destroyed or self.finished then
			return
		end
		local now = os.clock()
		local left = self.phaseEndClock - now
		if left <= 0 then
			break
		end

		-- Events by time left.
		if not self.aired and left <= R.AIRDROP_AT then
			self.aired = true
			ctx.broadcast("airdrop", { count = 14 })
			ctx.broadcast("banner", { text = "🎁 PRESENT AIR DROP!", color = GOLD })
			for i = 1, 14 do
				task.delay((i - 1) * 0.35, function()
					if not self.destroyed and not self.finished then
						local ang = self.rng:NextNumber(0, math.pi * 2)
						local r = self.rng:NextNumber(8, 58)
						self:_spawnPresent(i <= 3 or self.rng:NextNumber() < 0.2, self:_w(math.cos(ang) * r, 0, math.sin(ang) * r), true)
					end
				end)
			end
		end
		if not self.minuteWarned and left <= 60 then
			self.minuteWarned = true
			ctx.broadcast("banner", { text = "⏰ ONE MINUTE LEFT!", color = C3(255, 180, 60) })
			self:_sound(self.originPos + Vector3.new(0, 10, 0), SND_CLICK, 0.8, 500)
		end
		if not self.finalHeist and left <= R.FINAL_AT then
			self.finalHeist = true
			ctx.broadcast("final", { left = left })
			ctx.broadcast("banner", { text = "🔥 FINAL HEIST — DOUBLE STEALS!", color = C3(255, 90, 60) })
			for _ = 1, 5 do
				local ang = self.rng:NextNumber(0, math.pi * 2)
				local r = self.rng:NextNumber(12, 48)
				self:_spawnPresent(true, self:_w(math.cos(ang) * r, 0, math.sin(ang) * r), true)
			end
		end

		self:_updatePickups(dt, now)
		self:_updateBanks(now)

		-- Trickle spawns keep the village stocked.
		accSpawn += dt
		local targetCount = self.finalHeist and (R.MAX_LOOSE + 12) or R.MAX_LOOSE
		local interval = self.finalHeist and 0.28 or 0.65
		if accSpawn >= interval then
			accSpawn = 0
			local landedCount = 0
			for _, p in ipairs(self.presents) do
				if p.landed then
					landedCount += 1
				end
			end
			if landedCount < targetCount then
				self:_spawnPresent(self.finalHeist and self.rng:NextNumber() < 0.22 or self.rng:NextNumber() < 0.07, nil, true)
			end
		end

		-- Bots think/step at ~5 Hz.
		accBot += dt
		if accBot >= 0.2 then
			accBot = 0
			for _, a in ipairs(self.agents) do
				if a.isBot then
					local ok, err = pcall(function()
						self:_botStep(a, now)
					end)
					if not ok then
						warn("[PresentHeist] bot step error", err)
					end
				end
			end
		end

		self:_broadcastScores(false)
	end

	self:_finish("time")
end

-- Contract -------------------------------------------------------------------

function Game:Start()
	if self.destroyed or self.finished then
		return
	end
	task.spawn(function()
		local ok, err = pcall(function()
			self:_runMatch()
		end)
		if not ok then
			warn("[PresentHeist] match loop error:", err)
			if not self.destroyed and not self.finished then
				self:_finish("error")
			end
		end
	end)
	task.delay(R.MATCH_CAP, function()
		if not self.destroyed and not self.finished then
			self:_finish("cap")
		end
	end)
end

function Game:OnAction(player: Player, seatIndex: number, action: any, data: any)
	if self.destroyed or self.finished or type(action) ~= "string" then
		return
	end
	local a = self.agents[seatIndex]
	if not a or a.player ~= player or a.isBot then
		return
	end
	if action == "steal" then
		local target = type(data) == "table" and data.target or nil
		if type(target) ~= "number" then
			target = nil
		end
		self:_trySteal(a, target)
	elseif action == "dash" then
		self:_tryDash(a)
	end
end

function Game:OnPlayerLeft(player: Player, seatIndex: number)
	local a = self.agents[seatIndex]
	if not a then
		return
	end
	local char = player.Character
	local r = char and char:FindFirstChild("HumanoidRootPart")
	local leavePos = (r and r:IsA("BasePart")) and Vector3.new(r.Position.X, self.groundY + 3.5, r.Position.Z) or a.lastSafePos
	self:_clearSackVisual(a)
	if char then
		for _, d in ipairs(char:GetChildren()) do
			if d.Name == "HeistSack" or d.Name == "HeistTag" then
				d:Destroy()
			end
		end
	end
	a.player = nil
	a.isBot = true
	if self.destroyed or self.finished then
		return
	end
	self:_spawnBotRig(a, CFrame.new(leavePos or (self.stashes[seatIndex].pos + Vector3.new(0, 3.5, 0))))
	self.ctx.broadcast("toast", { text = a.name .. " left — a bot thief took over their sack!", kind = "info" })
	self.scoresDirty = true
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
	self:_restoreHumans()
	for _, a in ipairs(self.agents or {}) do
		if a.botModel and a.botModel.Parent then
			a.botModel:Destroy()
		end
		a.botModel = nil
	end
end

return Game
