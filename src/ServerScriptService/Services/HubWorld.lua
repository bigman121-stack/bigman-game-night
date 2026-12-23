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

local SPAWN = CFrame.new(0, 4, 46)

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

local function surfaceText(target: BasePart, face: Enum.NormalId, lines, bg: Color3?, pixelsPerStud: number?)
	local sg = Instance.new("SurfaceGui")
	sg.Face = face
	sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	sg.PixelsPerStud = pixelsPerStud or 40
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
	part({ Name = "TreeLeaves", Shape = Enum.PartType.Ball, Size = Vector3.new(9, 9, 9), Position = pos + Vector3.new(0, 10, 0), Color = Color3.fromRGB(60, 170, 90), Material = Enum.Material.Grass })
	part({ Name = "TreeLeaves", Shape = Enum.PartType.Ball, Size = Vector3.new(6, 6, 6), Position = pos + Vector3.new(2, 13, 1), Color = Color3.fromRGB(80, 190, 100), Material = Enum.Material.Grass })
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
		atm.Glare = 0
		atm.Haze = 1
		atm.Parent = Lighting
		-- gentle bloom: thin neon accents glow a little, nothing floods the screen
		local bloom = Instance.new("BloomEffect")
		bloom.Intensity = 0.4
		bloom.Size = 20
		bloom.Threshold = 2
		bloom.Parent = Lighting
		local cc = Instance.new("ColorCorrectionEffect")
		cc.Saturation = 0.05
		cc.Contrast = 0.05
		cc.Parent = Lighting
	end
end

-- Plaza layout: the spawn sits in the open end of a horseshoe of game
-- portals, grouped into three themed wings, all within a short walk.
local PLAZA_CENTRE = Vector3.new(0, 0, 8) -- fountain
local RING_RADIUS = 50
local CATEGORIES = {
	{ name = "ACTION", icon = "⚡", color = Color3.fromRGB(235, 90, 70), angle = -72, games = { "deadeye", "hidegarden", "stackattack" } },
	{ name = "BOARD GAMES", icon = "🎲", color = Color3.fromRGB(70, 150, 235), angle = 0, games = { "ludo", "realty", "chess" } },
	{ name = "PARTY", icon = "🎉", color = Color3.fromRGB(190, 90, 220), angle = 72, games = { "colorcrash", "trivia", "manor" } },
}
local PORTAL_STEP = 23 -- degrees between portals in a wing

local function ringPoint(angleDeg: number, radius: number): Vector3
	local a = math.rad(angleDeg)
	return PLAZA_CENTRE + Vector3.new(math.sin(a) * radius, 0, -math.cos(a) * radius)
end

local lastSnap = {}

local function buildPortal(g, angleDeg: number)
	local pos = ringPoint(angleDeg, RING_RADIUS)
	-- each portal faces the fountain, so the whole ring looks inward at you
	local facing = CFrame.lookAt(pos, PLAZA_CENTRE)

	local model = Instance.new("Model")
	model.Name = "Portal_" .. g.id
	model.Parent = hub

	-- glowing pad (touch = join queue)
	local pad = part({
		Name = "Pad",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(1, 13, 13),
		CFrame = CFrame.new(pos + Vector3.new(0, 0.6, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		Color = g.color,
		Material = Enum.Material.Neon,
		Transparency = 0.2,
		Parent = model,
	})
	local ring = part({
		Name = "Ring",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.6, 15.5, 15.5),
		CFrame = CFrame.new(pos + Vector3.new(0, 0.4, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		Color = Color3.fromRGB(20, 16, 40),
		Parent = model,
	})
	-- arch: dark metal frame with a thin glowing strip in the game's colour
	local frameColor = Color3.fromRGB(38, 34, 56)
	local glow = g.color
	for _, side in ipairs({ -1, 1 }) do
		part({ Size = Vector3.new(2.2, 19, 2.2), CFrame = facing * CFrame.new(side * 7.6, 9.5, 4), Color = frameColor, Material = Enum.Material.Metal, Parent = model })
		part({ Size = Vector3.new(0.35, 17, 0.2), CFrame = facing * CFrame.new(side * 7.6, 9.5, 2.8), Color = glow, Material = Enum.Material.Neon, CanCollide = false, Parent = model })
		part({ Size = Vector3.new(3.2, 1, 3.2), CFrame = facing * CFrame.new(side * 7.6, 0.5, 4), Color = frameColor, Material = Enum.Material.Metal, Parent = model })
	end
	part({ Size = Vector3.new(17.4, 2.2, 2.2), CFrame = facing * CFrame.new(0, 19.6, 4), Color = frameColor, Material = Enum.Material.Metal, Parent = model })
	part({ Size = Vector3.new(14.6, 0.35, 0.2), CFrame = facing * CFrame.new(0, 19.6, 2.8), Color = glow, Material = Enum.Material.Neon, CanCollide = false, Parent = model })

	-- spinning floating icon
	local icon = part({ Name = "Icon", Size = Vector3.new(10, 10, 0.4), CFrame = facing * CFrame.new(0, 10.5, 4), Transparency = 1, CanCollide = false, Parent = model })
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
	local sign = part({ Name = "Sign", Size = Vector3.new(16, 8, 0.6), CFrame = facing * CFrame.new(0, 25, 4), Color = Color3.fromRGB(20, 16, 40), Parent = model })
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
	local facing = CFrame.lookAt(pos, Vector3.new(SPAWN.Position.X, pos.Y, SPAWN.Position.Z))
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

-- Lucky Spin: a pie-chart prize wheel (same design as the spin menu) on a
-- dark metal stand, facing the spawn so players see it head-on. The wheel
-- face is a SurfaceGui; ClientMain spins it locally (no network traffic).
local function buildSpinWheel(pos: Vector3)
	local UI = require(Shared:WaitForChild("UIKit"))
	local Monetization = require(Shared:WaitForChild("Monetization"))
	local model = Instance.new("Model")
	model.Name = "SpinWheel"
	model.Parent = hub
	-- -Z of `facing` points at the spawn, so "front" offsets are negative Z
	local facing = CFrame.lookAt(pos, Vector3.new(SPAWN.Position.X, pos.Y, SPAWN.Position.Z))
	local metal = Color3.fromRGB(45, 40, 60)
	local gold = Color3.fromRGB(235, 175, 45)
	local centre = facing * CFrame.new(0, 15, 0)

	-- stand: two angled legs + a hub axle
	for _, side in ipairs({ -1, 1 }) do
		part({ Size = Vector3.new(1.4, 16, 1.4), CFrame = facing * CFrame.new(side * 3.2, 7.5, 1.9) * CFrame.Angles(0, 0, math.rad(side * -12)), Color = metal, Material = Enum.Material.Metal, Parent = model })
	end
	part({ Size = Vector3.new(9, 0.8, 4), CFrame = facing * CFrame.new(0, 0.4, 1.9), Color = metal, Material = Enum.Material.Metal, Parent = model })

	-- gold rim behind the face
	part({
		Name = "Rim",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.8, 17.6, 17.6),
		CFrame = centre * CFrame.Angles(0, math.rad(90), 0),
		Color = gold,
		Material = Enum.Material.Metal,
		Reflectance = 0.15,
		Parent = model,
	})

	-- the faces (front toward spawn, back for anyone behind it)
	local function face(name: string, z: number, normal: Enum.NormalId)
		local p = part({ Name = name, Size = Vector3.new(17, 17, 0.1), CFrame = centre * CFrame.new(0, 0, z), Transparency = 1, CanCollide = false, Parent = model })
		local sg = Instance.new("SurfaceGui")
		sg.Name = "WheelGui"
		sg.Face = normal
		sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		sg.PixelsPerStud = 36
		sg.LightInfluence = 0.3
		sg.Parent = p
		UI.PieWheel(sg, UI.WheelSegments(Monetization.SpinPrizes), {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromScale(1, 1),
		})
	end
	face("FaceFront", -0.5, Enum.NormalId.Front)
	face("FaceBack", 0.5, Enum.NormalId.Back)

	-- pointer at the top of the wheel
	part({ Name = "Pointer", Size = Vector3.new(1.6, 2.4, 1.6), CFrame = centre * CFrame.new(0, 9.2, -0.2) * CFrame.Angles(0, 0, math.rad(45)), Color = gold, Material = Enum.Material.Metal, Parent = model })

	-- sign above, and a step in FRONT of the wheel with the prompt
	local sign = part({ Size = Vector3.new(13, 3, 0.5), CFrame = facing * CFrame.new(0, 26.5, 0), Color = Color3.fromRGB(30, 24, 50), Parent = model })
	surfaceText(sign, Enum.NormalId.Front, { { text = "LUCKY SPIN", h = 0.85, color = Color3.fromRGB(255, 215, 90) } }, Color3.fromRGB(30, 24, 50))
	surfaceText(sign, Enum.NormalId.Back, { { text = "LUCKY SPIN", h = 0.85, color = Color3.fromRGB(255, 215, 90) } }, Color3.fromRGB(30, 24, 50))
	local base = part({ Name = "SpinBase", Size = Vector3.new(12, 0.6, 6), CFrame = facing * CFrame.new(0, 0.3, -6), Color = Color3.fromRGB(60, 50, 90), Material = Enum.Material.SmoothPlastic, Parent = model })
	part({ Size = Vector3.new(12.4, 0.2, 6.4), CFrame = facing * CFrame.new(0, 0.05, -6), Color = gold, Material = Enum.Material.Neon, CanCollide = false, Parent = model })
	prompt(base, "Spin!", "Lucky Spin", "spin")
end

-- ===================================================================== VIP SKYBOX
-- A glass penthouse floating over the back of the plaza. Everyone can see
-- the VIPs up there (that's the point); only VIPs can ride the elevators up.
local SKYBOX_POS = Vector3.new(0, 44, -84) -- floor centre
local SKY_W, SKY_D, SKY_H = 46, 28, 14
local VIP_CHEST_COINS = 200
local VIP_CHEST_HOURS = 4

local services: any = {}

function HubWorld.SetServices(s)
	services = s
end

local function isVIP(player: Player): boolean
	local data = services.data
	return data ~= nil and data.HasPass(player, "VIP")
end

local function hubToast(player: Player, text: string, kind: string)
	Net.Get("HubEvent"):FireClient(player, "Toast", { text = text, kind = kind })
end

local function teleportTo(player: Player, cf: CFrame)
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		root.AssemblyLinearVelocity = Vector3.zero
		char:PivotTo(cf)
	end
end

local function insideSkybox(pos: Vector3): boolean
	local d = pos - SKYBOX_POS
	return math.abs(d.X) < SKY_W / 2 + 2 and math.abs(d.Z) < SKY_D / 2 + 2 and d.Y > -2 and d.Y < SKY_H + 10
end

local function buildSkybox()
	local room = Instance.new("Model")
	room.Name = "VIPSkybox"
	room.Parent = hub
	local gold = Color3.fromRGB(235, 175, 45)
	local dark = Color3.fromRGB(32, 26, 44)
	local glassTint = Color3.fromRGB(255, 220, 150)
	local p0 = SKYBOX_POS
	local hw, hd = SKY_W / 2, SKY_D / 2

	-- floor slab + gold trim underneath (seen from the plaza)
	part({ Name = "Floor", Size = Vector3.new(SKY_W, 1.2, SKY_D), Position = p0 + Vector3.new(0, -0.6, 0), Color = Color3.fromRGB(40, 30, 50), Material = Enum.Material.Marble, Parent = room })
	part({ Size = Vector3.new(SKY_W + 1, 0.8, SKY_D + 1), Position = p0 + Vector3.new(0, -1.6, 0), Color = gold, Material = Enum.Material.Metal, Reflectance = 0.15, Parent = room })
	-- carpet
	part({ Size = Vector3.new(10, 0.1, SKY_D - 4), Position = p0 + Vector3.new(0, 0.05, 0), Color = Color3.fromRGB(150, 25, 45), Material = Enum.Material.Fabric, CanCollide = false, Parent = room })

	-- gold support columns down to the ground
	for _, sx in ipairs({ -1, 1 }) do
		for _, sz in ipairs({ -1, 1 }) do
			local x, z = p0.X + sx * (hw - 1.5), p0.Z + sz * (hd - 1.5)
			part({ Size = Vector3.new(2.6, p0.Y - 1, 2.6), Position = Vector3.new(x, (p0.Y - 1) / 2, z), Color = gold, Material = Enum.Material.Metal, Reflectance = 0.1, Parent = room })
		end
	end

	-- glass walls (front + sides) so the plaza can see in; solid back wall
	local function glass(size: Vector3, offset: Vector3)
		part({ Size = size, Position = p0 + offset, Color = glassTint, Material = Enum.Material.Glass, Transparency = 0.6, Parent = room })
	end
	glass(Vector3.new(SKY_W, SKY_H, 0.4), Vector3.new(0, SKY_H / 2, hd))
	glass(Vector3.new(0.4, SKY_H, SKY_D), Vector3.new(-hw, SKY_H / 2, 0))
	glass(Vector3.new(0.4, SKY_H, SKY_D), Vector3.new(hw, SKY_H / 2, 0))
	part({ Size = Vector3.new(SKY_W, SKY_H, 1), Position = p0 + Vector3.new(0, SKY_H / 2, -hd), Color = dark, Parent = room })
	-- gold mullions on the glass
	for i = -2, 2 do
		part({ Size = Vector3.new(0.5, SKY_H, 0.6), Position = p0 + Vector3.new(i * (SKY_W / 5), SKY_H / 2, hd), Color = gold, Material = Enum.Material.Metal, Parent = room })
	end
	-- roof with a gold lip
	part({ Size = Vector3.new(SKY_W + 2, 1, SKY_D + 2), Position = p0 + Vector3.new(0, SKY_H + 0.5, 0), Color = dark, Parent = room })
	part({ Size = Vector3.new(SKY_W + 2.4, 0.6, SKY_D + 2.4), Position = p0 + Vector3.new(0, SKY_H + 1.2, 0), Color = gold, Material = Enum.Material.Metal, Parent = room })

	-- big sign on the front edge of the roof
	local signCF = CFrame.new(p0 + Vector3.new(0, SKY_H + 5, hd + 0.6))
	local sign = part({ Size = Vector3.new(30, 7, 0.6), CFrame = signCF * CFrame.Angles(0, math.rad(180), 0), Color = Color3.fromRGB(28, 20, 8), Parent = room })
	local signLines = {
		{ text = "👑 VIP SKYBOX", h = 0.62, color = Color3.fromRGB(255, 215, 90) },
		{ text = "2x COINS  •  BONUS CHEST  •  BEST VIEW", h = 0.26, font = Enum.Font.GothamBold, color = Color3.fromRGB(255, 240, 200) },
	}
	surfaceText(sign, Enum.NormalId.Front, signLines, Color3.fromRGB(28, 20, 8), 14)
	surfaceText(sign, Enum.NormalId.Back, signLines, Color3.fromRGB(28, 20, 8), 14)

	-- warm lighting + spotlights sweeping down onto the plaza
	for _, x in ipairs({ -14, 0, 14 }) do
		local lampPart = part({ Size = Vector3.new(1, 1, 1), Position = p0 + Vector3.new(x, SKY_H - 1, 0), Transparency = 1, CanCollide = false, Parent = room })
		local pl = Instance.new("PointLight")
		pl.Color = Color3.fromRGB(255, 200, 120)
		pl.Range = 22
		pl.Brightness = 1.4
		pl.Parent = lampPart
	end
	for _, x in ipairs({ -18, 18 }) do
		local beam = part({ Size = Vector3.new(1.4, 1.4, 1.4), Position = p0 + Vector3.new(x, -2.4, hd - 1), Color = gold, Material = Enum.Material.Neon, Parent = room })
		local sl = Instance.new("SpotLight")
		sl.Face = Enum.NormalId.Bottom
		sl.Angle = 35
		sl.Range = 60
		sl.Brightness = 3
		sl.Color = Color3.fromRGB(255, 210, 120)
		sl.Parent = beam
	end

	-- throne on a step at the back, facing the glass
	local throneBase = p0 + Vector3.new(0, 0, -hd + 4)
	part({ Size = Vector3.new(10, 1, 6), Position = throneBase + Vector3.new(0, 0.5, 0), Color = gold, Material = Enum.Material.Metal, Parent = room })
	local throne = Instance.new("Seat")
	throne.Name = "Throne"
	throne.Anchored = true
	throne.Size = Vector3.new(4, 1, 4)
	throne.CFrame = CFrame.new(throneBase + Vector3.new(0, 1.6, 0))
	throne.Color = Color3.fromRGB(150, 25, 45)
	throne.Material = Enum.Material.Fabric
	throne.TopSurface = Enum.SurfaceType.Smooth
	throne.Parent = room
	part({ Size = Vector3.new(5, 7, 1), Position = throneBase + Vector3.new(0, 5, -2.4), Color = gold, Material = Enum.Material.Metal, Parent = room })
	part({ Size = Vector3.new(4, 5.5, 0.4), Position = throneBase + Vector3.new(0, 4.8, -1.8), Color = Color3.fromRGB(150, 25, 45), Material = Enum.Material.Fabric, Parent = room })

	-- couches by the glass (real seats)
	for _, x in ipairs({ -15, 15 }) do
		local base = p0 + Vector3.new(x, 0, hd - 6)
		part({ Size = Vector3.new(9, 1.6, 3.6), Position = base + Vector3.new(0, 0.8, 0), Color = Color3.fromRGB(70, 40, 90), Material = Enum.Material.Fabric, Parent = room })
		part({ Size = Vector3.new(9, 3, 1), Position = base + Vector3.new(0, 2.2, -2.2), Color = Color3.fromRGB(70, 40, 90), Material = Enum.Material.Fabric, Parent = room })
		for _, sx in ipairs({ -2.5, 0, 2.5 }) do
			local seat = Instance.new("Seat")
			seat.Anchored = true
			seat.Transparency = 1
			seat.Size = Vector3.new(2, 0.4, 2)
			-- face the glass (+Z, out over the plaza)
			seat.CFrame = CFrame.lookAt(base + Vector3.new(sx, 1.8, 0), base + Vector3.new(sx, 1.8, 10))
			seat.Parent = room
		end
	end

	-- VIP bonus chest
	local chest = part({ Name = "VIPChest", Size = Vector3.new(5, 3.4, 3), Position = p0 + Vector3.new(-14, 1.7, -hd + 4), Color = gold, Material = Enum.Material.Metal, Reflectance = 0.2, Parent = room })
	part({ Size = Vector3.new(5.2, 0.6, 3.2), Position = chest.Position + Vector3.new(0, 0.6, 0), Color = Color3.fromRGB(120, 70, 20), Parent = room })
	local sparkle = Instance.new("ParticleEmitter")
	sparkle.Rate = 6
	sparkle.Lifetime = NumberRange.new(0.8, 1.4)
	sparkle.Speed = NumberRange.new(1, 3)
	sparkle.Size = NumberSequence.new(0.4, 0)
	sparkle.Color = ColorSequence.new(Color3.fromRGB(255, 230, 140))
	sparkle.LightEmission = 1
	sparkle.Parent = chest
	local cp = Instance.new("ProximityPrompt")
	cp.ActionText = "Open"
	cp.ObjectText = ("VIP Chest — %d coins every %dh"):format(VIP_CHEST_COINS, VIP_CHEST_HOURS)
	cp.HoldDuration = 0.4
	cp.MaxActivationDistance = 10
	cp.RequiresLineOfSight = false
	cp.Parent = chest
	cp.Triggered:Connect(function(player)
		if not isVIP(player) then
			Net.Get("HubEvent"):FireClient(player, "OpenPanel", { panel = "vip" })
			return
		end
		local data = services.data
		local p = data and data.Get(player)
		if not p then
			return
		end
		local now = os.time()
		local waitLeft = (p.vipChest or 0) + VIP_CHEST_HOURS * 3600 - now
		if waitLeft > 0 then
			hubToast(player, ("Chest refills in %dh %dm"):format(waitLeft // 3600, (waitLeft % 3600) // 60), "info")
			return
		end
		p.vipChest = now
		data.AddCoins(player, VIP_CHEST_COINS)
		data.Push(player)
		Net.Get("HubEvent"):FireClient(player, "Celebrate", { text = ("+%d VIP COINS!"):format(VIP_CHEST_COINS) })
	end)

	-- golden dance tiles
	local tiles = {}
	for ix = 0, 3 do
		for iz = 0, 3 do
			tiles[#tiles + 1] = part({
				Size = Vector3.new(3, 0.15, 3),
				Position = p0 + Vector3.new(10 + ix * 3, 0.08, -4 + iz * 3),
				Color = gold,
				Material = Enum.Material.Neon,
				CanCollide = false,
				Parent = room,
			})
		end
	end
	task.spawn(function()
		local palette = { Color3.fromRGB(235, 175, 45), Color3.fromRGB(180, 80, 255), Color3.fromRGB(255, 120, 160), Color3.fromRGB(255, 240, 200) }
		local t = 0
		while room.Parent do
			t += 1
			for i, tile in ipairs(tiles) do
				tile.Color = palette[((i + t) % #palette) + 1]
			end
			task.wait(0.6)
		end
	end)

	-- elevators: one either side, on the ground
	local downCF = CFrame.new(p0.X, 4, p0.Z + hd + 10)
	for _, sx in ipairs({ -1, 1 }) do
		local base = Vector3.new(p0.X + sx * (hw + 6), 0, p0.Z + hd - 4)
		part({ Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.6, 8, 8), CFrame = CFrame.new(base + Vector3.new(0, 0.3, 0)) * CFrame.Angles(0, 0, math.rad(90)), Color = gold, Material = Enum.Material.Metal, Parent = room })
		local tube = part({
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(p0.Y + 2, 7, 7),
			CFrame = CFrame.new(base + Vector3.new(0, (p0.Y + 2) / 2, 0)) * CFrame.Angles(0, 0, math.rad(90)),
			Color = glassTint,
			Material = Enum.Material.Glass,
			Transparency = 0.75,
			CanCollide = false,
			Parent = room,
		})
		local _ = tube
		local pad = part({ Name = "ElevatorPad", Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.3, 6, 6), CFrame = CFrame.new(base + Vector3.new(0, 0.7, 0)) * CFrame.Angles(0, 0, math.rad(90)), Color = gold, Material = Enum.Material.Neon, Parent = room })
		local label = part({ Size = Vector3.new(8, 2.4, 0.3), CFrame = CFrame.lookAt(base + Vector3.new(0, 10, 4), base + Vector3.new(0, 10, 20)), Color = Color3.fromRGB(28, 20, 8), Parent = room })
		surfaceText(label, Enum.NormalId.Front, { { text = "👑 VIP ELEVATOR", h = 0.8, color = Color3.fromRGB(255, 215, 90) } }, Color3.fromRGB(28, 20, 8), 20)
		local up = Instance.new("ProximityPrompt")
		up.ActionText = "Ride up"
		up.ObjectText = "VIP Skybox"
		up.HoldDuration = 0
		up.MaxActivationDistance = 10
		up.RequiresLineOfSight = false
		up.Parent = pad
		up.Triggered:Connect(function(player)
			if isVIP(player) then
				teleportTo(player, CFrame.new(p0 + Vector3.new(sx * (hw - 5), 4, hd - 4)))
			else
				hubToast(player, "VIP only — get VIP to ride up to the Skybox!", "info")
				Net.Get("HubEvent"):FireClient(player, "OpenPanel", { panel = "vip" })
			end
		end)
	end
	-- way down
	local exitPad = part({ Name = "ExitPad", Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.2, 5, 5), CFrame = CFrame.new(p0 + Vector3.new(14, 0.15, -hd + 4)) * CFrame.Angles(0, 0, math.rad(90)), Color = Color3.fromRGB(120, 200, 255), Material = Enum.Material.Neon, Parent = room })
	local down = Instance.new("ProximityPrompt")
	down.ActionText = "Go down"
	down.ObjectText = "Back to the plaza"
	down.HoldDuration = 0
	down.MaxActivationDistance = 8
	down.RequiresLineOfSight = false
	down.Parent = exitPad
	down.Triggered:Connect(function(player)
		teleportTo(player, downCF)
	end)

	-- anyone who sneaks in without VIP (e.g. jumping off the Sky Climb) is sent down
	task.spawn(function()
		while room.Parent do
			task.wait(1)
			for _, player in ipairs(Players:GetPlayers()) do
				local char = player.Character
				local root = char and char:FindFirstChild("HumanoidRootPart")
				if root and root:IsA("BasePart") and insideSkybox(root.Position) and not isVIP(player) then
					teleportTo(player, downCF)
					hubToast(player, "The Skybox is VIP only!", "info")
				end
			end
		end
	end)
end

-- Board by the spawn that sells VIP: what you get, and a prompt to buy.
local function buildVIPBoard(pos: Vector3)
	local facing = CFrame.lookAt(pos, Vector3.new(SPAWN.Position.X, pos.Y, SPAWN.Position.Z))
	local gold = Color3.fromRGB(235, 175, 45)
	local metal = Color3.fromRGB(38, 34, 56)
	local board = part({ Name = "VIPBoard", Size = Vector3.new(18, 22, 1), CFrame = facing * CFrame.new(0, 13, 0), Color = Color3.fromRGB(28, 20, 8) })
	surfaceText(board, Enum.NormalId.Front, {
		{ text = "👑 BECOME VIP", h = 0.14, color = Color3.fromRGB(255, 215, 90) },
		{ text = "2x coins from every match", h = 0.08, font = Enum.Font.GothamBold },
		{ text = "2x daily rewards", h = 0.08, font = Enum.Font.GothamBold },
		{ text = "Skybox + 200-coin chest every 4h", h = 0.08, font = Enum.Font.GothamBold },
		{ text = "Gold name + crown over your head", h = 0.08, font = Enum.Font.GothamBold },
		{ text = "Exclusive Neon card back", h = 0.08, font = Enum.Font.GothamBold },
		{ text = "Look up — VIPs are watching!", h = 0.08, color = Color3.fromRGB(255, 200, 120) },
	}, Color3.fromRGB(28, 20, 8), 20)
	for _, b in ipairs({
		{ Vector3.new(19, 0.8, 1.4), Vector3.new(0, 11.4, 0) },
		{ Vector3.new(19, 0.8, 1.4), Vector3.new(0, -11.4, 0) },
		{ Vector3.new(0.8, 23.6, 1.4), Vector3.new(9.4, 0, 0) },
		{ Vector3.new(0.8, 23.6, 1.4), Vector3.new(-9.4, 0, 0) },
	}) do
		part({ Size = b[1], CFrame = facing * CFrame.new(0, 13, 0) * CFrame.new(b[2]), Color = gold, Material = Enum.Material.Metal })
	end
	part({ Size = Vector3.new(2, 2, 2), CFrame = facing * CFrame.new(0, 1, 0), Color = metal, Material = Enum.Material.Metal })
	local step = part({ Name = "VIPStep", Size = Vector3.new(12, 0.5, 6), CFrame = facing * CFrame.new(0, 0.25, -5), Color = gold, Material = Enum.Material.Metal })
	prompt(step, "Get VIP", "VIP Pass", "vip")
end

-- Quick Play: one pad right in front of the spawn that drops you into the
-- busiest queue (or a short game that is new to them when nobody is queued).
local function buildQuickPlay(pos: Vector3)
	local green = Color3.fromRGB(60, 200, 120)
	part({ Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.5, 12, 12), CFrame = CFrame.new(pos + Vector3.new(0, 0.25, 0)) * CFrame.Angles(0, 0, math.rad(90)), Color = Color3.fromRGB(25, 20, 45) })
	local pad = part({ Name = "QuickPlay", Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.6, 10, 10), CFrame = CFrame.new(pos + Vector3.new(0, 0.35, 0)) * CFrame.Angles(0, 0, math.rad(90)), Color = green, Material = Enum.Material.Neon })
	TweenService:Create(pad, TweenInfo.new(1, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { Transparency = 0.4 }):Play()
	-- Text painted flat on the pad itself, so it always sits dead centre
	-- (a floating label drifted off the pad at high camera angles).
	-- On a Top-face SurfaceGui the text's "up" points along the part's -Z,
	-- so facing the part away from the spawn makes it read from the spawn.
	local away = Vector3.new(pos.X, pos.Y, pos.Z) + (pos - SPAWN.Position) * Vector3.new(1, 0, 1)
	local face = part({
		Name = "QuickPlayLabel",
		Size = Vector3.new(9, 0.05, 9),
		-- (the -90 degree turn: a Top-face GUI's "up" is the part's -X side)
		CFrame = CFrame.lookAt(pos + Vector3.new(0, 0.7, 0), away + Vector3.new(0, 0.7, 0)) * CFrame.Angles(0, math.rad(-90), 0),
		Transparency = 1,
		CanCollide = false,
		CanTouch = false,
	})
	local sg = Instance.new("SurfaceGui")
	sg.Face = Enum.NormalId.Top
	sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	sg.PixelsPerStud = 20
	sg.LightInfluence = 0
	sg.Parent = face
	local function flat(text: string, y: number, h: number, font: Enum.Font, color: Color3)
		local l = Instance.new("TextLabel")
		l.BackgroundTransparency = 1
		l.AnchorPoint = Vector2.new(0.5, 0)
		l.Position = UDim2.fromScale(0.5, y)
		l.Size = UDim2.fromScale(0.9, h)
		l.Text = text
		l.Font = font
		l.TextScaled = true
		l.TextColor3 = color
		l.Parent = sg
		local s = Instance.new("UIStroke")
		s.Thickness = 2
		s.Parent = l
	end
	flat("QUICK", 0.2, 0.26, Enum.Font.FredokaOne, Color3.new(1, 1, 1))
	flat("PLAY", 0.46, 0.26, Enum.Font.FredokaOne, Color3.new(1, 1, 1))
	flat("joins the busiest game", 0.74, 0.1, Enum.Font.GothamBold, Color3.fromRGB(20, 60, 35))

	local debounce = {}
	pad.Touched:Connect(function(hit)
		local char = hit.Parent
		local plr = char and Players:GetPlayerFromCharacter(char)
		if not plr or debounce[plr] or not onJoinQueue then
			return
		end
		debounce[plr] = true
		task.delay(3, function()
			debounce[plr] = nil
		end)
		onJoinQueue(plr, "quick") -- MatchService.QuickPlay picks the game
	end)
end

-- Category wing: coloured floor under its three portals + a big banner behind.
local function buildCategory(cat)
	local dark = Color3.fromRGB(28, 24, 48)
	for k = 1, #cat.games do
		local angle = cat.angle + (k - 2) * PORTAL_STEP
		local pos = ringPoint(angle, RING_RADIUS)
		part({
			Size = Vector3.new(19.8, 0.12, 26),
			CFrame = CFrame.lookAt(pos, PLAZA_CENTRE) * CFrame.new(0, 0.06, 1),
			Color = cat.color:Lerp(dark, 0.72),
			CanCollide = false,
		})
	end
	local bpos = ringPoint(cat.angle, RING_RADIUS + 14)
	local facing = CFrame.lookAt(bpos, PLAZA_CENTRE)
	local metal = Color3.fromRGB(38, 34, 56)
	local banner = part({ Size = Vector3.new(30, 6, 0.8), CFrame = facing * CFrame.new(0, 36, 0), Color = cat.color:Lerp(dark, 0.55) })
	surfaceText(banner, Enum.NormalId.Front, { { text = cat.icon .. "  " .. cat.name, h = 0.8, color = Color3.new(1, 1, 1) } }, cat.color:Lerp(dark, 0.55), 14)
	part({ Size = Vector3.new(30.6, 0.35, 0.2), CFrame = facing * CFrame.new(0, 32.9, -0.5), Color = cat.color, Material = Enum.Material.Neon, CanCollide = false })
	for _, x in ipairs({ -14, 14 }) do
		part({ Size = Vector3.new(1.6, 39, 1.6), CFrame = facing * CFrame.new(x, 19.5, 0.9), Color = metal, Material = Enum.Material.Metal })
	end
end

local function buildLeaderboard(pos: Vector3)
	local facing = CFrame.lookAt(pos, Vector3.new(SPAWN.Position.X, pos.Y, SPAWN.Position.Z))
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
	lastSnap = snap
	-- the busiest queue gets a HOT tag so people pile in together
	local hotId, hotCount = nil, 0
	for id, q in pairs(snap) do
		if q.count > hotCount and q.count < q.max then
			hotId, hotCount = id, q.count
		end
	end
	for id, info in pairs(portalSigns) do
		local q = snap[id]
		if q then
			info.count.Text = (id == hotId and "🔥 HOT  •  %d / %d in queue" or "%d / %d in queue"):format(q.count, q.max)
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
		part({ Size = Vector3.new(0.4, 0.1, 300), Position = Vector3.new(x, 0.05, 0), Color = Color3.fromRGB(70, 52, 140), Material = Enum.Material.Neon, CanCollide = false })
	end
	for z = -140, 140, 30 do
		part({ Size = Vector3.new(320, 0.1, 0.4), Position = Vector3.new(0, 0.05, z), Color = Color3.fromRGB(120, 48, 110), Material = Enum.Material.Neon, CanCollide = false })
	end
	-- boundary walls (invisible) + low neon rail
	for _, w in ipairs({
		{ Vector3.new(0, 20, -150), Vector3.new(320, 40, 2) },
		{ Vector3.new(0, 20, 150), Vector3.new(320, 40, 2) },
		{ Vector3.new(-160, 20, 0), Vector3.new(2, 40, 300) },
		{ Vector3.new(160, 20, 0), Vector3.new(2, 40, 300) },
	}) do
		part({ Size = w[2], Position = w[1], Transparency = 1 })
		part({ Size = Vector3.new(w[2].X, 1, w[2].Z), Position = Vector3.new(w[1].X, 1.5, w[1].Z), Color = Color3.fromRGB(40, 140, 175), Material = Enum.Material.Neon })
	end

	-- spawn
	local spawn = Instance.new("SpawnLocation")
	spawn.Name = "HubSpawn"
	spawn.Anchored = true
	spawn.Size = Vector3.new(16, 1, 16)
	spawn.Position = SPAWN.Position - Vector3.new(0, 3.5, 0)
	spawn.Color = Color3.fromRGB(72, 62, 112)
	spawn.Material = Enum.Material.SmoothPlastic
	spawn.Transparency = 0
	spawn.Duration = 0
	spawn.Parent = hub

	-- title arch over the spawn
	-- (low PixelsPerStud: TextScaled caps at 100px, so a dense canvas made
	-- the lettering tiny on such a big board)
	local titleCF = CFrame.new(0, 32, 95) * CFrame.Angles(0, math.rad(180), 0)
	local frameMetal = Color3.fromRGB(38, 34, 56)
	local titleGold = Color3.fromRGB(235, 175, 45)
	local title = part({ Size = Vector3.new(54, 10, 1), CFrame = titleCF, Color = Color3.fromRGB(22, 18, 42) })
	local titleLines = {
		{ text = Config.GameName:upper(), h = 0.62, color = Color3.fromRGB(255, 215, 90) },
		{ text = "PICK A PORTAL  •  PLAY WITH FRIENDS", h = 0.22, font = Enum.Font.GothamBold, color = Color3.fromRGB(200, 190, 235) },
	}
	surfaceText(title, Enum.NormalId.Front, titleLines, Color3.fromRGB(22, 18, 42), 12)
	surfaceText(title, Enum.NormalId.Back, titleLines, Color3.fromRGB(22, 18, 42), 12)
	-- gold frame around the board
	for _, b in ipairs({
		{ Vector3.new(56, 1, 1.4), Vector3.new(0, 5.5, 0) },
		{ Vector3.new(56, 1, 1.4), Vector3.new(0, -5.5, 0) },
		{ Vector3.new(1, 12, 1.4), Vector3.new(27.5, 0, 0) },
		{ Vector3.new(1, 12, 1.4), Vector3.new(-27.5, 0, 0) },
	}) do
		part({ Size = b[1], CFrame = titleCF * CFrame.new(b[2]), Color = titleGold, Material = Enum.Material.Metal, Reflectance = 0.1 })
	end
	-- two posts holding it up
	for _, x in ipairs({ -29.5, 29.5 }) do
		part({ Size = Vector3.new(2.4, 38, 2.4), CFrame = CFrame.new(x, 19, 95), Color = frameMetal, Material = Enum.Material.Metal })
		part({ Size = Vector3.new(3.6, 1.2, 3.6), CFrame = CFrame.new(x, 0.6, 95), Color = frameMetal, Material = Enum.Material.Metal })
	end

	-- central fountain
	part({ Shape = Enum.PartType.Cylinder, Size = Vector3.new(2, 30, 30), CFrame = CFrame.new(0, 1, 8) * CFrame.Angles(0, 0, math.rad(90)), Color = Color3.fromRGB(80, 70, 120), Material = Enum.Material.Slate })
	local water = part({ Name = "FountainWater", Shape = Enum.PartType.Cylinder, Size = Vector3.new(1, 26, 26), CFrame = CFrame.new(0, 1.6, 8) * CFrame.Angles(0, 0, math.rad(90)), Color = Color3.fromRGB(60, 180, 255), Material = Enum.Material.Glass, Transparency = 0.3 })
	local jet = part({ Name = "FountainJet", Size = Vector3.new(2, 2, 2), Position = Vector3.new(0, 3, 8), Transparency = 1, CanCollide = false })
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
	for _, cat in ipairs(CATEGORIES) do
		buildCategory(cat)
		for k, id in ipairs(cat.games) do
			local g = Config.GetGame(id)
			if g then
				buildPortal(g, cat.angle + (k - 2) * PORTAL_STEP)
			end
		end
	end
	-- any game not placed in a wing (newly added) goes at the far ends
	local extras = { 118, -118, 141, -141 }
	local nextExtra = 1
	for _, g in ipairs(Config.Games) do
		if not portalSigns[g.id] and extras[nextExtra] then
			buildPortal(g, extras[nextExtra])
			nextExtra += 1
		end
	end
	buildQuickPlay(Vector3.new(SPAWN.Position.X, 0, SPAWN.Position.Z - 15))

	-- stalls on the sides
	buildStall("ShopStall", Vector3.new(-34, 0, 70), Color3.fromRGB(46, 204, 113), "SHOP", "Skins • Trails • Titles", "shop", "Browse")
	buildStall("RobuxStall", Vector3.new(34, 0, 70), Color3.fromRGB(0, 170, 255), "COIN BANK", "Coin packs & passes", "robux", "Open")
	buildStall("DailyStall", Vector3.new(-13, 0, 80), Color3.fromRGB(255, 120, 40), "REWARDS", "Quests • Gifts • Levels", "daily", "Open")
	buildSpinWheel(Vector3.new(14, 0, 82))
	buildSkybox()
	buildLeaderboard(Vector3.new(-66, 0, 32))
	buildVIPBoard(Vector3.new(66, 0, 32))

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
