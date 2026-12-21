-- Giant Chess (server). Seat 1 = White, seat 2 = Black. Server-authoritative.
-- Board geometry (arena-local, origin = board centre on the ground):
--   tile (file f, rank r) centre = ((4.5 - f) * 12, 2, (r - 4.5) * 12)
--   White sits at -Z, Black at +Z; file "a" is at +X.
-- Net protocol (server -> client GameEvent):
--   "sync"  {moves={"e2e4",...}, w, b, turn, running, started, over}
--   "go"    {}                       -- clocks start
--   "move"  {from,to,promo,san,n,w,b,turn,check,cap}
--   "clock" {w,b,turn,running}
--   "drawOffer" {} / "drawDeclined" {} / "reject" {reason}
--   "end"   {kind, winner (0 = draw), text}
-- Client -> server actions: "move" {from,to,promo}, "resign", "offerDraw",
--   "acceptDraw", "declineDraw", "sync".

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Debris = game:GetService("Debris")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Rules = require(Shared:WaitForChild("Rules"):WaitForChild("ChessRules"))
local Bot = require(Shared:WaitForChild("Rules"):WaitForChild("ChessBot"))

local TILE = 12
local BOARD_Y = 2
local START_TIME = 300
local INCREMENT = 3

local GOLD = Color3.fromRGB(255, 200, 70)
local SND = {
	hit = "rbxasset://sounds/hit.wav",
	swoosh = "rbxasset://sounds/swoosh.wav",
	place = "rbxasset://sounds/button.wav",
	warn = "rbxasset://sounds/uuhhh.mp3",
	win = "rbxasset://sounds/victory.wav",
}

local END_TEXT = {
	checkmate = "Checkmate!",
	resign = "Resignation",
	timeout = "Flag fall - out of time",
	timeoutdraw = "Out of time vs. no mating material - draw",
	stalemate = "Stalemate - draw",
	insufficient = "Insufficient material - draw",
	fifty = "50-move rule - draw",
	threefold = "Threefold repetition - draw",
	agreed = "Draw agreed",
}

local function sqLocal(sq)
	local f, r = Rules.fileOf(sq), Rules.rankOf(sq)
	return Vector3.new((4.5 - f) * TILE, BOARD_Y, (r - 4.5) * TILE)
end

local function seatOfColor(c)
	return c == "w" and 1 or 2
end

-- Part helpers --------------------------------------------------------------------
local function newPart(parent, size, cf, color, material)
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanTouch = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	p.Parent = parent
	return p
end

local function block(parent, sx, sy, sz, cf, color, mat)
	return newPart(parent, Vector3.new(sx, sy, sz), cf, color, mat)
end

local function cyl(parent, d, h, cf, color, mat)
	local p = newPart(parent, Vector3.new(h, d, d), cf * CFrame.Angles(0, 0, math.pi / 2), color, mat)
	p.Shape = Enum.PartType.Cylinder
	return p
end

local function ball(parent, d, cf, color, mat)
	local p = newPart(parent, Vector3.new(d, d, d), cf, color, mat)
	p.Shape = Enum.PartType.Ball
	return p
end

local function wedge(parent, sx, sy, sz, cf, color, mat)
	local w = Instance.new("WedgePart")
	w.Anchored = true
	w.CanCollide = false
	w.CanTouch = false
	w.TopSurface = Enum.SurfaceType.Smooth
	w.BottomSurface = Enum.SurfaceType.Smooth
	w.Size = Vector3.new(sx, sy, sz)
	w.CFrame = cf
	w.Color = color
	w.Material = mat or Enum.Material.SmoothPlastic
	w.Parent = parent
	return w
end

-- Piece builders: m = Model, root = base CFrame (y up, forward = +Z), col = piece colour ---------
local BUILDERS = {}
local function at(root, x, y, z)
	return root * CFrame.new(x, y, z)
end

BUILDERS.P = function(m, root, col)
	local mat = Enum.Material.Marble
	cyl(m, 6.4, 1, at(root, 0, 0.5, 0), col, mat)
	cyl(m, 4.4, 2, at(root, 0, 2, 0), col, mat)
	cyl(m, 2.6, 3, at(root, 0, 4.5, 0), col, mat)
	cyl(m, 4.4, 0.7, at(root, 0, 6.2, 0), col, mat)
	ball(m, 4.4, at(root, 0, 8, 0), col, mat)
end

BUILDERS.R = function(m, root, col)
	local mat = Enum.Material.Marble
	cyl(m, 7.4, 1.2, at(root, 0, 0.6, 0), col, mat)
	cyl(m, 5, 5.6, at(root, 0, 4, 0), col, mat)
	cyl(m, 6.4, 1.2, at(root, 0, 7.4, 0), col, mat)
	cyl(m, 7, 1.4, at(root, 0, 8.7, 0), col, mat)
	for i = 0, 5 do
		local ang = math.rad(i * 60)
		block(m, 1.9, 2.1, 1.9, root * CFrame.Angles(0, ang, 0) * CFrame.new(2.9, 10.4, 0), col, mat)
	end
	-- arrow slit
	block(m, 0.7, 2.2, 0.3, at(root, 0, 4.2, 2.5), Color3.fromRGB(25, 25, 30))
end

BUILDERS.N = function(m, root, col)
	local mat = Enum.Material.Marble
	cyl(m, 7.4, 1.2, at(root, 0, 0.6, 0), col, mat)
	cyl(m, 5.4, 1.6, at(root, 0, 2, 0), col, mat)
	block(m, 4.2, 4, 4.6, at(root, 0, 4.8, 0), col, mat)
	block(m, 2.6, 5.6, 2.8, at(root, 0, 8, 1.0) * CFrame.Angles(0.45, 0, 0), col, mat)
	block(m, 2.6, 2.6, 5, at(root, 0, 10.6, 2.8) * CFrame.Angles(0.35, 0, 0), col, mat)
	block(m, 2, 2, 2.2, at(root, 0, 9.4, 5.4) * CFrame.Angles(0.5, 0, 0), col, mat)
	wedge(m, 0.8, 4.4, 3, at(root, 0, 8.8, -0.6), col, mat)
	for _, sx in ipairs({ -0.8, 0.8 }) do
		block(m, 0.7, 1.7, 0.8, at(root, sx, 12.4, 1.6) * CFrame.Angles(0.2, 0, 0), col, mat)
		ball(m, 0.6, at(root, sx * 1.7, 11.1, 3.6), Color3.fromRGB(15, 15, 18))
	end
end

BUILDERS.B = function(m, root, col)
	local mat = Enum.Material.Marble
	cyl(m, 6.6, 1.2, at(root, 0, 0.6, 0), col, mat)
	cyl(m, 4, 4, at(root, 0, 3.2, 0), col, mat)
	cyl(m, 5, 0.8, at(root, 0, 5.6, 0), col, mat)
	ball(m, 4.4, at(root, 0, 8.2, 0), col, mat)
	cyl(m, 2.8, 1.4, at(root, 0, 10.4, 0), col, mat)
	ball(m, 1.6, at(root, 0, 11.7, 0), GOLD, Enum.Material.Metal)
	block(m, 0.35, 2.4, 0.2, at(root, 0, 8.8, 2.15) * CFrame.Angles(0, 0, 0.7), Color3.fromRGB(25, 25, 30))
end

BUILDERS.Q = function(m, root, col)
	local mat = Enum.Material.Marble
	cyl(m, 7.4, 1.2, at(root, 0, 0.6, 0), col, mat)
	cyl(m, 4.6, 5.5, at(root, 0, 4, 0), col, mat)
	cyl(m, 6, 1, at(root, 0, 7.5, 0), col, mat)
	cyl(m, 4, 1.5, at(root, 0, 8.75, 0), col, mat)
	cyl(m, 5.8, 1.2, at(root, 0, 10, 0), GOLD, Enum.Material.Metal)
	for i = 0, 7 do
		local ang = math.rad(i * 45)
		local base = root * CFrame.Angles(0, ang, 0)
		block(m, 0.8, 2.6, 0.8, base * CFrame.new(2.4, 11.9, 0) * CFrame.Angles(0, 0, -0.25), GOLD, Enum.Material.Metal)
		ball(m, 1.2, base * CFrame.new(2.75, 13.3, 0), col, mat)
	end
	ball(m, 2.2, at(root, 0, 11.6, 0), col, mat)
end

BUILDERS.K = function(m, root, col)
	local mat = Enum.Material.Marble
	cyl(m, 7.8, 1.2, at(root, 0, 0.6, 0), col, mat)
	cyl(m, 5, 6, at(root, 0, 4.2, 0), col, mat)
	cyl(m, 6.4, 1, at(root, 0, 7.7, 0), col, mat)
	cyl(m, 5.4, 2, at(root, 0, 9.2, 0), GOLD, Enum.Material.Metal)
	cyl(m, 3.2, 0.8, at(root, 0, 10.6, 0), col, mat)
	block(m, 1.2, 4.2, 1.2, at(root, 0, 13, 0), GOLD, Enum.Material.Metal)
	block(m, 3.4, 1.2, 1.2, at(root, 0, 13.6, 0), GOLD, Enum.Material.Metal)
end

local function setSquareAttr(model, sq)
	local name = Rules.sqName(sq)
	for _, d in ipairs(model:GetDescendants()) do
		if d:IsA("BasePart") and d.Name ~= "Pivot" then
			d:SetAttribute("square", name)
		end
	end
end

-- Game ------------------------------------------------------------------------------
local Game = {}
Game.__index = Game

function Game.new(ctx)
	local self = setmetatable({ ctx = ctx }, Game)
	self.destroyed = false
	self.over = false
	self.started = false
	self.finished = false
	self.state = Rules.new()
	self.moveStrs = {}
	self.pieces = {} -- sq -> Model
	self.jobs = {}
	self.animBusy = false
	self.thinking = false
	self.clocks = { w = START_TIME, b = START_TIME }
	self.lastTick = os.clock()
	self.clockRunning = false
	self.drawOfferFrom = nil
	self.drawOfferAt = 0
	self.drawCool = { [1] = 0, [2] = 0 }
	self.checkHL = nil

	local c1 = ctx.getCosmetic(1, "chessSet")
	local c2 = ctx.getCosmetic(2, "chessSet")
	self.colW = (c1 and c1.color) or Color3.fromRGB(240, 240, 235)
	self.colB = (c2 and (c2.color2 or c2.color)) or Color3.fromRGB(35, 35, 40)

	self.deco = Instance.new("Folder")
	self.deco.Name = "Decor"
	self.deco.Parent = ctx.folder
	self.tiles = Instance.new("Folder")
	self.tiles.Name = "Tiles"
	self.tiles.Parent = ctx.folder
	self.piecesFolder = Instance.new("Folder")
	self.piecesFolder.Name = "Pieces"
	self.piecesFolder.Parent = ctx.folder

	self:BuildArena()
	self:BuildAllPieces()
	return self
end

-- Arena -------------------------------------------------------------------------------
function Game:BuildArena()
	local ctx = self.ctx
	local o = ctx.origin
	local deco = self.deco
	local stone = Color3.fromRGB(128, 128, 138)
	local darkStone = Color3.fromRGB(86, 86, 98)

	self.fxPart = newPart(deco, Vector3.new(1, 1, 1), o * CFrame.new(0, 12, 0), stone)
	self.fxPart.Transparency = 1
	self.fxPart.CanQuery = false

	-- courtyard floor
	block(deco, 300, 2, 300, o * CFrame.new(0, -1, 0), Color3.fromRGB(98, 102, 94), Enum.Material.Cobblestone)

	-- tiles
	for sq = 1, 64 do
		local light = Rules.sqShade(sq) == 1
		local lp = sqLocal(sq)
		local t = block(
			self.tiles,
			TILE,
			2,
			TILE,
			o * CFrame.new(lp.X, 1, lp.Z),
			light and Color3.fromRGB(236, 226, 205) or Color3.fromRGB(84, 98, 120),
			light and Enum.Material.Marble or Enum.Material.Slate
		)
		t.CanCollide = true
		t:SetAttribute("square", Rules.sqName(sq))
	end

	-- raised stone border
	for _, s in ipairs({ -1, 1 }) do
		block(deco, 112, 4, 8, o * CFrame.new(0, 2, 52 * s), stone, Enum.Material.Granite).CanCollide = true
		block(deco, 8, 4, 96, o * CFrame.new(52 * s, 2, 0), stone, Enum.Material.Granite).CanCollide = true
		block(deco, 112, 0.5, 1.2, o * CFrame.new(0, 4.25, 48.6 * s), GOLD, Enum.Material.Metal)
		block(deco, 1.2, 0.5, 96, o * CFrame.new(48.6 * s, 4.25, 0), GOLD, Enum.Material.Metal)
		for _, sx in ipairs({ -1, 1 }) do
			block(deco, 10, 9, 10, o * CFrame.new(52 * sx, 4.5, 52 * s), darkStone, Enum.Material.Granite)
			ball(deco, 4, o * CFrame.new(52 * sx, 11, 52 * s), GOLD, Enum.Material.Metal)
		end
	end

	-- rank / file labels
	local function label(text, localPos)
		local p = newPart(deco, Vector3.new(1, 0.2, 1), o * CFrame.new(localPos), stone)
		p.Transparency = 1
		p.CanQuery = false
		local bb = Instance.new("BillboardGui")
		bb.Size = UDim2.fromOffset(44, 44)
		bb.StudsOffset = Vector3.new(0, 2.2, 0)
		bb.AlwaysOnTop = false
		bb.MaxDistance = 400
		bb.Adornee = p
		bb.Parent = p
		local tl = Instance.new("TextLabel")
		tl.BackgroundTransparency = 1
		tl.Size = UDim2.fromScale(1, 1)
		tl.Text = text
		tl.Font = Enum.Font.FredokaOne
		tl.TextScaled = true
		tl.TextColor3 = GOLD
		tl.TextStrokeTransparency = 0.2
		tl.Parent = bb
	end
	for f = 1, 8 do
		local x = (4.5 - f) * TILE
		local letter = string.sub("abcdefgh", f, f)
		label(letter, Vector3.new(x, 4.3, -52))
		label(letter, Vector3.new(x, 4.3, 52))
	end
	for r = 1, 8 do
		local z = (r - 4.5) * TILE
		label(tostring(r), Vector3.new(-52, 4.3, z))
		label(tostring(r), Vector3.new(52, 4.3, z))
	end

	-- balconies (player stands) + back walls + banners
	for _, s in ipairs({ -1, 1 }) do
		local seatColor = ctx.seats[seatOfColor(s == -1 and "w" or "b")].color
		block(deco, 64, 2, 26, o * CFrame.new(0, 9, 70 * s), stone, Enum.Material.Slate).CanCollide = true
		block(deco, 64, 3, 1.5, o * CFrame.new(0, 11.5, 57.75 * s), darkStone, Enum.Material.Granite).CanCollide = true
		block(deco, 64, 3, 1.5, o * CFrame.new(0, 11.5, 82.25 * s), darkStone, Enum.Material.Granite).CanCollide = true
		for _, sx in ipairs({ -1, 1 }) do
			block(deco, 1.5, 3, 26, o * CFrame.new(31.25 * sx, 11.5, 70 * s), darkStone, Enum.Material.Granite).CanCollide = true
			for _, zz in ipairs({ 59.5, 80.5 }) do
				cyl(deco, 4, 8, o * CFrame.new(28 * sx, 4, zz * s), stone, Enum.Material.Granite)
			end
		end
		-- back wall + merlons
		block(deco, 160, 40, 4, o * CFrame.new(0, 20, 90 * s), darkStone, Enum.Material.Brick)
		for i = -7, 7 do
			block(deco, 6, 5, 4, o * CFrame.new(i * 10, 42.5, 90 * s), darkStone, Enum.Material.Brick)
		end
		-- banners on the wall in the seat colour
		for _, bx in ipairs({ -30, 0, 30 }) do
			block(deco, 10, 24, 0.6, o * CFrame.new(bx, 24, 87.6 * s), seatColor, Enum.Material.Fabric)
			block(deco, 12, 1.2, 1, o * CFrame.new(bx, 36.6, 87.6 * s), GOLD, Enum.Material.Metal)
		end
		-- balcony lamps
		for _, lx in ipairs({ -26, 26 }) do
			local lamp = ball(deco, 2, o * CFrame.new(lx, 14.5, 70 * s), Color3.fromRGB(255, 220, 140), Enum.Material.Neon)
			local pl = Instance.new("PointLight")
			pl.Range = 30
			pl.Brightness = 1.5
			pl.Color = Color3.fromRGB(255, 214, 150)
			pl.Parent = lamp
		end
		-- side walls
		block(deco, 4, 34, 190, o * CFrame.new(80 * s, 17, 0), darkStone, Enum.Material.Brick)
		for z = -84, 84, 12 do
			block(deco, 4, 5, 6, o * CFrame.new(80 * s, 36.5, z), darkStone, Enum.Material.Brick)
		end
		-- torches along the side wall
		for z = -60, 60, 30 do
			local x = 77 * s
			block(deco, 1, 6, 1, o * CFrame.new(x, 8, z), Color3.fromRGB(90, 60, 35), Enum.Material.Wood)
			local flame = ball(deco, 2.4, o * CFrame.new(x, 12, z), Color3.fromRGB(255, 140, 40), Enum.Material.Neon)
			local pl = Instance.new("PointLight")
			pl.Range = 34
			pl.Brightness = 2
			pl.Color = Color3.fromRGB(255, 170, 90)
			pl.Parent = flame
			local fire = Instance.new("Fire")
			fire.Size = 5
			fire.Heat = 6
			fire.Parent = flame
		end
	end

	-- corner towers with crenellations and flags
	for _, sx in ipairs({ -1, 1 }) do
		for _, sz in ipairs({ -1, 1 }) do
			local cx, cz = 80 * sx, 90 * sz
			cyl(deco, 22, 56, o * CFrame.new(cx, 28, cz), darkStone, Enum.Material.Brick)
			cyl(deco, 25, 3, o * CFrame.new(cx, 57.5, cz), stone, Enum.Material.Granite)
			for i = 0, 7 do
				local ang = math.rad(i * 45)
				block(deco, 4, 5, 4, o * CFrame.new(cx, 61.5, cz) * CFrame.Angles(0, ang, 0) * CFrame.new(10, 0, 0), darkStone, Enum.Material.Brick)
			end
			block(deco, 0.8, 16, 0.8, o * CFrame.new(cx, 67, cz), Color3.fromRGB(70, 70, 70), Enum.Material.Metal)
			local flagColor = ctx.seats[seatOfColor(sz == -1 and "w" or "b")].color
			block(deco, 8, 5, 0.4, o * CFrame.new(cx + 4 * -sx, 72, cz), flagColor, Enum.Material.Fabric)
		end
	end
end

-- Pieces ------------------------------------------------------------------------------
function Game:BuildPiece(ptype, color, sq)
	local yaw = (color == "w") and 0 or math.pi
	local root = self.ctx.origin * CFrame.new(sqLocal(sq)) * CFrame.Angles(0, yaw, 0)
	local model = Instance.new("Model")
	model.Name = color .. ptype
	local pivot = newPart(model, Vector3.new(1, 1, 1), root, Color3.new(1, 1, 1))
	pivot.Name = "Pivot"
	pivot.Transparency = 1
	pivot.CanQuery = false
	local builder = BUILDERS[ptype]
	local col = (color == "w") and self.colW or self.colB
	builder(model, root, col)
	model.PrimaryPart = pivot
	model:SetAttribute("yaw", yaw)
	model:SetAttribute("pieceColor", color)
	setSquareAttr(model, sq)
	model.Parent = self.piecesFolder
	return model
end

function Game:BuildAllPieces()
	for _, m in pairs(self.pieces) do
		if m and m.Parent then
			m:Destroy()
		end
	end
	-- Sweep orphaned piece models too: after a mid-animation error the moving/
	-- captured piece was already removed from self.pieces, so the loop above
	-- would leave its model behind as a ghost duplicate.
	if self.piecesFolder then
		for _, ch in ipairs(self.piecesFolder:GetChildren()) do
			if ch:IsA("Model") then
				ch:Destroy()
			end
		end
	end
	self.pieces = {}
	for sq = 1, 64 do
		local p = self.state.board[sq]
		if p ~= 0 then
			self.pieces[sq] = self:BuildPiece(Rules.TYPE[p], Rules.COLOR[p], sq)
		end
	end
end

-- FX ----------------------------------------------------------------------------------
function Game:PlaySound(id, volume, pitch)
	if self.destroyed or not self.fxPart then
		return
	end
	local s = Instance.new("Sound")
	s.SoundId = id
	s.Volume = volume or 0.8
	s.PlaybackSpeed = pitch or 1
	s.RollOffMinDistance = 80
	s.RollOffMaxDistance = 500
	s.Parent = self.fxPart
	s:Play()
	Debris:AddItem(s, 5)
end

function Game:Burst(localPos, color, count)
	local p = newPart(self.deco, Vector3.new(0.5, 0.5, 0.5), self.ctx.origin * CFrame.new(localPos), color)
	p.Transparency = 1
	p.CanQuery = false
	local e = Instance.new("ParticleEmitter")
	e.Rate = 0
	e.Color = ColorSequence.new(color)
	e.Speed = NumberRange.new(10, 24)
	e.SpreadAngle = Vector2.new(180, 180)
	e.Lifetime = NumberRange.new(0.5, 1.1)
	e.Size = NumberSequence.new(1.8, 0)
	e.Transparency = NumberSequence.new(0, 1)
	e.LightEmission = 0.4
	e.Acceleration = Vector3.new(0, -28, 0)
	e.Parent = p
	e:Emit(count or 20)
	Debris:AddItem(p, 2.5)
end

function Game:ClearCheck()
	if self.checkHL then
		self.checkHL:Destroy()
		self.checkHL = nil
	end
end

function Game:SetCheck(sq)
	self:ClearCheck()
	local model = self.pieces[sq]
	if not model then
		return
	end
	local hl = Instance.new("Highlight")
	hl.FillColor = Color3.fromRGB(255, 40, 40)
	hl.OutlineColor = Color3.fromRGB(255, 220, 220)
	hl.FillTransparency = 0.7
	hl.DepthMode = Enum.HighlightDepthMode.Occluded
	hl.Parent = model
	TweenService:Create(
		hl,
		TweenInfo.new(0.45, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
		{ FillTransparency = 0.1 }
	):Play()
	self.checkHL = hl
	self:PlaySound(SND.warn, 0.9, 1.3)
end

-- Captured pieces fly off and shatter into chips.
function Game:Shatter(model, dir)
	if not model or not model.Parent then
		return
	end
	local rng = self.ctx.rng
	local firstColor = Color3.new(1, 1, 1)
	local haveColor = false
	local center = model:GetPivot().Position
	local parts = {}
	for _, d in ipairs(model:GetDescendants()) do
		if d:IsA("BasePart") then
			if d.Name == "Pivot" then
				d:Destroy()
			else
				parts[#parts + 1] = d
				if not haveColor then
					firstColor = d.Color
					haveColor = true
				end
			end
		end
	end
	for _, p in ipairs(parts) do
		p:SetAttribute("square", nil)
		p.CanQuery = false
		p.Anchored = false
		p.CanCollide = true
		p.AssemblyLinearVelocity = dir * rng:NextNumber(20, 55)
			+ Vector3.new(rng:NextNumber(-14, 14), rng:NextNumber(28, 55), rng:NextNumber(-14, 14))
		p.AssemblyAngularVelocity = Vector3.new(rng:NextNumber(-12, 12), rng:NextNumber(-12, 12), rng:NextNumber(-12, 12))
	end
	for _ = 1, 16 do
		local sz = rng:NextNumber(0.6, 1.5)
		local chip = newPart(self.piecesFolder, Vector3.new(sz, sz, sz), CFrame.new(center + Vector3.new(0, 4, 0)), firstColor, Enum.Material.Marble)
		chip.CanQuery = false
		chip.Anchored = false
		chip.CanCollide = true
		chip.AssemblyLinearVelocity = Vector3.new(rng:NextNumber(-30, 30), rng:NextNumber(20, 50), rng:NextNumber(-30, 30)) + dir * 15
		chip.AssemblyAngularVelocity = Vector3.new(rng:NextNumber(-15, 15), rng:NextNumber(-15, 15), rng:NextNumber(-15, 15))
		Debris:AddItem(chip, 3.5)
		task.delay(2, function()
			if chip.Parent then
				TweenService:Create(chip, TweenInfo.new(1.2), { Transparency = 1 }):Play()
			end
		end)
	end
	task.delay(1.8, function()
		for _, p in ipairs(parts) do
			if p.Parent then
				TweenService:Create(p, TweenInfo.new(1.2), { Transparency = 1 }):Play()
			end
		end
	end)
	Debris:AddItem(model, 3.6)
	self:Burst(self.ctx.origin:PointToObjectSpace(center) + Vector3.new(0, 3, 0), firstColor, 28)
	self:PlaySound(SND.hit, 1, 0.8)
end

function Game:Glide(list, dur, midCb)
	local t0 = os.clock()
	local midDone = false
	while not self.destroyed do
		local a = math.clamp((os.clock() - t0) / dur, 0, 1)
		local e = a * a * (3 - 2 * a)
		for _, it in ipairs(list) do
			local pos = it.from:Lerp(it.to, e) + Vector3.new(0, it.arc * math.sin(math.pi * a), 0)
			it.model:PivotTo(self.ctx.origin * CFrame.new(pos) * CFrame.Angles(0, it.yaw, 0))
		end
		if midCb and not midDone and a >= 0.72 then
			midDone = true
			midCb()
		end
		if a >= 1 then
			break
		end
		task.wait(1 / 30)
	end
end

function Game:ToppleKing(sq, fallDir)
	local model = self.pieces[sq]
	if not model or not model.Parent then
		return
	end
	local base = sqLocal(sq)
	local yaw = model:GetAttribute("yaw") or 0
	local dur = 2.6
	local t0 = os.clock()
	self:PlaySound(SND.swoosh, 0.8, 0.6)
	while not self.destroyed do
		local a = math.clamp((os.clock() - t0) / dur, 0, 1)
		local ang = a * a * a * math.rad(88)
		local cf = self.ctx.origin
			* CFrame.new(base + Vector3.new(0, 4 * math.sin(ang), 0))
			* CFrame.Angles(ang * fallDir, 0, 0)
			* CFrame.Angles(0, yaw, 0)
		model:PivotTo(cf)
		if a >= 1 then
			break
		end
		task.wait(1 / 30)
	end
	self:Burst(base + Vector3.new(0, 2, 0), Color3.fromRGB(220, 220, 220), 40)
	self:PlaySound(SND.hit, 1.2, 0.6)
end

-- Animation job queue --------------------------------------------------------------------
function Game:RunMoveJob(job)
	local m = job.m
	self:ClearCheck()
	local model = self.pieces[m.from]
	if not model then
		error("missing piece at " .. tostring(m.from))
	end
	local ptype = Rules.TYPE[m.piece]
	local color = Rules.COLOR[m.piece]
	local victim = nil
	if m.cap then
		victim = self.pieces[m.capSq]
		self.pieces[m.capSq] = nil
	end
	self.pieces[m.from] = nil

	local fromP, toP = sqLocal(m.from), sqLocal(m.to)
	local dist = (toP - fromP).Magnitude / TILE
	local dur = math.min(0.45 + 0.09 * dist, 1.1)
	local arc = 2.5
	if ptype == "N" then
		dur = 0.85
		arc = 14
	end
	local list = {
		{ model = model, from = fromP, to = toP, arc = arc, yaw = model:GetAttribute("yaw") or 0 },
	}
	local rook, rookTo = nil, nil
	if m.flag == "castleK" then
		rook = self.pieces[m.to + 1]
		self.pieces[m.to + 1] = nil
		rookTo = m.to - 1
		if rook then
			list[#list + 1] = { model = rook, from = sqLocal(m.to + 1), to = sqLocal(rookTo), arc = 4, yaw = rook:GetAttribute("yaw") or 0 }
		end
	elseif m.flag == "castleQ" then
		rook = self.pieces[m.to - 2]
		self.pieces[m.to - 2] = nil
		rookTo = m.to + 1
		if rook then
			list[#list + 1] = { model = rook, from = sqLocal(m.to - 2), to = sqLocal(rookTo), arc = 4, yaw = rook:GetAttribute("yaw") or 0 }
		end
	end

	self:PlaySound(SND.swoosh, 0.6, ptype == "N" and 1.3 or 1)
	local dir = toP - fromP
	dir = Vector3.new(dir.X, 0, dir.Z)
	dir = dir.Magnitude > 0.01 and dir.Unit or Vector3.new(0, 0, 1)
	-- direction in world space for the shatter velocity
	local worldDir = self.ctx.origin:VectorToWorldSpace(dir)
	self:Glide(list, dur, function()
		if victim then
			self:Shatter(victim, worldDir)
		end
	end)
	if self.destroyed then
		return
	end
	if victim and victim.Parent and victim:IsDescendantOf(self.piecesFolder) and victim.PrimaryPart then
		-- mid callback never fired (should not happen) - make sure it still goes
		self:Shatter(victim, worldDir)
	end

	if m.promo then
		model:Destroy()
		model = self:BuildPiece(m.promo, color, m.to)
		self:Burst(toP + Vector3.new(0, 6, 0), GOLD, 40)
		self:PlaySound(SND.win, 0.5, 1.4)
	else
		setSquareAttr(model, m.to)
		self:Burst(toP + Vector3.new(0, 0.5, 0), Color3.fromRGB(210, 205, 190), 12)
	end
	self.pieces[m.to] = model
	if rook and rookTo then
		setSquareAttr(rook, rookTo)
		self.pieces[rookTo] = rook
	end
	self:PlaySound(SND.place, 0.7, ptype == "P" and 1.2 or 0.9)

	if job.check and job.checkSq then
		self:SetCheck(job.checkSq)
	end
end

function Game:RunJob(job)
	if job.kind == "move" then
		self:RunMoveJob(job)
	elseif job.kind == "end" then
		if job.loserSq then
			if job.endKind == "checkmate" then
				self:ToppleKing(job.loserSq, job.fallDir or 1)
				task.wait(2.2)
			else
				self:ToppleKing(job.loserSq, job.fallDir or 1)
				task.wait(1.4)
			end
		else
			task.wait(3)
		end
		self:Conclude(job.winner)
	end
end

function Game:AnimatorLoop()
	while not self.destroyed do
		-- two fast humans can outrun the 0.45-1.1s animations: if move jobs pile
		-- up, drop them (snapping pieces to the committed state) so the board
		-- and especially the end-of-game job don't fall far behind
		local moveCount = 0
		for _, j in ipairs(self.jobs) do
			if j.kind == "move" then
				moveCount += 1
			end
		end
		if moveCount > 2 then
			local keep = {}
			for _, j in ipairs(self.jobs) do
				if j.kind == "end" then
					keep[#keep + 1] = j
				end
			end
			self.jobs = keep
			local okBuild, buildErr = pcall(function()
				self:BuildAllPieces()
			end)
			if not okBuild then
				warn("[Chess] backlog rebuild error: " .. tostring(buildErr))
			end
		end
		local job = table.remove(self.jobs, 1)
		if job then
			self.animBusy = true
			local ok, err = pcall(function()
				self:RunJob(job)
			end)
			if not ok then
				warn("[Chess] animation error: " .. tostring(err))
				-- recover: rebuild pieces from the authoritative state, drop stale move jobs
				local keep = {}
				for _, j in ipairs(self.jobs) do
					if j.kind == "end" then
						keep[#keep + 1] = j
					end
				end
				self.jobs = keep
				if job.kind == "end" then
					self:Conclude(job.winner)
				else
					self:BuildAllPieces()
				end
			end
			self.animBusy = false
		else
			task.wait(0.05)
		end
	end
end

-- Match flow ----------------------------------------------------------------------------
function Game:ClockNow()
	local w, b = self.clocks.w, self.clocks.b
	if self.clockRunning and not self.over then
		local el = os.clock() - self.lastTick
		if self.state.turn == "w" then
			w -= el
		else
			b -= el
		end
	end
	return math.max(w, 0), math.max(b, 0)
end

function Game:SyncPayload()
	local w, b = self:ClockNow()
	local moves = {}
	for i, s in ipairs(self.moveStrs) do
		moves[i] = s
	end
	return {
		moves = moves,
		w = w,
		b = b,
		turn = self.state.turn,
		running = self.clockRunning and not self.over,
		started = self.started,
		over = self.over,
	}
end

function Game:Start()
	if self.destroyed then
		return
	end
	local ctx = self.ctx
	for i = 1, 2 do
		local s = ctx.seats[i]
		if s and not s.isBot then
			ctx.setMovement(i, false)
			local z = (i == 1) and -70 or 70
			ctx.teleport(i, ctx.origin * CFrame.lookAt(Vector3.new(0, 13.5, z), Vector3.new(0, 13.5, 0)))
		end
	end
	ctx.broadcast("sync", self:SyncPayload())
	task.spawn(function()
		self:AnimatorLoop()
	end)
	task.spawn(function()
		task.wait(3.2)
		if self.destroyed then
			return
		end
		self.started = true
		self.clockRunning = true
		self.lastTick = os.clock()
		ctx.broadcast("go", {})
		ctx.broadcast("clock", self:ClockPayload())
		task.spawn(function()
			self:ClockLoop()
		end)
		task.spawn(function()
			self:BotLoop()
		end)
	end)
end

function Game:ClockPayload()
	local w, b = self:ClockNow()
	return { w = w, b = b, turn = self.state.turn, running = self.clockRunning and not self.over }
end

function Game:ClockLoop()
	local lastSend = os.clock()
	while not self.destroyed and not self.over do
		task.wait(0.2)
		if self.destroyed or self.over then
			break
		end
		local w, b = self:ClockNow()
		local cur = (self.state.turn == "w") and w or b
		if cur <= 0 then
			self:Flag(self.state.turn)
			break
		end
		if os.clock() - lastSend > 4 then
			lastSend = os.clock()
			self.ctx.broadcast("clock", self:ClockPayload())
		end
	end
end

function Game:Flag(color)
	if self.over then
		return
	end
	local winnerColor = Rules.opp(color)
	if Rules.canMate(self.state, winnerColor) then
		self:EndGame("timeout", seatOfColor(winnerColor), color)
	else
		self:EndGame("timeoutdraw", nil, nil)
	end
end

-- loserColor optional: that colour's king topples
function Game:EndGame(kind, winnerSeat, loserColor)
	if self.over then
		return
	end
	self.over = true
	local w, b = self:ClockNow()
	self.clocks.w, self.clocks.b = w, b
	self.clockRunning = false
	self.ctx.broadcast("end", {
		kind = kind,
		winner = winnerSeat or 0,
		text = END_TEXT[kind] or "Game over",
	})
	local job = { kind = "end", endKind = kind, winner = winnerSeat }
	if loserColor then
		job.loserSq = self.state.king[loserColor]
		job.fallDir = (loserColor == "w") and 1 or -1
	end
	table.insert(self.jobs, job)
end

function Game:Conclude(winnerSeat)
	if self.destroyed or self.finished then
		return
	end
	self.finished = true
	local ranking
	if winnerSeat == 1 then
		ranking = { 1, 2 }
	elseif winnerSeat == 2 then
		ranking = { 2, 1 }
	else
		ranking = { 1, 2 }
	end
	self.ctx.finish(ranking)
end

function Game:FinishByResult(result)
	if result == "checkmate" then
		local loser = self.state.turn
		self:EndGame("checkmate", seatOfColor(Rules.opp(loser)), loser)
	else
		self:EndGame(result, nil, nil)
	end
end

-- Apply an already-validated legal move.
function Game:ApplyMove(m, legal)
	if self.over or not self.started then
		return false
	end
	local state = self.state
	local mover = state.turn
	local now = os.clock()
	local rem = self.clocks[mover] - (now - self.lastTick)
	if rem <= 0 then
		self:Flag(mover)
		return false
	end
	self.clocks[mover] = rem + INCREMENT
	self.lastTick = now
	local san, check, nlegal = Rules.commit(state, m, legal)
	local result = Rules.status(state, nlegal)
	self.moveStrs[#self.moveStrs + 1] = Rules.moveStr(m)
	if self.drawOfferFrom then
		-- a move silently cancels any live draw offer: tell the recipient so
		-- their ACCEPT panel doesn't outlive the offer
		local offerer = self.drawOfferFrom
		self.drawOfferFrom = nil
		self.ctx.send((offerer == 1) and 2 or 1, "drawDeclined", {})
	end
	self.ctx.broadcast("move", {
		from = m.from,
		to = m.to,
		promo = m.promo or "",
		san = san,
		n = state.plies,
		w = self.clocks.w,
		b = self.clocks.b,
		turn = state.turn,
		check = check,
		cap = m.cap ~= nil,
	})
	table.insert(self.jobs, {
		kind = "move",
		m = m,
		check = check,
		checkSq = check and state.king[state.turn] or nil,
	})
	if result then
		self:FinishByResult(result)
	end
	return true
end

function Game:BotLoop()
	while not self.destroyed and not self.over do
		task.wait(0.25)
		if self.destroyed or self.over then
			break
		end
		if not self.thinking then
			local seat = seatOfColor(self.state.turn)
			local s = self.ctx.seats[seat]
			if s and s.isBot then
				self.thinking = true
				local ok, err = pcall(function()
					self:BotMove(seat)
				end)
				if not ok then
					warn("[Chess] bot error: " .. tostring(err))
					-- fall back to a random legal move so the game never stalls
					if not self.over and not self.destroyed and seatOfColor(self.state.turn) == seat then
						local legal = Rules.legalMoves(self.state)
						if #legal > 0 then
							self:ApplyMove(legal[self.ctx.rng:NextInteger(1, #legal)], legal)
						end
					end
				end
				self.thinking = false
			end
		end
	end
end

function Game:BotMove(seat)
	local ctx = self.ctx
	local startPly = self.state.plies
	local color = self.state.turn
	local w, b = self:ClockNow()
	local mine = (color == "w") and w or b
	local t = 0.8 + ctx.rng:NextNumber() * 0.7
	t = math.min(t, math.max(0.15, mine / 25))
	local t0 = os.clock()
	local mv = Bot.choose(self.state, {
		time = t,
		rng = ctx.rng,
		shouldAbort = function()
			return self.destroyed or self.over
		end,
	})
	while os.clock() - t0 < t * 0.7 and not self.destroyed and not self.over do
		task.wait(0.05)
	end
	-- wait for the previous animation to finish so moves play in order
	while (self.animBusy or #self.jobs > 0) and not self.destroyed and not self.over do
		task.wait(0.05)
	end
	if self.destroyed or self.over or self.state.plies ~= startPly then
		return
	end
	local legal = Rules.legalMoves(self.state)
	if #legal == 0 then
		return
	end
	local m = mv and Rules.findMove(legal, mv.from, mv.to, mv.promo) or nil
	if not m then
		m = legal[ctx.rng:NextInteger(1, #legal)]
	end
	self:ApplyMove(m, legal)
end

-- Client input ---------------------------------------------------------------------------
local function isSquare(n)
	return type(n) == "number" and n % 1 == 0 and n >= 1 and n <= 64
end

function Game:OnAction(player, seat, action, data)
	if self.destroyed then
		return
	end
	if action == "sync" then
		self.ctx.send(seat, "sync", self:SyncPayload())
		return
	end
	if self.over or not self.started then
		return
	end
	local ctx = self.ctx
	if action == "move" then
		if type(data) ~= "table" then
			return
		end
		if seatOfColor(self.state.turn) ~= seat then
			ctx.send(seat, "reject", { reason = "Not your turn" })
			return
		end
		if not isSquare(data.from) or not isSquare(data.to) then
			return
		end
		local promo = data.promo
		if promo ~= nil and (type(promo) ~= "string" or not string.find("QRBN", promo, 1, true) or #promo ~= 1) then
			promo = nil
		end
		local legal = Rules.legalMoves(self.state)
		local m = Rules.findMove(legal, data.from, data.to, promo)
		if not m then
			ctx.send(seat, "reject", { reason = "Illegal move" })
			return
		end
		self:ApplyMove(m, legal)
	elseif action == "resign" then
		local loserColor = (seat == 1) and "w" or "b"
		self:EndGame("resign", (seat == 1) and 2 or 1, loserColor)
	elseif action == "offerDraw" then
		local now = os.clock()
		if now < self.drawCool[seat] or self.drawOfferFrom == seat then
			return
		end
		self.drawCool[seat] = now + 15
		local other = (seat == 1) and 2 or 1
		local os2 = ctx.seats[other]
		if os2 and os2.isBot then
			task.delay(1.2, function()
				if self.destroyed or self.over then
					return
				end
				local ev = Bot.evaluate(self.state) -- side to move perspective
				local botColor = (other == 1) and "w" or "b"
				local botScore = (self.state.turn == botColor) and ev or -ev
				if botScore <= -120 then
					self:EndGame("agreed", nil, nil)
				else
					ctx.send(seat, "drawDeclined", {})
				end
			end)
		else
			self.drawOfferFrom = seat
			self.drawOfferAt = now
			ctx.send(other, "drawOffer", {})
		end
	elseif action == "acceptDraw" then
		-- offers expire after 20s, matching the client's panel auto-hide
		if self.drawOfferFrom and self.drawOfferFrom ~= seat and os.clock() - (self.drawOfferAt or 0) <= 20 then
			self.drawOfferFrom = nil
			self:EndGame("agreed", nil, nil)
		elseif self.drawOfferFrom and self.drawOfferFrom ~= seat then
			local from = self.drawOfferFrom
			self.drawOfferFrom = nil
			ctx.send(from, "drawDeclined", {})
		end
	elseif action == "declineDraw" then
		if self.drawOfferFrom and self.drawOfferFrom ~= seat and os.clock() - (self.drawOfferAt or 0) <= 20 then
			local from = self.drawOfferFrom
			self.drawOfferFrom = nil
			ctx.send(from, "drawDeclined", {})
		elseif self.drawOfferFrom and self.drawOfferFrom ~= seat then
			self.drawOfferFrom = nil
		end
	end
end

function Game:OnPlayerLeft(player, seat)
	-- MatchService already turned the seat into a bot; BotLoop picks it up.
	if self.drawOfferFrom == seat then
		self.drawOfferFrom = nil
	end
end

function Game:Destroy()
	self.destroyed = true
	self.over = true
	self.jobs = {}
	self:ClearCheck()
end

return Game
