-- Trivia Showdown — server module. Quiz-show arena, 10 rounds, speed scoring,
-- power-ups, bots. The server owns the clock and the answers: the correct
-- answer index is only sent in the "reveal" message.
--
-- Server -> client messages (ctx.send / ctx.broadcast):
--   intro {rounds, roundTime, pickTime}      pick {seconds}
--   power {power}                            card {round,total,category,name,icon}
--   round {round,total,category,question,choices,duration}
--   ack {round,choice}                       hidden {round,hide={a,b}}
--   armed {armed}                            answered {seat,count,total}
--   reveal {round,answer,results,steals}     board {round,standings}
--   final {standings,winner}
-- Client -> server actions: "pick" {power}, "answer" {round,choice}, "use" {round,power}

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local Debris = game:GetService("Debris")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Questions = require(Shared:WaitForChild("Rules"):WaitForChild("TriviaQuestions"))

local ROUNDS = 10
local ROUND_TIME = 15
local GRACE = 0.75
local PICK_TIME = 10
local BOT_ACCURACY = 0.7
local STEAL_AMOUNT = 300
local POWERS = { "fifty", "steal", "double" }
local POWER_SET = { fifty = true, steal = true, double = true }

local R_POD = 40 -- podium radius from the stage centre
local R_PAD = 32 -- answer-pad radius
local SEAT_STEP = 24 -- degrees between neighbouring podiums

local PAD_COLORS = {
	Color3.fromRGB(231, 76, 60),
	Color3.fromRGB(52, 152, 219),
	Color3.fromRGB(46, 204, 113),
	Color3.fromRGB(241, 196, 15),
}
local LETTERS = { "A", "B", "C", "D" }

local SND_WIN = "rbxasset://sounds/victory.wav"
local SND_BAD = "rbxasset://sounds/uuhhh.mp3"
local SND_PING = "rbxasset://sounds/electronicpingshort.wav"
local SND_SWOOSH = "rbxasset://sounds/swoosh.wav"

local Game = {}
Game.__index = Game

local function seatPolar(i: number, n: number, radius: number): (Vector3, number)
	local a = math.rad((i - (n + 1) / 2) * SEAT_STEP)
	return Vector3.new(radius * math.sin(a), 0, radius * math.cos(a)), a
end

local function pointsFor(t: number): number
	if t <= 3 then
		return 1000
	end
	local p = 1000 - (t - 3) * (700 / (ROUND_TIME - 3))
	return math.max(300, math.floor(p + 0.5))
end

function Game.new(ctx)
	local self = setmetatable({}, Game)
	self.ctx = ctx
	self.destroyed = false
	self.finished = false
	self.conns = {}
	self.n = #ctx.seats
	self.phase = "setup"
	self.round = 0
	self.answered = 0
	self.startClock = 0
	self.questions = Questions.Pick(ctx.rng, ROUNDS)
	self.st = {}
	self.botSeat = {}
	for i = 1, self.n do
		self.st[i] = {
			score = 0,
			correct = 0,
			streak = 0,
			power = nil,
			chose = false,
			powerUsed = false,
			armed = nil,
			answer = nil,
			answerAt = 0,
			botRound = 0,
		}
	end
	self.pads = {}
	self.tagLabels = {}
	self.people = {}
	self.bulbs = {}
	self.emitters = {}
	self.lastTimerText = ""
	self:Build()
	return self
end

function Game:IsBot(i: number): boolean
	local seat = self.ctx.seats[i]
	return self.botSeat[i] == true or (seat ~= nil and seat.isBot == true)
end

function Game:StandCF(i: number): CFrame
	local pos = seatPolar(i, self.n, R_POD)
	return self.ctx.origin * CFrame.lookAt(Vector3.new(pos.X, 6.5, pos.Z), Vector3.new(0, 6.5, -12))
end

function Game:Sfx(id: string, volume: number?)
	if self.destroyed or not self.screen then
		return
	end
	local s = Instance.new("Sound")
	s.SoundId = id
	s.Volume = volume or 0.6
	s.Parent = self.screen
	s:Play()
	Debris:AddItem(s, 6)
end

-- ARENA -------------------------------------------------------------------------

function Game:Build()
	local ctx = self.ctx
	local o = ctx.origin
	local folder = ctx.folder
	local rng = ctx.rng

	local function mk(name: string, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material?, shape: Enum.PartType?): Part
		local p = Instance.new("Part")
		p.Name = name
		p.Anchored = true
		if shape then
			p.Shape = shape
		end
		p.Size = size
		p.CFrame = cf
		p.Color = color
		p.Material = material or Enum.Material.SmoothPlastic
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		p.Parent = folder
		return p
	end
	local function ghost(p: Part)
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
	end
	local function at(x: number, y: number, z: number): CFrame
		return o * CFrame.new(x, y, z)
	end

	-- floor + stage
	local floor = mk("Floor", Vector3.new(320, 2, 320), at(0, -1, 0), Color3.fromRGB(18, 16, 34))
	floor.Reflectance = 0.08
	local stage = mk("Stage", Vector3.new(2, 60, 60), at(0, 1, 0) * CFrame.Angles(0, 0, math.pi / 2), Color3.fromRGB(28, 30, 64), nil, Enum.PartType.Cylinder)
	stage.Reflectance = 0.25
	local rim = mk("StageRim", Vector3.new(0.6, 62, 62), at(0, 0.3, 0) * CFrame.Angles(0, 0, math.pi / 2), Color3.fromRGB(236, 72, 153), Enum.Material.Neon, Enum.PartType.Cylinder)
	rim.CanCollide = false
	self.rim = rim

	-- big screen above the stage, facing the podiums (+Z, i.e. the Back face)
	local frame = mk("ScreenFrame", Vector3.new(59.5, 31.5, 0.6), at(0, 24, -12.7), Color3.fromRGB(99, 102, 241), Enum.Material.Neon)
	frame.CanCollide = false
	mk("ScreenPillarL", Vector3.new(2, 38, 2), at(-30.5, 19, -12.7), Color3.fromRGB(30, 30, 44), Enum.Material.Metal)
	mk("ScreenPillarR", Vector3.new(2, 38, 2), at(30.5, 19, -12.7), Color3.fromRGB(30, 30, 44), Enum.Material.Metal)
	local screen = mk("BigScreen", Vector3.new(56, 28, 1), at(0, 24, -12), Color3.fromRGB(10, 12, 30))
	self.screen = screen
	self:BuildScreenGui(screen)

	-- podiums, name plates and answer pads
	for i = 1, self.n do
		local seat = ctx.seats[i]
		local pos, ang = seatPolar(i, self.n, R_POD)
		local podium = mk("Podium" .. i, Vector3.new(3, 10, 10), at(pos.X, 1.5, pos.Z) * CFrame.Angles(0, 0, math.pi / 2), seat.color, nil, Enum.PartType.Cylinder)
		podium.Reflectance = 0.15
		local ring = mk("PodiumRing" .. i, Vector3.new(0.3, 10.6, 10.6), at(pos.X, 3.05, pos.Z) * CFrame.Angles(0, 0, math.pi / 2), seat.color, Enum.Material.Neon, Enum.PartType.Cylinder)
		ring.CanCollide = false

		local tag = mk("Tag" .. i, Vector3.new(1, 1, 1), at(pos.X, 12, pos.Z), Color3.new(1, 1, 1))
		tag.Transparency = 1
		ghost(tag)
		local bb = Instance.new("BillboardGui")
		bb.Size = UDim2.fromOffset(220, 70)
		bb.AlwaysOnTop = false
		bb.MaxDistance = 250
		bb.Parent = tag
		local tl = Instance.new("TextLabel")
		tl.BackgroundTransparency = 1
		tl.Size = UDim2.fromScale(1, 1)
		tl.Font = Enum.Font.FredokaOne
		tl.TextScaled = true
		tl.TextColor3 = seat.color
		tl.TextStrokeTransparency = 0
		tl.Text = tostring(seat.name) .. "\n0"
		tl.Parent = bb
		self.tagLabels[i] = tl

		self.pads[i] = {}
		local dir = Vector3.new(math.sin(ang), 0, math.cos(ang))
		local tangent = Vector3.new(math.cos(ang), 0, -math.sin(ang))
		for k = 1, 4 do
			local p = dir * R_PAD + tangent * ((k - 2.5) * 3.0)
			local pad = mk("Pad" .. i .. "_" .. k, Vector3.new(2.6, 0.4, 2.6), o * CFrame.lookAt(Vector3.new(p.X, 0.2, p.Z), Vector3.new(0, 0.2, 0)), PAD_COLORS[k])
			pad.CanCollide = false
			local sg = Instance.new("SurfaceGui")
			sg.Face = Enum.NormalId.Top
			sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
			sg.PixelsPerStud = 40
			sg.Parent = pad
			local lt = Instance.new("TextLabel")
			lt.BackgroundTransparency = 1
			lt.Size = UDim2.fromScale(1, 1)
			lt.Font = Enum.Font.FredokaOne
			lt.TextScaled = true
			lt.TextColor3 = Color3.new(1, 1, 1)
			lt.TextStrokeTransparency = 0.2
			lt.Text = LETTERS[k]
			lt.Parent = sg
			local cd = Instance.new("ClickDetector")
			cd.MaxActivationDistance = 60
			cd.Parent = pad
			local seatIdx, choice = i, k
			table.insert(self.conns, cd.MouseClick:Connect(function(pl)
				if self.destroyed then
					return
				end
				if pl == ctx.seats[seatIdx].player then
					self:Submit(seatIdx, choice)
				end
			end))
			table.insert(self.conns, pad.Touched:Connect(function(hit)
				if self.destroyed or self.phase ~= "question" then
					return
				end
				local model = hit:FindFirstAncestorOfClass("Model")
				if not model then
					return
				end
				local pl = Players:GetPlayerFromCharacter(model)
				if pl and pl == ctx.seats[seatIdx].player then
					self:Submit(seatIdx, choice)
				end
			end))
			self.pads[i][k] = pad
		end
	end

	-- audience bleachers (back, left, right) with simple block people
	local shirt = {
		Color3.fromRGB(239, 68, 68), Color3.fromRGB(59, 130, 246), Color3.fromRGB(34, 197, 94),
		Color3.fromRGB(250, 204, 21), Color3.fromRGB(168, 85, 247), Color3.fromRGB(249, 115, 22),
		Color3.fromRGB(236, 72, 153), Color3.fromRGB(226, 232, 240),
	}
	local skin = {
		Color3.fromRGB(255, 220, 177), Color3.fromRGB(224, 172, 105), Color3.fromRGB(141, 85, 36), Color3.fromRGB(198, 134, 66),
	}
	local function person(x: number, y: number, z: number, lookX: number, lookZ: number)
		local body = mk("Fan", Vector3.new(1.6, 2.4, 1.2), o * CFrame.lookAt(Vector3.new(x, y + 1.2, z), Vector3.new(lookX, y + 1.2, lookZ)), shirt[rng:NextInteger(1, #shirt)])
		body.CanCollide = false
		local head = mk("FanHead", Vector3.new(1.3, 1.3, 1.3), body.CFrame * CFrame.new(0, 1.85, 0), skin[rng:NextInteger(1, #skin)], nil, Enum.PartType.Ball)
		head.CanCollide = false
		table.insert(self.people, { part = body, head = head, baseBody = body.CFrame, baseHead = head.CFrame })
	end
	for row = 0, 3 do
		local topY = 2 * (row + 1)
		-- back bleacher (behind the podiums)
		local z = 70 + row * 6
		mk("StandBack" .. row, Vector3.new(130, topY, 6), at(0, topY / 2, z), Color3.fromRGB(44, 40, 70))
		for x = -60, 60, 5 do
			person(x + rng:NextNumber(-0.6, 0.6), topY, z, x, 0)
		end
		-- side bleachers
		for _, side in ipairs({ -1, 1 }) do
			local sx = side * (80 + row * 6)
			mk("StandSide" .. row, Vector3.new(6, topY, 90), at(sx, topY / 2, 0), Color3.fromRGB(44, 40, 70))
			for zz = -40, 40, 5 do
				person(sx, topY, zz + rng:NextNumber(-0.6, 0.6), 0, zz)
			end
		end
	end

	-- light rigs
	for k = 1, 8 do
		local a = math.rad(k * 45 + 22.5)
		local x, z = 58 * math.sin(a), 58 * math.cos(a)
		mk("Truss" .. k, Vector3.new(2, 24, 2), at(x, 12, z), Color3.fromRGB(30, 30, 44), Enum.Material.Metal)
		local bulb = mk("Spot" .. k, Vector3.new(4, 4, 4), at(x, 26, z), Color3.fromRGB(255, 255, 255), Enum.Material.Neon, Enum.PartType.Ball)
		bulb.CanCollide = false
		local light = Instance.new("PointLight")
		light.Range = 45
		light.Brightness = 2
		light.Parent = bulb
		table.insert(self.bulbs, { part = bulb, light = light })
	end
	-- a stage light over the podium row too
	local glow = Instance.new("PointLight")
	glow.Range = 60
	glow.Brightness = 1.5
	glow.Color = Color3.fromRGB(190, 200, 255)
	glow.Parent = screen

	-- confetti cannons on the stage
	for _, side in ipairs({ -1, 1 }) do
		local cannon = mk("Cannon", Vector3.new(6, 2.6, 2.6), at(side * 24, 5, 4) * CFrame.Angles(0, 0, math.pi / 2 + side * 0.35), Color3.fromRGB(70, 70, 90), Enum.Material.Metal, Enum.PartType.Cylinder)
		cannon.CanCollide = false
		local att = Instance.new("Attachment")
		att.Position = Vector3.new(3.2, 0, 0)
		att.CFrame = CFrame.new(3.2, 0, 0) * CFrame.Angles(0, 0, -math.pi / 2)
		att.Parent = cannon
		local em = Instance.new("ParticleEmitter")
		em.Enabled = false
		em.Rate = 0
		em.Lifetime = NumberRange.new(2, 3.5)
		em.Speed = NumberRange.new(35, 55)
		em.SpreadAngle = Vector2.new(22, 22)
		em.Acceleration = Vector3.new(0, -28, 0)
		em.Rotation = NumberRange.new(0, 360)
		em.RotSpeed = NumberRange.new(-240, 240)
		em.Size = NumberSequence.new(0.6)
		em.LightEmission = 0.3
		em.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 80, 80)),
			ColorSequenceKeypoint.new(0.33, Color3.fromRGB(255, 220, 60)),
			ColorSequenceKeypoint.new(0.66, Color3.fromRGB(80, 220, 120)),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(90, 150, 255)),
		})
		em.Parent = att
		table.insert(self.emitters, em)
	end

	-- animated lights
	task.spawn(function()
		local t = 0
		while not self.destroyed do
			t += 1
			for k, b in ipairs(self.bulbs) do
				local c = Color3.fromHSV((t * 0.05 + k / #self.bulbs) % 1, 0.75, 1)
				if b.part.Parent then
					b.part.Color = c
					b.light.Color = c
				end
			end
			if self.rim and self.rim.Parent then
				self.rim.Color = Color3.fromHSV((t * 0.03) % 1, 0.7, 1)
			end
			task.wait(0.4)
		end
	end)
end

function Game:BuildScreenGui(screen: Part)
	local sg = Instance.new("SurfaceGui")
	sg.Name = "ScreenGui"
	sg.Face = Enum.NormalId.Back
	sg.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
	sg.CanvasSize = Vector2.new(1120, 560)
	sg.LightInfluence = 0
	sg.Parent = screen

	local bg = Instance.new("Frame")
	bg.Size = UDim2.fromScale(1, 1)
	bg.BackgroundColor3 = Color3.fromRGB(12, 14, 36)
	bg.BorderSizePixel = 0
	bg.Parent = sg
	local grad = Instance.new("UIGradient")
	grad.Color = ColorSequence.new(Color3.fromRGB(40, 36, 96), Color3.fromRGB(10, 12, 30))
	grad.Rotation = 90
	grad.Parent = bg

	local function lbl(text: string, pos: UDim2, size: UDim2, color: Color3, xAlign: Enum.TextXAlignment): TextLabel
		local l = Instance.new("TextLabel")
		l.BackgroundTransparency = 1
		l.Position = pos
		l.Size = size
		l.Font = Enum.Font.FredokaOne
		l.TextScaled = true
		l.TextWrapped = true
		l.TextColor3 = color
		l.TextXAlignment = xAlign
		l.Text = text
		l.Parent = bg
		return l
	end
	local white = Color3.new(1, 1, 1)
	local scr = {}
	scr.cat = lbl("TRIVIA SHOWDOWN", UDim2.fromScale(0.03, 0.03), UDim2.fromScale(0.62, 0.12), Color3.fromRGB(255, 200, 40), Enum.TextXAlignment.Left)
	scr.round = lbl("", UDim2.fromScale(0.62, 0.03), UDim2.fromScale(0.35, 0.12), white, Enum.TextXAlignment.Right)
	scr.q = lbl("Get ready!", UDim2.fromScale(0.04, 0.17), UDim2.fromScale(0.92, 0.38), white, Enum.TextXAlignment.Center)
	scr.ans = {}
	for k = 1, 4 do
		local col = (k - 1) % 2
		local row = math.floor((k - 1) / 2)
		local a = lbl("", UDim2.fromScale(0.04 + col * 0.48, 0.58 + row * 0.21), UDim2.fromScale(0.44, 0.18), white, Enum.TextXAlignment.Left)
		a.BackgroundTransparency = 0
		a.BackgroundColor3 = PAD_COLORS[k]
		a.Visible = false
		local c = Instance.new("UICorner")
		c.CornerRadius = UDim.new(0, 20)
		c.Parent = a
		local pad = Instance.new("UIPadding")
		pad.PaddingLeft = UDim.new(0, 18)
		pad.PaddingTop = UDim.new(0, 8)
		pad.PaddingBottom = UDim.new(0, 8)
		pad.Parent = a
		scr.ans[k] = a
	end
	self.scr = scr
end

function Game:ResetPads()
	for i = 1, self.n do
		for k = 1, 4 do
			local pad = self.pads[i][k]
			pad.Material = Enum.Material.SmoothPlastic
			pad.Transparency = 0
		end
	end
end

function Game:SetScreenCard(cat, r: number)
	local scr = self.scr
	scr.cat.Text = cat.icon .. "  " .. cat.name
	scr.cat.TextColor3 = cat.color
	scr.round.Text = ("Question %d of %d"):format(r, ROUNDS)
	scr.q.Text = cat.icon .. "  " .. string.upper(cat.name) .. "  " .. cat.icon
	scr.q.TextColor3 = cat.color
	for k = 1, 4 do
		scr.ans[k].Visible = false
	end
end

function Game:SetScreenQuestion(q, r: number)
	local scr = self.scr
	scr.q.Text = q.q
	scr.q.TextColor3 = Color3.new(1, 1, 1)
	for k = 1, 4 do
		local a = scr.ans[k]
		a.Text = LETTERS[k] .. "   " .. q.choices[k]
		a.BackgroundColor3 = PAD_COLORS[k]
		a.BackgroundTransparency = 0
		a.TextTransparency = 0
		a.Visible = true
	end
	self.lastTimerText = ""
	self:SetTimer(ROUND_TIME)
end

function Game:SetTimer(rem: number)
	local text = ("Q%d/%d    %ds"):format(self.round, ROUNDS, math.max(0, math.ceil(rem)))
	if text ~= self.lastTimerText then
		self.lastTimerText = text
		self.scr.round.Text = text
	end
end

function Game:SetScreenReveal(q)
	local scr = self.scr
	scr.round.Text = ("Q%d/%d    TIME!"):format(self.round, ROUNDS)
	for k = 1, 4 do
		local a = scr.ans[k]
		if k == q.answer then
			a.BackgroundColor3 = Color3.fromRGB(34, 197, 94)
		else
			a.BackgroundTransparency = 0.75
			a.TextTransparency = 0.6
		end
	end
end

function Game:UpdateTags()
	for i = 1, self.n do
		local l = self.tagLabels[i]
		if l then
			l.Text = tostring(self.ctx.seats[i].name) .. "\n" .. tostring(self.st[i].score)
		end
	end
end

function Game:Burst(count: number)
	for _, em in ipairs(self.emitters) do
		if em.Parent then
			em:Emit(count)
		end
	end
end

function Game:Cheer(times: number)
	task.spawn(function()
		for _ = 1, times do
			if self.destroyed then
				return
			end
			local upInfo = TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
			local downInfo = TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
			for idx, pr in ipairs(self.people) do
				if idx % 2 == 0 and pr.part.Parent and pr.head.Parent then
					TweenService:Create(pr.part, upInfo, { CFrame = pr.baseBody * CFrame.new(0, 1.2, 0) }):Play()
					TweenService:Create(pr.head, upInfo, { CFrame = pr.baseHead * CFrame.new(0, 1.2, 0) }):Play()
				end
			end
			task.wait(0.2)
			for idx, pr in ipairs(self.people) do
				if idx % 2 == 0 and pr.part.Parent and pr.head.Parent then
					TweenService:Create(pr.part, downInfo, { CFrame = pr.baseBody }):Play()
					TweenService:Create(pr.head, downInfo, { CFrame = pr.baseHead }):Play()
				end
			end
			task.wait(0.2)
		end
	end)
end

-- FLOW --------------------------------------------------------------------------

function Game:Wait(t: number): boolean
	local e = os.clock() + t
	while not self.destroyed and os.clock() < e do
		task.wait(0.1)
	end
	return not self.destroyed
end

function Game:Start()
	task.spawn(function()
		self:Run()
	end)
end

function Game:Run()
	local ctx = self.ctx
	for i = 1, self.n do
		ctx.teleport(i, self:StandCF(i))
		ctx.setMovement(i, false)
	end
	self.phase = "intro"
	ctx.broadcast("intro", { rounds = ROUNDS, roundTime = ROUND_TIME, pickTime = PICK_TIME })
	if not self:Wait(1.5) then
		return
	end
	if not self:PickPhase() then
		return
	end
	for r = 1, ROUNDS do
		if not self:PlayRound(r) then
			return
		end
	end
	self:Finish()
end

function Game:PickPhase(): boolean
	local ctx = self.ctx
	self.phase = "pick"
	ctx.broadcast("pick", { seconds = PICK_TIME })
	-- bots choose straight away
	for i = 1, self.n do
		if self:IsBot(i) and not self.st[i].power then
			self.st[i].power = POWERS[ctx.rng:NextInteger(1, #POWERS)]
		end
	end
	local endAt = os.clock() + PICK_TIME
	while not self.destroyed and os.clock() < endAt do
		local all = true
		for i = 1, self.n do
			if not self.st[i].power then
				all = false
				break
			end
		end
		if all then
			break
		end
		task.wait(0.2)
	end
	if self.destroyed then
		return false
	end
	for i = 1, self.n do
		local s = self.st[i]
		if not s.power then
			s.power = POWERS[ctx.rng:NextInteger(1, #POWERS)]
		end
		ctx.send(i, "power", { power = s.power, granted = not s.chose })
	end
	self.phase = "idle"
	return self:Wait(1.2)
end

function Game:PlayRound(r: number): boolean
	local ctx = self.ctx
	self.round = r
	local q = self.questions[r]
	local cat = Questions.GetCategory(q.category)
	for i = 1, self.n do
		local s = self.st[i]
		s.answer = nil
		s.answerAt = 0
		ctx.setMovement(i, false)
		-- keep wandering players near their podium
		local seat = ctx.seats[i]
		local pl = seat.player
		if pl and not self:IsBot(i) then
			local ch = pl.Character
			local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
			if hrp and hrp:IsA("BasePart") then
				local home = ctx.origin:PointToWorldSpace(Vector3.new(seatPolar(i, self.n, R_POD).X, 6.5, seatPolar(i, self.n, R_POD).Z))
				if (hrp.Position - home).Magnitude > 20 then
					ctx.teleport(i, self:StandCF(i))
				end
			end
		end
	end
	self:ResetPads()
	self.answered = 0

	self.phase = "card"
	self:SetScreenCard(cat, r)
	self:Sfx(SND_SWOOSH, 0.5)
	ctx.broadcast("card", { round = r, total = ROUNDS, category = q.category, name = cat.name, icon = cat.icon })
	if not self:Wait(2.4) then
		return false
	end

	self.startClock = os.clock()
	self.phase = "question"
	self:SetScreenQuestion(q, r)
	ctx.broadcast("round", {
		round = r,
		total = ROUNDS,
		category = q.category,
		question = q.q,
		choices = q.choices,
		duration = ROUND_TIME,
	})
	for i = 1, self.n do
		ctx.setMovement(i, true)
	end
	self:ScheduleBots(r)

	while not self.destroyed do
		local el = os.clock() - self.startClock
		if el >= ROUND_TIME or self.answered >= self.n then
			break
		end
		self:SetTimer(ROUND_TIME - el)
		task.wait(0.2)
	end
	if self.destroyed then
		return false
	end
	if self.answered >= self.n then
		if not self:Wait(0.8) then
			return false
		end
	end

	self.phase = "reveal"
	for i = 1, self.n do
		ctx.setMovement(i, false)
	end
	self:Reveal(r, q)
	if not self:Wait(4.5) then
		return false
	end

	if r < ROUNDS then
		self.phase = "board"
		ctx.broadcast("board", { round = r, standings = self:Standings() })
		if not self:Wait(3.5) then
			return false
		end
	end
	return true
end

function Game:Reveal(r: number, q)
	local ctx = self.ctx
	local n = self.n
	local results = {}
	local anyCorrect = 0
	for i = 1, n do
		local s = self.st[i]
		local correct = s.answer == q.answer
		local gained = 0
		local streakBonus = false
		local doubled = false
		if correct then
			local mult = 1
			if s.streak >= 3 then
				mult = mult * 2
				streakBonus = true
			end
			if s.armed == "double" then
				mult = mult * 2
				doubled = true
				s.armed = nil
			end
			gained = pointsFor(s.answerAt) * mult
			s.streak += 1
			s.correct += 1
			anyCorrect += 1
		else
			s.streak = 0
		end
		s.score += gained
		results[i] = {
			seat = i,
			choice = s.answer or 0,
			correct = correct,
			gained = gained,
			streakBonus = streakBonus,
			doubled = doubled,
			streak = s.streak,
			stole = 0,
			lost = 0,
		}
	end

	-- Steal: if you answered correctly and somebody is ahead of you, take
	-- up to 300 points from the current leader. Stays armed until it fires.
	local steals = {}
	for i = 1, n do
		local s = self.st[i]
		if s.armed == "steal" and results[i].correct then
			local leader = nil
			for j = 1, n do
				if j ~= i and (leader == nil or self.st[j].score > self.st[leader].score) then
					leader = j
				end
			end
			if leader and self.st[leader].score > s.score then
				local amt = math.min(STEAL_AMOUNT, self.st[leader].score)
				self.st[leader].score -= amt
				s.score += amt
				s.armed = nil
				results[i].stole += amt
				results[leader].lost += amt
				table.insert(steals, { from = leader, to = i, amount = amt })
			end
		end
	end
	for i = 1, n do
		results[i].score = self.st[i].score
		results[i].totalCorrect = self.st[i].correct
	end

	ctx.broadcast("reveal", { round = r, answer = q.answer, results = results, steals = steals })
	for i = 1, n do
		ctx.send(i, "armed", { armed = self.st[i].armed })
	end

	-- 3D feedback
	self:SetScreenReveal(q)
	for i = 1, n do
		for k = 1, 4 do
			local pad = self.pads[i][k]
			if k == q.answer then
				pad.Material = Enum.Material.Neon
			else
				pad.Transparency = 0.6
			end
		end
	end
	self:UpdateTags()
	if anyCorrect > 0 then
		self:Sfx(SND_WIN, 0.5)
		self:Burst(25 + anyCorrect * 8)
		if anyCorrect * 2 >= n then
			self:Cheer(2)
		end
	else
		self:Sfx(SND_BAD, 0.5)
	end
end

function Game:Ranking(): { number }
	local order = {}
	for i = 1, self.n do
		order[i] = i
	end
	table.sort(order, function(a, b)
		local sa, sb = self.st[a], self.st[b]
		if sa.score ~= sb.score then
			return sa.score > sb.score
		end
		if sa.correct ~= sb.correct then
			return sa.correct > sb.correct
		end
		return a < b
	end)
	return order
end

function Game:Standings()
	local out = {}
	for rank, i in ipairs(self:Ranking()) do
		out[rank] = { seat = i, score = self.st[i].score, correct = self.st[i].correct, streak = self.st[i].streak }
	end
	return out
end

function Game:Finish()
	if self.finished or self.destroyed then
		return
	end
	local ctx = self.ctx
	self.phase = "final"
	local ranking = self:Ranking()
	ctx.broadcast("final", { standings = self:Standings(), winner = ranking[1] })
	self:Sfx(SND_WIN, 0.7)
	self:Burst(120)
	self:Cheer(5)
	task.delay(1.2, function()
		if not self.destroyed then
			self:Burst(120)
		end
	end)
	if not self:Wait(6) then
		return
	end
	self.finished = true
	for i = 1, self.n do
		ctx.setMovement(i, true)
	end
	ctx.finish(ranking)
end

-- ANSWERS ----------------------------------------------------------------------

function Game:Submit(i: number, choice: number): boolean
	if self.destroyed or self.phase ~= "question" then
		return false
	end
	local s = self.st[i]
	if not s or s.answer then
		return false
	end
	if type(choice) ~= "number" or choice < 1 or choice > 4 or choice % 1 ~= 0 then
		return false
	end
	local el = os.clock() - self.startClock
	if el > ROUND_TIME + GRACE then
		return false
	end
	s.answer = choice
	s.answerAt = math.clamp(el, 0, ROUND_TIME)
	self.answered += 1
	local ctx = self.ctx
	ctx.broadcast("answered", { seat = i, count = self.answered, total = self.n })
	if not self:IsBot(i) then
		ctx.send(i, "ack", { round = self.round, choice = choice })
		local pad = self.pads[i] and self.pads[i][choice]
		if pad then
			pad.Material = Enum.Material.Neon
		end
		self:Sfx(SND_PING, 0.3)
	end
	return true
end

function Game:ScheduleBots(r: number)
	for i = 1, self.n do
		if self:IsBot(i) then
			self:ScheduleBot(i, r)
		end
	end
end

function Game:ScheduleBot(i: number, r: number)
	local s = self.st[i]
	if not s or s.botRound == r or s.answer then
		return
	end
	s.botRound = r
	local rng = self.ctx.rng
	local acc = BOT_ACCURACY
	if s.power and not s.powerUsed and rng:NextNumber() < 0.35 then
		s.powerUsed = true
		if s.power == "fifty" then
			acc = 0.9
		else
			s.armed = s.power
		end
	end
	local delay = rng:NextNumber(2, 9)
	task.delay(delay, function()
		if self.destroyed or self.round ~= r or self.phase ~= "question" then
			return
		end
		local st = self.st[i]
		if st.answer then
			return
		end
		local q = self.questions[r]
		local pick = q.answer
		if rng:NextNumber() >= acc then
			local wrong = {}
			for k = 1, 4 do
				if k ~= q.answer then
					table.insert(wrong, k)
				end
			end
			pick = wrong[rng:NextInteger(1, #wrong)]
		end
		self:Submit(i, pick)
	end)
end

function Game:HandleUse(i: number, power, round)
	if self.phase ~= "question" or round ~= self.round then
		return
	end
	local s = self.st[i]
	if type(power) ~= "string" or not POWER_SET[power] or s.power ~= power or s.powerUsed or s.answer then
		return
	end
	local ctx = self.ctx
	s.powerUsed = true
	if power == "fifty" then
		local q = self.questions[self.round]
		local wrong = {}
		for k = 1, 4 do
			if k ~= q.answer then
				table.insert(wrong, k)
			end
		end
		local drop = ctx.rng:NextInteger(1, #wrong)
		table.remove(wrong, drop) -- keep one wrong answer visible, hide the other two
		ctx.send(i, "hidden", { round = self.round, hide = wrong })
	else
		s.armed = power
		ctx.send(i, "armed", { armed = power })
	end
	ctx.send(i, "powerUsed", { power = power })
end

function Game:HandlePick(i: number, power)
	if self.phase ~= "pick" or type(power) ~= "string" or not POWER_SET[power] then
		return
	end
	local s = self.st[i]
	if s.power then
		return
	end
	s.power = power
	s.chose = true
	self.ctx.send(i, "power", { power = power, granted = false })
end

function Game:OnAction(player, seatIndex, action, data)
	if self.destroyed then
		return
	end
	if type(action) ~= "string" or type(seatIndex) ~= "number" then
		return
	end
	if type(data) ~= "table" then
		data = {}
	end
	local seat = self.ctx.seats[seatIndex]
	if not seat or seat.player ~= player or not self.st[seatIndex] then
		return
	end
	if action == "pick" then
		self:HandlePick(seatIndex, data.power)
	elseif action == "answer" then
		local c, rd = data.choice, data.round
		if type(c) ~= "number" or type(rd) ~= "number" or rd ~= self.round then
			return
		end
		self:Submit(seatIndex, c)
	elseif action == "use" then
		self:HandleUse(seatIndex, data.power, data.round)
	end
end

function Game:OnPlayerLeft(player, seatIndex)
	if self.destroyed or not self.st[seatIndex] then
		return
	end
	self.botSeat[seatIndex] = true
	local s = self.st[seatIndex]
	if self.phase == "pick" and not s.power then
		s.power = POWERS[self.ctx.rng:NextInteger(1, #POWERS)]
	elseif self.phase == "question" then
		self:ScheduleBot(seatIndex, self.round)
	end
end

function Game:Destroy()
	self.destroyed = true
	for _, c in ipairs(self.conns) do
		c:Disconnect()
	end
	self.conns = {}
	pcall(function()
		for i = 1, self.n do
			self.ctx.setMovement(i, true)
		end
	end)
end

return Game
