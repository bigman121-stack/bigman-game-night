-- Builds the hub plaza from code: neon floor, a queue portal per game in an
-- arc, live queue signs, shop / lucky spin / daily reward / Robux stalls,
-- a VIP lounge and a leaderboard wall.

local Players = game:GetService("Players")
local Lighting = game:GetService("Lighting")
local TweenService = game:GetService("TweenService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Net = require(Shared:WaitForChild("Net"))

local HubWorld = {}

local hub: Folder
local portalSigns = {} -- gameId -> {count: TextLabel, status: TextLabel, ring: BasePart}
local leaderboardList: Frame? = nil
local onJoinQueue: ((Player, string) -> ())? = nil

local SPAWN = CFrame.new(0, 4, 60)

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
	p.Parent = props.Parent or hub
	return p
end

local function surfaceText(target: BasePart, face: Enum.NormalId, lines, bg: Color3?)
	local sg = Instance.new("SurfaceGui")
	sg.Face = face
	sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	sg.PixelsPerStud = 40
	sg.LightInfluence = 0
	sg.Parent = target
	local frame = Instance.new("Frame")
	frame.Size = UDim2.fromScale(1, 1)
	frame.BackgroundColor3 = bg or Color3.fromRGB(20, 16, 40)
	frame.BackgroundTransparency = bg and 0 or 0.1
	frame.Parent = sg
	local layout = Instance.new("UIListLayout")
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.VerticalAlignment = Enum.VerticalAlignment.Center
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = frame
	local labels = {}
	for i, line in ipairs(lines) do
		local l = Instance.new("TextLabel")
		l.LayoutOrder = i
		l.BackgroundTransparency = 1
		l.Size = UDim2.fromScale(0.95, line.h or 0.25)
		l.Text = line.text
		l.TextScaled = true
		l.Font = line.font or Enum.Font.FredokaOne
		l.TextColor3 = line.color or Color3.new(1, 1, 1)
		local s = Instance.new("UIStroke")
		s.Thickness = 3
		s.Parent = l
		l.Parent = frame
		labels[i] = l
	end
	return labels, frame
end

local function prompt(target: BasePart, action: string, objectText: string, panel: string)
	local pp = Instance.new("ProximityPrompt")
	pp.ActionText = action
	pp.ObjectText = objectText
	pp.HoldDuration = 0
	pp.MaxActivationDistance = 14
	pp.RequiresLineOfSight = false
	pp.Parent = target
	pp.Triggered:Connect(function(player)
		Net.Get("HubEvent"):FireClient(player, "OpenPanel", { panel = panel })
	end)
	return pp
end

local function lamp(pos: Vector3, color: Color3)
	part({ Size = Vector3.new(1, 14, 1), Position = pos + Vector3.new(0, 7, 0), Color = Color3.fromRGB(40, 40, 50), Material = Enum.Material.Metal })
	local bulb = part({ Shape = Enum.PartType.Ball, Size = Vector3.new(3, 3, 3), Position = pos + Vector3.new(0, 15, 0), Color = color, Material = Enum.Material.Neon })
	local light = Instance.new("PointLight")
	light.Color = color
	light.Range = 24
	light.Brightness = 2
	light.Parent = bulb
end

local function tree(pos: Vector3)
	part({ Shape = Enum.PartType.Cylinder, Size = Vector3.new(8, 2, 2), CFrame = CFrame.new(pos + Vector3.new(0, 4, 0)) * CFrame.Angles(0, 0, math.rad(90)), Color = Color3.fromRGB(90, 60, 40), Material = Enum.Material.Wood })
	part({ Shape = Enum.PartType.Ball, Size = Vector3.new(9, 9, 9), Position = pos + Vector3.new(0, 10, 0), Color = Color3.fromRGB(60, 170, 90), Material = Enum.Material.Grass })
	part({ Shape = Enum.PartType.Ball, Size = Vector3.new(6, 6, 6), Position = pos + Vector3.new(2, 13, 1), Color = Color3.fromRGB(80, 190, 100), Material = Enum.Material.Grass })
end

local function setupLighting()
	Lighting.ClockTime = 19.6
	Lighting.Brightness = 2
	Lighting.Ambient = Color3.fromRGB(70, 60, 100)
	Lighting.OutdoorAmbient = Color3.fromRGB(110, 100, 150)
	Lighting.EnvironmentDiffuseScale = 0.5
	Lighting.EnvironmentSpecularScale = 0.5
	if not Lighting:FindFirstChild("HubAtmosphere") then
		local atm = Instance.new("Atmosphere")
		atm.Name = "HubAtmosphere"
		atm.Density = 0.25
		atm.Color = Color3.fromRGB(190, 150, 255)
		atm.Decay = Color3.fromRGB(90, 60, 140)
		atm.Glare = 0.3
		atm.Haze = 1.5
		atm.Parent = Lighting
		local bloom = Instance.new("BloomEffect")
		bloom.Intensity = 0.6
		bloom.Size = 30
		bloom.Threshold = 1.6
		bloom.Parent = Lighting
		local cc = Instance.new("ColorCorrectionEffect")
		cc.Saturation = 0.15
		cc.Contrast = 0.05
		cc.Parent = Lighting
	end
end

local function buildPortal(g, index: number, total: number)
	-- arc in front of spawn, facing it
	local spread = math.rad(150)
	local angle = -spread / 2 + spread * ((index - 1) / math.max(1, total - 1))
	local radius = 70
	local pos = Vector3.new(math.sin(angle) * radius, 0, -math.cos(angle) * radius + 10)
	local facing = CFrame.lookAt(pos, Vector3.new(0, 0, 60) * Vector3.new(1, 0, 1))

	local model = Instance.new("Model")
	model.Name = "Portal_" .. g.id
	model.Parent = hub

	-- glowing pad (touch = join queue)
	local pad = part({
		Name = "Pad",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(1, 16, 16),
		CFrame = CFrame.new(pos + Vector3.new(0, 0.6, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		Color = g.color,
		Material = Enum.Material.Neon,
		Transparency = 0.2,
		Parent = model,
	})
	local ring = part({
		Name = "Ring",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.6, 19, 19),
		CFrame = CFrame.new(pos + Vector3.new(0, 0.4, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		Color = Color3.fromRGB(20, 16, 40),
		Parent = model,
	})
	-- arch
	local archColor = g.color:Lerp(Color3.new(1, 1, 1), 0.2)
	for _, side in ipairs({ -1, 1 }) do
		part({ Size = Vector3.new(2, 20, 2), CFrame = facing * CFrame.new(side * 9, 10, 4), Color = archColor, Material = Enum.Material.Neon, Parent = model })
	end
	part({ Size = Vector3.new(20, 2, 2), CFrame = facing * CFrame.new(0, 21, 4), Color = archColor, Material = Enum.Material.Neon, Parent = model })

	-- spinning floating icon
	local icon = part({ Name = "Icon", Size = Vector3.new(6, 6, 0.4), CFrame = facing * CFrame.new(0, 11, 4), Transparency = 1, CanCollide = false, Parent = model })
	local labels = surfaceText(icon, Enum.NormalId.Back, { { text = g.icon, h = 1 } })
	labels[1].Parent.BackgroundTransparency = 1
	surfaceText(icon, Enum.NormalId.Front, { { text = g.icon, h = 1 } })[1].Parent.BackgroundTransparency = 1
	task.spawn(function()
		local base = icon.CFrame
		local t = 0
		while icon.Parent do
			t += task.wait(1 / 20)
			icon.CFrame = base * CFrame.new(0, math.sin(t * 2) * 0.8, 0) * CFrame.Angles(0, t * 1.5, 0)
		end
	end)

	-- sign board behind
	local sign = part({ Name = "Sign", Size = Vector3.new(18, 9, 0.6), CFrame = facing * CFrame.new(0, 27.5, 4), Color = Color3.fromRGB(20, 16, 40), Parent = model })
	local signLabels = surfaceText(sign, Enum.NormalId.Front, {
		{ text = g.name, h = 0.32, color = g.color:Lerp(Color3.new(1, 1, 1), 0.35) },
		{ text = g.tagline, h = 0.2, font = Enum.Font.GothamBold },
		{ text = "0 / " .. g.maxPlayers .. " in queue", h = 0.2, color = Color3.fromRGB(255, 230, 120) },
		{ text = "Step on the pad to play!", h = 0.18, font = Enum.Font.GothamBold, color = Color3.fromRGB(180, 255, 200) },
	})
	local light = Instance.new("PointLight")
	light.Color = g.color
	light.Range = 30
	light.Brightness = 3
	light.Parent = pad

	local debounce = {}
	pad.Touched:Connect(function(hit)
		local char = hit.Parent
		local plr = char and Players:GetPlayerFromCharacter(char)
		if not plr or debounce[plr] then
			return
		end
		debounce[plr] = true
		task.delay(2, function()
			debounce[plr] = nil
		end)
		if onJoinQueue then
			onJoinQueue(plr, g.id)
		end
	end)

	portalSigns[g.id] = { count = signLabels[3], status = signLabels[4], pad = pad, def = g }

	-- pulse
	TweenService:Create(pad, TweenInfo.new(1.2, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { Transparency = 0.55 }):Play()
	return ring
end

local function buildStall(name: string, pos: Vector3, color: Color3, title: string, sub: string, panel: string, action: string)
	local facing = CFrame.lookAt(pos, Vector3.new(0, pos.Y, 60))
	local counter = part({ Name = name, Size = Vector3.new(14, 4, 5), CFrame = facing * CFrame.new(0, 2, 0), Color = Color3.fromRGB(60, 45, 90), Material = Enum.Material.WoodPlanks })
	for _, side in ipairs({ -1, 1 }) do
		part({ Size = Vector3.new(1, 12, 1), CFrame = facing * CFrame.new(side * 6.5, 6, 2), Color = Color3.fromRGB(40, 30, 60) })
	end
	-- striped awning
	for i = 0, 6 do
		part({
			Size = Vector3.new(2, 0.5, 7),
			CFrame = facing * CFrame.new(-6 + i * 2, 12.2, 0.5) * CFrame.Angles(math.rad(-12), 0, 0),
			Color = i % 2 == 0 and color or Color3.new(1, 1, 1),
		})
	end
	local sign = part({ Size = Vector3.new(14, 4, 0.5), CFrame = facing * CFrame.new(0, 15, 2.5), Color = color })
	surfaceText(sign, Enum.NormalId.Front, { { text = title, h = 0.6 }, { text = sub, h = 0.3, font = Enum.Font.GothamBold } }, color)
	local light = Instance.new("PointLight")
	light.Color = color
	light.Range = 20
	light.Parent = sign
	prompt(counter, action, title, panel)
	return counter
end

local function buildSpinWheel(pos: Vector3)
	local facing = CFrame.lookAt(pos, Vector3.new(0, pos.Y, 60))
	part({ Size = Vector3.new(2, 14, 2), CFrame = facing * CFrame.new(0, 7, 0), Color = Color3.fromRGB(40, 30, 60) })
	local wheel = part({
		Name = "SpinWheel",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(1, 16, 16),
		CFrame = facing * CFrame.new(0, 14, -1.5) * CFrame.Angles(0, math.rad(90), 0),
		Color = Color3.fromRGB(255, 200, 40),
		Material = Enum.Material.Neon,
	})
	local colors = { Color3.fromRGB(239, 68, 68), Color3.fromRGB(59, 130, 246), Color3.fromRGB(34, 197, 94), Color3.fromRGB(168, 85, 247) }
	for i = 1, 8 do
		local a = (i / 8) * math.pi * 2
		local spoke = part({
			Size = Vector3.new(0.4, 7, 2.4),
			CFrame = wheel.CFrame * CFrame.Angles(a, 0, 0) * CFrame.new(-0.6, 3.5, 0),
			Color = colors[(i % 4) + 1],
			Material = Enum.Material.Neon,
			CanCollide = false,
		})
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = wheel
		weld.Part1 = spoke
		weld.Parent = spoke
		spoke.Anchored = false
	end
	task.spawn(function()
		local base = wheel.CFrame
		local t = 0
		while wheel.Parent do
			t += task.wait(1 / 20)
			wheel.CFrame = base * CFrame.Angles(t * 0.8, 0, 0)
		end
	end)
	local base = part({ Name = "SpinBase", Size = Vector3.new(10, 1, 6), CFrame = facing * CFrame.new(0, 0.5, 3), Color = Color3.fromRGB(255, 200, 40), Material = Enum.Material.Neon })
	local sign = part({ Size = Vector3.new(12, 3, 0.5), CFrame = facing * CFrame.new(0, 24, -1.5), Color = Color3.fromRGB(255, 200, 40) })
	surfaceText(sign, Enum.NormalId.Front, { { text = "LUCKY SPIN", h = 0.9 } }, Color3.fromRGB(230, 90, 20))
	prompt(base, "Spin!", "Lucky Spin", "spin")
end

local function buildVIP(pos: Vector3)
	local room = Instance.new("Model")
	room.Name = "VIPLounge"
	room.Parent = hub
	local gold = Color3.fromRGB(255, 200, 40)
	part({ Name = "Floor", Size = Vector3.new(40, 1, 30), Position = pos + Vector3.new(0, 0.5, 0), Color = Color3.fromRGB(30, 20, 10), Material = Enum.Material.Marble, Parent = room })
	part({ Size = Vector3.new(40, 16, 1), Position = pos + Vector3.new(0, 8, -15), Color = Color3.fromRGB(60, 40, 15), Parent = room })
	part({ Size = Vector3.new(1, 16, 30), Position = pos + Vector3.new(-20, 8, 0), Color = Color3.fromRGB(60, 40, 15), Parent = room })
	part({ Size = Vector3.new(1, 16, 30), Position = pos + Vector3.new(20, 8, 0), Color = Color3.fromRGB(60, 40, 15), Parent = room })
	part({ Size = Vector3.new(15, 16, 1), Position = pos + Vector3.new(-12.5, 8, 15), Color = Color3.fromRGB(60, 40, 15), Parent = room })
	part({ Size = Vector3.new(15, 16, 1), Position = pos + Vector3.new(12.5, 8, 15), Color = Color3.fromRGB(60, 40, 15), Parent = room })
	part({ Size = Vector3.new(40, 1, 30), Position = pos + Vector3.new(0, 16.5, 0), Color = Color3.fromRGB(60, 40, 15), Parent = room })
	-- the door: VIP clients make it non-collidable locally (ClientMain)
	local door = part({
		Name = "VIPDoor",
		Size = Vector3.new(10, 14, 1),
		Position = pos + Vector3.new(0, 7.5, 15),
		Color = gold,
		Material = Enum.Material.ForceField,
		Transparency = 0.3,
		Parent = room,
	})
	local sign = part({ Size = Vector3.new(14, 3, 0.5), Position = pos + Vector3.new(0, 19, 15.5), Color = gold, Parent = room })
	surfaceText(sign, Enum.NormalId.Front, { { text = "👑 VIP LOUNGE", h = 0.9 } }, Color3.fromRGB(40, 25, 5))
	surfaceText(sign, Enum.NormalId.Back, { { text = "👑 VIP LOUNGE", h = 0.9 } }, Color3.fromRGB(40, 25, 5))
	-- lounge goodies: golden fountain, couches, a free bonus chest
	part({ Shape = Enum.PartType.Cylinder, Size = Vector3.new(2, 10, 10), CFrame = CFrame.new(pos + Vector3.new(0, 1.5, -4)) * CFrame.Angles(0, 0, math.rad(90)), Color = gold, Material = Enum.Material.Neon, Parent = room })
	for _, x in ipairs({ -13, 13 }) do
		part({ Size = Vector3.new(8, 2, 4), Position = pos + Vector3.new(x, 2, -10), Color = Color3.fromRGB(120, 20, 40), Material = Enum.Material.Fabric, Parent = room })
		part({ Size = Vector3.new(8, 4, 1), Position = pos + Vector3.new(x, 4, -12), Color = Color3.fromRGB(120, 20, 40), Material = Enum.Material.Fabric, Parent = room })
	end
	local light = Instance.new("PointLight")
	light.Color = gold
	light.Range = 40
	light.Brightness = 2
	light.Parent = sign
	local chest = part({ Name = "VIPChest", Size = Vector3.new(5, 4, 3), Position = pos + Vector3.new(0, 3, -12), Color = gold, Material = Enum.Material.Neon, Parent = room })
	prompt(chest, "Open", "VIP Daily Bonus", "daily")
	prompt(door, "Get VIP", "VIP Lounge", "vip")
end

local function buildLeaderboard(pos: Vector3)
	local facing = CFrame.lookAt(pos, Vector3.new(0, pos.Y, 60))
	local board = part({ Name = "Leaderboard", Size = Vector3.new(22, 28, 1), CFrame = facing * CFrame.new(0, 15, 0), Color = Color3.fromRGB(20, 16, 40) })
	local labels, frame = surfaceText(board, Enum.NormalId.Front, { { text = "🏆 TOP WINNERS", h = 0.1, color = Color3.fromRGB(255, 210, 60) } })
	local list = Instance.new("Frame")
	list.LayoutOrder = 2
	list.BackgroundTransparency = 1
	list.Size = UDim2.fromScale(0.92, 0.85)
	list.Parent = frame
	local l = Instance.new("UIListLayout")
	l.Padding = UDim.new(0, 4)
	l.SortOrder = Enum.SortOrder.LayoutOrder
	l.Parent = list
	leaderboardList = list
	local _ = labels
end

function HubWorld.UpdateLeaderboard(top)
	local list = leaderboardList
	if not list then
		return
	end
	for _, c in ipairs(list:GetChildren()) do
		if c:IsA("TextLabel") then
			c:Destroy()
		end
	end
	for i, entry in ipairs(top) do
		if i > 10 then
			break
		end
		local t = Instance.new("TextLabel")
		t.LayoutOrder = i
		t.Size = UDim2.new(1, 0, 0.09, 0)
		t.BackgroundTransparency = 1
		t.TextScaled = true
		t.Font = Enum.Font.FredokaOne
		t.TextXAlignment = Enum.TextXAlignment.Left
		local medal = i == 1 and "🥇" or i == 2 and "🥈" or i == 3 and "🥉" or ("#" .. i)
		t.Text = ("%s  %s — %d wins"):format(medal, entry.name, entry.wins)
		t.TextColor3 = Color3.new(1, 1, 1)
		local s = Instance.new("UIStroke")
		s.Thickness = 2
		s.Parent = t
		t.Parent = list
	end
end

function HubWorld.UpdatePortals(snap)
	for id, info in pairs(portalSigns) do
		local q = snap[id]
		if q then
			info.count.Text = ("%d / %d in queue"):format(q.count, q.max)
			if q.countdown and q.countdown >= 0 then
				info.status.Text = ("Starting in %d... (bots fill empty seats)"):format(q.countdown)
				info.status.TextColor3 = Color3.fromRGB(255, 120, 120)
			else
				info.status.Text = "Step on the pad to play!"
				info.status.TextColor3 = Color3.fromRGB(180, 255, 200)
			end
		end
	end
end

function HubWorld.SpawnCFrame(): CFrame
	return SPAWN * CFrame.new(math.random(-8, 8), 0, math.random(-4, 4))
end

function HubWorld.Build(joinQueue: (Player, string) -> ())
	onJoinQueue = joinQueue
	local old = workspace:FindFirstChild("Hub")
	if old then
		old:Destroy()
	end
	hub = Instance.new("Folder")
	hub.Name = "Hub"
	hub.Parent = workspace

	setupLighting()

	-- floor: checker of dark tiles with neon seams
	part({ Name = "Floor", Size = Vector3.new(320, 2, 300), Position = Vector3.new(0, -1, 0), Color = Color3.fromRGB(36, 30, 60), Material = Enum.Material.SmoothPlastic })
	for x = -150, 150, 30 do
		part({ Size = Vector3.new(0.4, 0.1, 300), Position = Vector3.new(x, 0.05, 0), Color = Color3.fromRGB(120, 80, 255), Material = Enum.Material.Neon, CanCollide = false })
	end
	for z = -140, 140, 30 do
		part({ Size = Vector3.new(320, 0.1, 0.4), Position = Vector3.new(0, 0.05, z), Color = Color3.fromRGB(255, 80, 200), Material = Enum.Material.Neon, CanCollide = false })
	end
	-- boundary walls (invisible) + low neon rail
	for _, w in ipairs({
		{ Vector3.new(0, 20, -150), Vector3.new(320, 40, 2) },
		{ Vector3.new(0, 20, 150), Vector3.new(320, 40, 2) },
		{ Vector3.new(-160, 20, 0), Vector3.new(2, 40, 300) },
		{ Vector3.new(160, 20, 0), Vector3.new(2, 40, 300) },
	}) do
		part({ Size = w[2], Position = w[1], Transparency = 1 })
		part({ Size = Vector3.new(w[2].X, 1, w[2].Z), Position = Vector3.new(w[1].X, 1.5, w[1].Z), Color = Color3.fromRGB(0, 220, 255), Material = Enum.Material.Neon })
	end

	-- spawn
	local spawn = Instance.new("SpawnLocation")
	spawn.Name = "HubSpawn"
	spawn.Anchored = true
	spawn.Size = Vector3.new(16, 1, 16)
	spawn.Position = SPAWN.Position - Vector3.new(0, 3.5, 0)
	spawn.Color = Color3.fromRGB(255, 255, 255)
	spawn.Material = Enum.Material.Neon
	spawn.Transparency = 0.4
	spawn.Duration = 0
	spawn.Parent = hub

	-- title arch over the spawn
	local title = part({ Size = Vector3.new(60, 10, 1), CFrame = CFrame.new(0, 34, 95) * CFrame.Angles(0, math.rad(180), 0), Color = Color3.fromRGB(20, 16, 40) })
	surfaceText(title, Enum.NormalId.Front, { { text = "🎮 " .. Config.GameName:upper() .. " 🎮", h = 0.7, color = Color3.fromRGB(255, 220, 80) } })
	surfaceText(title, Enum.NormalId.Back, { { text = "🎮 " .. Config.GameName:upper() .. " 🎮", h = 0.7, color = Color3.fromRGB(255, 220, 80) } })

	-- central fountain
	part({ Shape = Enum.PartType.Cylinder, Size = Vector3.new(2, 30, 30), CFrame = CFrame.new(0, 1, 20) * CFrame.Angles(0, 0, math.rad(90)), Color = Color3.fromRGB(80, 70, 120), Material = Enum.Material.Slate })
	local water = part({ Shape = Enum.PartType.Cylinder, Size = Vector3.new(1, 26, 26), CFrame = CFrame.new(0, 1.6, 20) * CFrame.Angles(0, 0, math.rad(90)), Color = Color3.fromRGB(60, 180, 255), Material = Enum.Material.Glass, Transparency = 0.3 })
	local jet = part({ Size = Vector3.new(2, 2, 2), Position = Vector3.new(0, 3, 20), Transparency = 1, CanCollide = false })
	local pe = Instance.new("ParticleEmitter")
	pe.Rate = 60
	pe.Speed = NumberRange.new(18, 24)
	pe.SpreadAngle = Vector2.new(12, 12)
	pe.Lifetime = NumberRange.new(1.2, 1.6)
	pe.Acceleration = Vector3.new(0, -30, 0)
	pe.Size = NumberSequence.new(0.8, 0.2)
	pe.Color = ColorSequence.new(Color3.fromRGB(150, 220, 255))
	pe.LightEmission = 0.6
	pe.Parent = jet
	local _ = water

	-- portals
	for i, g in ipairs(Config.Games) do
		buildPortal(g, i, #Config.Games)
	end

	-- stalls on the sides
	buildStall("ShopStall", Vector3.new(-95, 0, 50), Color3.fromRGB(46, 204, 113), "SHOP", "Skins • Trails • Titles", "shop", "Browse")
	buildStall("RobuxStall", Vector3.new(95, 0, 50), Color3.fromRGB(0, 170, 255), "COIN BANK", "Coin packs & passes", "robux", "Open")
	buildStall("DailyStall", Vector3.new(-95, 0, 95), Color3.fromRGB(255, 120, 40), "DAILY REWARD", "Come back every day!", "daily", "Claim")
	buildSpinWheel(Vector3.new(95, 0, 95))
	buildVIP(Vector3.new(-125, 0, -60))
	buildLeaderboard(Vector3.new(125, 0, -60))

	-- decoration
	for _, x in ipairs({ -140, -60, 60, 140 }) do
		lamp(Vector3.new(x, 0, 130), Color3.fromRGB(255, 120, 220))
		lamp(Vector3.new(x, 0, -120), Color3.fromRGB(120, 200, 255))
	end
	for _, p in ipairs({ Vector3.new(-40, 0, 110), Vector3.new(40, 0, 110), Vector3.new(-140, 0, 20), Vector3.new(140, 0, 20) }) do
		tree(p)
	end

	-- leaderboard refresher is driven by ShopService cache
end

function HubWorld.StartLeaderboardLoop(getTop: () -> any)
	task.spawn(function()
		task.wait(5)
		while true do
			local ok, top = pcall(getTop)
			if ok and top then
				HubWorld.UpdateLeaderboard(top)
			end
			task.wait(60)
		end
	end)
end

return HubWorld
