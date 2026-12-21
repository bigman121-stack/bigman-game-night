-- Giant Chess (client): smooth camera, 3D click-to-move with glowing targets,
-- clocks, SAN move list, captured pieces, promotion picker, resign / draw.
-- Legal moves are computed locally with the shared ChessRules for instant feedback;
-- the server stays authoritative and re-validates everything.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local GuiService = game:GetService("GuiService")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Rules = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Rules"):WaitForChild("ChessRules"))

local TILE = 12
local BOARD_Y = 2

local C = {}
local S = nil -- current session state (nil when not playing)

local PIECE_NAMES = { Q = "Queen", R = "Rook", B = "Bishop", N = "Knight" }
local PIECE_ORDER = { "Q", "R", "B", "N", "P" }

-- Helpers ----------------------------------------------------------------------------------
local function sqCF(sq, y)
	local f, r = Rules.fileOf(sq), Rules.rankOf(sq)
	return S.ctx.origin * CFrame.new((4.5 - f) * TILE, y or BOARD_Y, (r - 4.5) * TILE)
end

local function fmtClock(sec)
	sec = math.max(sec, 0)
	if sec < 10 then
		return string.format("%.1f", sec)
	end
	return string.format("%d:%02d", math.floor(sec / 60), math.floor(sec % 60))
end

local function mkPart(size, cf, color, transparency, shape)
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanTouch = false
	p.CastShadow = false
	p.Material = Enum.Material.Neon
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Transparency = transparency
	if shape then
		p.Shape = shape
	end
	return p
end

local function mkDisc(d, h, cf, color, transparency)
	return mkPart(Vector3.new(h, d, d), cf * CFrame.Angles(0, 0, math.pi / 2), color, transparency, Enum.PartType.Cylinder)
end

-- Camera -------------------------------------------------------------------------------------
local function viewTarget(i)
	local s = (S.myColor == "w") and -1 or 1
	local defs = {
		{ Vector3.new(0, 68, 92 * s), Vector3.new(0, 0, -2 * s) },
		{ Vector3.new(0, 150, 40 * s), Vector3.new(0, 0, 0) },
		{ Vector3.new(0, 30, 78 * s), Vector3.new(0, 5, -8 * s) },
	}
	local d = defs[i]
	return CFrame.lookAt(S.ctx.origin:PointToWorldSpace(d[1]), S.ctx.origin:PointToWorldSpace(d[2]))
end

local function setView(i)
	S.view = i
	S.camTarget = viewTarget(i)
end

-- Markers --------------------------------------------------------------------------------------
local function clearMarkers()
	for _, p in ipairs(S.markers) do
		p:Destroy()
	end
	S.markers = {}
end

local function addMarker(sq, kind)
	local p
	if kind == "sel" then
		p = mkPart(Vector3.new(11.2, 0.3, 11.2), sqCF(sq, BOARD_Y + 0.2), Color3.fromRGB(255, 225, 60), 0.35)
		p.CanQuery = false
	elseif kind == "cap" then
		p = mkDisc(10.4, 0.3, sqCF(sq, BOARD_Y + 0.25), Color3.fromRGB(255, 50, 60), 0.3)
	else
		p = mkDisc(4.6, 0.3, sqCF(sq, BOARD_Y + 0.25), Color3.fromRGB(70, 255, 170), 0.15)
	end
	if kind ~= "sel" then
		p:SetAttribute("square", Rules.sqName(sq))
		TweenService:Create(p, TweenInfo.new(0.55, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { Transparency = 0.7 }):Play()
	end
	p.Parent = S.fx
	S.markers[#S.markers + 1] = p
end

local function clearSelection()
	S.selected = nil
	S.targets = {}
	clearMarkers()
end

local function selectSquare(sq)
	clearSelection()
	S.selected = sq
	for _, m in ipairs(S.legal) do
		if m.from == sq then
			S.targets[m.to] = S.targets[m.to] or {}
			table.insert(S.targets[m.to], m)
		end
	end
	if next(S.targets) == nil then
		S.selected = nil
		return
	end
	addMarker(sq, "sel")
	for to, list in pairs(S.targets) do
		addMarker(to, list[1].cap and "cap" or "move")
	end
	S.UI.Sound("click", 0.3)
end

local function showLastMove(m)
	for _, p in ipairs(S.lastParts) do
		p:Destroy()
	end
	S.lastParts = {}
	if not m then
		return
	end
	for _, sq in ipairs({ m.from, m.to }) do
		local p = mkPart(Vector3.new(11.6, 0.15, 11.6), sqCF(sq, BOARD_Y + 0.08), Color3.fromRGB(255, 205, 70), 0.6)
		p.Material = Enum.Material.SmoothPlastic
		p.CanQuery = false
		p.Parent = S.fx
		S.lastParts[#S.lastParts + 1] = p
	end
end

-- UI -------------------------------------------------------------------------------------------
local function capturedString(list)
	local counts = {}
	for _, t in ipairs(list) do
		counts[t] = (counts[t] or 0) + 1
	end
	local parts = {}
	for _, t in ipairs(PIECE_ORDER) do
		for _ = 1, counts[t] or 0 do
			parts[#parts + 1] = t
		end
	end
	return table.concat(parts, " ")
end

local function updateCaptured()
	local enemy = Rules.opp(S.myColor)
	S.myCapLabel.Text = "Taken: " .. capturedString(S.cap[enemy])
	S.oppCapLabel.Text = "Taken: " .. capturedString(S.cap[S.myColor])
end

local function rebuildMoveList()
	for _, c in ipairs(S.list:GetChildren()) do
		if c:IsA("TextLabel") then
			c:Destroy()
		end
	end
	local n = #S.sans
	local row = 0
	for i = 1, n, 2 do
		row += 1
		local l = Instance.new("TextLabel")
		l.BackgroundTransparency = (row % 2 == 0) and 0.85 or 1
		l.BackgroundColor3 = Color3.new(1, 1, 1)
		l.BorderSizePixel = 0
		l.Size = UDim2.new(1, -6, 0, 22)
		l.LayoutOrder = row
		l.Font = S.UI.BodyFont
		l.TextSize = 16
		l.TextXAlignment = Enum.TextXAlignment.Left
		l.TextColor3 = S.UI.Colors.Text
		l.Text = string.format("%d.  %-8s %s", row, S.sans[i], S.sans[i + 1] or "")
		l.Parent = S.list
	end
	local list = S.list
	task.defer(function()
		if S and list.Parent then
			list.CanvasPosition = Vector2.new(0, math.max(0, list.AbsoluteCanvasSize.Y - list.AbsoluteSize.Y))
		end
	end)
end

local function refreshStatus()
	local txt, col = "", S.UI.Colors.Text
	if S.over then
		txt = "Game over"
		col = S.UI.Colors.Gold
	elseif not S.started then
		txt = "Get ready!"
		col = S.UI.Colors.Yellow
	elseif S.game.turn == S.myColor then
		if Rules.inCheck(S.game) then
			txt = "CHECK! Your move"
			col = S.UI.Colors.Red
		else
			txt = "Your move"
			col = S.UI.Colors.Green
		end
	else
		txt = "Opponent is thinking..."
		col = S.UI.Colors.Muted
	end
	S.status.Text = txt
	S.status.TextColor3 = col
end

local function clockValue(color)
	local v = S.clock[color]
	if S.clock.running and not S.over and S.game.turn == color then
		v -= (os.clock() - S.clock.t)
	end
	return v
end

local function updateClocks()
	local mine = clockValue(S.myColor)
	local theirs = clockValue(Rules.opp(S.myColor))
	S.myClock.Text = fmtClock(mine)
	S.oppClock.Text = fmtClock(theirs)
	S.myClock.TextColor3 = (mine < 30) and S.UI.Colors.Red or S.UI.Colors.Text
	S.oppClock.TextColor3 = (theirs < 30) and S.UI.Colors.Red or S.UI.Colors.Text
	local myTurn = S.clock.running and S.game.turn == S.myColor and not S.over
	local oppTurn = S.clock.running and S.game.turn ~= S.myColor and not S.over
	S.myCard.BackgroundColor3 = myTurn and Color3.fromRGB(40, 120, 80) or S.UI.Colors.PanelLight
	S.oppCard.BackgroundColor3 = oppTurn and Color3.fromRGB(150, 70, 60) or S.UI.Colors.PanelLight
end

local function sendMove(m, promo)
	clearSelection()
	S.ctx.send("move", { from = m.from, to = m.to, promo = promo })
end

local function showPromo(moves)
	S.promo = moves
	S.promoFrame.Visible = true
	S.UI.Pop(S.promoFrame, 0.8)
end

local function hidePromo()
	S.promo = nil
	S.promoFrame.Visible = false
end

local function buildUI()
	local UI = S.UI
	local ctx = S.ctx
	local gui = UI.Screen("ChessUI", 6)
	S.gui = gui

	S.status = UI.Label(gui, "Get ready!", 30, {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 14),
		Size = UDim2.fromOffset(460, 44),
	})

	local panel = UI.Panel(gui, {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -12, 0.5, 0),
		Size = UDim2.fromOffset(250, 566),
	})
	local sc = Instance.new("UIScale")
	local vp = Workspace.CurrentCamera and Workspace.CurrentCamera.ViewportSize or Vector2.new(1280, 720)
	sc.Scale = math.clamp(vp.Y / 780, 0.5, 1)
	sc.Parent = panel

	local oppSeat = (ctx.seatIndex == 1) and 2 or 1
	local function card(y, name, pieceColor)
		local f = UI.Panel(panel, {
			Position = UDim2.fromOffset(8, y),
			Size = UDim2.fromOffset(234, 58),
			BackgroundColor3 = UI.Colors.PanelLight,
		})
		local dot = Instance.new("Frame")
		dot.Size = UDim2.fromOffset(16, 16)
		dot.Position = UDim2.fromOffset(8, 8)
		dot.BackgroundColor3 = pieceColor == "w" and Color3.fromRGB(245, 245, 240) or Color3.fromRGB(30, 30, 36)
		dot.BorderSizePixel = 0
		UI.Corner(dot, 8)
		UI.Stroke(dot, Color3.fromRGB(200, 200, 210), 2)
		dot.Parent = f
		UI.Label(f, name, 18, {
			Position = UDim2.fromOffset(30, 3),
			Size = UDim2.new(1, -38, 0, 24),
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd,
			TextWrapped = false,
		})
		local clk = UI.Label(f, "5:00", 30, {
			Position = UDim2.fromOffset(30, 26),
			Size = UDim2.new(1, -38, 0, 30),
			TextXAlignment = Enum.TextXAlignment.Left,
		})
		return f, clk
	end

	local oppName = (ctx.seats[oppSeat] and ctx.seats[oppSeat].name) or "Opponent"
	local myName = (ctx.seats[ctx.seatIndex] and ctx.seats[ctx.seatIndex].name) or "You"
	S.oppCard, S.oppClock = card(8, oppName, Rules.opp(S.myColor))
	S.oppCapLabel = UI.Label(panel, "Taken: ", 15, {
		Position = UDim2.fromOffset(10, 70),
		Size = UDim2.fromOffset(230, 20),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = UI.Colors.Muted,
	})

	local list = Instance.new("ScrollingFrame")
	list.Position = UDim2.fromOffset(8, 94)
	list.Size = UDim2.fromOffset(234, 300)
	list.BackgroundColor3 = UI.Colors.Dark
	list.BackgroundTransparency = 0.3
	list.BorderSizePixel = 0
	list.ScrollBarThickness = 6
	list.CanvasSize = UDim2.new()
	list.AutomaticCanvasSize = Enum.AutomaticSize.Y
	UI.Corner(list, 10)
	list.Parent = panel
	local ll = Instance.new("UIListLayout")
	ll.SortOrder = Enum.SortOrder.LayoutOrder
	ll.Padding = UDim.new(0, 1)
	ll.Parent = list
	S.list = list

	S.myCapLabel = UI.Label(panel, "Taken: ", 15, {
		Position = UDim2.fromOffset(10, 398),
		Size = UDim2.fromOffset(230, 20),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = UI.Colors.Muted,
	})
	S.myCard, S.myClock = card(420, myName .. " (you)", S.myColor)

	-- buttons
	local resignBtn
	resignBtn = UI.Button(panel, "RESIGN", UI.Colors.Red, function()
		if S.over then
			return
		end
		if os.clock() < S.resignConfirm then
			S.resignConfirm = 0
			S.ctx.send("resign", {})
		else
			S.resignConfirm = os.clock() + 3
			resignBtn.Text = "SURE?"
			local sess = S
			task.delay(3, function()
				if S == sess and resignBtn.Parent then
					resignBtn.Text = "RESIGN"
				end
			end)
		end
	end, { Position = UDim2.fromOffset(8, 486), Size = UDim2.fromOffset(113, 34), TextSize = 18 })

	local drawBtn
	drawBtn = UI.Button(panel, "OFFER DRAW", UI.Colors.Blue, function()
		if S.over or os.clock() < S.drawCooldown then
			return
		end
		S.drawCooldown = os.clock() + 15
		S.ctx.send("offerDraw", {})
		S.UI.Toast("Draw offered", S.UI.Colors.Blue, 2)
		drawBtn.BackgroundTransparency = 0.5
		local sess = S
		task.delay(15, function()
			if S == sess and drawBtn.Parent then
				drawBtn.BackgroundTransparency = 0
			end
		end)
	end, { Position = UDim2.fromOffset(129, 486), Size = UDim2.fromOffset(113, 34), TextSize = 15 })

	UI.Button(panel, "CAMERA  (C)", UI.Colors.Purple, function()
		setView((S.view % 3) + 1)
	end, { Position = UDim2.fromOffset(8, 526), Size = UDim2.fromOffset(234, 30), TextSize = 17 })

	-- promotion picker
	local pf = UI.Panel(gui, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(420, 150),
		Visible = false,
		ZIndex = 10,
	})
	UI.Label(pf, "Promote your pawn!", 26, { Position = UDim2.fromOffset(0, 8), Size = UDim2.new(1, 0, 0, 34), ZIndex = 11 })
	local colors = { Q = UI.Colors.Gold, R = UI.Colors.Red, B = UI.Colors.Purple, N = UI.Colors.Green }
	for i, key in ipairs({ "Q", "R", "B", "N" }) do
		UI.Button(pf, PIECE_NAMES[key], colors[key], function()
			local moves = S.promo
			if not moves then
				return
			end
			local m = moves[1]
			hidePromo()
			sendMove(m, key)
		end, {
			Position = UDim2.fromOffset(12 + (i - 1) * 100, 60),
			Size = UDim2.fromOffset(92, 70),
			TextSize = 20,
			ZIndex = 11,
		})
	end
	S.promoFrame = pf

	-- incoming draw offer
	local df = UI.Panel(gui, {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 66),
		Size = UDim2.fromOffset(380, 100),
		Visible = false,
	})
	UI.Label(df, "Opponent offers a draw", 24, { Position = UDim2.fromOffset(0, 6), Size = UDim2.new(1, 0, 0, 32) })
	UI.Button(df, "ACCEPT", UI.Colors.Green, function()
		df.Visible = false
		S.ctx.send("acceptDraw", {})
	end, { Position = UDim2.fromOffset(20, 48), Size = UDim2.fromOffset(160, 42), TextSize = 20 })
	UI.Button(df, "DECLINE", UI.Colors.Red, function()
		df.Visible = false
		S.ctx.send("declineDraw", {})
	end, { Position = UDim2.fromOffset(200, 48), Size = UDim2.fromOffset(160, 42), TextSize = 20 })
	S.drawFrame = df
end

-- Game state ------------------------------------------------------------------------------------
local function pushMove(m)
	local san, _, nlegal = Rules.commit(S.game, m, S.legal)
	S.legal = nlegal
	S.sans[#S.sans + 1] = san
	if m.cap then
		table.insert(S.cap[Rules.COLOR[m.cap]], Rules.TYPE[m.cap])
	end
	S.lastMove = m
	return san
end

local function replay(moves)
	S.game = Rules.new()
	S.legal = Rules.legalMoves(S.game)
	S.sans = {}
	S.cap = { w = {}, b = {} }
	S.lastMove = nil
	for _, str in ipairs(moves) do
		local from, to, promo = Rules.parseMoveStr(str)
		local m = from and to and Rules.findMove(S.legal, from, to, promo) or nil
		if not m then
			break
		end
		pushMove(m)
	end
	clearSelection()
	hidePromo()
	showLastMove(S.lastMove)
	rebuildMoveList()
	updateCaptured()
end

local function requestSync()
	if os.clock() - S.lastSync < 1 then
		return
	end
	S.lastSync = os.clock()
	S.ctx.send("sync", {})
end

local function setClock(p)
	if type(p.w) == "number" then
		S.clock.w = p.w
	end
	if type(p.b) == "number" then
		S.clock.b = p.b
	end
	S.clock.t = os.clock()
	if p.running ~= nil then
		S.clock.running = p.running and true or false
	end
end

-- Input ------------------------------------------------------------------------------------------
local function castFrom(screenPos)
	local cam = Workspace.CurrentCamera
	if not cam then
		return nil
	end
	local ray = cam:ViewportPointToRay(screenPos.X, screenPos.Y)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { S.piecesFolder, S.tilesFolder, S.fx }
	return Workspace:Raycast(ray.Origin, ray.Direction * 800, params)
end

local function pickSquare(screenPos)
	local res = castFrom(screenPos)
	if not res then
		return nil
	end
	local name = res.Instance:GetAttribute("square")
	if type(name) ~= "string" then
		return nil
	end
	return Rules.nameToSq(name)
end

local function onSquareClicked(sq)
	if S.over or not S.started or S.promo then
		return
	end
	if S.game.turn ~= S.myColor then
		return
	end
	if S.selected then
		local moves = S.targets[sq]
		if moves then
			if moves[1].promo then
				showPromo(moves)
				clearMarkers()
			else
				sendMove(moves[1], nil)
			end
			return
		end
	end
	local p = S.game.board[sq]
	if p ~= 0 and Rules.COLOR[p] == S.myColor then
		selectSquare(sq)
	else
		clearSelection()
	end
end

local function updateHover()
	if not S.hover then
		return
	end
	local target = nil
	if UserInputService.MouseEnabled and S.started and not S.over and not S.promo and S.game.turn == S.myColor then
		local res = castFrom(UserInputService:GetMouseLocation())
		if res then
			local model = res.Instance:FindFirstAncestorOfClass("Model")
			if model and model:GetAttribute("pieceColor") == S.myColor then
				target = model
			end
		end
	end
	if S.hover.Adornee ~= target then
		S.hover.Adornee = target
	end
end

local function onRender(dt)
	if not S then
		return
	end
	local cam = Workspace.CurrentCamera
	if not cam then
		return
	end
	if cam.CameraType ~= Enum.CameraType.Scriptable then
		cam.CameraType = Enum.CameraType.Scriptable
	end
	S.camCF = S.camCF:Lerp(S.camTarget, 1 - math.exp(-dt * 2.5))
	local cf = S.camCF
	if S.shake > 0.01 then
		S.shake = math.max(0, S.shake - dt * 2.2)
		local a = S.shake * 1.4
		cf = cf * CFrame.new((math.random() - 0.5) * a, (math.random() - 0.5) * a, 0)
	end
	cam.CFrame = cf
	S.acc += dt
	if S.acc >= 0.1 then
		S.acc = 0
		updateClocks()
		updateHover()
	end
end

-- Module API ---------------------------------------------------------------------------------------
function C.Start(ctx)
	if S then
		C.Stop()
	end
	local UI = ctx.UI
	local game0 = Rules.new()
	S = {
		ctx = ctx,
		UI = UI,
		conns = {},
		ready = false,
		pending = {},
		game = game0,
		legal = Rules.legalMoves(game0),
		sans = {},
		cap = { w = {}, b = {} },
		myColor = (ctx.seatIndex == 1) and "w" or "b",
		started = false,
		over = false,
		selected = nil,
		targets = {},
		markers = {},
		lastParts = {},
		promo = nil,
		view = 1,
		shake = 0,
		acc = 0,
		lastSync = 0,
		resignConfirm = 0,
		drawCooldown = 0,
		clock = { w = 300, b = 300, t = os.clock(), running = false },
	}
	local sess = S

	S.fx = Instance.new("Folder")
	S.fx.Name = "ChessLocalFx"
	S.fx.Parent = Workspace
	S.piecesFolder = ctx.folder:WaitForChild("Pieces", 10) or ctx.folder
	S.tilesFolder = ctx.folder:WaitForChild("Tiles", 10) or ctx.folder
	if S ~= sess then
		return
	end

	local hl = Instance.new("Highlight")
	hl.FillColor = Color3.fromRGB(255, 255, 255)
	hl.FillTransparency = 0.7
	hl.OutlineColor = Color3.fromRGB(120, 255, 190)
	hl.DepthMode = Enum.HighlightDepthMode.Occluded
	hl.Parent = S.fx
	S.hover = hl

	buildUI()

	-- camera: fly in from high above
	local cam = Workspace.CurrentCamera
	S.prevCamType = cam.CameraType
	cam.CameraType = Enum.CameraType.Scriptable
	local s = (S.myColor == "w") and -1 or 1
	S.camCF = CFrame.lookAt(ctx.origin:PointToWorldSpace(Vector3.new(0, 240, 280 * s)), ctx.origin.Position)
	setView(1)

	table.insert(S.conns, RunService.RenderStepped:Connect(onRender))
	table.insert(S.conns, UserInputService.InputBegan:Connect(function(input, processed)
		if not S or processed then
			return
		end
		local t = input.UserInputType
		if t == Enum.UserInputType.MouseButton1 or t == Enum.UserInputType.Touch then
			local pos
			if t == Enum.UserInputType.Touch then
				pos = Vector2.new(input.Position.X, input.Position.Y) + GuiService:GetGuiInset()
			else
				pos = UserInputService:GetMouseLocation()
			end
			local sq = pickSquare(pos)
			if sq then
				onSquareClicked(sq)
			elseif S.selected then
				clearSelection()
			end
		elseif t == Enum.UserInputType.Keyboard and input.KeyCode == Enum.KeyCode.C then
			setView((S.view % 3) + 1)
		end
	end))

	refreshStatus()
	updateClocks()
	updateCaptured()

	-- UI is ready: flush events that arrived while Start was waiting on the arena
	S.ready = true
	local queued = S.pending
	S.pending = nil
	for _, e in ipairs(queued) do
		C.OnEvent(e[1], e[2])
	end
end

function C.OnEvent(msg, p)
	if not S then
		return
	end
	if not S.ready then
		table.insert(S.pending, { msg, p })
		return
	end
	local UI = S.UI
	if type(p) ~= "table" then
		p = {}
	end

	if msg == "sync" then
		replay(type(p.moves) == "table" and p.moves or {})
		S.started = p.started and true or false
		S.over = p.over and true or false
		setClock(p)
		refreshStatus()
		updateClocks()
	elseif msg == "go" then
		S.started = true
		S.clock.running = true
		S.clock.t = os.clock()
		UI.Banner(S.myColor == "w" and "YOU ARE WHITE" or "YOU ARE BLACK", UI.Colors.Gold, 1.6)
		refreshStatus()
	elseif msg == "clock" then
		setClock(p)
	elseif msg == "move" then
		if p.n ~= S.game.plies + 1 then
			requestSync()
			return
		end
		local promo = (type(p.promo) == "string" and p.promo ~= "") and p.promo or nil
		local m = Rules.findMove(S.legal, p.from, p.to, promo)
		if not m then
			requestSync()
			return
		end
		pushMove(m)
		clearSelection()
		hidePromo()
		if S.drawFrame then
			S.drawFrame.Visible = false
		end
		showLastMove(m)
		rebuildMoveList()
		updateCaptured()
		setClock(p)
		S.clock.running = true
		if m.cap then
			S.shake = 1
			UI.Sound("hit", 0.7)
		else
			UI.Sound("click", 0.35)
		end
		if p.check then
			UI.Toast("CHECK!", UI.Colors.Red, 1.6)
			UI.Sound("bad", 0.4)
		end
		refreshStatus()
		UI.Pop(S.status, 1.12)
		if S.game.turn == S.myColor and S.started and not p.check then
			UI.Toast("Your move", UI.Colors.Green, 1)
		end
	elseif msg == "drawOffer" then
		S.drawFrame.Visible = true
		UI.Pop(S.drawFrame, 0.85)
		UI.Sound("pop", 0.5)
		local sess = S
		task.delay(20, function()
			if S == sess and S.drawFrame then
				S.drawFrame.Visible = false
			end
		end)
	elseif msg == "drawDeclined" then
		UI.Toast("Draw declined", UI.Colors.Orange, 2)
	elseif msg == "reject" then
		UI.Toast(tostring(p.reason or "Move rejected"), UI.Colors.Red, 1.5)
		clearSelection()
		requestSync()
	elseif msg == "end" then
		S.over = true
		S.clock.running = false
		clearSelection()
		hidePromo()
		S.drawFrame.Visible = false
		refreshStatus()
		local winner = tonumber(p.winner) or 0
		local iWon = (winner == S.ctx.seatIndex)
		local sess = S
		local delay = (p.kind == "checkmate") and 0.9 or 0.2
		task.delay(delay, function()
			if S ~= sess then
				return
			end
			if p.kind == "checkmate" then
				UI.Banner("CHECKMATE!", UI.Colors.Gold, 2.2)
				UI.Sound("hit", 0.9)
				S.shake = 1.4
			elseif winner == 0 then
				UI.Banner("DRAW", UI.Colors.Blue, 2)
			elseif iWon then
				UI.Banner("YOU WIN!", UI.Colors.Green, 2)
			else
				UI.Banner("DEFEAT", UI.Colors.Red, 2)
			end
			UI.Toast(tostring(p.text or "Game over"), UI.Colors.PanelLight, 4)
			if iWon then
				UI.Confetti(110)
				UI.Sound("win", 0.6)
			end
		end)
	end
end

function C.Stop()
	local cur = S
	if not cur then
		return
	end
	S = nil
	for _, c in ipairs(cur.conns) do
		c:Disconnect()
	end
	if cur.gui then
		cur.gui:Destroy()
	end
	if cur.fx then
		cur.fx:Destroy()
	end
	local cam = Workspace.CurrentCamera
	if cam then
		cam.CameraType = Enum.CameraType.Custom
		local char = Players.LocalPlayer.Character
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if hum then
			cam.CameraSubject = hum
		end
	end
end

return C
