-- Mystery at Mallow Manor — server module (game id "manor").
-- A walk-around deduction game: detectives (real avatars / bot NPCs) roam a
-- spooky-funny 3D manor, step into rooms on their turn to make suggestions,
-- summon suspect statues, privately disprove, grab Clue Hunt whispers, and
-- race to the Grand Hall envelope to accuse.
--
-- Security: the solution and other seats' hands never leave this module until
-- the match is over (Reveal). Every client action is validated.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Debris = game:GetService("Debris")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Rules = require(Shared:WaitForChild("Rules"):WaitForChild("ManorRules"))

local Game = {}
Game.__index = Game

local MOVE_TIME = 25
local PICK_TIME = 20
local SHOW_TIME = 15
local POST_TIME = 10
local ACCUSE_TIME = 25
local MATCH_CAP = 20 * 60
local CLUE_INTERVAL = 60
local FIRST_CLUE = 35
local MAX_WHISPERS = 2
local BOT_SPEED = 26

local V3 = Vector3.new
local function C(x: number, y: number, z: number): CFrame
	return CFrame.new(x, y, z)
end
local VERT = CFrame.Angles(0, 0, math.pi / 2) -- cylinder axis X -> Y

local WALL = Color3.fromRGB(78, 56, 74)
local TRIM = Color3.fromRGB(205, 160, 70)
local FLOOR = Color3.fromRGB(58, 40, 32)
local CARPET = Color3.fromRGB(125, 28, 45)
local WOOD = Color3.fromRGB(96, 62, 38)
local DARKWOOD = Color3.fromRGB(58, 36, 24)
local GOLD = Color3.fromRGB(230, 185, 60)
local WARM = Color3.fromRGB(255, 205, 150)
local GLASS = Color3.fromRGB(55, 65, 115)

local SKINS = {
	Color3.fromRGB(255, 220, 180),
	Color3.fromRGB(200, 140, 100),
	Color3.fromRGB(240, 200, 160),
	Color3.fromRGB(255, 226, 205),
	Color3.fromRGB(230, 180, 140),
	Color3.fromRGB(140, 95, 70),
}

---------------------------------------------------------------------------
-- construction helpers
---------------------------------------------------------------------------
function Game:_p(size: Vector3, rel: CFrame, color: Color3, mat: Enum.Material?, parent: Instance?): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.Size = size
	p.CFrame = self.origin * rel
	p.Color = color
	p.Material = mat or Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent or self.world
	return p
end

function Game:_light(part: BasePart, range: number, brightness: number, color: Color3?)
	local l = Instance.new("PointLight")
	l.Range = range
	l.Brightness = brightness
	l.Color = color or WARM
	l.Shadows = false
	l.Parent = part
	return l
end

function Game:_billboard(rel: Vector3, text: string, color: Color3, w: number, h: number, maxDist: number)
	local anchor = self:_p(V3(0.2, 0.2, 0.2), CFrame.new(rel), Color3.new(), nil)
	anchor.Transparency = 1
	anchor.CanCollide = false
	anchor.CanQuery = false
	anchor.CanTouch = false
	local bb = Instance.new("BillboardGui")
	bb.Size = UDim2.fromOffset(w, h)
	bb.MaxDistance = maxDist
	bb.LightInfluence = 0
	bb.Parent = anchor
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Size = UDim2.fromScale(1, 1)
	l.Font = Enum.Font.FredokaOne
	l.TextScaled = true
	l.TextColor3 = color
	l.Text = text
	l.TextStrokeTransparency = 0
	l.TextStrokeColor3 = Color3.fromRGB(15, 12, 28)
	l.Parent = bb
	return anchor, l
end

-- Axis-aligned wall from (x0,z0) to (x1,z1); optional door gap centred at `gap`.
function Game:_wall(x0: number, z0: number, x1: number, z1: number, gap: number?)
	local H = Rules.WALL_H
	local horizontal = math.abs(z1 - z0) < 0.01
	local function seg(a: number, b: number)
		if b - a < 0.2 then
			return
		end
		if horizontal then
			self:_p(V3(b - a + 1, H, 1), C((a + b) / 2, H / 2, z0), WALL, Enum.Material.Wood)
		else
			self:_p(V3(1, H, b - a + 1), C(x0, H / 2, (a + b) / 2), WALL, Enum.Material.Wood)
		end
	end
	local a, b
	if horizontal then
		a, b = math.min(x0, x1), math.max(x0, x1)
	else
		a, b = math.min(z0, z1), math.max(z0, z1)
	end
	if not gap then
		seg(a, b)
		return
	end
	local hw = Rules.DOOR_W / 2
	seg(a, gap - hw - 0.5)
	seg(gap + hw + 0.5, b)
	local lintelH = H - 11
	if horizontal then
		self:_p(V3(Rules.DOOR_W, lintelH, 1), C(gap, 11 + lintelH / 2, z0), WALL, Enum.Material.Wood)
		self:_p(V3(Rules.DOOR_W + 1.2, 0.6, 1.3), C(gap, 11, z0), TRIM, Enum.Material.Metal)
		self:_p(V3(0.6, 11, 1.3), C(gap - hw - 0.3, 5.5, z0), TRIM, Enum.Material.Metal)
		self:_p(V3(0.6, 11, 1.3), C(gap + hw + 0.3, 5.5, z0), TRIM, Enum.Material.Metal)
	else
		self:_p(V3(1, lintelH, Rules.DOOR_W), C(x0, 11 + lintelH / 2, gap), WALL, Enum.Material.Wood)
		self:_p(V3(1.3, 0.6, Rules.DOOR_W + 1.2), C(x0, 11, gap), TRIM, Enum.Material.Metal)
		self:_p(V3(1.3, 11, 0.6), C(x0, 5.5, gap - hw - 0.3), TRIM, Enum.Material.Metal)
		self:_p(V3(1.3, 11, 0.6), C(x0, 5.5, gap + hw + 0.3), TRIM, Enum.Material.Metal)
	end
end

-- Room-local frame: u along the back wall, v = distance from the back wall.
function Game:_frame(i: number)
	local r = Rules.ROOMS[i]
	local x0, x1, z0, z1 = r.rect[1], r.rect[2], r.rect[3], r.rect[4]
	local c = V3((x0 + x1) / 2, 0, (z0 + z1) / 2)
	local b, hw, hd
	if r.door == "S" then
		b, hw, hd = V3(0, 0, -1), (x1 - x0) / 2, (z1 - z0) / 2
	elseif r.door == "N" then
		b, hw, hd = V3(0, 0, 1), (x1 - x0) / 2, (z1 - z0) / 2
	elseif r.door == "E" then
		b, hw, hd = V3(-1, 0, 0), (z1 - z0) / 2, (x1 - x0) / 2
	else
		b, hw, hd = V3(1, 0, 0), (z1 - z0) / 2, (x1 - x0) / 2
	end
	return { c = c, a = V3(-b.Z, 0, b.X), b = b, hw = hw, hd = hd }
end

function Game:_rcf(f, u: number, y: number, v: number): CFrame
	local p = f.c + f.a * u + f.b * (f.hd - v)
	local pos = V3(p.X, y, p.Z)
	return CFrame.lookAt(pos, pos - f.b)
end

---------------------------------------------------------------------------
-- the manor
---------------------------------------------------------------------------
function Game:_decorate(i: number)
	local f = self.frames[i]
	local function box(u, y, v, sx, sy, sz, color, mat, extra: CFrame?)
		return self:_p(V3(sx, sy, sz), self:_rcf(f, u, y, v) * (extra or CFrame.new()), color, mat)
	end
	local function ball(u, y, v, d, color, mat)
		local p = box(u, y, v, d, d, d, color, mat)
		p.Shape = Enum.PartType.Ball
		return p
	end
	local function cyl(u, y, v, h, d, color, mat)
		local p = box(u, y, v, h, d, d, color, mat, VERT)
		p.Shape = Enum.PartType.Cylinder
		return p
	end
	local rng = Random.new(i * 77)
	local hw, hd = f.hw, f.hd

	-- rug + chandelier (every room)
	if i ~= 8 then
		box(0, 0.25, hd, hw * 1.0, 0.1, hd * 0.8, Rules.ROOMS[i].color:Lerp(CARPET, 0.5), Enum.Material.Fabric)
	end
	local lamp = ball(0, 13.5, hd, 1.4, WARM, Enum.Material.Neon)
	lamp.CanCollide = false
	self:_light(lamp, 48, 1.7)
	cyl(0, 14.8, hd, 2.6, 0.2, GOLD, Enum.Material.Metal).CanCollide = false

	if i == 1 then -- Gloomhouse
		for _, u in ipairs({ -14, 0, 14 }) do
			box(u, 1.5, 3, 8, 3, 4, WOOD, Enum.Material.Wood)
			ball(u, 4.5, 3, 4.5, Color3.fromRGB(50, 140, 60), Enum.Material.Grass)
			ball(u + 1.5, 6.3, 3, 1, Color3.fromRGB(240, 90, 160), Enum.Material.Neon)
		end
		local pane = box(0, 9, 0.8, hw * 1.6, 8, 0.3, Color3.fromRGB(150, 210, 220), Enum.Material.Glass)
		pane.Transparency = 0.45
		cyl(-(hw - 4), 2.5, 26, 5, 1, Color3.fromRGB(40, 120, 50), Enum.Material.Grass)
		ball(-(hw - 4), 6, 26, 4, Color3.fromRGB(70, 170, 70), Enum.Material.Grass)
		ball(-(hw - 4), 6, 24.6, 2.4, Color3.fromRGB(200, 40, 60), Enum.Material.SmoothPlastic)
	elseif i == 2 then -- Whispering Library
		for _, u in ipairs({ -21, -7, 7, 21 }) do
			box(u, 6, 1.5, 12, 12, 3, DARKWOOD, Enum.Material.Wood)
			for _, y in ipairs({ 2.5, 5.5, 8.5, 11 }) do
				local col = Color3.fromHSV(rng:NextNumber(), 0.6, 0.7)
				box(u, y, 3.2, 11, 2.2, 0.4, col, Enum.Material.SmoothPlastic)
			end
		end
		box(-10, 1, 22, 5, 2, 5, Color3.fromRGB(150, 30, 40), Enum.Material.Fabric)
		box(-10, 3, 19.8, 5, 4, 1, Color3.fromRGB(150, 30, 40), Enum.Material.Fabric)
		cyl(12, 1.5, 22, 3, 0.6, GOLD, Enum.Material.Metal)
		ball(12, 4.2, 22, 3, Color3.fromRGB(60, 120, 200), Enum.Material.SmoothPlastic)
	elseif i == 3 then -- Portrait Gallery
		for _, u in ipairs({ -20, 0, 20 }) do
			box(u, 8, 0.6, 10, 8, 0.4, GOLD, Enum.Material.Metal)
			box(u, 8, 0.85, 8.4, 6.4, 0.2, Color3.fromHSV(rng:NextNumber(), 0.5, 0.6), Enum.Material.SmoothPlastic)
			ball(u, 8.6, 0.95, 2, Color3.fromRGB(240, 210, 180), Enum.Material.SmoothPlastic)
		end
		cyl(0, 2, 18, 4, 2.4, Color3.fromRGB(235, 235, 230), Enum.Material.Marble)
		ball(0, 5, 18, 2.4, Color3.fromRGB(235, 235, 230), Enum.Material.Marble)
		cyl(-6, 1.5, 12, 3, 0.4, GOLD, Enum.Material.Metal)
		cyl(6, 1.5, 12, 3, 0.4, GOLD, Enum.Material.Metal)
		box(0, 2.6, 12, 12, 0.3, 0.3, Color3.fromRGB(170, 20, 40), Enum.Material.Fabric)
	elseif i == 4 then -- Stargazer Observatory
		box(0, 8, 0.6, 40, 10, 0.3, Color3.fromRGB(15, 20, 50), Enum.Material.SmoothPlastic)
		for _ = 1, 14 do
			local s = ball(rng:NextNumber(-18, 18), rng:NextNumber(4, 12), 0.9, rng:NextNumber(0.4, 0.8), Color3.fromRGB(255, 240, 170), Enum.Material.Neon)
			s.CanCollide = false
		end
		cyl(-10, 2.5, 12, 5, 1, DARKWOOD, Enum.Material.Wood)
		box(-10, 6, 12, 10, 2, 2, Color3.fromRGB(180, 150, 60), Enum.Material.Metal, CFrame.Angles(0, 0, math.rad(30)))
		ball(12, 5, 20, 4, Color3.fromRGB(230, 130, 60), Enum.Material.SmoothPlastic)
		local ring = box(12, 5, 20, 0.2, 7, 7, Color3.fromRGB(220, 200, 150), Enum.Material.SmoothPlastic, CFrame.Angles(0, 0, math.rad(70)))
		ring.Shape = Enum.PartType.Cylinder
		cyl(12, 1.5, 20, 3, 0.5, GOLD, Enum.Material.Metal)
	elseif i == 5 then -- Pudding Kitchen
		box(6, 2, 2.5, 24, 4, 5, Color3.fromRGB(235, 235, 230), Enum.Material.Marble)
		box(-14, 2, 2.5, 8, 4, 5, Color3.fromRGB(30, 30, 35), Enum.Material.Metal)
		cyl(-16, 4.05, 2.5, 0.1, 2, Color3.fromRGB(255, 120, 30), Enum.Material.Neon)
		cyl(-12, 4.05, 2.5, 0.1, 2, Color3.fromRGB(255, 120, 30), Enum.Material.Neon)
		cyl(-12, 5, 2.5, 2, 2.2, Color3.fromRGB(150, 150, 160), Enum.Material.Metal)
		cyl(10, 2, 20, 4, 8, Color3.fromRGB(120, 70, 35), Enum.Material.SmoothPlastic)
		cyl(10, 4.3, 20, 0.6, 8.4, Color3.fromRGB(250, 240, 220), Enum.Material.SmoothPlastic)
		ball(10, 5.2, 20, 1.4, Color3.fromRGB(220, 20, 40), Enum.Material.SmoothPlastic)
	elseif i == 6 then -- Velvet Music Room
		box(0, 1.5, 7, 9, 3, 5, Color3.fromRGB(20, 20, 24), Enum.Material.SmoothPlastic)
		box(0, 3.15, 9.8, 9, 0.3, 0.8, Color3.fromRGB(245, 245, 245), Enum.Material.SmoothPlastic)
		box(0, 5, 6, 9, 0.3, 5, Color3.fromRGB(20, 20, 24), Enum.Material.SmoothPlastic, CFrame.Angles(math.rad(-35), 0, 0))
		for _, u in ipairs({ -14, 14 }) do
			cyl(u, 2, 16, 4, 0.3, GOLD, Enum.Material.Metal)
			box(u, 4.3, 16, 2, 1.4, 0.2, Color3.fromRGB(30, 30, 30), Enum.Material.Metal, CFrame.Angles(math.rad(-20), 0, 0))
		end
		box(-16, 1, 3, 3, 2, 3, DARKWOOD, Enum.Material.Wood)
		ball(-16, 3.4, 3, 2.6, GOLD, Enum.Material.Metal)
	elseif i == 7 then -- Cobweb Cellar
		for _, u in ipairs({ -20, -11, -2, 7 }) do
			local barrel = box(u, 2.5, 3, 5, 5, 5, WOOD, Enum.Material.Wood)
			barrel.Shape = Enum.PartType.Cylinder
		end
		box(20, 5, 1.5, 10, 10, 3, DARKWOOD, Enum.Material.Wood)
		for y = 2, 9, 2.4 do
			box(20, y, 3.1, 9, 0.6, 0.3, Color3.fromRGB(90, 20, 40), Enum.Material.Glass)
		end
		for _, u in ipairs({ -(hw - 3), hw - 3 }) do
			local web = box(u, 13, 1.5, 5, 5, 0.1, Color3.fromRGB(240, 240, 240), Enum.Material.SmoothPlastic, CFrame.Angles(0, 0, math.rad(45)))
			web.Transparency = 0.5
			web.CanCollide = false
		end
	elseif i == 8 then -- Moonlit Ballroom
		for gx = -3, 2 do
			for gz = 0, 5 do
				local col = ((gx + gz) % 2 == 0) and Color3.fromRGB(240, 240, 245) or Color3.fromRGB(30, 30, 40)
				box(gx * 6 + 3, 0.25, 12 + gz * 6, 6, 0.1, 6, col, Enum.Material.Marble)
			end
		end
		local moon = box(0, 9, 0.7, 0.4, 12, 12, Color3.fromRGB(255, 250, 200), Enum.Material.Neon, CFrame.Angles(0, math.pi / 2, 0))
		moon.Shape = Enum.PartType.Cylinder
		self:_light(moon, 30, 1, Color3.fromRGB(180, 200, 255))
		local disco = ball(0, 11.5, hd, 2.6, Color3.fromRGB(220, 220, 240), Enum.Material.Foil)
		disco.CanCollide = false
	elseif i == 9 then -- Trophy Den
		box(0, 4, 1.5, 12, 8, 3, Color3.fromRGB(120, 60, 50), Enum.Material.Brick)
		box(0, 2.2, 3.05, 6, 4, 0.2, Color3.fromRGB(15, 10, 10), Enum.Material.SmoothPlastic)
		local fireHolder = box(0, 1, 2.3, 4, 1, 1, Color3.fromRGB(40, 20, 10), Enum.Material.Wood)
		local fire = Instance.new("Fire")
		fire.Size = 4
		fire.Heat = 6
		fire.Parent = fireHolder
		self:_light(fireHolder, 22, 2, Color3.fromRGB(255, 140, 60))
		box(20, 5, 1.5, 16, 0.6, 3, DARKWOOD, Enum.Material.Wood)
		for _, u in ipairs({ 14, 20, 26 }) do
			cyl(u, 6.3, 1.5, 2, 0.8, GOLD, Enum.Material.Metal)
			ball(u, 7.8, 1.5, 1.5, GOLD, Enum.Material.Metal)
		end
		for _, u in ipairs({ -7, 7 }) do
			box(u, 1, 14, 5, 2, 5, Color3.fromRGB(90, 30, 25), Enum.Material.Fabric)
			box(u, 3, 11.8, 5, 4, 1, Color3.fromRGB(90, 30, 25), Enum.Material.Fabric)
		end
	end
end

function Game:_buildGrandHall()
	-- floor + carpets
	self:_p(V3(99, 0.2, 51), C(0, 0.1, 0), Color3.fromRGB(205, 200, 190), Enum.Material.Marble)
	self:_p(V3(8, 0.1, 51), C(0, 0.25, 0), CARPET, Enum.Material.Fabric)
	self:_p(V3(99, 0.1, 8), C(0, 0.26, 0), CARPET, Enum.Material.Fabric)
	-- pillars
	for _, x in ipairs({ -44, 44 }) do
		for _, z in ipairs({ -20, 20 }) do
			local pil = self:_p(V3(16, 3, 3), C(x, 8, z) * VERT, Color3.fromRGB(230, 225, 215), Enum.Material.Marble)
			pil.Shape = Enum.PartType.Cylinder
		end
	end
	-- chandeliers
	for _, x in ipairs({ -22, 22 }) do
		local ch = self:_p(V3(2, 2, 2), C(x, 13.5, 0), WARM, Enum.Material.Neon)
		ch.Shape = Enum.PartType.Ball
		ch.CanCollide = false
		self:_light(ch, 55, 1.8)
	end
	-- envelope pedestal
	local env = Rules.ENVELOPE
	local ped = self:_p(V3(4.4, 5, 5), C(0, 2.2, 0) * VERT, Color3.fromRGB(70, 40, 60), Enum.Material.Marble)
	ped.Shape = Enum.PartType.Cylinder
	self:_p(V3(0.3, 5.6, 5.6), C(0, 4.45, 0) * VERT, GOLD, Enum.Material.Metal).Shape = Enum.PartType.Cylinder
	local body = self:_p(V3(3.4, 0.3, 2.4), CFrame.new(env), Color3.fromRGB(245, 235, 210), Enum.Material.SmoothPlastic)
	body.Name = "Envelope"
	local hinge = C(env.X, env.Y + 0.19, env.Z - 1.2)
	self.flapClosed = self.origin * hinge * C(0, 0, 0.65)
	self.flapOpen = self.origin * hinge * CFrame.Angles(math.rad(-110), 0, 0) * C(0, 0, 0.65)
	local flap = Instance.new("Part")
	flap.Anchored = true
	flap.CanCollide = false
	flap.Size = V3(3.4, 0.08, 1.3)
	flap.Color = Color3.fromRGB(235, 222, 190)
	flap.Material = Enum.Material.SmoothPlastic
	flap.CFrame = self.flapClosed
	flap.Parent = self.world
	self.flap = flap
	local seal = self:_p(V3(0.6, 0.6, 0.6), C(env.X, env.Y + 0.2, env.Z + 0.7), Color3.fromRGB(180, 20, 30), Enum.Material.SmoothPlastic)
	seal.Shape = Enum.PartType.Ball
	self.envLight = self:_light(body, 16, 0, GOLD)
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Make Accusation"
	prompt.ObjectText = "✉️ The Sealed Envelope"
	prompt.HoldDuration = 0.6
	prompt.MaxActivationDistance = 12
	prompt.RequiresLineOfSight = false
	prompt.Parent = ped
	table.insert(
		self.conns,
		prompt.Triggered:Connect(function(player)
			self:_onEnvelopePrompt(player)
		end)
	)
	self:_billboard(V3(0, 9, 0), "✉️ THE ENVELOPE · accuse here!", GOLD, 300, 40, 70)

	-- suspect line-up pedestals + evidence table
	for k = 1, 6 do
		local x = -25 + (k - 1) * 10
		local disc = self:_p(V3(0.6, 5, 5), C(x, 0.3, -18) * VERT, Color3.fromRGB(60, 50, 70), Enum.Material.Marble)
		disc.Shape = Enum.PartType.Cylinder
	end
	-- two evidence tables with a walkway between them (south door path)
	for _, sx in ipairs({ -1, 1 }) do
		self:_p(V3(26, 0.6, 5), C(sx * 19, 2.7, 18), DARKWOOD, Enum.Material.Wood)
		for _, x in ipairs({ 7, 31 }) do
			self:_p(V3(1, 2.4, 4), C(sx * x, 1.2, 18), DARKWOOD, Enum.Material.Wood)
		end
	end
	self:_billboard(V3(0, 12, -18), "🕵️ THE SUSPECTS", Color3.fromRGB(255, 255, 255), 260, 40, 80)
	self:_billboard(V3(0, 7.5, 18), "🧪 EVIDENCE", Color3.fromRGB(255, 255, 255), 200, 34, 80)
end

function Game:_buildWindows()
	self.windows = {}
	local function window(x: number, z: number, yaw: number)
		local cf = C(x, 8, z) * CFrame.Angles(0, yaw, 0)
		local w = self:_p(V3(8, 7, 0.3), cf, GLASS, Enum.Material.Glass)
		w.CanCollide = false
		local light = self:_light(w, 34, 4, Color3.fromRGB(210, 220, 255))
		light.Enabled = false
		self:_p(V3(0.35, 7, 0.3), cf * C(0, 0, 0.25), DARKWOOD, Enum.Material.Wood).CanCollide = false
		self:_p(V3(8, 0.35, 0.3), cf * C(0, 0, 0.25), DARKWOOD, Enum.Material.Wood).CanCollide = false
		table.insert(self.windows, { part = w, light = light })
	end
	for _, x in ipairs({ -112, -84, -48, -18, 18, 48, 84, 112 }) do
		window(x, -97.3, 0)
		window(x, 97.3, math.pi)
	end
	for _, z in ipairs({ -80, -55, -12, 12, 55, 80 }) do
		window(-128.3, z, math.pi / 2)
		window(128.3, z, -math.pi / 2)
	end
end

function Game:_flashWindows(on: boolean)
	for _, w in ipairs(self.windows) do
		if w.part and w.part.Parent then
			w.part.Material = on and Enum.Material.Neon or Enum.Material.Glass
			w.part.Color = on and Color3.fromRGB(230, 235, 255) or GLASS
			w.light.Enabled = on
		end
	end
end

function Game:_buildPassage(i: number)
	local pad = Rules.PassagePad(i)
	if not pad then
		return
	end
	local dest = Rules.PASSAGES[i]
	-- bookcase-fireplace arch with a swirling portal
	local base = self:_p(V3(0.3, 6, 6), C(pad.X, 0.2, pad.Z) * VERT, Color3.fromRGB(150, 60, 220), Enum.Material.Neon)
	base.Shape = Enum.PartType.Cylinder
	base.CanCollide = false
	self:_light(base, 14, 1.5, Color3.fromRGB(170, 90, 255))
	local p = Instance.new("ParticleEmitter")
	p.Color = ColorSequence.new(Color3.fromRGB(190, 120, 255))
	p.Size = NumberSequence.new(0.6, 0)
	p.Lifetime = NumberRange.new(1, 1.6)
	p.Speed = NumberRange.new(2, 4)
	p.Rate = 12
	p.LightEmission = 1
	p.SpreadAngle = Vector2.new(20, 20)
	p.Parent = base
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Use Secret Passage"
	prompt.ObjectText = "🌀 to " .. Rules.ROOMS[dest].name
	prompt.HoldDuration = 0.3
	prompt.MaxActivationDistance = 9
	prompt.RequiresLineOfSight = false
	prompt.Parent = base
	table.insert(
		self.conns,
		prompt.Triggered:Connect(function(player)
			local s = self.seatOfPlayer[player]
			if s then
				self:_usePassage(s, i)
			end
		end)
	)
	self:_billboard(V3(pad.X, 7, pad.Z), "🌀 SECRET PASSAGE", Color3.fromRGB(200, 150, 255), 200, 30, 50)
end

function Game:_build()
	local world = Instance.new("Folder")
	world.Name = "MallowManor"
	world.Parent = self.ctx.folder
	self.world = world

	self:_p(V3(600, 1, 600), C(0, -1.6, 0), Color3.fromRGB(34, 48, 38), Enum.Material.Grass)
	self:_p(V3(260, 1, 198), C(0, -0.5, 0), FLOOR, Enum.Material.WoodPlanks)
	-- hallway runners + lamps
	self:_p(V3(250, 0.1, 8), C(0, 0.05, -34), CARPET, Enum.Material.Fabric)
	self:_p(V3(250, 0.1, 8), C(0, 0.05, 34), CARPET, Enum.Material.Fabric)
	self:_p(V3(8, 0.1, 60), C(-64.5, 0.06, 0), CARPET, Enum.Material.Fabric)
	self:_p(V3(8, 0.1, 60), C(64.5, 0.06, 0), CARPET, Enum.Material.Fabric)
	local lampSpots = {}
	for _, x in ipairs({ -110, -80, -40, 0, 40, 80, 110 }) do
		table.insert(lampSpots, V3(x, 13, -34))
		table.insert(lampSpots, V3(x, 13, 34))
	end
	for _, z in ipairs({ -14, 14 }) do
		table.insert(lampSpots, V3(-64.5, 13, z))
		table.insert(lampSpots, V3(64.5, 13, z))
	end
	for _, pos in ipairs(lampSpots) do
		local l = self:_p(V3(1, 1, 1), CFrame.new(pos), Color3.fromRGB(255, 180, 90), Enum.Material.Neon)
		l.Shape = Enum.PartType.Ball
		l.CanCollide = false
		self:_light(l, 22, 1.1, Color3.fromRGB(255, 170, 90))
	end
	-- end caps of the hallway strips on the outer walls
	self:_wall(-129, -42, -129, -26)
	self:_wall(129, -42, 129, -26)
	self:_wall(-129, 26, -129, 42)
	self:_wall(129, 26, 129, 42)

	self.frames = {}
	for i, r in ipairs(Rules.ROOMS) do
		local x0, x1, z0, z1 = r.rect[1], r.rect[2], r.rect[3], r.rect[4]
		local cx, cz = (x0 + x1) / 2, (z0 + z1) / 2
		self:_p(V3(x1 - x0, 0.2, z1 - z0), C(cx, 0.1, cz), r.color, Enum.Material.WoodPlanks)
		self:_wall(x0, z0, x1, z0, r.door == "N" and cx or nil)
		self:_wall(x0, z1, x1, z1, r.door == "S" and cx or nil)
		self:_wall(x0, z0, x0, z1, r.door == "W" and cz or nil)
		self:_wall(x1, z0, x1, z1, r.door == "E" and cz or nil)
		self.frames[i] = self:_frame(i)
		self:_decorate(i)
		local door = Rules.DOORS[i][1]
		local signPos = door.pos + (door.hall - door.pos).Unit * 1.5
		self:_billboard(V3(signPos.X, 14, signPos.Z), r.emoji .. " " .. string.upper(r.name), r.color:Lerp(Color3.new(1, 1, 1), 0.55), 300, 44, 110)
		self:_buildPassage(i)
	end
	local gh = Rules.GRAND_HALL.rect
	self:_wall(gh[1], gh[3], gh[2], gh[3], 0)
	self:_wall(gh[1], gh[4], gh[2], gh[4], 0)
	self:_wall(gh[1], gh[3], gh[1], gh[4], 0)
	self:_wall(gh[2], gh[3], gh[2], gh[4], 0)
	for _, d in ipairs(Rules.DOORS[Rules.GH_INDEX]) do
		local signPos = d.pos + (d.hall - d.pos).Unit * 1.5
		self:_billboard(V3(signPos.X, 14, signPos.Z), "🏛️ GRAND HALL", Color3.fromRGB(255, 225, 140), 260, 40, 110)
	end
	self:_buildGrandHall()
	self:_buildWindows()
end

---------------------------------------------------------------------------
-- suspects, items, detectives
---------------------------------------------------------------------------
local function modelPart(m: Model, name: string, size: Vector3, cf: CFrame, color: Color3, mat: Enum.Material?, shape: Enum.PartType?)
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.CanCollide = false
	p.CanTouch = false
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = mat or Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	if shape then
		p.Shape = shape
	end
	p.Parent = m
	return p
end

local function nameplate(head: BasePart, title: string, sub: string, color: Color3, offset: number)
	local bb = Instance.new("BillboardGui")
	bb.Name = "Nameplate"
	bb.Size = UDim2.fromOffset(230, 54)
	bb.StudsOffset = V3(0, offset, 0)
	bb.MaxDistance = 70
	bb.LightInfluence = 0
	bb.Parent = head
	local a = Instance.new("TextLabel")
	a.BackgroundTransparency = 1
	a.Size = UDim2.fromScale(1, 0.6)
	a.Font = Enum.Font.FredokaOne
	a.TextScaled = true
	a.TextColor3 = color
	a.TextStrokeTransparency = 0
	a.Text = title
	a.Parent = bb
	local b = Instance.new("TextLabel")
	b.BackgroundTransparency = 1
	b.Position = UDim2.fromScale(0, 0.6)
	b.Size = UDim2.fromScale(1, 0.4)
	b.Font = Enum.Font.GothamBold
	b.TextScaled = true
	b.TextColor3 = Color3.fromRGB(230, 230, 240)
	b.TextStrokeTransparency = 0.3
	b.Text = sub
	b.Parent = bb
end

function Game:_makeSuspect(i: number)
	local info = Rules.SUSPECTS[i]
	local m = Instance.new("Model")
	m.Name = "Suspect_" .. i
	local col = info.color
	local dark = col:Lerp(Color3.new(0, 0, 0), 0.5)
	local skin = SKINS[i] or SKINS[1]
	local root = modelPart(m, "Root", V3(1, 0.2, 1), C(0, 0.1, 0), col)
	root.Transparency = 1
	modelPart(m, "LegL", V3(0.9, 3, 0.9), C(-0.55, 1.5, 0), dark)
	modelPart(m, "LegR", V3(0.9, 3, 0.9), C(0.55, 1.5, 0), dark)
	local torso = modelPart(m, "Torso", V3(2.4, 2.6, 1.3), C(0, 4.3, 0), col)
	modelPart(m, "ArmL", V3(0.8, 2.5, 0.8), C(-1.65, 4.25, 0), col:Lerp(dark, 0.3))
	modelPart(m, "ArmR", V3(0.8, 2.5, 0.8), C(1.65, 4.25, 0), col:Lerp(dark, 0.3))
	local head = modelPart(m, "Head", V3(1.7, 1.7, 1.7), C(0, 6.5, 0), skin)
	local face = Instance.new("Decal")
	face.Texture = "rbxasset://textures/face.png"
	face.Face = Enum.NormalId.Front
	face.Parent = head
	if i == 1 then
		modelPart(m, "Brim", V3(0.2, 2.6, 2.6), C(0, 7.45, 0) * VERT, Color3.fromRGB(25, 25, 30), nil, Enum.PartType.Cylinder)
		modelPart(m, "Crown", V3(0.9, 1.8, 1.8), C(0, 7.95, 0) * VERT, Color3.fromRGB(25, 25, 30), nil, Enum.PartType.Cylinder)
		modelPart(m, "Bowtie", V3(0.9, 0.4, 0.2), C(0, 5.4, -0.72), Color3.fromRGB(250, 250, 250))
	elseif i == 2 then
		modelPart(m, "Helmet", V3(2.1, 2.1, 2.1), C(0, 6.75, 0.05), Color3.fromRGB(230, 60, 40), nil, Enum.PartType.Ball)
		modelPart(m, "Visor", V3(1.6, 0.55, 0.2), C(0, 6.6, -0.98), Color3.fromRGB(20, 20, 30), Enum.Material.Glass)
		modelPart(m, "Cape", V3(2.2, 3, 0.2), C(0, 4.2, 0.8), Color3.fromRGB(200, 30, 40), Enum.Material.Fabric)
	elseif i == 3 then
		modelPart(m, "LeafHat", V3(2.3, 2.3, 2.3), C(0, 7.7, 0), Color3.fromRGB(50, 150, 60), Enum.Material.Grass, Enum.PartType.Ball)
		modelPart(m, "Flower", V3(0.7, 0.7, 0.7), C(0.6, 8.8, -0.4), Color3.fromRGB(255, 120, 200), Enum.Material.Neon, Enum.PartType.Ball)
		modelPart(m, "Pot", V3(1.1, 1.1, 1.1), C(1.65, 2.8, -0.6) * VERT, Color3.fromRGB(190, 90, 50), nil, Enum.PartType.Cylinder)
	elseif i == 4 then
		modelPart(m, "Tiara", V3(1.6, 0.45, 0.2), C(0, 7.45, -0.5), GOLD, Enum.Material.Neon)
		for k, off in ipairs({ V3(-1.9, 7.4, 0), V3(1.9, 7.9, 0.3), V3(1.2, 9, -0.2) }) do
			local bub = modelPart(m, "Bubble" .. k, V3(0.9, 0.9, 0.9) * (0.8 + k * 0.15), CFrame.new(off), Color3.fromRGB(200, 240, 255), Enum.Material.Glass, Enum.PartType.Ball)
			bub.Transparency = 0.45
		end
		modelPart(m, "Pearls", V3(1.8, 0.25, 0.2), C(0, 5.5, -0.7), Color3.fromRGB(250, 245, 240))
	elseif i == 5 then
		modelPart(m, "ChefHat", V3(1.8, 1.9, 1.9), C(0, 8.2, 0) * VERT, Color3.fromRGB(250, 250, 250), nil, Enum.PartType.Cylinder)
		modelPart(m, "Puff", V3(2.3, 2.3, 2.3), C(0, 9.2, 0), Color3.fromRGB(250, 250, 250), nil, Enum.PartType.Ball)
		modelPart(m, "Mustache", V3(1.3, 0.28, 0.2), C(0, 6.15, -0.88), Color3.fromRGB(60, 35, 20))
	else
		modelPart(m, "Band", V3(2, 0.3, 0.4), C(0, 7.45, 0), Color3.fromRGB(20, 20, 20))
		modelPart(m, "CupL", V3(0.4, 0.9, 0.9), C(-0.95, 6.5, 0), Color3.fromRGB(40, 220, 230), Enum.Material.Neon)
		modelPart(m, "CupR", V3(0.4, 0.9, 0.9), C(0.95, 6.5, 0), Color3.fromRGB(40, 220, 230), Enum.Material.Neon)
		modelPart(m, "Camera", V3(0.9, 0.7, 0.7), C(1.65, 3, -0.6), Color3.fromRGB(25, 25, 25))
		modelPart(m, "Rec", V3(0.25, 0.25, 0.25), C(1.9, 3.3, -0.98), Color3.fromRGB(255, 30, 30), Enum.Material.Neon, Enum.PartType.Ball)
	end
	local glow = Instance.new("PointLight")
	glow.Range = 9
	glow.Brightness = 0.7
	glow.Color = col
	glow.Parent = torso
	nameplate(head, info.emoji .. " " .. info.name, info.title, col:Lerp(Color3.new(1, 1, 1), 0.35), 3.6)
	m.PrimaryPart = root
	m.Parent = self.world
	local home = self.origin * CFrame.lookAt(V3(-25 + (i - 1) * 10, 0.6, -18), V3(-25 + (i - 1) * 10, 0.6, -10))
	m:PivotTo(home)
	return { model = m, home = home }
end

function Game:_makeItem(i: number)
	local info = Rules.ITEMS[i]
	local m = Instance.new("Model")
	m.Name = "Item_" .. i
	local root = modelPart(m, "Root", V3(2.6, 0.4, 2.6), C(0, 0.2, 0), GOLD, Enum.Material.Metal)
	if i == 1 then
		modelPart(m, "Body", V3(1.7, 1.7, 1.7), C(0, 1.3, 0.2), info.color, nil, Enum.PartType.Ball)
		modelPart(m, "Head", V3(1, 1, 1), C(0, 2.4, -0.5), info.color, nil, Enum.PartType.Ball)
		modelPart(m, "Beak", V3(0.3, 0.25, 0.6), C(0, 2.3, -1.15), Color3.fromRGB(255, 140, 30))
		modelPart(m, "Comb", V3(0.15, 0.55, 0.6), C(0, 2.95, -0.5), Color3.fromRGB(230, 30, 40))
	elseif i == 2 then
		modelPart(m, "Bread", V3(4, 0.9, 0.9), C(0, 1.1, 0), info.color, nil, Enum.PartType.Cylinder)
		local ice = modelPart(m, "Ice", V3(4.3, 1.25, 1.25), C(0, 1.1, 0), Color3.fromRGB(170, 220, 255), Enum.Material.Ice, Enum.PartType.Cylinder)
		ice.Transparency = 0.55
	elseif i == 3 then
		modelPart(m, "Body", V3(1.5, 1.9, 0.45), C(0, 1.5, 0), info.color, Enum.Material.Wood)
		modelPart(m, "Neck", V3(0.3, 2, 0.28), C(0, 3.4, 0), DARKWOOD, Enum.Material.Wood)
		modelPart(m, "Headstock", V3(0.55, 0.55, 0.3), C(0, 4.6, 0), DARKWOOD, Enum.Material.Wood)
		local sp = Instance.new("Sparkles")
		sp.SparkleColor = Color3.fromRGB(120, 255, 160)
		sp.Parent = root
	elseif i == 4 then
		modelPart(m, "Bowl", V3(1.5, 1.5, 1.5), C(0, 1.1, -0.9), info.color, Enum.Material.Metal, Enum.PartType.Ball)
		modelPart(m, "Handle", V3(0.3, 0.16, 3), C(0, 1.4, 1.1) * CFrame.Angles(math.rad(-15), 0, 0), info.color, Enum.Material.Metal)
	elseif i == 5 then
		modelPart(m, "Base", V3(0.6, 1.8, 1.8), C(0, 0.7, 0) * VERT, DARKWOOD, Enum.Material.Wood, Enum.PartType.Cylinder)
		local g = modelPart(m, "Globe", V3(2, 2, 2), C(0, 1.95, 0), info.color, Enum.Material.Glass, Enum.PartType.Ball)
		g.Transparency = 0.55
		modelPart(m, "Core", V3(0.6, 0.6, 0.6), C(0, 1.8, 0), Color3.fromRGB(170, 60, 255), Enum.Material.Neon, Enum.PartType.Ball)
		local sp = Instance.new("Sparkles")
		sp.SparkleColor = Color3.fromRGB(190, 120, 255)
		sp.Parent = root
	else
		modelPart(m, "Handle", V3(2.6, 0.35, 0.35), C(0, 1.7, 0) * VERT, WOOD, Enum.Material.Wood, Enum.PartType.Cylinder)
		modelPart(m, "Head", V3(1.8, 1.1, 1.1), C(0, 3.1, 0), info.color, nil, Enum.PartType.Cylinder)
	end
	local label = modelPart(m, "Label", V3(0.2, 0.2, 0.2), C(0, 3.6, 0), info.color)
	label.Transparency = 1
	nameplate(label, info.emoji .. " " .. info.name, "item", info.color:Lerp(Color3.new(1, 1, 1), 0.3), 1.6)
	m.PrimaryPart = root
	m.Parent = self.world
	local hx = ({ -28, -19, -10, 10, 19, 28 })[i] or 0
	local home = self.origin * CFrame.lookAt(V3(hx, 3, 18), V3(hx, 3, 10))
	m:PivotTo(home)
	return { model = m, home = home }
end

function Game:_makeNPC(s: number, rel: Vector3)
	if self.npcs[s] then
		return self.npcs[s]
	end
	local seat = self.ctx.seats[s]
	local color = seat.color or Color3.new(1, 1, 1)
	local m = Instance.new("Model")
	m.Name = "Detective_" .. s
	local cf = self.origin * CFrame.new(rel.X, 3, rel.Z)
	local root = Instance.new("Part")
	root.Name = "HumanoidRootPart"
	root.Size = V3(2, 2, 1)
	root.Transparency = 1
	root.CanCollide = true
	root.CFrame = cf
	root.Parent = m
	local function limb(name: string, size: Vector3, off: CFrame, col: Color3, shape: Enum.PartType?)
		local p = Instance.new("Part")
		p.Name = name
		p.Size = size
		p.CFrame = cf * off
		p.Color = col
		p.CanCollide = false
		p.Massless = true
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		if shape then
			p.Shape = shape
		end
		p.Parent = m
		local w = Instance.new("WeldConstraint")
		w.Part0 = root
		w.Part1 = p
		w.Parent = p
		return p
	end
	local dark = color:Lerp(Color3.new(0, 0, 0), 0.45)
	limb("Torso", V3(2, 2, 1), CFrame.new(), color)
	local head = limb("Head", V3(1.2, 1.2, 1.2), CFrame.new(0, 1.6, 0), SKINS[((s - 1) % #SKINS) + 1])
	limb("LeftLeg", V3(0.9, 2, 0.9), CFrame.new(-0.5, -2, 0), dark)
	limb("RightLeg", V3(0.9, 2, 0.9), CFrame.new(0.5, -2, 0), dark)
	limb("LeftArm", V3(0.7, 1.9, 0.7), CFrame.new(-1.35, 0.05, 0), color)
	limb("RightArm", V3(0.7, 1.9, 0.7), CFrame.new(1.35, 0.05, 0), color)
	limb("Hat", V3(1.5, 0.55, 1.7), CFrame.new(0, 2.45, 0), Color3.fromRGB(150, 110, 60))
	limb("Brim", V3(1.9, 0.12, 2.2), CFrame.new(0, 2.18, 0), Color3.fromRGB(125, 90, 50))
	limb("Lens", V3(0.15, 0.9, 0.9), CFrame.new(1.45, -0.6, -0.7) * VERT * CFrame.Angles(0, 0, math.pi / 2), Color3.fromRGB(170, 220, 255), Enum.PartType.Cylinder).Transparency = 0.3
	local face = Instance.new("Decal")
	face.Texture = "rbxasset://textures/face.png"
	face.Face = Enum.NormalId.Front
	face.Parent = head
	local hum = Instance.new("Humanoid")
	hum.RigType = Enum.HumanoidRigType.R15
	hum.HipHeight = 2
	hum.WalkSpeed = BOT_SPEED
	hum.RequiresNeck = false
	hum.BreakJointsOnDeath = false
	hum.DisplayName = "🔍 " .. seat.name
	hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.Viewer
	hum.NameDisplayDistance = 90
	hum.Parent = m
	m.PrimaryPart = root
	m.Parent = self.world
	pcall(function()
		hum:SetStateEnabled(Enum.HumanoidStateType.Dead, false)
		hum:SetStateEnabled(Enum.HumanoidStateType.FallingDown, false)
		hum:SetStateEnabled(Enum.HumanoidStateType.Ragdoll, false)
	end)
	pcall(function()
		root:SetNetworkOwner(nil)
	end)
	local npc = { model = m, root = root, humanoid = hum }
	self.npcs[s] = npc
	return npc
end

---------------------------------------------------------------------------
-- lifecycle
---------------------------------------------------------------------------
function Game.new(ctx)
	local self = setmetatable({}, Game)
	self.ctx = ctx
	self.origin = ctx.origin
	self.rng = ctx.rng or Random.new()
	self.n = #ctx.seats
	self.conns = {}
	self.destroyed = false
	self.ended = false
	self.finished = false
	self.phase = "intro"
	self.turn = 0
	self.turnId = 0
	self.deadline = 0
	self.suggestRoom = 0
	self.declined = {}
	self.seatOfPlayer = {}
	self.npcs = {}
	self.walkToken = {}
	self.botTarget = {}
	self.seatRoom = {}
	self.lastSuggestRoom = {}
	self.eliminated = {}
	self.elimOrder = {}
	self.whispers = {}
	self.passageCooldown = {}
	self.hopToken = {}
	self.startClock = os.clock()

	for i, seat in ipairs(ctx.seats) do
		if seat.player then
			self.seatOfPlayer[seat.player] = i
		end
		self.seatRoom[i] = Rules.GH_INDEX
		self.lastSuggestRoom[i] = 0
		self.whispers[i] = 0
	end

	-- deal
	self.solution, self.hands = Rules.Deal(self.rng, self.n)
	self.handSet = {}
	self.handSizes = {}
	for s = 1, self.n do
		self.handSet[s] = {}
		for _, c in ipairs(self.hands[s]) do
			self.handSet[s][c] = true
		end
		self.handSizes[s] = #self.hands[s]
	end
	self.brains = {}
	for s = 1, self.n do
		self.brains[s] = Rules.Brain.new(s, self.n, self.hands[s], self.handSizes)
	end

	self:_build()
	self.suspects = {}
	for i = 1, #Rules.SUSPECTS do
		self.suspects[i] = self:_makeSuspect(i)
	end
	self.items = {}
	for i = 1, #Rules.ITEMS do
		self.items[i] = self:_makeItem(i)
	end
	for s = 1, self.n do
		if self:_isBot(s) then
			self:_makeNPC(s, self:_spawnRel(s))
		end
	end
	return self
end

function Game:_spawnRel(s: number): Vector3
	local a = (s - 1) / math.max(self.n, 1) * math.pi * 2
	return V3(math.cos(a) * 10, 0, math.sin(a) * 9)
end

function Game:_isBot(s: number): boolean
	local seat = self.ctx.seats[s]
	return seat == nil or seat.isBot == true or seat.player == nil
end

function Game:_alive(): boolean
	return not self.destroyed and not self.ended
end

function Game:Start()
	if self.destroyed then
		return
	end
	self.startClock = os.clock()
	for s = 1, self.n do
		if not self:_isBot(s) then
			self.ctx.setMovement(s, true)
			local rel = self:_spawnRel(s)
			self.ctx.teleport(s, self.origin * CFrame.lookAt(V3(rel.X, 4, rel.Z), V3(0, 4, 0)))
		end
	end
	self.ctx.broadcast("Setup", {
		handSizes = self.handSizes,
		maxWhispers = MAX_WHISPERS,
		matchCap = MATCH_CAP,
	})
	for s = 1, self.n do
		self.ctx.send(s, "Hand", { cards = table.clone(self.hands[s]) })
	end
	task.spawn(function()
		self:_trackLoop()
	end)
	task.spawn(function()
		self:_lightningLoop()
	end)
	task.spawn(function()
		self:_clueLoop()
	end)
	task.spawn(function()
		self:_mainLoop()
	end)
end

function Game:Destroy()
	self.destroyed = true
	for _, c in ipairs(self.conns) do
		c:Disconnect()
	end
	self.conns = {}
	if self.clue then
		if self.clue.tween then
			self.clue.tween:Cancel()
		end
		self.clue = nil
	end
	if self.flapTween then
		self.flapTween:Cancel()
	end
	for s in pairs(self.walkToken) do
		self.walkToken[s] += 1
	end
end

function Game:OnPlayerLeft(player: Player, s: number)
	self.seatOfPlayer[player] = nil
	if not self:_alive() then
		return
	end
	local rel = self:_spawnRel(s)
	local npc = self:_makeNPC(s, rel)
	self.seatRoom[s] = Rules.GH_INDEX
	if npc then
		npc.model:PivotTo(self.origin * CFrame.new(rel.X, 3, rel.Z))
	end
	if self.turn == s then
		if self.phase == "move" then
			local turnId = self.turnId
			task.spawn(function()
				self:_botTurn(s, turnId)
			end)
		elseif self.phase == "suggest" or self.phase == "post" then
			self.deadline = math.min(self.deadline, os.clock() + 1)
		end
	end
	if self.pendingShow and self.pendingShow.seat == s then
		self.pendingShow.deadline = os.clock() + 0.5
	end
	self.ctx.broadcast("Toast", { text = "🤖 A robo-detective takes over seat " .. s .. "." })
end

---------------------------------------------------------------------------
-- client input
---------------------------------------------------------------------------
local function validTriple(S: any, I: any, R: any): boolean
	return Rules.IsCard(S) and Rules.Cat(S) == "S" and Rules.IsCard(I) and Rules.Cat(I) == "I" and Rules.IsCard(R) and Rules.Cat(R) == "R"
end

function Game:OnAction(player: Player, s: number, action: string, data: any)
	if not self:_alive() or type(action) ~= "string" then
		return
	end
	if type(s) ~= "number" or not self.ctx.seats[s] then
		return
	end
	if type(data) ~= "table" then
		data = {}
	end
	if action == "suggest" then
		if self.turn ~= s or self.phase ~= "suggest" or self.pendingSuggestion then
			return
		end
		if not validTriple(data.S, data.I, Rules.RoomCard(self.suggestRoom)) then
			return
		end
		self.pendingSuggestion = { S = data.S, I = data.I }
	elseif action == "skipRoom" then
		if self.turn == s and self.phase == "suggest" and not self.pendingSuggestion then
			self.skipFlag = true
		end
	elseif action == "show" then
		local ps = self.pendingShow
		if ps and ps.seat == s and not ps.choice and type(data.card) == "string" and table.find(ps.matches, data.card) then
			ps.choice = data.card
		end
	elseif action == "accusing" then
		if not self:_nearEnvelope(s) then
			self.ctx.send(s, "Toast", { text = "🏛 Head to the sealed envelope in the Grand Hall to accuse!" })
		elseif self:_extendForAccuse(s) then
			self.ctx.send(s, "OpenAccuse", {})
		else
			self.ctx.send(s, "Toast", { text = "⏳ You can only accuse on your own turn." })
		end
	elseif action == "accuse" then
		if self.turn ~= s or self.eliminated[s] or self.pendingAccuse then
			return
		end
		if self.phase ~= "move" and self.phase ~= "post" then
			return
		end
		if not validTriple(data.S, data.I, data.R) then
			return
		end
		if not self:_nearEnvelope(s) then
			self.ctx.send(s, "Toast", { text = "🏛 You must be at the sealed envelope in the Grand Hall to accuse!" })
			return
		end
		self.pendingAccuse = { S = data.S, I = data.I, R = data.R }
	elseif action == "endTurn" then
		if self.turn == s and self.phase == "post" then
			self.endTurnFlag = true
		end
	end
end

-- Server-side envelope proximity: in the Grand Hall and within 12 horizontal
-- studs of the pedestal (matches the prompt's MaxActivationDistance). Checked
-- on BOTH opening the picker and submitting, so a raw GameAction sender
-- cannot accuse from anywhere. Bots never come through here (they set
-- pendingAccuse directly after walking to the envelope).
function Game:_nearEnvelope(s: number): boolean
	local root = self:_rootOf(s)
	if not root then
		return false
	end
	local rel = self:_rel(root.Position)
	if Rules.RegionAt(rel.X, rel.Z) ~= Rules.GH_INDEX then
		return false
	end
	local env = Rules.ENVELOPE
	return V3(rel.X - env.X, 0, rel.Z - env.Z).Magnitude < 12
end

function Game:_extendForAccuse(s: number): boolean
	if self.turn ~= s or self.eliminated[s] then
		return false
	end
	if self.phase ~= "move" and self.phase ~= "post" then
		return false
	end
	if not self.accuseExtended then
		self.accuseExtended = true
		self.deadline = math.max(self.deadline, os.clock() + ACCUSE_TIME)
		self:_announceTurn()
	end
	return true
end

function Game:_onEnvelopePrompt(player: Player)
	local s = self.seatOfPlayer[player]
	if not s or not self:_alive() then
		return
	end
	if self.eliminated[s] then
		self.ctx.send(s, "Toast", { text = "🚫 You already made a wrong accusation — keep disproving!" })
		return
	end
	if self:_extendForAccuse(s) then
		self.ctx.send(s, "OpenAccuse", {})
	else
		self.ctx.send(s, "Toast", { text = "⏳ You can only accuse on your own turn." })
	end
end

---------------------------------------------------------------------------
-- movement helpers
---------------------------------------------------------------------------
function Game:_rootOf(s: number): BasePart?
	local seat = self.ctx.seats[s]
	if seat and seat.player and not seat.isBot then
		local ch = seat.player.Character
		local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
		if hrp and hrp:IsA("BasePart") then
			return hrp
		end
		return nil
	end
	local npc = self.npcs[s]
	return npc and npc.root or nil
end

function Game:_rel(worldPos: Vector3): Vector3
	return self.origin:PointToObjectSpace(worldPos)
end

function Game:_roomSpot(r: number): Vector3
	local c = Rules.RegionCenter(r)
	return c + V3(self.rng:NextNumber(-7, 7), 0, self.rng:NextNumber(-7, 7))
end

-- Instantly place a seat's avatar at a relative spot.
function Game:_placeSeat(s: number, rel: Vector3)
	self.walkToken[s] = (self.walkToken[s] or 0) + 1
	local look = V3(0, 0, 0)
	if (rel - look).Magnitude < 1 then
		look = V3(0, 0, 10)
	end
	if self:_isBot(s) then
		local npc = self.npcs[s] or self:_makeNPC(s, rel)
		npc.model:PivotTo(self.origin * CFrame.lookAt(V3(rel.X, 3, rel.Z), V3(look.X, 3, look.Z)))
	else
		self.ctx.teleport(s, self.origin * CFrame.lookAt(V3(rel.X, 4, rel.Z), V3(look.X, 4, look.Z)))
	end
	self.seatRoom[s] = Rules.RegionAt(rel.X, rel.Z)
end

-- Bot NPC walks waypoints; returns true on arrival. Cancelled by walkToken.
function Game:_walkTo(s: number, target: Vector3): boolean
	local npc = self.npcs[s]
	if not npc or not npc.model.Parent then
		return false
	end
	self.walkToken[s] = (self.walkToken[s] or 0) + 1
	local token = self.walkToken[s]
	local from = self:_rel(npc.root.Position)
	local path = Rules.PlanPath(V3(from.X, 0, from.Z), V3(target.X, 0, target.Z))
	for _, p in ipairs(path) do
		local world = self.origin * V3(p.X, 3, p.Z)
		npc.humanoid:MoveTo(world)
		local t0 = os.clock()
		local reissue = os.clock()
		while true do
			if self.destroyed or self.walkToken[s] ~= token or not npc.model.Parent then
				return false
			end
			local pos = npc.root.Position
			if V3(pos.X - world.X, 0, pos.Z - world.Z).Magnitude < 2.5 then
				break
			end
			if os.clock() - t0 > 7 then
				npc.model:PivotTo(CFrame.new(world))
				break
			end
			if os.clock() - reissue > 3 then
				reissue = os.clock()
				npc.humanoid:MoveTo(world)
			end
			task.wait(0.1)
		end
	end
	return true
end

function Game:_puff(worldPos: Vector3, color: Color3, count: number?)
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Transparency = 1
	p.Size = V3(1, 1, 1)
	p.CFrame = CFrame.new(worldPos)
	p.Parent = self.world
	local e = Instance.new("ParticleEmitter")
	e.Color = ColorSequence.new(color)
	e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1.5), NumberSequenceKeypoint.new(1, 4) })
	e.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.2), NumberSequenceKeypoint.new(1, 1) })
	e.Lifetime = NumberRange.new(0.8, 1.4)
	e.Speed = NumberRange.new(6, 12)
	e.SpreadAngle = Vector2.new(180, 180)
	e.Rate = 0
	e.LightEmission = 0.5
	e.Parent = p
	e:Emit(count or 30)
	Debris:AddItem(p, 3)
end

function Game:_usePassage(s: number, from: number)
	if not self:_alive() then
		return
	end
	local to = Rules.PASSAGES[from]
	if not to then
		return
	end
	-- Must actually be standing at this passage pad (prompt MaxActivation-
	-- Distance is 9; 10 horizontal studs + same-room region is the backstop).
	-- Bots walk to the pad first, so they pass this too.
	local root = self:_rootOf(s)
	if not root then
		return
	end
	local rel = self:_rel(root.Position)
	if Rules.RegionAt(rel.X, rel.Z) ~= from then
		return
	end
	local pad0 = Rules.PassagePad(from)
	if not pad0 or V3(rel.X - pad0.X, 0, rel.Z - pad0.Z).Magnitude >= 10 then
		return
	end
	local now = os.clock()
	if (self.passageCooldown[s] or 0) > now then
		return
	end
	self.passageCooldown[s] = now + 2
	local a, b = Rules.PassagePad(from), Rules.PassagePad(to)
	if not a or not b then
		return
	end
	local c = Rules.RegionCenter(to)
	local dest = b + (c - b).Unit * 7
	local purple = Color3.fromRGB(170, 90, 255)
	self:_puff(self.origin * V3(a.X, 3, a.Z), purple, 40)
	self:_placeSeat(s, dest)
	self:_puff(self.origin * V3(dest.X, 3, dest.Z), purple, 40)
	self.ctx.broadcast("Passage", { seat = s, from = from, to = to })
end

---------------------------------------------------------------------------
-- suspects & items moving around
---------------------------------------------------------------------------
function Game:_hop(model: Model)
	local tok = (self.hopToken[model] or 0) + 1
	self.hopToken[model] = tok
	local base = model:GetPivot()
	task.spawn(function()
		for k = 1, 12 do
			if self.destroyed or not model.Parent or self.hopToken[model] ~= tok then
				return
			end
			model:PivotTo(base * CFrame.new(0, math.sin(k / 12 * math.pi) * 2.5, 0))
			task.wait(0.03)
		end
		if model.Parent and self.hopToken[model] == tok then
			model:PivotTo(base)
		end
	end)
end

function Game:_moveModel(model: Model, cf: CFrame)
	self.hopToken[model] = (self.hopToken[model] or 0) + 1
	model:PivotTo(cf)
end

function Game:_say(model: Model, text: string)
	local head = model:FindFirstChild("Head")
	if not head then
		return
	end
	local old = head:FindFirstChild("Bubble")
	if old then
		old:Destroy()
	end
	local bb = Instance.new("BillboardGui")
	bb.Name = "Bubble"
	bb.Size = UDim2.fromOffset(250, 58)
	bb.StudsOffset = V3(0, 6.2, 0)
	bb.MaxDistance = 90
	bb.LightInfluence = 0
	bb.AlwaysOnTop = true
	bb.Parent = head
	local l = Instance.new("TextLabel")
	l.Size = UDim2.fromScale(1, 1)
	l.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
	l.TextColor3 = Color3.fromRGB(20, 20, 30)
	l.Font = Enum.Font.FredokaOne
	l.TextScaled = true
	l.Text = "💬 " .. text
	l.Parent = bb
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 14)
	corner.Parent = l
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, 8)
	pad.PaddingRight = UDim.new(0, 8)
	pad.Parent = l
	Debris:AddItem(bb, 4.5)
end

function Game:_setSpotlight(rel: Vector3?, color: Color3?)
	if self.spot then
		self.spot:Destroy()
		self.spot = nil
	end
	if not rel then
		return
	end
	local p = self:_p(V3(1, 1, 1), C(rel.X, 15, rel.Z), Color3.new(), nil)
	p.Transparency = 1
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	local sl = Instance.new("SpotLight")
	sl.Face = Enum.NormalId.Bottom
	sl.Angle = 50
	sl.Range = 26
	sl.Brightness = 7
	sl.Color = color or Color3.fromRGB(255, 240, 200)
	sl.Shadows = true
	sl.Parent = p
	self.spot = p
end

function Game:_summon(S: string, I: string, room: number)
	local f = self.frames[room]
	if not f then
		return
	end
	local sm = self.suspects[Rules.Idx(S)]
	local im = self.items[Rules.Idx(I)]
	local info = Rules.SUSPECTS[Rules.Idx(S)]
	local sp = f.c - f.a * 5
	local ip = f.c + f.a * 5
	local facing = -f.b
	if sm then
		self:_puff(sm.model:GetPivot().Position + V3(0, 4, 0), info.color, 25)
		local cf = self.origin * CFrame.lookAt(V3(sp.X, 0.2, sp.Z), V3(sp.X + facing.X, 0.2, sp.Z + facing.Z))
		self:_moveModel(sm.model, cf)
		self:_puff(cf.Position + V3(0, 4, 0), info.color, 45)
		self:_hop(sm.model)
		local quip = info.quips[self.rng:NextInteger(1, #info.quips)]
		self:_say(sm.model, quip)
	end
	if im then
		local cf = self.origin * CFrame.lookAt(V3(ip.X, 0.2, ip.Z), V3(ip.X + facing.X, 0.2, ip.Z + facing.Z))
		self:_moveModel(im.model, cf)
		self:_puff(cf.Position + V3(0, 2, 0), Rules.ITEMS[Rules.Idx(I)].color, 30)
	end
	self:_setSpotlight(f.c, info.color:Lerp(Color3.new(1, 1, 1), 0.6))
end

function Game:_envelope(open: boolean)
	if not self.flap or not self.flap.Parent then
		return
	end
	if self.flapTween then
		self.flapTween:Cancel()
	end
	self.flapTween = TweenService:Create(self.flap, TweenInfo.new(0.9, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
		CFrame = open and self.flapOpen or self.flapClosed,
	})
	self.flapTween:Play()
	if self.envLight then
		self.envLight.Brightness = open and 4 or 0
	end
	if open then
		self:_puff(self.origin * (Rules.ENVELOPE + V3(0, 1, 0)), GOLD, 35)
	end
end

function Game:_showSolutionOnStage()
	local sol = self.solution
	local sm = self.suspects[Rules.Idx(sol.S)]
	local im = self.items[Rules.Idx(sol.I)]
	if sm then
		local cf = self.origin * CFrame.lookAt(V3(0, 0.2, -7), V3(0, 0.2, 10))
		self:_moveModel(sm.model, cf)
		self:_puff(cf.Position + V3(0, 4, 0), Rules.SUSPECTS[Rules.Idx(sol.S)].color, 60)
		self:_hop(sm.model)
		self:_say(sm.model, "Curses! Foiled by a detective!")
	end
	if im then
		local cf = self.origin * CFrame.lookAt(V3(5, 0.2, -4), V3(5, 0.2, 10))
		self:_moveModel(im.model, cf)
		self:_puff(cf.Position + V3(0, 2, 0), GOLD, 40)
	end
	self:_setSpotlight(V3(1, 0, -5), Color3.fromRGB(255, 230, 150))
	self:_billboard(V3(0, 13, -6), "🔎 CASE CLOSED: " .. string.upper(Rules.CardName(sol.R)), GOLD, 420, 50, 150)
end

---------------------------------------------------------------------------
-- background loops
---------------------------------------------------------------------------
function Game:_trackLoop()
	while not self.destroyed and not self.ended do
		for s = 1, self.n do
			local root = self:_rootOf(s)
			if root and root.Parent then
				local rel = self:_rel(root.Position)
				local r = Rules.RegionAt(rel.X, rel.Z)
				if rel.Y < -25 or (r == -1 and rel.Y < 40) then
					-- fell through the world or climbed out: back to the Grand Hall
					self:_placeSeat(s, self:_spawnRel(s))
				else
					if r ~= self.seatRoom[s] and r >= 0 then
						self.seatRoom[s] = r
						self.ctx.broadcast("SeatRoom", { seat = s, room = r })
					end
					local clue = self.clue
					if clue and not self.ended then
						local d = V3(rel.X - clue.rel.X, 0, rel.Z - clue.rel.Z).Magnitude
						if d < 4.5 and math.abs(rel.Y - clue.rel.Y) < 8 then
							self:_grabClue(s)
						end
					end
				end
			end
		end
		task.wait(0.2)
	end
end

function Game:_lightningLoop()
	while not self.destroyed do
		task.wait(self.rng:NextNumber(9, 20))
		if self.destroyed then
			break
		end
		self.ctx.broadcast("Lightning", {})
		self:_flashWindows(true)
		task.wait(0.1)
		self:_flashWindows(false)
		task.wait(0.09)
		if self.destroyed then
			break
		end
		self:_flashWindows(true)
		task.wait(0.18)
		self:_flashWindows(false)
	end
end

function Game:_anyClueEligible(): boolean
	for s = 1, self.n do
		if self.whispers[s] < MAX_WHISPERS then
			return true
		end
	end
	return false
end

function Game:_clueLoop()
	local nextAt = os.clock() + FIRST_CLUE
	while self:_alive() do
		if self.clue then
			nextAt = os.clock() + CLUE_INTERVAL
		elseif os.clock() >= nextAt and self.phase ~= "intro" and self:_anyClueEligible() then
			self:_spawnClue()
			nextAt = os.clock() + CLUE_INTERVAL
		end
		task.wait(0.5)
	end
end

function Game:_spawnClue()
	local rel
	local pick = self.rng:NextInteger(0, 10)
	if pick >= 1 and pick <= 9 then
		rel = Rules.RegionCenter(pick) + V3(self.rng:NextNumber(-9, 9), 0, self.rng:NextNumber(-9, 9))
	elseif pick == 10 then
		local sx = self.rng:NextInteger(0, 1) == 0 and -1 or 1
		rel = V3(sx * self.rng:NextNumber(10, 36), 0, self.rng:NextNumber(-8, 8))
	else
		local hallPts = {
			V3(self.rng:NextNumber(-118, 118), 0, -34),
			V3(self.rng:NextNumber(-118, 118), 0, 34),
			V3(-64.5, 0, self.rng:NextNumber(-20, 20)),
			V3(64.5, 0, self.rng:NextNumber(-20, 20)),
		}
		rel = hallPts[self.rng:NextInteger(1, #hallPts)]
	end
	rel = V3(rel.X, 3, rel.Z)
	local p = self:_p(V3(1.8, 1.8, 1.8), CFrame.new(rel), GOLD, Enum.Material.Neon)
	p.Shape = Enum.PartType.Ball
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Name = "ClueSpot"
	self:_light(p, 16, 2.5, Color3.fromRGB(255, 220, 120))
	local sp = Instance.new("Sparkles")
	sp.SparkleColor = Color3.fromRGB(255, 230, 120)
	sp.Parent = p
	local bb = Instance.new("BillboardGui")
	bb.Size = UDim2.fromOffset(140, 44)
	bb.StudsOffset = V3(0, 2.6, 0)
	bb.MaxDistance = 120
	bb.LightInfluence = 0
	bb.Parent = p
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Size = UDim2.fromScale(1, 1)
	l.Font = Enum.Font.FredokaOne
	l.TextScaled = true
	l.TextColor3 = Color3.fromRGB(255, 225, 90)
	l.TextStrokeTransparency = 0
	l.Text = "🔍 CLUE!"
	l.Parent = bb
	local tween = TweenService:Create(p, TweenInfo.new(0.9, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), {
		CFrame = p.CFrame * CFrame.new(0, 1.2, 0),
	})
	tween:Play()
	local clue = { part = p, rel = rel, tween = tween, notified = {} }
	self.clue = clue
	self.ctx.broadcast("ClueSpawn", { pos = p.Position, room = Rules.RegionAt(rel.X, rel.Z) })

	-- some bots go for it
	for s = 1, self.n do
		if self:_isBot(s) and s ~= self.turn and self.whispers[s] < MAX_WHISPERS and self.rng:NextNumber() < 0.5 then
			task.delay(self.rng:NextNumber(2, 6), function()
				if self:_alive() and self.clue == clue and self.turn ~= s and self:_isBot(s) then
					self:_walkTo(s, rel)
				end
			end)
		end
	end
end

function Game:_whisperCard(s: number): string?
	local pool, fallback = {}, {}
	local sol = self.solution
	for _, c in ipairs(Rules.ALL_CARDS) do
		if c ~= sol.S and c ~= sol.I and c ~= sol.R and not self.handSet[s][c] then
			table.insert(fallback, c)
			if not self.brains[s].notSol[c] then
				table.insert(pool, c)
			end
		end
	end
	local list = #pool > 0 and pool or fallback
	if #list == 0 then
		return nil
	end
	return list[self.rng:NextInteger(1, #list)]
end

function Game:_grabClue(s: number)
	local clue = self.clue
	if not clue then
		return
	end
	if self.whispers[s] >= MAX_WHISPERS then
		if not clue.notified[s] then
			clue.notified[s] = true
			self.ctx.send(s, "Toast", { text = "🔍 You've used all your Whispers this case!" })
		end
		return
	end
	local card = self:_whisperCard(s)
	if not card then
		return
	end
	self.clue = nil
	if clue.tween then
		clue.tween:Cancel()
	end
	self:_puff(clue.part.Position, GOLD, 40)
	clue.part:Destroy()
	self.whispers[s] += 1
	self.brains[s]:Whisper(card)
	self.ctx.send(s, "Whisper", { card = card, left = MAX_WHISPERS - self.whispers[s] })
	self.ctx.broadcast("ClueGrabbed", { seat = s, left = MAX_WHISPERS - self.whispers[s] })
end

---------------------------------------------------------------------------
-- turn flow
---------------------------------------------------------------------------
function Game:_announceTurn()
	self.ctx.broadcast("Turn", {
		seat = self.turn,
		phase = self.phase,
		time = math.max(0, self.deadline - os.clock()),
		room = self.suggestRoom or 0,
		capLeft = math.max(0, MATCH_CAP - (os.clock() - self.startClock)),
	})
end

-- true when pred() passes, false on deadline, nil if the game is over
function Game:_waitPhase(pred: () -> boolean): boolean?
	while true do
		if not self:_alive() then
			return nil
		end
		if pred() then
			return true
		end
		if os.clock() >= self.deadline then
			return false
		end
		task.wait(0.1)
	end
end

function Game:_mainLoop()
	task.wait(5)
	self.phase = "between"
	local t = self.rng:NextInteger(1, self.n) - 1
	while self:_alive() do
		if os.clock() - self.startClock >= MATCH_CAP then
			self:_finishMatch(nil, "time")
			break
		end
		local anyAlive = false
		for s = 1, self.n do
			if not self.eliminated[s] then
				anyAlive = true
			end
		end
		if not anyAlive then
			self:_finishMatch(nil, "allwrong")
			break
		end
		t = t % self.n + 1
		if not self.eliminated[t] then
			local ok, err = pcall(self._runTurn, self, t)
			if not ok then
				warn("[Manor] turn error: " .. tostring(err))
				task.wait(1)
			end
			if self:_alive() then
				self.phase = "between"
				self.pendingShow = nil
				task.wait(0.8)
			end
		end
	end
end

function Game:_botAccusation(t: number)
	local brain = self.brains[t]
	if brain:Ready() then
		return { S = brain:Solved("S"), I = brain:Solved("I"), R = brain:Solved("R") }
	end
	local elapsed = os.clock() - self.startClock
	local product = brain:CandidateProduct()
	if (elapsed > 14 * 60 and product <= 2) or (elapsed > 18 * 60 and product <= 6) then
		local g = brain:Guess(self.rng)
		return { S = g.S, I = g.I, R = g.R }
	end
	return nil
end

function Game:_botTurn(t: number, turnId: number)
	task.wait(self.rng:NextNumber(0.6, 1.2))
	if not self:_alive() or self.turnId ~= turnId or self.phase ~= "move" then
		return
	end
	local brain = self.brains[t]
	local acc = self:_botAccusation(t)
	if acc then
		-- stride to the envelope for maximum drama
		self.botTarget[t] = -1
		self:_walkTo(t, V3(0, 0, 4))
		if self:_alive() and self.turnId == turnId and self.phase == "move" and not self.pendingAccuse then
			self.pendingAccuse = acc
		end
		return
	end
	local last = self.lastSuggestRoom[t]
	local cur = self.seatRoom[t] or 0
	local target
	if cur >= 1 and cur <= 9 and cur ~= last and brain:IsUsefulRoom(cur) and self.rng:NextNumber() < 0.6 then
		target = cur
	else
		target = brain:ChooseRoom(self.rng, last)
	end
	-- secret passage shortcut
	local dest = (cur >= 1 and cur <= 9) and Rules.PASSAGES[cur] or nil
	if dest and target ~= cur and dest ~= last and (dest == target or (brain:IsUsefulRoom(dest) and self.rng:NextNumber() < 0.4)) then
		task.wait(0.5)
		if not self:_alive() or self.turnId ~= turnId or self.phase ~= "move" then
			return
		end
		self:_walkTo(t, Rules.PassagePad(cur) :: Vector3)
		if not self:_alive() or self.turnId ~= turnId or self.phase ~= "move" then
			return
		end
		self.passageCooldown[t] = 0
		self:_usePassage(t, cur)
		target = dest
	end
	self.botTarget[t] = target
	if self.seatRoom[t] ~= target then
		self:_walkTo(t, self:_roomSpot(target))
	end
end

function Game:_runTurn(t: number)
	self.turn = t
	self.turnId += 1
	local turnId = self.turnId
	self.pendingAccuse = nil
	self.pendingSuggestion = nil
	self.skipFlag = false
	self.endTurnFlag = false
	self.accuseExtended = false
	self.suggestRoom = 0
	self.declined = {}
	self.botTarget[t] = nil
	self.phase = "move"
	self.deadline = os.clock() + MOVE_TIME
	self:_announceTurn()
	if self:_isBot(t) then
		task.spawn(function()
			self:_botTurn(t, turnId)
		end)
	end

	local room, S, I
	while not room do
		local ok = self:_waitPhase(function()
			if self.pendingAccuse then
				return true
			end
			local r = self.seatRoom[t] or 0
			if r >= 1 and r <= 9 and r ~= self.lastSuggestRoom[t] and not self.declined[r] then
				if self:_isBot(t) then
					return r == self.botTarget[t]
				end
				return true
			end
			return false
		end)
		if ok == nil then
			return
		end
		if self.pendingAccuse then
			self:_resolveAccuse(t, self.pendingAccuse)
			return
		end
		if ok then
			local r = self.seatRoom[t]
			local moveDeadline = self.deadline
			self.phase = "suggest"
			self.suggestRoom = r
			self.pendingSuggestion = nil
			self.skipFlag = false
			self.deadline = os.clock() + PICK_TIME
			self:_announceTurn()
			if self:_isBot(t) then
				task.delay(self.rng:NextNumber(0.8, 1.6), function()
					if self:_alive() and self.turnId == turnId and self.phase == "suggest" and not self.pendingSuggestion then
						local s1, i1 = self.brains[t]:ChooseSuggestion(self.rng)
						self.pendingSuggestion = { S = s1, I = i1 }
					end
				end)
			else
				self.ctx.send(t, "PickSuggestion", { room = r, time = PICK_TIME })
			end
			local got = self:_waitPhase(function()
				return self.pendingSuggestion ~= nil or self.skipFlag
			end)
			if got == nil then
				return
			end
			if self.skipFlag and not self.pendingSuggestion then
				self.declined[r] = true
				self.phase = "move"
				self.suggestRoom = 0
				-- Restore the ORIGINAL move deadline (picking time is not
				-- refunded), with an 8s grace floor if it already expired.
				self.deadline = os.clock() + math.max(moveDeadline - os.clock(), 8)
				self:_announceTurn()
			else
				room = r
				if self.pendingSuggestion then
					S, I = self.pendingSuggestion.S, self.pendingSuggestion.I
				else
					S, I = self.brains[t]:ChooseSuggestion(self.rng)
					self.ctx.send(t, "Toast", { text = "⏰ Out of time — your hunch was chosen for you!" })
				end
			end
		else
			-- a bot that solved the case may still be striding to the envelope
			-- as the move clock dies: let it accuse instead of auto-suggesting
			if self:_isBot(t) then
				local acc = self:_botAccusation(t)
				if acc then
					self:_resolveAccuse(t, acc)
					return
				end
			end
			-- walked out of time: whisk them to a room and auto-suggest
			local r = self.brains[t]:ChooseRoom(self.rng, self.lastSuggestRoom[t])
			local spot = self:_roomSpot(r)
			if self.npcs[t] or not self:_isBot(t) then
				self:_puff(self.origin * V3(spot.X, 3, spot.Z), Color3.fromRGB(200, 200, 220), 30)
			end
			self:_placeSeat(t, spot)
			self.seatRoom[t] = r
			if not self:_isBot(t) then
				self.ctx.send(t, "Toast", { text = "⏰ Time's up! A gust of wind blew you to the " .. Rules.ROOMS[r].name .. "!" })
			end
			room = r
			S, I = self.brains[t]:ChooseSuggestion(self.rng)
		end
	end

	self:_resolveSuggestion(t, S, I, room)
	if not self:_alive() then
		return
	end

	-- after the suggestion: accuse or end turn
	self.phase = "post"
	self.accuseExtended = false
	self.deadline = os.clock() + (self:_isBot(t) and 2.2 or POST_TIME)
	self:_announceTurn()
	if self:_isBot(t) then
		local acc = self:_botAccusation(t)
		if acc then
			task.delay(1.2, function()
				if self:_alive() and self.turnId == turnId and self.phase == "post" and not self.pendingAccuse then
					self.pendingAccuse = acc
				end
			end)
		end
	end
	local r2 = self:_waitPhase(function()
		return self.pendingAccuse ~= nil or self.endTurnFlag
	end)
	if r2 == nil then
		return
	end
	if self.pendingAccuse then
		self:_resolveAccuse(t, self.pendingAccuse)
	end
end

function Game:_getShowChoice(s: number, t: number, matches: { string }, triple: { string }): string?
	if self:_isBot(s) then
		task.wait(self.rng:NextNumber(0.7, 1.4))
		return self.brains[s]:ChooseShow(self.rng, t, matches)
	end
	if #matches == 1 then
		self.ctx.send(s, "AutoShown", { to = t, card = matches[1] })
		task.wait(0.9)
		return matches[1]
	end
	local ps = { seat = s, matches = matches, choice = nil, deadline = os.clock() + SHOW_TIME }
	self.pendingShow = ps
	self.ctx.send(s, "ChooseShow", { to = t, cards = table.clone(matches), time = SHOW_TIME, S = triple[1], I = triple[2], R = triple[3] })
	self.ctx.broadcast("WaitingShow", { seat = s, to = t, time = SHOW_TIME })
	while true do
		if not self:_alive() then
			self.pendingShow = nil
			return nil
		end
		if ps.choice or os.clock() >= ps.deadline then
			break
		end
		task.wait(0.1)
	end
	self.pendingShow = nil
	local card = ps.choice
	if not card then
		card = self.brains[s]:ChooseShow(self.rng, t, matches)
		self.ctx.send(s, "AutoShown", { to = t, card = card })
	end
	return card
end

function Game:_resolveSuggestion(t: number, S: string, I: string, room: number)
	local R = Rules.RoomCard(room)
	local triple = { S, I, R }
	self.lastSuggestRoom[t] = room
	self.phase = "disprove"
	self.deadline = os.clock()
	self:_announceTurn()
	self.ctx.broadcast("Suggestion", { seat = t, S = S, I = I, R = R })
	self:_summon(S, I, room)
	task.wait(2.4)
	if not self:_alive() then
		return
	end
	local disprover = nil
	for k = 1, self.n - 1 do
		local s = ((t - 1 + k) % self.n) + 1
		local matches = {}
		for _, c in ipairs(triple) do
			if self.handSet[s][c] then
				table.insert(matches, c)
			end
		end
		self.ctx.broadcast("Asking", { seat = s, suggester = t })
		task.wait(0.6)
		if not self:_alive() then
			return
		end
		if #matches == 0 then
			self.ctx.broadcast("NoCard", { seat = s })
			for _, b in ipairs(self.brains) do
				b:NoCard(s, triple)
			end
		else
			local card = self:_getShowChoice(s, t, matches, triple)
			if not card or not self:_alive() then
				return
			end
			self.ctx.send(t, "Shown", { from = s, card = card })
			self.ctx.broadcast("ShowedCard", { from = s, to = t })
			self.brains[t]:SawCard(card, s)
			self.brains[s]:RecordShown(t, card)
			for o = 1, self.n do
				if o ~= t and o ~= s then
					self.brains[o]:SomeoneShowed(s, triple)
				end
			end
			disprover = s
			break
		end
	end
	if not disprover then
		self.ctx.broadcast("NoneDisproved", { seat = t, S = S, I = I, R = R })
		local sm = self.suspects[Rules.Idx(S)]
		if sm then
			self:_say(sm.model, "N-nobody could clear my name...?!")
		end
	end
	task.wait(disprover and 2.2 or 1.6)
end

function Game:_resolveAccuse(t: number, acc)
	self.phase = "accuse"
	self.deadline = os.clock()
	self:_announceTurn()
	self.ctx.broadcast("AccuseStart", { seat = t, S = acc.S, I = acc.I, R = acc.R })
	task.wait(1.5)
	if not self:_alive() then
		return
	end
	self:_envelope(true)
	task.wait(3.5)
	if not self:_alive() then
		return
	end
	local sol = self.solution
	local correct = acc.S == sol.S and acc.I == sol.I and acc.R == sol.R
	if correct then
		self.ctx.broadcast("AccuseResult", { seat = t, correct = true })
		self:_finishMatch(t, "solved")
		return
	end
	self.eliminated[t] = true
	table.insert(self.elimOrder, t)
	self.ctx.broadcast("AccuseResult", { seat = t, correct = false })
	local triple = { acc.S, acc.I, acc.R }
	for _, b in ipairs(self.brains) do
		b:WrongAccusation(triple)
	end
	local sm = self.suspects[Rules.Idx(acc.S)]
	if sm then
		self:_hop(sm.model)
		self:_say(sm.model, "HA! Wrong! I'm innocent!")
	end
	task.wait(3)
	if self:_alive() then
		self:_envelope(false)
	end
end

function Game:_ranking(winner: number?): { number }
	local scores = {}
	for s = 1, self.n do
		scores[s] = self.brains[s]:Score()
	end
	local alive, out = {}, {}
	for s = 1, self.n do
		if s ~= winner and not self.eliminated[s] then
			table.insert(alive, s)
		end
	end
	table.sort(alive, function(a, b)
		if scores[a] ~= scores[b] then
			return scores[a] > scores[b]
		end
		return a < b
	end)
	if winner then
		table.insert(out, winner)
	end
	for _, s in ipairs(alive) do
		table.insert(out, s)
	end
	-- eliminated accusers last; the most recent wrong guess ranks highest among them
	for k = #self.elimOrder, 1, -1 do
		local s = self.elimOrder[k]
		if s ~= winner and not table.find(out, s) then
			table.insert(out, s)
		end
	end
	for s = 1, self.n do
		if not table.find(out, s) then
			table.insert(out, s)
		end
	end
	return out
end

function Game:_finishMatch(winner: number?, reason: string)
	if self.ended or self.destroyed then
		return
	end
	self.ended = true
	self.phase = "ended"
	local sol = self.solution
	local ranking = self:_ranking(winner)
	self.ctx.broadcast("Reveal", { S = sol.S, I = sol.I, R = sol.R, winner = winner or 0, reason = reason })
	self:_envelope(true)
	self:_showSolutionOnStage()
	if self.clue then
		if self.clue.tween then
			self.clue.tween:Cancel()
		end
		if self.clue.part then
			self.clue.part:Destroy()
		end
		self.clue = nil
	end
	task.delay(7, function()
		if self.destroyed or self.finished then
			return
		end
		self.finished = true
		self.ctx.finish(ranking)
	end)
end

return Game
