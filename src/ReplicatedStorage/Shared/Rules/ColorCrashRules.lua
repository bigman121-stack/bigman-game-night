-- Color Crash: deck + rule helpers shared by server and client.
-- Card = { id = number, color = "R"|"B"|"G"|"Y"|"W", kind = string, n = number }
-- kinds: num, freeze (skip), flip (reverse), draw2, swap (hand swap), rainbow (wild), rainbow4 (wild +4)

local Rules = {}

Rules.COLORS = { "R", "B", "G", "Y" }
Rules.ColorNames = { R = "Red", B = "Blue", G = "Green", Y = "Yellow", W = "Rainbow" }
Rules.ColorRGB = {
	R = Color3.fromRGB(239, 68, 68),
	B = Color3.fromRGB(59, 130, 246),
	G = Color3.fromRGB(34, 197, 94),
	Y = Color3.fromRGB(250, 204, 21),
	W = Color3.fromRGB(168, 85, 247),
}

Rules.TURN_TIME = 15
Rules.CRASH_WINDOW = 3
Rules.START_HAND = 7
Rules.MAX_TIME = 720 -- 12 minutes

function Rules.IsColor(c)
	return c == "R" or c == "B" or c == "G" or c == "Y"
end

function Rules.BuildDeck()
	local deck = {}
	local id = 0
	local function add(color, kind, n)
		id += 1
		deck[#deck + 1] = { id = id, color = color, kind = kind, n = n or 0 }
	end
	for _, c in ipairs(Rules.COLORS) do
		add(c, "num", 0)
		for n = 1, 9 do
			add(c, "num", n)
			add(c, "num", n)
		end
		for _ = 1, 2 do
			add(c, "freeze")
			add(c, "flip")
			add(c, "draw2")
		end
		add(c, "swap")
	end
	for _ = 1, 4 do
		add("W", "rainbow")
		add("W", "rainbow4")
	end
	return deck
end

function Rules.Shuffle(list, rng)
	for i = #list, 2, -1 do
		local j = rng:NextInteger(1, i)
		list[i], list[j] = list[j], list[i]
	end
end

-- pending > 0 means a +2 stack is waiting: only another Draw 2 may be played.
function Rules.CanPlay(card, top, curColor, pending)
	if pending and pending > 0 then
		return card.kind == "draw2"
	end
	if card.color == "W" then
		return true
	end
	if card.color == curColor then
		return true
	end
	if top and card.kind == top.kind then
		if card.kind == "num" then
			return card.n == top.n
		end
		return true
	end
	return false
end

function Rules.CardPoints(card)
	if card.kind == "num" then
		return card.n
	end
	if card.color == "W" then
		return 50
	end
	return 20
end

function Rules.NextSeat(cur, dir, n, steps)
	return ((cur - 1 + dir * (steps or 1)) % n) + 1
end

local CENTER = {
	freeze = "FREEZE",
	flip = "FLIP",
	draw2 = "+2",
	swap = "SWAP",
	rainbow = "RAINBOW",
	rainbow4 = "+4",
}
local CORNER = {
	freeze = "FZ",
	flip = "FL",
	draw2 = "+2",
	swap = "SW",
	rainbow = "RB",
	rainbow4 = "+4",
}

function Rules.Label(card)
	if card.kind == "num" then
		return tostring(card.n)
	end
	return CENTER[card.kind] or "?"
end

function Rules.Corner(card)
	if card.kind == "num" then
		return tostring(card.n)
	end
	return CORNER[card.kind] or "?"
end

function Rules.Name(card)
	local c = Rules.ColorNames[card.color] or "?"
	if card.kind == "num" then
		return c .. " " .. tostring(card.n)
	end
	if card.color == "W" then
		return card.kind == "rainbow4" and "Rainbow +4" or "Rainbow"
	end
	local names = { freeze = "Freeze", flip = "Flip", draw2 = "Draw 2", swap = "Swap" }
	return c .. " " .. (names[card.kind] or "?")
end

-- Seat geometry: seat i of n around the table. Returns a unit vector from the
-- table centre towards that seat (seat 1 sits on the +Z side of the origin).
function Rules.SeatDir(origin, i, n)
	local a = (i - 1) / n * math.pi * 2
	return origin:VectorToWorldSpace(Vector3.new(math.sin(a), 0, math.cos(a)))
end

-- Builds the card face (works inside a ScreenGui or a SurfaceGui).
function Rules.BuildFace(parent, card)
	local col = Rules.ColorRGB[card.color] or Rules.ColorRGB.W
	local f = Instance.new("Frame")
	f.Name = "Face"
	f.Size = UDim2.fromScale(1, 1)
	f.BackgroundColor3 = col
	f.BorderSizePixel = 0

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.09, 0)
	corner.Parent = f

	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.new(1, 1, 1)
	stroke.Thickness = 4
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = f

	local textColor = col
	if card.color == "W" then
		f.BackgroundColor3 = Color3.new(1, 1, 1)
		local g = Instance.new("UIGradient")
		g.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Rules.ColorRGB.R),
			ColorSequenceKeypoint.new(0.33, Rules.ColorRGB.B),
			ColorSequenceKeypoint.new(0.66, Rules.ColorRGB.G),
			ColorSequenceKeypoint.new(1, Rules.ColorRGB.Y),
		})
		g.Rotation = 45
		g.Parent = f
		textColor = Color3.fromRGB(70, 40, 140)
	end

	local oval = Instance.new("Frame")
	oval.Name = "Oval"
	oval.AnchorPoint = Vector2.new(0.5, 0.5)
	oval.Position = UDim2.fromScale(0.5, 0.5)
	oval.Size = UDim2.fromScale(0.78, 0.6)
	oval.BackgroundColor3 = Color3.new(1, 1, 1)
	oval.BorderSizePixel = 0
	oval.Rotation = -12
	local oc = Instance.new("UICorner")
	oc.CornerRadius = UDim.new(0.5, 0)
	oc.Parent = oval
	oval.Parent = f

	local function mkLabel(text, pos, size, anchor, rot, color)
		local l = Instance.new("TextLabel")
		l.BackgroundTransparency = 1
		l.AnchorPoint = anchor
		l.Position = pos
		l.Size = size
		l.Rotation = rot
		l.Text = text
		l.Font = Enum.Font.FredokaOne
		l.TextScaled = true
		l.TextColor3 = color
		l.ZIndex = 3
		l.Parent = f
		return l
	end

	local center = mkLabel(
		Rules.Label(card),
		UDim2.fromScale(0.5, 0.5),
		UDim2.fromScale(0.7, card.kind == "num" and 0.5 or 0.28),
		Vector2.new(0.5, 0.5),
		0,
		textColor
	)
	local cs = Instance.new("UIStroke")
	cs.Thickness = 2
	cs.Color = Color3.fromRGB(20, 16, 40)
	cs.Parent = center

	local small = Rules.Corner(card)
	local tl = mkLabel(small, UDim2.fromScale(0.07, 0.04), UDim2.fromScale(0.3, 0.15), Vector2.new(0, 0), 0, Color3.new(1, 1, 1))
	local br = mkLabel(small, UDim2.fromScale(0.93, 0.96), UDim2.fromScale(0.3, 0.15), Vector2.new(1, 1), 180, Color3.new(1, 1, 1))
	for _, l in ipairs({ tl, br }) do
		local s = Instance.new("UIStroke")
		s.Thickness = 2
		s.Color = Color3.fromRGB(20, 16, 40)
		s.Parent = l
	end

	f.Parent = parent
	return f
end

return Rules
