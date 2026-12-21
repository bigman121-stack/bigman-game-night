-- Dash Home — client module: HUD, overhead camera, roll / pawn buttons, timer.
-- Pawns can also be clicked/tapped directly in 3D (ClickDetectors live on the server).

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local C = {}
local S = nil -- active session

local TURN_TIME = 15

local function seatDir(seat: number)
	local sx, sz = -1, -1
	for _ = 2, seat do
		sx, sz = -sz, sx
	end
	return sx, sz
end

-- mode 1 = angled view from your corner, mode 2 = near top-down
local function viewCF(s, mode: number): CFrame
	local cam = workspace.CurrentCamera
	local vs = cam.ViewportSize
	local aspect = vs.X / math.max(vs.Y, 1)
	local k = math.clamp(1.8 / aspect, 1, 2.4)
	local sx, sz = seatDir(s.seat)
	local pos
	if mode == 1 then
		pos = Vector3.new(sx * 85 * k, 120 * k, sz * 85 * k)
	else
		pos = Vector3.new(sx * 20, 250 * k, sz * 20)
	end
	return s.ctx.origin * CFrame.lookAt(pos, Vector3.new(0, 4, 0))
end

local function tweenCamera(s, mode: number)
	local cam = workspace.CurrentCamera
	if s.camTween then
		s.camTween:Cancel()
	end
	s.camGoal = viewCF(s, mode)
	s.camTween = TweenService:Create(cam, TweenInfo.new(1.4, Enum.EasingStyle.Quint, Enum.EasingDirection.Out), { CFrame = s.camGoal })
	s.camTween:Play()
end

local function shake(s)
	if s.shaking or s.stopped then
		return
	end
	if s.camTween and s.camTween.PlaybackState == Enum.PlaybackState.Playing then
		return
	end
	s.shaking = true
	local cam = workspace.CurrentCamera
	local goal = s.camGoal
	local rng = Random.new()
	task.spawn(function()
		for k = 1, 10 do
			if s.stopped then
				return
			end
			local m = (1 - k / 10) * 2.2
			cam.CFrame = goal * CFrame.new(rng:NextNumber(-m, m), rng:NextNumber(-m, m), 0)
			task.wait(0.03)
		end
		if not s.stopped then
			cam.CFrame = goal
		end
		s.shaking = false
	end)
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

local function updateHome(s)
	if not s.pawns then
		return
	end
	for i, chip in ipairs(s.chips) do
		local pw = s.pawns[i]
		if pw then
			local home = 0
			for j = 1, 4 do
				if pw[j] == 57 then
					home += 1
				end
			end
			chip.home.Text = string.format("🏠 %d/4", home)
		end
	end
end

local function clearMoveRow(s)
	for _, ch in ipairs(s.moveRow:GetChildren()) do
		if ch:IsA("TextButton") then
			ch:Destroy()
		end
	end
	s.moveRow.Visible = false
	s.legalSet = {}
end

local function sendMove(s, pawn: number)
	if s.stopped or s.phase ~= "move" or s.turn ~= s.seat or not s.legalSet[pawn] then
		return
	end
	s.phase = "sent"
	clearMoveRow(s)
	s.ctx.send("move", { pawn = pawn })
end

local function sendRoll(s)
	if s.stopped or s.phase ~= "roll" or s.turn ~= s.seat then
		return
	end
	s.phase = "sent"
	s.rollBtn.Visible = false
	s.ctx.send("roll")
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
		total = TURN_TIME,
		legalSet = {},
		chips = {},
	}
	S = s
	local myColor = ctx.seats[s.seat] and ctx.seats[s.seat].color or UI.Colors.Green

	-- camera
	local cam = workspace.CurrentCamera
	s.oldFov = cam.FieldOfView
	cam.CameraType = Enum.CameraType.Scriptable
	cam.FieldOfView = 60
	tweenCamera(s, 1)

	-- HUD
	local gui = UI.Screen("DashHomeUI", 10)
	s.gui = gui

	local bar = Instance.new("Frame")
	bar.Name = "TurnBar"
	bar.BackgroundTransparency = 1
	bar.AnchorPoint = Vector2.new(0.5, 0)
	bar.Position = UDim2.new(0.5, 0, 0, 8)
	bar.Size = UDim2.new(0.92, 0, 0, 58)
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
		nm.Size = UDim2.new(1, -56, 0.55, 0)
		nm.Text = (i == s.seat) and (sd.name .. " (you)") or sd.name
		nm.TextScaled = true
		nm.TextXAlignment = Enum.TextXAlignment.Left
		nm.Font = UI.Font
		nm.TextColor3 = UI.Colors.Text
		nm.Parent = frame
		local home = Instance.new("TextLabel")
		home.BackgroundTransparency = 1
		home.Position = UDim2.new(0, 52, 0.55, 0)
		home.Size = UDim2.new(1, -56, 0.4, 0)
		home.Text = "🏠 0/4"
		home.TextScaled = true
		home.TextXAlignment = Enum.TextXAlignment.Left
		home.Font = UI.BodyFont
		home.TextColor3 = UI.Colors.Muted
		home.Parent = frame
		s.chips[i] = { frame = frame, home = home }
	end

	s.info = UI.Label(gui, "Get ready to dash home!", 28, {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -176),
		Size = UDim2.new(0.9, 0, 0, 38),
	})

	-- timer
	local timer = UI.Panel(gui, {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -146),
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

	-- roll button
	s.rollBtn = UI.Button(gui, "🎲 ROLL!", UI.Colors.Green, function()
		sendRoll(s)
	end, {
		Size = UDim2.fromOffset(260, 84),
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -50),
		TextSize = 40,
		Visible = false,
		Rotation = -3,
	})
	TweenService:Create(s.rollBtn, TweenInfo.new(0.45, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { Rotation = 3 }):Play()

	-- pawn buttons
	local row = Instance.new("Frame")
	row.Name = "MoveRow"
	row.BackgroundTransparency = 1
	row.AnchorPoint = Vector2.new(0.5, 1)
	row.Position = UDim2.new(0.5, 0, 1, -50)
	row.Size = UDim2.new(0.95, 0, 0, 84)
	row.Visible = false
	row.Parent = gui
	UI.List(row, 10, true)
	s.moveRow = row

	-- last roll
	local dicePanel = UI.Panel(gui, {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -12, 0.5, 0),
		Size = UDim2.fromOffset(96, 96),
		BackgroundColor3 = UI.Colors.PanelLight,
	})
	s.diceNum = UI.Label(dicePanel, "🎲", 56, {
		Size = UDim2.fromScale(1, 1),
		TextScaled = true,
	})
	s.dicePanel = dicePanel

	-- view toggle
	UI.Button(gui, "🎥 View", UI.Colors.Blue, function()
		s.viewMode = (s.viewMode == 1) and 2 or 1
		tweenCamera(s, s.viewMode)
	end, {
		Size = UDim2.fromOffset(120, 48),
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -12, 1, -12),
		TextSize = 22,
	})

	local hint = UI.Label(gui, "Click a glowing pawn, or tap its button (keys 1-4). SPACE = roll.", 16, {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 12, 1, -12),
		Size = UDim2.new(0.5, 0, 0, 40),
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
			if k == Enum.KeyCode.Space or k == Enum.KeyCode.R then
				sendRoll(s)
			elseif k == Enum.KeyCode.One then
				sendMove(s, 1)
			elseif k == Enum.KeyCode.Two then
				sendMove(s, 2)
			elseif k == Enum.KeyCode.Three then
				sendMove(s, 3)
			elseif k == Enum.KeyCode.Four then
				sendMove(s, 4)
			end
		end)
	)

	-- timer loop
	task.spawn(function()
		while not s.stopped do
			if timer.Visible then
				local left = math.max(0, s.deadline - os.clock())
				local frac = math.clamp(left / math.max(s.total, 1), 0, 1)
				fill.Size = UDim2.fromScale(frac, 1)
				fill.BackgroundColor3 = (frac < 0.3) and UI.Colors.Red or ((frac < 0.6) and UI.Colors.Yellow or UI.Colors.Green)
			end
			task.wait(0.1)
		end
	end)

	s.myColor = myColor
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
		s.pawns = p.pawns
		updateHome(s)
	elseif msg == "turn" then
		s.turn = p.seat
		s.phase = p.phase
		s.total = p.duration or TURN_TIME
		s.deadline = os.clock() + s.total
		s.timer.Visible = true
		setActiveChip(s, p.seat)
		local mine = (p.seat == s.seat)
		clearMoveRow(s)
		s.rollBtn.Visible = mine and p.phase == "roll"
		local sd = s.ctx.seats[p.seat]
		if mine and p.phase == "roll" then
			s.info.Text = "YOUR TURN — HIT ROLL!"
			UI.Toast("Your turn!", s.myColor, 1.4)
		elseif mine and p.phase == "move" then
			s.info.Text = "PICK A PAWN — click it or use the buttons"
			if type(p.legal) == "table" then
				for _, inf in ipairs(p.legal) do
					s.legalSet[inf.pawn] = true
					local label
					if inf.home then
						label = string.format("Pawn %d\n🏠 HOME!", inf.pawn)
					elseif inf.cap then
						label = string.format("Pawn %d\n💥 BONK!", inf.pawn)
					elseif inf.from == -1 then
						label = string.format("Pawn %d\n🚀 LEAVE BASE", inf.pawn)
					else
						label = string.format("Pawn %d\n➡ +%d", inf.pawn, p.roll or 0)
					end
					local pawnIdx = inf.pawn
					UI.Button(s.moveRow, label, s.myColor, function()
						sendMove(s, pawnIdx)
					end, { Size = UDim2.fromOffset(128, 76), TextSize = 20, LayoutOrder = pawnIdx })
				end
				s.moveRow.Visible = true
			end
		else
			s.info.Text = (sd and sd.name or "Someone") .. " is playing…"
		end
	elseif msg == "rollstart" then
		s.phase = "rolling"
		s.rollBtn.Visible = false
		clearMoveRow(s)
		s.timer.Visible = false
		s.info.Text = "Rolling…"
	elseif msg == "rolled" then
		local sd = s.ctx.seats[p.seat]
		s.diceNum.Text = tostring(p.value or "?")
		if sd then
			s.dicePanel.BackgroundColor3 = sd.color:Lerp(Color3.new(0, 0, 0), 0.3)
		end
		UI.Pop(s.dicePanel, 1.4)
	elseif msg == "banner" then
		if type(p.text) == "string" then
			UI.Banner(p.text, p.color, p.seconds)
		end
	elseif msg == "sfx" then
		if type(p.name) == "string" then
			UI.Sound(p.name, 0.5)
		end
	elseif msg == "bonk" then
		shake(s)
	elseif msg == "place" then
		local sd = s.ctx.seats[p.seat]
		UI.Toast(string.format("%s finished #%d!", sd and sd.name or "Someone", p.place or 0), sd and sd.color, 2.5)
	elseif msg == "winner" then
		s.phase = "over"
		s.rollBtn.Visible = false
		clearMoveRow(s)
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
	if s.camTween then
		s.camTween:Cancel()
	end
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
