-- Trivia Showdown — client module: question panel, answer buttons (tap or keys
-- 1-4 / A-D), timer ring, power-ups, leaderboard, stage camera.
-- The correct answer is only known after the server's "reveal" event.

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Questions = require(Shared:WaitForChild("Rules"):WaitForChild("TriviaQuestions"))

local C = {}
local S = nil -- active session

local RING_SEGMENTS = 36
local LETTERS = { "A", "B", "C", "D" }
local POWER_ORDER = { "fifty", "steal", "double" }

local function powerDefs(UI)
	return {
		fifty = { name = "50/50", desc = "Removes two wrong answers", color = UI.Colors.Blue },
		steal = { name = "Steal", desc = "Right answer while behind? Take 300 from the leader", color = UI.Colors.Purple },
		double = { name = "Double", desc = "Your next correct answer scores double", color = UI.Colors.Orange },
	}
end

local KEYS = {
	[Enum.KeyCode.One] = 1,
	[Enum.KeyCode.Two] = 2,
	[Enum.KeyCode.Three] = 3,
	[Enum.KeyCode.Four] = 4,
	[Enum.KeyCode.A] = 1,
	[Enum.KeyCode.B] = 2,
	[Enum.KeyCode.C] = 3,
	[Enum.KeyCode.D] = 4,
}

-- Camera: behind your own podium, looking at the big screen.
local function applyCamera(s)
	local cam = workspace.CurrentCamera
	if not cam or s.stopped then
		return
	end
	local n = #s.ctx.seats
	local a = math.rad((s.ctx.seatIndex - (n + 1) / 2) * 24)
	local vs = cam.ViewportSize
	local aspect = vs.X / math.max(vs.Y, 1)
	local k = math.clamp(1.8 / aspect, 1, 1.5)
	local from = Vector3.new(54 * k * math.sin(a), 15 + (k - 1) * 12, 54 * k * math.cos(a))
	cam.CameraType = Enum.CameraType.Scriptable
	cam.CFrame = s.ctx.origin * CFrame.lookAt(from, Vector3.new(0, 16, -12))
end

local function seatName(s, seat: number): string
	local info = s.ctx.seats[seat]
	return info and tostring(info.name) or ("Seat " .. tostring(seat))
end

local function seatColor(s, seat: number): Color3
	local info = s.ctx.seats[seat]
	return info and info.color or Color3.new(1, 1, 1)
end

-- UI ------------------------------------------------------------------------------

local function buildRing(s, parent: Instance)
	local ring = Instance.new("Frame")
	ring.Name = "Ring"
	ring.BackgroundTransparency = 1
	ring.AnchorPoint = Vector2.new(1, 0)
	ring.Position = UDim2.new(1, -16, 0, 12)
	ring.Size = UDim2.fromOffset(96, 96)
	ring.Parent = parent
	local disc = s.UI.Panel(ring, { Size = UDim2.fromScale(1, 1), BackgroundColor3 = s.UI.Colors.Dark, BackgroundTransparency = 0.25 })
	local discCorner = disc:FindFirstChildOfClass("UICorner")
	if discCorner then
		discCorner.CornerRadius = UDim.new(0.5, 0)
	end
	s.ringSegs = {}
	for k = 1, RING_SEGMENTS do
		local ang = (k - 1) / RING_SEGMENTS * 2 * math.pi
		local seg = Instance.new("Frame")
		seg.AnchorPoint = Vector2.new(0.5, 0.5)
		seg.Size = UDim2.fromOffset(6, 13)
		seg.BorderSizePixel = 0
		seg.BackgroundColor3 = s.UI.Colors.Green
		seg.Position = UDim2.new(0.5, math.sin(ang) * 38, 0.5, -math.cos(ang) * 38)
		seg.Rotation = math.deg(ang)
		seg.Parent = ring
		s.ringSegs[k] = seg
	end
	s.ringLabel = s.UI.Label(ring, "", 32, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.6, 0.4),
		TextScaled = true,
	})
end

local function setRing(s, remaining: number, duration: number)
	local frac = math.clamp(remaining / math.max(duration, 0.1), 0, 1)
	local count = math.ceil(frac * RING_SEGMENTS)
	local UI = s.UI
	local color = UI.Colors.Green
	if frac <= 0.25 then
		color = UI.Colors.Red
	elseif frac <= 0.5 then
		color = UI.Colors.Yellow
	end
	for k, seg in ipairs(s.ringSegs) do
		seg.Visible = k <= count
		seg.BackgroundColor3 = color
	end
	s.ringLabel.Text = tostring(math.max(0, math.ceil(remaining)))
end

local function clearBoard(s)
	if s.board then
		s.board:Destroy()
		s.board = nil
	end
end

local function showBoard(s, title: string, standings, big: boolean)
	local UI = s.UI
	clearBoard(s)
	local rows = #standings
	local panel = UI.Panel(s.gui, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.45),
		Size = UDim2.fromOffset(big and 480 or 440, 72 + rows * 46),
		ZIndex = 5,
	})
	UI.Label(panel, title, 30, {
		Position = UDim2.fromOffset(0, 10),
		TextColor3 = UI.Colors.Gold,
		ZIndex = 6,
	})
	for rank, e in ipairs(standings) do
		local row = UI.Panel(panel, {
			Position = UDim2.new(0, 12, 0, 56 + (rank - 1) * 46),
			Size = UDim2.new(1, -24, 0, 40),
			BackgroundColor3 = (e.seat == s.ctx.seatIndex) and UI.Colors.PanelLight or UI.Colors.Bg,
			ZIndex = 6,
		})
		local bar = Instance.new("Frame")
		bar.BorderSizePixel = 0
		bar.BackgroundColor3 = seatColor(s, e.seat)
		bar.Size = UDim2.new(0, 10, 1, 0)
		bar.ZIndex = 7
		bar.Parent = row
		UI.Label(row, ("%d. %s"):format(rank, seatName(s, e.seat)), 22, {
			Position = UDim2.fromOffset(18, 4),
			Size = UDim2.new(0.55, 0, 1, -8),
			TextXAlignment = Enum.TextXAlignment.Left,
			ZIndex = 7,
		})
		local gain = s.lastGain[e.seat] or 0
		local extra = gain > 0 and ("  +" .. tostring(gain)) or ""
		UI.Label(row, UI.Comma(e.score) .. extra, 22, {
			Position = UDim2.new(0.5, 0, 0, 4),
			Size = UDim2.new(0.5, -10, 1, -8),
			TextXAlignment = Enum.TextXAlignment.Right,
			TextColor3 = UI.Colors.Gold,
			ZIndex = 7,
		})
	end
	UI.Pop(panel, 1.1)
	s.board = panel
end

local function updatePowerButton(s)
	local btn = s.powerBtn
	if not btn then
		return
	end
	local defs = powerDefs(s.UI)
	if not s.power then
		btn.Visible = false
		return
	end
	local d = defs[s.power]
	btn.Visible = true
	if s.powerUsed then
		btn.Text = d.name .. "\n(used)"
		btn.BackgroundColor3 = s.UI.Colors.PanelLight
	else
		btn.Text = d.name .. "\n" .. (s.phase == "question" and "tap to use" or "ready")
		btn.BackgroundColor3 = d.color
	end
	if s.armed then
		s.armedLabel.Text = (s.armed == "double") and "DOUBLE armed: next right answer x2" or "STEAL armed: right answer while behind"
		s.armedLabel.Visible = true
	else
		s.armedLabel.Visible = false
	end
end

local function markChoice(s, k: number)
	for i, b in ipairs(s.buttons) do
		local st = b:FindFirstChildOfClass("UIStroke")
		if st then
			st.Color = (i == k) and Color3.new(1, 1, 1) or s.UI.Colors.Dark
			st.Thickness = (i == k) and 6 or 3
		end
	end
end

local function resetButtons(s)
	s.hidden = {}
	for _, b in ipairs(s.buttons) do
		b.Visible = true
		b.BackgroundTransparency = 0
		b.TextTransparency = 0
		local st = b:FindFirstChildOfClass("UIStroke")
		if st then
			st.Color = s.UI.Colors.Dark
			st.Thickness = 3
		end
	end
end

local function answer(s, k: number)
	if s.stopped or s.phase ~= "question" or s.myChoice or s.hidden[k] then
		return
	end
	s.myChoice = k
	markChoice(s, k)
	s.ctx.send("answer", { round = s.round, choice = k })
	s.UI.Sound("click", 0.4)
	updatePowerButton(s)
end

local function usePower(s)
	if s.stopped or s.phase ~= "question" or not s.power or s.powerUsed or s.myChoice or s.usePending then
		return
	end
	s.usePending = true
	s.ctx.send("use", { round = s.round, power = s.power })
end

local function buildUI(s)
	local UI = s.UI
	local gui = UI.Screen("TriviaUI", 5)
	s.gui = gui

	-- question panel (top centre)
	local top = UI.Panel(gui, {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 12),
		Size = UDim2.new(0.56, 0, 0, 124),
	})
	local pc = Instance.new("UISizeConstraint")
	pc.MinSize = Vector2.new(300, 100)
	pc.MaxSize = Vector2.new(900, 140)
	pc.Parent = top
	s.catLabel = UI.Label(top, "TRIVIA SHOWDOWN", 20, {
		Position = UDim2.fromOffset(10, 4),
		Size = UDim2.new(1, -20, 0, 26),
		TextColor3 = UI.Colors.Gold,
	})
	s.qLabel = UI.Label(top, "Get ready!", 30, {
		Position = UDim2.fromOffset(10, 32),
		Size = UDim2.new(1, -20, 1, -40),
		TextScaled = true,
	})
	local tsc = Instance.new("UITextSizeConstraint")
	tsc.MaxTextSize = 34
	tsc.MinTextSize = 12
	tsc.Parent = s.qLabel

	buildRing(s, gui)

	-- round / score chip (top left)
	local chip = UI.Panel(gui, {
		Position = UDim2.fromOffset(16, 12),
		Size = UDim2.fromOffset(190, 76),
	})
	s.roundLabel = UI.Label(chip, "Question 0/10", 20, { Position = UDim2.fromOffset(0, 6) })
	s.scoreLabel = UI.Label(chip, "0 pts", 28, {
		Position = UDim2.fromOffset(0, 36),
		TextColor3 = UI.Colors.Gold,
	})

	s.answeredLabel = UI.Label(gui, "", 18, {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 142),
		Size = UDim2.fromOffset(300, 26),
		TextColor3 = UI.Colors.Muted,
	})

	-- answer buttons (bottom)
	local holder = Instance.new("Frame")
	holder.Name = "Answers"
	holder.BackgroundTransparency = 1
	holder.AnchorPoint = Vector2.new(0.5, 1)
	holder.Position = UDim2.new(0.5, 0, 1, -14)
	holder.Size = UDim2.new(0.8, 0, 0, 170)
	holder.Parent = gui
	local hc = Instance.new("UISizeConstraint")
	hc.MaxSize = Vector2.new(1000, 190)
	hc.MinSize = Vector2.new(300, 130)
	hc.Parent = holder
	local grid = Instance.new("UIGridLayout")
	grid.CellSize = UDim2.new(0.49, 0, 0.47, 0)
	grid.CellPadding = UDim2.new(0.02, 0, 0.06, 0)
	grid.SortOrder = Enum.SortOrder.LayoutOrder
	grid.HorizontalAlignment = Enum.HorizontalAlignment.Center
	grid.VerticalAlignment = Enum.VerticalAlignment.Center
	grid.Parent = holder
	local colors = { UI.Colors.Red, UI.Colors.Blue, UI.Colors.Green, UI.Colors.Yellow }
	s.buttons = {}
	for k = 1, 4 do
		local idx = k
		local b = UI.Button(holder, LETTERS[k], colors[k], function()
			answer(s, idx)
		end, { LayoutOrder = k, TextScaled = true, TextWrapped = true })
		local pad = Instance.new("UIPadding")
		pad.PaddingLeft = UDim.new(0, 12)
		pad.PaddingRight = UDim.new(0, 12)
		pad.PaddingTop = UDim.new(0, 6)
		pad.PaddingBottom = UDim.new(0, 6)
		pad.Parent = b
		local tc = Instance.new("UITextSizeConstraint")
		tc.MaxTextSize = 26
		tc.MinTextSize = 10
		tc.Parent = b
		s.buttons[k] = b
	end

	-- power-up button (left)
	s.powerBtn = UI.Button(gui, "", UI.Colors.Blue, function()
		usePower(s)
	end, {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 16, 0.5, 0),
		Size = UDim2.fromOffset(140, 72),
		TextSize = 22,
		TextWrapped = true,
		Visible = false,
	})
	s.armedLabel = UI.Label(gui, "", 18, {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -196),
		Size = UDim2.fromOffset(460, 26),
		TextColor3 = UI.Colors.Gold,
		Visible = false,
	})

	-- power-up picker (centre)
	local defs = powerDefs(UI)
	local pick = UI.Panel(gui, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.45),
		Size = UDim2.fromOffset(560, 270),
		Visible = false,
		ZIndex = 5,
	})
	UI.Label(pick, "Choose your power-up!", 30, {
		Position = UDim2.fromOffset(0, 10),
		TextColor3 = UI.Colors.Gold,
		ZIndex = 6,
	})
	s.pickTimer = UI.Label(pick, "", 20, { Position = UDim2.fromOffset(0, 50), Size = UDim2.new(1, 0, 0, 26), ZIndex = 6 })
	local row = Instance.new("Frame")
	row.BackgroundTransparency = 1
	row.Position = UDim2.fromOffset(10, 86)
	row.Size = UDim2.new(1, -20, 1, -98)
	row.ZIndex = 6
	row.Parent = pick
	UI.List(row, 10, true)
	s.pickButtons = {}
	for _, key in ipairs(POWER_ORDER) do
		local d = defs[key]
		local b = UI.Button(row, d.name .. "\n" .. d.desc, d.color, function()
			if s.stopped or s.power or s.phase ~= "pick" then
				return
			end
			s.ctx.send("pick", { power = key })
			for k2, other in pairs(s.pickButtons) do
				other.BackgroundTransparency = (k2 == key) and 0 or 0.6
			end
		end, {
			Size = UDim2.new(0.32, 0, 1, 0),
			TextSize = 18,
			TextWrapped = true,
			ZIndex = 7,
		})
		s.pickButtons[key] = b
	end
	s.pickPanel = pick
end

-- Events --------------------------------------------------------------------------

local function onReveal(s, p)
	s.phase = "reveal"
	s.timing = false
	local UI = s.UI
	local answerIdx = p.answer
	for k, b in ipairs(s.buttons) do
		local st = b:FindFirstChildOfClass("UIStroke")
		if k == answerIdx then
			if st then
				st.Color = UI.Colors.Green
				st.Thickness = 8
			end
			UI.Pop(b, 1.12)
		else
			b.BackgroundTransparency = 0.7
			b.TextTransparency = 0.5
		end
	end
	s.lastGain = {}
	local mine = nil
	for _, r in ipairs(p.results or {}) do
		s.lastGain[r.seat] = r.gained
		if r.seat == s.ctx.seatIndex then
			mine = r
		end
	end
	if mine then
		s.scoreLabel.Text = UI.Comma(mine.score) .. " pts"
		UI.Pop(s.scoreLabel, 1.2)
		if mine.correct then
			UI.Banner("+" .. UI.Comma(mine.gained), UI.Colors.Green, 1.5)
			UI.Sound("win", 0.4)
			if mine.streakBonus then
				UI.Toast("Streak bonus! x2", UI.Colors.Orange, 2.5)
			elseif mine.streak and mine.streak >= 1 then
				UI.Toast(("Streak: %d in a row"):format(mine.streak), UI.Colors.PanelLight, 2)
			end
			if mine.doubled then
				UI.Toast("DOUBLE power-up! x2", UI.Colors.Orange, 2.5)
			end
		else
			UI.Banner(mine.choice == 0 and "TOO SLOW!" or "WRONG!", UI.Colors.Red, 1.4)
			UI.Sound("bad", 0.4)
		end
		if mine.stole and mine.stole > 0 then
			UI.Toast("You stole " .. tostring(mine.stole) .. " points!", UI.Colors.Purple, 3)
		end
		if mine.lost and mine.lost > 0 then
			UI.Toast("Someone stole " .. tostring(mine.lost) .. " of your points!", UI.Colors.Red, 3)
		end
	end
	updatePowerButton(s)
end

function C.Start(ctx)
	if S then
		C.Stop()
	end
	local s = {
		ctx = ctx,
		UI = ctx.UI,
		stopped = false,
		phase = "setup",
		round = 0,
		duration = 15,
		t0 = 0,
		timing = false,
		power = nil,
		powerUsed = false,
		armed = nil,
		usePending = false,
		myChoice = nil,
		hidden = {},
		lastGain = {},
		conns = {},
		pickEnd = 0,
	}
	S = s
	buildUI(s)
	applyCamera(s)
	setRing(s, 15, 15)
	s.ringLabel.Text = ""
	updatePowerButton(s)

	table.insert(s.conns, UserInputService.InputBegan:Connect(function(input, processed)
		if processed or s.stopped then
			return
		end
		local k = KEYS[input.KeyCode]
		if k then
			answer(s, k)
		end
	end))

	task.spawn(function()
		while not s.stopped do
			if s.timing then
				local rem = s.duration - (os.clock() - s.t0)
				setRing(s, rem, s.duration)
			end
			if s.pickPanel.Visible then
				s.pickTimer.Text = ("Auto-pick in %ds"):format(math.max(0, math.ceil(s.pickEnd - os.clock())))
			end
			task.wait(0.1)
		end
	end)
end

function C.OnEvent(msg, p)
	local s = S
	if not s or s.stopped or type(p) ~= "table" then
		return
	end
	local UI = s.UI
	if msg == "intro" then
		UI.Banner("TRIVIA SHOWDOWN!", UI.Colors.Gold, 1.6)
		UI.Sound("swoosh", 0.4)
	elseif msg == "pick" then
		s.phase = "pick"
		s.pickEnd = os.clock() + (tonumber(p.seconds) or 10)
		s.pickPanel.Visible = true
		UI.Pop(s.pickPanel, 1.1)
		s.qLabel.Text = "Pick a power-up while the stage warms up!"
	elseif msg == "power" then
		local changed = s.power ~= p.power
		s.power = p.power
		if changed then
			s.powerUsed = false
		end
		s.pickPanel.Visible = false
		local d = powerDefs(UI)[p.power]
		if d and changed then
			UI.Toast(((p.granted and "Power-up granted: " or "Power-up locked in: ") .. d.name), d.color, 3)
		end
		updatePowerButton(s)
	elseif msg == "card" then
		s.phase = "card"
		s.timing = false
		s.pickPanel.Visible = false
		clearBoard(s)
		applyCamera(s)
		local cat = Questions.GetCategory(tostring(p.category))
		s.round = tonumber(p.round) or s.round
		s.catLabel.Text = cat.icon .. "  " .. cat.name
		s.catLabel.TextColor3 = cat.color
		s.qLabel.Text = ""
		s.roundLabel.Text = ("Question %d/%d"):format(s.round, tonumber(p.total) or 10)
		s.answeredLabel.Text = ""
		s.myChoice = nil
		resetButtons(s)
		for k, b in ipairs(s.buttons) do
			b.Text = LETTERS[k]
		end
		UI.Banner(cat.icon .. " " .. cat.name .. " " .. cat.icon, cat.color, 1.9)
		UI.Sound("swoosh", 0.4)
		updatePowerButton(s)
	elseif msg == "round" then
		s.phase = "question"
		s.round = tonumber(p.round) or s.round
		s.duration = tonumber(p.duration) or 15
		s.t0 = os.clock()
		s.timing = true
		s.myChoice = nil
		s.usePending = false
		resetButtons(s)
		s.qLabel.Text = tostring(p.question)
		local choices = p.choices
		if type(choices) == "table" then
			for k, b in ipairs(s.buttons) do
				b.Text = LETTERS[k] .. "   " .. tostring(choices[k])
			end
		end
		applyCamera(s)
		updatePowerButton(s)
	elseif msg == "ack" then
		local k = tonumber(p.choice)
		if k and k >= 1 and k <= 4 then
			s.myChoice = k
			markChoice(s, k)
		end
	elseif msg == "hidden" then
		if type(p.hide) == "table" then
			for _, k in ipairs(p.hide) do
				local b = s.buttons[k]
				if b then
					s.hidden[k] = true
					b.BackgroundTransparency = 0.8
					b.TextTransparency = 0.7
					b.Text = "---"
				end
			end
		end
	elseif msg == "armed" then
		s.armed = p.armed
		updatePowerButton(s)
	elseif msg == "powerUsed" then
		s.powerUsed = true
		s.usePending = false
		UI.Sound("coin", 0.5)
		updatePowerButton(s)
	elseif msg == "answered" then
		s.answeredLabel.Text = ("Answered: %d/%d"):format(tonumber(p.count) or 0, tonumber(p.total) or 0)
	elseif msg == "reveal" then
		onReveal(s, p)
	elseif msg == "board" then
		s.phase = "board"
		showBoard(s, ("Leaderboard - after Q%d"):format(tonumber(p.round) or s.round), p.standings or {}, false)
	elseif msg == "final" then
		s.phase = "final"
		s.timing = false
		s.lastGain = {}
		local standings = p.standings or {}
		showBoard(s, "FINAL RESULTS", standings, true)
		local winner = tonumber(p.winner)
		if winner then
			local mine = winner == s.ctx.seatIndex
			UI.Banner(mine and "YOU WIN!" or (seatName(s, winner) .. " WINS!"), UI.Colors.Gold, 2.5)
		end
		UI.Confetti(120)
		UI.Sound("win", 0.6)
	end
end

function C.Stop()
	local s = S
	if not s then
		return
	end
	s.stopped = true
	S = nil
	for _, c in ipairs(s.conns) do
		c:Disconnect()
	end
	s.conns = {}
	if s.gui then
		s.gui:Destroy()
	end
	local cam = workspace.CurrentCamera
	if cam then
		cam.CameraType = Enum.CameraType.Custom
		local ch = Players.LocalPlayer.Character
		local hum = ch and ch:FindFirstChildOfClass("Humanoid")
		if hum then
			cam.CameraSubject = hum
		end
	end
end

return C
