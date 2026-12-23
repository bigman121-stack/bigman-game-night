-- Client-side UI helpers: one consistent, bouncy, cartoony look for every game.
-- Everything is built from code (no asset uploads needed).
--
--   local UI = require(ReplicatedStorage.Shared.UIKit)
--   local gui = UI.Screen("ChessUI")                 -- ScreenGui in PlayerGui
--   local panel = UI.Panel(gui, {Size=UDim2.fromScale(.3,.2), Position=...})
--   local btn = UI.Button(panel, "Roll!", UI.Colors.Green, function() ... end)
--   UI.Label(panel, "Hello", 24)
--   UI.Toast("Your turn!")                           -- top-centre popup
--   UI.Banner("CHECKMATE!", UI.Colors.Gold)          -- huge centre splash
--   UI.Pop(guiObject)                                -- scale bounce
--   UI.Sound("click")                                -- built-in UI sounds

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local SoundService = game:GetService("SoundService")
local TextService = game:GetService("TextService")

local UI = {}

UI.Font = Enum.Font.FredokaOne
UI.BodyFont = Enum.Font.GothamBold

UI.Colors = {
	Bg = Color3.fromRGB(24, 20, 44),
	Panel = Color3.fromRGB(40, 34, 72),
	PanelLight = Color3.fromRGB(62, 54, 104),
	Text = Color3.fromRGB(255, 255, 255),
	Muted = Color3.fromRGB(190, 185, 220),
	Green = Color3.fromRGB(46, 204, 113),
	Red = Color3.fromRGB(231, 76, 60),
	Blue = Color3.fromRGB(52, 152, 219),
	Yellow = Color3.fromRGB(241, 196, 15),
	Purple = Color3.fromRGB(155, 89, 182),
	Orange = Color3.fromRGB(230, 126, 34),
	Gold = Color3.fromRGB(255, 200, 40),
	Dark = Color3.fromRGB(15, 12, 28),
}

-- Free Roblox library sound ids (rbxasset/rbxassetid). Missing ids fail silently.
UI.Sounds = {
	click = "rbxasset://sounds/electronicpingshort.wav",
	pop = "rbxasset://sounds/button.wav",
	win = "rbxasset://sounds/victory.wav",
	bad = "rbxasset://sounds/uuhhh.mp3",
	swoosh = "rbxasset://sounds/swoosh.wav",
	coin = "rbxasset://sounds/electronicpingshort.wav",
	hit = "rbxasset://sounds/hit.wav",
	dice = "rbxasset://sounds/clickfast.wav",
}

local function playerGui(): PlayerGui
	return Players.LocalPlayer:WaitForChild("PlayerGui") :: PlayerGui
end

function UI.Sound(name: string, volume: number?)
	local id = UI.Sounds[name] or name
	local s = Instance.new("Sound")
	s.SoundId = id
	s.Volume = volume or 0.5
	s.Parent = SoundService
	s:Play()
	s.Ended:Connect(function()
		s:Destroy()
	end)
	task.delay(6, function()
		if s.Parent then
			s:Destroy()
		end
	end)
end

function UI.Corner(obj: GuiObject, radius: number?)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius or 12)
	c.Parent = obj
	return c
end

function UI.Stroke(obj: GuiObject, color: Color3?, thickness: number?)
	local s = Instance.new("UIStroke")
	s.Color = color or UI.Colors.Dark
	s.Thickness = thickness or 3
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Parent = obj
	return s
end

-- Small-screen scaling. Every UI in the game is laid out in pixels for a
-- screen at least DESIGN_W x DESIGN_H. On smaller screens (phones, low-res
-- windows) each ScreenGui gets a "Root" frame that is made bigger than the
-- screen by 1/scale and then shrunk with a UIScale, so the whole layout keeps
-- its proportions and simply gets smaller instead of overlapping.
UI.DESIGN_W = 1100
UI.DESIGN_H = 620
UI.MIN_SCALE = 0.4

function UI.ScaleFor(size: Vector2): number
	if size.X <= 0 or size.Y <= 0 then
		return 1
	end
	return math.clamp(math.min(size.X / UI.DESIGN_W, size.Y / UI.DESIGN_H), UI.MIN_SCALE, 1)
end

-- Size of a screen's layout space in design pixels (use instead of
-- gui.AbsoluteSize when placing things with offsets).
function UI.VirtualSize(gui: Instance): Vector2
	local root = gui:FindFirstChild("Root")
	if root and root:IsA("GuiObject") then
		local sc = root:FindFirstChild("RootScale") :: UIScale?
		local s = sc and sc.Scale or 1
		return root.AbsoluteSize / s
	end
	return (gui :: any).AbsoluteSize
end

-- insets: Enum.ScreenInsets. Default CoreUISafeInsets keeps UI clear of the
-- Roblox top-bar buttons and phone notches.
function UI.Screen(name: string, displayOrder: number?, insets: Enum.ScreenInsets?): ScreenGui
	local pg = playerGui()
	local old = pg:FindFirstChild(name)
	if old then
		old:Destroy()
	end
	local g = Instance.new("ScreenGui")
	g.Name = name
	g.ResetOnSpawn = false
	g.ScreenInsets = insets or Enum.ScreenInsets.CoreUISafeInsets
	g.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	g.DisplayOrder = displayOrder or 5

	local root = Instance.new("Frame")
	root.Name = "Root"
	root.BackgroundTransparency = 1
	root.BorderSizePixel = 0
	root.Size = UDim2.fromScale(1, 1)
	root.Parent = g
	local sc = Instance.new("UIScale")
	sc.Name = "RootScale"
	sc.Parent = root
	local function rescale()
		local s = UI.ScaleFor(g.AbsoluteSize)
		sc.Scale = s
		root.Size = UDim2.fromScale(1 / s, 1 / s)
	end
	g:GetPropertyChangedSignal("AbsoluteSize"):Connect(rescale)

	-- Callers parent straight to the ScreenGui; move their frames into Root.
	g.ChildAdded:Connect(function(child)
		if child ~= root and child:IsA("GuiObject") then
			task.defer(function()
				if child.Parent == g then
					child.Parent = root
				end
			end)
		end
	end)
	g.Parent = pg
	rescale()
	return g
end

local function apply(obj: Instance, props: { [string]: any }?)
	if props then
		for k, v in pairs(props) do
			(obj :: any)[k] = v
		end
	end
	return obj
end

function UI.Panel(parent: Instance, props: { [string]: any }?): Frame
	local f = Instance.new("Frame")
	f.BackgroundColor3 = UI.Colors.Panel
	f.BorderSizePixel = 0
	UI.Corner(f, 16)
	UI.Stroke(f, UI.Colors.Dark, 3)
	apply(f, props)
	f.Parent = parent
	return f
end

function UI.Label(parent: Instance, text: string, size: number?, props: { [string]: any }?): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Text = text
	l.Font = UI.Font
	l.TextSize = size or 22
	l.TextColor3 = UI.Colors.Text
	l.Size = UDim2.new(1, 0, 0, (size or 22) + 8)
	l.TextWrapped = true
	local s = Instance.new("UIStroke")
	s.Thickness = (size or 22) < 18 and 1 or 2 -- thick outlines blur small text
	s.Color = UI.Colors.Dark
	s.Parent = l
	apply(l, props)
	l.Parent = parent
	return l
end

function UI.Pop(obj: GuiObject, amount: number?)
	local scale = obj:FindFirstChild("PopScale") :: UIScale?
	if not scale then
		scale = Instance.new("UIScale")
		scale.Name = "PopScale"
		scale.Parent = obj
	end
	local sc = scale :: UIScale
	sc.Scale = amount or 1.15
	TweenService:Create(sc, TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
end

-- Chunky cartoon button with hover grow + press squish + click sound.
function UI.Button(parent: Instance, text: string, color: Color3?, onClick: (() -> ())?, props: { [string]: any }?): TextButton
	local b = Instance.new("TextButton")
	b.AutoButtonColor = false
	b.BackgroundColor3 = color or UI.Colors.Blue
	b.Text = text
	b.Font = UI.Font
	b.TextSize = 24
	b.TextColor3 = UI.Colors.Text
	b.Size = UDim2.fromOffset(180, 56)
	UI.Corner(b, 14)
	UI.Stroke(b, UI.Colors.Dark, 3)
	local ts = Instance.new("UIStroke")
	ts.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
	ts.Thickness = 2
	ts.Color = UI.Colors.Dark
	ts.Parent = b
	local grad = Instance.new("UIGradient")
	grad.Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(190, 190, 190))
	grad.Rotation = 90
	grad.Parent = b
	local scale = Instance.new("UIScale")
	scale.Parent = b
	b.MouseEnter:Connect(function()
		TweenService:Create(scale, TweenInfo.new(0.12), { Scale = 1.06 }):Play()
	end)
	b.MouseLeave:Connect(function()
		TweenService:Create(scale, TweenInfo.new(0.12), { Scale = 1 }):Play()
	end)
	b.MouseButton1Down:Connect(function()
		TweenService:Create(scale, TweenInfo.new(0.06), { Scale = 0.92 }):Play()
	end)
	b.MouseButton1Up:Connect(function()
		TweenService:Create(scale, TweenInfo.new(0.2, Enum.EasingStyle.Back), { Scale = 1.06 }):Play()
	end)
	if onClick then
		b.Activated:Connect(function()
			UI.Sound("click", 0.4)
			onClick()
		end)
	end
	apply(b, props)
	b.Parent = parent
	return b
end

function UI.List(parent: Instance, padding: number?, horizontal: boolean?): UIListLayout
	local l = Instance.new("UIListLayout")
	l.Padding = UDim.new(0, padding or 8)
	l.FillDirection = horizontal and Enum.FillDirection.Horizontal or Enum.FillDirection.Vertical
	l.HorizontalAlignment = Enum.HorizontalAlignment.Center
	l.VerticalAlignment = Enum.VerticalAlignment.Center
	l.SortOrder = Enum.SortOrder.LayoutOrder
	l.Parent = parent
	return l
end

function UI.Padding(parent: Instance, px: number)
	local p = Instance.new("UIPadding")
	p.PaddingTop = UDim.new(0, px)
	p.PaddingBottom = UDim.new(0, px)
	p.PaddingLeft = UDim.new(0, px)
	p.PaddingRight = UDim.new(0, px)
	p.Parent = parent
	return p
end

-- Toasts stack at the top centre and fade out.
local toastGui: ScreenGui? = nil
function UI.Toast(text: string, color: Color3?, seconds: number?)
	if not toastGui or not toastGui.Parent then
		toastGui = UI.Screen("UIKitToasts", 50)
		local holder = Instance.new("Frame")
		holder.Name = "Holder"
		holder.BackgroundTransparency = 1
		holder.AnchorPoint = Vector2.new(0.5, 0)
		holder.Position = UDim2.new(0.5, 0, 0, 70)
		holder.Size = UDim2.new(0, 520, 0, 400)
		holder.Parent = toastGui
		local l = UI.List(holder, 6)
		l.VerticalAlignment = Enum.VerticalAlignment.Top
	end
	local holder = (toastGui :: ScreenGui):FindFirstChild("Holder", true) :: Frame
	local t = UI.Panel(holder, {
		Size = UDim2.new(1, 0, 0, 48),
		BackgroundColor3 = color or UI.Colors.PanelLight,
	})
	UI.Label(t, text, 22, { Size = UDim2.fromScale(1, 1) })
	UI.Pop(t, 1.25)
	UI.Sound("pop", 0.3)
	task.delay(seconds or 2.5, function()
		if t.Parent then
			TweenService:Create(t, TweenInfo.new(0.3), { BackgroundTransparency = 1 }):Play()
			for _, d in ipairs(t:GetDescendants()) do
				if d:IsA("TextLabel") then
					TweenService:Create(d, TweenInfo.new(0.3), { TextTransparency = 1 }):Play()
				elseif d:IsA("UIStroke") then
					TweenService:Create(d, TweenInfo.new(0.3), { Transparency = 1 }):Play()
				end
			end
			task.wait(0.35)
			t:Destroy()
		end
	end)
end

-- Huge centre splash text ("YOUR TURN!", "CRASH!", "BANKRUPT!").
function UI.Banner(text: string, color: Color3?, seconds: number?)
	local g = UI.Screen("UIKitBanner_" .. tostring(math.random(1, 1e6)), 60)
	local l = UI.Label(g, text, 72, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.4),
		Size = UDim2.fromScale(0.9, 0.2),
		TextColor3 = color or UI.Colors.Gold,
		TextScaled = true,
	})
	local st = l:FindFirstChildOfClass("UIStroke")
	if st then
		st.Thickness = 5
	end
	local sc = Instance.new("UIScale")
	sc.Scale = 0.2
	sc.Parent = l
	TweenService:Create(sc, TweenInfo.new(0.45, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	l.Rotation = -6
	TweenService:Create(l, TweenInfo.new(0.45, Enum.EasingStyle.Back), { Rotation = 0 }):Play()
	task.delay(seconds or 1.6, function()
		TweenService:Create(sc, TweenInfo.new(0.25, Enum.EasingStyle.Back, Enum.EasingDirection.In), { Scale = 0 }):Play()
		task.wait(0.3)
		g:Destroy()
	end)
end

-- Simple confetti burst over the screen (wins, big moments).
function UI.Confetti(count: number?)
	local g = UI.Screen("UIKitConfetti_" .. tostring(math.random(1, 1e6)), 55)
	local palette = { UI.Colors.Red, UI.Colors.Yellow, UI.Colors.Green, UI.Colors.Blue, UI.Colors.Purple, UI.Colors.Orange }
	for _ = 1, count or 80 do
		local p = Instance.new("Frame")
		p.BorderSizePixel = 0
		p.Size = UDim2.fromOffset(math.random(8, 14), math.random(12, 20))
		p.BackgroundColor3 = palette[math.random(1, #palette)]
		p.Position = UDim2.new(math.random(), 0, -0.05, 0)
		p.Rotation = math.random(0, 360)
		p.Parent = g
		local dur = 1.6 + math.random() * 1.4
		TweenService:Create(p, TweenInfo.new(dur, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
			Position = UDim2.new(p.Position.X.Scale + (math.random() - 0.5) * 0.3, 0, 1.1, 0),
			Rotation = p.Rotation + math.random(-540, 540),
		}):Play()
	end
	task.delay(3.2, function()
		g:Destroy()
	end)
end

-- Gold coin drawn from frames (the 🪙 emoji does not render in Roblox).
function UI.Coin(parent: Instance, size: number?, props: { [string]: any }?): Frame
	local s = size or 24
	local coin = Instance.new("Frame")
	coin.Name = "Coin"
	coin.Size = UDim2.fromOffset(s, s)
	coin.BackgroundColor3 = Color3.fromRGB(255, 200, 40)
	coin.BorderSizePixel = 0
	UI.Corner(coin, s)
	UI.Stroke(coin, Color3.fromRGB(150, 90, 0), math.max(1, s / 12))
	local inner = Instance.new("Frame")
	inner.AnchorPoint = Vector2.new(0.5, 0.5)
	inner.Position = UDim2.fromScale(0.5, 0.5)
	inner.Size = UDim2.fromScale(0.7, 0.7)
	inner.BackgroundColor3 = Color3.fromRGB(255, 225, 90)
	inner.BorderSizePixel = 0
	inner.Parent = coin
	UI.Corner(inner, s)
	local mark = Instance.new("TextLabel")
	mark.BackgroundTransparency = 1
	mark.Size = UDim2.fromScale(1, 1)
	mark.Text = "B"
	mark.Font = UI.Font
	mark.TextScaled = true
	mark.TextColor3 = Color3.fromRGB(200, 120, 0)
	mark.Parent = inner
	local shine = Instance.new("Frame")
	shine.Position = UDim2.fromScale(0.2, 0.14)
	shine.Size = UDim2.fromScale(0.22, 0.22)
	shine.BackgroundColor3 = Color3.new(1, 1, 1)
	shine.BackgroundTransparency = 0.25
	shine.BorderSizePixel = 0
	shine.ZIndex = 2
	shine.Parent = coin
	UI.Corner(shine, s)
	apply(coin, props)
	coin.Parent = parent
	return coin
end

-- Coin icon + number side by side. Returns the row and its TextLabel.
function UI.CoinText(parent: Instance, text: string, size: number?, props: { [string]: any }?): (Frame, TextLabel)
	local s = size or 22
	local row = Instance.new("Frame")
	row.Name = "CoinText"
	row.BackgroundTransparency = 1
	row.Size = UDim2.new(1, 0, 0, s + 8)
	local list = UI.List(row, math.max(4, s // 4), true)
	list.HorizontalAlignment = Enum.HorizontalAlignment.Center
	UI.Coin(row, s, { LayoutOrder = 1 })
	local label = UI.Label(row, text, s, { LayoutOrder = 2, AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(0, s + 6), TextWrapped = false })
	apply(row, props)
	row.Parent = parent
	return row, label
end

-- Button that shows a coin icon before the price.
function UI.PriceButton(parent: Instance, amount: number, color: Color3?, onClick: (() -> ())?, props: { [string]: any }?): TextButton
	local b = UI.Button(parent, "", color, onClick, props)
	local size = (props and props.TextSize) or 20
	UI.CoinText(b, UI.Comma(amount), size, { Size = UDim2.fromScale(1, 1) })
	return b
end

-- Diagonal light sweep that loops across a frame (makes cards feel premium).
function UI.Shine(frame: GuiObject, every: number?)
	-- the sweep lives in its own clipping layer so ribbons on the card can
	-- still poke out past the edges
	local clip = Instance.new("Frame")
	clip.Name = "ShineClip"
	clip.BackgroundTransparency = 1
	clip.Size = UDim2.fromScale(1, 1)
	clip.ClipsDescendants = true
	clip.ZIndex = 8
	clip.Parent = frame
	local bar = Instance.new("Frame")
	bar.Name = "Shine"
	bar.BackgroundColor3 = Color3.new(1, 1, 1)
	bar.BackgroundTransparency = 0.75
	bar.BorderSizePixel = 0
	bar.Rotation = 20
	bar.Size = UDim2.new(0, 40, 2, 0)
	bar.AnchorPoint = Vector2.new(0.5, 0.5)
	bar.Position = UDim2.new(-0.3, 0, 0.5, 0)
	bar.ZIndex = 8
	bar.Parent = clip
	task.spawn(function()
		while bar.Parent do
			bar.Position = UDim2.new(-0.3, 0, 0.5, 0)
			TweenService:Create(bar, TweenInfo.new(0.9, Enum.EasingStyle.Sine), { Position = UDim2.new(1.3, 0, 0.5, 0) }):Play()
			task.wait(0.9 + (every or 2.5))
		end
	end)
	return bar
end

-- Small tilted ribbon in a card corner ("BEST VALUE", "-35%").
function UI.Ribbon(parent: GuiObject, text: string, color: Color3?)
	local r = Instance.new("TextLabel")
	r.Name = "Ribbon"
	r.AnchorPoint = Vector2.new(1, 0)
	r.Position = UDim2.new(1, 6, 0, -8)
	r.Size = UDim2.fromOffset(math.max(70, #text * 10 + 16), 26)
	r.Rotation = 8
	r.BackgroundColor3 = color or UI.Colors.Red
	r.Text = text
	r.Font = UI.Font
	r.TextSize = 15
	r.TextColor3 = UI.Colors.Text
	r.ZIndex = 9
	UI.Corner(r, 8)
	UI.Stroke(r, UI.Colors.Dark, 2)
	r.Parent = parent
	task.spawn(function()
		while r.Parent do
			TweenService:Create(r, TweenInfo.new(0.5, Enum.EasingStyle.Sine), { Rotation = 3 }):Play()
			task.wait(0.5)
			TweenService:Create(r, TweenInfo.new(0.5, Enum.EasingStyle.Sine), { Rotation = 8 }):Play()
			task.wait(0.5)
		end
	end)
	return r
end

-- Vertical colour gradient on a frame.
function UI.Gradient(frame: GuiObject, top: Color3, bottom: Color3)
	local g = Instance.new("UIGradient")
	g.Color = ColorSequence.new(top, bottom)
	g.Rotation = 90
	g.Parent = frame
	return g
end

-- A prize wheel drawn as a true pie chart: equal wedges with straight edges,
-- thin dividers, a gold rim with light bulbs and a centre cap.
-- segments = { { label = "50 Coins", color = Color3 }, ... }
-- Wedge i is centred at (i-1) * 360/#segments degrees clockwise from the top,
-- so rotating the returned frame to -(i-1)*seg puts wedge i under a top pointer.
--
-- How a wedge is cut: a circle frame whose UIGradient hides half of it (one
-- straight edge), inside a CanvasGroup whose own UIGradient hides another
-- half (the second edge). What is left is exactly the wedge.
local HALF = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 0),
	NumberSequenceKeypoint.new(0.499, 0),
	NumberSequenceKeypoint.new(0.501, 1),
	NumberSequenceKeypoint.new(1, 1),
})

UI.WheelColors = {
	Color3.fromRGB(214, 64, 69), -- red
	Color3.fromRGB(232, 126, 44), -- orange
	Color3.fromRGB(230, 180, 40), -- gold
	Color3.fromRGB(64, 168, 96), -- green
	Color3.fromRGB(38, 160, 170), -- teal
	Color3.fromRGB(58, 110, 205), -- blue
	Color3.fromRGB(128, 82, 196), -- purple
	Color3.fromRGB(205, 76, 150), -- pink
}

-- Spin prizes -> wheel segments with the shared colour order.
function UI.WheelSegments(prizes)
	local list = {}
	for i, p in ipairs(prizes) do
		list[i] = {
			label = p.wheel or p.label,
			sub = p.sub,
			color = UI.WheelColors[((i - 1) % #UI.WheelColors) + 1],
		}
	end
	return list
end

function UI.PieWheel(parent: Instance, segments, props: { [string]: any }?): Frame
	local n = #segments
	local seg = 360 / n
	local wheel = Instance.new("Frame")
	wheel.Name = "PieWheel"
	wheel.BackgroundColor3 = Color3.fromRGB(150, 95, 10)
	wheel.Size = UDim2.fromOffset(300, 300)
	wheel.BorderSizePixel = 0
	UI.Corner(wheel, 1000)
	UI.Stroke(wheel, UI.Colors.Dark, 3)
	local ratio = Instance.new("UIAspectRatioConstraint")
	ratio.Parent = wheel

	-- gold rim
	local rim = Instance.new("Frame")
	rim.AnchorPoint = Vector2.new(0.5, 0.5)
	rim.Position = UDim2.fromScale(0.5, 0.5)
	rim.Size = UDim2.fromScale(0.97, 0.97)
	rim.BackgroundColor3 = Color3.new(1, 1, 1)
	rim.BorderSizePixel = 0
	rim.Parent = wheel
	UI.Corner(rim, 1000)
	UI.Gradient(rim, Color3.fromRGB(255, 225, 110), Color3.fromRGB(205, 140, 20))

	local face = Instance.new("Frame")
	face.Name = "Face"
	face.AnchorPoint = Vector2.new(0.5, 0.5)
	face.Position = UDim2.fromScale(0.5, 0.5)
	face.Size = UDim2.fromScale(0.86, 0.86)
	face.BackgroundTransparency = 1
	face.Parent = wheel

	for i, s in ipairs(segments) do
		local a = (i - 1) * seg - seg / 2 -- wedge spans [a, a + seg]
		local group = Instance.new("CanvasGroup")
		group.Name = "Wedge" .. i
		group.BackgroundTransparency = 1
		group.Size = UDim2.fromScale(1, 1)
		group.Parent = face
		local g2 = Instance.new("UIGradient")
		g2.Transparency = HALF
		g2.Rotation = a + seg -- keeps angles in [a + seg - 180, a + seg]
		g2.Parent = group
		local disc = Instance.new("Frame")
		disc.Size = UDim2.fromScale(1, 1)
		disc.BackgroundColor3 = Color3.new(1, 1, 1)
		disc.BorderSizePixel = 0
		disc.Parent = group
		UI.Corner(disc, 1000)
		local g1 = Instance.new("UIGradient")
		g1.Transparency = HALF
		g1.Rotation = a + 180 -- keeps angles in [a, a + 180]
		g1.Parent = disc
		disc.BackgroundColor3 = s.color

		-- divider line on the wedge's leading edge
		local divHolder = Instance.new("Frame")
		divHolder.BackgroundTransparency = 1
		divHolder.AnchorPoint = Vector2.new(0.5, 0.5)
		divHolder.Position = UDim2.fromScale(0.5, 0.5)
		divHolder.Size = UDim2.fromScale(1, 1)
		divHolder.Rotation = a
		divHolder.ZIndex = 3
		divHolder.Parent = face
		local div = Instance.new("Frame")
		div.AnchorPoint = Vector2.new(0.5, 0)
		div.Position = UDim2.fromScale(0.5, 0)
		div.Size = UDim2.new(0, 3, 0.5, 0)
		div.BackgroundColor3 = Color3.fromRGB(255, 240, 200)
		div.BorderSizePixel = 0
		div.ZIndex = 3
		div.Parent = divHolder

		-- Label along the wedge's middle, kept between the centre cap and the
		-- rim (radius 0.15-0.45 of the face). Wedges on the left half are
		-- turned the other way so no text sits upside down. Every label has the
		-- same height and the box is long enough for the longest word
		-- ("RAINBOW"), so TextScaled gives every wedge the same text size.
		local mid = a + seg / 2
		local labelHolder = Instance.new("Frame")
		labelHolder.BackgroundTransparency = 1
		labelHolder.AnchorPoint = Vector2.new(0.5, 0.5)
		labelHolder.Position = UDim2.fromScale(0.5, 0.5)
		labelHolder.Size = UDim2.fromScale(1, 1)
		labelHolder.Rotation = mid
		labelHolder.ZIndex = 4
		labelHolder.Parent = face
		local box = Instance.new("Frame")
		box.BackgroundTransparency = 1
		box.AnchorPoint = Vector2.new(0.5, 0.5)
		box.Position = UDim2.fromScale(0.5, 0.195)
		box.Size = UDim2.fromScale(0.34, 0.16)
		local m = mid % 360
		box.Rotation = (m > 180.5 and m < 359.5) and 90 or -90
		box.ZIndex = 4
		box.Parent = labelHolder
		-- TextScaled is NOT used here: it measures once while the menu's pop-in
		-- animation is still tiny and then never grows (labels came out ~1/3
		-- size). Instead the size is worked out from the label's own box in
		-- design pixels (AbsoluteSize divided by any UIScale above it), so it is
		-- the same however the menu animates or the screen is scaled.
		local function text(str: string, y: number, h: number, color: Color3, stroke: number)
			local l = Instance.new("TextLabel")
			l.BackgroundTransparency = 1
			l.Position = UDim2.fromScale(0, y)
			l.Size = UDim2.fromScale(1, h)
			l.Text = str
			l.TextScaled = true -- fallback until fit() can measure (e.g. world SurfaceGuis built on the server)
			l.TextWrapped = false
			l.Font = UI.Font
			l.TextColor3 = color
			l.ZIndex = 4
			l.Parent = box
			local st = Instance.new("UIStroke")
			st.Thickness = stroke
			st.Color = UI.Colors.Dark
			st.Parent = l
			local widthPer = TextService:GetTextSize(str, 100, UI.Font, Vector2.new(10000, 10000)).X / 100
			local function fit()
				local scale = 1
				local a: Instance? = l.Parent
				while a do
					local us = a:FindFirstChildOfClass("UIScale")
					if us then
						scale *= us.Scale
					end
					a = a.Parent
				end
				if scale <= 0 then
					return
				end
				local w = l.AbsoluteSize.X / scale
				local hh = l.AbsoluteSize.Y / scale
				if w < 1 or hh < 1 then
					return
				end
				l.TextScaled = false
				l.TextSize = math.clamp(math.floor(math.min(hh * 0.95, w * 0.94 / math.max(widthPer, 0.01))), 6, 100)
			end
			l:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
			task.defer(fit)
			task.delay(0.6, fit)
			return l
		end
		if s.sub then
			text(s.label, 0, 0.56, Color3.new(1, 1, 1), 1.5)
			text(s.sub, 0.6, 0.36, Color3.fromRGB(255, 240, 200), 1)
		else
			text(s.label, 0.2, 0.56, Color3.new(1, 1, 1), 1.5)
		end
	end

	-- light bulbs around the rim
	for i = 1, n * 2 do
		local holder = Instance.new("Frame")
		holder.BackgroundTransparency = 1
		holder.AnchorPoint = Vector2.new(0.5, 0.5)
		holder.Position = UDim2.fromScale(0.5, 0.5)
		holder.Size = UDim2.fromScale(1, 1)
		holder.Rotation = (i - 1) * seg / 2
		holder.ZIndex = 5
		holder.Parent = wheel
		local bulb = Instance.new("Frame")
		bulb.Name = "Bulb"
		bulb.AnchorPoint = Vector2.new(0.5, 0.5)
		bulb.Position = UDim2.fromScale(0.5, 0.04)
		bulb.Size = UDim2.fromScale(0.035, 0.035)
		bulb.BackgroundColor3 = i % 2 == 0 and Color3.new(1, 1, 1) or Color3.fromRGB(255, 240, 160)
		bulb.BorderSizePixel = 0
		bulb.ZIndex = 5
		bulb.Parent = holder
		UI.Corner(bulb, 100)
	end

	-- centre cap
	local cap = Instance.new("Frame")
	cap.AnchorPoint = Vector2.new(0.5, 0.5)
	cap.Position = UDim2.fromScale(0.5, 0.5)
	cap.Size = UDim2.fromScale(0.2, 0.2)
	cap.BackgroundColor3 = Color3.new(1, 1, 1)
	cap.ZIndex = 6
	cap.Parent = wheel
	UI.Corner(cap, 1000)
	UI.Stroke(cap, Color3.fromRGB(150, 95, 10), 3)
	UI.Gradient(cap, Color3.fromRGB(255, 230, 120), Color3.fromRGB(220, 150, 20))

	apply(wheel, props)
	wheel.Parent = parent
	return wheel
end

-- Format 12345 -> "12,345"
function UI.Comma(n: number): string
	local s = tostring(math.floor(n))
	local formatted = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	if formatted:sub(1, 1) == "," then
		formatted = formatted:sub(2)
	end
	return formatted
end

return UI
