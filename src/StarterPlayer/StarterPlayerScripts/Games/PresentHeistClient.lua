-- Present Heist — client module.
-- HUD (timer/phase, live banked leaderboard, sack meter, home pointer), STEAL/RAID
-- and DASH buttons + E / Q hotkeys, intro camera sweep, and 3D/floating feedback.
-- Server is authoritative for every score, pickup, steal and cooldown.

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local R = require(Shared:WaitForChild("Rules"):WaitForChild("PresentHeistRules"))

local C = {}
local S = nil -- active session

local C3 = Color3.fromRGB

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function flatDist(a: Vector3, b: Vector3): number
	return (flat(a) - flat(b)).Magnitude
end

local function seatName(s, seat: any): string
	local sd = type(seat) == "number" and s.ctx.seats[seat]
	return sd and sd.name or "Someone"
end

local function seatColor(s, seat: any): Color3
	local sd = type(seat) == "number" and s.ctx.seats[seat]
	return sd and sd.color or s.UI.Colors.PanelLight
end

local function localRoot(): BasePart?
	local ch = Players.LocalPlayer.Character
	local r = ch and ch:FindFirstChild("HumanoidRootPart")
	if r and r:IsA("BasePart") then
		return r
	end
	return nil
end

local function restoreCam()
	local cam = workspace.CurrentCamera
	if cam then
		cam.CameraType = Enum.CameraType.Custom
		local ch = Players.LocalPlayer.Character
		local hum = ch and ch:FindFirstChildOfClass("Humanoid")
		if hum then
			cam.CameraSubject = hum
			hum.CameraOffset = Vector3.zero
		end
	end
end

-- Root part of a seat's character or bot rig (for client-only hints / popups).
local function rootOfSeat(s, seat: number): BasePart?
	if seat == s.seat then
		return localRoot()
	end
	local info = s.ctx.seats[seat]
	if not info then
		return nil
	end
	if not info.isBot and (info.userId or 0) > 0 then
		local p = Players:GetPlayerByUserId(info.userId)
		local ch = p and p.Character
		local r = ch and ch:FindFirstChild("HumanoidRootPart")
		if r and r:IsA("BasePart") then
			return r
		end
	end
	-- Bot rig (also used for a leaver's seat, whose ctx.seats isBot stays false).
	local rigs = s.ctx.folder and s.ctx.folder:FindFirstChild("Rigs")
	local m = rigs and rigs:FindFirstChild("HeistBot_" .. seat)
	if not m then
		m = s.ctx.folder and s.ctx.folder:FindFirstChild("HeistBot_" .. seat, true)
	end
	local r = m and m:FindFirstChild("HumanoidRootPart")
	if r and r:IsA("BasePart") then
		return r
	end
	return nil
end

local function markerAt(s, pos: Vector3, text: string, color: Color3, dur: number)
	if s.stopped or typeof(pos) ~= "Vector3" then
		return
	end
	local att = Instance.new("Attachment")
	att.Parent = workspace.Terrain
	att.WorldPosition = pos
	table.insert(s.markers, att)
	local bb = Instance.new("BillboardGui")
	bb.Size = UDim2.fromOffset(200, 44)
	bb.AlwaysOnTop = true
	bb.LightInfluence = 0
	bb.MaxDistance = 220
	bb.StudsOffset = Vector3.new(0, 2, 0)
	bb.Parent = att
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Size = UDim2.fromScale(1, 1)
	l.Text = text
	l.TextScaled = true
	l.Font = s.UI.Font
	l.TextColor3 = color
	l.TextStrokeTransparency = 0.15
	l.Parent = bb
	TweenService:Create(bb, TweenInfo.new(dur or 1.4, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { StudsOffset = Vector3.new(0, 9, 0) }):Play()
	task.delay((dur or 1.4) * 0.6, function()
		if l.Parent then
			TweenService:Create(l, TweenInfo.new(0.5), { TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
		end
	end)
	task.delay((dur or 1.4) + 0.2, function()
		if att.Parent then
			att:Destroy()
		end
	end)
end

local TIPS = {
	"Tip: Gold presents with light beams are worth 3 gifts!",
	"Tip: Big sacks get robbed — bank often at YOUR sleigh!",
	"Tip: Press E (or STEAL) near a rival to snatch their gifts!",
	"Tip: Sneak into a rival's sleigh ring and press RAID to steal banked loot!",
	"Tip: Press Q (or DASH) to burst away with your haul!",
	"Tip: Follow your sleigh's colored light beam to find home fast!",
}

-- Contextual STEAL / RAID button state (purely a hint; server validates).
local function actionContext(s)
	local now = os.clock()
	local r = localRoot()
	local myPos = r and r.Position
	if not myPos or s.phase ~= "play" or s.over then
		return { kind = "none", label = "🤏 STEAL (E)", color = s.UI.Colors.PanelLight, target = nil }
	end
	-- 1. Inside a rival's sleigh ring that has banked presents?
	local raidTarget, raidDist = nil, math.huge
	for j = 1, #s.ctx.seats do
		if j ~= s.seat and s.stashPos[j] and (s.banked[j] or 0) >= 1 then
			local d = flatDist(myPos, s.stashPos[j])
			if d <= R.BANK_RADIUS + 1 and d < raidDist then
				raidTarget, raidDist = j, d
			end
		end
	end
	local raidCd = math.max(0, (s.raidReadyAt or 0) - now)
	if raidTarget and raidCd <= 0 then
		local myCarried = s.carried[s.seat] or 0
		if myCarried >= s.carryCap then
			return { kind = "full", label = "🎒 SACK FULL — BANK!", color = s.UI.Colors.Orange, target = nil }
		end
		return {
			kind = "stash",
			label = "🏴‍☠️ RAID SLEIGH (E)",
			color = s.UI.Colors.Orange,
			target = raidTarget,
			amount = math.min(s.banked[raidTarget] or 0, R.STASH_RAID_AMOUNT),
		}
	end

	-- 2. Nearby rival carrying presents?
	local bestSeat, bestD = nil, R.STEAL_RANGE
	for j = 1, #s.ctx.seats do
		if j ~= s.seat and (s.carried[j] or 0) > 0 then
			local rt = rootOfSeat(s, j)
			if rt then
				local d = flatDist(myPos, rt.Position)
				if d <= bestD then
					bestD, bestSeat = d, j
				end
			end
		end
	end
	if bestSeat then
		local perSteal = s.finalHeist and R.FINAL_STEAL_AMOUNT or R.STEAL_AMOUNT
		local amt = math.min(s.carried[bestSeat] or 0, perSteal)
		local myCarried = s.carried[s.seat] or 0
		if myCarried >= s.carryCap then
			return { kind = "full", label = "🎒 SACK FULL — BANK!", color = s.UI.Colors.Orange, target = nil }
		end
		return { kind = "steal", label = ("🤏 STEAL %d (E)"):format(amt), color = s.UI.Colors.Green, target = bestSeat, amount = amt }
	end

	if raidTarget and raidCd > 0 then
		return { kind = "cooldown", label = ("⏳ RAID %ds"):format(math.ceil(raidCd)), color = s.UI.Colors.PanelLight, target = nil }
	end
	return { kind = "none", label = "🤏 STEAL (E)", color = s.UI.Colors.PanelLight, target = nil }
end

local function doSteal(s)
	if s.stopped or s.over or s.phase ~= "play" then
		return
	end
	local ctxInfo = actionContext(s)
	if ctxInfo.kind == "full" then
		local now = os.clock()
		if now - (s.lastFullToast or 0) > 2 then
			s.lastFullToast = now
			s.UI.Toast("🎒 Sack is full! Run to YOUR sleigh ring to bank your presents.", s.UI.Colors.Orange, 2)
		end
		return
	end
	if ctxInfo.kind == "cooldown" then
		return
	end
	s.UI.Pop(s.stealBtn, 1.1)
	if ctxInfo.target then
		s.ctx.send("steal", { target = ctxInfo.target })
	else
		s.ctx.send("steal")
	end
end

local function doDash(s)
	if s.stopped or s.over or s.phase ~= "play" then
		return
	end
	if os.clock() < (s.dashReadyAt or 0) then
		return
	end
	s.ctx.send("dash")
end

local function refreshScoreboard(s)
	if not s.rows then
		return
	end
	local order = {}
	for i = 1, #s.ctx.seats do
		table.insert(order, i)
	end
	table.sort(order, function(x, y)
		local bx, by = s.banked[x] or 0, s.banked[y] or 0
		if bx ~= by then
			return bx > by
		end
		return x < y
	end)
	for rank, seat in ipairs(order) do
		local row = s.rows[seat]
		if row then
			row.frame.LayoutOrder = rank
			local crown = seat == s.leader and "👑 " or ""
			row.name.Text = ("%d  %s%s"):format(rank, crown, seatName(s, seat))
			row.name.TextColor3 = seat == s.seat and C3(255, 230, 120) or seatColor(s, seat):Lerp(Color3.new(1, 1, 1), 0.4)
			row.score.Text = ("🎒%d  🏠%d"):format(s.carried[seat] or 0, s.banked[seat] or 0)
			row.frame.BackgroundTransparency = seat == s.seat and 0.15 or 0.55
		end
	end
end

local function updateButtons(s, now: number)
	local left = math.max(0, s.endsAt - now)
	if s.phase == "play" or s.phase == "intro" then
		s.timerLabel.Text = R.FormatTime(left)
	end
	if s.phase == "play" and left <= 10 then
		s.timerLabel.TextColor3 = s.UI.Colors.Red
	elseif s.finalHeist then
		s.timerLabel.TextColor3 = C3(255, 150, 70)
	else
		s.timerLabel.TextColor3 = s.UI.Colors.Text
	end

	local ctxInfo = actionContext(s)
	s.stealBtn.Text = ctxInfo.label
	s.stealBtn.BackgroundColor3 = ctxInfo.color

	local dashLeft = math.max(0, (s.dashReadyAt or 0) - now)
	if dashLeft > 0.05 and s.phase == "play" then
		s.dashBtn.Text = ("💨 DASH %ds"):format(math.ceil(dashLeft))
		s.dashBtn.BackgroundColor3 = s.UI.Colors.PanelLight
	else
		s.dashBtn.Text = "💨 DASH (Q)"
		s.dashBtn.BackgroundColor3 = s.UI.Colors.Blue
	end
end

local function buildUI(s)
	local UI = s.UI
	local gui = UI.Screen("PresentHeistUI", 10)
	s.gui = gui

	-- Red hit flash (non-interactive so clicks pass straight through).
	local flash = Instance.new("Frame")
	flash.Name = "Flash"
	flash.Size = UDim2.fromScale(1, 1)
	flash.BackgroundColor3 = C3(255, 50, 60)
	flash.BackgroundTransparency = 1
	flash.BorderSizePixel = 0
	flash.Active = false
	flash.ZIndex = 20
	flash.Parent = gui
	s.flash = flash

	-- Top timer panel.
	local top = UI.Panel(gui, {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 8),
		Size = UDim2.fromOffset(300, 88),
		BackgroundColor3 = C3(24, 54, 46),
	})
	s.phaseLabel = UI.Label(top, "GET READY", 18, { Position = UDim2.fromOffset(0, 4), Size = UDim2.new(1, 0, 0, 24), TextColor3 = C3(150, 240, 195) })
	s.timerLabel = UI.Label(top, R.FormatTime(R.PLAY_TIME), 40, { Position = UDim2.fromOffset(0, 24), Size = UDim2.new(1, 0, 0, 42) })
	s.subLabel = UI.Label(top, "Most banked presents wins", 14, { Position = UDim2.fromOffset(0, 66), Size = UDim2.new(1, 0, 0, 20), Font = UI.BodyFont, TextColor3 = UI.Colors.Muted })

	-- Live scoreboard (top right; rows sorted via LayoutOrder, never rebuilt).
	local n = #s.ctx.seats
	local board = UI.Panel(gui, {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -14, 0, 10),
		Size = UDim2.fromOffset(252, 42 + n * 28 + 8),
		BackgroundColor3 = C3(24, 34, 42),
	})
	UI.Label(board, "🏆 PRESENT HEIST SCORES", 17, { Position = UDim2.fromOffset(10, 6), Size = UDim2.new(1, -20, 0, 26), TextColor3 = UI.Colors.Gold })
	local list = Instance.new("Frame")
	list.Position = UDim2.fromOffset(8, 36)
	list.Size = UDim2.new(1, -16, 1, -42)
	list.BackgroundTransparency = 1
	list.Parent = board
	local lay = UI.List(list, 4)
	lay.SortOrder = Enum.SortOrder.LayoutOrder

	s.rows = {}
	for i = 1, n do
		local row = Instance.new("Frame")
		row.Size = UDim2.new(1, 0, 0, 24)
		row.BackgroundColor3 = C3(14, 22, 30)
		row.BackgroundTransparency = 0.4
		row.LayoutOrder = i
		row.Parent = list
		UI.Corner(row, 6)
		local nameL = UI.Label(row, tostring(i) .. "  " .. seatName(s, i), 14, {
			Position = UDim2.fromOffset(8, 0), Size = UDim2.new(1, -104, 1, 0),
			TextXAlignment = Enum.TextXAlignment.Left, TextWrapped = false,
		})
		local scoreL = UI.Label(row, "🎒0  🏠0", 14, {
			AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -6, 0, 0), Size = UDim2.fromOffset(100, 24),
			TextXAlignment = Enum.TextXAlignment.Right, TextColor3 = UI.Colors.Gold,
		})
		s.rows[i] = { frame = row, name = nameL, score = scoreL }
	end

	-- Sack & home panel (bottom-left).
	local sackBox = UI.Panel(gui, {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 16, 1, -16),
		Size = UDim2.fromOffset(300, 128),
		BackgroundColor3 = C3(24, 34, 46),
	})
	s.sackLabel = UI.Label(sackBox, ("🎒 Sack: 0 / %d"):format(s.carryCap), 20, { Position = UDim2.fromOffset(14, 6), Size = UDim2.new(1, -28, 0, 28), TextXAlignment = Enum.TextXAlignment.Left })
	local barBack = Instance.new("Frame")
	barBack.Position = UDim2.fromOffset(14, 38)
	barBack.Size = UDim2.new(1, -28, 0, 16)
	barBack.BackgroundColor3 = UI.Colors.Dark
	barBack.BorderSizePixel = 0
	barBack.Parent = sackBox
	UI.Corner(barBack, 8)
	local barFill = Instance.new("Frame")
	barFill.Size = UDim2.fromScale(0, 1)
	barFill.BackgroundColor3 = UI.Colors.Green
	barFill.BorderSizePixel = 0
	barFill.Parent = barBack
	UI.Corner(barFill, 8)
	s.barFill = barFill
	s.bankLabel = UI.Label(sackBox, "🏠 Banked: 0", 26, { Position = UDim2.fromOffset(14, 58), Size = UDim2.new(1, -28, 0, 34), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = UI.Colors.Gold })

	-- Home pointer: pure Frame arrow (no font glyph issues) + distance label.
	local arrowHold = Instance.new("Frame")
	arrowHold.Position = UDim2.fromOffset(16, 98)
	arrowHold.Size = UDim2.fromOffset(26, 26)
	arrowHold.BackgroundTransparency = 1
	arrowHold.Parent = sackBox
	local shaft = Instance.new("Frame")
	shaft.AnchorPoint = Vector2.new(0.5, 0.5)
	shaft.Position = UDim2.new(0.5, 0, 0.5, 2)
	shaft.Size = UDim2.fromOffset(5, 20)
	shaft.BackgroundColor3 = UI.Colors.Gold
	shaft.BorderSizePixel = 0
	shaft.Parent = arrowHold
	for _, rot in ipairs({ -45, 45 }) do
		local bar = Instance.new("Frame")
		bar.AnchorPoint = Vector2.new(0.5, 0.5)
		bar.Position = UDim2.new(0.5, 0, 0, 7)
		bar.Size = UDim2.fromOffset(5, 13)
		bar.Rotation = rot
		bar.BackgroundColor3 = UI.Colors.Gold
		bar.BorderSizePixel = 0
		bar.Parent = arrowHold
	end
	s.homeArrow = arrowHold
	s.homeLabel = UI.Label(sackBox, "Follow your color beam to your sleigh", 14, { Position = UDim2.fromOffset(48, 98), Size = UDim2.new(1, -60, 0, 26), Font = UI.BodyFont, TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = UI.Colors.Muted })

	-- Action buttons (bottom-right, thumb friendly).
	s.stealBtn = UI.Button(gui, "🤏 STEAL (E)", UI.Colors.PanelLight, function()
		doSteal(s)
	end, { AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -18, 1, -96), Size = UDim2.fromOffset(224, 76), TextSize = 23 })
	s.dashBtn = UI.Button(gui, "💨 DASH (Q)", UI.Colors.Blue, function()
		doDash(s)
	end, { AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -18, 1, -22), Size = UDim2.fromOffset(224, 62), TextSize = 21 })

	-- Rotating tips bottom-centre.
	s.tipLabel = UI.Label(gui, TIPS[1], 15, {
		AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -18), Size = UDim2.fromOffset(420, 28),
		Font = UI.BodyFont, TextColor3 = UI.Colors.Muted,
	})

	table.insert(s.conns, UserInputService.InputBegan:Connect(function(input, processed)
		if processed or s.stopped then
			return
		end
		if input.KeyCode == Enum.KeyCode.E then
			doSteal(s)
		elseif input.KeyCode == Enum.KeyCode.Q then
			doDash(s)
		end
	end))
end

function C.Start(ctx)
	if S then
		C.Stop()
	end
	local s = {
		ctx = ctx,
		UI = ctx.UI,
		seat = ctx.seatIndex,
		conns = {},
		markers = {},
		rows = nil,
		stashPos = {},
		banked = {},
		carried = {},
		wanted = {},
		leader = 0,
		carryCap = R.CARRY_CAP,
		phase = "ready",
		endsAt = os.clock() + R.PLAY_TIME,
		finalHeist = false,
		over = false,
		stopped = false,
		dashReadyAt = 0,
		raidReadyAt = 0,
		lastFailToast = 0,
		tipIdx = 1,
		tipAt = os.clock() + 7,
		camTween = nil,
	}
	for i = 1, #ctx.seats do
		s.banked[i] = 0
		s.carried[i] = 0
	end
	S = s
	buildUI(s)

	-- HUD update loop (10 Hz).
	task.spawn(function()
		while not s.stopped do
			local now = os.clock()
			updateButtons(s, now)
			local myCarried = s.carried[s.seat] or 0
			s.sackLabel.Text = ("🎒 Sack: %d / %d"):format(myCarried, s.carryCap)
			s.sackLabel.TextColor3 = myCarried >= s.carryCap and s.UI.Colors.Orange or s.UI.Colors.Text
			s.barFill.Size = UDim2.fromScale(math.clamp(myCarried / math.max(s.carryCap, 1), 0, 1), 1)
			s.barFill.BackgroundColor3 = myCarried >= s.carryCap and s.UI.Colors.Orange or (myCarried >= s.carryCap * 0.7 and s.UI.Colors.Yellow or s.UI.Colors.Green)
			s.bankLabel.Text = "🏠 Banked: " .. (s.banked[s.seat] or 0)

			-- Home arrow points toward my sleigh relative to camera view.
			local stHome = s.stashPos[s.seat]
			local me = localRoot()
			local cam = workspace.CurrentCamera
			if stHome and me and cam and s.phase ~= "over" then
				local toHome = flat(stHome - me.Position)
				local dist = toHome.Magnitude
				s.homeLabel.Text = dist <= R.BANK_RADIUS and "YOU'RE HOME — banking!" or ("Home: %dm (follow arrow)"):format(math.floor(dist))
				if dist > 1 then
					local right = flat(cam.CFrame.RightVector)
					local fwd = flat(cam.CFrame.LookVector)
					local dir = toHome.Unit
					local angle = math.deg(math.atan2(dir:Dot(right), dir:Dot(fwd)))
					s.homeArrow.Rotation = angle
				end
			end

			if s.phase == "play" and now >= s.tipAt then
				s.tipIdx = (s.tipIdx % #TIPS) + 1
				s.tipLabel.Text = TIPS[s.tipIdx]
				s.tipAt = now + 8
			end
			task.wait(0.1)
		end
	end)
end

local function startIntroCamera(s)
	local cam = workspace.CurrentCamera
	if not cam or s.stopped then
		return
	end
	if s.camTween then
		s.camTween:Cancel()
	end
	local origin = s.ctx.origin.Position
	cam.CameraType = Enum.CameraType.Scriptable
	cam.CFrame = CFrame.new(origin + Vector3.new(0, 165, 175), origin)
	s.camTween = TweenService:Create(cam, TweenInfo.new(R.INTRO_TIME, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut), {
		CFrame = CFrame.new(origin + Vector3.new(55, 95, 115), origin),
	})
	s.camTween:Play()
end

function C.OnEvent(msg: string, payload: any)
	local s = S
	if not s or s.stopped then
		return
	end
	local UI = s.UI
	local p = type(payload) == "table" and payload or {}

	if msg == "setup" then
		if type(p.stashes) == "table" then
			for _, st in ipairs(p.stashes) do
				if type(st) == "table" and type(st.seat) == "number" and typeof(st.pos) == "Vector3" then
					s.stashPos[st.seat] = st.pos
				end
			end
		end
		if type(p.carryCap) == "number" then
			s.carryCap = p.carryCap
		end
	elseif msg == "phase" then
		if p.phase == "intro" then
			s.phase = "intro"
			s.endsAt = os.clock() + (tonumber(p.left) or R.INTRO_TIME)
			s.phaseLabel.Text = "🦹 GET READY!"
			s.phaseLabel.TextColor3 = UI.Colors.Gold
			s.subLabel.Text = "Grab presents, rob sacks, raid sleighs!"
			startIntroCamera(s)
		elseif p.phase == "play" then
			s.phase = "play"
			s.endsAt = os.clock() + (tonumber(p.left) or R.PLAY_TIME)
			s.phaseLabel.Text = "🦹 HEIST IN PROGRESS!"
			s.phaseLabel.TextColor3 = C3(140, 255, 190)
			s.subLabel.Text = "Walk over gifts • E steal • Q dash"
			if s.camTween then
				s.camTween:Cancel()
				s.camTween = nil
			end
			restoreCam()
			UI.Banner("🦹 STEAL THE MOST PRESENTS!", UI.Colors.Gold, 2)
		end
	elseif msg == "sync" then
		if type(p.banked) == "table" then
			for i = 1, #s.ctx.seats do
				s.banked[i] = tonumber(p.banked[i]) or s.banked[i] or 0
			end
		end
		if type(p.carried) == "table" then
			for i = 1, #s.ctx.seats do
				s.carried[i] = tonumber(p.carried[i]) or s.carried[i] or 0
			end
		end
		if type(p.left) == "number" and s.phase == "play" and not s.over then
			s.endsAt = os.clock() + p.left
		end
		s.leader = tonumber(p.leader) or 0
		s.finalHeist = p.final == true or s.finalHeist
		if s.finalHeist and s.phase == "play" and not s.over then
			s.phaseLabel.Text = "🔥 FINAL HEIST — 2x STEALS!"
			s.phaseLabel.TextColor3 = C3(255, 110, 80)
		end
		refreshScoreboard(s)
	elseif msg == "banner" then
		if type(p.text) == "string" then
			UI.Banner(p.text, typeof(p.color) == "Color3" and p.color or UI.Colors.Gold, 2.2)
			UI.Sound("swoosh", 0.5)
		end
	elseif msg == "airdrop" then
		UI.Toast("🎁 Parachute presents are dropping across the village — grab the gold ones!", UI.Colors.Gold, 3.5)
		UI.Sound("win", 0.35)
	elseif msg == "final" then
		UI.Sound("win", 0.6)
		UI.Confetti(40)
	elseif msg == "toast" then
		if type(p.text) == "string" then
			UI.Toast(p.text, UI.Colors.PanelLight, 2.5)
		end
	elseif msg == "stole" then
		local amount = tonumber(p.amount) or 0
		local thiefSeat, victimSeat = tonumber(p.seat), tonumber(p.victim)
		if thiefSeat then
			local r = rootOfSeat(s, thiefSeat)
			if r then
				markerAt(s, r.Position + Vector3.new(0, 2, 0), "+" .. amount .. " 🎁", C3(120, 255, 150), 1.3)
			end
		end
		if p.kind == "stash" and victimSeat and s.stashPos[victimSeat] then
			markerAt(s, s.stashPos[victimSeat] + Vector3.new(0, 5, 0), "🚨 -" .. amount, C3(255, 100, 90), 1.6)
		elseif victimSeat then
			local rv = rootOfSeat(s, victimSeat)
			if rv then
				markerAt(s, rv.Position + Vector3.new(0, 1, 0), "-" .. amount .. " 🎁", C3(255, 100, 100), 1.3)
			end
		end

		if thiefSeat == s.seat then
			-- I stole!
			if p.kind == "stash" and victimSeat then
				UI.Toast(("🏴‍☠️ Raided %s's sleigh for %d presents! Bank them!"):format(seatName(s, victimSeat), amount), UI.Colors.Gold, 2.4)
				s.raidReadyAt = os.clock() + R.STASH_RAID_COOLDOWN
				UI.Sound("win", 0.5)
				UI.Confetti(35)
			else
				UI.Toast(("🤏 Snatched %d presents from %s!"):format(amount, victimSeat and seatName(s, victimSeat) or "a rival"), UI.Colors.Green, 1.8)
				UI.Sound("coin", 0.6)
			end
		elseif victimSeat == s.seat then
			-- I got robbed / raided!
			if s.flash then
				s.flash.BackgroundTransparency = 0.6
				TweenService:Create(s.flash, TweenInfo.new(0.45), { BackgroundTransparency = 1 }):Play()
			end
			UI.Sound("bad", 0.5)
			local who = thiefSeat and seatName(s, thiefSeat) or "Someone"
			if p.kind == "stash" then
				UI.Banner("🚨 YOUR SLEIGH WAS RAIDED!", UI.Colors.Red, 1.8)
				UI.Toast(("🚨 %s stole %d from your sleigh! Chase them down!"):format(who, amount), UI.Colors.Red, 3)
			else
				UI.Toast(("😱 %s snatched %d from your sack!"):format(who, amount), UI.Colors.Red, 2.2)
			end
		end
	elseif msg == "stealFail" then
		local now = os.clock()
		if type(p.reason) == "string" and now - s.lastFailToast > 1.6 then
			s.lastFailToast = now
			UI.Toast(p.reason, UI.Colors.Orange, 1.8)
		end
	elseif msg == "banked" then
		local n = tonumber(p.n) or 0
		s.UI.Sound("coin", 0.55)
		if s.bankLabel then
			UI.Pop(s.bankLabel, 1.2)
			UI.Pop(s.barFill.Parent, 1.05)
		end
		if n >= 5 then
			UI.Toast(("🏠 Nice haul! Banked +%d presents!"):format(n), UI.Colors.Green, 1.6)
		end
	elseif msg == "dashed" then
		s.dashReadyAt = os.clock() + (tonumber(p.cd) or R.DASH_COOLDOWN)
	elseif msg == "result" then
		s.over = true
		s.phase = "over"
		s.phaseLabel.Text = "🏁 HEIST OVER"
		s.phaseLabel.TextColor3 = UI.Colors.Gold
		s.subLabel.Text = "Final scores below"
		if s.camTween then
			s.camTween:Cancel()
			s.camTween = nil
		end
		restoreCam()
		local winnerSeat = tonumber(p.winnerSeat)
		if winnerSeat then
			UI.Banner("🏆 " .. seatName(s, winnerSeat) .. " WINS THE HEIST!", UI.Colors.Gold, 3.2)
			UI.Confetti(winnerSeat == s.seat and 180 or 90)
			UI.Sound("win", 0.7)
		end
		if type(p.standings) == "table" then
			-- Final order on the side scoreboard.
			for rank, st in ipairs(p.standings) do
				if type(st) == "table" and type(st.seat) == "number" and s.rows[st.seat] then
					s.rows[st.seat].frame.LayoutOrder = rank
					s.rows[st.seat].name.Text = ("%d  %s"):format(rank, seatName(s, st.seat))
					s.rows[st.seat].score.Text = ("🏠%d"):format(tonumber(st.banked) or 0)
					s.rows[st.seat].frame.BackgroundTransparency = st.seat == s.seat and 0.1 or 0.45
				end
			end
		end
		if s.stealBtn then
			s.stealBtn.Visible = false
		end
		if s.dashBtn then
			s.dashBtn.Visible = false
		end
	elseif msg == "CharacterRespawned" then
		task.delay(0.3, function()
			if S == s and not s.stopped and s.phase == "play" then
				restoreCam()
			end
		end)
	end
end

function C.Stop()
	local s = S
	if not s then
		return
	end
	S = nil
	s.stopped = true
	if s.camTween then
		s.camTween:Cancel()
		s.camTween = nil
	end
	for _, c in ipairs(s.conns) do
		c:Disconnect()
	end
	s.conns = {}
	for _, m in ipairs(s.markers) do
		if m.Parent then
			m:Destroy()
		end
	end
	s.markers = {}
	if s.gui then
		s.gui:Destroy()
		s.gui = nil
	end
	restoreCam()
end

return C
