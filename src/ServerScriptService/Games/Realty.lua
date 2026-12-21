-- Realty Rumble — server game module.
-- A property-trading board game in the (original) city of Bigman Bay, played on
-- a giant 3D board where the players' avatars ARE the tokens.
--
-- Flow: one main thread runs turns sequentially. Whenever the game needs a
-- decision it calls _await(), which waits for the seat's human (with a visible
-- timer) or lets the bot brain decide (also used for AFK humans).

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local Debris = game:GetService("Debris")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Board = require(Shared:WaitForChild("Rules"):WaitForChild("RealtyBoard"))

local TURN_TIME = 20
local BUY_TIME = 15
local RAISE_TIME = 25
local TRADE_TIME = 15
local AUCTION_TIME = 10
local AFK_TIME = 6
local MATCH_CAP = 20 * 60
local HOP_TIME = 0.24
local FAST_HOP_TIME = 0.11
local TILE_TOP = 1 -- tile top surface (board-local Y)
local MAX_HOUSES = 5 -- 5 = tower

local SPREAD = {
	Vector3.new(-3, 0, -3),
	Vector3.new(3, 0, -3),
	Vector3.new(-3, 0, 3),
	Vector3.new(3, 0, 3),
	Vector3.new(0, 0, -4.5),
	Vector3.new(0, 0, 4.5),
}

local DICE_REST = { Vector3.new(-5, 2.9, 16), Vector3.new(5, 2.9, 16) }
local DIE_ROT = {
	CFrame.new(),
	CFrame.Angles(math.rad(90), 0, 0),
	CFrame.Angles(0, 0, math.rad(90)),
	CFrame.Angles(0, 0, math.rad(-90)),
	CFrame.Angles(math.rad(-90), 0, 0),
	CFrame.Angles(math.rad(180), 0, 0),
}
local PIPS = { { 5 }, { 1, 9 }, { 1, 5, 9 }, { 1, 3, 7, 9 }, { 1, 3, 5, 7, 9 }, { 1, 3, 4, 6, 7, 9 } }
local DIE_FACES = {
	{ Enum.NormalId.Top, 1 },
	{ Enum.NormalId.Bottom, 6 },
	{ Enum.NormalId.Front, 2 },
	{ Enum.NormalId.Back, 5 },
	{ Enum.NormalId.Right, 3 },
	{ Enum.NormalId.Left, 4 },
}

local GOLD = Color3.fromRGB(255, 205, 40)
local GREEN = Color3.fromRGB(60, 230, 120)
local RED = Color3.fromRGB(255, 80, 70)
local INK = Color3.fromRGB(30, 28, 45)

-- helpers ----------------------------------------------------------------------

local function newPart(parent: Instance, name: string, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material?): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

local function deco(p: BasePart)
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	return p
end

local function guiLabel(parent: Instance, text: string, pos: UDim2, size: UDim2, color: Color3?, font: Enum.Font?): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Position = pos
	l.Size = size
	l.Text = text
	l.TextScaled = true
	l.Font = font or Enum.Font.FredokaOne
	l.TextColor3 = color or INK
	l.Parent = parent
	return l
end

local function surface(part: BasePart, face: Enum.NormalId, pps: number): SurfaceGui
	local sg = Instance.new("SurfaceGui")
	sg.Face = face
	sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	sg.PixelsPerStud = pps
	sg.LightInfluence = 0
	sg.Parent = part
	return sg
end

local function luminance(c: Color3): number
	return 0.299 * c.R + 0.587 * c.G + 0.114 * c.B
end

local function sanitizeList(v: any): { number }
	local out, seen = {}, {}
	if type(v) ~= "table" then
		return out
	end
	for i = 1, math.min(#v, 28) do
		local pos = tonumber(v[i])
		if pos and pos == math.floor(pos) and Board.Ownable[pos] and not seen[pos] then
			seen[pos] = true
			table.insert(out, pos)
		end
	end
	return out
end

local function sanitizeCash(v: any): number
	local n = tonumber(v) or 0
	if n ~= n then
		return 0
	end
	return math.clamp(math.floor(n), 0, 1000000)
end

-- module -----------------------------------------------------------------------

local Game = {}
Game.__index = Game

function Game.new(ctx)
	local self = setmetatable({}, Game)
	self.ctx = ctx
	self.rng = ctx.rng or Random.new()
	self.destroyed = false
	self.finished = false
	self.connections = {}
	self.tokens = {}
	self.players = {}
	for i = 1, #ctx.seats do
		self.players[i] = {
			seat = i,
			cash = Board.StartCash,
			pos = Board.PaydayPos,
			inLockup = false,
			lockupTurns = 0,
			escape = 0,
			bankrupt = false,
			afk = 0,
		}
	end
	self.owner = {}
	self.houses = {}
	self.mortgaged = {}
	self.current = 1
	self.await = nil
	self.awaitId = 0
	self.auction = nil
	self.trade = nil
	self.tradeId = 0
	self.elim = {}
	self.turnCount = 0
	self.botTradeTries = {}
	self.startClock = os.clock()
	self.luckyDeck = self:_shuffled(#Board.LuckyCards)
	self.townDeck = self:_shuffled(#Board.TownCards)
	self.tiles = {}
	self.dice = {}
	self.decks = {}
	self:_buildArena()
	return self
end

function Game:_shuffled(n: number): { number }
	local t = {}
	for i = 1, n do
		t[i] = i
	end
	for i = n, 2, -1 do
		local j = self.rng:NextInteger(1, i)
		t[i], t[j] = t[j], t[i]
	end
	return t
end

function Game:_name(seat: number): string
	local s = self.ctx.seats[seat]
	return s and s.name or ("Seat " .. seat)
end

function Game:_isHuman(seat: number): boolean
	local s = self.ctx.seats[seat]
	return s ~= nil and not s.isBot and s.player ~= nil
end

function Game:_cosmetic(seat: number, slot: string)
	local ok, item = pcall(self.ctx.getCosmetic, seat, slot)
	if ok then
		return item
	end
	return nil
end

function Game:_log(text: string)
	self.ctx.broadcast("Log", { text = text })
end

function Game:_aliveCount(): number
	local n = 0
	for _, p in ipairs(self.players) do
		if not p.bankrupt then
			n += 1
		end
	end
	return n
end

-- arena ------------------------------------------------------------------------

function Game:_buildArena()
	local O = self.ctx.origin
	local model = Instance.new("Model")
	model.Name = "RealtyBoard"
	model.Parent = self.ctx.folder
	self.boardModel = model

	newPart(model, "Water", Vector3.new(600, 1, 600), O * CFrame.new(0, -7, 0), Color3.fromRGB(45, 140, 210), Enum.Material.SmoothPlastic)
	newPart(model, "Island", Vector3.new(460, 2, 460), O * CFrame.new(0, -5, 0), Color3.fromRGB(240, 220, 160), Enum.Material.Sand)
	newPart(model, "Pedestal", Vector3.new(206, 6, 206), O * CFrame.new(0, -3, 0), Color3.fromRGB(40, 34, 72), Enum.Material.SmoothPlastic)
	local centre = newPart(model, "Centre", Vector3.new(148, 0.4, 148), O * CFrame.new(0, 0.2, 0), Color3.fromRGB(205, 238, 220))
	do
		local sg = surface(centre, Enum.NormalId.Top, 6)
		guiLabel(sg, "REALTY RUMBLE", UDim2.fromScale(0.08, 0.34), UDim2.fromScale(0.84, 0.16), Color3.fromRGB(59, 130, 246))
		guiLabel(sg, "~ Welcome to Bigman Bay ~", UDim2.fromScale(0.15, 0.5), UDim2.fromScale(0.7, 0.07), Color3.fromRGB(40, 34, 72))
	end

	-- tiles
	for pos = 1, Board.TileCount do
		self:_buildTile(model, pos)
	end

	-- lockup cage on the inner half of the Lockup corner
	do
		local c = Board.TileLocal(Board.LockupPos)
		local toCentre = Vector3.new(-c.X, 0, -c.Z).Unit
		local cell = c + toCentre * 5
		local half = 5.5
		for side = 0, 3 do
			for k = 0, 5 do
				local a = -half + k * (2 * half / 5)
				local off
				if side == 0 then
					off = Vector3.new(a, 0, -half)
				elseif side == 1 then
					off = Vector3.new(a, 0, half)
				elseif side == 2 then
					off = Vector3.new(-half, 0, a)
				else
					off = Vector3.new(half, 0, a)
				end
				local bar = newPart(model, "Bar", Vector3.new(0.5, 9, 0.5), O * CFrame.new(cell + off + Vector3.new(0, TILE_TOP + 4.5, 0)), Color3.fromRGB(70, 70, 80), Enum.Material.Metal)
				deco(bar)
			end
		end
		local roof = newPart(model, "CageRoof", Vector3.new(2 * half + 0.6, 0.6, 2 * half + 0.6), O * CFrame.new(cell + Vector3.new(0, TILE_TOP + 9.2, 0)), Color3.fromRGB(70, 70, 80), Enum.Material.Metal)
		deco(roof)
		roof.Transparency = 0.6
	end

	-- card piles
	local function pile(kind: string, localPos: Vector3, color: Color3, title: string)
		local p = newPart(model, "Deck_" .. kind, Vector3.new(13, 2, 19), O * CFrame.new(localPos) * CFrame.Angles(0, math.rad(kind == "lucky" and 20 or -20), 0), color)
		local sg = surface(p, Enum.NormalId.Top, 10)
		guiLabel(sg, title, UDim2.fromScale(0.08, 0.3), UDim2.fromScale(0.84, 0.4), Color3.new(1, 1, 1))
		self.decks[kind] = p
	end
	pile("lucky", Vector3.new(-38, 1.4, -32), Color3.fromRGB(249, 140, 30), "🍀 LUCKY DRAW")
	pile("townhall", Vector3.new(38, 1.4, -32), Color3.fromRGB(20, 170, 160), "🏛️ TOWN HALL")

	-- dice
	for i = 1, 2 do
		local die = newPart(model, "Die" .. i, Vector3.new(5, 5, 5), O * CFrame.new(DICE_REST[i]) * DIE_ROT[i == 1 and 5 or 2], Color3.new(1, 1, 1))
		deco(die)
		local pips = {}
		for _, f in ipairs(DIE_FACES) do
			local sg = Instance.new("SurfaceGui")
			sg.Face = f[1]
			sg.CanvasSize = Vector2.new(100, 100)
			sg.LightInfluence = 0.3
			sg.Parent = die
			for _, n in ipairs(PIPS[f[2]]) do
				local col = (n - 1) % 3
				local row = math.floor((n - 1) / 3)
				local pip = Instance.new("Frame")
				pip.AnchorPoint = Vector2.new(0.5, 0.5)
				pip.Position = UDim2.fromScale(0.2 + 0.3 * col, 0.2 + 0.3 * row)
				pip.Size = UDim2.fromScale(0.2, 0.2)
				pip.BorderSizePixel = 0
				pip.BackgroundColor3 = INK
				local corner = Instance.new("UICorner")
				corner.CornerRadius = UDim.new(0.5, 0)
				corner.Parent = pip
				pip.Parent = sg
				table.insert(pips, pip)
			end
		end
		self.dice[i] = { part = die, pips = pips }
	end

	-- bankrupt bench (wide enough for all six centred spots below)
	newPart(model, "Bench", Vector3.new(124, 5, 14), O * CFrame.new(0, -1.5, 122), Color3.fromRGB(120, 80, 50), Enum.Material.WoodPlanks)
	do
		local sign = newPart(model, "BenchSign", Vector3.new(36, 6, 1), O * CFrame.new(0, 7, 129), Color3.fromRGB(40, 34, 72))
		deco(sign)
		local sg = surface(sign, Enum.NormalId.Front, 10)
		guiLabel(sg, "💸 BANKRUPT BENCH 💸", UDim2.fromScale(0.05, 0.15), UDim2.fromScale(0.9, 0.7), Color3.fromRGB(255, 200, 40))
	end

	-- Bigman Bay skyline
	local palette = {
		Color3.fromRGB(120, 140, 200),
		Color3.fromRGB(200, 130, 160),
		Color3.fromRGB(140, 200, 170),
		Color3.fromRGB(230, 200, 120),
		Color3.fromRGB(170, 150, 220),
	}
	for i = 1, 22 do
		local ang = (i / 22) * math.pi * 2 + self.rng:NextNumber(-0.08, 0.08)
		local r = self.rng:NextNumber(185, 212)
		local h = self.rng:NextNumber(18, 48)
		local w = self.rng:NextNumber(12, 20)
		local pos = Vector3.new(math.cos(ang) * r, -4 + h / 2, math.sin(ang) * r)
		local b = newPart(model, "Building", Vector3.new(w, h, w), O * CFrame.new(pos), palette[(i % #palette) + 1])
		deco(b)
		local stripe = newPart(model, "Windows", Vector3.new(w + 0.2, 1.2, w + 0.2), O * CFrame.new(pos + Vector3.new(0, h * 0.25, 0)), Color3.fromRGB(255, 240, 170), Enum.Material.Neon)
		deco(stripe)
	end
end

function Game:_buildTile(model: Model, pos: number)
	local O = self.ctx.origin
	local t = Board.Tiles[pos]
	local c, inward, isCorner = Board.TileLocal(pos)
	local W = isCorner and Board.Corner or Board.TileWidth
	local D = Board.Corner
	local centreY = c + Vector3.new(0, 0.5, 0)
	local cf = O * CFrame.lookAt(centreY, centreY + inward)

	local baseColor = Color3.fromRGB(250, 246, 235)
	if t.kind == "lucky" then
		baseColor = Color3.fromRGB(255, 228, 190)
	elseif t.kind == "townhall" then
		baseColor = Color3.fromRGB(200, 240, 232)
	elseif isCorner then
		baseColor = Color3.fromRGB(255, 248, 205)
	elseif t.kind == "tax" then
		baseColor = Color3.fromRGB(232, 232, 245)
	end
	local base = newPart(model, "Tile" .. pos, Vector3.new(W - 0.3, 1, D - 0.3), cf, baseColor)
	local entry = { base = base, baseColor = baseColor, inward = inward, center = c, buildings = {}, count = 0 }

	local sg = surface(base, Enum.NormalId.Top, 12)
	if isCorner then
		guiLabel(sg, t.icon or "", UDim2.fromScale(0.15, 0.08), UDim2.fromScale(0.7, 0.42))
		guiLabel(sg, t.name, UDim2.fromScale(0.05, 0.52), UDim2.fromScale(0.9, 0.22))
		guiLabel(sg, t.sub or "", UDim2.fromScale(0.08, 0.77), UDim2.fromScale(0.84, 0.13), Color3.fromRGB(90, 85, 120), Enum.Font.GothamBold)
	elseif t.kind == "street" then
		guiLabel(sg, t.name, UDim2.fromScale(0.06, 0.27), UDim2.fromScale(0.88, 0.3))
		guiLabel(sg, "$" .. t.price, UDim2.fromScale(0.1, 0.78), UDim2.fromScale(0.8, 0.14), Color3.fromRGB(30, 120, 60))
	elseif t.kind == "station" or t.kind == "utility" then
		guiLabel(sg, t.icon or "", UDim2.fromScale(0.15, 0.06), UDim2.fromScale(0.7, 0.3))
		guiLabel(sg, t.name, UDim2.fromScale(0.06, 0.4), UDim2.fromScale(0.88, 0.3))
		guiLabel(sg, "$" .. t.price, UDim2.fromScale(0.1, 0.78), UDim2.fromScale(0.8, 0.14), Color3.fromRGB(30, 120, 60))
	else
		guiLabel(sg, t.icon or "", UDim2.fromScale(0.15, 0.08), UDim2.fromScale(0.7, 0.32))
		guiLabel(sg, t.name, UDim2.fromScale(0.06, 0.45), UDim2.fromScale(0.88, 0.25))
		local sub = (t.kind == "tax") and ("Pay $" .. tostring(t.amount)) or "Draw a card!"
		guiLabel(sg, sub, UDim2.fromScale(0.1, 0.76), UDim2.fromScale(0.8, 0.13), Color3.fromRGB(90, 85, 120), Enum.Font.GothamBold)
	end

	if Board.Ownable[pos] then
		local mort = guiLabel(sg, "MORTGAGED", UDim2.fromScale(0, 0.55), UDim2.fromScale(1, 0.18), Color3.fromRGB(255, 255, 255))
		mort.BackgroundTransparency = 0.15
		mort.BackgroundColor3 = Color3.fromRGB(200, 40, 40)
		mort.Visible = false
		mort.ZIndex = 5
		entry.mortLabel = mort

		if t.kind == "street" then
			local sc = c + inward * (D / 2 - 3) + Vector3.new(0, 0.6, 0)
			local strip = newPart(model, "Strip" .. pos, Vector3.new(W - 0.3, 1.2, 6), O * CFrame.lookAt(sc, sc + inward), Board.TileColor(pos))
			entry.strip = strip
		end
		local pc = c - inward * (D / 2 - 1) + Vector3.new(0, 0.55, 0)
		local plate = newPart(model, "OwnerPlate" .. pos, Vector3.new(W - 0.3, 1.1, 1.6), O * CFrame.lookAt(pc, pc + inward), Color3.new(1, 1, 1), Enum.Material.Neon)
		deco(plate)
		plate.Transparency = 1
		entry.plate = plate
	end
	self.tiles[pos] = entry
end

function Game:_tileWorld(pos: number, height: number?): Vector3
	local c = Board.TileLocal(pos)
	return self.ctx.origin:PointToWorldSpace(c + Vector3.new(0, height or 4, 0))
end

function Game:_refreshTile(pos: number)
	local e = self.tiles[pos]
	if not e then
		return
	end
	local owner = self.owner[pos]
	if e.plate then
		if owner then
			local s = self.ctx.seats[owner]
			e.plate.Color = s and s.color or Color3.new(1, 1, 1)
			e.plate.Transparency = 0
		else
			e.plate.Transparency = 1
		end
	end
	local m = self.mortgaged[pos] == true
	if e.mortLabel then
		e.mortLabel.Visible = m
	end
	e.base.Color = m and Color3.fromRGB(170, 165, 160) or e.baseColor
end

function Game:_sparkle(part: BasePart, color: Color3?)
	if self.destroyed or not part.Parent then
		return
	end
	local sp = Instance.new("Sparkles")
	sp.SparkleColor = color or GOLD
	sp.Parent = part
	Debris:AddItem(sp, 1.6)
end

function Game:_sound(part: Instance, id: string, volume: number?)
	if self.destroyed or not part.Parent then
		return
	end
	local s = Instance.new("Sound")
	s.SoundId = id
	s.Volume = volume or 0.6
	s.Parent = part
	s:Play()
	Debris:AddItem(s, 4)
end

-- Buildings grow out of the colour strip: 1-4 houses, 5 = skyscraper tower.
function Game:_setBuildings(pos: number, animate: boolean)
	local e = self.tiles[pos]
	if not e or not e.strip then
		return
	end
	local n = self.houses[pos] or 0
	local old = e.count
	for _, b in ipairs(e.buildings) do
		b:Destroy()
	end
	e.buildings = {}
	e.count = n
	if n == 0 then
		return
	end
	local O = self.ctx.origin
	local owner = self.owner[pos]
	local ownerColor = (owner and self.ctx.seats[owner] and self.ctx.seats[owner].color) or Color3.fromRGB(46, 204, 113)
	local stripCF = e.strip.CFrame
	local up = O.UpVector
	local newParts = {}

	local function add(m: Model, p: BasePart, isNew: boolean)
		deco(p)
		p.Parent = m
		if isNew then
			table.insert(newParts, p)
		end
	end

	if n >= MAX_HOUSES then
		local m = Instance.new("Model")
		m.Name = "Tower"
		m.Parent = self.boardModel
		local isNew = old < MAX_HOUSES
		local H = 15
		local body = newPart(m, "Body", Vector3.new(Board.TileWidth * 0.55, H, 4), stripCF * CFrame.new(0, 0.6 + H / 2, 0), Color3.fromRGB(60, 75, 110), Enum.Material.Glass)
		body.Reflectance = 0.25
		add(m, body, isNew)
		for k = 1, 4 do
			local band = newPart(m, "Band", Vector3.new(Board.TileWidth * 0.57, 0.5, 4.2), stripCF * CFrame.new(0, 0.6 + k * (H / 5), 0), Color3.fromRGB(255, 240, 160), Enum.Material.Neon)
			add(m, band, isNew)
		end
		local top = newPart(m, "Crown", Vector3.new(Board.TileWidth * 0.35, 1.6, 2.6), stripCF * CFrame.new(0, 0.6 + H + 0.8, 0), ownerColor, Enum.Material.Neon)
		add(m, top, isNew)
		local mast = newPart(m, "Antenna", Vector3.new(0.3, 4, 0.3), stripCF * CFrame.new(0, 0.6 + H + 3.6, 0), Color3.fromRGB(220, 220, 230), Enum.Material.Metal)
		add(m, mast, isNew)
		table.insert(e.buildings, m)
	else
		for k = 1, n do
			local m = Instance.new("Model")
			m.Name = "House"
			m.Parent = self.boardModel
			local isNew = k > old
			local x = (k - 2.5) * (Board.TileWidth / 4.4)
			local body = newPart(m, "Body", Vector3.new(2.6, 2, 2.6), stripCF * CFrame.new(x, 0.6 + 1, 0), ownerColor)
			add(m, body, isNew)
			local roof = Instance.new("WedgePart")
			roof.Name = "Roof"
			roof.Anchored = true
			roof.Size = Vector3.new(2.8, 1.4, 1.4)
			roof.Color = Color3.fromRGB(245, 245, 245)
			-- wedge's tall face is at its +Z; point both tall faces at the ridge
			roof.CFrame = stripCF * CFrame.new(x, 0.6 + 2.7, 0.7) * CFrame.Angles(0, math.pi, 0)
			local roof2 = roof:Clone()
			roof2.CFrame = stripCF * CFrame.new(x, 0.6 + 2.7, -0.7)
			add(m, roof, isNew)
			add(m, roof2, isNew)
			table.insert(e.buildings, m)
		end
	end

	if animate and #newParts > 0 then
		for _, p in ipairs(newParts) do
			local target = p.CFrame
			p.CFrame = target - up * 6
			TweenService:Create(p, TweenInfo.new(0.5, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { CFrame = target }):Play()
		end
		self:_sparkle(e.strip)
		self:_sound(e.strip, "rbxasset://sounds/button.wav", 0.7)
	end
end

-- tokens -------------------------------------------------------------------------

function Game:_standLocal(seat: number): (Vector3, Vector3)
	local p = self.players[seat]
	if p.bankrupt then
		local n = #self.players
		local x = -((n - 1) * 18) / 2 + (seat - 1) * 18
		local spot = Vector3.new(x, 0, 122)
		return spot, Vector3.new(spot.X, 0, 0)
	end
	local c, inward, isCorner = Board.TileLocal(p.pos)
	local spread = SPREAD[((seat - 1) % #SPREAD) + 1]
	local spot
	if p.pos == Board.LockupPos then
		local toCentre = Vector3.new(-c.X, 0, -c.Z).Unit
		if p.inLockup then
			spot = c + toCentre * 5 + spread * 0.6
		else
			spot = c - toCentre * 6 + spread * 0.7
		end
	elseif isCorner then
		spot = c + spread
	else
		spot = c - inward * 3 + spread
	end
	return spot, Vector3.zero
end

function Game:_standCF(seat: number): CFrame
	local t = self.tokens[seat]
	local offset = t and t.offset or 3
	local spot, look = self:_standLocal(seat)
	local y = TILE_TOP + offset
	local p = Vector3.new(spot.X, y, spot.Z)
	local target = Vector3.new(look.X, y, look.Z)
	if (target - p).Magnitude < 0.1 then
		target = p + Vector3.new(0, 0, -1)
	end
	return self.ctx.origin * CFrame.lookAt(p, target)
end

function Game:_weldAccessory(t, head: BasePart, part: BasePart, cf: CFrame)
	part.Anchored = false
	part.Massless = true
	deco(part)
	part.CFrame = cf
	part.Parent = t.model
	local w = Instance.new("WeldConstraint")
	w.Part0 = head
	w.Part1 = part
	w.Parent = part
	table.insert(t.accessories, part)
end

function Game:_addHat(seat: number, t)
	local head = t.model:FindFirstChild("Head")
	if not head or not head:IsA("BasePart") then
		return
	end
	local seatColor = (self.ctx.seats[seat] and self.ctx.seats[seat].color) or Color3.new(1, 1, 1)
	local cos = self:_cosmetic(seat, "token")
	local id = cos and cos.id or "pawn"
	local accent = (cos and cos.color) or Color3.new(1, 1, 1)
	local topY = head.Size.Y / 2
	local vertical = CFrame.Angles(0, 0, math.rad(90)) -- cylinders are along X
	local markerY = topY + 3

	if id == "tophat" then
		local brim = Instance.new("Part")
		brim.Shape = Enum.PartType.Cylinder
		brim.Size = Vector3.new(0.25, 2.8, 2.8)
		brim.Color = accent
		self:_weldAccessory(t, head, brim, head.CFrame * CFrame.new(0, topY + 0.1, 0) * vertical)
		local crown = Instance.new("Part")
		crown.Shape = Enum.PartType.Cylinder
		crown.Size = Vector3.new(2, 1.8, 1.8)
		crown.Color = accent
		self:_weldAccessory(t, head, crown, head.CFrame * CFrame.new(0, topY + 1.2, 0) * vertical)
		local band = Instance.new("Part")
		band.Shape = Enum.PartType.Cylinder
		band.Size = Vector3.new(0.4, 1.85, 1.85)
		band.Color = seatColor
		self:_weldAccessory(t, head, band, head.CFrame * CFrame.new(0, topY + 0.45, 0) * vertical)
		markerY = topY + 4.5
	elseif id == "crown" then
		local ring = Instance.new("Part")
		ring.Shape = Enum.PartType.Cylinder
		ring.Size = Vector3.new(0.6, 2, 2)
		ring.Color = accent
		ring.Reflectance = 0.3
		ring.Material = Enum.Material.Foil
		self:_weldAccessory(t, head, ring, head.CFrame * CFrame.new(0, topY + 0.3, 0) * vertical)
		for k = 1, 5 do
			local a = (k / 5) * math.pi * 2
			local spike = Instance.new("Part")
			spike.Size = Vector3.new(0.35, 0.8, 0.35)
			spike.Color = accent
			spike.Material = Enum.Material.Foil
			self:_weldAccessory(t, head, spike, head.CFrame * CFrame.new(math.cos(a) * 0.85, topY + 0.9, math.sin(a) * 0.85))
		end
		local gem = Instance.new("Part")
		gem.Shape = Enum.PartType.Ball
		gem.Size = Vector3.new(0.45, 0.45, 0.45)
		gem.Color = seatColor
		gem.Material = Enum.Material.Neon
		self:_weldAccessory(t, head, gem, head.CFrame * CFrame.new(0, topY + 0.3, -1))
		markerY = topY + 3.5
	else
		local halo = Instance.new("Part")
		halo.Shape = Enum.PartType.Cylinder
		halo.Size = Vector3.new(0.2, 2.4, 2.4)
		halo.Color = accent
		halo.Material = Enum.Material.Neon
		halo.Transparency = 0.2
		self:_weldAccessory(t, head, halo, head.CFrame * CFrame.new(0, topY + 1, 0) * vertical)
	end

	-- floating seat-colour diamond so everyone can tell tokens apart
	local marker = Instance.new("Part")
	marker.Size = Vector3.new(1.3, 1.3, 1.3)
	marker.Color = seatColor
	marker.Material = Enum.Material.Neon
	self:_weldAccessory(t, head, marker, head.CFrame * CFrame.new(0, markerY, 0) * CFrame.Angles(math.rad(45), 0, math.rad(45)))
end

function Game:_setupToken(seat: number, model: Model, isNpc: boolean)
	local old = self.tokens[seat]
	if old and old.accessories then
		for _, a in ipairs(old.accessories) do
			if a.Parent then
				a:Destroy()
			end
		end
	end
	local hrp = model:FindFirstChild("HumanoidRootPart")
	if hrp and hrp:IsA("BasePart") then
		hrp.Anchored = true
	end
	local hum = model:FindFirstChildOfClass("Humanoid")
	local offset = 3
	if hum and hrp and hrp:IsA("BasePart") and hum.RigType == Enum.HumanoidRigType.R15 then
		offset = hum.HipHeight + hrp.Size.Y / 2
	end
	local t = { model = model, npc = isNpc, offset = offset, accessories = {} }
	self.tokens[seat] = t
	self:_addHat(seat, t)
end

function Game:_simpleRig(color: Color3): Model
	local m = Instance.new("Model")
	local root = Instance.new("Part")
	root.Name = "HumanoidRootPart"
	root.Size = Vector3.new(2, 2, 1)
	root.Transparency = 1
	root.Anchored = true
	deco(root)
	root.Parent = m
	m.PrimaryPart = root
	local function limb(name: string, size: Vector3, offset: Vector3, col: Color3, shape: Enum.PartType?)
		local p = Instance.new("Part")
		p.Name = name
		p.Size = size
		p.Color = col
		if shape then
			p.Shape = shape
		end
		p.Anchored = false
		p.Massless = true
		deco(p)
		p.CFrame = root.CFrame * CFrame.new(offset)
		p.Parent = m
		local w = Instance.new("WeldConstraint")
		w.Part0 = root
		w.Part1 = p
		w.Parent = p
	end
	limb("Torso", Vector3.new(2, 2, 1), Vector3.zero, color)
	limb("Legs", Vector3.new(2, 2, 1), Vector3.new(0, -2, 0), color:Lerp(Color3.new(0, 0, 0), 0.4))
	limb("Head", Vector3.new(1.4, 1.4, 1.4), Vector3.new(0, 1.7, 0), Color3.fromRGB(255, 214, 170), Enum.PartType.Ball)
	return m
end

function Game:_spawnNpc(seat: number)
	local s = self.ctx.seats[seat]
	if not s then
		return
	end
	local color = s.color or Color3.new(1, 1, 1)
	local model
	local ok, res = pcall(function()
		local desc = Instance.new("HumanoidDescription")
		desc.HeadColor = Color3.fromRGB(255, 214, 170)
		desc.TorsoColor = color
		desc.LeftArmColor = color
		desc.RightArmColor = color
		local dark = color:Lerp(Color3.new(0, 0, 0), 0.45)
		desc.LeftLegColor = dark
		desc.RightLegColor = dark
		return Players:CreateHumanoidModelFromDescription(desc, Enum.HumanoidRigType.R15)
	end)
	if ok and typeof(res) == "Instance" and res:IsA("Model") then
		model = res
	else
		model = self:_simpleRig(color)
		local bb = Instance.new("BillboardGui")
		bb.Size = UDim2.fromOffset(160, 36)
		bb.StudsOffset = Vector3.new(0, 4.2, 0)
		bb.AlwaysOnTop = false
		bb.Parent = model.PrimaryPart
		guiLabel(bb, s.name, UDim2.fromScale(0, 0), UDim2.fromScale(1, 1), Color3.new(1, 1, 1))
	end
	if self.destroyed then
		model:Destroy()
		return
	end
	model.Name = "Token_" .. seat
	local hum = model:FindFirstChildOfClass("Humanoid")
	if hum then
		hum.DisplayName = s.name
		hum.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	end
	local hrp = model:FindFirstChild("HumanoidRootPart")
	if hrp and hrp:IsA("BasePart") then
		hrp.Anchored = true
		model.PrimaryPart = hrp
	end
	model.Parent = self.ctx.folder
	self:_setupToken(seat, model, true)
	model:PivotTo(self:_standCF(seat))
end

-- Returns the token model for a seat (re-adopting a respawned character).
function Game:_tokenModel(seat: number): Model?
	local t = self.tokens[seat]
	local s = self.ctx.seats[seat]
	if s and not s.isBot and s.player then
		if self.released or self.destroyed then
			return nil -- humans have been released; never re-anchor them
		end
		local char = s.player.Character
		if char and char.Parent and char:FindFirstChild("HumanoidRootPart") then
			if not t or t.model ~= char then
				self:_setupToken(seat, char, false)
				self.ctx.teleport(seat, self:_standCF(seat))
			end
			return char
		end
		return nil
	end
	if t and t.npc and t.model.Parent then
		return t.model
	end
	return nil
end

function Game:_tokenWorldPos(seat: number): Vector3
	local m = self:_tokenModel(seat)
	if m then
		return m:GetPivot().Position + self.ctx.origin.UpVector * 4.5
	end
	return self:_standCF(seat).Position + Vector3.new(0, 4.5, 0)
end

function Game:_animateToken(seat: number, toCF: CFrame, duration: number, arc: number)
	local model = self:_tokenModel(seat)
	if not model then
		task.wait(duration)
		return
	end
	local fromCF = model:GetPivot()
	local up = self.ctx.origin.UpVector
	local t0 = os.clock()
	while not self.destroyed do
		local a = math.min(1, (os.clock() - t0) / duration)
		if model.Parent then
			model:PivotTo(fromCF:Lerp(toCF, a) + up * (math.sin(a * math.pi) * arc))
		end
		if a >= 1 then
			break
		end
		task.wait()
	end
	if self.destroyed or not model.Parent then
		return
	end
	if not (self.tokens[seat] and self.tokens[seat].npc) then
		self.ctx.teleport(seat, toCF)
	else
		model:PivotTo(toCF)
	end
end

function Game:_placeToken(seat: number, duration: number?, arc: number?)
	self:_animateToken(seat, self:_standCF(seat), duration or 0.4, arc or 4)
end

function Game:_setupAllTokens()
	if self.destroyed then
		return
	end
	local pending = 0
	for i, s in ipairs(self.ctx.seats) do
		if self.destroyed then
			return
		end
		if self:_isHuman(i) then
			local char = s.player.Character
			if char and char:FindFirstChild("HumanoidRootPart") and not self.destroyed then
				self:_setupToken(i, char, false)
				if not self.destroyed then
					self.ctx.teleport(i, self:_standCF(i))
				end
			end
		else
			pending += 1
			task.spawn(function()
				if self.destroyed then
					pending -= 1
					return
				end
				local ok, err = pcall(function()
					self:_spawnNpc(i)
				end)
				if not ok then
					warn("[Realty] npc spawn failed", err)
				end
				pending -= 1
			end)
		end
	end
	local t0 = os.clock()
	while pending > 0 and not self.destroyed and os.clock() - t0 < 8 do
		task.wait(0.1)
	end
end

-- feedback -------------------------------------------------------------------------

function Game:_float(worldPos: Vector3, text: string, color: Color3?, size: number?)
	if self.destroyed or not self.ctx.folder.Parent then
		return
	end
	local sz = size or 12
	local p = Instance.new("Part")
	p.Anchored = true
	p.Transparency = 1
	p.Size = Vector3.new(0.2, 0.2, 0.2)
	deco(p)
	p.CFrame = CFrame.new(worldPos)
	p.Parent = self.ctx.folder
	local bb = Instance.new("BillboardGui")
	bb.Size = UDim2.fromScale(sz, sz * 0.3)
	bb.AlwaysOnTop = true
	bb.LightInfluence = 0
	bb.Parent = p
	local l = guiLabel(bb, text, UDim2.fromScale(0, 0), UDim2.fromScale(1, 1), color or Color3.new(1, 1, 1))
	l.TextStrokeTransparency = 0
	l.TextStrokeColor3 = INK
	TweenService:Create(p, TweenInfo.new(1.6, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { CFrame = CFrame.new(worldPos + Vector3.new(0, 8, 0)) }):Play()
	TweenService:Create(l, TweenInfo.new(0.5, Enum.EasingStyle.Linear, Enum.EasingDirection.Out, 0, false, 1.1), { TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
	Debris:AddItem(p, 1.8)
end

function Game:_floatAtToken(seat: number, text: string, color: Color3?, size: number?)
	self:_float(self:_tokenWorldPos(seat), text, color, size)
end

function Game:_snapshot()
	local players = {}
	for i, p in ipairs(self.players) do
		players[i] = {
			seat = i,
			cash = p.cash,
			pos = p.pos,
			bankrupt = p.bankrupt,
			inLockup = p.inLockup,
			escape = p.escape,
			worth = self:_netWorth(i),
		}
	end
	local props = {}
	for _, pos in ipairs(Board.OwnableList) do
		table.insert(props, {
			pos = pos,
			owner = self.owner[pos] or 0,
			houses = self.houses[pos] or 0,
			mortgaged = self.mortgaged[pos] == true,
		})
	end
	return {
		players = players,
		props = props,
		current = self.current,
		timeLeft = math.max(0, MATCH_CAP - (os.clock() - self.startClock)),
	}
end

function Game:_sendState()
	if self.destroyed then
		return
	end
	self.ctx.broadcast("State", self:_snapshot())
end

function Game:_money(seat: number, delta: number, reason: string?)
	local p = self.players[seat]
	self.ctx.broadcast("Money", { seat = seat, delta = delta, cash = p.cash, reason = reason or "" })
	if delta ~= 0 then
		local txt = (delta > 0 and "+$" or "-$") .. tostring(math.abs(delta))
		self:_floatAtToken(seat, txt, delta > 0 and GREEN or RED, 10)
	end
end

function Game:_gain(seat: number, amount: number, reason: string?)
	local p = self.players[seat]
	if p.bankrupt or amount <= 0 then
		return
	end
	p.cash += amount
	self:_money(seat, amount, reason)
	self:_sendState()
end

-- economy ----------------------------------------------------------------------------

function Game:_netWorth(seat: number): number
	local p = self.players[seat]
	if p.bankrupt then
		return 0
	end
	local w = p.cash
	for _, pos in ipairs(Board.OwnableList) do
		if self.owner[pos] == seat then
			local t = Board.Tiles[pos]
			if self.mortgaged[pos] then
				w += Board.MortgageValue(pos)
			else
				w += t.price
			end
			w += (self.houses[pos] or 0) * Board.HouseCost(pos)
		end
	end
	return w
end

function Game:_liquidValue(seat: number): number
	local v = 0
	for _, pos in ipairs(Board.OwnableList) do
		if self.owner[pos] == seat then
			v += (self.houses[pos] or 0) * math.floor(Board.HouseCost(pos) / 2)
			if not self.mortgaged[pos] then
				v += Board.MortgageValue(pos)
			end
		end
	end
	return v
end

-- Build / sell / mortgage / unmortgage. Returns true when it happened.
function Game:_manage(seat: number, action: string, pos: number): boolean
	local t = Board.Tiles[pos]
	if not t or not Board.Ownable[pos] or self.owner[pos] ~= seat then
		return false
	end
	local p = self.players[seat]
	if p.bankrupt then
		return false
	end
	if action == "build" then
		if t.kind ~= "street" or self.mortgaged[pos] then
			return false
		end
		if not Board.OwnsGroup(self, seat, t.group) then
			return false
		end
		local h = self.houses[pos] or 0
		if h >= MAX_HOUSES then
			return false
		end
		for _, q in ipairs(Board.GroupTiles[t.group]) do
			if self.mortgaged[q] or (self.houses[q] or 0) < h then
				return false
			end
		end
		local cost = Board.HouseCost(pos)
		if p.cash < cost then
			return false
		end
		p.cash -= cost
		self.houses[pos] = h + 1
		self:_money(seat, -cost, "Built on " .. t.name)
		self:_setBuildings(pos, true)
		self.ctx.broadcast("Build", { seat = seat, pos = pos, houses = h + 1 })
		if h + 1 == MAX_HOUSES then
			self:_float(self:_tileWorld(pos, 18), "🏙️ TOWER!", GOLD, 14)
			self:_log(self:_name(seat) .. " built a TOWER on " .. t.name .. "!")
		end
	elseif action == "sell" then
		if t.kind ~= "street" then
			return false
		end
		local h = self.houses[pos] or 0
		if h <= 0 then
			return false
		end
		for _, q in ipairs(Board.GroupTiles[t.group]) do
			if (self.houses[q] or 0) > h then
				return false
			end
		end
		local refund = math.floor(Board.HouseCost(pos) / 2)
		self.houses[pos] = h - 1
		p.cash += refund
		self:_money(seat, refund, "Sold a building")
		self:_setBuildings(pos, false)
		self.ctx.broadcast("Build", { seat = seat, pos = pos, houses = h - 1 })
	elseif action == "mortgage" then
		if self.mortgaged[pos] then
			return false
		end
		if t.kind == "street" and Board.GroupHasBuildings(self, t.group) then
			return false
		end
		self.mortgaged[pos] = true
		local v = Board.MortgageValue(pos)
		p.cash += v
		self:_money(seat, v, "Mortgaged " .. t.name)
	elseif action == "unmortgage" then
		if not self.mortgaged[pos] then
			return false
		end
		local cost = Board.UnmortgageCost(pos)
		if p.cash < cost then
			return false
		end
		p.cash -= cost
		self.mortgaged[pos] = nil
		self:_money(seat, -cost, "Unmortgaged " .. t.name)
	else
		return false
	end
	self:_refreshTile(pos)
	self:_sendState()
	return true
end

function Game:_canManage(seat: number): boolean
	if self.finished or self.auction then
		return false
	end
	local a = self.await
	if a and a.kind == "raise" and a.seat == seat then
		return true
	end
	return self.current == seat
end

function Game:_autoRaise(seat: number, amount: number)
	local p = self.players[seat]
	local guard = 0
	while p.cash < amount and guard < 80 do
		guard += 1
		local did = false
		local bestPos, bestH = nil, 0
		for _, pos in ipairs(Board.OwnableList) do
			local h = self.houses[pos] or 0
			if self.owner[pos] == seat and h > bestH then
				bestPos, bestH = pos, h
			end
		end
		if bestPos then
			did = self:_manage(seat, "sell", bestPos)
		end
		if not did then
			local cand, candScore = nil, math.huge
			for _, pos in ipairs(Board.OwnableList) do
				if self.owner[pos] == seat and not self.mortgaged[pos] then
					local t = Board.Tiles[pos]
					if not (t.kind == "street" and Board.GroupHasBuildings(self, t.group)) then
						local score = t.price
						if t.kind == "street" and Board.OwnsGroup(self, seat, t.group) then
							score += 1000
						end
						if score < candScore then
							cand, candScore = pos, score
						end
					end
				end
			end
			if cand then
				did = self:_manage(seat, "mortgage", cand)
			end
		end
		if not did then
			break
		end
	end
end

-- Charge `amount` from seat (to creditor seat, or the bank when nil).
-- Gives humans time to raise money. Returns false if they went bankrupt.
function Game:_charge(seat: number, amount: number, creditor: number?, reason: string?): boolean
	local p = self.players[seat]
	amount = math.floor(amount)
	if p.bankrupt then
		return false
	end
	if amount <= 0 then
		return true
	end
	if p.cash < amount then
		if p.cash + self:_liquidValue(seat) < amount then
			self:_bankrupt(seat, creditor)
			return false
		end
		local deadline = os.clock() + RAISE_TIME
		local gaveUp = false
		while p.cash < amount and not self.destroyed do
			local remaining = deadline - os.clock()
			if remaining <= 0.5 then
				break
			end
			local ans = self:_await(seat, "raise", remaining, { amount = amount, reason = reason or "" }, function()
				return "auto"
			end)
			if ans == "bankrupt" then
				gaveUp = true
				break
			end
			if ans ~= "pay" then
				break
			end
		end
		if self.destroyed then
			return false
		end
		if not gaveUp and p.cash < amount then
			self:_autoRaise(seat, amount)
		end
		if gaveUp or p.cash < amount then
			self:_bankrupt(seat, creditor)
			return false
		end
	end
	p.cash -= amount
	self:_money(seat, -amount, reason)
	if creditor and self.players[creditor] and not self.players[creditor].bankrupt then
		self.players[creditor].cash += amount
		self:_money(creditor, amount, reason)
	end
	self:_sendState()
	return true
end

function Game:_bankrupt(seat: number, creditor: number?)
	local p = self.players[seat]
	if p.bankrupt then
		return
	end
	-- Release an outstanding bid before distributing bankruptcy assets.
	if self.auction and self.auction.highSeat == seat then
		p.cash += self.auction.high
		self.auction.high = 0
		self.auction.highSeat = 0
		self.ctx.broadcast("Auction", self:_auctionPayload())
	end
	for _, pos in ipairs(Board.OwnableList) do
		local h = self.houses[pos] or 0
		if self.owner[pos] == seat and h > 0 then
			p.cash += h * math.floor(Board.HouseCost(pos) / 2)
			self.houses[pos] = nil
			self:_setBuildings(pos, false)
		end
	end
	p.bankrupt = true
	p.inLockup = false
	table.insert(self.elim, seat)
	local cred = creditor and self.players[creditor]
	if cred and not cred.bankrupt then
		if p.cash > 0 then
			cred.cash += p.cash
			self:_money(creditor :: number, p.cash, "Bankruptcy loot")
		end
		for _, pos in ipairs(Board.OwnableList) do
			if self.owner[pos] == seat then
				self.owner[pos] = creditor
				self:_refreshTile(pos)
			end
		end
		cred.escape += p.escape
	else
		for _, pos in ipairs(Board.OwnableList) do
			if self.owner[pos] == seat then
				self.owner[pos] = nil
				self.mortgaged[pos] = nil
				self:_refreshTile(pos)
			end
		end
	end
	p.cash = 0
	p.escape = 0
	if self.trade and (self.trade.from == seat or self.trade.to == seat) then
		self.trade.cancelled = true
	end
	self.ctx.broadcast("Bankrupt", { seat = seat, creditor = creditor or 0 })
	self:_log("💸 " .. self:_name(seat) .. " went BANKRUPT" .. (creditor and (" to " .. self:_name(creditor)) or "") .. "!")
	self:_floatAtToken(seat, "BANKRUPT!", RED, 16)
	self:_sendState()
	self:_placeToken(seat, 1.0, 25) -- fly to the Bankrupt Bench
end

-- decisions ---------------------------------------------------------------------------

-- Wait for `seat` to answer a prompt of `kind`. Bots (and AFK humans) use botFn.
function Game:_await(seat: number, kind: string, timeout: number, info: { [string]: any }?, botFn: () -> any): any
	local p = self.players[seat]
	self.awaitId += 1
	local a = { seat = seat, kind = kind, answer = nil, id = self.awaitId }
	self.await = a
	local human = self:_isHuman(seat)
	local t = timeout
	if human and p.afk >= 2 then
		t = math.min(t, AFK_TIME)
	end
	local payload = { seat = seat, kind = kind, time = human and t or 0 }
	if info then
		for k, v in pairs(info) do
			payload[k] = v
		end
	end
	self.ctx.broadcast("Prompt", payload)
	local result = nil
	if not human then
		task.wait(self.rng:NextNumber(0.6, 1.4))
		if not self.destroyed then
			result = botFn()
		end
	else
		local deadline = os.clock() + t
		while not self.destroyed do
			if a.answer ~= nil then
				result = a.answer
				break
			end
			if not self:_isHuman(seat) then
				task.wait(0.5)
				result = botFn()
				break
			end
			if os.clock() >= deadline then
				p.afk += 1
				result = botFn()
				break
			end
			task.wait(0.1)
		end
	end
	if self.await == a then
		self.await = nil
	end
	self.ctx.broadcast("PromptEnd", { seat = seat, kind = kind })
	return result
end

-- dice ----------------------------------------------------------------------------------

function Game:_rollDice(seat: number): (number, number)
	local d1 = self.rng:NextInteger(1, 6)
	local d2 = self.rng:NextInteger(1, 6)
	self.ctx.broadcast("Dice", { seat = seat, d1 = d1, d2 = d2 })
	self:_animateDice(seat, d1, d2)
	return d1, d2
end

function Game:_animateDice(seat: number, d1: number, d2: number)
	local O = self.ctx.origin
	local cos = self:_cosmetic(seat, "dice")
	local col = (cos and cos.color) or Color3.new(1, 1, 1)
	local pipCol = luminance(col) > 0.5 and INK or Color3.new(1, 1, 1)
	for _, d in ipairs(self.dice) do
		d.part.Color = col
		for _, pip in ipairs(d.pips) do
			pip.BackgroundColor3 = pipCol
		end
	end
	self:_sound(self.dice[1].part, "rbxasset://sounds/clickfast.wav", 0.8)
	local spot = self:_standLocal(seat)
	local from = Vector3.new(spot.X * 0.45, 24, spot.Z * 0.45)
	local vals = { d1, d2 }
	local steps = 6
	for s = 1, steps do
		local a = s / (steps + 1)
		for i, d in ipairs(self.dice) do
			local base = from:Lerp(DICE_REST[i], a)
			local hop = math.abs(math.sin(a * math.pi * 2.5)) * 7 * (1 - a)
			local pos = base + Vector3.new((i - 1.5) * 3 * (1 - a), hop, 0)
			local rot = CFrame.Angles(self.rng:NextNumber(0, 6.28), self.rng:NextNumber(0, 6.28), self.rng:NextNumber(0, 6.28))
			TweenService:Create(d.part, TweenInfo.new(0.12, Enum.EasingStyle.Linear), { CFrame = O * CFrame.new(pos) * rot }):Play()
		end
		task.wait(0.12)
		if self.destroyed then
			return
		end
	end
	for i, d in ipairs(self.dice) do
		local final = O * CFrame.new(DICE_REST[i]) * CFrame.Angles(0, self.rng:NextNumber(-0.5, 0.5), 0) * DIE_ROT[vals[i]]
		TweenService:Create(d.part, TweenInfo.new(0.4, Enum.EasingStyle.Bounce, Enum.EasingDirection.Out), { CFrame = final }):Play()
	end
	task.wait(0.5)
	if self.destroyed then
		return
	end
	self:_float(O:PointToWorldSpace(Vector3.new(0, 9, 16)), ("%d + %d = %d"):format(d1, d2, d1 + d2), d1 == d2 and GOLD or Color3.new(1, 1, 1), 14)
end

-- movement -------------------------------------------------------------------------------

function Game:_moveSteps(seat: number, steps: number)
	local p = self.players[seat]
	local dur = steps > 12 and FAST_HOP_TIME or HOP_TIME
	for _ = 1, steps do
		if self.destroyed or p.bankrupt then
			return
		end
		p.pos = Board.Step(p.pos, 1)
		self.ctx.broadcast("Hop", { seat = seat, pos = p.pos })
		self:_animateToken(seat, self:_standCF(seat), dur, 3)
		if p.pos == Board.PaydayPos then
			self:_floatAtToken(seat, "PAYDAY! 💰", GOLD, 14)
			self:_gain(seat, Board.PaydayBonus, "Payday")
		end
	end
	self:_sendState()
end

function Game:_moveBack(seat: number, steps: number)
	local p = self.players[seat]
	for _ = 1, steps do
		if self.destroyed then
			return
		end
		p.pos = Board.Step(p.pos, -1)
		self.ctx.broadcast("Hop", { seat = seat, pos = p.pos })
		self:_animateToken(seat, self:_standCF(seat), HOP_TIME, 3)
	end
	self:_sendState()
end

function Game:_sendToLockup(seat: number)
	local p = self.players[seat]
	p.pos = Board.LockupPos
	p.inLockup = true
	p.lockupTurns = 0
	self.ctx.broadcast("Lockup", { seat = seat })
	self.ctx.broadcast("Hop", { seat = seat, pos = p.pos })
	self:_log("🚔 " .. self:_name(seat) .. " got thrown in the Lockup!")
	self:_floatAtToken(seat, "BUSTED! 🚨", RED, 14)
	self:_placeToken(seat, 1.0, 22)
	self:_sendState()
end

function Game:_release(seat: number)
	local p = self.players[seat]
	p.inLockup = false
	p.lockupTurns = 0
	self:_placeToken(seat, 0.4, 5)
	self:_sendState()
end

-- landing ------------------------------------------------------------------------------------

-- alreadyPaid: auction winners have their bid escrowed at bid time, so the
-- cash is not taken again here (the Money log line still announces it).
function Game:_buy(seat: number, pos: number, price: number, alreadyPaid: boolean?)
	local p = self.players[seat]
	local t = Board.Tiles[pos]
	if not alreadyPaid then
		p.cash -= price
	end
	self.owner[pos] = seat
	self:_money(seat, -price, "Bought " .. t.name)
	self:_refreshTile(pos)
	local e = self.tiles[pos]
	if e then
		self:_sparkle(e.base, self.ctx.seats[seat].color)
		self:_sound(e.base, "rbxasset://sounds/electronicpingshort.wav", 0.6)
	end
	self:_float(self:_tileWorld(pos, 8), "SOLD! 🏷️", GOLD, 12)
	self:_log(self:_name(seat) .. " bought " .. t.name .. " for $" .. price)
	if t.kind == "street" and Board.OwnsGroup(self, seat, t.group) then
		self:_float(self:_tileWorld(pos, 14), "FULL SET! x2 RENT", GOLD, 16)
		self:_log("⭐ " .. self:_name(seat) .. " owns all of " .. Board.Groups[t.group].name .. "!")
	end
	self:_sendState()
end

function Game:_offerBuy(seat: number, pos: number)
	local p = self.players[seat]
	local t = Board.Tiles[pos]
	local choice = "auction"
	if p.cash >= t.price then
		choice = self:_await(seat, "buy", BUY_TIME, { pos = pos, price = t.price }, function()
			return self:_botWantsBuy(seat, pos) and "buy" or "auction"
		end)
	end
	if self.destroyed then
		return
	end
	if choice == "buy" and p.cash >= t.price and self.owner[pos] == nil then
		self:_buy(seat, pos, t.price)
	elseif self.owner[pos] == nil then
		self:_runAuction(pos)
	end
end

function Game:_resolveLanding(seat: number, diceTotal: number, depth: number, opts: { [string]: boolean }?)
	local p = self.players[seat]
	local pos = p.pos
	local t = Board.Tiles[pos]
	self.ctx.broadcast("Land", { seat = seat, pos = pos })
	if Board.Ownable[pos] then
		local owner = self.owner[pos]
		if owner == nil then
			self:_offerBuy(seat, pos)
		elseif owner ~= seat and not self.mortgaged[pos] and not self.players[owner].bankrupt then
			local rent
			if opts and opts.utility10 and t.kind == "utility" then
				rent = 10 * diceTotal
			else
				rent = Board.Rent(self, pos, diceTotal)
				if opts and opts.stationDouble and t.kind == "station" then
					rent *= 2
				end
			end
			if rent > 0 then
				self.ctx.broadcast("Rent", { from = seat, to = owner, amount = rent, pos = pos })
				self:_float(self:_tileWorld(pos, 10), "RENT $" .. rent, RED, 14)
				self:_charge(seat, rent, owner, "Rent: " .. t.name)
			end
		elseif owner == seat then
			self:_floatAtToken(seat, "Home sweet home 🏠", Color3.new(1, 1, 1), 10)
		end
	elseif t.kind == "tax" then
		self:_charge(seat, t.amount, nil, t.name)
	elseif t.kind == "lucky" or t.kind == "townhall" then
		self:_drawCard(seat, t.kind, diceTotal, depth)
	elseif t.kind == "gotolockup" then
		self:_sendToLockup(seat)
	elseif t.kind == "chill" then
		self:_floatAtToken(seat, "Chillin' 😎", Color3.fromRGB(120, 220, 255), 12)
	end
end

function Game:_animateCardPile(kind: string)
	local deck = self.decks[kind]
	if not deck or self.destroyed or not deck.Parent then
		return
	end
	local card = newPart(self.boardModel, "FlyingCard", Vector3.new(10, 0.3, 14), deck.CFrame * CFrame.new(0, 1.3, 0), deck.Color, Enum.Material.SmoothPlastic)
	deco(card)
	local up = self.ctx.origin.UpVector
	TweenService:Create(card, TweenInfo.new(0.9, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
		CFrame = (deck.CFrame + up * 16) * CFrame.Angles(math.rad(-70), 0, math.pi),
	}):Play()
	TweenService:Create(card, TweenInfo.new(0.6, Enum.EasingStyle.Linear, Enum.EasingDirection.Out, 0, false, 1.8), { Transparency = 1 }):Play()
	self:_sparkle(card)
	Debris:AddItem(card, 2.6)
end

function Game:_drawCard(seat: number, kind: string, diceTotal: number, depth: number)
	local deck = (kind == "lucky") and self.luckyDeck or self.townDeck
	local list = (kind == "lucky") and Board.LuckyCards or Board.TownCards
	local idx = table.remove(deck, 1)
	table.insert(deck, idx)
	local card = list[idx]
	self.ctx.broadcast("Card", { seat = seat, deck = kind, text = card.text })
	self:_animateCardPile(kind)
	task.wait(3)
	if self.destroyed then
		return
	end
	local p = self.players[seat]
	local k = card.kind
	if k == "money" then
		if card.amount >= 0 then
			self:_gain(seat, card.amount, "Card")
		else
			self:_charge(seat, -card.amount, nil, "Card")
		end
	elseif k == "goto" then
		local steps = (card.to - p.pos) % Board.TileCount
		if steps > 0 then
			self:_moveSteps(seat, steps)
		end
		if depth < 2 and not self.destroyed then
			self:_resolveLanding(seat, diceTotal, depth + 1, nil)
		end
	elseif k == "back" then
		self:_moveBack(seat, card.n)
		if depth < 2 and not self.destroyed then
			self:_resolveLanding(seat, diceTotal, depth + 1, nil)
		end
	elseif k == "lockup" then
		self:_sendToLockup(seat)
	elseif k == "escape" then
		p.escape += 1
		self:_floatAtToken(seat, "ESCAPE PASS! 🎟️", GOLD, 12)
		self:_sendState()
	elseif k == "station" or k == "utility" then
		local targets = (k == "station") and Board.Stations or Board.Utilities
		local bestSteps = math.huge
		for _, pos in ipairs(targets) do
			local s = (pos - p.pos) % Board.TileCount
			if s == 0 then
				s = Board.TileCount
			end
			if s < bestSteps then
				bestSteps = s
			end
		end
		self:_moveSteps(seat, bestSteps)
		if depth < 2 and not self.destroyed then
			local opts = (k == "station") and { stationDouble = true } or { utility10 = true }
			self:_resolveLanding(seat, diceTotal, depth + 1, opts)
		end
	elseif k == "repairs" then
		local total = 0
		for _, pos in ipairs(Board.OwnableList) do
			if self.owner[pos] == seat then
				local h = self.houses[pos] or 0
				if h >= MAX_HOUSES then
					total += card.tower
				else
					total += h * card.house
				end
			end
		end
		if total > 0 then
			self:_charge(seat, total, nil, "Repairs")
		else
			self:_floatAtToken(seat, "Nothing to fix! 😅", Color3.new(1, 1, 1), 10)
		end
	elseif k == "payEach" then
		for i, o in ipairs(self.players) do
			if i ~= seat and not o.bankrupt then
				if not self:_charge(seat, card.amount, i, "Card") then
					break
				end
			end
		end
	elseif k == "collectEach" then
		for i, o in ipairs(self.players) do
			if i ~= seat and not o.bankrupt and not p.bankrupt then
				self:_charge(i, card.amount, seat, "Block party")
			end
		end
	end
end

-- auctions ----------------------------------------------------------------------------------

function Game:_auctionPayload()
	local a = self.auction
	if not a then
		return nil
	end
	return {
		pos = a.pos,
		high = a.high,
		highSeat = a.highSeat,
		endsIn = math.max(0, a.endsAt - os.clock()),
	}
end

function Game:_bid(seat: number, inc: any)
	local a = self.auction
	if not a or self.destroyed then
		return
	end
	if inc ~= 10 and inc ~= 50 and inc ~= 100 then
		return
	end
	local p = self.players[seat]
	if not p or p.bankrupt or a.highSeat == seat then
		return
	end
	local bid = a.high + inc
	if p.cash < bid or os.clock() >= a.endsAt then
		return
	end
	-- Escrow the bid now (refund any previous high bidder) so the money is
	-- unavailable for building/trades for the rest of the auction. All cash
	-- checks (_manage, _tradeValid) read p.cash, so they honour this.
	if a.highSeat > 0 and self.players[a.highSeat] and a.high > 0 then
		self.players[a.highSeat].cash += a.high
	end
	p.cash -= bid
	a.high = bid
	a.highSeat = seat
	-- bids extend the clock by 3s, but never past 30s from the auction start
	a.endsAt = math.min(math.max(a.endsAt, os.clock() + 3), (a.startedAt or os.clock()) + 30)
	self:_sendState()
	self.ctx.broadcast("Auction", self:_auctionPayload())
	self:_float(self:_tileWorld(a.pos, 10), self:_name(seat) .. " $" .. bid, self.ctx.seats[seat].color, 12)
end

function Game:_runAuction(pos: number)
	local t = Board.Tiles[pos]
	local a = { pos = pos, high = 0, highSeat = 0, endsAt = os.clock() + AUCTION_TIME, startedAt = os.clock(), nextBot = {} }
	self.auction = a
	self:_log("🔨 Auction for " .. t.name .. "!")
	self.ctx.broadcast("Auction", self:_auctionPayload())
	while not self.destroyed do
		local now = os.clock()
		if now >= a.endsAt then
			break
		end
		for i, pl in ipairs(self.players) do
			if not pl.bankrupt and not self:_isHuman(i) and a.highSeat ~= i then
				if not a.nextBot[i] then
					a.nextBot[i] = now + self.rng:NextNumber(0.8, 2.2)
				end
				if now >= a.nextBot[i] then
					a.nextBot[i] = now + self.rng:NextNumber(0.7, 1.8)
					local value = self:_botValue(i, pos)
					local inc = (value - a.high > 150) and 50 or 10
					if a.high + inc <= value then
						self:_bid(i, inc)
					end
				end
			end
		end
		task.wait(0.1)
	end
	self.auction = nil
	local winner = a.highSeat
	local winnerPlayer = self.players[winner]
	local awarded = not self.destroyed and winner > 0 and winnerPlayer and not winnerPlayer.bankrupt and self.owner[pos] == nil
	if awarded then
		-- The winning bid was already deducted when it was placed.
		self:_buy(winner, pos, a.high, true)
		self.ctx.broadcast("AuctionEnd", { pos = pos, winner = winner, price = a.high })
		self:_log("🔨 " .. self:_name(winner) .. " won " .. t.name .. " for $" .. a.high)
	else
		if winner > 0 and winnerPlayer and not winnerPlayer.bankrupt then
			winnerPlayer.cash += a.high
			if not self.destroyed then
				self:_sendState()
			end
		end
		if self.destroyed then
			return
		end
		self.ctx.broadcast("AuctionEnd", { pos = pos, winner = 0, price = 0 })
		self:_log("🔨 No winning bid for " .. t.name .. ". It stays with the bank.")
	end
	task.wait(0.6)
end

-- bots ---------------------------------------------------------------------------------------

-- completes: buying pos would complete seat's set; blocks: one rival owns all the others.
function Game:_setSituation(seat: number, pos: number): (boolean, boolean)
	local t = Board.Tiles[pos]
	if t.kind ~= "street" then
		return false, false
	end
	local list = Board.GroupTiles[t.group]
	local mine = 0
	local rivals = {}
	for _, q in ipairs(list) do
		if q ~= pos then
			local o = self.owner[q]
			if o == seat then
				mine += 1
			elseif o then
				rivals[o] = (rivals[o] or 0) + 1
			end
		end
	end
	local blocks = false
	for _, n in pairs(rivals) do
		if n == #list - 1 then
			blocks = true
		end
	end
	return mine == #list - 1, blocks
end

function Game:_botWantsBuy(seat: number, pos: number): boolean
	local p = self.players[seat]
	local t = Board.Tiles[pos]
	if p.cash < t.price then
		return false
	end
	local completes, blocks = self:_setSituation(seat, pos)
	if completes or blocks then
		return true
	end
	local early = self.turnCount < 6 * #self.players
	local reserve = early and 40 or 180
	return p.cash - t.price >= reserve
end

function Game:_botValue(seat: number, pos: number): number
	local p = self.players[seat]
	local t = Board.Tiles[pos]
	local v = t.price
	local completes, blocks = self:_setSituation(seat, pos)
	if completes then
		v *= 1.8
	elseif blocks then
		v *= 1.4
	end
	if t.kind == "station" then
		v += Board.CountOwned(self, seat, Board.Stations) * 25
	end
	return math.floor(math.min(v, p.cash - 40))
end

function Game:_botLockupChoice(seat: number): string
	local p = self.players[seat]
	if p.escape > 0 then
		return "pass"
	end
	local early = self.turnCount < 8 * #self.players
	if early and p.cash >= 250 then
		return "pay"
	end
	return "roll"
end

function Game:_bestBuildLot(seat: number, buffer: number): number?
	local p = self.players[seat]
	local best, bestH, bestG = nil, math.huge, -1
	for g, list in ipairs(Board.GroupTiles) do
		if Board.OwnsGroup(self, seat, g) then
			local anyMort = false
			local minH = math.huge
			for _, q in ipairs(list) do
				if self.mortgaged[q] then
					anyMort = true
				end
				minH = math.min(minH, self.houses[q] or 0)
			end
			local cost = Board.Groups[g].houseCost
			if not anyMort and minH < MAX_HOUSES and p.cash - cost >= buffer then
				for _, q in ipairs(list) do
					if (self.houses[q] or 0) == minH then
						if minH < bestH or (minH == bestH and g > bestG) then
							best, bestH, bestG = q, minH, g
						end
						break
					end
				end
			end
		end
	end
	return best
end

function Game:_botManage(seat: number)
	local p = self.players[seat]
	-- unmortgage when flush
	for _, pos in ipairs(Board.OwnableList) do
		if self.owner[pos] == seat and self.mortgaged[pos] and p.cash - Board.UnmortgageCost(pos) > 500 then
			self:_manage(seat, "unmortgage", pos)
		end
	end
	-- build evenly with a cash buffer
	local buffer = (self.turnCount > 10 * #self.players) and 250 or 150
	for _ = 1, 8 do
		if self.destroyed then
			return
		end
		local pos = self:_bestBuildLot(seat, buffer)
		if not pos then
			break
		end
		self:_manage(seat, "build", pos)
		task.wait(0.35)
	end
	-- maybe propose a trade to complete a set
	if not self.trade and (self.botTradeTries[seat] or 0) < 3 and self.rng:NextNumber() < 0.3 then
		local offer = self:_botFindTrade(seat)
		if offer then
			self.botTradeTries[seat] = (self.botTradeTries[seat] or 0) + 1
			self:_startTrade(offer)
			-- let the trade play out before ending the turn
			local t0 = os.clock()
			while self.trade == offer and not self.destroyed and os.clock() - t0 < TRADE_TIME + 4 do
				task.wait(0.2)
			end
		end
	end
end

function Game:_botFindTrade(seat: number)
	local p = self.players[seat]
	for g, list in ipairs(Board.GroupTiles) do
		local mine, missing, missingOwner = 0, nil, nil
		local multipleOwners = false
		for _, q in ipairs(list) do
			local o = self.owner[q]
			if o == seat then
				mine += 1
			elseif o and not self.players[o].bankrupt then
				if missing then
					multipleOwners = true
				end
				missing, missingOwner = q, o
			end
		end
		if mine == #list - 1 and missing and not multipleOwners and not Board.GroupHasBuildings(self, g) then
			local give = {}
			local cash = math.floor(Board.Tiles[missing].price * 1.8 / 10) * 10
			-- sweetener: a lot of ours that completes THEIR set
			for _, q in ipairs(Board.OwnableList) do
				local tq = Board.Tiles[q]
				if self.owner[q] == seat and tq.kind == "street" and tq.group ~= g and not Board.GroupHasBuildings(self, tq.group) then
					local completes = true
					for _, r in ipairs(Board.GroupTiles[tq.group]) do
						if r ~= q and self.owner[r] ~= missingOwner then
							completes = false
						end
					end
					if completes then
						table.insert(give, q)
						cash = math.floor(Board.Tiles[missing].price * 0.5 / 10) * 10
						break
					end
				end
			end
			if p.cash - cash >= 150 then
				return { from = seat, to = missingOwner, giveCash = cash, getCash = 0, give = give, get = { missing } }
			end
		end
	end
	return nil
end

-- trades -------------------------------------------------------------------------------------

function Game:_setBonus(seat: number, ownerMap): number
	local bonus = 0
	for _, list in ipairs(Board.GroupTiles) do
		local all = true
		local total = 0
		for _, pos in ipairs(list) do
			total += Board.Tiles[pos].price
			if ownerMap[pos] ~= seat then
				all = false
			end
		end
		if all then
			bonus += total * 0.8
		end
	end
	local n = 0
	for _, pos in ipairs(Board.Stations) do
		if ownerMap[pos] == seat then
			n += 1
		end
	end
	bonus += math.max(0, n - 1) * 60
	return bonus
end

function Game:_portfolio(seat: number, ownerMap): number
	local v = 0
	for _, pos in ipairs(Board.OwnableList) do
		if ownerMap[pos] == seat then
			v += Board.Tiles[pos].price * (self.mortgaged[pos] and 0.5 or 1)
		end
	end
	return v + self:_setBonus(seat, ownerMap)
end

function Game:_tradeValid(t): boolean
	local pf, pt = self.players[t.from], self.players[t.to]
	if not pf or not pt or pf.bankrupt or pt.bankrupt or t.from == t.to then
		return false
	end
	if t.giveCash < 0 or t.getCash < 0 or t.giveCash > pf.cash or t.getCash > pt.cash then
		return false
	end
	local function check(list, who)
		for _, pos in ipairs(list) do
			if self.owner[pos] ~= who then
				return false
			end
			local tile = Board.Tiles[pos]
			if tile.kind == "street" and Board.GroupHasBuildings(self, tile.group) then
				return false
			end
		end
		return true
	end
	return check(t.give, t.from) and check(t.get, t.to)
end

function Game:_botAcceptsTrade(t): boolean
	if not self:_tradeValid(t) then
		return false
	end
	local after = table.clone(self.owner)
	for _, pos in ipairs(t.give) do
		after[pos] = t.to
	end
	for _, pos in ipairs(t.get) do
		after[pos] = t.from
	end
	local mine = self:_portfolio(t.to, after) - self:_portfolio(t.to, self.owner)
	local theirs = self:_setBonus(t.from, after) - self:_setBonus(t.from, self.owner)
	local delta = mine + t.giveCash - t.getCash - theirs * 0.9
	if self.players[t.to].cash - t.getCash < 50 then
		return false
	end
	return delta >= 20
end

function Game:_startTrade(t): boolean
	if self.trade or self.auction or not self:_tradeValid(t) then
		return false
	end
	if #t.give == 0 and #t.get == 0 and t.giveCash == 0 and t.getCash == 0 then
		return false
	end
	self.tradeId += 1
	t.id = self.tradeId
	t.answer = nil
	self.trade = t
	self.ctx.broadcast("TradeOffer", {
		id = t.id,
		from = t.from,
		to = t.to,
		giveCash = t.giveCash,
		getCash = t.getCash,
		give = t.give,
		get = t.get,
		time = TRADE_TIME,
	})
	self:_log("🤝 " .. self:_name(t.from) .. " offered a trade to " .. self:_name(t.to))
	task.spawn(function()
		self:_runTrade(t)
	end)
	return true
end

function Game:_executeTrade(t)
	local pf, pt = self.players[t.from], self.players[t.to]
	if t.giveCash > 0 then
		pf.cash -= t.giveCash
		pt.cash += t.giveCash
		self:_money(t.from, -t.giveCash, "Trade")
		self:_money(t.to, t.giveCash, "Trade")
	end
	if t.getCash > 0 then
		pt.cash -= t.getCash
		pf.cash += t.getCash
		self:_money(t.to, -t.getCash, "Trade")
		self:_money(t.from, t.getCash, "Trade")
	end
	for _, pos in ipairs(t.give) do
		self.owner[pos] = t.to
		self:_refreshTile(pos)
		if self.tiles[pos] then
			self:_sparkle(self.tiles[pos].base)
		end
	end
	for _, pos in ipairs(t.get) do
		self.owner[pos] = t.from
		self:_refreshTile(pos)
		if self.tiles[pos] then
			self:_sparkle(self.tiles[pos].base)
		end
	end
	self:_floatAtToken(t.from, "DEAL! 🤝", GOLD, 14)
	self:_floatAtToken(t.to, "DEAL! 🤝", GOLD, 14)
	self:_sendState()
end

function Game:_runTrade(t)
	local accepted = false
	if self:_isHuman(t.to) then
		local deadline = os.clock() + TRADE_TIME
		while not self.destroyed and t.answer == nil and not t.cancelled do
			if os.clock() >= deadline then
				break
			end
			if not self:_isHuman(t.to) then
				t.answer = self:_botAcceptsTrade(t)
				break
			end
			task.wait(0.1)
		end
		accepted = t.answer == true
	else
		task.wait(self.rng:NextNumber(1.0, 2.0))
		accepted = (not self.destroyed) and self:_botAcceptsTrade(t)
	end
	if self.destroyed or self.finished then
		if self.trade == t then
			self.trade = nil
		end
		return
	end
	if accepted and not t.cancelled and self:_tradeValid(t) then
		self:_executeTrade(t)
		self:_log("🤝 " .. self:_name(t.to) .. " accepted " .. self:_name(t.from) .. "'s trade!")
	else
		accepted = false
		self:_log("❌ " .. self:_name(t.to) .. " declined the trade.")
	end
	if self.trade == t then
		self.trade = nil
	end
	self.ctx.broadcast("TradeResult", { id = t.id, accepted = accepted, from = t.from, to = t.to })
end

-- turns --------------------------------------------------------------------------------------

function Game:_lockupTurn(seat: number): (string, number?, number?)
	local p = self.players[seat]
	local choice = self:_await(seat, "lockup", TURN_TIME, {
		fee = Board.LockupFee,
		canPass = p.escape > 0,
		turns = p.lockupTurns,
	}, function()
		return self:_botLockupChoice(seat)
	end)
	if self.destroyed then
		return "stay"
	end
	if choice == "pass" and p.escape > 0 then
		p.escape -= 1
		self:_log("🎟️ " .. self:_name(seat) .. " used an Escape Pass!")
		self:_release(seat)
		return "free"
	elseif choice == "pay" then
		if self:_charge(seat, Board.LockupFee, nil, "Lockup bail") then
			self:_log(self:_name(seat) .. " paid bail and walked out.")
			self:_release(seat)
			return "free"
		end
		return "stay"
	end
	local d1, d2 = self:_rollDice(seat)
	if self.destroyed then
		return "stay"
	end
	if d1 == d2 then
		self:_floatAtToken(seat, "DOUBLES! FREEDOM! 🎉", GOLD, 14)
		self:_release(seat)
		return "rolled", d1, d2
	end
	p.lockupTurns += 1
	if p.lockupTurns >= Board.MaxLockupTurns then
		if self:_charge(seat, Board.LockupFee, nil, "Lockup bail") then
			self:_log(self:_name(seat) .. " served their time and paid bail.")
			self:_release(seat)
			return "rolled", d1, d2
		end
		return "stay"
	end
	self:_floatAtToken(seat, "Still locked up... 🔒", Color3.new(1, 1, 1), 10)
	self:_sendState()
	return "stay"
end

function Game:_postPhase(seat: number)
	if self:_aliveCount() <= 1 then
		return
	end
	if not self:_isHuman(seat) then
		task.wait(self.rng:NextNumber(0.4, 0.9))
		if not self.destroyed then
			self:_botManage(seat)
		end
		return
	end
	self:_await(seat, "post", TURN_TIME, nil, function()
		return true
	end)
end

function Game:_runTurn(seat: number)
	local p = self.players[seat]
	self.current = seat
	self.ctx.broadcast("Turn", { seat = seat })
	self:_sendState()
	local doubles = 0
	local again = true
	while again and not self.destroyed and not p.bankrupt do
		again = false
		local d1, d2
		if p.inLockup then
			local res, l1, l2 = self:_lockupTurn(seat)
			if self.destroyed or p.bankrupt then
				return
			end
			if res == "stay" then
				break
			end
			if res == "rolled" then
				d1, d2 = l1, l2
			end
		end
		if d1 == nil then
			self:_await(seat, "roll", TURN_TIME, nil, function()
				return true
			end)
			if self.destroyed then
				return
			end
			d1, d2 = self:_rollDice(seat)
			if self.destroyed then
				return
			end
			if d1 == d2 then
				doubles += 1
				if doubles >= 3 then
					self:_log("🎲🎲🎲 Three doubles! " .. self:_name(seat) .. " is going too fast!")
					self:_sendToLockup(seat)
					break
				end
				again = true
				self:_floatAtToken(seat, "DOUBLES! Roll again 🎲", GOLD, 14)
			end
		end
		self:_moveSteps(seat, (d1 :: number) + (d2 :: number))
		if self.destroyed or p.bankrupt then
			return
		end
		self:_resolveLanding(seat, (d1 :: number) + (d2 :: number), 0, nil)
		if self.destroyed or p.bankrupt then
			return
		end
		if p.inLockup then
			again = false
		end
		if self:_aliveCount() <= 1 then
			return
		end
		self:_sendState()
	end
	if self.destroyed or p.bankrupt then
		return
	end
	self:_postPhase(seat)
end

function Game:_nextSeat(seat: number): number
	local n = #self.players
	for k = 1, n do
		local s = ((seat - 1 + k) % n) + 1
		if not self.players[s].bankrupt then
			return s
		end
	end
	return seat
end

function Game:_mainLoop()
	while not self.destroyed and not self.finished do
		if self:_aliveCount() <= 1 or os.clock() - self.startClock >= MATCH_CAP then
			self:_endGame()
			return
		end
		local seat = self.current
		if not self.players[seat].bankrupt then
			self.turnCount += 1
			self:_runTurn(seat)
		end
		if self.destroyed or self.finished then
			return
		end
		self.current = self:_nextSeat(seat)
		task.wait(0.4)
	end
end

function Game:_ranking(): { number }
	local alive = {}
	for i, p in ipairs(self.players) do
		if not p.bankrupt then
			table.insert(alive, i)
		end
	end
	table.sort(alive, function(a, b)
		local wa, wb = self:_netWorth(a), self:_netWorth(b)
		if wa ~= wb then
			return wa > wb
		end
		return a < b
	end)
	local ranking = alive
	for i = #self.elim, 1, -1 do
		table.insert(ranking, self.elim[i])
	end
	return ranking
end

function Game:_releaseHumans()
	self.released = true
	for i, t in pairs(self.tokens) do
		if t and not t.npc then
			for _, a in ipairs(t.accessories) do
				if a.Parent then
					a:Destroy()
				end
			end
			t.accessories = {}
			local hrp = t.model and t.model:FindFirstChild("HumanoidRootPart")
			if hrp and hrp:IsA("BasePart") then
				hrp.Anchored = false
			end
			self.tokens[i] = nil
		end
	end
end

function Game:_endGame()
	if self.finished then
		return
	end
	self.finished = true
	self.auction = nil
	local ranking = self:_ranking()
	local worths = {}
	for i = 1, #self.players do
		worths[i] = self:_netWorth(i)
	end
	local reason = (self:_aliveCount() <= 1) and "bankrupt" or "time"
	self.ctx.broadcast("GameOver", { winner = ranking[1], ranking = ranking, worths = worths, reason = reason })
	self:_log("🏆 " .. self:_name(ranking[1]) .. " is the Tycoon of Bigman Bay!")
	if ranking[1] then
		self:_floatAtToken(ranking[1], "👑 TYCOON! 👑", GOLD, 20)
		local m = self:_tokenModel(ranking[1])
		if m and m.PrimaryPart then
			local fx = Instance.new("Sparkles")
			fx.SparkleColor = GOLD
			fx.Parent = m.PrimaryPart
			Debris:AddItem(fx, 4)
		end
	end
	task.wait(4)
	self:_releaseHumans()
	if not self.destroyed then
		self.ctx.finish(ranking)
	end
end

-- contract ----------------------------------------------------------------------------------

function Game:Start()
	self.startClock = os.clock()
	for i = 1, #self.ctx.seats do
		pcall(self.ctx.setMovement, i, false)
	end
	self.mainThread = task.spawn(function()
		local ok, err = pcall(function()
			self:_setupAllTokens()
			self:_sendState()
			self:_log("🏙️ Welcome to Bigman Bay! Buy the block, build towers, bankrupt your friends.")
			task.wait(1.2)
			self:_mainLoop()
		end)
		if not ok then
			warn("[Realty] main loop error:", err)
			if not self.destroyed and not self.finished then
				self.finished = true
				self:_releaseHumans()
				self.ctx.finish(self:_ranking())
			end
		end
	end)
end

function Game:OnAction(player: Player, seatIndex: number, action: string, data: any)
	if self.destroyed or self.finished then
		return
	end
	if type(seatIndex) ~= "number" or type(action) ~= "string" then
		return
	end
	local p = self.players[seatIndex]
	if not p or p.bankrupt then
		return
	end
	if type(data) ~= "table" then
		data = {}
	end
	p.afk = 0
	local a = self.await
	local mine = a ~= nil and a.seat == seatIndex
	if action == "roll" then
		if mine and a.kind == "roll" then
			a.answer = true
		end
	elseif action == "buy" then
		if mine and a.kind == "buy" then
			a.answer = (data.buy == true) and "buy" or "auction"
		end
	elseif action == "lockup" then
		if mine and a.kind == "lockup" then
			local c = data.choice
			if c == "pay" or c == "roll" or (c == "pass" and p.escape > 0) then
				a.answer = c
			end
		end
	elseif action == "endTurn" then
		if mine and a.kind == "post" then
			a.answer = true
		end
	elseif action == "pay" then
		if mine and a.kind == "raise" then
			a.answer = "pay"
		end
	elseif action == "bankrupt" then
		if mine and a.kind == "raise" then
			a.answer = "bankrupt"
		end
	elseif action == "bid" then
		self:_bid(seatIndex, tonumber(data.inc))
	elseif action == "build" or action == "sell" or action == "mortgage" or action == "unmortgage" then
		local pos = tonumber(data.pos)
		if pos and Board.Tiles[pos] and self:_canManage(seatIndex) then
			self:_manage(seatIndex, action, pos)
		end
	elseif action == "trade" then
		if self.current ~= seatIndex or self.trade then
			self.ctx.send(seatIndex, "Log", { text = "You can only trade on your turn (one offer at a time)." })
			return
		end
		local to = tonumber(data.to)
		if not to or not self.players[to] or to == seatIndex then
			return
		end
		local t = {
			from = seatIndex,
			to = to,
			giveCash = sanitizeCash(data.giveCash),
			getCash = sanitizeCash(data.getCash),
			give = sanitizeList(data.give),
			get = sanitizeList(data.get),
		}
		if not self:_startTrade(t) then
			self.ctx.send(seatIndex, "Log", { text = "That trade isn't valid right now." })
		end
	elseif action == "tradeReply" then
		local t = self.trade
		if t and t.to == seatIndex and tonumber(data.id) == t.id and t.answer == nil then
			t.answer = data.accept == true
		end
	end
end

function Game:OnPlayerLeft(_player: Player, seatIndex: number)
	if self.destroyed then
		return
	end
	local t = self.tokens[seatIndex]
	if t then
		for _, a in ipairs(t.accessories) do
			if a.Parent then
				a:Destroy()
			end
		end
	end
	self.tokens[seatIndex] = nil
	self:_log(self:_name(seatIndex) .. " left - a bot takes over!")
	task.spawn(function()
		local ok, err = pcall(function()
			self:_spawnNpc(seatIndex)
		end)
		if not ok then
			warn("[Realty] npc spawn failed", err)
		end
	end)
end

function Game:Destroy()
	self.destroyed = true
	self.auction = nil
	self.trade = nil
	for _, c in ipairs(self.connections) do
		c:Disconnect()
	end
	self.connections = {}
	self:_releaseHumans()
end

return Game
