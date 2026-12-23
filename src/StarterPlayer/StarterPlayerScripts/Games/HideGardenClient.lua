-- Hide & Seek Garden — client module.
-- HUD (timer, role, hider chips), hider prop picker / stamina / freeze / ping,
-- seeker blindfold, click-to-tag, client-only flashlight cone, ping blips.

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local R = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Rules"):WaitForChild("HideGardenRules"))

local C = {}
local S = nil -- active session

local KEY_PICK = {
	[Enum.KeyCode.One] = 1,
	[Enum.KeyCode.Two] = 2,
	[Enum.KeyCode.Three] = 3,
	[Enum.KeyCode.Four] = 4,
	[Enum.KeyCode.Five] = 5,
	[Enum.KeyCode.Six] = 6,
}

local function validPos(v: any): boolean
	if typeof(v) ~= "Vector3" then
		return false
	end
	return v.X == v.X and v.Y == v.Y and v.Z == v.Z
end

local function localChar(): Model?
	return Players.LocalPlayer.Character
end

local function localRoot(): BasePart?
	local ch = localChar()
	local r = ch and ch:FindFirstChild("HumanoidRootPart")
	if r and r:IsA("BasePart") then
		return r
	end
	return nil
end

local function seatName(s, seat: any): string
	local sd = type(seat) == "number" and s.ctx.seats[seat] or nil
	return sd and sd.name or "Someone"
end

local function seatColor(s, seat: any): Color3
	local sd = type(seat) == "number" and s.ctx.seats[seat] or nil
	return sd and sd.color or s.UI.Colors.PanelLight
end

-- ---------------------------------------------------------------- 3D markers
local function marker(s, pos: Vector3, text: string, color: Color3, dur: number, size: number)
	if s.stopped then
		return
	end
	local att = Instance.new("Attachment")
	att.Name = "HideGardenMarker"
	att.Parent = workspace.Terrain
	att.WorldPosition = pos
	table.insert(s.markers, att)
	local bb = Instance.new("BillboardGui")
	bb.Size = UDim2.fromOffset(size, size)
	bb.AlwaysOnTop = true
	bb.LightInfluence = 0
	bb.MaxDistance = 1000
	bb.Parent = att
	local ring = Instance.new("Frame")
	ring.AnchorPoint = Vector2.new(0.5, 0.5)
	ring.Position = UDim2.fromScale(0.5, 0.5)
	ring.Size = UDim2.fromScale(0.3, 0.3)
	ring.BackgroundTransparency = 1
	ring.Parent = bb
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.5, 0)
	corner.Parent = ring
	local stroke = Instance.new("UIStroke")
	stroke.Color = color
	stroke.Thickness = 4
	stroke.Parent = ring
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.AnchorPoint = Vector2.new(0.5, 0.5)
	l.Position = UDim2.fromScale(0.5, 0.5)
	l.Size = UDim2.fromScale(0.5, 0.5)
	l.Text = text
	l.TextScaled = true
	l.Font = Enum.Font.FredokaOne
	l.TextColor3 = color
	l.TextStrokeTransparency = 0.2
	l.Parent = bb
	local pulseTime = math.min(0.9, dur)
	TweenService:Create(ring, TweenInfo.new(pulseTime, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, -1), { Size = UDim2.fromScale(1, 1) }):Play()
	TweenService:Create(stroke, TweenInfo.new(pulseTime, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, -1), { Transparency = 1 }):Play()
	task.delay(dur, function()
		if att.Parent then
			TweenService:Create(l, TweenInfo.new(0.3), { TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
			task.wait(0.35)
		end
		att:Destroy()
		if S == s then
			local i = table.find(s.markers, att)
			if i then
				table.remove(s.markers, i)
			end
		end
	end)
end

-- ---------------------------------------------------------------- flashlight
local function buildFlashlight(s)
	if s.flash or s.stopped then
		return
	end
	local rig = Instance.new("Part")
	rig.Name = "HideGardenFlashlight"
	rig.Anchored = true
	rig.CanCollide = false
	rig.CanQuery = false
	rig.CanTouch = false
	rig.Transparency = 1
	rig.Size = Vector3.new(0.2, 0.2, 0.2)
	rig.Parent = workspace.CurrentCamera
	local light = Instance.new("SpotLight")
	light.Face = Enum.NormalId.Front
	light.Range = 44
	light.Angle = 55
	light.Brightness = 4
	light.Shadows = true
	light.Color = Color3.fromRGB(255, 240, 190)
	light.Parent = rig
	local a0 = Instance.new("Attachment")
	a0.Parent = rig
	local a1 = Instance.new("Attachment")
	a1.Position = Vector3.new(0, 0, -34)
	a1.Parent = rig
	local beam = Instance.new("Beam")
	beam.Attachment0 = a0
	beam.Attachment1 = a1
	beam.FaceCamera = true
	beam.Width0 = 0.8
	beam.Width1 = 20
	beam.LightEmission = 1
	beam.LightInfluence = 0
	beam.Segments = 1
	beam.Color = ColorSequence.new(Color3.fromRGB(255, 245, 200))
	beam.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.55),
		NumberSequenceKeypoint.new(1, 1),
	})
	beam.Parent = rig
	s.flash = { rig = rig, light = light, beam = beam, on = true }
	table.insert(
		s.conns,
		RunService.RenderStepped:Connect(function()
			local f = s.flash
			if s.stopped or not f then
				return
			end
			local ch = localChar()
			local head = ch and ch:FindFirstChild("Head")
			if not (head and head:IsA("BasePart")) then
				return
			end
			local cam = workspace.CurrentCamera
			local dir = cam.CFrame.LookVector
			local origin = head.Position + dir * 1.2 + Vector3.new(0, -0.3, 0)
			f.rig.CFrame = CFrame.lookAt(origin, origin + dir)
		end)
	)
end

local function setFlash(s, on: boolean)
	local f = s.flash
	if not f then
		return
	end
	f.on = on
	f.light.Enabled = on
	f.beam.Enabled = on
	if s.lightBtn then
		s.lightBtn.Text = on and "🔦 Light: ON (L)" or "🔦 Light: OFF (L)"
	end
end

-- ---------------------------------------------------------------- HUD helpers
local function setHint(s, text: string)
	if s.hint then
		s.hint.Text = text
	end
end

local function refreshChips(s)
	for seat, chip in pairs(s.chips) do
		local found = s.foundSet[seat] == true
		chip.icon.Text = found and "✔" or "🌿"
		chip.frame.BackgroundColor3 = found and Color3.fromRGB(70, 70, 80) or seatColor(s, seat):Lerp(Color3.new(0, 0, 0), 0.35)
		chip.name.TextColor3 = found and s.UI.Colors.Muted or s.UI.Colors.Text
	end
	if s.leftLabel then
		local left = 0
		for seat in pairs(s.chips) do
			if not s.foundSet[seat] then
				left += 1
			end
		end
		s.leftLabel.Text = string.format("🌿 %d hidden", left)
	end
end

local function updateVisibility(s)
	local hider = s.role == "hider" and not s.meFound
	local seeker = s.role == "seeker"
	local playing = s.phase ~= "over"
	if s.pickRow then
		s.pickRow.Visible = hider and s.phase == "hide"
	end
	if s.hiderBar then
		s.hiderBar.Visible = hider and playing and (s.phase == "hide" or s.phase == "seek")
	end
	if s.pingBtn then
		s.pingBtn.Visible = hider and s.phase == "seek"
	end
	if s.blind then
		s.blind.Visible = seeker and (s.phase == "intro" or s.phase == "hide")
	end
	if s.seekerBar then
		s.seekerBar.Visible = seeker and s.phase == "seek"
	end
	-- hints
	if s.meFound then
		setHint(s, "You were found! Cheer from the stand 👀")
	elseif s.phase == "over" then
		setHint(s, "Round over!")
	elseif hider then
		if s.phase == "intro" then
			setHint(s, "You're a HIDER. Get ready to pick a garden prop!")
		elseif s.phase == "hide" then
			setHint(s, "Pick a prop (1-6), then sneak to a spot that matches! F = freeze")
		else
			setHint(s, "Moving drains stamina • F = freeze (no wobble) • Q = ping (every 20s)")
		end
	elseif seeker then
		if s.phase == "seek" then
			setHint(s, "Click a suspicious prop to TAG it • E = tag in front • L = flashlight. Wrong props make you dizzy!")
		else
			setHint(s, "Eyes closed! Count while they hide...")
		end
	end
end

local function sendPick(s, index: number)
	local p = R.PROPS[index]
	if not p or s.stopped or s.role ~= "hider" or s.meFound or s.phase ~= "hide" then
		return
	end
	s.ctx.send("pick", { kind = p.id })
end

local function sendFreeze(s)
	if s.stopped or s.role ~= "hider" or s.meFound or (s.phase ~= "hide" and s.phase ~= "seek") then
		return
	end
	if not s.kind then
		s.UI.Toast("Pick a prop first!", s.UI.Colors.Orange, 1.5)
		return
	end
	s.ctx.send("freeze")
end

local function sendPing(s)
	if s.stopped or s.role ~= "hider" or s.meFound or s.phase ~= "seek" then
		return
	end
	local left = s.pingReadyAt - os.clock()
	if left > 0 then
		s.UI.Toast(string.format("Ping recharging: %ds", math.ceil(left)), s.UI.Colors.PanelLight, 1.2)
		return
	end
	s.ctx.send("ping")
end

local function sendTag(s, pos: Vector3)
	if s.stopped or s.role ~= "seeker" or s.phase ~= "seek" then
		return
	end
	local now = os.clock()
	if now - s.lastTag < 0.3 or now < s.stunUntil then
		return
	end
	s.lastTag = now
	s.ctx.send("tag", { pos = pos })
	s.UI.Sound("dice", 0.35)
	marker(s, pos, "✋", s.UI.Colors.Yellow, 0.45, 50)
end

local function tagAtScreen(s, x: number, y: number)
	local cam = workspace.CurrentCamera
	local ray = cam:ScreenPointToRay(x, y)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local ex = {}
	local ch = localChar()
	if ch then
		table.insert(ex, ch)
	end
	params.FilterDescendantsInstances = ex
	local hit = workspace:Raycast(ray.Origin, ray.Direction * 250, params)
	if hit then
		sendTag(s, hit.Position)
	end
end

local function tagInFront(s)
	local root = localRoot()
	if root then
		sendTag(s, root.Position + root.CFrame.LookVector * 5 - Vector3.new(0, 1, 0))
	end
end

local function stunFx(s, dur: number)
	s.stunUntil = os.clock() + dur
	if s.vignette then
		s.vignette.BackgroundTransparency = 0.45
		TweenService:Create(s.vignette, TweenInfo.new(dur, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { BackgroundTransparency = 1 }):Play()
	end
	-- wobbly camera via Humanoid.CameraOffset
	task.spawn(function()
		local rng = Random.new()
		local t0 = os.clock()
		while not s.stopped and os.clock() - t0 < dur do
			local ch = localChar()
			local hum = ch and ch:FindFirstChildOfClass("Humanoid")
			if hum then
				local m = 0.6 * (1 - (os.clock() - t0) / dur)
				hum.CameraOffset = Vector3.new(rng:NextNumber(-m, m), rng:NextNumber(-m, m), 0)
			end
			task.wait(0.03)
		end
		local ch = localChar()
		local hum = ch and ch:FindFirstChildOfClass("Humanoid")
		if hum then
			hum.CameraOffset = Vector3.zero
		end
	end)
end

-- ---------------------------------------------------------------- role UI
local function buildRoleUI(s)
	local UI = s.UI
	local gui = s.gui
	local isSeeker = s.role == "seeker"

	-- role badge
	local badge = UI.Panel(gui, {
		AnchorPoint = Vector2.new(0, 0),
		Position = UDim2.new(0, 12, 0, 12),
		Size = UDim2.fromOffset(250, 52),
		BackgroundColor3 = isSeeker and Color3.fromRGB(150, 90, 20) or Color3.fromRGB(40, 120, 50),
	})
	UI.Label(badge, isSeeker and "🔦 YOU ARE THE SEEKER" or "🪴 YOU ARE A HIDER", 22, { Size = UDim2.fromScale(1, 1), TextScaled = true })
	s.badge = badge

	-- hider chips
	local row = Instance.new("Frame")
	row.BackgroundTransparency = 1
	row.AnchorPoint = Vector2.new(0.5, 0)
	row.Position = UDim2.new(0.5, 0, 0, 96)
	row.Size = UDim2.new(0.9, 0, 0, 34)
	row.Parent = gui
	local lay = UI.List(row, 6, true)
	lay.VerticalAlignment = Enum.VerticalAlignment.Center
	for i, sd in ipairs(s.ctx.seats) do
		if i ~= s.seekerSeat then
			local chip = UI.Panel(row, {
				Size = UDim2.fromOffset(130, 30),
				BackgroundColor3 = sd.color:Lerp(Color3.new(0, 0, 0), 0.35),
				LayoutOrder = i,
			})
			local icon = UI.Label(chip, "🌿", 18, { Size = UDim2.new(0, 26, 1, 0), Position = UDim2.fromOffset(4, 0) })
			local nm = UI.Label(chip, (i == s.seat) and (sd.name .. " (you)") or sd.name, 16, {
				Size = UDim2.new(1, -34, 1, 0),
				Position = UDim2.fromOffset(30, 0),
				TextXAlignment = Enum.TextXAlignment.Left,
				TextScaled = true,
			})
			s.chips[i] = { frame = chip, icon = icon, name = nm }
		end
	end
	refreshChips(s)

	if isSeeker then
		-- blindfold during intro/hide
		local blind = Instance.new("Frame")
		blind.Size = UDim2.fromScale(1, 1)
		blind.BackgroundColor3 = Color3.fromRGB(8, 6, 16)
		blind.BackgroundTransparency = 0.03
		blind.ZIndex = 20
		blind.Visible = false
		blind.Parent = gui
		UI.Label(blind, "🙈", 120, {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.36),
			Size = UDim2.fromOffset(200, 140),
			ZIndex = 21,
		})
		UI.Label(blind, "NO PEEKING! The hiders are disguising themselves...", 30, {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.55),
			Size = UDim2.new(0.8, 0, 0, 40),
			ZIndex = 21,
		})
		s.blindCount = UI.Label(blind, "", 64, {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.67),
			Size = UDim2.new(0.5, 0, 0, 72),
			TextColor3 = UI.Colors.Gold,
			ZIndex = 21,
		})
		s.blind = blind

		-- seeker controls
		local bar = Instance.new("Frame")
		bar.BackgroundTransparency = 1
		bar.AnchorPoint = Vector2.new(1, 1)
		bar.Position = UDim2.new(1, -12, 1, -64)
		bar.Size = UDim2.fromOffset(220, 150)
		bar.Visible = false
		bar.Parent = gui
		UI.List(bar, 8)
		UI.Button(bar, "✋ TAG! (E)", UI.Colors.Red, function()
			tagInFront(s)
		end, { Size = UDim2.fromOffset(210, 70), TextSize = 30, LayoutOrder = 1 })
		s.lightBtn = UI.Button(bar, "🔦 Light: ON (L)", UI.Colors.Yellow, function()
			setFlash(s, not (s.flash and s.flash.on))
		end, { Size = UDim2.fromOffset(210, 48), TextSize = 20, LayoutOrder = 2 })
		s.seekerBar = bar

		-- dizzy vignette
		local vig = Instance.new("Frame")
		vig.Size = UDim2.fromScale(1, 1)
		vig.BackgroundColor3 = Color3.fromRGB(220, 40, 40)
		vig.BackgroundTransparency = 1
		vig.Active = false
		vig.ZIndex = 15
		vig.Parent = gui
		s.vignette = vig

		buildFlashlight(s)
	else
		-- prop picker
		local pick = Instance.new("Frame")
		pick.BackgroundTransparency = 1
		pick.AnchorPoint = Vector2.new(0.5, 1)
		pick.Position = UDim2.new(0.5, 0, 1, -128)
		pick.Size = UDim2.new(0.96, 0, 0, 86)
		pick.Visible = false
		pick.Parent = gui
		local pickMax = Instance.new("UISizeConstraint")
		pickMax.MaxSize = Vector2.new(820, 86)
		pickMax.Parent = pick
		UI.List(pick, 8, true)
		for i, p in ipairs(R.PROPS) do
			local b = UI.Button(pick, string.format("%s\n%s [%d]", p.icon, p.name, i), UI.Colors.Green, function()
				sendPick(s, i)
			end, { Size = UDim2.new(1 / #R.PROPS, -8, 1, -4), TextScaled = true, LayoutOrder = i })
			s.pickBtns[p.id] = b
		end
		s.pickRow = pick

		-- stamina + freeze + ping
		local bar = Instance.new("Frame")
		bar.BackgroundTransparency = 1
		bar.AnchorPoint = Vector2.new(0.5, 1)
		bar.Position = UDim2.new(0.5, 0, 1, -16)
		bar.Size = UDim2.fromOffset(620, 100)
		bar.Visible = false
		bar.Parent = gui
		local stam = UI.Panel(bar, {
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.new(0.5, 0, 0, 0),
			Size = UDim2.fromOffset(340, 26),
			BackgroundColor3 = UI.Colors.Dark,
		})
		local fill = Instance.new("Frame")
		fill.Size = UDim2.fromScale(1, 1)
		fill.BackgroundColor3 = UI.Colors.Green
		fill.BorderSizePixel = 0
		fill.Parent = stam
		UI.Corner(fill, 12)
		s.stamLabel = UI.Label(stam, "STAMINA", 16, { Size = UDim2.fromScale(1, 1), ZIndex = 3 })
		s.stamFill = fill
		s.freezeBtn = UI.Button(bar, "❄ FREEZE (F)", UI.Colors.Blue, function()
			sendFreeze(s)
		end, {
			AnchorPoint = Vector2.new(1, 1),
			Position = UDim2.new(0.5, -8, 1, 0),
			Size = UDim2.fromOffset(220, 62),
			TextSize = 24,
		})
		s.pingBtn = UI.Button(bar, "📡 PING (Q)", UI.Colors.Purple, function()
			sendPing(s)
		end, {
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.new(0.5, 8, 1, 0),
			Size = UDim2.fromOffset(220, 62),
			TextSize = 24,
			Visible = false,
		})
		s.hiderBar = bar
	end
	updateVisibility(s)
end

local function updateStamina(s)
	if not s.stamFill then
		return
	end
	local frac = math.clamp(s.stamina / math.max(s.stamMax, 1), 0, 1)
	s.stamFill.Size = UDim2.fromScale(frac, 1)
	if s.exhausted then
		s.stamFill.BackgroundColor3 = s.UI.Colors.Red
		s.stamLabel.Text = "😮‍💨 WINDED — stand still!"
	elseif s.frozen then
		s.stamFill.BackgroundColor3 = s.UI.Colors.Blue
		s.stamLabel.Text = string.format("❄ FROZEN  %d", math.floor(s.stamina))
	else
		s.stamFill.BackgroundColor3 = frac < 0.3 and s.UI.Colors.Orange or s.UI.Colors.Green
		s.stamLabel.Text = string.format("STAMINA  %d", math.floor(s.stamina))
	end
	if s.freezeBtn then
		s.freezeBtn.Text = s.frozen and "🔓 UNFREEZE (F)" or "❄ FREEZE (F)"
		s.freezeBtn.BackgroundColor3 = s.frozen and s.UI.Colors.Purple or s.UI.Colors.Blue
	end
end

-- ---------------------------------------------------------------- lifecycle
function C.Start(ctx)
	if S then
		C.Stop()
	end
	local UI = ctx.UI
	local s = {
		ctx = ctx,
		UI = UI,
		seat = ctx.seatIndex,
		conns = {},
		markers = {},
		chips = {},
		foundSet = {},
		pickBtns = {},
		stopped = false,
		role = nil,
		seekerSeat = 0,
		phase = "intro",
		endsAt = os.clock(),
		chase = false,
		stamina = R.STAMINA_MAX,
		stamMax = R.STAMINA_MAX,
		exhausted = false,
		frozen = false,
		kind = nil,
		pingReadyAt = 0,
		meFound = false,
		lastTag = 0,
		stunUntil = 0,
	}
	S = s

	-- dusky garden mood (client-only, restored in Stop)
	s.oldClock = Lighting.ClockTime
	s.oldBrightness = Lighting.Brightness
	s.lightTween = TweenService:Create(Lighting, TweenInfo.new(2), { ClockTime = 18.3 })
	s.lightTween:Play()

	local gui = UI.Screen("HideGardenUI", 10)
	s.gui = gui

	-- timer panel
	local top = UI.Panel(gui, {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 8),
		Size = UDim2.fromOffset(300, 82),
		BackgroundColor3 = Color3.fromRGB(34, 70, 40),
	})
	s.phaseLabel = UI.Label(top, "GET READY", 18, {
		Position = UDim2.fromOffset(0, 4),
		Size = UDim2.new(1, 0, 0, 22),
		TextColor3 = UI.Colors.Muted,
	})
	s.timerLabel = UI.Label(top, "0:00", 40, {
		Position = UDim2.fromOffset(0, 24),
		Size = UDim2.new(1, 0, 0, 36),
	})
	s.leftLabel = UI.Label(top, "", 15, {
		Position = UDim2.new(0, 0, 1, -22),
		Size = UDim2.new(1, 0, 0, 18),
		TextColor3 = UI.Colors.Muted,
	})
	s.top = top

	s.hint = UI.Label(gui, "", 16, {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 12, 1, -12),
		Size = UDim2.new(0.4, 0, 0, 44),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = UI.Colors.Muted,
	})

	-- input
	table.insert(
		s.conns,
		UserInputService.InputBegan:Connect(function(input, processed)
			if processed or s.stopped then
				return
			end
			if input.UserInputType == Enum.UserInputType.MouseButton1 then
				if s.role == "seeker" then
					tagAtScreen(s, input.Position.X, input.Position.Y)
				end
				return
			end
			local k = input.KeyCode
			if s.role == "hider" then
				local idx = KEY_PICK[k]
				if idx then
					sendPick(s, idx)
				elseif k == Enum.KeyCode.F then
					sendFreeze(s)
				elseif k == Enum.KeyCode.Q then
					sendPing(s)
				end
			elseif s.role == "seeker" then
				if k == Enum.KeyCode.E then
					tagInFront(s)
				elseif k == Enum.KeyCode.L then
					setFlash(s, not (s.flash and s.flash.on))
				end
			end
		end)
	)
	table.insert(
		s.conns,
		UserInputService.TouchTap:Connect(function(positions, processed)
			if processed or s.stopped or s.role ~= "seeker" then
				return
			end
			local p = positions[1]
			if p then
				tagAtScreen(s, p.X, p.Y)
			end
		end)
	)

	-- HUD clock
	task.spawn(function()
		local lastSec = -1
		while not s.stopped do
			local left = math.max(0, s.endsAt - os.clock())
			s.timerLabel.Text = R.FormatTime(left)
			local sec = math.ceil(left)
			if s.phase == "seek" and left <= 10 and sec ~= lastSec and sec > 0 then
				lastSec = sec
				s.timerLabel.TextColor3 = UI.Colors.Red
				UI.Pop(s.top, 1.08)
				UI.Sound("click", 0.25)
			elseif s.phase ~= "seek" or left > 10 then
				s.timerLabel.TextColor3 = s.chase and UI.Colors.Orange or UI.Colors.Text
			end
			if s.blindCount then
				s.blindCount.Text = string.format("%d...", sec)
			end
			if s.pingBtn and s.pingBtn.Visible then
				local cd = s.pingReadyAt - os.clock()
				s.pingBtn.Text = cd > 0 and string.format("📡 %ds", math.ceil(cd)) or "📡 PING (Q)"
				s.pingBtn.BackgroundColor3 = cd > 0 and UI.Colors.PanelLight or UI.Colors.Purple
			end
			task.wait(0.1)
		end
	end)
end

local PHASE_TEXT = {
	intro = "GET READY",
	hide = "HIDERS ARE HIDING",
	seek = "SEEK!",
	over = "ROUND OVER",
}

function C.OnEvent(msg: string, p: any)
	local s = S
	if not s or s.stopped then
		return
	end
	local UI = s.UI
	if type(p) ~= "table" then
		p = {}
	end

	if msg == "setup" then
		if type(p.seeker) ~= "number" then
			return
		end
		s.seekerSeat = p.seeker
		s.role = (p.seeker == s.seat) and "seeker" or "hider"
		buildRoleUI(s)
		if s.role == "seeker" then
			UI.Banner("YOU ARE THE SEEKER! 🔦", UI.Colors.Gold, 2.2)
		else
			UI.Banner("YOU ARE A HIDER! 🪴", UI.Colors.Green, 2.2)
			UI.Toast(seatName(s, p.seeker) .. " is the seeker!", seatColor(s, p.seeker), 3)
		end
	elseif msg == "phase" then
		s.phase = type(p.phase) == "string" and p.phase or s.phase
		s.endsAt = os.clock() + (tonumber(p.duration) or 0)
		s.phaseLabel.Text = PHASE_TEXT[s.phase] or string.upper(s.phase)
		if s.phase == "seek" then
			s.chase = false
			if s.role == "seeker" then
				UI.Sound("swoosh", 0.6)
				UI.Toast("Go find them! Watch for wobbling props 👀", UI.Colors.Orange, 3)
			elseif s.role == "hider" and not s.meFound then
				UI.Toast("The seeker is coming! Stay still...", UI.Colors.Red, 3)
			end
		end
		updateVisibility(s)
	elseif msg == "clock" then
		if type(p.left) == "number" then
			s.endsAt = os.clock() + p.left
		end
		if p.chase == true and s.phase == "seek" then
			s.phaseLabel.Text = "🔥 FINAL CHASE"
		end
	elseif msg == "chase" then
		s.chase = true
		s.phaseLabel.Text = "🔥 FINAL CHASE"
		UI.Banner("FINAL CHASE! 🔥", UI.Colors.Red, 2)
		UI.Sound("swoosh", 0.7)
		if s.role == "hider" and not s.meFound then
			UI.Toast("Everyone pings every few seconds now — hold on!", UI.Colors.Red, 3)
		elseif s.role == "seeker" then
			UI.Toast("You're faster now and hiders ping themselves!", UI.Colors.Orange, 3)
		end
	elseif msg == "banner" then
		if type(p.text) == "string" then
			UI.Banner(p.text, typeof(p.color) == "Color3" and p.color or nil, tonumber(p.seconds))
		end
	elseif msg == "disguised" then
		if type(p.kind) ~= "string" then
			return
		end
		s.kind = p.kind
		for id, b in pairs(s.pickBtns) do
			b.BackgroundColor3 = (id == p.kind) and UI.Colors.Gold or UI.Colors.Green
		end
		local info = R.PropInfo(p.kind)
		if info then
			if p.auto then
				UI.Toast("Too slow! You're a " .. info.name .. " " .. info.icon, UI.Colors.Orange, 2.5)
			else
				UI.Toast("You're a " .. info.name .. " " .. info.icon, UI.Colors.Green, 1.6)
			end
		end
		local b = s.pickBtns[p.kind]
		if b then
			UI.Pop(b, 1.2)
		end
	elseif msg == "stamina" then
		s.stamina = tonumber(p.v) or s.stamina
		s.stamMax = tonumber(p.max) or s.stamMax
		s.exhausted = p.ex == true
		s.frozen = p.fr == true
		updateStamina(s)
	elseif msg == "freeze" then
		s.frozen = p.on == true
		updateStamina(s)
		if s.role == "hider" and s.kind and not s.meFound then
			UI.Sound(s.frozen and "pop" or "click", 0.4)
		end
	elseif msg == "winded" then
		UI.Toast("Out of breath! Stand still or freeze to recover 😮‍💨", UI.Colors.Red, 2)
	elseif msg == "pulse" then
		if validPos(p.pos) then
			if p.mine then
				if not p.forced then
					s.pingReadyAt = os.clock() + (tonumber(p.cd) or R.PING_COOLDOWN)
					UI.Toast("📡 PING! Brave pings break ranking ties", UI.Colors.Purple, 1.6)
				else
					UI.Toast("Your prop got restless — auto ping! 📡", UI.Colors.Orange, 1.8)
				end
				marker(s, p.pos, "📡", UI.Colors.Purple, 1.6, 90)
			else
				marker(s, p.pos, "📡", Color3.fromRGB(140, 230, 140), 1.6, 60)
			end
		end
	elseif msg == "pingDenied" then
		local left = tonumber(p.left) or 0
		s.pingReadyAt = os.clock() + left
		UI.Toast(string.format("Ping recharging: %ds", math.ceil(left)), UI.Colors.PanelLight, 1.2)
	elseif msg == "blips" then
		if type(p.pts) == "table" then
			local dur = tonumber(p.dur) or R.BLIP_TIME
			for _, pt in ipairs(p.pts) do
				if validPos(pt) then
					marker(s, pt, "❗", UI.Colors.Red, dur, 80)
				end
			end
			UI.Sound("coin", 0.6)
			UI.Toast(p.forced and "📡 A restless prop pinged!" or "📡 A hider pinged — check the blips!", UI.Colors.Red, 1.6)
		end
	elseif msg == "found" then
		local seat = p.seat
		if type(seat) ~= "number" then
			return
		end
		s.foundSet[seat] = true
		refreshChips(s)
		if seat == s.seat then
			s.meFound = true
			s.frozen = false
			UI.Banner("YOU WERE FOUND! 🙀", UI.Colors.Red, 2)
			UI.Sound("bad", 0.6)
			updateVisibility(s)
		elseif s.role == "seeker" then
			UI.Banner("FOUND " .. string.upper(seatName(s, seat)) .. "!", UI.Colors.Gold, 1.6)
			UI.Sound("coin", 0.7)
		else
			UI.Toast("😱 " .. seatName(s, seat) .. " was found!", seatColor(s, seat), 2.2)
		end
	elseif msg == "status" then
		if type(p.hiders) == "table" then
			for _, h in ipairs(p.hiders) do
				if type(h) == "table" and type(h.seat) == "number" then
					s.foundSet[h.seat] = h.found == true or nil
				end
			end
			refreshChips(s)
		end
	elseif msg == "wrongTag" then
		if p.seat ~= s.seat and s.role == "hider" and not s.meFound then
			UI.Toast("😂 The seeker tagged a real prop!", UI.Colors.Green, 1.6)
		end
	elseif msg == "stun" then
		local dur = tonumber(p.dur) or R.WRONG_STUN
		stunFx(s, dur)
		UI.Toast("❌ Just a prop! You're dizzy...", UI.Colors.Red, 1.6)
		UI.Sound("bad", 0.5)
	elseif msg == "miss" then
		if p.far then
			UI.Toast("Too far — get closer to tag!", UI.Colors.PanelLight, 1)
		end
	elseif msg == "takeover" then
		UI.Toast(tostring(p.name or "A player") .. " left — a bot takes over 🤖", UI.Colors.PanelLight, 2)
	elseif msg == "result" then
		s.phase = "over"
		s.phaseLabel.Text = PHASE_TEXT.over
		s.endsAt = os.clock()
		updateVisibility(s)
		local seekerWon = p.winner == "seeker"
		local mine = (seekerWon and s.role == "seeker") or (not seekerWon and s.role == "hider")
		UI.Banner(seekerWon and "SEEKER WINS! 🔦" or "HIDERS WIN! 🌿", mine and UI.Colors.Gold or UI.Colors.Red, 3)
		if mine then
			UI.Confetti(120)
			UI.Sound("win", 0.6)
		end
		if type(p.reveal) == "table" then
			for _, r in ipairs(p.reveal) do
				if type(r) == "table" and validPos(r.pos) then
					marker(s, r.pos, "🌟", seatColor(s, r.seat), 4, 90)
				end
			end
		end
	elseif msg == "CharacterRespawned" then
		s.frozen = false
		updateStamina(s)
	end
end

function C.Stop()
	local s = S
	if not s then
		return
	end
	S = nil
	s.stopped = true
	for _, c in ipairs(s.conns) do
		c:Disconnect()
	end
	s.conns = {}
	for _, m in ipairs(s.markers) do
		m:Destroy()
	end
	s.markers = {}
	if s.flash then
		s.flash.rig:Destroy()
		s.flash = nil
	end
	if s.gui then
		s.gui:Destroy()
	end
	if s.lightTween then
		s.lightTween:Cancel()
	end
	Lighting.ClockTime = s.oldClock or 14
	Lighting.Brightness = s.oldBrightness or Lighting.Brightness
	local cam = workspace.CurrentCamera
	cam.CameraType = Enum.CameraType.Custom
	local char = Players.LocalPlayer.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if hum then
		hum.CameraOffset = Vector3.zero
		cam.CameraSubject = hum
	end
end

return C
