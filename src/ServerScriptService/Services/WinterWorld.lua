-- Winter event dressing for the hub plus the daily gift hunt pickups.
-- Runs after HubWorld.Build and only while Config.EventActive. Every gift is
-- shared by the whole server but collected per player: the server remembers
-- who found what (ProgressService.CollectHuntGift) and each client hides its
-- own finds (StarterPlayerScripts/Hub/Seasonal).
--
-- Positions are chosen around the hub layout in HubWorld + HubFun. If you move
-- a stall or lobby activity, check SPOTS and the props in WinterWorld.Init.

local Players = game:GetService("Players")
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))

local WinterWorld = {}
local collect: (Player, string) -> ()
local root: Folder
local giftsFolder: Folder? = nil

local FACE_POINT = Vector3.new(0, 0, 46) -- the spawn: props look at it
local SNOW = Color3.fromRGB(235, 243, 255)
local RED = Color3.fromRGB(220, 40, 55)
local BULBS = {
	Color3.fromRGB(255, 70, 80),
	Color3.fromRGB(255, 205, 60),
	Color3.fromRGB(70, 170, 255),
	Color3.fromRGB(255, 110, 220),
}

-- Hiding places on the plaza floor. Each day uses Config.Event.giftsPerDay of them.
local SPOTS = {
	Vector3.new(-41, 0, 75), -- behind the shop
	Vector3.new(41, 0, 75), -- behind the coin bank
	Vector3.new(-15, 0, 90), -- behind the rewards stall
	Vector3.new(16, 0, 92), -- behind the spin wheel
	Vector3.new(-73, 0, 30), -- behind the leaderboard
	Vector3.new(73, 0, 30), -- behind the VIP board
	Vector3.new(-40, 0, 117), -- behind the trees
	Vector3.new(40, 0, 117),
	Vector3.new(-149, 0, 29),
	Vector3.new(149, 0, 29),
	Vector3.new(-145, 0, 136), -- the four corners
	Vector3.new(145, 0, 136),
	Vector3.new(-145, 0, -134),
	Vector3.new(145, 0, -134),
	Vector3.new(0, 0, -138), -- behind the Sky Climb
	Vector3.new(-82, 0, -106), -- behind the giant tree
	Vector3.new(76, 0, -94), -- behind the giant snowman
	Vector3.new(-72, 0, -15), -- behind the outer game portals
	Vector3.new(72, 0, -15),
}

local function part(props): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Material = Enum.Material.SmoothPlastic
	for k, v in pairs(props) do
		if k ~= "Parent" then
			(p :: any)[k] = v
		end
	end
	p.Parent = props.Parent or root
	return p
end

-- Upright cylinder: base centre, height, radius.
local function disc(base: Vector3, height: number, radius: number, props): Part
	props.Shape = Enum.PartType.Cylinder
	props.Size = Vector3.new(height, radius * 2, radius * 2)
	props.CFrame = CFrame.new(base + Vector3.new(0, height / 2, 0)) * CFrame.Angles(0, 0, math.rad(90))
	return part(props)
end

local function ball(pos: Vector3, size: number, props): Part
	props.Shape = Enum.PartType.Ball
	props.Size = Vector3.new(size, size, size)
	props.Position = pos
	return part(props)
end

local function glow(parent: Instance, color: Color3, range: number, brightness: number)
	local l = Instance.new("PointLight")
	l.Color = color
	l.Range = range
	l.Brightness = brightness
	l.Parent = parent
end

local function giantTree(base: Vector3)
	disc(base, 7, 3, { Color = Color3.fromRGB(95, 62, 40), Material = Enum.Material.Wood })
	local tiers = 9
	for i = 1, tiers do
		local radius = 23 - (i - 1) * 2.4
		local y = 6 + (i - 1) * 5.6
		disc(base + Vector3.new(0, y, 0), 5, radius, {
			Color = Color3.fromRGB(24, 105 + i * 5, 62),
			Material = Enum.Material.Grass,
		})
		disc(base + Vector3.new(0, y + 5, 0), 0.6, radius - 0.3, { Color = SNOW, Material = Enum.Material.Snow })
		local bulbs = 14 - i
		for b = 1, bulbs do
			local a = (b / bulbs) * math.pi * 2 + i * 0.4
			ball(base + Vector3.new(math.cos(a) * radius, y + 1.2, math.sin(a) * radius), 1.7, {
				Name = "TreeBulb",
				Color = BULBS[(b + i) % #BULBS + 1],
				Material = Enum.Material.Neon,
				CanCollide = false,
			})
		end
	end
	local starPos = base + Vector3.new(0, 6 + tiers * 5.6 + 3.5, 0)
	local toSpawn = CFrame.lookAt(starPos, Vector3.new(FACE_POINT.X, starPos.Y, FACE_POINT.Z))
	local gold = Color3.fromRGB(255, 220, 90)
	for i = 0, 2 do
		local arm = part({
			Name = "TreeStar",
			Size = Vector3.new(2, 9, 1.4),
			CFrame = toSpawn * CFrame.Angles(0, 0, math.rad(60 * i)),
			Color = gold,
			Material = Enum.Material.Neon,
			CanCollide = false,
		})
		if i == 0 then
			glow(arm, gold, 60, 3)
		end
	end
	local front = (toSpawn * CFrame.new(0, 0, -26)).Position
	local low = part({ Name = "TreeGlow", Size = Vector3.one, Position = Vector3.new(front.X, 12, front.Z), Transparency = 1, CanCollide = false })
	glow(low, Color3.fromRGB(255, 200, 140), 45, 2)
end

-- k = size (1 = a bit over player height)
local function snowman(pos: Vector3, scarf: Color3, k: number)
	local face = CFrame.lookAt(pos, Vector3.new(FACE_POINT.X, pos.Y, FACE_POINT.Z))
	local function at(x: number, y: number, z: number): Vector3
		return (face * CFrame.new(x * k, y * k, z * k)).Position
	end
	local black = Color3.fromRGB(30, 30, 36)
	ball(at(0, 2.4, 0), 5.6 * k, { Color = SNOW, Material = Enum.Material.Snow })
	ball(at(0, 6.2, 0), 4.2 * k, { Color = SNOW, Material = Enum.Material.Snow })
	ball(at(0, 9.2, 0), 3.2 * k, { Color = SNOW, Material = Enum.Material.Snow })
	disc(at(0, 7.6, 0), 0.7 * k, 1.7 * k, { Color = scarf, Material = Enum.Material.Fabric })
	disc(at(0, 10.3, 0), 0.3 * k, 1.9 * k, { Color = black })
	disc(at(0, 10.6, 0), 1.8 * k, 1.2 * k, { Color = black })
	for _, x in ipairs({ -0.55, 0.55 }) do
		ball(at(x, 9.6, -1.45), 0.4 * k, { Color = black })
	end
	for _, y in ipairs({ 5.4, 6.4 }) do
		ball(at(0, y, -2.05), 0.45 * k, { Color = black })
	end
	part({ Size = Vector3.new(0.4, 0.4, 1.5) * k, CFrame = face * CFrame.new(0, 9.1 * k, -2.1 * k), Color = Color3.fromRGB(255, 140, 40) })
end

local function candyCane(pos: Vector3, side: number)
	for i = 0, 6 do
		disc(pos + Vector3.new(0, i * 1.6, 0), 1.6, 0.6, { Color = i % 2 == 0 and RED or SNOW })
	end
	-- the hook: beads around a half circle, bending towards the middle
	for i = 0, 6 do
		local a = math.rad(i * 30)
		ball(pos + Vector3.new(side * (1.8 - math.cos(a) * 1.8), 11.2 + math.sin(a) * 1.8, 0), 1.3, { Color = i % 2 == 0 and SNOW or RED })
	end
end

local function drift(pos: Vector3, size: Vector3)
	local p = part({ Size = size, Position = pos, Color = SNOW, Material = Enum.Material.Snow, CanCollide = false })
	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.Sphere
	mesh.Parent = p
end

local function eventBoard(pos: Vector3)
	local face = CFrame.lookAt(pos, Vector3.new(FACE_POINT.X, pos.Y, FACE_POINT.Z))
	local wood = Color3.fromRGB(95, 62, 40)
	for _, x in ipairs({ -5, 5 }) do
		part({ Size = Vector3.new(0.6, 7, 0.6), CFrame = face * CFrame.new(x, 3.5, 0.5), Color = wood, Material = Enum.Material.Wood })
	end
	local board = part({ Name = "EventBoard", Size = Vector3.new(12, 5, 0.5), CFrame = face * CFrame.new(0, 5, 0), Color = Color3.fromRGB(20, 45, 90) })
	part({ Size = Vector3.new(12.6, 0.6, 1.2), CFrame = face * CFrame.new(0, 7.7, 0), Color = SNOW, Material = Enum.Material.Snow })
	local sg = Instance.new("SurfaceGui")
	sg.Face = Enum.NormalId.Front
	sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	sg.PixelsPerStud = 40
	sg.LightInfluence = 0
	sg.Parent = board
	local layout = Instance.new("UIListLayout")
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.VerticalAlignment = Enum.VerticalAlignment.Center
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = sg
	for i, row in ipairs({
		{ "❄️ " .. Config.Event.name:upper(), 0.32, Color3.new(1, 1, 1) },
		{ ("Find %d hidden gifts every day!"):format(Config.Event.giftsPerDay), 0.24, Color3.fromRGB(255, 225, 120) },
		{ "Limited items in the SHOP  •  " .. Config.Event.endsText, 0.2, Color3.fromRGB(170, 220, 255) },
	}) do
		local l = Instance.new("TextLabel")
		l.LayoutOrder = i
		l.BackgroundTransparency = 1
		l.Size = UDim2.fromScale(0.94, row[2])
		l.Font = Enum.Font.FredokaOne
		l.TextScaled = true
		l.Text = row[1]
		l.TextColor3 = row[3]
		l.Parent = sg
	end
end

local function recolourHub(hub: Instance)
	local floor = hub:FindFirstChild("Floor")
	if floor and floor:IsA("BasePart") then
		floor.Material = Enum.Material.Snow
		floor.Color = Color3.fromRGB(140, 155, 205)
	end
	local water = hub:FindFirstChild("FountainWater")
	if water and water:IsA("BasePart") then
		water.Material = Enum.Material.Ice
		water.Color = Color3.fromRGB(175, 225, 255)
		water.Transparency = 0.1
	end
	-- the fountain jet turns into a burst of snow
	local jet = hub:FindFirstChild("FountainJet")
	local spray = jet and jet:FindFirstChildOfClass("ParticleEmitter")
	if spray then
		spray.Color = ColorSequence.new(Color3.new(1, 1, 1))
		spray.Acceleration = Vector3.new(0, -9, 0)
		spray.Speed = NumberRange.new(10, 15)
		spray.SpreadAngle = Vector2.new(30, 30)
		spray.Lifetime = NumberRange.new(2.5, 3.5)
	end
	for _, d in ipairs(hub:GetChildren()) do
		if d.Name == "TreeLeaves" and d:IsA("BasePart") then
			d.Color = d.Size.X > 7 and Color3.fromRGB(200, 222, 235) or SNOW
			d.Material = Enum.Material.Snow
		end
	end
	Lighting.OutdoorAmbient = Color3.fromRGB(115, 120, 165)
end

local function buildGift(id: string, pos: Vector3, color: Color3, parent: Instance)
	local model = Instance.new("Model")
	model.Name = id
	local yaw = CFrame.new(pos) * CFrame.Angles(0, math.rad(25), 0)
	local function piece(name: string, size: Vector3, offset: CFrame, c: Color3): Part
		return part({ Name = name, Size = size, CFrame = yaw * offset, Color = c, CanCollide = false, Parent = model })
	end
	local box = piece("Box", Vector3.new(3, 2.6, 3), CFrame.new(0, 1.3, 0), color)
	piece("Lid", Vector3.new(3.4, 0.6, 3.4), CFrame.new(0, 2.8, 0), color)
	piece("RibbonX", Vector3.new(3.5, 3.2, 0.6), CFrame.new(0, 1.6, 0), SNOW)
	piece("RibbonZ", Vector3.new(0.6, 3.2, 3.5), CFrame.new(0, 1.6, 0), SNOW)
	for _, side in ipairs({ -1, 1 }) do
		piece("Bow", Vector3.new(1.3, 0.8, 0.5), CFrame.new(side * 0.6, 3.5, 0) * CFrame.Angles(0, 0, math.rad(side * 25)), SNOW)
	end
	glow(box, color, 12, 2)
	local sparkle = Instance.new("ParticleEmitter")
	sparkle.Rate = 5
	sparkle.Speed = NumberRange.new(1, 2)
	sparkle.SpreadAngle = Vector2.new(60, 60)
	sparkle.Lifetime = NumberRange.new(1, 1.6)
	sparkle.Size = NumberSequence.new(0.5, 0)
	sparkle.LightEmission = 0.8
	sparkle.Color = ColorSequence.new(Color3.fromRGB(255, 240, 180))
	sparkle.Parent = box

	local trigger = part({ Name = "Trigger", Size = Vector3.new(6, 6, 6), Position = pos + Vector3.new(0, 3, 0), Transparency = 1, CanCollide = false, Parent = model })
	trigger.Touched:Connect(function(hit)
		local char = hit.Parent
		local plr = char and Players:GetPlayerFromCharacter(char)
		if plr then
			collect(plr, id)
		end
	end)
	model.Parent = parent
end

local function placeGifts(day: number)
	if giftsFolder then
		giftsFolder:Destroy()
	end
	local folder = Instance.new("Folder")
	folder.Name = "Gifts"
	local spots = table.clone(SPOTS)
	local rng = Random.new(day + 7)
	for i = 1, Config.Event.giftsPerDay do
		local pos = table.remove(spots, rng:NextInteger(1, #spots)) :: Vector3
		buildGift("g" .. i, pos, BULBS[(i - 1) % #BULBS + 1], folder)
	end
	folder.Parent = root
	giftsFolder = folder
end

function WinterWorld.Init(collectGift: (Player, string) -> ())
	collect = collectGift
	if not Config.EventActive(os.time()) then
		return
	end
	local hub = workspace:WaitForChild("Hub")
	root = Instance.new("Folder")
	root.Name = "Winter"
	root.Parent = hub

	recolourHub(hub)
	giantTree(Vector3.new(-66, 0, -78)) -- in the gap between two game wings
	snowman(Vector3.new(66, 0, -78), RED, 3.2) -- its giant partner on the other side
	snowman(Vector3.new(-53, 0, 53), Color3.fromRGB(70, 170, 90), 1)
	snowman(Vector3.new(53, 0, 53), Color3.fromRGB(60, 140, 255), 1)
	eventBoard(Vector3.new(-25, 0, 23))
	-- a gateway in front of the spawn (nothing behind it: the camera sits there)
	candyCane(Vector3.new(-11, 0, 38), 1)
	candyCane(Vector3.new(11, 0, 38), -1)
	local rng = Random.new(26)
	for i = 0, 9 do
		local x = -140 + i * 31
		drift(Vector3.new(x, 0, -147), Vector3.new(rng:NextInteger(26, 38), rng:NextInteger(6, 12), 10))
		drift(Vector3.new(x, 0, 147), Vector3.new(rng:NextInteger(26, 38), rng:NextInteger(5, 9), 10))
	end
	for i = 0, 8 do
		local z = -124 + i * 31
		drift(Vector3.new(-157, 0, z), Vector3.new(10, rng:NextInteger(5, 10), rng:NextInteger(26, 38)))
		drift(Vector3.new(157, 0, z), Vector3.new(10, rng:NextInteger(5, 10), rng:NextInteger(26, 38)))
	end

	-- New hiding places every UTC day. (After the event ends the gifts go away;
	-- the snow itself clears as old servers shut down.)
	task.spawn(function()
		local day = -1
		while Config.EventActive(os.time()) do
			local today = os.time() // 86400
			if today ~= day then
				day = today
				placeGifts(day)
			end
			task.wait(5)
		end
		if giftsFolder then
			giftsFolder:Destroy()
		end
	end)
end

return WinterWorld
