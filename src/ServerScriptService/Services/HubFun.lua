-- Fun extras for the hub lobby: spinning coins, Sky Climb obby, launch pads,
-- dance floor + disco ball, ball pit, fireworks show, speed strips.
-- Everything is built from Parts in code. Call HubFun.Build(hubFolder, dataService).

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Debris = game:GetService("Debris")

local Net = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Net"))

local HubFun = {}

local COIN_VALUE = 5
local COIN_RESPAWN = 45
local COIN_HOURLY_CAP = 150
local CHEST_REWARD = 50
local CHEST_COOLDOWN = 30 * 60
local FIREWORK_INTERVAL = 180

local root: Folder
local data: any

local coinEarned: { [Player]: { n: number, resetAt: number, warned: boolean } } = {}
local chestLast: { [Player]: number } = {}
local padLast: { [Player]: number } = {}
local speedToken: { [Player]: number } = {}

local NEON_COLORS = {
	Color3.fromRGB(255, 70, 160),
	Color3.fromRGB(70, 220, 255),
	Color3.fromRGB(120, 255, 120),
	Color3.fromRGB(255, 220, 60),
	Color3.fromRGB(180, 100, 255),
	Color3.fromRGB(255, 130, 50),
}

local function mk(className: string, props, parent: Instance?)
	local inst = Instance.new(className)
	for k, v in pairs(props) do
		(inst :: any)[k] = v
	end
	inst.Parent = parent or root
	return inst
end

local function part(props, parent: Instance?): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Material = Enum.Material.SmoothPlastic
	for k, v in pairs(props) do
		(p :: any)[k] = v
	end
	p.Parent = parent or root
	return p
end

local function toast(player: Player, text: string, kind: string)
	Net.Get("HubEvent"):FireClient(player, "Toast", { text = text, kind = kind })
end

local function playerFromHit(hit: BasePart): Player?
	local model = hit.Parent
	if not model then
		return nil
	end
	return Players:GetPlayerFromCharacter(model)
end

local function signBoard(pos: Vector3, size: Vector3, text: string, color: Color3, face: Enum.NormalId)
	local p = part({
		Name = "FunSign",
		Size = size,
		Position = pos,
		Color = Color3.fromRGB(20, 16, 40),
	})
	local sg = mk("SurfaceGui", {
		Face = face,
		SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud,
		PixelsPerStud = 40,
		LightInfluence = 0,
	}, p)
	local l = mk("TextLabel", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Text = text,
		TextScaled = true,
		Font = Enum.Font.FredokaOne,
		TextColor3 = color,
	}, sg)
	mk("UIStroke", { Thickness = 3 }, l)
	return p
end

-- ===== 1. Floating coins =====
local COIN_SPOTS = {
	Vector2.new(-35, 45), Vector2.new(35, 45), Vector2.new(-60, 75), Vector2.new(60, 75),
	Vector2.new(-45, 80), Vector2.new(45, 80), Vector2.new(-20, 120), Vector2.new(20, 120),
	Vector2.new(0, 135), Vector2.new(-100, 120), Vector2.new(100, 120), Vector2.new(-75, 20),
	Vector2.new(75, 20), Vector2.new(-100, 25), Vector2.new(100, 25), Vector2.new(-90, -30),
	Vector2.new(90, -30), Vector2.new(-85, -100), Vector2.new(85, -100), Vector2.new(-60, -135),
	Vector2.new(60, -135), Vector2.new(-40, -95), Vector2.new(40, -95), Vector2.new(-125, 35),
	Vector2.new(125, 35), Vector2.new(0, 75), Vector2.new(-150, 100), Vector2.new(150, 100),
}

local function capRecord(player: Player)
	local rec = coinEarned[player]
	if not rec or os.time() >= rec.resetAt then
		rec = { n = 0, resetAt = os.time() + 3600, warned = false }
		coinEarned[player] = rec
	end
	return rec
end

local function buildCoins()
	local folder = mk("Folder", { Name = "Coins" })
	local coins = {}
	for i, spot in ipairs(COIN_SPOTS) do
		local base = Vector3.new(spot.X, 3.6, spot.Y)
		local p = part({
			Name = "HubCoin",
			Shape = Enum.PartType.Cylinder,
			-- a real-looking coin: small, metallic gold, soft glow
			Size = Vector3.new(0.45, 2.6, 2.6),
			Color = Color3.fromRGB(255, 190, 45),
			Material = Enum.Material.Metal,
			Reflectance = 0.2,
			CanCollide = false,
			CFrame = CFrame.new(base),
		}, folder)
		mk("PointLight", { Color = Color3.fromRGB(255, 210, 80), Range = 7, Brightness = 0.8 }, p)
		local sparkle = mk("ParticleEmitter", {
			Enabled = false,
			Rate = 0,
			Lifetime = NumberRange.new(0.5, 1),
			Speed = NumberRange.new(10, 22),
			SpreadAngle = Vector2.new(180, 180),
			LightEmission = 1,
			Color = ColorSequence.new(Color3.fromRGB(255, 230, 100)),
			Size = NumberSequence.new(0.7, 0),
		}, p)
		local coin = { part = p, base = base, phase = i * 0.7, hidden = false }
		coins[#coins + 1] = coin

		p.Touched:Connect(function(hit)
			if coin.hidden then
				return
			end
			local player = playerFromHit(hit)
			if not player or not data.Get(player) then
				return
			end
			local rec = capRecord(player)
			if rec.n + COIN_VALUE > COIN_HOURLY_CAP then
				if not rec.warned then
					rec.warned = true
					toast(player, "Coin cap reached — play a match for more!", "info")
				end
				return
			end
			rec.n += COIN_VALUE
			coin.hidden = true
			p.Transparency = 1
			p.CanTouch = false
			local light = p:FindFirstChildOfClass("PointLight")
			if light then
				light.Enabled = false
			end
			sparkle:Emit(18)
			data.AddCoins(player, COIN_VALUE)
			if HubFun.OnCoin then
				HubFun.OnCoin(player) -- daily quest progress
			end
			data.Push(player)
			task.delay(COIN_RESPAWN, function()
				if p.Parent then
					coin.hidden = false
					p.Transparency = 0
					p.CanTouch = true
					if light then
						light.Enabled = true
					end
				end
			end)
		end)
	end

	task.spawn(function()
		while folder.Parent do
			local t = os.clock()
			for _, c in ipairs(coins) do
				if not c.hidden then
					local y = c.base.Y + math.sin(t * 2 + c.phase) * 0.6
					c.part.CFrame = CFrame.new(c.base.X, y, c.base.Z) * CFrame.Angles(0, t * 2.5 + c.phase, 0)
				end
			end
			task.wait(1 / 30)
		end
	end)
end

-- ===== 2. Sky Climb parkour tower =====
local function buildSkyClimb()
	local folder = mk("Folder", { Name = "SkyClimb" })
	local cx, cz = 0, -118
	local radius = 14
	local steps = 26
	local stepAngle = 0.75
	local rise = 3.1
	local lastPos = Vector3.zero

	-- central glowing pole
	part({
		Name = "SkyPole",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(96, 2, 2),
		CFrame = CFrame.new(cx, 48, cz) * CFrame.Angles(0, 0, math.pi / 2),
		Color = Color3.fromRGB(80, 40, 160),
		Material = Enum.Material.Neon,
		CanCollide = false,
	}, folder)

	local movers = { [8] = true, [14] = true, [20] = true }
	for i = 0, steps - 1 do
		local a = i * stepAngle
		local pos = Vector3.new(cx + math.cos(a) * radius, 2 + i * rise, cz + math.sin(a) * radius)
		lastPos = pos
		local col = NEON_COLORS[(i % #NEON_COLORS) + 1]
		local p = part({
			Name = "SkyPlatform",
			Size = Vector3.new(8, 1, 8),
			CFrame = CFrame.new(pos) * CFrame.Angles(0, -a, 0),
			Color = col,
			Material = Enum.Material.Neon,
		}, folder)
		if movers[i] then
			-- slide sideways along the tangent and back
			local tangent = Vector3.new(-math.sin(a), 0, math.cos(a))
			local goal = p.CFrame + tangent * 6
			p.CFrame = p.CFrame - tangent * 6
			local tw = TweenService:Create(
				p,
				TweenInfo.new(2.5, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
				{ CFrame = goal }
			)
			tw:Play()
		end
	end

	-- summit platform + chest
	local topPos = lastPos + Vector3.new(0, 3, 0)
	part({
		Name = "SkySummit",
		Size = Vector3.new(14, 1, 14),
		Position = topPos,
		Color = Color3.fromRGB(255, 215, 80),
		Material = Enum.Material.Neon,
	}, folder)
	local chest = part({
		Name = "SkyChest",
		Size = Vector3.new(4, 3, 3),
		Position = topPos + Vector3.new(0, 2.5, 0),
		Color = Color3.fromRGB(255, 190, 30),
		Material = Enum.Material.Neon,
		CanCollide = false,
	}, folder)
	mk("PointLight", { Color = Color3.fromRGB(255, 210, 80), Range = 30, Brightness = 3 }, chest)
	mk("ParticleEmitter", {
		Rate = 20,
		Lifetime = NumberRange.new(1, 2),
		Speed = NumberRange.new(4, 9),
		SpreadAngle = Vector2.new(180, 180),
		LightEmission = 1,
		Color = ColorSequence.new(Color3.fromRGB(255, 230, 100)),
		Size = NumberSequence.new(0.8, 0),
	}, chest)

	chest.Touched:Connect(function(hit)
		local player = playerFromHit(hit)
		if not player or not data.Get(player) then
			return
		end
		local now = os.time()
		local last = chestLast[player]
		if last and now - last < CHEST_COOLDOWN then
			local mins = math.ceil((CHEST_COOLDOWN - (now - last)) / 60)
			-- avoid spamming the same toast while standing on the chest
			local key = player.UserId
			local lastWarn = (chest:GetAttribute("w" .. key) :: number?) or 0
			if now - lastWarn >= 5 then
				chest:SetAttribute("w" .. key, now)
				toast(player, "Sky Climb chest recharging — " .. mins .. " min left", "info")
			end
			return
		end
		chestLast[player] = now
		data.AddCoins(player, CHEST_REWARD)
		data.Push(player)
		toast(player, "Sky Climb complete! +" .. CHEST_REWARD .. " coins", "good")
		Net.Get("HubEvent"):FireClient(player, "Celebrate", { text = "SKY CLIMB COMPLETE!" })
	end)

	-- base sign (faces +Z toward the portals/spawn)
	signBoard(
		Vector3.new(cx, 6, cz + radius + 12),
		Vector3.new(26, 6, 1),
		"SKY CLIMB — reach the top for 50 coins!",
		Color3.fromRGB(255, 215, 80),
		Enum.NormalId.Back
	)
end

-- ===== 3. Launch pads =====
local function buildLaunchPads()
	local folder = mk("Folder", { Name = "LaunchPads" })
	local spots = { Vector3.new(-72, 0, 120), Vector3.new(-52, 0, 122), Vector3.new(72, 0, 120), Vector3.new(52, 0, 122) }
	for _, spot in ipairs(spots) do
		local dir = (Vector3.new(0, 0, 45) - spot) * Vector3.new(1, 0, 1)
		dir = dir.Unit
		local look = CFrame.lookAt(Vector3.new(spot.X, 0.5, spot.Z), Vector3.new(spot.X, 0.5, spot.Z) + dir)
		local pad = part({
			Name = "LaunchPad",
			Size = Vector3.new(9, 1, 9),
			CFrame = look,
			Color = Color3.fromRGB(255, 70, 160),
			Material = Enum.Material.Neon,
		}, folder)
		-- arrow: shaft + two angled head bars (pointing along -Z of the pad)
		part({
			Size = Vector3.new(1.2, 0.2, 5),
			CFrame = look * CFrame.new(0, 0.6, 0.5),
			Color = Color3.new(1, 1, 1),
			Material = Enum.Material.Neon,
			CanCollide = false,
		}, folder)
		part({
			Size = Vector3.new(1.2, 0.2, 3.5),
			CFrame = look * CFrame.new(-1.1, 0.6, -2.2) * CFrame.Angles(0, math.rad(45), 0),
			Color = Color3.new(1, 1, 1),
			Material = Enum.Material.Neon,
			CanCollide = false,
		}, folder)
		part({
			Size = Vector3.new(1.2, 0.2, 3.5),
			CFrame = look * CFrame.new(1.1, 0.6, -2.2) * CFrame.Angles(0, math.rad(-45), 0),
			Color = Color3.new(1, 1, 1),
			Material = Enum.Material.Neon,
			CanCollide = false,
		}, folder)
		mk("ParticleEmitter", {
			Rate = 18,
			Lifetime = NumberRange.new(0.8, 1.4),
			Speed = NumberRange.new(6, 12),
			EmissionDirection = Enum.NormalId.Top,
			SpreadAngle = Vector2.new(25, 25),
			LightEmission = 1,
			Color = ColorSequence.new(Color3.fromRGB(255, 120, 200), Color3.fromRGB(120, 220, 255)),
			Size = NumberSequence.new(0.8, 0),
		}, pad)
		mk("PointLight", { Color = Color3.fromRGB(255, 70, 160), Range = 16, Brightness = 2 }, pad)

		pad.Touched:Connect(function(hit)
			local player = playerFromHit(hit)
			if not player then
				return
			end
			local now = os.clock()
			if padLast[player] and now - padLast[player] < 1.2 then
				return
			end
			local hrp = hit.Parent and hit.Parent:FindFirstChild("HumanoidRootPart")
			if not hrp or not hrp:IsA("BasePart") then
				return
			end
			padLast[player] = now
			-- The client owns its character's physics, so setting velocity from
			-- the server is often ignored. A short-lived LinearVelocity
			-- constraint replicates to the client and is applied there.
			local att = hrp:FindFirstChild("RootAttachment") or hrp:FindFirstChildOfClass("Attachment")
			if not att then
				att = Instance.new("Attachment")
				att.Parent = hrp
			end
			local lv = Instance.new("LinearVelocity")
			lv.Attachment0 = att :: Attachment
			lv.RelativeTo = Enum.ActuatorRelativeTo.World
			lv.MaxForce = 1e6
			lv.VectorVelocity = Vector3.new(dir.X * 55, 100, dir.Z * 55)
			lv.Parent = hrp
			hrp.AssemblyLinearVelocity = lv.VectorVelocity
			task.delay(0.25, function()
				lv:Destroy()
			end)
		end)
	end
	signBoard(
		Vector3.new(0, 4, 138),
		Vector3.new(22, 5, 1),
		"LAUNCH PADS!",
		Color3.fromRGB(255, 120, 200),
		Enum.NormalId.Front
	)
end

-- ===== 4. Dance floor + disco ball =====
local function buildDanceFloor()
	local folder = mk("Folder", { Name = "DanceFloor" })
	local cx, cz = -128, 0
	local n, size = 10, 3
	local tiles = {}
	for ix = 1, n do
		tiles[ix] = {}
		for iz = 1, n do
			tiles[ix][iz] = part({
				Name = "DanceTile",
				Size = Vector3.new(size - 0.1, 0.4, size - 0.1),
				Position = Vector3.new(cx + (ix - (n + 1) / 2) * size, 0.2, cz + (iz - (n + 1) / 2) * size),
				Material = Enum.Material.Neon,
				Color = Color3.new(1, 1, 1),
			}, folder)
		end
	end

	local ball = part({
		Name = "DiscoBall",
		Shape = Enum.PartType.Ball,
		Size = Vector3.new(6, 6, 6),
		Position = Vector3.new(cx, 24, cz),
		Color = Color3.fromRGB(200, 200, 215),
		Material = Enum.Material.Metal,
		Reflectance = 0.6,
		CanCollide = false,
	}, folder)
	mk("Part", {
		Name = "DiscoString",
		Anchored = true,
		CanCollide = false,
		Size = Vector3.new(0.3, 12, 0.3),
		Position = Vector3.new(cx, 33, cz),
		Color = Color3.fromRGB(180, 180, 190),
	}, folder)
	-- mirror facets that make the spin visible
	for i = 1, 28 do
		local a = i * 2.399963 -- golden angle
		local y = 1 - (i - 0.5) / 14
		if y > 1 then
			y = 1
		end
		local r = math.sqrt(math.max(0, 1 - y * y))
		local dirv = Vector3.new(math.cos(a) * r, y, math.sin(a) * r)
		local f = part({
			Name = "Facet",
			Size = Vector3.new(1.1, 1.1, 0.25),
			CFrame = CFrame.lookAt(ball.Position + dirv * 3, ball.Position + dirv * 6),
			Color = NEON_COLORS[(i % #NEON_COLORS) + 1],
			Material = Enum.Material.Neon,
			CanCollide = false,
			Massless = true,
		}, folder)
		local w = Instance.new("WeldConstraint")
		w.Part0 = ball
		w.Part1 = f
		w.Parent = f
	end
	local spots = {}
	for i = 1, 4 do
		local s = mk("SpotLight", {
			Face = Enum.NormalId.Bottom,
			Angle = 90,
			Range = 40,
			Brightness = 4,
			Color = NEON_COLORS[i],
		}, ball)
		spots[i] = s
	end

	signBoard(
		Vector3.new(cx, 5, cz + 20),
		Vector3.new(22, 5, 1),
		"DANCE FLOOR",
		Color3.fromRGB(255, 80, 200),
		Enum.NormalId.Back
	)

	-- spin the ball
	task.spawn(function()
		local angle = 0
		while folder.Parent do
			angle += 0.04
			ball.CFrame = CFrame.new(cx, 24, cz) * CFrame.Angles(0.3, angle, 0)
			task.wait(1 / 30)
		end
	end)

	-- colour patterns, every 0.5 s
	task.spawn(function()
		local step = 0
		while folder.Parent do
			step += 1
			local pattern = math.floor(step / 16) % 3
			for ix = 1, n do
				for iz = 1, n do
					local h
					if pattern == 0 then
						h = ((ix + iz) / (2 * n) + step * 0.06) % 1 -- diagonal rainbow wave
					elseif pattern == 1 then
						local dx, dz = ix - 5.5, iz - 5.5
						h = (math.sqrt(dx * dx + dz * dz) / 8 - step * 0.07) % 1 -- ripples
					else
						h = ((ix + iz + step) % 2 == 0) and ((step * 0.05) % 1) or ((step * 0.05 + 0.5) % 1) -- checker
					end
					tiles[ix][iz].Color = Color3.fromHSV(h, 1, 1)
				end
			end
			for i, s in ipairs(spots) do
				s.Color = Color3.fromHSV((step * 0.08 + i * 0.25) % 1, 1, 1)
			end
			task.wait(0.5)
		end
	end)
end

-- ===== 5. Ball pit =====
local function buildBallPit()
	local folder = mk("Folder", { Name = "BallPit" })
	local cx, cz = 128, 0
	local half = 12
	local wallCol = Color3.fromRGB(60, 40, 120)
	local function wall(pos: Vector3, size: Vector3)
		part({ Name = "PitWall", Size = size, Position = pos, Color = wallCol, Material = Enum.Material.Neon }, folder)
	end
	wall(Vector3.new(cx, 1.5, cz - half), Vector3.new(half * 2 + 1, 3, 1))
	wall(Vector3.new(cx, 1.5, cz + half), Vector3.new(half * 2 + 1, 3, 1))
	wall(Vector3.new(cx - half, 1.5, cz), Vector3.new(1, 3, half * 2 + 1))
	wall(Vector3.new(cx + half, 1.5, cz), Vector3.new(1, 3, half * 2 + 1))

	local rng = Random.new(77)
	local balls = {}
	for i = 1, 80 do
		local col, row, layer = (i - 1) % 8, math.floor((i - 1) / 8) % 5, math.floor((i - 1) / 40)
		local b = Instance.new("Part")
		b.Name = "PitBall"
		b.Shape = Enum.PartType.Ball
		b.Size = Vector3.new(2.5, 2.5, 2.5)
		b.Material = Enum.Material.SmoothPlastic
		b.Color = Color3.fromHSV(rng:NextNumber(), 0.8, 1)
		b.TopSurface = Enum.SurfaceType.Smooth
		b.BottomSurface = Enum.SurfaceType.Smooth
		b.CustomPhysicalProperties = PhysicalProperties.new(0.4, 0.6, 0.4, 1, 1)
		b.Anchored = false
		b.Position = Vector3.new(
			cx - half + 2.5 + col * 2.9 + rng:NextNumber(-0.3, 0.3),
			2 + layer * 3 + row * 0.5,
			cz - half + 3 + row * 4.4 + rng:NextNumber(-0.3, 0.3)
		)
		b.Parent = folder
		balls[#balls + 1] = b
	end

	signBoard(
		Vector3.new(cx, 5, cz + 20),
		Vector3.new(22, 5, 1),
		"BALL PIT",
		Color3.fromRGB(120, 255, 160),
		Enum.NormalId.Back
	)

	-- keep stray balls inside the pit
	task.spawn(function()
		while folder.Parent do
			task.wait(10)
			for _, b in ipairs(balls) do
				if b.Parent then
					local p = b.Position
					if math.abs(p.X - cx) > half or math.abs(p.Z - cz) > half or p.Y < -5 then
						b.AssemblyLinearVelocity = Vector3.zero
						b.CFrame = CFrame.new(cx + rng:NextNumber(-8, 8), 6, cz + rng:NextNumber(-8, 8))
					end
				end
			end
		end
	end)
end

-- ===== 6. Fireworks =====
local function hubPlayers()
	local list = {}
	for _, p in ipairs(Players:GetPlayers()) do
		local ch = p.Character
		local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
		if hrp and hrp:IsA("BasePart") and math.abs(hrp.Position.Z) < 500 then
			list[#list + 1] = p
		end
	end
	return list
end

local function launchRocket(base: Vector3, color: Color3)
	local top = base + Vector3.new(0, 70 + math.random() * 25, 0)
	local rocket = part({
		Name = "Rocket",
		Size = Vector3.new(0.7, 2.5, 0.7),
		Position = base,
		Color = color,
		Material = Enum.Material.Neon,
		CanCollide = false,
		CanTouch = false,
	})
	mk("ParticleEmitter", {
		Rate = 80,
		Lifetime = NumberRange.new(0.3, 0.6),
		Speed = NumberRange.new(1, 3),
		LightEmission = 1,
		Color = ColorSequence.new(Color3.fromRGB(255, 220, 140), color),
		Size = NumberSequence.new(0.8, 0),
	}, rocket)
	local flightTime = 1.6 + math.random() * 0.5
	TweenService:Create(rocket, TweenInfo.new(flightTime, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Position = top }):Play()
	task.delay(flightTime, function()
		rocket:Destroy()
		local burst = part({
			Name = "Burst",
			Size = Vector3.new(1, 1, 1),
			Position = top,
			Transparency = 1,
			CanCollide = false,
			CanTouch = false,
		})
		local e = mk("ParticleEmitter", {
			Enabled = false,
			Rate = 0,
			Lifetime = NumberRange.new(1.2, 1.9),
			Speed = NumberRange.new(30, 55),
			Drag = 1.5,
			Acceleration = Vector3.new(0, -12, 0),
			SpreadAngle = Vector2.new(180, 180),
			LightEmission = 1,
			Color = ColorSequence.new(color, Color3.new(1, 1, 1)),
			Size = NumberSequence.new(1.6, 0),
		}, burst)
		local flash = mk("PointLight", { Color = color, Range = 60, Brightness = 5 }, burst)
		e:Emit(110)
		TweenService:Create(flash, TweenInfo.new(1.2), { Brightness = 0 }):Play()
		Debris:AddItem(burst, 3)
	end)
end

local function fireworkShow()
	for _, p in ipairs(hubPlayers()) do
		toast(p, "Fireworks show! Look up!", "info")
	end
	for i = 1, 12 do
		local a = (i / 12) * math.pi * 2
		local base = Vector3.new(math.cos(a) * 135, 1, math.sin(a) * 125)
		local color = Color3.fromHSV(math.random(), 0.85, 1)
		task.delay(math.random() * 4, function()
			launchRocket(base, color)
		end)
	end
end

local function buildFireworks()
	task.spawn(function()
		task.wait(60)
		while root.Parent do
			fireworkShow()
			task.wait(FIREWORK_INTERVAL)
		end
	end)
end

-- ===== 7. Speed strips =====
local function buildSpeedStrips()
	local folder = mk("Folder", { Name = "SpeedStrips" })
	for _, x in ipairs({ -80, 80 }) do
		local strip = part({
			Name = "SpeedStrip",
			Size = Vector3.new(6, 0.4, 50),
			Position = Vector3.new(x, 0.2, 60),
			Color = Color3.fromRGB(70, 220, 255),
			Material = Enum.Material.Neon,
		}, folder)
		for k = 0, 7 do
			part({
				Size = Vector3.new(4, 0.1, 1),
				Position = Vector3.new(x, 0.45, 38 + k * 6),
				Color = Color3.new(1, 1, 1),
				Material = Enum.Material.Neon,
				CanCollide = false,
			}, folder)
		end
		mk("ParticleEmitter", {
			Rate = 12,
			Lifetime = NumberRange.new(0.5, 1),
			Speed = NumberRange.new(4, 8),
			EmissionDirection = Enum.NormalId.Top,
			LightEmission = 1,
			Color = ColorSequence.new(Color3.fromRGB(120, 240, 255)),
			Size = NumberSequence.new(0.6, 0),
		}, strip)

		strip.Touched:Connect(function(hit)
			local player = playerFromHit(hit)
			local hum = hit.Parent and hit.Parent:FindFirstChildOfClass("Humanoid")
			if not player or not hum then
				return
			end
			local token = (speedToken[player] or 0) + 1
			speedToken[player] = token
			hum.WalkSpeed = 32
			task.delay(3, function()
				if speedToken[player] == token and hum.Parent then
					hum.WalkSpeed = 16
				end
			end)
		end)
	end
end

function HubFun.Build(hubFolder: Folder, dataService)
	data = dataService
	root = Instance.new("Folder")
	root.Name = "HubFun"
	root.Parent = hubFolder

	Players.PlayerRemoving:Connect(function(p)
		coinEarned[p] = nil
		chestLast[p] = nil
		padLast[p] = nil
		speedToken[p] = nil
	end)

	local builders = {
		buildCoins, buildSkyClimb, buildLaunchPads, buildDanceFloor,
		buildBallPit, buildFireworks, buildSpeedStrips,
	}
	for _, fn in ipairs(builders) do
		local ok, err = pcall(fn)
		if not ok then
			warn("[HubFun] builder failed:", err)
		end
	end
end

return HubFun
