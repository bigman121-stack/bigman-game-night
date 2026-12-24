-- Surprise Santa visits in the main hub. Server-only (Services/SantaWorld.lua).
--
-- Every Config.Santa.interval (300s = 5 minutes, start-to-start) Santa flies in
-- on his sleigh pulled by three reindeer, circles the plaza and tosses waves of
-- parachute presents, then flies home. Leftover presents stay for a while after
-- he leaves. Each present can be collected ONCE PER PLAYER (each client hides
-- the ones they personally opened, just like the daily gift hunt).
--
-- Tuning lives in Config.Santa. Loot rolls happen ONLY on the server at the
-- moment of pickup — nothing about a present's prize is stored on Instances.
-- Everything here is FREE (never sold for Robux), and exact odds are shown in
-- the "santa" menu and tracked on the hub info board.

local Players = game:GetService("Players")
local Debris = game:GetService("Debris")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Net = require(Shared:WaitForChild("Net"))

local SantaWorld = {}
local DataService, ShopService

local UP_CYL = CFrame.Angles(0, 0, math.pi / 2)
local SNOW = Color3.fromRGB(240, 246, 255)
local RED = Color3.fromRGB(205, 30, 48)
local GOLD = Color3.fromRGB(240, 185, 50)
local METAL = Color3.fromRGB(34, 38, 58)
local BOARD_POS = Vector3.new(25, 0, 23) -- right of spawn next to fountain (mirror of Winter's left board at -25, 23)
local PLAZA_CENTRE = Vector3.new(0, 0, 8)

local BOX_COLORS = {
	Color3.fromRGB(220, 45, 60),
	Color3.fromRGB(40, 175, 95),
	Color3.fromRGB(45, 115, 235),
	Color3.fromRGB(235, 175, 45),
	Color3.fromRGB(165, 85, 235),
	Color3.fromRGB(235, 85, 165),
}

local rng = Random.new()
local root: Folder
local dropsRoot: Folder
local conns: { RBXScriptConnection } = {}
local running = false

-- Schedule state (os.clock() based for monotonic countdowns).
local phase = "waiting" -- "waiting" | "warn" | "here" | "off"
local nextVisitClock = 0
local visitEndClock = 0
local warnedCycle = false
local visitSeq = 0
local visitRunning = false
local boardStatusLabel: TextLabel? = nil
local boardLastText: string? = nil
local boardLastColor: Color3? = nil
local statusAccum = 0

-- Drops in the world right now: [dropId] = record.
local drops: { [string]: any } = {}
-- Per-player memory of what they have opened in the CURRENT visit.
local visitClaimed: { [Player]: { [string]: boolean } } = {}
local visitCount: { [Player]: number } = {}
local capWarnedAt: { [Player]: number } = {}

local function isActive(): boolean
	return Config.Santa.enabled and (not Config.Santa.onlyDuringEvent or Config.EventActive(os.time()))
end

local function part(props, parent: Instance?): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Material = Enum.Material.SmoothPlastic
	for k, v in pairs(props) do
		if k ~= "Parent" then
			(p :: any)[k] = v
		end
	end
	p.Parent = parent or root
	return p
end

local function ball(d: number, cf: CFrame, color: Color3, parent: Instance?, extra): Part
	local props = { Shape = Enum.PartType.Ball, Size = Vector3.new(d, d, d), CFrame = cf, Color = color }
	if extra then
		for k, v in pairs(extra) do
			props[k] = v
		end
	end
	return part(props, parent)
end

local function cyl(d: number, h: number, cfBottom: CFrame, color: Color3, parent: Instance?, extra): Part
	local props = {
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(h, d, d),
		CFrame = cfBottom * CFrame.new(0, h / 2, 0) * UP_CYL,
		Color = color,
	}
	if extra then
		for k, v in pairs(extra) do
			props[k] = v
		end
	end
	return part(props, parent)
end

local function light(parent: BasePart, color: Color3, range: number, brightness: number)
	local l = Instance.new("PointLight")
	l.Color = color
	l.Range = range
	l.Brightness = brightness
	l.Parent = parent
end

local function soundAt(pos: Vector3, id: string, volume: number)
	local holder = part({ Size = Vector3.one, Position = pos, Transparency = 1 }, root)
	local s = Instance.new("Sound")
	s.SoundId = id
	s.Volume = volume
	s.RollOffMaxDistance = 260
	s.Parent = holder
	s:Play()
	Debris:AddItem(holder, 6)
end

-- Fixed-pixel stacked labels parented straight to the SurfaceGui. Explicit
-- non-overlapping pixel boxes + MaxTextSize caps guarantee rows never overlap
-- (unlike TextScaled + UIListLayout on small PixelsPerStud canvases).
local function surfaceLines(target: BasePart, face: Enum.NormalId, lines, pps: number)
	local sg = Instance.new("SurfaceGui")
	sg.Face = face
	sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	sg.PixelsPerStud = pps
	sg.LightInfluence = 0
	sg.Parent = target
	local H = math.floor(target.Size.Y * pps + 0.5)
	local gap = math.max(3, math.floor(0.018 * H))
	local heights = {}
	local totalH = 0
	for i, line in ipairs(lines) do
		local hp = math.floor(line.h * H + 0.5)
		heights[i] = hp
		totalH += hp + (i > 1 and gap or 0)
	end
	local y = math.max(4, math.floor((H - totalH) / 2))
	local labels = {}
	for i, line in ipairs(lines) do
		local hp = heights[i]
		local l = Instance.new("TextLabel")
		l.Position = UDim2.fromOffset(0, y)
		l.Size = UDim2.new(1, 0, 0, hp)
		l.BackgroundTransparency = 1
		l.Text = line.text
		l.TextWrapped = false
		l.TextScaled = true
		l.Font = line.font or Enum.Font.FredokaOne
		l.TextColor3 = line.color or Color3.new(1, 1, 1)
		local cap = Instance.new("UITextSizeConstraint")
		cap.MinTextSize = 10
		cap.MaxTextSize = math.max(12, math.floor(hp * 0.78))
		cap.Parent = l
		local st = Instance.new("UIStroke")
		st.Thickness = 2
		st.Parent = l
		l.Parent = sg
		labels[i] = l
		y += hp + gap
	end
	return labels
end

-- Gift model built in local space around (0,0,0); PrimaryPart = box.
local function makeGiftModel(parent: Instance, size: number, boxColor: Color3, ribbonColor: Color3): (Model, BasePart)
	local m = Instance.new("Model")
	m.Name = "Gift"
	local function add(sx: number, sy: number, sz: number, ox: number, oy: number, oz: number, col: Color3): Part
		return part({
			Size = Vector3.new(sx, sy, sz) * size,
			CFrame = CFrame.new(ox * size, oy * size, oz * size),
			Color = col,
		}, m)
	end
	local box = add(2.8, 2.4, 2.8, 0, 0, 0, boxColor)
	add(3.05, 0.5, 3.05, 0, 1.3, 0, boxColor:Lerp(Color3.new(1, 1, 1), 0.15))
	add(2.9, 2.46, 0.5, 0, 0, 0, ribbonColor)
	add(0.5, 2.46, 2.9, 0, 0, 0, ribbonColor)
	add(3.12, 0.55, 0.5, 0, 1.3, 0, ribbonColor)
	add(0.5, 0.55, 3.12, 0, 1.3, 0, ribbonColor)
	for _, side in ipairs({ -1, 1 }) do
		local bow = add(1.15, 0.6, 0.45, side * 0.5, 1.85, 0, ribbonColor)
		bow.CFrame = CFrame.new(side * 0.5 * size, 1.85 * size, 0) * CFrame.Angles(0, 0, math.rad(side * 24))
	end
	m.PrimaryPart = box
	m.Parent = parent
	return m, box
end

-- Sleigh + Santa + 3 reindeer. Forward = -Z, model pivot = sleigh floor centre.
-- Returns model + parts of Santa's animated throwing arm (shoulder pivot local).
local function buildSleigh(): (Model, BasePart, BasePart, BasePart)
	local m = Instance.new("Model")
	m.Name = "SantaSleigh"
	local function add(sx: number, sy: number, sz: number, ox: number, oy: number, oz: number, col: Color3, mat: Enum.Material?): Part
		return part({
			Size = Vector3.new(sx, sy, sz),
			CFrame = CFrame.new(ox, oy, oz),
			Color = col,
			Material = mat or Enum.Material.SmoothPlastic,
		}, m)
	end

	local body = add(7, 3, 12, 0, 2.2, 0, RED)
	add(7.4, 0.5, 12.4, 0, 3.8, 0, GOLD, Enum.Material.Metal)
	add(7.4, 0.4, 12.4, 0, 0.8, 0, GOLD, Enum.Material.Metal)
	add(7, 5, 1, 0, 4.5, 5.5, RED)
	add(7.4, 0.6, 1.2, 0, 7.1, 5.5, GOLD, Enum.Material.Metal)
	for _, side in ipairs({ -1, 1 }) do
		add(0.8, 3.6, 12, side * 3.6, 3.2, 0, RED)
		add(0.9, 0.4, 12.2, side * 3.6, 5.1, 0, GOLD, Enum.Material.Metal)
	end
	local prow = add(6.6, 0.8, 3.2, 0, 4.4, -6.4, GOLD, Enum.Material.Metal)
	prow.CFrame = CFrame.new(0, 4.4, -6.4) * CFrame.Angles(math.rad(38), 0, 0)
	for _, side in ipairs({ -1, 1 }) do
		add(0.55, 0.55, 15, side * 3.5, 0.35, 0, GOLD, Enum.Material.Metal)
		local tip = add(0.55, 0.55, 3, side * 3.5, 1.2, -8.1, GOLD, Enum.Material.Metal)
		tip.CFrame = CFrame.new(side * 3.5, 1.2, -8.1) * CFrame.Angles(math.rad(-42), 0, 0)
		add(0.45, 1.5, 0.45, side * 3.5, 1.0, -3, GOLD, Enum.Material.Metal)
	end

	-- Gift sack behind Santa with little presents peeking out.
	local sack = ball(5.6, CFrame.new(0, 5.4, 3.6), Color3.fromRGB(175, 24, 38), m)
	sack.Size = Vector3.new(5.6, 5.2, 5.4)
	cyl(2.4, 0.7, CFrame.new(0, 7.6, 3.6), GOLD, m)
	for i, col in ipairs(BOX_COLORS) do
		local a = (i - 1) * 1.05
		local gm = makeGiftModel(m, 0.5, col, GOLD)
		gm.Name = "SackGift"
		gm:PivotTo(CFrame.new(math.cos(a) * 1.2, 8.3 + (i % 2) * 0.4, 3.6 + math.sin(a) * 1.0) * CFrame.Angles(0.2, a, 0.15))
	end

	-- Santa sitting on the bench facing -Z.
	local skin = Color3.fromRGB(255, 210, 172)
	add(3.6, 3.8, 2.4, 0, 4.8, 1.6, RED, Enum.Material.Fabric)
	add(3.8, 0.6, 2.6, 0, 3.1, 1.6, SNOW)
	add(0.7, 3.8, 0.2, 0, 4.8, 0.32, SNOW)
	add(3.7, 0.65, 2.5, 0, 4.0, 1.6, Color3.fromRGB(28, 24, 30))
	add(1.0, 0.85, 0.25, 0, 4.0, 0.28, GOLD, Enum.Material.Metal)
	for _, side in ipairs({ -1, 1 }) do
		add(1.25, 1.4, 3.0, side * 1.0, 3.2, -0.4, RED)
		add(1.25, 2.2, 1.3, side * 1.0, 2.4, -1.7, RED)
		add(1.35, 1.0, 2.2, side * 1.0, 1.5, -2.2, Color3.fromRGB(28, 24, 30))
	end
	local leftArm = add(1.05, 3.0, 1.05, -2.25, 5.2, 0.8, RED)
	leftArm.CFrame = CFrame.new(-2.25, 5.2, 0.8) * CFrame.Angles(math.rad(-25), 0, math.rad(-8))
	ball(1.0, CFrame.new(-2.25, 4.0, -0.3), skin, m)
	add(1.15, 0.5, 1.15, -2.25, 4.35, -0.15, SNOW)

	ball(2.2, CFrame.new(0, 7.5, 1.6), skin, m)
	ball(2.3, CFrame.new(0, 6.85, 0.85), SNOW, m)
	ball(1.6, CFrame.new(0, 6.35, 0.6), SNOW, m)
	ball(0.85, CFrame.new(0, 7.35, 0.42), Color3.fromRGB(250, 175, 160), m)
	for _, side in ipairs({ -1, 1 }) do
		ball(0.3, CFrame.new(side * 0.48, 7.8, 0.52), Color3.fromRGB(30, 24, 28), m)
		ball(0.75, CFrame.new(side * 0.45, 7.05, 0.4), SNOW, m)
	end
	cyl(2.7, 0.7, CFrame.new(0, 8.25, 1.6), SNOW, m)
	cyl(2.3, 1.0, CFrame.new(0, 8.8, 1.65), RED, m)
	cyl(1.7, 0.9, CFrame.new(0.1, 9.7, 1.8), RED, m)
	cyl(1.1, 0.8, CFrame.new(0.25, 10.5, 2.0), RED, m)
	ball(1.1, CFrame.new(0.4, 11.4, 2.2), SNOW, m)

	-- Right arm (animated from shoulder pivot so Santa tosses presents).
	local armShoulder = Vector3.new(2.25, 6.1, 1.3)
	local rightArm = part({ Size = Vector3.new(1.1, 3.1, 1.1), CFrame = CFrame.new(armShoulder + Vector3.new(0, -1.3, -0.2)), Color = RED }, m)
	local rightHand = part({ Shape = Enum.PartType.Ball, Size = Vector3.new(1.05, 1.05, 1.05), CFrame = CFrame.new(armShoulder + Vector3.new(0, -2.8, -0.3)), Color = skin }, m)
	local rightCuff = part({ Size = Vector3.new(1.2, 0.45, 1.2), CFrame = CFrame.new(armShoulder + Vector3.new(0, -2.5, -0.3)), Color = SNOW }, m)

	-- Three reindeer in a flying V formation (offsets from sleigh pivot).
	local deerOffsets = {
		Vector3.new(-5.5, 0.5, -15),
		Vector3.new(5.5, 0.5, -15),
		Vector3.new(0, 1.0, -27),
	}
	local brown = Color3.fromRGB(128, 82, 48)
	local tan = Color3.fromRGB(175, 125, 78)
	for i, dOff in ipairs(deerOffsets) do
		local function dpart(sx: number, sy: number, sz: number, ox: number, oy: number, oz: number, col: Color3): Part
			return part({ Size = Vector3.new(sx, sy, sz), CFrame = CFrame.new(dOff.X + ox, dOff.Y + oy, dOff.Z + oz), Color = col }, m)
		end
		dpart(2.5, 2.6, 5.2, 0, 2.8, 0, brown)
		local neck = dpart(1.6, 3.0, 1.7, 0, 4.6, -2.0, brown)
		neck.CFrame = CFrame.new(dOff.X, dOff.Y + 4.6, dOff.Z - 2.0) * CFrame.Angles(math.rad(30), 0, 0)
		dpart(1.9, 1.9, 2.8, 0, 6.2, -3.0, tan)
		dpart(1.4, 1.3, 1.4, 0, 5.9, -4.4, tan)
		for _, side in ipairs({ -1, 1 }) do
			local beam = dpart(0.32, 2.8, 0.32, side * 0.7, 8.0, -2.7, tan)
			beam.CFrame = CFrame.new(dOff.X + side * 0.7, dOff.Y + 8.0, dOff.Z - 2.7) * CFrame.Angles(0, 0, math.rad(-side * 22))
			local tine = dpart(0.26, 1.6, 0.26, side * 1.25, 8.7, -3.2, tan)
			tine.CFrame = CFrame.new(dOff.X + side * 1.25, dOff.Y + 8.7, dOff.Z - 3.2) * CFrame.Angles(math.rad(-35), 0, math.rad(-side * 45))
			dpart(0.35, 1.2, 0.35, side * 0.85, 7.4, -2.2, Color3.fromRGB(95, 60, 35))
		end
		for _, side in ipairs({ -1, 1 }) do
			local fl = dpart(0.7, 2.6, 0.7, side * 0.8, 1.8, -2.4, brown)
			fl.CFrame = CFrame.new(dOff.X + side * 0.8, dOff.Y + 1.8, dOff.Z - 2.4) * CFrame.Angles(math.rad(-50), 0, 0)
			dpart(0.75, 0.6, 0.75, side * 0.8, 1.4, -3.5, Color3.fromRGB(40, 32, 28))
			local bl = dpart(0.7, 2.8, 0.7, side * 0.8, 2.0, 3.0, brown)
			bl.CFrame = CFrame.new(dOff.X + side * 0.8, dOff.Y + 2.0, dOff.Z + 3.0) * CFrame.Angles(math.rad(62), 0, 0)
			dpart(0.75, 0.6, 0.75, side * 0.8, 1.7, 4.2, Color3.fromRGB(40, 32, 28))
		end
		dpart(2.8, 0.45, 0.5, 0, 3.2, -2.1, RED)
		ball(0.7, CFrame.new(dOff.X, dOff.Y + 2.8, dOff.Z - 2.4), GOLD, m)
		if i == 3 then
			ball(0.95, CFrame.new(dOff.X, dOff.Y + 6.0, dOff.Z - 5.15), Color3.fromRGB(255, 30, 40), m, { Material = Enum.Material.Neon })
			local noseLight = part({ Size = Vector3.one, Position = Vector3.new(dOff.X, dOff.Y + 6.0, dOff.Z - 5.2), Transparency = 1 }, m)
			light(noseLight, Color3.fromRGB(255, 40, 50), 16, 2.5)
		end
	end
	for _, side in ipairs({ -1, 1 }) do
		part({ Size = Vector3.new(0.18, 0.18, 15), CFrame = CFrame.new(side * 3.4, 2.6, -12.5), Color = GOLD, Material = Enum.Material.Metal }, m)
	end
	part({ Size = Vector3.new(0.18, 0.18, 16), CFrame = CFrame.new(0, 3.0, -19), Color = GOLD, Material = Enum.Material.Metal }, m)

	-- Magical stardust trail from the sleigh.
	local trailAtt = part({ Size = Vector3.one, CFrame = CFrame.new(0, 1.8, 6.5), Transparency = 1 }, m)
	local pe = Instance.new("ParticleEmitter")
	pe.Rate = 45
	pe.Speed = NumberRange.new(2, 5)
	pe.Lifetime = NumberRange.new(1.2, 2.2)
	pe.SpreadAngle = Vector2.new(35, 35)
	pe.Size = NumberSequence.new(0.8, 0)
	pe.LightEmission = 1
	pe.Color = ColorSequence.new(Color3.fromRGB(255, 235, 150), Color3.fromRGB(255, 120, 120))
	pe.Parent = trailAtt

	local tagPart = part({ Size = Vector3.one, CFrame = CFrame.new(0, 15, 0), Transparency = 1 }, m)
	local bb = Instance.new("BillboardGui")
	bb.Size = UDim2.fromOffset(330, 54)
	bb.StudsOffset = Vector3.new(0, 4, 0)
	bb.MaxDistance = 340
	bb.LightInfluence = 0
	bb.Parent = tagPart
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Size = UDim2.fromScale(1, 1)
	l.Text = "🎅 SANTA'S GIFT DROP!"
	l.Font = Enum.Font.FredokaOne
	l.TextScaled = true
	l.TextColor3 = Color3.fromRGB(255, 225, 120)
	l.TextStrokeTransparency = 0.15
	l.Parent = bb

	m.PrimaryPart = body
	return m, rightArm, rightHand, rightCuff
end

-- Permanent "Santa's Visits" info board with live countdown + odds prompt.
-- Sits on the right of spawn beside the fountain, mirroring Winter's left sign.
local function buildBoard()
	local facing = CFrame.lookAt(BOARD_POS, Vector3.new(0, 0, 46)) -- faces spawn
	local panel = part({
		Name = "SantaBoard",
		Size = Vector3.new(13, 5.6, 0.6),
		CFrame = facing * CFrame.new(0, 4.8, 0),
		Color = Color3.fromRGB(20, 26, 48),
		Material = Enum.Material.SmoothPlastic,
	}, root)
	for _, y in ipairs({ -2.85, 2.85 }) do
		part({ Size = Vector3.new(13.4, 0.35, 0.85), CFrame = panel.CFrame * CFrame.new(0, y, 0), Color = RED, Material = Enum.Material.SmoothPlastic }, root)
	end
	part({ Size = Vector3.new(13.6, 0.5, 1.0), CFrame = panel.CFrame * CFrame.new(0, 3.05, 0), Color = SNOW, Material = Enum.Material.Snow }, root)
	for _, side in ipairs({ -5.2, 5.2 }) do
		part({ Size = Vector3.new(0.7, 5.0, 0.7), CFrame = facing * CFrame.new(side, 2.5, 0), Color = Color3.fromRGB(72, 48, 36), Material = Enum.Material.Wood }, root)
	end
	light(panel, Color3.fromRGB(255, 210, 110), 20, 1.2)

	local labels = surfaceLines(panel, Enum.NormalId.Front, {
		{ text = "🎅 SANTA'S VISITS", h = 0.22, color = Color3.fromRGB(255, 220, 100) },
		{ text = "Next visit soon!", h = 0.25, color = Color3.new(1, 1, 1) },
		{ text = "Free parachute gifts every 5 min", h = 0.2, color = Color3.fromRGB(160, 225, 255), font = Enum.Font.GothamBold },
		{ text = "Press E to see prize odds", h = 0.18, color = Color3.fromRGB(205, 210, 230), font = Enum.Font.GothamBold },
	}, 40)
	boardStatusLabel = labels[2]
	boardLastText = nil
	surfaceLines(panel, Enum.NormalId.Back, {
		{ text = "🎅 SANTA'S VISITS", h = 0.3, color = Color3.fromRGB(255, 220, 100) },
		{ text = "Walk over gifts to open them!", h = 0.24, color = Color3.new(1, 1, 1), font = Enum.Font.GothamBold },
	}, 40)

	local pp = Instance.new("ProximityPrompt")
	pp.ActionText = "Gift odds"
	pp.ObjectText = "Santa's Surprise Visits"
	pp.HoldDuration = 0
	pp.MaxActivationDistance = 14
	pp.RequiresLineOfSight = false
	pp.Parent = panel
	table.insert(conns, pp.Triggered:Connect(function(player)
		Net.Get("HubEvent"):FireClient(player, "OpenPanel", { panel = "santa" })
	end))
end

-- Loot rolling & granting ---------------------------------------------------

local function rarityIndex(rarityObj): number
	for i, r in ipairs(Config.Rarities) do
		if r == rarityObj then
			return i
		end
	end
	return 2
end

local function rollLoot()
	local total = 0
	for _, entry in ipairs(Config.Santa.loot) do
		total += entry.weight
	end
	local r = rng:NextNumber(0, total)
	for _, entry in ipairs(Config.Santa.loot) do
		r -= entry.weight
		if r <= 0 then
			return entry
		end
	end
	return Config.Santa.loot[1]
end

local function candidatesFor(poolName: string, player: Player)
	local out = {}
	if poolName == "coin" then
		local now = os.time()
		for slot, list in pairs(Config.Cosmetics) do
			for _, item in ipairs(list) do
				if item.price > 0 and not item.robuxOnly and not item.levelOnly and not item.eventReward and not DataService.Owns(player, slot, item.id) then
					if not item.event or Config.EventActive(now) then
						table.insert(out, { slot = slot, item = item })
					end
				end
			end
		end
	else
		for _, ref in ipairs(Config.Santa.exclusiveItems) do
			if not DataService.Owns(player, ref.slot, ref.id) then
				local item = Config.GetCosmetic(ref.slot, ref.id)
				if item then
					table.insert(out, { slot = ref.slot, item = item })
				end
			end
		end
	end
	return out
end

-- Returns label, rarity index (1..5), isBig (for banner/confetti).
local function grantLoot(player: Player, prize): (string, number, boolean)
	local p = DataService.Get(player)
	if prize.kind == "coins" then
		DataService.AddCoins(player, prize.amount)
		return prize.label, prize.rarity, false
	elseif prize.kind == "xp" then
		DataService.AddXP(player, prize.amount)
		return prize.label, prize.rarity, false
	elseif prize.kind == "spins" then
		p.spins = (p.spins or 0) + prize.amount
		return prize.label, prize.rarity, true
	elseif prize.kind == "pool" then
		local cands = candidatesFor(prize.pool, player)
		if #cands > 0 then
			local pick = cands[rng:NextInteger(1, #cands)]
			DataService.GiveItem(player, pick.slot, pick.item.id)
			DataService.Equip(player, pick.slot, pick.item.id)
			if ShopService and ShopService.ShowEquipped then
				pcall(ShopService.ShowEquipped, player, pick.slot)
			end
			local rarIdx = rarityIndex(Config.RarityOf(pick.item))
			return pick.item.name, rarIdx, true
		else
			DataService.AddCoins(player, 300)
			return "300 Coins (dupe)", 2, false
		end
	end
	DataService.AddCoins(player, 15)
	return "15 Coins", 1, false
end

-- Pickups -------------------------------------------------------------------

local function playerInHub(player: Player): Vector3?
	local char = player.Character
	local rootPart = char and char:FindFirstChild("HumanoidRootPart")
	if not (rootPart and rootPart:IsA("BasePart")) then
		return nil
	end
	local pos = rootPart.Position
	-- Must actually be in the hub plaza (not in an arena far away or under map).
	if pos.Z > 152 or math.abs(pos.X) > 162 or pos.Z < -152 or pos.Y < -10 or pos.Y > 120 then
		return nil
	end
	return pos
end

local function tryCollect(player: Player, dropId: string)
	local d = drops[dropId]
	if not d then
		return
	end
	local pos = playerInHub(player)
	if not pos then
		return
	end
	local dPos = Vector3.new(d.x, d.y, d.z)
	local flat = Vector3.new(pos.X - dPos.X, 0, pos.Z - dPos.Z).Magnitude
	if flat > (d.landed and 6.5 or 9) or math.abs(pos.Y - dPos.Y) > 8 then
		return
	end
	local claimed = visitClaimed[player]
	if not claimed then
		claimed = {}
		visitClaimed[player] = claimed
	end
	if claimed[dropId] then
		return
	end
	local count = (visitCount[player] or 0) + 1
	if count > Config.Santa.maxPerPlayer then
		local now = os.clock()
		if not capWarnedAt[player] or now - capWarnedAt[player] > 25 then
			capWarnedAt[player] = now
			Net.Get("HubEvent"):FireClient(player, "Toast", { text = "🎅 Huge haul! Let your friends grab some too 😊", kind = "info" })
		end
		return
	end
	if not DataService.Get(player) then
		return
	end
	claimed[dropId] = true
	visitCount[player] = count

	local label, rarIdx, big = grantLoot(player, rollLoot())
	local rarColor = Config.Rarities[rarIdx] and Config.Rarities[rarIdx].color or Color3.new(1, 1, 1)
	Net.Get("HubEvent"):FireClient(player, "SantaCollected", {
		id = dropId,
		label = label,
		rarity = rarIdx,
		color = rarColor,
		big = big,
		pos = Vector3.new(d.x, d.y + 2, d.z),
	})
	DataService.Push(player)
end

-- Present models with parachutes --------------------------------------------

local function spawnDrop(dropId: string, spot: Vector3)
	local boxColor = BOX_COLORS[rng:NextInteger(1, #BOX_COLORS)]
	local ribbon = rng:NextNumber() < 0.5 and GOLD or SNOW
	local model, box = makeGiftModel(dropsRoot, 1.05, boxColor, ribbon)
	model.Name = dropId

	local chute = Instance.new("Model")
	chute.Name = "Chute"
	chute.Parent = model
	local canopyCol = ({ Color3.fromRGB(225, 45, 60), Color3.fromRGB(255, 255, 255), Color3.fromRGB(40, 170, 95) })[rng:NextInteger(1, 3)]
	part({ Shape = Enum.PartType.Ball, Size = Vector3.new(7.4, 3.4, 7.4), CFrame = CFrame.new(0, 8.4, 0), Color = canopyCol }, chute)
	part({ Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.5, 7.0, 7.0), CFrame = CFrame.new(0, 7.2, 0) * UP_CYL, Color = SNOW }, chute)
	for i = 0, 3 do
		local a = (i / 4) * math.pi * 2 + math.pi / 4
		local ox, oz = math.cos(a) * 2.6, math.sin(a) * 2.6
		part({
			Size = Vector3.new(0.1, 5.4, 0.1),
			CFrame = CFrame.new(ox * 0.6, 4.7, oz * 0.6) * CFrame.Angles(oz * 0.06, 0, -ox * 0.06),
			Color = Color3.fromRGB(240, 240, 240),
		}, chute)
	end

	light(box, boxColor, 12, 1.4)
	local sparkle = Instance.new("ParticleEmitter")
	sparkle.Rate = 7
	sparkle.Speed = NumberRange.new(1, 2.5)
	sparkle.Lifetime = NumberRange.new(0.8, 1.4)
	sparkle.Size = NumberSequence.new(0.45, 0)
	sparkle.LightEmission = 0.8
	sparkle.Color = ColorSequence.new(Color3.fromRGB(255, 240, 180))
	sparkle.Parent = box

	local x = spot.X + rng:NextNumber(-1.5, 1.5)
	local z = spot.Z + rng:NextNumber(-1.5, 1.5)
	local startY = 38
	model:PivotTo(CFrame.new(x, startY, z))
	drops[dropId] = {
		id = dropId,
		model = model,
		chute = chute,
		x = x,
		z = z,
		y = startY,
		groundY = 1.4,
		landed = false,
		phase = rng:NextNumber(0, math.pi * 2),
		expireAt = nil,
	}
end

local function landDrop(d, now: number)
	if not d.landed then
		d.landed = true
		d.y = d.groundY
		if d.chute and d.chute.Parent then
			d.chute:Destroy()
		end
		local departClock = visitEndClock + 6
		d.expireAt = math.min(now + Config.Santa.giftLifetime, departClock + Config.Santa.lingerAfter)
		if d.model.Parent then
			d.model:PivotTo(CFrame.new(d.x, d.y, d.z) * CFrame.Angles(0, d.phase, 0))
		end
	end
end

local function destroyDrop(dropId: string)
	local d = drops[dropId]
	if d then
		if d.model and d.model.Parent then
			d.model:Destroy()
		end
		drops[dropId] = nil
	end
end

local function clearAllDrops()
	for id in pairs(drops) do
		destroyDrop(id)
	end
end

-- Schedule + sleigh animation -----------------------------------------------

local function statusPayload()
	local now = os.clock()
	if phase == "here" then
		return { phase = "here", nextIn = math.max(0, nextVisitClock - now), endsIn = math.max(0, visitEndClock - now) }
	end
	return { phase = phase == "warn" and "warn" or "waiting", nextIn = math.max(0, nextVisitClock - now), endsIn = 0 }
end

local function broadcastStatus()
	if isActive() then
		Net.Get("HubEvent"):FireAllClients("SantaStatus", statusPayload())
	else
		Net.Get("HubEvent"):FireAllClients("SantaStatus", { phase = "off", nextIn = 0, endsIn = 0 })
	end
end

local handlers = {}
function handlers.GetSantaStatus(_player: Player)
	if isActive() then
		local p = statusPayload()
		p.interval = Config.Santa.interval
		return { ok = true, status = p }
	end
	return { ok = true, status = { phase = "off", nextIn = 0, endsIn = 0, interval = Config.Santa.interval } }
end

local function updateBoardLabel()
	if not boardStatusLabel or not boardStatusLabel.Parent then
		return
	end
	local txt: string
	local col: Color3
	if not isActive() then
		txt = "Winter event finished"
		col = Color3.fromRGB(200, 200, 210)
	elseif phase == "here" then
		txt = "🎅 SANTA IS HERE NOW!"
		col = Color3.fromRGB(110, 255, 150)
	else
		local secs = math.max(0, math.ceil(nextVisitClock - os.clock()))
		txt = ("Next visit in %d:%02d"):format(secs // 60, secs % 60)
		col = (secs <= Config.Santa.warnBefore) and Color3.fromRGB(255, 215, 110) or Color3.new(1, 1, 1)
	end
	-- Only write when changed so TextScaled doesn't re-layout 5x a second.
	if txt ~= boardLastText then
		boardStatusLabel.Text = txt
		boardLastText = txt
	end
	if col ~= boardLastColor then
		boardStatusLabel.TextColor3 = col
		boardLastColor = col
	end
end

local function runVisit(seq: number)
	local cfg = Config.Santa
	local now = os.clock()
	local startClock = now
	phase = "here"
	visitEndClock = now + cfg.duration
	local departClock = visitEndClock + 6
	nextVisitClock = startClock + cfg.interval -- exact 5-minute start-to-start cadence

	Net.Get("HubEvent"):FireAllClients("SantaArrive", { duration = cfg.duration })
	broadcastStatus()

	local sleigh, armPart, handPart, cuffPart = buildSleigh()
	sleigh.Parent = root
	local shoulderLocal = Vector3.new(2.25, 6.1, 1.3)
	soundAt(PLAZA_CENTRE + Vector3.new(0, 40, 0), "rbxasset://sounds/victory.wav", 0.8)

	-- Shuffled bag of clear drop spots so presents spread evenly across the hub.
	local bag = {}
	local bagIdx = 0
	local function nextSpot(): Vector3
		if bagIdx >= #bag then
			bag = table.clone(cfg.dropSpots)
			for i = #bag, 2, -1 do
				local j = rng:NextInteger(1, i)
				bag[i], bag[j] = bag[j], bag[i]
			end
			bagIdx = 0
		end
		bagIdx += 1
		return bag[bagIdx]
	end

	-- Volleys: cfg.dropCount presents dropped in 9 bursts of 6.
	local waves = 9
	local perWave = math.max(1, math.floor(cfg.dropCount / waves))
	local waveTimes = {}
	for w = 1, waves do
		table.insert(waveTimes, 5 + (w - 1) * (cfg.dropWindow - 5) / (waves - 1))
	end
	local nextWave = 1
	local droppedCount = 0
	local armTossUntil = 0
	local theta = math.rad(115)

	local function sleighPose(at: number): CFrame
		local uIn = math.clamp(at / 5, 0, 1)
		uIn = uIn * uIn * (3 - 2 * uIn)
		local outT = math.clamp((at - (cfg.duration)) / 6, 0, 1)
		outT = outT * outT
		local r = 190 + (52 - 190) * uIn
		local y = 135 + (44 - 135) * uIn
		if outT > 0 then
			r = r + (210 - r) * outT
			y = y + (155 - y) * outT
		end
		local th = theta + at * 0.34
		local pos = Vector3.new(math.sin(th) * r, y, PLAZA_CENTRE.Z - math.cos(th) * r) + Vector3.new(PLAZA_CENTRE.X, 0, 0)
		local tangent = Vector3.new(math.cos(th), 0, math.sin(th))
		local bob = math.sin(at * 2.4) * 0.7
		local p = pos + Vector3.new(0, bob, 0)
		return CFrame.lookAt(p, p + tangent * 10) * CFrame.Angles(0, 0, math.rad(7))
	end

	while os.clock() < departClock do
		if not sleigh.Parent or not root.Parent then
			break
		end
		local stepNow = os.clock()
		local elapsed = stepNow - startClock
		local cf = sleighPose(elapsed)
		sleigh:PivotTo(cf)

		-- Santa's right arm toss swing.
		local swing = 0
		if stepNow < armTossUntil then
			local u = 1 - (armTossUntil - stepNow) / 0.9
			swing = math.sin(u * math.pi) * 75
		end
		local shoulderWorld = (cf * CFrame.new(shoulderLocal)).Position
		local hinge = CFrame.new(shoulderWorld) * CFrame.Angles(math.rad(-swing), 0, 0)
		armPart.CFrame = hinge * CFrame.new(0, -1.3, -0.35) * CFrame.Angles(math.rad(-22), 0, 0)
		handPart.CFrame = hinge * CFrame.new(0, -2.7, -0.85)
		cuffPart.CFrame = hinge * CFrame.new(0, -2.4, -0.75) * CFrame.Angles(math.rad(-22), 0, 0)

		if nextWave <= #waveTimes and elapsed >= waveTimes[nextWave] and elapsed < cfg.duration then
			nextWave += 1
			armTossUntil = stepNow + 0.9
			local n = math.min(perWave, cfg.dropCount - droppedCount)
			for _ = 1, n do
				droppedCount += 1
				spawnDrop(("v%d_%d"):format(seq, droppedCount), nextSpot())
			end
			soundAt(cf.Position, "rbxasset://sounds/swoosh.wav", 0.6)
		end
		task.wait(1 / 30)
	end

	-- Move falling presents down on parachutes (runs for any still in flight).
	if sleigh.Parent then
		sleigh:Destroy()
	end
	local flyFinish = os.clock()
	for id, d in pairs(drops) do
		if not d.landed and id:sub(1, #("v" .. seq .. "_")) == ("v" .. seq .. "_") then
			landDrop(d, flyFinish)
		end
	end
	visitRunning = false
	phase = "waiting"
	broadcastStatus()
end

-- Background loop also animates parachutes so they never freeze even if runVisit exits.
local function stepFalling(dt: number, now: number)
	for id, d in pairs(drops) do
		if not d.landed then
			if not d.model.Parent then
				drops[id] = nil
			else
				d.y = math.max(d.groundY, d.y - 12 * dt)
				d.model:PivotTo(CFrame.new(d.x, d.y, d.z) * CFrame.Angles(0, now * 1.8 + d.phase, 0))
				if d.y <= d.groundY + 0.05 then
					landDrop(d, now)
				end
			end
		end
	end
end

local function watchPlayers()
	table.insert(conns, Players.PlayerRemoving:Connect(function(player)
		visitClaimed[player] = nil
		visitCount[player] = nil
		capWarnedAt[player] = nil
	end))
	table.insert(conns, Players.PlayerAdded:Connect(function(player)
		task.delay(4, function()
			if player.Parent and isActive() then
				Net.Get("HubEvent"):FireClient(player, "SantaStatus", statusPayload())
			end
		end)
	end))
end

function SantaWorld.Init(dataService, shopService)
	if running then
		return handlers
	end
	running = true
	DataService = dataService
	ShopService = shopService

	local hub = workspace:WaitForChild("Hub", 20)
	if not hub then
		hub = Instance.new("Folder")
		hub.Name = "Hub"
		hub.Parent = workspace
	end
	root = Instance.new("Folder")
	root.Name = "Santa"
	root.Parent = hub
	dropsRoot = Instance.new("Folder")
	dropsRoot.Name = "SantaDrops"
	dropsRoot.Parent = hub

	if isActive() then
		buildBoard()
	end
	watchPlayers()
	nextVisitClock = os.clock() + Config.Santa.firstDelay

	task.spawn(function()
		local lastTick = os.clock()
		while running and root.Parent do
			task.wait(0.2)
			local now = os.clock()
			local dt = math.min(0.5, math.max(0.001, now - lastTick))
			lastTick = now

			local ok, err = pcall(function()
				stepFalling(dt, now)

				if not isActive() then
					if phase ~= "off" then
						phase = "off"
						clearAllDrops()
						for _, ch in ipairs(root:GetChildren()) do
							if ch.Name == "SantaSleigh" then
								ch:Destroy()
							end
						end
						broadcastStatus()
						updateBoardLabel()
					end
					return
				end

				if phase == "off" then
					if not root:FindFirstChild("SantaBoard") then
						buildBoard()
					end
					phase = "waiting"
					nextVisitClock = now + Config.Santa.firstDelay
					warnedCycle = false
					return
				end

				-- Expire landed presents.
				for id, d in pairs(drops) do
					if d.landed and d.expireAt and now >= d.expireAt then
						destroyDrop(id)
					end
				end

				-- Per-player collection proximity sweep.
				for _, player in ipairs(Players:GetPlayers()) do
					local count = visitCount[player] or 0
					if count < Config.Santa.maxPerPlayer then
						local pos = playerInHub(player)
						if pos and DataService.Get(player) then
							for id, d in pairs(drops) do
								if d.landed and (not d.expireAt or now < d.expireAt) then
									local flat = Vector3.new(pos.X - d.x, 0, pos.Z - d.z).Magnitude
									if flat <= 6.2 and math.abs(pos.Y - d.y) <= 7.5 then
										tryCollect(player, id)
									end
								end
							end
						end
					end
				end

				if not visitRunning then
					local nextIn = nextVisitClock - now
					if nextIn <= Config.Santa.warnBefore and not warnedCycle then
						warnedCycle = true
						phase = "warn"
						Net.Get("HubEvent"):FireAllClients("SantaWarn", { seconds = math.max(1, math.ceil(nextIn)) })
					elseif now >= nextVisitClock then
						visitRunning = true
						visitSeq += 1
						visitClaimed = {}
						visitCount = {}
						local seq = visitSeq
						task.spawn(function()
							local okRun, runErr = pcall(runVisit, seq)
							if not okRun then
								warn("[SantaWorld] visit error:", runErr)
							end
							-- Safety recovery if a visit loop was interrupted by an error.
							visitRunning = false
							phase = "waiting"
							warnedCycle = false
							if nextVisitClock <= os.clock() then
								nextVisitClock = os.clock() + Config.Santa.interval
							end
							broadcastStatus()
						end)
					end
				end
				updateBoardLabel()
			end)
			if not ok then
				warn("[SantaWorld] tick error:", err)
			end

			statusAccum += dt
			if statusAccum >= 2 then
				statusAccum = 0
				if isActive() then
					broadcastStatus()
				end
			end
		end
	end)
	return handlers
end

return SantaWorld
