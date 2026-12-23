-- Stack Attack — client module: balcony camera, HUD, DROP button, steering
-- slider, turn timer, wind / topple / perfect feedback.
-- The server owns the crane; we only send "slide" (target x) and "release".

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Rules = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Rules"):WaitForChild("StackAttackRules"))

local C = {}
local S = nil -- active session

local SEND_INTERVAL = 0.05
local KEY_SPEED = 12 -- studs/s when steering with keys

local function kindLabel(id: string?): string
	for _, k in ipairs(Rules.Kinds) do
		if k.id == id then
			return k.name
		end
	end
	return "Block"
end

local function fmtTime(t: number): string
	t = math.max(0, math.floor(t))
	return string.format("%d:%02d", t // 60, t % 60)
end

-- Where the camera wants to be: behind + above a seat's balcony, looking at the tower.
local function camGoal(s): CFrame
	local seat = s.seat
	if s.viewMode == 2 and s.turn >= 1 and s.turn <= s.n then
		seat = s.turn
	end
	local lookY = math.max(Rules.PAD_TOP + 4, s.towerTop + 1)
	local dir = Rules.SeatDir(seat)
	local cam = workspace.CurrentCamera
	local vs = cam.ViewportSize
	local aspect = vs.X / math.max(vs.Y, 1)
	local k = math.clamp(1.6 / aspect, 1, 1.8)
	-- Swing the camera ~35 degrees off the balcony line and lift it, so your
	-- own avatar and the balcony rail no longer block the claw and tower.
	local side = CFrame.Angles(0, math.rad(35), 0):VectorToWorldSpace(dir)
	local pos = side * ((Rules.BALCONY_DIST + 26) * k) + Vector3.new(0, lookY + 24 * k, 0)
	return s.ctx.origin * CFrame.lookAt(pos, Vector3.new(0, lookY - 2, 0))
end

local function shake(s, amount: number)
	s.shakeAmp = math.max(s.shakeAmp, amount)
end

-- Reads the active claw's position along its rail from the replicated parts.
local function readClaw(s): number?
	if s.turn < 1 or s.turn > s.n then
		return nil
	end
	local model = s.ctx.folder:FindFirstChild("Claw" .. s.turn)
	local hub = model and model:FindFirstChild("Hub")
	if not hub or not hub:IsA("BasePart") then
		return nil
	end
	local lp = s.ctx.origin:PointToObjectSpace(hub.Position)
	return Vector3.new(lp.X, 0, lp.Z):Dot(Rules.SlideAxis(s.turn))
end

local function setActiveChip(s, seat: number)
	for i, chip in ipairs(s.chips) do
		local stroke = chip.frame:FindFirstChildOfClass("UIStroke")
		if stroke then
			stroke.Color = (i == seat) and Color3.fromRGB(255, 255, 255) or Color3.fromRGB(15, 12, 28)
			stroke.Thickness = (i == seat) and 5 or 3
		end
		chip.frame.Size = UDim2.new(1 / s.n, -6, 1, (i == seat) and 6 or 0)
	end
end

local function updateChips(s)
	for i, chip in ipairs(s.chips) do
		local sc = s.scores[i] or 0
		local cb = s.combos[i] or 0
		chip.score.Text = string.format("⭐ %d", sc)
		chip.combo.Text = (cb >= 2) and string.format("🔥x%d", cb) or ""
	end
end

local function myAim(s): boolean
	return s.phase == "aim" and s.turn == s.seat
end

local function setControls(s, on: boolean)
	s.dropBtn.Visible = on
	s.slider.Visible = on
end

local function sendRelease(s)
	if s.stopped or not myAim(s) then
		return
	end
	s.phase = "sent"
	setControls(s, false)
	local x = readClaw(s)
	if x then
		s.ctx.send("release", { x = x })
	else
		s.ctx.send("release", {})
	end
end

local function setTarget(s, x: number)
	if not myAim(s) then
		return
	end
	s.target = Rules.Clamp(x)
	s.dirty = true
end

local function roundCorner(f: Frame)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(1, 0)
	c.Parent = f
end

-- Screen-space wind streaks (purely cosmetic; dir is +1 / -1).
local function windStreaks(s, dir: number)
	local g = s.gui
	if not g then
		return
	end
	local startX = (dir > 0) and -0.2 or 1.2
	local endX = (dir > 0) and 1.2 or -0.2
	for _ = 1, 14 do
		local f = Instance.new("Frame")
		f.BorderSizePixel = 0
		f.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
		f.BackgroundTransparency = 0.35
		f.AnchorPoint = Vector2.new(0.5, 0.5)
		f.Size = UDim2.fromOffset(math.random(80, 220), math.random(2, 5))
		local y = math.random()
		f.Position = UDim2.fromScale(startX, y)
		f.Parent = g
		roundCorner(f)
		local dur = 0.5 + math.random() * 0.5
		TweenService:Create(f, TweenInfo.new(dur, Enum.EasingStyle.Linear), {
			Position = UDim2.fromScale(endX, y + (math.random() - 0.5) * 0.05),
			BackgroundTransparency = 1,
		}):Play()
		task.delay(dur + 0.05, function()
			f:Destroy()
		end)
	end
end

function C.Start(ctx)
	if S then
		C.Stop()
	end
	local UI = ctx.UI
	local s = {
		ctx = ctx,
		UI = UI,
		seat = ctx.seatIndex,
		n = math.min(#ctx.seats, 4),
		conns = {},
		stopped = false,
		viewMode = 1,
		phase = "idle",
		turn = 0,
		deadline = 0,
		total = Rules.TURN_TIME,
		endClock = os.clock() + Rules.MATCH_TIME,
		drops = 0,
		maxDrops = Rules.MAX_BLOCKS,
		towerTop = Rules.PAD_TOP,
		tower = 0,
		scores = {},
		combos = {},
		chips = {},
		target = 0,
		dirty = false,
		lastSend = 0,
		keyLeft = false,
		keyRight = false,
		dragging = false,
		steering = false,
		comboStamp = 0,
		shakeAmp = 0,
		rng = Random.new(),
	}
	S = s
	local myColor = (ctx.seats[s.seat] and ctx.seats[s.seat].color) or UI.Colors.Green
	s.myColor = myColor

	-- camera
	local cam = workspace.CurrentCamera
	s.oldFov = cam.FieldOfView
	cam.CameraType = Enum.CameraType.Scriptable
	cam.FieldOfView = 62
	s.camBase = camGoal(s)
	cam.CFrame = s.camBase

	-- HUD -----------------------------------------------------------------
	local gui = UI.Screen("StackAttackUI", 10)
	s.gui = gui

	local bar = Instance.new("Frame")
	bar.Name = "ScoreBar"
	bar.BackgroundTransparency = 1
	bar.AnchorPoint = Vector2.new(0.5, 0)
	bar.Position = UDim2.new(0.5, 0, 0, 8)
	bar.Size = UDim2.new(0.8, 0, 0, 58)
	bar.Parent = gui
	local sc = Instance.new("UISizeConstraint")
	sc.MaxSize = Vector2.new(680, 70)
	sc.Parent = bar
	local lay = Instance.new("UIListLayout")
	lay.FillDirection = Enum.FillDirection.Horizontal
	lay.HorizontalAlignment = Enum.HorizontalAlignment.Center
	lay.VerticalAlignment = Enum.VerticalAlignment.Center
	lay.Padding = UDim.new(0, 6)
	lay.SortOrder = Enum.SortOrder.LayoutOrder
	lay.Parent = bar

	for i = 1, s.n do
		local sd = ctx.seats[i]
		local frame = UI.Panel(bar, {
			Size = UDim2.new(1 / s.n, -6, 1, 0),
			BackgroundColor3 = sd.color:Lerp(Color3.new(0, 0, 0), 0.35),
			LayoutOrder = i,
		})
		local av = Instance.new("Frame")
		av.AnchorPoint = Vector2.new(0, 0.5)
		av.Position = UDim2.new(0, 6, 0.5, 0)
		av.Size = UDim2.fromOffset(40, 40)
		av.BackgroundColor3 = sd.color
		av.BorderSizePixel = 0
		av.Parent = frame
		UI.Corner(av, 20)
		local face = Instance.new("TextLabel")
		face.Size = UDim2.fromScale(1, 1)
		face.BackgroundTransparency = 1
		face.Text = sd.isBot and "🤖" or "🙂"
		face.TextScaled = true
		face.Font = Enum.Font.GothamBold
		face.Parent = av
		if sd.userId and not sd.isBot then
			local img = Instance.new("ImageLabel")
			img.Size = UDim2.fromScale(1, 1)
			img.BackgroundTransparency = 1
			img.Parent = av
			UI.Corner(img, 20)
			task.spawn(function()
				local ok, res = pcall(function()
					return Players:GetUserThumbnailAsync(sd.userId, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size100x100)
				end)
				if ok and res and not s.stopped and img.Parent then
					img.Image = res
					face.Visible = false
				end
			end)
		end
		local nm = Instance.new("TextLabel")
		nm.BackgroundTransparency = 1
		nm.Position = UDim2.new(0, 52, 0, 4)
		nm.Size = UDim2.new(1, -56, 0.5, 0)
		nm.Text = (i == s.seat) and (sd.name .. " (you)") or sd.name
		nm.TextScaled = true
		nm.TextXAlignment = Enum.TextXAlignment.Left
		nm.Font = UI.Font
		nm.TextColor3 = UI.Colors.Text
		nm.Parent = frame
		local score = Instance.new("TextLabel")
		score.BackgroundTransparency = 1
		score.Position = UDim2.new(0, 52, 0.52, 0)
		score.Size = UDim2.new(0.5, -30, 0.42, 0)
		score.Text = "⭐ 0"
		score.TextScaled = true
		score.TextXAlignment = Enum.TextXAlignment.Left
		score.Font = UI.Font
		score.TextColor3 = UI.Colors.Gold
		score.Parent = frame
		local combo = Instance.new("TextLabel")
		combo.BackgroundTransparency = 1
		combo.AnchorPoint = Vector2.new(1, 0)
		combo.Position = UDim2.new(1, -6, 0.52, 0)
		combo.Size = UDim2.new(0.4, 0, 0.42, 0)
		combo.Text = ""
		combo.TextScaled = true
		combo.TextXAlignment = Enum.TextXAlignment.Right
		combo.Font = UI.Font
		combo.TextColor3 = UI.Colors.Orange
		combo.Parent = frame
		s.chips[i] = { frame = frame, score = score, combo = combo }
	end

	-- clock / blocks counter (top-right)
	local clockPanel = UI.Panel(gui, {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -12, 0, 76),
		Size = UDim2.fromOffset(170, 74),
		BackgroundColor3 = UI.Colors.PanelLight,
	})
	s.clockLabel = UI.Label(clockPanel, "⏱ 3:00", 26, {
		Position = UDim2.new(0, 0, 0, 4),
		Size = UDim2.new(1, 0, 0, 32),
	})
	s.dropsLabel = UI.Label(clockPanel, "🧱 0/40", 20, {
		Position = UDim2.new(0, 0, 0, 38),
		Size = UDim2.new(1, 0, 0, 28),
		TextColor3 = UI.Colors.Muted,
	})

	-- block preview (left)
	local kindPanel = UI.Panel(gui, {
		AnchorPoint = Vector2.new(0, 0),
		Position = UDim2.new(0, 12, 0, 76),
		Size = UDim2.fromOffset(210, 96),
		BackgroundColor3 = UI.Colors.PanelLight,
	})
	s.nowLabel = UI.Label(kindPanel, "NOW: —", 20, {
		Position = UDim2.new(0, 8, 0, 6),
		Size = UDim2.new(1, -16, 0, 26),
		TextXAlignment = Enum.TextXAlignment.Left,
	})
	s.descLabel = UI.Label(kindPanel, "", 15, {
		Position = UDim2.new(0, 8, 0, 34),
		Size = UDim2.new(1, -16, 0, 22),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = UI.Colors.Yellow,
		Font = UI.BodyFont,
	})
	s.nextLabel = UI.Label(kindPanel, "NEXT: —", 16, {
		Position = UDim2.new(0, 8, 0, 62),
		Size = UDim2.new(1, -16, 0, 24),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = UI.Colors.Muted,
	})
	s.towerLabel = UI.Label(gui, "Tower: 0", 22, {
		AnchorPoint = Vector2.new(0, 0),
		Position = UDim2.new(0, 12, 0, 178),
		Size = UDim2.fromOffset(210, 30),
		TextXAlignment = Enum.TextXAlignment.Left,
	})

	s.info = UI.Label(gui, "Get ready to stack!", 28, {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -196),
		Size = UDim2.new(0.9, 0, 0, 38),
	})

	-- big combo/feedback text
	s.comboLabel = UI.Label(gui, "", 40, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0.28, 0),
		Size = UDim2.new(0.6, 0, 0, 50),
		TextColor3 = UI.Colors.Orange,
	})

	-- timer bar
	local timer = UI.Panel(gui, {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -170),
		Size = UDim2.fromOffset(320, 16),
		BackgroundColor3 = UI.Colors.Dark,
		Visible = false,
	})
	local fill = Instance.new("Frame")
	fill.Size = UDim2.fromScale(1, 1)
	fill.BackgroundColor3 = UI.Colors.Green
	fill.BorderSizePixel = 0
	fill.Parent = timer
	UI.Corner(fill, 8)
	s.timer = timer
	s.timerFill = fill

	-- steering slider
	local slider = UI.Panel(gui, {
		Name = "Slider",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -128),
		Size = UDim2.new(0.6, 0, 0, 30),
		BackgroundColor3 = UI.Colors.Dark,
		Visible = false,
		Active = true,
	})
	local sliderMax = Instance.new("UISizeConstraint")
	sliderMax.MaxSize = Vector2.new(460, 30)
	sliderMax.Parent = slider
	local centre = Instance.new("Frame")
	centre.AnchorPoint = Vector2.new(0.5, 0.5)
	centre.Position = UDim2.fromScale(0.5, 0.5)
	centre.Size = UDim2.new(0, 4, 1, -6)
	centre.BackgroundColor3 = UI.Colors.Gold
	centre.BorderSizePixel = 0
	centre.Parent = slider
	local ghost = Instance.new("Frame")
	ghost.AnchorPoint = Vector2.new(0.5, 0.5)
	ghost.Position = UDim2.fromScale(0.5, 0.5)
	ghost.Size = UDim2.fromOffset(14, 14)
	ghost.BackgroundColor3 = UI.Colors.Muted
	ghost.BackgroundTransparency = 0.3
	ghost.BorderSizePixel = 0
	ghost.Visible = false
	ghost.Parent = slider
	UI.Corner(ghost, 7)
	local knob = Instance.new("Frame")
	knob.AnchorPoint = Vector2.new(0.5, 0.5)
	knob.Position = UDim2.fromScale(0.5, 0.5)
	knob.Size = UDim2.fromOffset(26, 26)
	knob.BackgroundColor3 = myColor
	knob.BorderSizePixel = 0
	knob.Parent = slider
	UI.Corner(knob, 13)
	UI.Stroke(knob, UI.Colors.Text, 2)
	s.slider = slider
	s.knob = knob
	s.ghost = ghost

	local function sliderTo(px: number)
		local w = slider.AbsoluteSize.X
		if w <= 0 then
			return
		end
		local frac = math.clamp((px - slider.AbsolutePosition.X) / w, 0, 1)
		setTarget(s, (frac * 2 - 1) * Rules.RANGE)
	end
	table.insert(
		s.conns,
		slider.InputBegan:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
				s.dragging = true
				sliderTo(input.Position.X)
			end
		end)
	)
	table.insert(
		s.conns,
		UserInputService.InputChanged:Connect(function(input)
			if not s.dragging then
				return
			end
			if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
				sliderTo(input.Position.X)
			end
		end)
	)
	table.insert(
		s.conns,
		UserInputService.InputEnded:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
				s.dragging = false
			end
			local k = input.KeyCode
			if k == Enum.KeyCode.A or k == Enum.KeyCode.Left then
				s.keyLeft = false
			elseif k == Enum.KeyCode.D or k == Enum.KeyCode.Right then
				s.keyRight = false
			end
		end)
	)

	-- drop button
	s.dropBtn = UI.Button(gui, "⬇ DROP!", UI.Colors.Red, function()
		sendRelease(s)
	end, {
		Size = UDim2.fromOffset(260, 84),
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -30),
		TextSize = 40,
		Visible = false,
		Rotation = -3,
	})
	TweenService:Create(s.dropBtn, TweenInfo.new(0.45, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { Rotation = 3 }):Play()

	-- view toggle
	s.viewBtn = UI.Button(gui, "🎥 My view", UI.Colors.Blue, function()
		s.viewMode = (s.viewMode == 1) and 2 or 1
		s.viewBtn.Text = (s.viewMode == 1) and "🎥 My view" or "🎥 Follow"
	end, {
		Size = UDim2.fromOffset(140, 48),
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -12, 1, -12),
		TextSize = 22,
	})

	local hint = UI.Label(gui, "SPACE / DROP = release · A/D or drag the bar to steer (it sways!)", 16, {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 12, 1, -12),
		Size = UDim2.new(0.45, 0, 0, 40),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = UI.Colors.Muted,
	})
	hint.TextSize = 16

	-- keyboard
	table.insert(
		s.conns,
		UserInputService.InputBegan:Connect(function(input, processed)
			if processed or s.stopped then
				return
			end
			local k = input.KeyCode
			if k == Enum.KeyCode.Space or k == Enum.KeyCode.Return or k == Enum.KeyCode.E then
				sendRelease(s)
			elseif k == Enum.KeyCode.A or k == Enum.KeyCode.Left then
				s.keyLeft = true
				if myAim(s) and not s.steering then
					s.target = readClaw(s) or s.target
				end
			elseif k == Enum.KeyCode.D or k == Enum.KeyCode.Right then
				s.keyRight = true
				if myAim(s) and not s.steering then
					s.target = readClaw(s) or s.target
				end
			elseif k == Enum.KeyCode.V then
				s.viewMode = (s.viewMode == 1) and 2 or 1
				s.viewBtn.Text = (s.viewMode == 1) and "🎥 My view" or "🎥 Follow"
			end
		end)
	)

	-- per-frame: camera, shake, slider, steering sends, timers
	table.insert(
		s.conns,
		RunService.RenderStepped:Connect(function(dt)
			if s.stopped then
				return
			end
			-- camera follow + shake
			local goal = camGoal(s)
			s.camBase = s.camBase:Lerp(goal, math.clamp(dt * 3, 0, 1))
			local offset = CFrame.new()
			if s.shakeAmp > 0.02 then
				local m = s.shakeAmp
				offset = CFrame.new(s.rng:NextNumber(-m, m), s.rng:NextNumber(-m, m), 0) * CFrame.Angles(0, 0, s.rng:NextNumber(-m, m) * 0.03)
				s.shakeAmp *= math.exp(-5 * dt)
			else
				s.shakeAmp = 0
			end
			workspace.CurrentCamera.CFrame = s.camBase * offset

			-- keyboard steering
			local kd = (s.keyRight and 1 or 0) - (s.keyLeft and 1 or 0)
			if kd ~= 0 and myAim(s) then
				s.steering = true
				setTarget(s, s.target + kd * KEY_SPEED * dt)
			end
			if s.dirty and myAim(s) then
				s.steering = true
			end

			-- slider visuals
			if s.slider.Visible then
				local x = readClaw(s)
				if x then
					local frac = math.clamp((x / Rules.RANGE + 1) / 2, 0, 1)
					s.knob.Position = UDim2.fromScale(frac, 0.5)
					local near = math.abs(x) < Rules.PERFECT_DIST
					s.knob.BackgroundColor3 = near and s.UI.Colors.Gold or s.myColor
				end
				s.ghost.Visible = s.steering == true
				s.ghost.Position = UDim2.fromScale(math.clamp((s.target / Rules.RANGE + 1) / 2, 0, 1), 0.5)
			end

			-- throttled steering send
			local now = os.clock()
			if s.dirty and myAim(s) and now - s.lastSend >= SEND_INTERVAL then
				s.dirty = false
				s.lastSend = now
				s.ctx.send("slide", { x = s.target })
			end

			-- timers
			if s.timer.Visible then
				local left = math.max(0, s.deadline - now)
				local frac = math.clamp(left / math.max(s.total, 0.1), 0, 1)
				s.timerFill.Size = UDim2.fromScale(frac, 1)
				s.timerFill.BackgroundColor3 = (frac < 0.3) and s.UI.Colors.Red or ((frac < 0.6) and s.UI.Colors.Yellow or s.UI.Colors.Green)
			end
			s.clockLabel.Text = "⏱ " .. fmtTime(s.endClock - now)
		end)
	)
end

function C.OnEvent(msg: string, p: any)
	local s = S
	if not s or s.stopped then
		return
	end
	local UI = s.UI
	if type(p) ~= "table" then
		p = {}
	end

	if msg == "state" then
		if type(p.scores) == "table" then
			s.scores = p.scores
		end
		if type(p.combos) == "table" then
			s.combos = p.combos
		end
		if type(p.towerTop) == "number" then
			s.towerTop = p.towerTop
		end
		if type(p.timeLeft) == "number" then
			s.endClock = os.clock() + p.timeLeft
		end
		s.drops = p.drops or s.drops
		s.maxDrops = p.maxDrops or s.maxDrops
		s.tower = p.tower or s.tower
		s.dropsLabel.Text = string.format("🧱 %d/%d", s.drops, s.maxDrops)
		s.towerLabel.Text = string.format("🏗 Tower: %d / %d", s.tower, p.bank or Rules.BANK_HEIGHT)
		updateChips(s)
	elseif msg == "turn" then
		s.turn = p.seat or 0
		s.phase = "fly"
		s.steering = false
		s.dirty = false
		s.keyLeft = false
		s.keyRight = false
		s.dragging = false
		setControls(s, false)
		s.timer.Visible = false
		setActiveChip(s, s.turn)
		s.nowLabel.Text = "NOW: " .. (p.kindName or kindLabel(p.kind))
		s.descLabel.Text = p.kindDesc or ""
		s.nextLabel.Text = "NEXT: " .. (p.nextName or kindLabel(p.nextKind))
		UI.Pop(s.nowLabel.Parent :: GuiObject, 1.1)
		local sd = s.ctx.seats[s.turn]
		if s.turn == s.seat then
			s.info.Text = "YOUR TURN — get ready…"
			UI.Toast("Your turn! 🧱", s.myColor, 1.4)
		else
			s.info.Text = (sd and sd.name or "Someone") .. " is lining up…"
		end
	elseif msg == "aim" then
		s.turn = p.seat or s.turn
		s.phase = "aim"
		s.total = p.duration or Rules.TURN_TIME
		s.deadline = os.clock() + s.total
		s.timer.Visible = true
		s.target = readClaw(s) or 0
		local mine = (s.turn == s.seat)
		setControls(s, mine)
		if mine then
			s.info.Text = "DROP when it's over the tower!"
			UI.Pop(s.dropBtn, 1.2)
			UI.Sound("click", 0.5)
		end
	elseif msg == "drop" then
		s.phase = "drop"
		setControls(s, false)
		s.timer.Visible = false
		s.dragging = false
		s.info.Text = "Look out below!"
	elseif msg == "settle" then
		s.phase = "settle"
		s.total = p.duration or Rules.SETTLE_TIME
		s.deadline = os.clock() + s.total
		s.timer.Visible = true
		s.info.Text = "Settling… will it stand?"
	elseif msg == "result" then
		s.timer.Visible = false
		local sd = s.ctx.seats[p.seat]
		local who = (p.seat == s.seat) and "You" or (sd and sd.name or "Someone")
		local kind = p.kind
		if type(p.seat) == "number" and type(p.score) == "number" then
			s.scores[p.seat] = p.score
		end
		if type(p.seat) == "number" and type(p.combo) == "number" then
			s.combos[p.seat] = p.combo
		end
		updateChips(s)
		if kind == "topple" then
			shake(s, 2.6)
			UI.Banner("TOPPLED!", UI.Colors.Red, 1.6)
			s.info.Text = who .. " toppled the tower! -1"
			s.comboLabel.Text = ""
		elseif kind == "perfect" then
			UI.Banner("PERFECT!", UI.Colors.Gold, 1.3)
			s.info.Text = string.format("%s: PERFECT! +%d", who, p.points or 0)
			shake(s, 0.4)
		elseif kind == "stand" then
			s.info.Text = string.format("%s stacked it! +%d", who, p.points or 0)
			shake(s, 0.25)
		elseif kind == "bank" then
			UI.Banner("SKY HIGH! +" .. tostring(p.points or 0), UI.Colors.Blue, 1.8)
			s.info.Text = who .. " banked a sky-high tower!"
			if p.seat == s.seat then
				UI.Confetti(60)
			end
		elseif kind == "miss" then
			s.info.Text = who .. " missed!"
			if p.seat == s.seat then
				UI.Toast("Missed! Combo lost", UI.Colors.Red, 1.6)
			end
		end
		if (kind == "stand" or kind == "perfect") and type(p.combo) == "number" and p.combo >= 2 then
			s.comboLabel.Text = string.format("🔥 COMBO x%d%s", p.combo, p.comboBonus and "  +1!" or "")
			s.comboLabel.TextColor3 = (sd and sd.color) or UI.Colors.Orange
			UI.Pop(s.comboLabel, 1.5)
			local stamp = os.clock()
			s.comboStamp = stamp
			task.delay(1.8, function()
				if S == s and s.comboStamp == stamp then
					s.comboLabel.Text = ""
				end
			end)
		end
		if type(p.knocked) == "number" and p.knocked > 0 and kind ~= "topple" then
			UI.Toast("Wobble! A block fell off", UI.Colors.PanelLight, 1.6)
		end
	elseif msg == "wind" then
		UI.Toast("💨 WIND GUST!", UI.Colors.Blue, 1.4)
		windStreaks(s, (type(p.dir) == "number" and p.dir) or 1)
		shake(s, 0.5)
	elseif msg == "sfx" then
		if type(p.name) == "string" then
			UI.Sound(p.name, 0.5)
		end
	elseif msg == "winner" then
		s.phase = "over"
		setControls(s, false)
		s.timer.Visible = false
		local mine = (p.seat == s.seat)
		s.info.Text = mine and "YOU WIN! 🎉" or ((p.name or "Someone") .. " wins!")
		if mine then
			UI.Confetti(140)
			UI.Banner("YOU WIN!", UI.Colors.Gold, 2.5)
		else
			UI.Banner((p.name or "Someone") .. " WINS!", UI.Colors.Gold, 2.5)
		end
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
	if s.gui then
		s.gui:Destroy()
	end
	local cam = workspace.CurrentCamera
	cam.CameraType = Enum.CameraType.Custom
	cam.FieldOfView = s.oldFov or 70
	local char = Players.LocalPlayer.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if hum then
		cam.CameraSubject = hum
	end
end

return C
