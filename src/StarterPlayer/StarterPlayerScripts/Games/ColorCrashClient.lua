-- Color Crash (client): over-the-shoulder camera, fanned hand, pickers, timer ring.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Rules = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Rules"):WaitForChild("ColorCrashRules"))

local C = {}

local CARD_W, CARD_H = 112, 160
local RING_DOTS = 28

-- session state (reset in Start)
local ctx, UI, gui
local running = false
local session = 0
local rsConn
local cam, oldCamType, oldFov
local camBase, camTarget
local shakeT, shakeMag = 0, 0
local n, me = 0, 0

local hand = {}
local counts = {}
local top
local curColor = "R"
local turn = 0
local pending = 0
local drew = false
local drawnId = 0
local turnEnds, turnTotal = 0, Rules.TURN_TIME
local crashWin = {}
local catchSeat
local catchable = {}

local cardInfos = {}
local chips = {}
local dots = {}
local timerNum, turnLabel, colorPill, lastLabel, nextLabel
local drawBtn, crashBtn, catchBtn
local colorPicker, swapPicker, swapList
local pickerCallback

local function seatName(i)
	local s = ctx and ctx.seats[i]
	return s and s.name or ("Player " .. tostring(i))
end

local function colorOf(key)
	return Rules.ColorRGB[key] or Rules.ColorRGB.W
end

function C.Shake(mag, dur)
	shakeMag = mag
	shakeT = dur
end

-- hand -----------------------------------------------------------------------

local function canPlayCard(card)
	if turn ~= me then
		return false
	end
	if drew and card.id ~= drawnId then
		return false
	end
	return Rules.CanPlay(card, top, curColor, pending)
end

local function refreshDim()
	for _, info in ipairs(cardInfos) do
		info.dim.Visible = (turn == me) and not canPlayCard(info.card)
	end
end

local function hidePickers()
	if colorPicker then
		colorPicker.Visible = false
	end
	if swapPicker then
		swapPicker.Visible = false
	end
	pickerCallback = nil
end

local function showColorPicker(cb)
	hidePickers()
	pickerCallback = cb
	colorPicker.Visible = true
	UI.Pop(colorPicker, 0.7)
end

local function showSwapPicker(cb)
	hidePickers()
	pickerCallback = cb
	for _, ch in ipairs(swapList:GetChildren()) do
		if ch:IsA("TextButton") then
			ch:Destroy()
		end
	end
	for i = 1, n do
		if i ~= me then
			local seat = ctx.seats[i]
			UI.Button(swapList, seatName(i) .. "  (" .. tostring(counts[i] or 0) .. " cards)", seat.color or UI.Colors.Blue, function()
				local cb2 = pickerCallback
				hidePickers()
				if cb2 then
					cb2(i)
				end
			end, { Size = UDim2.new(1, -10, 0, 52), LayoutOrder = i })
		end
	end
	swapPicker.Visible = true
	UI.Pop(swapPicker, 0.7)
end

local function onCardClick(card)
	if not running then
		return
	end
	if turn ~= me then
		UI.Toast("Wait for your turn!", UI.Colors.Red, 1.2)
		UI.Sound("bad", 0.3)
		return
	end
	if not canPlayCard(card) then
		UI.Toast(pending > 0 and "Stack a Draw 2 or hit DRAW!" or "That card doesn't match!", UI.Colors.Red, 1.2)
		UI.Sound("bad", 0.3)
		return
	end
	if card.color == "W" then
		showColorPicker(function(colorKey)
			ctx.send("play", { cardId = card.id, color = colorKey })
		end)
	elseif card.kind == "swap" then
		showSwapPicker(function(target)
			ctx.send("play", { cardId = card.id, target = target })
		end)
	else
		ctx.send("play", { cardId = card.id })
	end
end

local function renderHand(newIds)
	for _, info in ipairs(cardInfos) do
		info.btn:Destroy()
	end
	cardInfos = {}
	if not gui then
		return
	end
	local holder = gui:FindFirstChild("HandHolder", true)
	if not holder then
		return
	end
	local m = #hand
	local vw = UI.VirtualSize(gui).X
	local avail = math.max(300, math.min(vw * 0.6, 920))
	local spacing = 0
	if m > 1 then
		spacing = math.min(CARD_W * 0.8, (avail - CARD_W) / (m - 1))
	end
	for i, card in ipairs(hand) do
		local off = i - (m + 1) / 2
		local baseX = off * spacing
		local baseY = -6 + math.min(60, off * off * 2.2)
		local rot = math.clamp(off * 3.5, -22, 22)
		local btn = Instance.new("TextButton")
		btn.Name = "Card" .. tostring(card.id)
		btn.AutoButtonColor = false
		btn.Text = ""
		btn.BackgroundTransparency = 1
		btn.AnchorPoint = Vector2.new(0.5, 1)
		btn.Size = UDim2.fromOffset(CARD_W, CARD_H)
		btn.Position = UDim2.new(0.5, baseX, 1, baseY)
		btn.Rotation = rot
		btn.ZIndex = i
		Rules.BuildFace(btn, card)
		local dim = Instance.new("Frame")
		dim.Name = "Dim"
		dim.Size = UDim2.fromScale(1, 1)
		dim.BackgroundColor3 = Color3.fromRGB(10, 8, 20)
		dim.BackgroundTransparency = 0.45
		dim.BorderSizePixel = 0
		dim.ZIndex = 20
		dim.Visible = false
		local dc = Instance.new("UICorner")
		dc.CornerRadius = UDim.new(0.09, 0)
		dc.Parent = dim
		dim.Parent = btn
		btn.MouseEnter:Connect(function()
			btn.ZIndex = 100
			TweenService:Create(btn, TweenInfo.new(0.12, Enum.EasingStyle.Quad), {
				Position = UDim2.new(0.5, baseX, 1, baseY - 55),
				Rotation = 0,
			}):Play()
		end)
		btn.MouseLeave:Connect(function()
			btn.ZIndex = i
			TweenService:Create(btn, TweenInfo.new(0.15, Enum.EasingStyle.Quad), {
				Position = UDim2.new(0.5, baseX, 1, baseY),
				Rotation = rot,
			}):Play()
		end)
		btn.Activated:Connect(function()
			onCardClick(card)
		end)
		btn.Parent = holder
		cardInfos[#cardInfos + 1] = { btn = btn, dim = dim, card = card }
		if newIds and newIds[card.id] then
			UI.Pop(btn, 1.3)
		end
	end
	refreshDim()
end

-- HUD updates -----------------------------------------------------------------

local function updateChips()
	for i = 1, n do
		local ch = chips[i]
		if ch then
			local cnt = counts[i] or 0
			ch.count.Text = tostring(cnt)
			ch.count.TextColor3 = (cnt == 1) and UI.Colors.Red or UI.Colors.Text
			local active = (i == turn)
			ch.stroke.Color = active and UI.Colors.Gold or UI.Colors.Dark
			ch.stroke.Thickness = active and 5 or 3
		end
	end
end

local function updateButtons()
	if not drawBtn then
		return
	end
	local mine = (turn == me)
	if mine and drew then
		drawBtn.Text = "PASS"
	elseif mine and pending > 0 then
		drawBtn.Text = "DRAW " .. tostring(pending)
	else
		drawBtn.Text = "DRAW"
	end
	drawBtn.BackgroundColor3 = mine and UI.Colors.Green or Color3.fromRGB(90, 90, 110)
	if colorPill then
		colorPill.Text = string.upper(Rules.ColorNames[curColor] or "") .. (pending > 0 and ("   +" .. tostring(pending)) or "")
		colorPill.BackgroundColor3 = colorOf(curColor)
	end
	if turnLabel then
		if turn == 0 then
			turnLabel.Text = "GET READY..."
			turnLabel.TextColor3 = UI.Colors.Muted
		elseif mine then
			turnLabel.Text = drew and "PLAY IT OR PASS" or "YOUR TURN"
			turnLabel.TextColor3 = UI.Colors.Gold
		else
			turnLabel.Text = string.upper(seatName(turn)) .. "'S TURN"
			turnLabel.TextColor3 = UI.Colors.Muted
		end
	end
	if nextLabel then
		local dirv = 1
		nextLabel.Text = ""
		local nxt = Rules.NextSeat(turn > 0 and turn or 1, C._dir or dirv, n, 1)
		nextLabel.Text = "Next: " .. seatName(nxt)
	end
end

local function applyState(p)
	counts = p.counts or counts
	top = p.top or top
	curColor = p.color or curColor
	C._dir = p.dir or C._dir or 1
	turn = p.turn or turn
	pending = p.pending or 0
	drew = p.drew and true or false
	drawnId = p.drawnId or 0
	updateChips()
	updateButtons()
	refreshDim()
end

-- UI construction ---------------------------------------------------------------

local function buildChip(parent, i)
	local seat = ctx.seats[i]
	local panel = UI.Panel(parent, { Size = UDim2.fromOffset(150, 58), LayoutOrder = i })
	local stroke = panel:FindFirstChildOfClass("UIStroke")
	local dot = Instance.new("Frame")
	dot.Size = UDim2.fromOffset(14, 14)
	dot.Position = UDim2.fromOffset(8, 8)
	dot.BackgroundColor3 = seat.color or UI.Colors.Blue
	dot.BorderSizePixel = 0
	UI.Corner(dot, 7)
	dot.Parent = panel
	local nm = (i == me) and "You" or seatName(i)
	if #nm > 12 then
		nm = string.sub(nm, 1, 12)
	end
	UI.Label(panel, nm, 16, {
		Position = UDim2.fromOffset(26, 2),
		Size = UDim2.new(1, -30, 0, 22),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextScaled = true,
	})
	local count = UI.Label(panel, "7", 30, {
		Position = UDim2.fromOffset(0, 22),
		Size = UDim2.new(1, 0, 0, 34),
	})
	chips[i] = { count = count, stroke = stroke }
end

local function buildTimer(parent)
	local ring = Instance.new("Frame")
	ring.Name = "TimerRing"
	ring.AnchorPoint = Vector2.new(1, 0)
	ring.Position = UDim2.new(1, -24, 0, 92)
	ring.Size = UDim2.fromOffset(92, 92)
	ring.BackgroundColor3 = UI.Colors.Panel
	ring.BorderSizePixel = 0
	UI.Corner(ring, 46)
	UI.Stroke(ring, UI.Colors.Dark, 3)
	ring.Parent = parent
	for k = 0, RING_DOTS - 1 do
		local a = k / RING_DOTS * math.pi * 2 - math.pi / 2
		local d = Instance.new("Frame")
		d.AnchorPoint = Vector2.new(0.5, 0.5)
		d.Position = UDim2.fromScale(0.5 + math.cos(a) * 0.42, 0.5 + math.sin(a) * 0.42)
		d.Size = UDim2.fromOffset(8, 8)
		d.BackgroundColor3 = UI.Colors.Green
		d.BorderSizePixel = 0
		UI.Corner(d, 4)
		d.Parent = ring
		dots[#dots + 1] = d
	end
	timerNum = UI.Label(ring, "15", 32, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.6, 0.5),
		TextScaled = true,
	})
end

local function buildPickers(parent)
	colorPicker = UI.Panel(parent, {
		Name = "ColorPicker",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.45),
		Size = UDim2.fromOffset(420, 250),
		Visible = false,
		ZIndex = 50,
	})
	UI.Label(colorPicker, "PICK A COLOUR!", 30, { Position = UDim2.fromOffset(0, 10), ZIndex = 51 })
	local keys = Rules.COLORS
	for k, key in ipairs(keys) do
		local col = (k - 1) % 2
		local row = math.floor((k - 1) / 2)
		UI.Button(colorPicker, string.upper(Rules.ColorNames[key]), colorOf(key), function()
			local cb = pickerCallback
			hidePickers()
			if cb then
				cb(key)
			end
		end, {
			Size = UDim2.fromOffset(180, 66),
			Position = UDim2.fromOffset(20 + col * 200, 70 + row * 78),
			ZIndex = 51,
		})
	end
	UI.Button(colorPicker, "x", UI.Colors.Red, function()
		hidePickers()
	end, { Size = UDim2.fromOffset(36, 36), Position = UDim2.new(1, -44, 0, 6), ZIndex = 52, TextSize = 20 })

	swapPicker = UI.Panel(parent, {
		Name = "SwapPicker",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.45),
		Size = UDim2.fromOffset(380, 300),
		Visible = false,
		ZIndex = 50,
	})
	UI.Label(swapPicker, "SWAP HANDS WITH...", 28, { Position = UDim2.fromOffset(0, 10), ZIndex = 51 })
	swapList = Instance.new("Frame")
	swapList.BackgroundTransparency = 1
	swapList.Position = UDim2.fromOffset(10, 56)
	swapList.Size = UDim2.new(1, -20, 1, -66)
	swapList.ZIndex = 51
	swapList.Parent = swapPicker
	UI.List(swapList, 8)
	UI.Button(swapPicker, "x", UI.Colors.Red, function()
		hidePickers()
	end, { Size = UDim2.fromOffset(36, 36), Position = UDim2.new(1, -44, 0, 6), ZIndex = 52, TextSize = 20 })
end

local function buildGui()
	gui = UI.Screen("ColorCrashUI", 10)

	-- top bar of players
	local bar = Instance.new("Frame")
	bar.Name = "TopBar"
	bar.BackgroundTransparency = 1
	bar.AnchorPoint = Vector2.new(0.5, 0)
	bar.Position = UDim2.new(0.5, 0, 0, 10)
	bar.Size = UDim2.new(0.9, 0, 0, 62)
	bar.Parent = gui
	UI.List(bar, 10, true)
	for i = 1, n do
		buildChip(bar, i)
	end

	colorPill = UI.Label(gui, "RED", 26, {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 82),
		Size = UDim2.fromOffset(240, 40),
		BackgroundTransparency = 0,
		BackgroundColor3 = colorOf(curColor),
	})
	UI.Corner(colorPill, 20)
	nextLabel = UI.Label(gui, "", 18, {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 126),
		Size = UDim2.fromOffset(300, 24),
		TextColor3 = UI.Colors.Muted,
	})
	lastLabel = UI.Label(gui, "", 18, {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 150),
		Size = UDim2.fromOffset(400, 24),
		TextColor3 = UI.Colors.Muted,
	})

	buildTimer(gui)

	turnLabel = UI.Label(gui, "", 38, {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -200),
		Size = UDim2.fromOffset(500, 46),
		TextColor3 = UI.Colors.Gold,
	})

	local holder = Instance.new("Frame")
	holder.Name = "HandHolder"
	holder.BackgroundTransparency = 1
	holder.AnchorPoint = Vector2.new(0.5, 1)
	holder.Position = UDim2.new(0.5, 0, 1, 0)
	holder.Size = UDim2.new(1, 0, 0, 230)
	holder.Parent = gui

	drawBtn = UI.Button(gui, "DRAW", UI.Colors.Green, function()
		if turn ~= me then
			UI.Toast("Wait for your turn!", UI.Colors.Red, 1.2)
			return
		end
		if drew then
			ctx.send("pass", {})
		else
			ctx.send("draw", {})
		end
	end, {
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -24, 1, -30),
		Size = UDim2.fromOffset(190, 80),
		TextSize = 34,
	})

	crashBtn = UI.Button(gui, "CRASH!", UI.Colors.Red, function()
		ctx.send("crash", {})
	end, {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 24, 1, -30),
		Size = UDim2.fromOffset(220, 90),
		TextSize = 42,
		Visible = false,
	})

	catchBtn = UI.Button(gui, "CATCH!", UI.Colors.Orange, function()
		if catchSeat then
			ctx.send("catch", { target = catchSeat })
		end
	end, {
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -24, 1, -126),
		Size = UDim2.fromOffset(220, 74),
		TextSize = 30,
		Visible = false,
	})

	buildPickers(gui)
end

-- camera ----------------------------------------------------------------------------

local function setupCamera()
	cam = workspace.CurrentCamera
	if not cam then
		return
	end
	oldCamType = cam.CameraType
	oldFov = cam.FieldOfView
	local center = ctx.origin.Position
	local d = Rules.SeatDir(ctx.origin, me, n)
	local side = Vector3.new(d.Z, 0, -d.X)
	local pos = center + d * 27 + side * 3 + Vector3.new(0, 16, 0)
	camTarget = center + Vector3.new(0, 4.5, 0)
	camBase = pos
	cam.CameraType = Enum.CameraType.Scriptable
	cam.FieldOfView = 62
	cam.CFrame = CFrame.lookAt(camBase, camTarget)
end

local function onRender(dt)
	if not running then
		return
	end
	-- camera sway + shake
	if cam and camBase then
		local t = os.clock()
		local off = Vector3.new(math.sin(t * 0.5) * 0.4, math.sin(t * 0.7) * 0.25, 0)
		if shakeT > 0 then
			shakeT -= dt
			local m = shakeMag * math.max(0, shakeT)
			off += Vector3.new((math.random() - 0.5) * m, (math.random() - 0.5) * m, (math.random() - 0.5) * m)
		end
		cam.CFrame = CFrame.lookAt(camBase + off, camTarget)
	end
	-- timer ring
	local remain = math.max(0, turnEnds - os.clock())
	local frac = math.clamp(remain / math.max(0.1, turnTotal), 0, 1)
	local lit = math.ceil(frac * RING_DOTS)
	local col
	if turn ~= me then
		col = Color3.fromRGB(140, 150, 200)
	elseif frac > 0.5 then
		col = UI.Colors.Green
	elseif frac > 0.25 then
		col = UI.Colors.Yellow
	else
		col = UI.Colors.Red
	end
	for k, d in ipairs(dots) do
		if k <= lit then
			d.BackgroundColor3 = col
			d.BackgroundTransparency = 0
		else
			d.BackgroundTransparency = 0.85
		end
	end
	if timerNum then
		timerNum.Text = tostring(math.ceil(remain))
	end
end

local function refreshCatchBtn(prefer)
	if not catchBtn then
		return
	end
	if prefer and catchable[prefer] and prefer ~= me then
		catchSeat = prefer
	elseif not (catchSeat and catchable[catchSeat]) then
		catchSeat = nil
		for i = 1, n do
			if catchable[i] then
				catchSeat = i
				break
			end
		end
	end
	if catchSeat then
		catchBtn.Text = "CATCH " .. string.upper(string.sub(seatName(catchSeat), 1, 8)) .. "!"
		catchBtn.Visible = true
	else
		catchBtn.Visible = false
	end
end

-- contract --------------------------------------------------------------------------

function C.Start(context)
	if running then
		C.Stop()
	end
	ctx = context
	UI = ctx.UI
	running = true
	n = #ctx.seats
	me = ctx.seatIndex
	hand, counts, top = {}, {}, nil
	curColor, turn, pending, drew, drawnId = "R", 0, 0, false, 0
	turnEnds, turnTotal = 0, Rules.TURN_TIME
	crashWin, catchSeat, catchable = {}, nil, {}
	cardInfos, chips, dots = {}, {}, {}
	pickerCallback = nil
	shakeT, shakeMag = 0, 0
	C._dir = 1
	for i = 1, n do
		counts[i] = Rules.START_HAND
	end
	buildGui()
	setupCamera()
	rsConn = RunService.RenderStepped:Connect(onRender)
	updateChips()
	updateButtons()
	-- pulse the CRASH button while it is showing
	session += 1
	local mySession = session
	task.spawn(function()
		while running and session == mySession do
			if crashBtn and crashBtn.Parent and crashBtn.Visible then
				UI.Pop(crashBtn, 1.12)
			end
			if catchBtn and catchBtn.Parent and catchBtn.Visible then
				UI.Pop(catchBtn, 1.12)
			end
			task.wait(0.6)
		end
	end)
end

function C.OnEvent(msg, p)
	if not running or type(p) ~= "table" then
		return
	end
	if msg == "hand" then
		local old = {}
		for _, c in ipairs(hand) do
			old[c.id] = true
		end
		hand = p.cards or {}
		local fresh = {}
		for _, c in ipairs(hand) do
			if not old[c.id] then
				fresh[c.id] = true
			end
		end
		renderHand(fresh)
	elseif msg == "state" then
		applyState(p)
	elseif msg == "turn" then
		turn = p.seat or turn
		turnTotal = p.time or Rules.TURN_TIME
		turnEnds = os.clock() + turnTotal
		updateChips()
		updateButtons()
		refreshDim()
		if turn == me then
			UI.Banner("YOUR TURN!", UI.Colors.Green, 0.9)
			UI.Sound("pop", 0.4)
		else
			hidePickers()
		end
	elseif msg == "play" then
		UI.Sound("swoosh", 0.5)
		if p.card and lastLabel then
			lastLabel.Text = seatName(p.seat) .. " played " .. Rules.Name(p.card)
		end
		if p.seat == me then
			hidePickers()
		end
	elseif msg == "draw" then
		UI.Sound("click", 0.3)
	elseif msg == "banner" then
		local col = colorOf(p.color)
		UI.Banner(tostring(p.text or ""), col, 1.3)
		if p.shake then
			C.Shake(2.5, 0.6)
			UI.Sound("hit", 0.6)
		else
			UI.Sound("pop", 0.4)
		end
	elseif msg == "crashWindow" then
		local s = p.seat
		crashWin[s] = os.clock() + (p.time or Rules.CRASH_WINDOW)
		if s == me then
			crashBtn.Visible = true
			UI.Toast("ONE CARD LEFT - hit CRASH!", UI.Colors.Red, 2)
		else
			UI.Toast(seatName(s) .. " has ONE card!", UI.Colors.Orange, 1.8)
		end
	elseif msg == "catchable" then
		if p.seat == me then
			crashBtn.Visible = false
		else
			catchable[p.seat] = true
			refreshCatchBtn(p.seat)
			UI.Pop(catchBtn, 1.3)
		end
	elseif msg == "catchClear" then
		crashWin[p.seat] = nil
		catchable[p.seat] = nil
		if p.seat == me then
			crashBtn.Visible = false
		end
		refreshCatchBtn()
	elseif msg == "crashCalled" then
		UI.Sound("coin", 0.5)
		catchable[p.seat] = nil
		if p.seat == me then
			crashBtn.Visible = false
		end
		refreshCatchBtn()
	elseif msg == "caught" then
		UI.Sound("bad", 0.5)
		if p.seat == me then
			UI.Toast("Caught! You forgot to say CRASH! (+2)", UI.Colors.Red, 2.5)
			C.Shake(1.5, 0.4)
		else
			UI.Toast(seatName(p.by) .. " caught " .. seatName(p.seat) .. "!", UI.Colors.Orange, 2)
		end
	elseif msg == "reshuffle" then
		UI.Toast("Deck reshuffled!", UI.Colors.Blue, 1.5)
	elseif msg == "notice" then
		UI.Toast(tostring(p.text or ""), UI.Colors.PanelLight, 2)
	elseif msg == "win" then
		hidePickers()
		catchable, catchSeat = {}, nil
		crashBtn.Visible = false
		catchBtn.Visible = false
		local name = (p.seat == me) and "YOU" or string.upper(seatName(p.seat))
		UI.Banner(p.timeUp and ("TIME! " .. name .. " LEAD" .. (p.seat == me and "" or "S")) or (name .. (p.seat == me and " WIN!" or " WINS!")), UI.Colors.Gold, 3)
		UI.Confetti(p.seat == me and 140 or 60)
		UI.Sound("win", 0.6)
	end
end

function C.Stop()
	running = false
	if rsConn then
		rsConn:Disconnect()
		rsConn = nil
	end
	if gui then
		gui:Destroy()
		gui = nil
	end
	cardInfos, chips, dots = {}, {}, {}
	if cam then
		cam.CameraType = Enum.CameraType.Custom
		if oldFov then
			cam.FieldOfView = oldFov
		end
		local char = Players.LocalPlayer.Character
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if hum then
			cam.CameraSubject = hum
		end
	end
	cam = nil
end

return C
