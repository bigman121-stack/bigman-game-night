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

function UI.Screen(name: string, displayOrder: number?): ScreenGui
	local pg = playerGui()
	local old = pg:FindFirstChild(name)
	if old then
		old:Destroy()
	end
	local g = Instance.new("ScreenGui")
	g.Name = name
	g.ResetOnSpawn = false
	g.IgnoreGuiInset = true
	g.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	g.DisplayOrder = displayOrder or 5
	g.Parent = pg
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
	s.Thickness = 2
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
	local holder = (toastGui :: ScreenGui):FindFirstChild("Holder") :: Frame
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
