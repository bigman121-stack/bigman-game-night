-- Screens that guide a player from joining to their next match: first-visit
-- welcome, "how to play" cards, the results screen with Play Again / Next
-- Game, and the "not enough coins" helper.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Progression = require(Shared:WaitForChild("Progression"))
local UI = require(Shared:WaitForChild("UIKit"))
local C = UI.Colors
local LEFT = Enum.TextXAlignment.Left

local Flow = {}
local d -- request, openPanel, join, promptVIP
local menus = {} -- welcome / need-coins overlays, closed when a match starts

function Flow.Init(deps)
	d = deps
end

function Flow.CloseMenus()
	for _, gui in ipairs(menus) do
		gui:Destroy()
	end
	menus = {}
end

local function overlay(name: string, order: number, w: number, h: number, dimness: number?)
	local gui = UI.Screen(name, order)
	local dim = Instance.new("TextButton") -- a button so clicks don't fall through
	dim.Text = ""
	dim.AutoButtonColor = false
	dim.Modal = true -- frees the mouse in games that lock it
	dim.Size = UDim2.fromScale(1, 1)
	dim.BackgroundColor3 = Color3.new(0, 0, 0)
	dim.BackgroundTransparency = dimness or 0.45
	dim.BorderSizePixel = 0
	dim.Parent = gui
	local box = UI.Panel(dim, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(w, h),
	})
	UI.Pop(box, 0.7)
	return gui, box
end

-- ------------------------------------------------------- first-visit welcome
local STARTERS = { "trivia", "stackattack", "colorcrash" }
function Flow.Welcome()
	local gui, box = overlay("Welcome", 30, 800, 500)
	table.insert(menus, gui)
	UI.Label(box, "WELCOME TO GAME NIGHT! 🎲", 40, { Position = UDim2.fromOffset(0, 16), Size = UDim2.new(1, 0, 0, 50), TextColor3 = C.Gold })
	UI.Label(box, ("%d party games in one place. Bots fill empty seats, so you never wait."):format(#Config.Games), 19, { Position = UDim2.fromOffset(20, 68), Size = UDim2.new(1, -40, 0, 28), Font = UI.BodyFont, TextColor3 = C.Muted })
	UI.Label(box, ("Finish your first match and get +%d coins!"):format(Progression.FirstEverBonus), 24, { Position = UDim2.fromOffset(20, 98), Size = UDim2.new(1, -40, 0, 34), TextColor3 = C.Green })
	local holder = Instance.new("Frame")
	holder.BackgroundTransparency = 1
	holder.Position = UDim2.fromOffset(20, 144)
	holder.Size = UDim2.new(1, -40, 0, 270)
	holder.Parent = box
	UI.List(holder, 16, true)
	for i, id in ipairs(STARTERS) do
		local g = Config.GetGame(id)
		local card = UI.Panel(holder, { LayoutOrder = i, Size = UDim2.new(1 / 3, -12, 1, 0), BackgroundColor3 = g.color:Lerp(C.Panel, 0.5) })
		UI.Label(card, g.icon, 60, { Position = UDim2.fromOffset(0, 10), Size = UDim2.new(1, 0, 0, 70) })
		UI.Label(card, g.name, 24, { Position = UDim2.fromOffset(6, 82), Size = UDim2.new(1, -12, 0, 30) })
		UI.Label(card, g.tagline, 15, { Position = UDim2.fromOffset(10, 114), Size = UDim2.new(1, -20, 0, 48), Font = UI.BodyFont, TextColor3 = C.Text })
		UI.Label(card, Progression.LengthText(id), 15, { Position = UDim2.fromOffset(0, 168), Size = UDim2.new(1, 0, 0, 22), Font = UI.BodyFont, TextColor3 = C.Yellow })
		UI.Button(card, "PLAY", C.Green, function()
			gui:Destroy()
			d.join(id)
		end, { Position = UDim2.new(0, 14, 1, -64), Size = UDim2.new(1, -28, 0, 50), TextSize = 26 })
	end
	UI.Button(box, "See all games", C.Blue, function()
		gui:Destroy()
		d.openPanel("play")
	end, { Position = UDim2.new(0.5, -210, 1, -68), Size = UDim2.fromOffset(200, 48), TextSize = 19 })
	UI.Button(box, "Look around first", C.PanelLight, function()
		gui:Destroy()
		UI.Toast("Step on a glowing portal or press PLAY when you're ready", C.Green, 4)
	end, { Position = UDim2.new(0.5, 10, 1, -68), Size = UDim2.fromOffset(200, 48), TextSize = 19 })
	return gui
end

-- ------------------------------------------------------------- how to play
-- Used by the "?" in the play menu and before your first match of a game.
-- seconds + onDone are for the match version (it closes itself).
local rulesGui: ScreenGui? = nil
function Flow.CloseRules()
	if rulesGui then
		rulesGui:Destroy()
		rulesGui = nil
	end
end

function Flow.Rules(gameId: string, seconds: number?, onDone: (() -> ())?)
	Flow.CloseRules()
	local g = Config.GetGame(gameId)
	local how = Progression.HowTo[gameId]
	if not g or not how then
		if onDone then
			onDone()
		end
		return
	end
	local gui, box = overlay("Rules", 45, 640, 430)
	rulesGui = gui
	UI.Label(box, g.icon .. "  " .. g.name, 34, { Position = UDim2.fromOffset(0, 14), Size = UDim2.new(1, 0, 0, 44), TextColor3 = C.Gold })
	UI.Label(box, Progression.LengthText(gameId), 17, { Position = UDim2.fromOffset(0, 58), Size = UDim2.new(1, 0, 0, 24), Font = UI.BodyFont, TextColor3 = C.Muted })
	for i, step in ipairs(how.steps) do
		local y = 94 + (i - 1) * 66
		local badge = UI.Panel(box, { Position = UDim2.fromOffset(28, y), Size = UDim2.fromOffset(48, 48), BackgroundColor3 = g.color })
		UI.Label(badge, tostring(i), 28, { Size = UDim2.fromScale(1, 1) })
		UI.Label(box, step, 21, { Position = UDim2.fromOffset(94, y - 4), Size = UDim2.new(1, -120, 0, 56), TextXAlignment = LEFT, Font = UI.BodyFont })
	end
	UI.Label(box, "Controls:  " .. how.keys, 17, { Position = UDim2.fromOffset(20, 294), Size = UDim2.new(1, -40, 0, 44), Font = UI.BodyFont, TextColor3 = C.Yellow })

	local conn
	local finished = false
	local function done()
		if finished then
			return
		end
		finished = true
		if conn then
			conn:Disconnect()
		end
		if rulesGui == gui then
			rulesGui = nil
		end
		gui:Destroy()
		if onDone then
			onDone()
		end
	end
	local btn = UI.Button(box, "GOT IT!", C.Green, done, { Position = UDim2.new(0.5, -130, 1, -76), Size = UDim2.fromOffset(260, 58), TextSize = 26 })
	conn = UserInputService.InputBegan:Connect(function(input)
		if input.KeyCode == Enum.KeyCode.Return or input.KeyCode == Enum.KeyCode.ButtonA then
			done()
		end
	end)
	gui.Destroying:Connect(function()
		conn:Disconnect()
	end)
	if seconds then
		task.spawn(function()
			for left = seconds, 1, -1 do
				if finished or not gui.Parent then
					return
				end
				btn.Text = ("GOT IT!  (%d)"):format(left)
				task.wait(1)
			end
			done()
		end)
	end
end

-- ----------------------------------------------------------------- results
local resultsGui: ScreenGui? = nil
function Flow.CloseResults()
	if resultsGui then
		resultsGui:Destroy()
		resultsGui = nil
	end
end

function Flow.Results(r)
	Flow.CloseResults()
	local gui, box = overlay("Results", 40, 860, 500, 0.4)
	resultsGui = gui
	local placeText = r.place == 1 and "🏆 YOU WIN! 🏆" or r.place == 2 and "🥈 2ND PLACE" or r.place == 3 and "🥉 3RD PLACE" or ("#%d"):format(r.place)
	UI.Label(box, placeText, 44, { Position = UDim2.fromOffset(0, 12), Size = UDim2.new(1, 0, 0, 52), TextColor3 = r.place == 1 and C.Gold or C.Text })
	UI.Label(box, r.gameName, 20, { Position = UDim2.fromOffset(0, 62), Size = UDim2.new(1, 0, 0, 26), TextColor3 = C.Muted })

	-- left: standings
	local list = Instance.new("Frame")
	list.BackgroundTransparency = 1
	list.Position = UDim2.fromOffset(24, 100)
	list.Size = UDim2.new(0.5, -40, 0, 270)
	list.Parent = box
	UI.List(list, 8).VerticalAlignment = Enum.VerticalAlignment.Top
	for i, s in ipairs(r.standings) do
		local row = UI.Panel(list, { LayoutOrder = i, Size = UDim2.new(1, 0, 0, 36), BackgroundColor3 = s.color:Lerp(C.Panel, 0.5) })
		UI.Label(row, ("#%d  %s%s"):format(s.place, s.name, s.isBot and " 🤖" or ""), 19, { Size = UDim2.new(1, -12, 1, 0), Position = UDim2.fromOffset(12, 0), TextXAlignment = LEFT, TextWrapped = false, TextTruncate = Enum.TextTruncate.AtEnd })
	end

	-- right: what you earned
	local side = Instance.new("Frame")
	side.BackgroundTransparency = 1
	side.Position = UDim2.new(0.5, 8, 0, 100)
	side.Size = UDim2.new(0.5, -32, 0, 270)
	side.Parent = box
	UI.List(side, 6).VerticalAlignment = Enum.VerticalAlignment.Top
	local total = r.coins
	for _, b in ipairs(r.bonuses or {}) do
		total += b.coins
	end
	local _, coinsL = UI.CoinText(side, "+0", 38, { LayoutOrder = 1, Size = UDim2.new(1, 0, 0, 44) })
	coinsL.TextColor3 = C.Gold
	UI.Label(side, ("+%d XP%s"):format(r.xp, r.vip and "  •  VIP 2x coins" or ""), 22, { LayoutOrder = 2, Size = UDim2.new(1, 0, 0, 28), TextColor3 = C.Green })
	local order = 3
	for _, b in ipairs(r.bonuses or {}) do
		UI.Label(side, ("🎉 %s  +%d"):format(b.text, b.coins), 19, { LayoutOrder = order, Size = UDim2.new(1, 0, 0, 26), TextColor3 = C.Orange })
		order += 1
	end
	for i, q in ipairs(r.quests or {}) do
		if i <= 3 then
			local done = q.progress >= q.goal
			UI.Label(side, ("%s %s  %d/%d"):format(done and "✅" or "🎯", q.text, q.progress, q.goal), 17, {
				LayoutOrder = order, Size = UDim2.new(1, 0, 0, 24), Font = UI.BodyFont, TextColor3 = done and C.Green or C.Text,
			})
			order += 1
		end
	end
	if not r.vip then
		-- the exact extra coins VIP pays for this match (match coins only)
		UI.Button(side, ("👑 VIP would add +%d coins"):format(r.coins), C.Gold, d.promptVIP, { LayoutOrder = 50, Size = UDim2.fromOffset(300, 42), TextSize = 18 })
	end

	-- bottom: what next?
	local buttons = Instance.new("Frame")
	buttons.BackgroundTransparency = 1
	buttons.Position = UDim2.new(0, 20, 1, -112)
	buttons.Size = UDim2.new(1, -40, 0, 62)
	buttons.Parent = box
	UI.List(buttons, 14, true)
	local note = UI.Label(box, "", 16, { Position = UDim2.new(0, 0, 1, -42), Size = UDim2.new(1, 0, 0, 26), Font = UI.BodyFont, TextColor3 = C.Muted })
	local picked = false
	local function choice(text: string, color: Color3, pick: string, i: number, w: number)
		UI.Button(buttons, text, color, function()
			if picked then
				return
			end
			picked = true
			local res = d.request("AfterMatch", { next = pick })
			if res.ok and res.waiting and gui.Parent then
				buttons.Visible = false
				note.Text = "Waiting for the other players..."
			elseif not res.ok then
				picked = false
			end
		end, { LayoutOrder = i, Size = UDim2.fromOffset(w, 58), TextSize = 23 })
	end
	choice("🔁 PLAY AGAIN", C.Green, r.gameId, 1, 260)
	choice("🎲 NEW GAME", C.Blue, "quick", 2, 240)
	choice("🏠 LOBBY", C.PanelLight, "lobby", 3, 180)

	if r.place == 1 then
		UI.Confetti(140)
		UI.Sound("win")
	end
	task.spawn(function()
		for i = 1, 30 do
			coinsL.Text = ("+%s"):format(UI.Comma(math.floor(total * i / 30)))
			task.wait(0.03)
		end
		UI.Pop(coinsL, 1.3)
		if r.levelsGained and r.levelsGained > 0 then
			task.wait(0.6)
			UI.Banner("LEVEL UP!", C.Green, 2)
			UI.Sound("win")
		end
	end)
	task.spawn(function()
		for left = r.seconds or 14, 1, -1 do
			if not gui.Parent then
				return
			end
			if buttons.Visible then
				note.Text = ("Back to the lobby in %d"):format(left)
			end
			task.wait(1)
		end
	end)
end

-- -------------------------------------------------------- not enough coins
function Flow.NeedCoins(missing: number)
	local gui, box = overlay("NeedCoins", 35, 520, 330)
	table.insert(menus, gui)
	UI.Label(box, "Almost there!", 34, { Position = UDim2.fromOffset(0, 14), Size = UDim2.new(1, 0, 0, 44), TextColor3 = C.Gold })
	UI.CoinText(box, ("%s more needed"):format(UI.Comma(missing)), 26, { Position = UDim2.fromOffset(0, 62), Size = UDim2.new(1, 0, 0, 36) })
	local function option(text: string, color: Color3, y: number, panel: string)
		UI.Button(box, text, color, function()
			gui:Destroy()
			d.openPanel(panel)
		end, { Position = UDim2.new(0.5, -200, 0, y), Size = UDim2.fromOffset(400, 50), TextSize = 21 })
	end
	option("▶ Earn coins in a match", C.Green, 112, "play")
	option("🎁 Check quests and free gifts", C.Purple, 172, "daily")
	option("💎 Get a coin pack", C.Gold, 232, "robux")
	UI.Button(box, "X", C.Red, function()
		gui:Destroy()
	end, { Size = UDim2.fromOffset(44, 44), Position = UDim2.new(1, -54, 0, 10), TextSize = 24 })
end

return Flow
