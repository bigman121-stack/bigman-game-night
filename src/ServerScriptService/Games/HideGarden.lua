-- Hide & Seek Garden — server module (authoritative).
--
-- One seeker hunts hiders disguised as garden props in a walled garden
-- (lawns, hedge maze, fountain, greenhouse, sheds). Flow:
--   intro (frozen) -> hide (seeker blindfolded + locked in the potting shed,
--   hiders pick a prop) -> seek (3 min; the last 20 s are the FINAL CHASE)
-- Hiders win if anyone survives the timer; the seeker wins by finding all.
--
-- Secrecy: hider positions are only ever sent to the seeker inside a ping
-- ("blips", fuzzed). Disguised humans have every visible bit of their
-- character hidden server-side and wear a welded prop that looks exactly like
-- the decoy props scattered around the garden.

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local Debris = game:GetService("Debris")
local PathfindingService = game:GetService("PathfindingService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local R = require(Shared:WaitForChild("Rules"):WaitForChild("HideGardenRules"))

local Game = {}
Game.__index = Game

local C3 = Color3.fromRGB
local UP_CYL = CFrame.Angles(0, 0, math.pi / 2) -- turns a Cylinder part upright

local SND_PING = "rbxasset://sounds/electronicpingshort.wav"
local SND_POP = "rbxasset://sounds/swoosh.wav"
local SND_BAD = "rbxasset://sounds/uuhhh.mp3"
local SND_WIN = "rbxasset://sounds/victory.wav"
local SND_DOOR = "rbxasset://sounds/clickfast.wav"

local FLOWER_COLORS = { C3(255, 105, 180), C3(255, 214, 10), C3(230, 57, 70), C3(155, 89, 182), C3(255, 255, 255), C3(255, 140, 0) }
local GNOME_SHIRTS = { C3(52, 120, 219), C3(46, 160, 90), C3(150, 70, 190), C3(220, 120, 40) }
local CAN_COLORS = { C3(80, 150, 110), C3(60, 140, 170), C3(170, 175, 180), C3(200, 70, 60) }
local BARROW_COLORS = { C3(200, 50, 50), C3(40, 130, 80), C3(50, 100, 190) }
local SKIN = { C3(255, 205, 170), C3(234, 184, 146), C3(190, 140, 100), C3(120, 80, 55) }

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function flatDist(a: Vector3, b: Vector3): number
	return (flat(a) - flat(b)).Magnitude
end

local function validVec(v: any): boolean
	if typeof(v) ~= "Vector3" then
		return false
	end
	for _, n in ipairs({ v.X, v.Y, v.Z }) do
		if n ~= n or math.abs(n) > 1e6 then
			return false
		end
	end
	return true
end

-- ---------------------------------------------------------------- setup
function Game.new(ctx)
	local self = setmetatable({}, Game)
	self.ctx = ctx
	self.rng = ctx.rng or Random.new()
	self.destroyed = false
	self.finished = false
	self.conns = {}
	self.phase = "build"
	self.phaseEnds = 0
	self.seekStart = 0
	self.chase = false
	self.lastChasePing = 0
	self.decoys = {}
	self.spots = {}
	self.freeSpots = {}
	self.standSpots = {}
	self.standNext = 0
	self.groundY = ctx.origin.Position.Y

	local garden = Instance.new("Folder")
	garden.Name = "Garden"
	garden.Parent = ctx.folder
	self.arena = garden
	local props = Instance.new("Folder")
	props.Name = "Props"
	props.Parent = ctx.folder
	self.propFolder = props
	local fx = Instance.new("Folder")
	fx.Name = "FX"
	fx.Parent = ctx.folder
	self.fxFolder = fx

	local okPath, path = pcall(function()
		return PathfindingService:CreatePath({ AgentRadius = 2, AgentHeight = 5, AgentCanJump = false })
	end)
	self.path = okPath and path or nil

	self:_buildArena()
	self:_placeDecoys()
	self:_setupAgents()
	return self
end

function Game:_cf(x: number, y: number, z: number, ry: number?): CFrame
	return self.ctx.origin * CFrame.new(x, y, z) * CFrame.Angles(0, ry or 0, 0)
end

function Game:_w(x: number, y: number, z: number): Vector3
	return (self.ctx.origin * CFrame.new(x, y, z)).Position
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
	if not p.Parent then
		p.Parent = self.arena
	end
	return p
end

-- upright cylinder standing on cf (cf = bottom centre)
function Game:_cyl(d: number, h: number, cf: CFrame, color: Color3, material: Enum.Material?, extra: { [string]: any }?): Part
	local p = self:_part(Vector3.new(h, d, d), cf * CFrame.new(0, h / 2, 0) * UP_CYL, color, material, extra)
	p.Shape = Enum.PartType.Cylinder
	return p
end

function Game:_ball(d: number, cf: CFrame, color: Color3, material: Enum.Material?, extra: { [string]: any }?): Part
	local p = self:_part(Vector3.new(d, d, d), cf, color, material, extra)
	p.Shape = Enum.PartType.Ball
	return p
end

function Game:_barrier(size: Vector3, cf: CFrame)
	self:_part(size, cf, C3(255, 255, 255), Enum.Material.SmoothPlastic, { Transparency = 1, CanQuery = false })
end

function Game:_billboardSign(cf: CFrame, text: string, color: Color3, size: Vector2?)
	local anchor = self:_part(Vector3.new(0.4, 0.4, 0.4), cf, color, nil, { Transparency = 1, CanCollide = false, CanQuery = false })
	local bb = Instance.new("BillboardGui")
	bb.Size = UDim2.fromOffset((size and size.X) or 260, (size and size.Y) or 60)
	bb.MaxDistance = 220
	bb.LightInfluence = 0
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
	return anchor
end

function Game:_tree(x: number, z: number)
	local base = self:_cf(x, 0, z)
	self:_cyl(2.2, 10, base, C3(110, 75, 45), Enum.Material.Wood)
	self:_ball(11, base * CFrame.new(0, 12, 0), C3(60, 140, 55), Enum.Material.Grass)
	self:_ball(8, base * CFrame.new(3, 10, 2), C3(75, 160, 65), Enum.Material.Grass)
	self:_ball(7, base * CFrame.new(-3, 11, -2), C3(55, 125, 50), Enum.Material.Grass)
end

function Game:_lamp(x: number, z: number)
	local base = self:_cf(x, 0, z)
	self:_cyl(0.7, 10, base, C3(40, 45, 50), Enum.Material.Metal)
	local bulb = self:_ball(1.6, base * CFrame.new(0, 10.6, 0), C3(255, 236, 170), Enum.Material.Neon)
	local light = Instance.new("PointLight")
	light.Range = 22
	light.Brightness = 1.4
	light.Color = C3(255, 220, 150)
	light.Parent = bulb
end

function Game:_bench(x: number, z: number, ry: number)
	local base = self:_cf(x, 0, z, ry)
	self:_part(Vector3.new(6, 0.4, 2), base * CFrame.new(0, 1.8, 0), C3(150, 100, 60), Enum.Material.WoodPlanks)
	self:_part(Vector3.new(6, 1.6, 0.4), base * CFrame.new(0, 2.8, 0.9), C3(150, 100, 60), Enum.Material.WoodPlanks)
	for _, dx in ipairs({ -2.6, 2.6 }) do
		self:_part(Vector3.new(0.4, 1.8, 1.8), base * CFrame.new(dx, 0.9, 0), C3(40, 40, 45), Enum.Material.Metal)
	end
end

function Game:_flowerBed(x: number, z: number, w: number, d: number)
	local base = self:_cf(x, 0, z)
	self:_part(Vector3.new(w + 1, 1.2, d + 1), base * CFrame.new(0, 0.6, 0), C3(130, 90, 60), Enum.Material.WoodPlanks)
	self:_part(Vector3.new(w, 0.3, d), base * CFrame.new(0, 1.25, 0), C3(80, 55, 35), Enum.Material.Ground)
	for ix = 1, math.floor(w / 2) do
		for iz = 1, math.floor(d / 2) do
			local px = -w / 2 + (ix - 0.5) * 2
			local pz = -d / 2 + (iz - 0.5) * 2
			local col = FLOWER_COLORS[self.rng:NextInteger(1, #FLOWER_COLORS)]
			self:_part(Vector3.new(0.2, 1.2, 0.2), base * CFrame.new(px, 1.9, pz), C3(60, 140, 60), Enum.Material.Grass, { CanCollide = false })
			self:_ball(0.9, base * CFrame.new(px, 2.6, pz), col, Enum.Material.SmoothPlastic, { CanCollide = false })
		end
	end
end

-- Shed: walls on every face except `openFace` ("W"/"N"); with door=true the
-- west face gets a 6-wide doorway closed by a door part (returned).
function Game:_shed(cx: number, cz: number, w: number, d: number, openFace: string?, door: boolean?): Part?
	local wallC = C3(150, 105, 70)
	local H = 9
	local base = self:_cf(cx, 0, cz)
	self:_part(Vector3.new(w, 0.3, d), base * CFrame.new(0, 0.15, 0), C3(120, 85, 55), Enum.Material.WoodPlanks)
	-- north (-z) / south (+z)
	if openFace ~= "N" then
		self:_part(Vector3.new(w, H, 1), base * CFrame.new(0, H / 2, -d / 2), wallC, Enum.Material.WoodPlanks)
	end
	self:_part(Vector3.new(w, H, 1), base * CFrame.new(0, H / 2, d / 2), wallC, Enum.Material.WoodPlanks)
	-- east (+x)
	self:_part(Vector3.new(1, H, d), base * CFrame.new(w / 2, H / 2, 0), wallC, Enum.Material.WoodPlanks)
	-- west (-x)
	local doorPart = nil
	if door then
		local side = (d - 6) / 2
		self:_part(Vector3.new(1, H, side), base * CFrame.new(-w / 2, H / 2, -d / 2 + side / 2), wallC, Enum.Material.WoodPlanks)
		self:_part(Vector3.new(1, H, side), base * CFrame.new(-w / 2, H / 2, d / 2 - side / 2), wallC, Enum.Material.WoodPlanks)
		self:_part(Vector3.new(1, 1, 6), base * CFrame.new(-w / 2, H - 0.5, 0), wallC, Enum.Material.WoodPlanks)
		doorPart = self:_part(Vector3.new(0.8, H - 1, 6), base * CFrame.new(-w / 2, (H - 1) / 2, 0), C3(120, 60, 40), Enum.Material.Wood)
		self:_billboardSign(base * CFrame.new(-w / 2 - 1, H + 2, 0), "🔦 SEEKER SHED", C3(255, 210, 90))
	elseif openFace ~= "W" then
		self:_part(Vector3.new(1, H, d), base * CFrame.new(-w / 2, H / 2, 0), wallC, Enum.Material.WoodPlanks)
	end
	-- roof
	self:_part(Vector3.new(w + 2, 0.6, d + 2), base * CFrame.new(0, H + 0.6, 0) * CFrame.Angles(math.rad(6), 0, 0), C3(90, 60, 50), Enum.Material.Slate)
	-- shelves / tools inside for flavour
	self:_part(Vector3.new(0.4, 0.3, d - 2), base * CFrame.new(w / 2 - 0.8, 5, 0), C3(110, 80, 50), Enum.Material.Wood)
	self:_part(Vector3.new(0.2, 4, 0.2), base * CFrame.new(w / 2 - 0.9, 3, -d / 4) * CFrame.Angles(0, 0, math.rad(8)), C3(120, 90, 60), Enum.Material.Wood)
	self:_part(Vector3.new(0.2, 4, 0.2), base * CFrame.new(w / 2 - 0.9, 3, d / 4) * CFrame.Angles(0, 0, math.rad(-8)), C3(120, 90, 60), Enum.Material.Wood)
	return doorPart
end

function Game:_buildMaze()
	local N, CELL = 4, 18
	local x0, z0 = -110, -110
	-- walls: v[c][r] vertical line x = x0 + c*CELL (c 0..N), rows r 1..N
	--        h[r][c] horizontal line z = z0 + r*CELL (r 0..N), cols c 1..N
	local v, h = {}, {}
	for c = 0, N do
		v[c] = {}
		for r = 1, N do
			v[c][r] = true
		end
	end
	for r = 0, N do
		h[r] = {}
		for c = 1, N do
			h[r][c] = true
		end
	end
	local visited = {}
	local function key(c, r)
		return c * 10 + r
	end
	local stack = { { 1, 1 } }
	visited[key(1, 1)] = true
	while #stack > 0 do
		local cur = stack[#stack]
		local c, r = cur[1], cur[2]
		local opts = {}
		if c > 1 and not visited[key(c - 1, r)] then
			table.insert(opts, { c - 1, r, "W" })
		end
		if c < N and not visited[key(c + 1, r)] then
			table.insert(opts, { c + 1, r, "E" })
		end
		if r > 1 and not visited[key(c, r - 1)] then
			table.insert(opts, { c, r - 1, "N" })
		end
		if r < N and not visited[key(c, r + 1)] then
			table.insert(opts, { c, r + 1, "S" })
		end
		if #opts == 0 then
			table.remove(stack)
		else
			local o = opts[self.rng:NextInteger(1, #opts)]
			if o[3] == "W" then
				v[c - 1][r] = false
			elseif o[3] == "E" then
				v[c][r] = false
			elseif o[3] == "N" then
				h[r - 1][c] = false
			else
				h[r][c] = false
			end
			visited[key(o[1], o[2])] = true
			table.insert(stack, { o[1], o[2] })
		end
	end
	-- braid: knock out a few extra interior walls so there are loops
	for _ = 1, 4 do
		if self.rng:NextNumber() < 0.5 then
			v[self.rng:NextInteger(1, N - 1)][self.rng:NextInteger(1, N)] = false
		else
			h[self.rng:NextInteger(1, N - 1)][self.rng:NextInteger(1, N)] = false
		end
	end
	-- entrances on the east and south sides
	v[N][2] = false
	v[N][4] = false
	h[N][1] = false
	h[N][3] = false
	h[0][2] = false
	v[0][3] = false

	local hedgeC = C3(45, 105, 45)
	local HH = 9
	for c = 0, N do
		for r = 1, N do
			if v[c][r] then
				self:_part(Vector3.new(3, HH, CELL + 3), self:_cf(x0 + c * CELL, HH / 2, z0 + (r - 0.5) * CELL), hedgeC, Enum.Material.Grass)
			end
		end
	end
	for r = 0, N do
		for c = 1, N do
			if h[r][c] then
				self:_part(Vector3.new(CELL + 3, HH, 3), self:_cf(x0 + (c - 0.5) * CELL, HH / 2, z0 + r * CELL), hedgeC, Enum.Material.Grass)
			end
		end
	end
	self:_billboardSign(self:_cf(-36, 12, -74), "🌿 HEDGE MAZE", C3(140, 230, 120))
	for c = 1, N do
		for r = 1, N do
			table.insert(self.spots, self:_w(x0 + (c - 0.5) * CELL + 3, 0, z0 + (r - 0.5) * CELL + 3))
		end
	end
end

function Game:_buildGreenhouse()
	local cx, cz, W, D, H = 65, -65, 40, 28, 10
	local glass = { Transparency = 0.6, Reflectance = 0.1 }
	local glassC = C3(190, 230, 240)
	local frameC = C3(235, 235, 235)
	local base = self:_cf(cx, 0, cz)
	self:_part(Vector3.new(W, 0.2, D), base * CFrame.new(0, 0.1, 0), C3(170, 160, 140), Enum.Material.Pavement)
	-- north, east, west walls
	self:_part(Vector3.new(W, H, 0.5), base * CFrame.new(0, H / 2, -D / 2), glassC, Enum.Material.Glass, glass)
	self:_part(Vector3.new(0.5, H, D), base * CFrame.new(W / 2, H / 2, 0), glassC, Enum.Material.Glass, glass)
	self:_part(Vector3.new(0.5, H, D), base * CFrame.new(-W / 2, H / 2, 0), glassC, Enum.Material.Glass, glass)
	-- south wall with a doorway (8 wide)
	local side = (W - 8) / 2
	self:_part(Vector3.new(side, H, 0.5), base * CFrame.new(-W / 2 + side / 2, H / 2, D / 2), glassC, Enum.Material.Glass, glass)
	self:_part(Vector3.new(side, H, 0.5), base * CFrame.new(W / 2 - side / 2, H / 2, D / 2), glassC, Enum.Material.Glass, glass)
	-- roof panes
	local half = D / 2
	local rise = 6
	local ang = math.atan(rise / half)
	local len = math.sqrt(half * half + rise * rise)
	self:_part(Vector3.new(W + 1, 0.4, len), base * CFrame.new(0, H + rise / 2, -half / 2) * CFrame.Angles(-ang, 0, 0), glassC, Enum.Material.Glass, glass)
	self:_part(Vector3.new(W + 1, 0.4, len), base * CFrame.new(0, H + rise / 2, half / 2) * CFrame.Angles(ang, 0, 0), glassC, Enum.Material.Glass, glass)
	self:_part(Vector3.new(W + 1, 0.6, 0.6), base * CFrame.new(0, H + rise, 0), frameC, Enum.Material.Metal)
	-- frame posts
	for _, px in ipairs({ -W / 2, -W / 4, 0, W / 4, W / 2 }) do
		for _, pz in ipairs({ -D / 2, D / 2 }) do
			self:_part(Vector3.new(0.6, H, 0.6), base * CFrame.new(px, H / 2, pz), frameC, Enum.Material.Metal)
		end
	end
	-- potting tables with little seedlings (too small to be hider props)
	for _, tz in ipairs({ -6, 6 }) do
		self:_part(Vector3.new(30, 0.4, 3), base * CFrame.new(0, 3, tz), C3(140, 100, 65), Enum.Material.WoodPlanks)
		for _, lx in ipairs({ -14, -5, 5, 14 }) do
			self:_part(Vector3.new(0.4, 3, 0.4), base * CFrame.new(lx, 1.5, tz), C3(110, 80, 50), Enum.Material.Wood)
		end
		for k = 0, 6 do
			local px = -13 + k * 4.3
			self:_cyl(0.9, 0.8, base * CFrame.new(px, 3.2, tz), C3(196, 98, 60))
			self:_ball(0.8, base * CFrame.new(px, 4.4, tz), FLOWER_COLORS[self.rng:NextInteger(1, #FLOWER_COLORS)], nil, { CanCollide = false })
		end
	end
	self:_billboardSign(base * CFrame.new(0, H + rise + 3, 0), "🌱 GREENHOUSE", C3(160, 240, 200))
	for _, p in ipairs({ { -17, 0 }, { 17, 0 }, { -8, 0 }, { 8, 0 }, { -17, -10 }, { 17, 10 } }) do
		table.insert(self.spots, self:_w(cx + p[1], 0, cz + p[2]))
	end
end

function Game:_buildFountain()
	local base = self:_cf(0, 0, 0)
	self:_cyl(44, 0.3, base, C3(190, 185, 170), Enum.Material.Cobblestone)
	self:_cyl(18, 2.5, base, C3(200, 200, 195), Enum.Material.Marble)
	self:_cyl(16, 0.2, base * CFrame.new(0, 2.45, 0), C3(70, 160, 230), Enum.Material.Glass, { Transparency = 0.25, CanCollide = false })
	self:_cyl(2, 6, base, C3(210, 210, 205), Enum.Material.Marble)
	self:_cyl(7, 0.8, base * CFrame.new(0, 6, 0), C3(210, 210, 205), Enum.Material.Marble)
	self:_cyl(6, 0.15, base * CFrame.new(0, 6.78, 0), C3(70, 160, 230), Enum.Material.Glass, { Transparency = 0.25, CanCollide = false })
	local spout = self:_ball(1.4, base * CFrame.new(0, 7.6, 0), C3(220, 220, 215), Enum.Material.Marble)
	local att = Instance.new("Attachment")
	att.Parent = spout
	local pe = Instance.new("ParticleEmitter")
	pe.Color = ColorSequence.new(C3(190, 230, 255))
	pe.LightEmission = 0.4
	pe.Size = NumberSequence.new(0.45, 0.15)
	pe.Transparency = NumberSequence.new(0.2, 1)
	pe.Lifetime = NumberRange.new(1, 1.4)
	pe.Rate = 45
	pe.Speed = NumberRange.new(11, 14)
	pe.SpreadAngle = Vector2.new(18, 18)
	pe.Acceleration = Vector3.new(0, -32, 0)
	pe.EmissionDirection = Enum.NormalId.Top
	pe.Parent = att
	local light = Instance.new("PointLight")
	light.Color = C3(120, 200, 255)
	light.Range = 18
	light.Brightness = 1.2
	light.Parent = spout
end

function Game:_buildStand()
	-- raised spectator stand behind the south hedge wall, looking into the garden
	local woodC = C3(130, 95, 65)
	local tiers = { { y = 14, z0 = 124 }, { y = 16, z0 = 130 }, { y = 18, z0 = 136 } }
	for _, t in ipairs(tiers) do
		self:_part(Vector3.new(60, t.y + 2, 6), self:_cf(0, (t.y - 2) / 2, t.z0 + 3), woodC, Enum.Material.WoodPlanks)
		self:_part(Vector3.new(60, 0.3, 6), self:_cf(0, t.y + 0.15, t.z0 + 3), C3(60, 140, 70), Enum.Material.Fabric)
	end
	-- glass rail + invisible cage so found players stay put
	self:_part(Vector3.new(60, 3.5, 0.4), self:_cf(0, 15.75, 123.4), C3(200, 230, 240), Enum.Material.Glass, { Transparency = 0.5 })
	self:_barrier(Vector3.new(62, 50, 1), self:_cf(0, 39, 123))
	self:_barrier(Vector3.new(1, 60, 22), self:_cf(-31, 30, 133))
	self:_barrier(Vector3.new(1, 60, 22), self:_cf(31, 30, 133))
	self:_barrier(Vector3.new(62, 60, 1), self:_cf(0, 30, 143))
	self:_barrier(Vector3.new(62, 1, 22), self:_cf(0, 60, 133))
	self:_billboardSign(self:_cf(0, 26, 140), "👀 FOUND HIDERS STAND", C3(255, 230, 120), Vector2.new(320, 70))
	for _, x in ipairs({ -20, -10, 0, 10, 20 }) do
		table.insert(self.standSpots, self:_cf(x, 17.5, 127))
	end
end

function Game:_buildArena()
	-- ground + perimeter hedge wall
	self:_part(Vector3.new(240, 4, 240), self:_cf(0, -2, 0), C3(96, 160, 70), Enum.Material.Grass)
	local wallC = C3(40, 95, 40)
	for _, w in ipairs({
		{ Vector3.new(244, 12, 4), 0, 120 },
		{ Vector3.new(244, 12, 4), 0, -120 },
		{ Vector3.new(4, 12, 244), 120, 0 },
		{ Vector3.new(4, 12, 244), -120, 0 },
	}) do
		self:_part(w[1], self:_cf(w[2], 6, w[3]), wallC, Enum.Material.Grass)
		self:_barrier(Vector3.new(w[1].X, 80, w[1].Z), self:_cf(w[2], 52, w[3]))
	end
	-- paths
	self:_part(Vector3.new(236, 0.2, 10), self:_cf(0, 0.1, 0), C3(205, 190, 160), Enum.Material.Pavement)
	self:_part(Vector3.new(10, 0.2, 236), self:_cf(0, 0.1, 0), C3(205, 190, 160), Enum.Material.Pavement)

	self:_buildFountain()
	self:_buildMaze()
	self:_buildGreenhouse()

	-- sheds (SE): the closed seeker shed + two open storage sheds
	self.door = self:_shed(75, 75, 14, 12, nil, true)
	self:_shed(100, 30, 14, 12, "W", false)
	self:_shed(35, 100, 14, 12, "N", false)
	self.seekerSpawn = self:_cf(76, 3, 75, math.pi / 2)

	-- lawn dressing
	for _, t in ipairs({ { -50, 65 }, { -88, 52 }, { -30, 75 }, { -75, 100 }, { 40, -40 }, { 85, 15 }, { 15, 85 } }) do
		self:_tree(t[1], t[2])
	end
	for _, l in ipairs({ { 8, 25 }, { -8, -25 }, { 25, -8 }, { -25, 8 }, { 8, 80 }, { -8, -80 }, { 80, -8 }, { -80, 8 } }) do
		self:_lamp(l[1], l[2])
	end
	self:_bench(9, 50, math.pi / 2)
	self:_bench(-9, -50, -math.pi / 2)
	self:_bench(50, -9, 0)
	self:_bench(-50, 9, math.pi)
	self:_flowerBed(-60, 30, 14, 6)
	self:_flowerBed(-35, 108, 10, 4)
	self:_buildStand()

	-- hand-placed hiding spots (local x, z)
	for _, p in ipairs({
		{ -80, 40 }, { -60, 50 }, { -95, 70 }, { -70, 75 }, { -45, 85 }, { -30, 55 }, { -100, 100 }, { -55, 105 },
		{ -20, 100 }, { -85, 25 }, { -40, 30 },
		{ 22, 22 }, { -22, 22 }, { 22, -22 }, { -22, -22 },
		{ 30, -30 }, { 100, -100 }, { 30, -100 }, { 100, -30 }, { 100, -60 }, { 60, -100 },
		{ 101, 30 }, { 92, 44 }, { 35, 102 }, { 55, 100 }, { 95, 95 }, { 60, 40 }, { 40, 60 }, { 100, 60 },
		{ 20, 60 }, { 60, 20 },
		{ -20, -60 }, { -60, -20 }, { -25, -100 }, { -100, -25 },
	}) do
		table.insert(self.spots, self:_w(p[1], 0, p[2]))
	end
end

-- ---------------------------------------------------------------- props
-- Builds a prop with its bottom centre at cf. Returns (model, rootPart).
-- solid=true: anchored + collidable (decoys / bot hiders).
-- solid=false: everything non-colliding + massless, ready to weld to a hider.
function Game:_buildProp(kind: string, cf: CFrame, solid: boolean): (Model, BasePart)
	local m = Instance.new("Model")
	m.Name = "GardenProp"
	local rng = self.rng
	local function P(size: Vector3, rel: CFrame, color: Color3, material: Enum.Material?, shape: Enum.PartType?): Part
		local p = Instance.new("Part")
		p.Anchored = true
		p.Size = size
		p.CFrame = cf * rel
		p.Color = color
		p.Material = material or Enum.Material.SmoothPlastic
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		if shape then
			p.Shape = shape
		end
		p.CanCollide = solid
		p.CanTouch = false
		if not solid then
			p.Massless = true
		end
		p.Parent = m
		return p
	end
	local function cyl(d: number, h: number, y: number, color: Color3, material: Enum.Material?, ox: number?, oz: number?): Part
		return P(Vector3.new(h, d, d), CFrame.new(ox or 0, y + h / 2, oz or 0) * UP_CYL, color, material, Enum.PartType.Cylinder)
	end
	local function ball(d: number, x: number, y: number, z: number, color: Color3, material: Enum.Material?): Part
		return P(Vector3.new(d, d, d), CFrame.new(x, y, z), color, material, Enum.PartType.Ball)
	end

	local root = P(Vector3.new(0.2, 0.2, 0.2), CFrame.new(), C3(255, 255, 255))
	root.Name = "PropRoot"
	root.Transparency = 1
	root.CanCollide = false
	root.CanQuery = false
	m.PrimaryPart = root

	if kind == "pot" then
		local terra = C3(196, 98, 60)
		cyl(2.6, 2.2, 0, terra)
		cyl(3.0, 0.5, 2.0, terra:Lerp(C3(0, 0, 0), 0.1))
		cyl(2.5, 0.2, 2.3, C3(70, 45, 30), Enum.Material.Ground)
		for k = 1, 3 do
			local a = (k / 3) * math.pi * 2 + rng:NextNumber(0, 0.6)
			local dx, dz = math.cos(a) * 0.6, math.sin(a) * 0.6
			P(Vector3.new(0.2, 1.6, 0.2), CFrame.new(dx, 3.2, dz), C3(60, 140, 60), Enum.Material.Grass)
			ball(0.9, dx, 4.1, dz, FLOWER_COLORS[rng:NextInteger(1, #FLOWER_COLORS)])
		end
	elseif kind == "gnome" then
		local shirt = GNOME_SHIRTS[rng:NextInteger(1, #GNOME_SHIRTS)]
		local hat = C3(220, 40, 40)
		P(Vector3.new(1.8, 0.4, 1.4), CFrame.new(0, 0.2, 0), C3(80, 50, 30))
		cyl(1.8, 1.8, 0.4, shirt)
		cyl(1.85, 0.25, 0.9, C3(30, 30, 30))
		ball(1.2, 0, 2.7, 0, C3(255, 205, 170))
		ball(0.4, 0, 2.7, -0.62, C3(240, 150, 140))
		ball(1.1, 0, 2.25, -0.35, C3(245, 245, 245))
		cyl(1.4, 0.4, 3.1, hat)
		cyl(1.0, 0.5, 3.5, hat)
		cyl(0.6, 0.5, 4.0, hat)
		ball(0.35, 0, 4.6, 0, hat)
	elseif kind == "can" then
		local col = CAN_COLORS[rng:NextInteger(1, #CAN_COLORS)]
		cyl(1.9, 1.8, 0, col, Enum.Material.Metal)
		cyl(1.6, 0.15, 1.8, col:Lerp(C3(0, 0, 0), 0.2), Enum.Material.Metal)
		P(Vector3.new(0.3, 0.3, 2.2), CFrame.new(0, 1.3, -1.6) * CFrame.Angles(math.rad(40), 0, 0), col, Enum.Material.Metal)
		P(Vector3.new(0.7, 0.7, 0.3), CFrame.new(0, 2.05, -2.45) * CFrame.Angles(math.rad(40), 0, 0), col:Lerp(C3(0, 0, 0), 0.25), Enum.Material.Metal)
		P(Vector3.new(0.3, 0.3, 1.4), CFrame.new(0, 2.6, 0.2), col, Enum.Material.Metal)
		P(Vector3.new(0.3, 1.1, 0.3), CFrame.new(0, 2.1, 0.85), col, Enum.Material.Metal)
	elseif kind == "hedge" then
		local g = C3(50, 110, 45):Lerp(C3(70, 140, 60), rng:NextNumber())
		P(Vector3.new(3.6, 3.6, 3.6), CFrame.new(0, 1.8, 0), g, Enum.Material.Grass)
		ball(1.6, 0.9, 3.6, 0.7, g, Enum.Material.Grass)
		ball(1.3, -0.8, 3.6, -0.6, g, Enum.Material.Grass)
		if rng:NextNumber() < 0.5 then
			ball(0.5, 1.85, 2.4, -0.6, FLOWER_COLORS[rng:NextInteger(1, #FLOWER_COLORS)])
		end
	elseif kind == "birdbath" then
		local stone = C3(185, 182, 175)
		cyl(1.8, 0.4, 0, stone, Enum.Material.Concrete)
		cyl(0.8, 2.2, 0.4, stone, Enum.Material.Concrete)
		cyl(3.0, 0.5, 2.6, stone, Enum.Material.Concrete)
		cyl(2.6, 0.1, 3.05, C3(90, 170, 230), Enum.Material.Glass)
		if rng:NextNumber() < 0.5 then
			ball(0.55, 0.9, 3.45, 0, C3(250, 210, 60))
		end
	else -- barrow
		local col = BARROW_COLORS[rng:NextInteger(1, #BARROW_COLORS)]
		P(Vector3.new(2.6, 1.0, 3.0), CFrame.new(0, 1.6, 0), col, Enum.Material.Metal)
		P(Vector3.new(2.3, 0.2, 2.7), CFrame.new(0, 2.05, 0), C3(90, 60, 40), Enum.Material.Ground)
		P(Vector3.new(0.4, 1.2, 1.2), CFrame.new(0, 0.6, -1.9), C3(30, 30, 30), Enum.Material.Rubber, Enum.PartType.Cylinder)
		for _, sx in ipairs({ -0.9, 0.9 }) do
			P(Vector3.new(0.3, 1.1, 0.3), CFrame.new(sx, 0.55, 1.0), C3(60, 60, 60), Enum.Material.Metal)
			P(Vector3.new(0.25, 0.25, 2.0), CFrame.new(sx * 1.1, 1.4, 2.3), C3(150, 110, 70), Enum.Material.Wood)
		end
	end
	m.Parent = self.propFolder
	return m, root
end

function Game:_randomKind(): string
	return R.PROPS[self.rng:NextInteger(1, #R.PROPS)].id
end

function Game:_placeDecoys()
	local spots = table.clone(self.spots)
	-- shuffle
	for i = #spots, 2, -1 do
		local j = self.rng:NextInteger(1, i)
		spots[i], spots[j] = spots[j], spots[i]
	end
	local nDecoy = math.floor(#spots * 0.6)
	for i, pos in ipairs(spots) do
		if i <= nDecoy then
			local kind = self:_randomKind()
			local cf = CFrame.new(pos) * CFrame.Angles(0, self.rng:NextNumber(0, math.pi * 2), 0)
			local model = self:_buildProp(kind, cf, true)
			table.insert(self.decoys, { kind = kind, pos = pos + Vector3.new(0, 1.5, 0), model = model })
		else
			table.insert(self.freeSpots, pos)
		end
	end
end

-- ---------------------------------------------------------------- agents
function Game:_setupAgents()
	local ctx = self.ctx
	local humans = {}
	for i, s in ipairs(ctx.seats) do
		if not s.isBot and s.player then
			table.insert(humans, i)
		end
	end
	self.seekerSeat = (#humans > 0) and humans[self.rng:NextInteger(1, #humans)] or 1
	self.agents = {}
	for i, s in ipairs(ctx.seats) do
		self.agents[i] = {
			seat = i,
			name = s.name,
			color = s.color,
			isBot = s.isBot or not s.player,
			player = s.player,
			role = (i == self.seekerSeat) and "seeker" or "hider",
			found = false,
			survival = 0,
			pings = 0,
			lastPing = -999,
			lastPingAt = 0,
			frozen = false,
			lastFreeze = 0,
			stamina = R.STAMINA_MAX,
			exhausted = false,
			kind = nil,
			disguise = nil,
			weld = nil,
			baseC0 = nil,
			saved = nil,
			savedDisplay = nil,
			hiddenChar = nil,
			botProp = nil,
			botPos = nil,
			botModel = nil,
			lastKnown = nil,
			lastRoot = nil,
			lastTag = 0,
			stunUntil = 0,
			busyUntil = 0,
			wrong = 0,
			tags = 0,
			lastPick = 0,
			lastStamSent = 0,
			checked = {},
			leads = {},
		}
	end
end

function Game:_seeker()
	return self.agents[self.seekerSeat]
end

function Game:_root(a): BasePart?
	local model = nil
	if a.isBot then
		model = a.botModel
	elseif a.player then
		model = a.player.Character
	end
	local r = model and model:FindFirstChild("HumanoidRootPart")
	if r and r:IsA("BasePart") then
		return r
	end
	return nil
end

function Game:_humanoid(a): Humanoid?
	local model = nil
	if a.isBot then
		model = a.botModel
	elseif a.player then
		model = a.player.Character
	end
	return model and model:FindFirstChildOfClass("Humanoid") or nil
end

-- Where a hider's prop is (server-only knowledge).
function Game:_hiderPos(a): Vector3?
	if a.isBot then
		if a.botPos then
			return a.botPos + Vector3.new(0, 1.5, 0)
		end
		return nil
	end
	local r = self:_root(a)
	if r then
		return r.Position
	end
	return a.lastKnown
end

function Game:_setHumanSpeed(a, speed: number, jump: number)
	local hum = self:_humanoid(a)
	if hum then
		hum.WalkSpeed = speed
		hum.UseJumpPower = true
		hum.JumpPower = jump
	end
end

function Game:_seekerSpeed(): number
	return self.chase and R.SEEKER_CHASE_SPEED or R.SEEKER_SPEED
end

function Game:_applySeekerSpeed(a)
	local hum = self:_humanoid(a)
	if not hum then
		return
	end
	if os.clock() < a.stunUntil then
		hum.WalkSpeed = R.STUN_SPEED
	elseif self.phase == "seek" then
		hum.WalkSpeed = self:_seekerSpeed()
	end
end

-- Hide every visible bit of a character (restored by _showCharacter).
function Game:_hideCharacter(a, char: Model, hum: Humanoid)
	if a.hiddenChar == char then
		return
	end
	self:_showCharacter(a)
	a.saved = {}
	a.hiddenChar = char
	for _, d in ipairs(char:GetDescendants()) do
		if d:IsA("BasePart") or d:IsA("Decal") then
			table.insert(a.saved, { d, "Transparency", d.Transparency })
			d.Transparency = 1
		elseif d:IsA("Trail") or d:IsA("ParticleEmitter") or d:IsA("Beam") or d:IsA("Light") or d:IsA("BillboardGui") or d:IsA("Fire") or d:IsA("Smoke") or d:IsA("Sparkles") then
			local fxInst: any = d
			table.insert(a.saved, { d, "Enabled", fxInst.Enabled })
			fxInst.Enabled = false
		end
	end
	a.savedDisplay = hum.DisplayDistanceType
	a.savedHum = hum
	hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
end

function Game:_showCharacter(a)
	if a.saved then
		for _, rec in ipairs(a.saved) do
			local inst = rec[1]
			if inst and inst.Parent then
				pcall(function()
					(inst :: any)[rec[2]] = rec[3]
				end)
			end
		end
	end
	if a.savedHum and a.savedHum.Parent and a.savedDisplay then
		a.savedHum.DisplayDistanceType = a.savedDisplay
	end
	a.saved = nil
	a.savedHum = nil
	a.savedDisplay = nil
	a.hiddenChar = nil
end

function Game:_clearDisguise(a)
	if a.disguise then
		a.disguise:Destroy()
	end
	a.disguise = nil
	a.weld = nil
	a.baseC0 = nil
end

function Game:_disguiseHuman(a, kind: string): boolean
	local char = a.player and a.player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if not (char and root and root:IsA("BasePart") and hum) then
		return false
	end
	self:_clearDisguise(a)
	self:_hideCharacter(a, char, hum)
	local h = 3
	if hum.RigType == Enum.HumanoidRigType.R15 then
		h = hum.HipHeight + root.Size.Y / 2
	end
	local offset = CFrame.new(0, -h, 0)
	local model, base = self:_buildProp(kind, root.CFrame * offset, false)
	for _, p in ipairs(model:GetDescendants()) do
		if p:IsA("BasePart") and p ~= base then
			local wc = Instance.new("WeldConstraint")
			wc.Part0 = base
			wc.Part1 = p
			wc.Parent = base
		end
	end
	local w = Instance.new("Weld")
	w.Part0 = root
	w.Part1 = base
	w.C0 = offset
	w.Parent = base
	for _, p in ipairs(model:GetDescendants()) do
		if p:IsA("BasePart") then
			p.Anchored = false
		end
	end
	a.disguise = model
	a.weld = w
	a.baseC0 = offset
	a.kind = kind
	return true
end

function Game:_spawnBotHider(a, pos: Vector3?, kind: string?)
	if a.botProp then
		a.botProp:Destroy()
		a.botProp = nil
	end
	if not pos then
		if #self.freeSpots > 0 then
			pos = table.remove(self.freeSpots, self.rng:NextInteger(1, #self.freeSpots))
		else
			local ang = self.rng:NextNumber(0, math.pi * 2)
			local rad = self.rng:NextNumber(30, 100)
			pos = self:_w(math.cos(ang) * rad, 0, math.sin(ang) * rad)
		end
	end
	local p = pos :: Vector3
	local ground = Vector3.new(p.X, self.groundY, p.Z)
	local k = kind or self:_randomKind()
	local model = self:_buildProp(k, CFrame.new(ground) * CFrame.Angles(0, self.rng:NextNumber(0, math.pi * 2), 0), true)
	a.botProp = model
	a.botPos = ground
	a.kind = k
end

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

function Game:_spawnBotSeeker(a, cf: CFrame)
	if a.botModel then
		a.botModel:Destroy()
		a.botModel = nil
	end
	local model: Model? = nil
	local ok, res = pcall(function()
		local desc = Instance.new("HumanoidDescription")
		local skin = SKIN[self.rng:NextInteger(1, #SKIN)]
		desc.HeadColor = skin
		desc.LeftArmColor = skin
		desc.RightArmColor = skin
		desc.TorsoColor = a.color
		desc.LeftLegColor = C3(70, 60, 50)
		desc.RightLegColor = C3(70, 60, 50)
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
	m.Name = "BotSeeker"
	local hum = m:FindFirstChildOfClass("Humanoid")
	if hum then
		hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
		hum.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
		hum.BreakJointsOnDeath = false
		hum.WalkSpeed = R.SEEKER_SPEED
		pcall(function()
			hum:SetStateEnabled(Enum.HumanoidStateType.Dead, false)
		end)
	end
	m:PivotTo(cf)
	m.Parent = self.ctx.folder
	a.botModel = m
	local head = m:FindFirstChild("Head")
	if head and head:IsA("BasePart") then
		-- safari hat + flashlight
		local hat = Instance.new("Part")
		hat.Name = "SeekerHat"
		hat.Size = Vector3.new(0.5, 2.2, 2.2)
		hat.Shape = Enum.PartType.Cylinder
		hat.Color = C3(200, 170, 110)
		hat.CanCollide = false
		hat.Massless = true
		hat.CFrame = head.CFrame * CFrame.new(0, head.Size.Y / 2 + 0.2, 0) * UP_CYL
		hat.Parent = m
		local wc = Instance.new("WeldConstraint")
		wc.Part0 = head
		wc.Part1 = hat
		wc.Parent = hat
		local spot = Instance.new("SpotLight")
		spot.Face = Enum.NormalId.Front
		spot.Range = 40
		spot.Angle = 50
		spot.Brightness = 3
		spot.Color = C3(255, 240, 190)
		spot.Parent = head
	end
	local hrp = m:FindFirstChild("HumanoidRootPart")
	if hrp and hrp:IsA("BasePart") then
		pcall(function()
			hrp:SetNetworkOwner(nil)
		end)
	end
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
			table.insert(
				self.conns,
				hum.Running:Connect(function(speed)
					if speed > 0.5 then
						if not walk.IsPlaying then
							walk:Play(0.15)
						end
						walk:AdjustSpeed(math.clamp(speed / 14, 0.5, 1.6))
					elseif walk.IsPlaying then
						walk:Stop(0.2)
					end
				end)
			)
		end
	end
	self:_seekerTag(a)
end

-- "🔦 SEEKER" nametag above whoever is seeking.
function Game:_seekerTag(a)
	if self.seekerTagGui then
		self.seekerTagGui:Destroy()
		self.seekerTagGui = nil
	end
	local model = a.isBot and a.botModel or (a.player and a.player.Character)
	local head = model and model:FindFirstChild("Head")
	if not (head and head:IsA("BasePart")) then
		return
	end
	local bb = Instance.new("BillboardGui")
	bb.Name = "SeekerTag"
	bb.Adornee = head
	bb.Size = UDim2.fromOffset(200, 44)
	bb.StudsOffset = Vector3.new(0, 3, 0)
	bb.MaxDistance = 160
	bb.LightInfluence = 0
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Size = UDim2.fromScale(1, 1)
	l.Text = "🔦 SEEKER — " .. a.name
	l.TextScaled = true
	l.Font = Enum.Font.FredokaOne
	l.TextColor3 = C3(255, 220, 90)
	l.TextStrokeTransparency = 0.2
	l.Parent = bb
	bb.Parent = self.fxFolder
	self.seekerTagGui = bb
end

-- ---------------------------------------------------------------- fx
function Game:_sound(pos: Vector3, id: string, volume: number?, maxDist: number?)
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Transparency = 1
	p.Size = Vector3.new(0.2, 0.2, 0.2)
	p.Position = pos
	p.Parent = self.fxFolder
	local s = Instance.new("Sound")
	s.SoundId = id
	s.Volume = volume or 0.8
	s.RollOffMaxDistance = maxDist or 120
	s.Parent = p
	s:Play()
	Debris:AddItem(p, 5)
end

function Game:_floatText(pos: Vector3, text: string, color: Color3, seconds: number?)
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Transparency = 1
	p.Size = Vector3.new(0.2, 0.2, 0.2)
	p.Position = pos
	p.Parent = self.fxFolder
	local bb = Instance.new("BillboardGui")
	bb.Size = UDim2.fromOffset(260, 70)
	bb.StudsOffset = Vector3.new(0, 2, 0)
	bb.AlwaysOnTop = true
	bb.MaxDistance = 250
	bb.LightInfluence = 0
	bb.Parent = p
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Size = UDim2.fromScale(1, 1)
	l.Text = text
	l.TextScaled = true
	l.Font = Enum.Font.FredokaOne
	l.TextColor3 = color
	l.TextStrokeTransparency = 0
	l.Parent = bb
	local dur = seconds or 2.2
	TweenService:Create(bb, TweenInfo.new(dur, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { StudsOffset = Vector3.new(0, 8, 0) }):Play()
	TweenService:Create(l, TweenInfo.new(dur * 0.4, Enum.EasingStyle.Linear, Enum.EasingDirection.In, 0, false, dur * 0.6), { TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
	Debris:AddItem(p, dur + 0.3)
end

function Game:_burst(pos: Vector3, color: Color3, count: number)
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Transparency = 1
	p.Size = Vector3.new(0.2, 0.2, 0.2)
	p.Position = pos
	p.Parent = self.fxFolder
	local pe = Instance.new("ParticleEmitter")
	pe.Color = ColorSequence.new(color, C3(120, 220, 90))
	pe.LightEmission = 0.5
	pe.Size = NumberSequence.new(0.8, 0.1)
	pe.Lifetime = NumberRange.new(0.8, 1.3)
	pe.Speed = NumberRange.new(14, 24)
	pe.SpreadAngle = Vector2.new(180, 180)
	pe.Acceleration = Vector3.new(0, -30, 0)
	pe.Rotation = NumberRange.new(0, 360)
	pe.RotSpeed = NumberRange.new(-200, 200)
	pe.Rate = 0
	pe.Parent = p
	pe:Emit(count)
	-- expanding shock ring
	local ring = Instance.new("Part")
	ring.Anchored = true
	ring.CanCollide = false
	ring.CanQuery = false
	ring.CanTouch = false
	ring.Shape = Enum.PartType.Cylinder
	ring.Material = Enum.Material.Neon
	ring.Color = color
	ring.Transparency = 0.3
	ring.Size = Vector3.new(0.2, 1, 1)
	ring.CFrame = CFrame.new(Vector3.new(pos.X, self.groundY + 0.3, pos.Z)) * UP_CYL
	ring.Parent = self.fxFolder
	TweenService:Create(ring, TweenInfo.new(0.7, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Size = Vector3.new(0.2, 18, 18), Transparency = 1 }):Play()
	Debris:AddItem(p, 3)
	Debris:AddItem(ring, 1)
end

-- ---------------------------------------------------------------- stand
function Game:_nextStandCF(): CFrame
	self.standNext += 1
	local n = #self.standSpots
	local i = ((self.standNext - 1) % n) + 1
	local cf = self.standSpots[i]
	if self.standNext > n then
		cf = cf * CFrame.new(0, 1, 6) -- second row on tier 2
	end
	return cf
end

function Game:_standFigure(a)
	local cf = self:_nextStandCF() * CFrame.new(0, -3.4, 0)
	local body = self:_cyl(1.6, 2.4, cf, a.color, Enum.Material.SmoothPlastic, { CanCollide = false })
	body.Parent = self.fxFolder
	local head = self:_ball(1.3, cf * CFrame.new(0, 3.1, 0), C3(255, 205, 170), nil, { CanCollide = false })
	head.Parent = self.fxFolder
	local bb = Instance.new("BillboardGui")
	bb.Size = UDim2.fromOffset(160, 36)
	bb.StudsOffset = Vector3.new(0, 1.8, 0)
	bb.MaxDistance = 200
	bb.LightInfluence = 0
	bb.Parent = head
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Size = UDim2.fromScale(1, 1)
	l.Text = "🤖 " .. a.name
	l.TextScaled = true
	l.Font = Enum.Font.FredokaOne
	l.TextColor3 = a.color
	l.TextStrokeTransparency = 0.2
	l.Parent = bb
	-- little celebratory hop
	TweenService:Create(head, TweenInfo.new(0.35, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, 3, true), { CFrame = head.CFrame * CFrame.new(0, 0.8, 0) }):Play()
end

-- ---------------------------------------------------------------- messages
function Game:_statusPayload()
	local list = {}
	local left = 0
	for _, a in ipairs(self.agents) do
		if a.role == "hider" then
			table.insert(list, { seat = a.seat, found = a.found })
			if not a.found then
				left += 1
			end
		end
	end
	return { hiders = list, left = left }
end

function Game:_broadcastStatus()
	self.ctx.broadcast("status", self:_statusPayload())
end

function Game:_hidersLeft(): number
	local n = 0
	for _, a in ipairs(self.agents) do
		if a.role == "hider" and not a.found then
			n += 1
		end
	end
	return n
end

function Game:_sendStamina(a, force: boolean?)
	if a.isBot then
		return
	end
	local now = os.clock()
	if not force and now - a.lastStamSent < 0.4 then
		return
	end
	a.lastStamSent = now
	self.ctx.send(a.seat, "stamina", {
		v = math.floor(a.stamina + 0.5),
		max = R.STAMINA_MAX,
		ex = a.exhausted,
		fr = a.frozen,
	})
end

-- ---------------------------------------------------------------- actions
function Game:_setFrozen(a, on: boolean)
	a.frozen = on
	a.lastFreeze = os.clock()
	if not a.isBot then
		local root = self:_root(a)
		if root then
			root.Anchored = on
			if on then
				root.AssemblyLinearVelocity = Vector3.zero
			end
		end
		if a.weld and a.baseC0 then
			a.weld.C0 = a.baseC0
		end
		self.ctx.send(a.seat, "freeze", { on = on })
		self:_sendStamina(a, true)
	end
end

function Game:_ping(a, forced: boolean)
	if a.found or self.phase ~= "seek" then
		return
	end
	local now = os.clock()
	a.lastPingAt = now
	if not forced then
		a.lastPing = now
		a.pings += 1
	end
	local origin = self:_hiderPos(a)
	if not origin then
		return
	end
	local pts = {}
	for _, h in ipairs(self.agents) do
		if h.role == "hider" and not h.found then
			local hp = self:_hiderPos(h)
			if hp and (hp - origin).Magnitude <= R.PING_RADIUS then
				table.insert(pts, hp + Vector3.new(self.rng:NextNumber(-R.BLIP_FUZZ, R.BLIP_FUZZ), 0, self.rng:NextNumber(-R.BLIP_FUZZ, R.BLIP_FUZZ)))
			end
		end
	end
	local sk = self:_seeker()
	if sk then
		if sk.isBot then
			for _, p in ipairs(pts) do
				table.insert(sk.leads, { pos = p, t = now })
			end
			while #sk.leads > 6 do
				table.remove(sk.leads, 1)
			end
		else
			self.ctx.send(sk.seat, "blips", { pts = pts, dur = R.BLIP_TIME, forced = forced })
		end
	end
	for _, h in ipairs(self.agents) do
		if h.role == "hider" and not h.isBot then
			self.ctx.send(h.seat, "pulse", {
				pos = origin,
				mine = (h.seat == a.seat),
				forced = forced,
				cd = R.PING_COOLDOWN,
				name = a.name,
			})
		end
	end
	-- an audible chirp in the world (everyone hears it, which is the point)
	self:_sound(origin, SND_PING, 1, 90)
end

function Game:_found(h, by)
	if h.found then
		return
	end
	h.found = true
	h.survival = math.max(0, os.clock() - self.seekStart)
	local pos = self:_hiderPos(h) or self:_w(0, 2, 0)
	self:_burst(pos, h.color, 60)
	self:_sound(pos, SND_POP, 1, 150)
	self:_floatText(pos + Vector3.new(0, 3, 0), "FOUND! " .. h.name, C3(255, 230, 90), 2.5)
	if h.isBot then
		if h.botProp then
			h.botProp:Destroy()
			h.botProp = nil
		end
		self:_standFigure(h)
	else
		self:_clearDisguise(h)
		self:_showCharacter(h)
		local root = self:_root(h)
		if root then
			root.Anchored = false
		end
		h.frozen = false
		self.ctx.teleport(h.seat, self:_nextStandCF())
		self.ctx.setMovement(h.seat, false)
	end
	if by then
		by.tags += 1
	end
	self.ctx.broadcast("found", { seat = h.seat, name = h.name, by = by and by.seat or 0, pos = pos })
	self:_broadcastStatus()
	if self:_hidersLeft() == 0 then
		task.defer(function()
			self:_endRound("allfound")
		end)
	end
end

function Game:_tryTag(a, pos: Vector3)
	if self.phase ~= "seek" or self.finished then
		return
	end
	local now = os.clock()
	if now - a.lastTag < R.TAG_COOLDOWN or now < a.stunUntil then
		return
	end
	a.lastTag = now
	local sroot = self:_root(a)
	if not sroot then
		return
	end
	local spos = sroot.Position
	if flatDist(pos, spos) > R.TAG_REACH + R.TAG_RADIUS then
		self.ctx.send(a.seat, "miss", { far = true })
		return
	end
	local best, bestD = nil, math.huge
	for _, h in ipairs(self.agents) do
		if h.role == "hider" and not h.found then
			local hp = self:_hiderPos(h)
			if hp then
				local d = flatDist(hp, pos)
				if d <= R.TAG_RADIUS and math.abs(hp.Y - pos.Y) <= 7 and flatDist(hp, spos) <= R.TAG_REACH and d < bestD then
					best, bestD = h, d
				end
			end
		end
	end
	if best then
		self:_found(best, a)
		return
	end
	local decoy, dd = nil, math.huge
	for _, dc in ipairs(self.decoys) do
		local d = flatDist(dc.pos, pos)
		if d <= R.TAG_RADIUS - 1 and math.abs(dc.pos.Y - pos.Y) <= 7 and flatDist(dc.pos, spos) <= R.TAG_REACH and d < dd then
			decoy, dd = dc, d
		end
	end
	if decoy then
		a.wrong += 1
		a.stunUntil = now + R.WRONG_STUN
		self:_applySeekerSpeed(a)
		self:_floatText(decoy.pos + Vector3.new(0, 2.5, 0), "❌ JUST A PROP!", C3(255, 90, 90), 1.6)
		self:_sound(decoy.pos, SND_BAD, 0.7, 80)
		self.ctx.broadcast("wrongTag", { seat = a.seat, pos = decoy.pos })
		self.ctx.send(a.seat, "stun", { dur = R.WRONG_STUN })
		task.delay(R.WRONG_STUN + 0.05, function()
			if not self.destroyed and not self.finished then
				self:_applySeekerSpeed(a)
			end
		end)
	else
		self.ctx.send(a.seat, "miss", {})
	end
end

function Game:OnAction(player: Player, seatIndex: number, action: any, data: any)
	if self.destroyed or self.finished or type(action) ~= "string" then
		return
	end
	local a = self.agents[seatIndex]
	if not a or a.isBot or a.player ~= player then
		return
	end
	local now = os.clock()
	if action == "pick" then
		if a.role ~= "hider" or a.found or self.phase ~= "hide" then
			return
		end
		if type(data) ~= "table" or not R.PropIndex(data.kind) then
			return
		end
		if now - a.lastPick < 0.5 then
			return
		end
		a.lastPick = now
		if self:_disguiseHuman(a, data.kind) then
			self.ctx.send(a.seat, "disguised", { kind = data.kind })
			self:_burst(self:_hiderPos(a) or self:_w(0, 2, 0), a.color, 20)
		end
	elseif action == "freeze" then
		if a.role ~= "hider" or a.found or (self.phase ~= "hide" and self.phase ~= "seek") or not a.disguise then
			return
		end
		if now - a.lastFreeze < R.FREEZE_COOLDOWN then
			return
		end
		self:_setFrozen(a, not a.frozen)
	elseif action == "ping" then
		if a.role ~= "hider" or a.found or self.phase ~= "seek" then
			return
		end
		local left = R.PING_COOLDOWN - (now - a.lastPing)
		if left > 0 then
			self.ctx.send(a.seat, "pingDenied", { left = left })
			return
		end
		self:_ping(a, false)
	elseif action == "tag" then
		if a.role ~= "seeker" or self.phase ~= "seek" then
			return
		end
		if type(data) ~= "table" or not validVec(data.pos) then
			return
		end
		self:_tryTag(a, data.pos)
	end
end

-- ---------------------------------------------------------------- bot seeker
function Game:_botPickTarget(a, from: Vector3, near: Vector3?, radius: number?)
	local now = os.clock()
	if not near then
		-- fresh ping leads come first
		local bestLead, bestI, bestD = nil, nil, math.huge
		for i, l in ipairs(a.leads) do
			if now - l.t < 15 then
				local d = flatDist(from, l.pos)
				if d < bestD then
					bestLead, bestI, bestD = l, i, d
				end
			end
		end
		if bestLead and bestI then
			table.remove(a.leads, bestI)
			return { pos = bestLead.pos, lead = true }
		end
	end
	local best, bestScore = nil, math.huge
	local function consider(ref, pos: Vector3)
		if near and flatDist(pos, near) > (radius or 16) then
			return
		end
		local score = flatDist(from, pos) + self.rng:NextNumber(0, 30)
		local seen = a.checked[ref]
		if seen and now - seen < 45 then
			score += 500
		end
		if score < bestScore then
			best, bestScore = { ref = ref, pos = pos, fromLead = near ~= nil }, score
		end
	end
	-- the bot sees props, not people: decoys and disguised hiders look alike
	for _, dc in ipairs(self.decoys) do
		consider(dc, dc.pos)
	end
	for _, h in ipairs(self.agents) do
		if h.role == "hider" and not h.found then
			local hp = self:_hiderPos(h)
			if hp then
				consider(h, hp)
			end
		end
	end
	if near and best and bestScore >= 500 then
		return nil -- everything around the lead was checked recently
	end
	return best
end

function Game:_botPlan(st, from: Vector3, to: Vector3)
	local goal = to
	local dir = Vector3.new(from.X - to.X, 0, from.Z - to.Z)
	if dir.Magnitude > 0.1 then
		goal = to + dir.Unit * 3.5
	end
	goal = Vector3.new(goal.X, self.groundY + 3, goal.Z)
	st.wps = { goal }
	st.wi = 1
	local path = self.path
	if path then
		local ok = pcall(function()
			path:ComputeAsync(from, goal)
		end)
		if ok and path.Status == Enum.PathStatus.Success then
			local list = {}
			for _, wp in ipairs(path:GetWaypoints()) do
				table.insert(list, wp.Position)
			end
			if #list > 0 then
				st.wps = list
				st.wi = math.min(2, #list)
			end
		end
	end
	st.stuckT = os.clock()
	st.bestD = math.huge
end

function Game:_botSeekerStep(a, st, hum: Humanoid, root: BasePart)
	local now = os.clock()
	local pos = root.Position
	if now < a.stunUntil or now < a.busyUntil then
		hum:MoveTo(pos)
		return
	end
	local t = st.target
	if not t then
		t = self:_botPickTarget(a, pos)
		st.target = t
		if not t then
			hum:MoveTo(pos)
			return
		end
		self:_botPlan(st, pos, t.pos)
		if self.destroyed or self.finished or st.target ~= t then
			return
		end
	end
	-- a moving prop is visible to anyone; keep tracking it
	if t.ref and t.ref.role == "hider" then
		local hp = self:_hiderPos(t.ref)
		if t.ref.found or not hp then
			st.target = nil
			return
		end
		if flatDist(hp, t.pos) > 6 then
			t.pos = hp
			self:_botPlan(st, pos, hp)
			if self.destroyed or self.finished then
				return
			end
		end
	end
	local d = flatDist(pos, t.pos)
	if d <= (t.lead and 7 or 6) then
		hum:MoveTo(pos)
		st.target = nil
		if t.lead then
			local nearT = self:_botPickTarget(a, pos, t.pos, 16)
			if nearT then
				st.target = nearT
				self:_botPlan(st, pos, nearT.pos)
			end
			return
		end
		-- "inspect" the prop for a moment, then decide
		local think = self.rng:NextNumber(0.6, 1.4)
		a.busyUntil = now + think
		a.checked[t.ref] = now
		local ref = t.ref
		local p
		if ref.role == "hider" then
			p = 0.6
			if not ref.isBot and not ref.frozen then
				p = 0.85 -- wobbling props are a giveaway
			end
		else
			p = 0.15
		end
		if t.fromLead then
			p = math.min(0.95, p + 0.2)
		end
		local aim = t.pos
		self:_floatText(pos + Vector3.new(0, 4, 0), "🔍 Hmm...", C3(255, 240, 180), think)
		task.delay(think, function()
			if self.destroyed or self.finished or not a.isBot or a.role ~= "seeker" then
				return
			end
			if self.rng:NextNumber() < p then
				local tp = aim
				if ref.role == "hider" and not ref.found then
					tp = self:_hiderPos(ref) or aim
				end
				self:_tryTag(a, tp)
			end
		end)
		return
	end
	-- follow waypoints
	local wps = st.wps or { t.pos }
	local wi = math.clamp(st.wi or 1, 1, #wps)
	local wp = wps[wi]
	if flatDist(pos, wp) < 3 and wi < #wps then
		wi += 1
		wp = wps[wi]
	end
	st.wi = wi
	hum:MoveTo(wp)
	-- stuck detection
	if d < (st.bestD or math.huge) - 1 then
		st.bestD = d
		st.stuckT = now
	elseif now - (st.stuckT or now) > 2.5 then
		hum.Jump = true
		if now - st.stuckT > 5 then
			if t.ref then
				a.checked[t.ref] = now
			end
			st.target = nil
		end
	end
end

function Game:_botSeekerLoop(a)
	if a.loopRunning then
		return
	end
	a.loopRunning = true
	local st = { target = nil, wps = nil, wi = 1, stuckT = 0, bestD = math.huge }
	while not self.destroyed and not self.finished and a.isBot and a.role == "seeker" do
		if self.phase == "seek" then
			local model = a.botModel
			local hum = model and model:FindFirstChildOfClass("Humanoid")
			local root = model and model:FindFirstChild("HumanoidRootPart")
			if hum and root and root:IsA("BasePart") then
				hum.WalkSpeed = (os.clock() < a.stunUntil) and R.STUN_SPEED or self:_seekerSpeed()
				self:_botSeekerStep(a, st, hum, root)
			end
		end
		task.wait(0.2)
	end
	a.loopRunning = false
end

-- ---------------------------------------------------------------- phases
function Game:_setPhase(name: string, duration: number)
	self.phase = name
	self.phaseEnds = os.clock() + duration
	self.ctx.broadcast("phase", { phase = name, duration = duration })
end

-- Runs until the phase timer expires. Returns false if the match ended.
function Game:_runPhase(name: string, duration: number, tick: ((number, number) -> ())?): boolean
	self:_setPhase(name, duration)
	local last = os.clock()
	local lastClock = 0
	while not self.destroyed and not self.finished do
		local now = os.clock()
		if now >= self.phaseEnds then
			break
		end
		if tick then
			tick(now - last, now)
		end
		last = now
		if now - lastClock >= 1 then
			lastClock = now
			self.ctx.broadcast("clock", { phase = name, left = math.max(0, self.phaseEnds - now), chase = self.chase })
		end
		task.wait(0.1)
	end
	return not self.destroyed and not self.finished
end

function Game:_seekTick(dt: number, now: number)
	local left = self.phaseEnds - now
	if not self.chase and left <= R.CHASE_TIME then
		self.chase = true
		self.lastChasePing = now - R.CHASE_PING_EVERY + 2
		self.ctx.broadcast("chase", { left = left })
		local sk = self:_seeker()
		if sk then
			self:_applySeekerSpeed(sk)
		end
	end
	local chasePing = false
	if self.chase and now - self.lastChasePing >= R.CHASE_PING_EVERY then
		self.lastChasePing = now
		chasePing = true
	end
	for _, a in ipairs(self.agents) do
		if a.role == "hider" and not a.found then
			if chasePing then
				self:_ping(a, true)
			elseif now - a.lastPingAt >= R.AUTO_PING_AFTER then
				self:_ping(a, true)
			elseif a.isBot and now - a.lastPing >= R.PING_COOLDOWN and self.rng:NextNumber() < 0.002 then
				self:_ping(a, false)
			end
			if not a.isBot then
				self:_hiderTick(a, dt, now)
			end
		end
	end
end

function Game:_hiderTick(a, dt: number, now: number)
	local root = self:_root(a)
	if not root then
		return
	end
	local pos = root.Position
	a.lastKnown = pos
	local moved = 0
	if a.lastRoot then
		moved = flatDist(pos, a.lastRoot)
	end
	a.lastRoot = pos
	local moving = dt > 0 and (moved / dt) > 1.5
	if a.frozen then
		a.stamina += R.STAMINA_REGEN_FROZEN * dt
	elseif moving then
		a.stamina -= R.STAMINA_DRAIN * dt
	else
		a.stamina += R.STAMINA_REGEN * dt
	end
	a.stamina = math.clamp(a.stamina, 0, R.STAMINA_MAX)
	if not a.exhausted and a.stamina <= 0 then
		a.exhausted = true
		self:_setHumanSpeed(a, 0, 0)
		self.ctx.send(a.seat, "winded", {})
		self:_sendStamina(a, true)
	elseif a.exhausted and a.stamina >= R.STAMINA_RECOVER then
		a.exhausted = false
		self:_setHumanSpeed(a, R.HIDER_SPEED, 0)
		self:_sendStamina(a, true)
	end
	-- unfrozen props wobble — that's what a sharp-eyed seeker looks for
	if a.weld and a.baseC0 and a.weld.Parent then
		if a.frozen then
			a.weld.C0 = a.baseC0
		else
			local amp = moving and 0.14 or 0.05
			local t = now * (moving and 9 or 3.5) + a.seat
			a.weld.C0 = a.baseC0 * CFrame.Angles(math.sin(t) * amp, 0, math.cos(t * 1.3) * amp)
		end
	end
	self:_sendStamina(a, false)
end

function Game:_matchLoop()
	local ctx = self.ctx
	-- INTRO: everyone into place, frozen
	local ring = 0
	local nHiders = math.max(1, #self.agents - 1)
	for _, a in ipairs(self.agents) do
		if a.role == "seeker" then
			if a.isBot then
				self:_spawnBotSeeker(a, self.seekerSpawn)
			else
				ctx.teleport(a.seat, self.seekerSpawn)
				ctx.setMovement(a.seat, false)
			end
		else
			ring += 1
			local ang = (ring / nHiders) * math.pi * 2
			local p = Vector3.new(math.cos(ang) * 16, 3, math.sin(ang) * 16)
			if not a.isBot then
				ctx.teleport(a.seat, ctx.origin * CFrame.lookAt(p, p * 2 - Vector3.new(0, 3, 0)))
				ctx.setMovement(a.seat, false)
			end
		end
	end
	if self.destroyed then
		return
	end
	local sk = self:_seeker()
	if sk and not sk.isBot then
		task.delay(0.6, function()
			if not self.destroyed and not self.finished then
				self:_seekerTag(sk)
			end
		end)
	end
	ctx.broadcast("banner", { text = "🌿 HIDE & SEEK GARDEN!", color = C3(150, 230, 90), seconds = 2 })
	if not self:_runPhase("intro", R.INTRO_TIME) then
		return
	end

	-- HIDE: hiders scatter + pick a prop, seeker locked in the shed
	for _, a in ipairs(self.agents) do
		if a.role == "hider" then
			if a.isBot then
				local delayT = self.rng:NextNumber(1.5, R.HIDE_TIME * 0.5)
				task.delay(delayT, function()
					if self.destroyed or self.finished or a.found or a.botProp or not a.isBot then
						return
					end
					self:_spawnBotHider(a, nil, nil)
				end)
			else
				ctx.setMovement(a.seat, true)
				self:_setHumanSpeed(a, R.HIDE_PHASE_SPEED, 50)
			end
		end
	end
	ctx.broadcast("banner", { text = "HIDE!", color = C3(120, 230, 120), seconds = 1.6 })
	if not self:_runPhase("hide", R.HIDE_TIME) then
		return
	end

	-- SEEK
	for _, a in ipairs(self.agents) do
		if a.role == "hider" and not a.found then
			if a.isBot then
				if not a.botProp then
					self:_spawnBotHider(a, nil, nil)
				end
			else
				if not a.disguise then
					local kind = a.kind or self:_randomKind()
					a.kind = kind
					if self:_disguiseHuman(a, kind) then
						ctx.send(a.seat, "disguised", { kind = kind, auto = true })
					end
				end
				self:_setHumanSpeed(a, R.HIDER_SPEED, 0)
				a.stamina = R.STAMINA_MAX
				self:_sendStamina(a, true)
			end
			a.lastPingAt = os.clock()
		end
	end
	if self.door and self.door.Parent then
		local door = self.door
		self:_sound(door.Position, SND_DOOR, 1, 120)
		TweenService:Create(door, TweenInfo.new(1.2, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { CFrame = door.CFrame + Vector3.new(0, 8.6, 0) }):Play()
	end
	self.seekStart = os.clock()
	self.phase = "seek" -- so the speed helper below sees the new phase
	if sk then
		if sk.isBot then
			task.spawn(function()
				self:_botSeekerLoop(sk)
			end)
		else
			ctx.setMovement(sk.seat, true)
			self:_applySeekerSpeed(sk)
		end
	end
	ctx.broadcast("banner", { text = "READY OR NOT...", color = C3(255, 200, 60), seconds = 1.8 })
	self:_broadcastStatus()
	if not self:_runPhase("seek", R.SEEK_TIME, function(dt, now)
		self:_seekTick(dt, now)
	end) then
		return
	end
	self:_endRound("time")
end

function Game:_restoreHumans()
	for _, a in ipairs(self.agents) do
		if a.player then
			self:_clearDisguise(a)
			self:_showCharacter(a)
			local root = self:_root(a)
			if root then
				root.Anchored = false
			end
			a.frozen = false
		end
	end
end

function Game:_ranking(winner: string)
	local hiders = {}
	for _, a in ipairs(self.agents) do
		if a.role == "hider" then
			table.insert(hiders, a)
		end
	end
	table.sort(hiders, function(x, y)
		if x.survival ~= y.survival then
			return x.survival > y.survival
		end
		if x.pings ~= y.pings then
			return x.pings > y.pings
		end
		return x.seat < y.seat
	end)
	local ranking = {}
	if winner == "seeker" then
		table.insert(ranking, self.seekerSeat)
	end
	-- a seeker who didn't find everyone still beats the hiders they caught
	local placed = winner == "seeker"
	for _, h in ipairs(hiders) do
		if h.found and not placed then
			placed = true
			table.insert(ranking, self.seekerSeat)
		end
		table.insert(ranking, h.seat)
	end
	if not placed then
		table.insert(ranking, self.seekerSeat)
	end
	return ranking
end

function Game:_endRound(reason: string)
	if self.finished or self.destroyed then
		return
	end
	self.finished = true
	self.phase = "over"
	local now = os.clock()
	local winner = (self:_hidersLeft() > 0) and "hiders" or "seeker"
	local reveal = {}
	for _, a in ipairs(self.agents) do
		if a.role == "hider" and not a.found then
			a.survival = (self.seekStart > 0) and math.max(0, now - self.seekStart) or 0
			local p = self:_hiderPos(a)
			if p then
				table.insert(reveal, { seat = a.seat, pos = p })
				self:_burst(p, a.color, 30)
				self:_floatText(p + Vector3.new(0, 3, 0), "🌟 SURVIVED! " .. a.name, C3(140, 255, 140), 3)
			end
		end
	end
	self:_restoreHumans()
	for _, a in ipairs(self.agents) do
		if a.player then
			self.ctx.setMovement(a.seat, true)
		end
	end
	local sk = self:_seeker()
	if sk and sk.botModel then
		local hum = sk.botModel:FindFirstChildOfClass("Humanoid")
		local root = self:_root(sk)
		if hum and root then
			hum:MoveTo(root.Position)
		end
	end
	self:_sound(self:_w(0, 6, 0), SND_WIN, 1, 400)
	local ranking = self:_ranking(winner)
	self.ctx.broadcast("result", {
		winner = winner,
		reason = reason,
		seeker = self.seekerSeat,
		reveal = reveal,
		ranking = ranking,
	})
	task.delay(3.5, function()
		if not self.destroyed then
			self.ctx.finish(ranking)
		end
	end)
end

-- ---------------------------------------------------------------- contract
function Game:Start()
	if self.destroyed then
		return
	end
	local ctx = self.ctx
	ctx.broadcast("setup", {
		seeker = self.seekerSeat,
		hideTime = R.HIDE_TIME,
		seekTime = R.SEEK_TIME,
		chaseTime = R.CHASE_TIME,
	})
	-- re-apply disguises / seeker tag if a human respawns mid-round
	for _, a in ipairs(self.agents) do
		if a.player then
			local plr = a.player
			table.insert(
				self.conns,
				plr.CharacterAdded:Connect(function()
					task.wait(0.5)
					if self.destroyed or self.finished or a.player ~= plr then
						return
					end
					a.saved = nil
					a.savedHum = nil
					a.savedDisplay = nil
					a.hiddenChar = nil
					a.frozen = false
					a.lastRoot = nil
					self:_clearDisguise(a)
					if a.role == "seeker" then
						self:_seekerTag(a)
						if self.phase == "seek" then
							self:_applySeekerSpeed(a)
						end
					elseif a.found then
						self.ctx.teleport(a.seat, self:_nextStandCF())
						self.ctx.setMovement(a.seat, false)
					elseif a.kind and (self.phase == "hide" or self.phase == "seek") then
						self:_disguiseHuman(a, a.kind)
						if self.phase == "seek" then
							self:_setHumanSpeed(a, a.exhausted and 0 or R.HIDER_SPEED, 0)
						end
					end
					self.ctx.send(a.seat, "freeze", { on = false })
				end)
			)
		end
	end
	task.spawn(function()
		local ok, err = pcall(function()
			self:_matchLoop()
		end)
		if not ok then
			warn("[HideGarden] match loop error", err)
			if not self.destroyed and not self.finished then
				self:_endRound("error")
			end
		end
	end)
	task.delay(R.MATCH_CAP, function()
		if not self.destroyed and not self.finished then
			self:_endRound("cap")
		end
	end)
end

function Game:OnPlayerLeft(player: Player, seatIndex: number)
	local a = self.agents[seatIndex]
	if not a then
		return
	end
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	local rootPos = (root and root:IsA("BasePart")) and root.Position or a.lastKnown
	-- give the departing player their normal look back (forfeit case)
	self:_clearDisguise(a)
	self:_showCharacter(a)
	if root and root:IsA("BasePart") then
		root.Anchored = false
	end
	a.frozen = false
	a.isBot = true
	a.player = nil
	a.name = self.ctx.seats[seatIndex] and self.ctx.seats[seatIndex].name or a.name
	if self.destroyed or self.finished then
		return
	end
	self.ctx.broadcast("takeover", { seat = seatIndex, name = a.name })
	if a.role == "seeker" then
		local cf = self.seekerSpawn
		if self.phase == "seek" and rootPos then
			cf = CFrame.new(Vector3.new(rootPos.X, self.groundY + 3, rootPos.Z))
		end
		task.spawn(function()
			self:_spawnBotSeeker(a, cf)
			if self.destroyed or self.finished then
				return
			end
			if self.phase == "seek" then
				self:_botSeekerLoop(a)
			end
			-- if we're still in intro/hide, _matchLoop starts the loop at SEEK
		end)
	elseif a.found then
		self:_standFigure(a)
	elseif self.phase == "seek" then
		local p = rootPos and Vector3.new(rootPos.X, self.groundY, rootPos.Z) or nil
		self:_spawnBotHider(a, p, a.kind)
	else
		-- intro / hide: the bot picks its own spot before SEEK starts
		self:_spawnBotHider(a, nil, nil)
	end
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
	if self.seekerTagGui then
		self.seekerTagGui:Destroy()
		self.seekerTagGui = nil
	end
	for _, a in ipairs(self.agents) do
		if a.botModel then
			a.botModel:Destroy()
			a.botModel = nil
		end
		if a.botProp then
			a.botProp:Destroy()
			a.botProp = nil
		end
	end
end

return Game
