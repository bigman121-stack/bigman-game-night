-- Realty Rumble — client module: HUD, action buttons, property cards, card
-- flips, live auctions, trades and a camera that follows the active token.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local StarterGui = game:GetService("StarterGui")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Board = require(Shared:WaitForChild("Rules"):WaitForChild("RealtyBoard"))

local LocalPlayer = Players.LocalPlayer
local CAM_BIND = "RealtyRumbleCam"

local C = {}
local S = nil -- per-match state; nil when not running

-- helpers -----------------------------------------------------------------------

local function seatName(i: number?): string
	if not S or not i then
		return "?"
	end
	local s = S.ctx.seats[i]
	return s and s.name or ("Seat " .. tostring(i))
end

local function seatColor(i: number?): Color3
	if not S or not i then
		return Color3.new(1, 1, 1)
	end
	local s = S.ctx.seats[i]
	return (s and s.color) or Color3.new(1, 1, 1)
end

local function propNames(list: any): string
	if type(list) ~= "table" or #list == 0 then
		return ""
	end
	local names = {}
	for _, pos in ipairs(list) do
		local t = Board.Tiles[pos]
		if t then
			table.insert(names, t.name)
		end
	end
	return table.concat(names, ", ")
end

local function groupHasBuildings(group: number): boolean
	for _, q in ipairs(Board.GroupTiles[group]) do
		local pr = S.props[q]
		if pr and (pr.houses or 0) > 0 then
			return true
		end
	end
	return false
end

local function tradeable(pos: number): boolean
	local t = Board.Tiles[pos]
	if t.kind == "street" then
		return not groupHasBuildings(t.group)
	end
	return true
end

local function clearChildren(parent: Instance, className: string?)
	for _, ch in ipairs(parent:GetChildren()) do
		if not ch:IsA("UIGridStyleLayout") and not ch:IsA("UIPadding") and not ch:IsA("UIListLayout") and (not className or ch:IsA(className)) then
			ch:Destroy()
		end
	end
end

local function leftLabel(parent: Instance, text: string, size: number, props: { [string]: any }?)
	local l = S.UI.Label(parent, text, size, props)
	l.TextXAlignment = Enum.TextXAlignment.Left
	return l
end

local KIND_TEXT = {
	roll = "rolling the dice",
	buy = "deciding to buy",
	lockup = "stuck in the Lockup",
	post = "managing their empire",
	raise = "scrambling for cash",
}

-- forward declarations
local refreshButtons, refreshPlayers, refreshPropPanel, rebuildTrade

-- property card ---------------------------------------------------------------------

local function showPropCard(pos: number, sticky: boolean)
	local t = Board.Tiles[pos]
	if not t or not Board.Ownable[pos] then
		return
	end
	local card = S.card
	card.header.BackgroundColor3 = Board.TileColor(pos)
	card.title.Text = t.name
	local lines = {}
	if t.kind == "street" then
		local r = t.rent
		table.insert(lines, Board.Groups[t.group].name .. "  •  Price $" .. t.price)
		table.insert(lines, ("Rent $%d   (full set $%d)"):format(r[1], r[1] * 2))
		table.insert(lines, ("1 🏠 $%d     2 🏠 $%d"):format(r[2], r[3]))
		table.insert(lines, ("3 🏠 $%d     4 🏠 $%d"):format(r[4], r[5]))
		table.insert(lines, ("🏙️ Tower $%d"):format(r[6]))
		table.insert(lines, ("Build cost $%d each"):format(Board.HouseCost(pos)))
	elseif t.kind == "station" then
		table.insert(lines, "Transit  •  Price $" .. t.price)
		table.insert(lines, "Rent by stations owned:")
		table.insert(lines, "1: $25   2: $50")
		table.insert(lines, "3: $100   4: $200")
	else
		table.insert(lines, "Utility  •  Price $" .. t.price)
		table.insert(lines, "Rent: 4x the dice roll")
		table.insert(lines, "Own both: 10x the roll!")
	end
	table.insert(lines, "Mortgage value $" .. Board.MortgageValue(pos))
	local pr = S.props[pos]
	if pr and pr.owner and pr.owner > 0 then
		table.insert(lines, "Owner: " .. seatName(pr.owner) .. (pr.mortgaged and " (mortgaged)" or ""))
	else
		table.insert(lines, "FOR SALE!")
	end
	card.body.Text = table.concat(lines, "\n")
	card.frame.Visible = true
	S.UI.Pop(card.frame, 1.2)
	S.cardToken += 1
	local tok = S.cardToken
	if not sticky then
		task.delay(3.5, function()
			if S and S.cardToken == tok then
				S.card.frame.Visible = false
			end
		end)
	end
end

local function hidePropCard()
	S.cardToken += 1
	S.card.frame.Visible = false
end

-- card flip --------------------------------------------------------------------------

local FLIP_W, FLIP_H = 380, 220

local function showCardFlip(deck: string, text: string, seat: number)
	local f = S.flip
	local UI = S.UI
	local isLucky = deck == "lucky"
	f.frame.BackgroundColor3 = isLucky and Color3.fromRGB(249, 140, 30) or Color3.fromRGB(20, 170, 160)
	f.title.Text = isLucky and "🍀 LUCKY DRAW" or "🏛️ TOWN HALL"
	f.body.Text = "?"
	f.body.TextSize = 90
	f.frame.Size = UDim2.fromOffset(0, FLIP_H)
	f.frame.Visible = true
	TweenService:Create(f.frame, TweenInfo.new(0.3, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Size = UDim2.fromOffset(FLIP_W, FLIP_H) }):Play()
	UI.Sound("swoosh", 0.4)
	S.flipToken += 1
	local tok = S.flipToken
	task.delay(0.9, function()
		if not S or S.flipToken ~= tok then
			return
		end
		TweenService:Create(f.frame, TweenInfo.new(0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Size = UDim2.fromOffset(0, FLIP_H) }):Play()
		task.wait(0.16)
		if not S or S.flipToken ~= tok then
			return
		end
		f.frame.BackgroundColor3 = UI.Colors.PanelLight
		f.title.Text = seatName(seat) .. " drew " .. (isLucky and "Lucky Draw:" or "Town Hall:")
		f.body.Text = text
		f.body.TextSize = 24
		TweenService:Create(f.frame, TweenInfo.new(0.25, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Size = UDim2.fromOffset(FLIP_W, FLIP_H) }):Play()
		UI.Sound("pop", 0.5)
	end)
	task.delay(4.4, function()
		if S and S.flipToken == tok then
			S.flip.frame.Visible = false
		end
	end)
end

-- floating money --------------------------------------------------------------------

local function floatMoney(seat: number, delta: number)
	local row = S.rows[seat]
	if not row or delta == 0 then
		return
	end
	local UI = S.UI
	local l = UI.Label(row.frame, (delta > 0 and "+$" or "-$") .. UI.Comma(math.abs(delta)), 22, {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -6, 0, 16),
		Size = UDim2.fromOffset(110, 26),
		TextColor3 = delta > 0 and UI.Colors.Green or UI.Colors.Red,
		TextXAlignment = Enum.TextXAlignment.Right,
		ZIndex = 10,
	})
	TweenService:Create(l, TweenInfo.new(1.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Position = UDim2.new(1, -6, 0, -18),
		TextTransparency = 1,
	}):Play()
	local st = l:FindFirstChildOfClass("UIStroke")
	if st then
		TweenService:Create(st, TweenInfo.new(1.2), { Transparency = 1 }):Play()
	end
	task.delay(1.3, function()
		l:Destroy()
	end)
end

-- log ----------------------------------------------------------------------------------

local function addLog(text: string)
	if not S then
		return
	end
	S.logCount += 1
	local l = leftLabel(S.logFrame, text, 15, {
		Size = UDim2.new(1, 0, 0, 18),
		Font = S.UI.BodyFont,
		TextWrapped = false,
		TextTruncate = Enum.TextTruncate.AtEnd,
		LayoutOrder = S.logCount,
	})
	table.insert(S.logLines, l)
	while #S.logLines > 6 do
		local old = table.remove(S.logLines, 1)
		old:Destroy()
	end
end

-- players panel --------------------------------------------------------------------------

refreshPlayers = function()
	if not S then
		return
	end
	local UI = S.UI
	for i, row in pairs(S.rows) do
		local pl = S.players[i]
		local isCur = S.current == i and not pl.bankrupt
		local status = ""
		if pl.bankrupt then
			status = "💀"
		elseif pl.inLockup then
			status = "🔒"
		end
		if (pl.escape or 0) > 0 then
			status ..= "🎟️"
		end
		row.status.Text = status
		row.stroke.Color = isCur and UI.Colors.Gold or UI.Colors.Dark
		row.stroke.Thickness = isCur and 4 or 2
		row.frame.BackgroundTransparency = pl.bankrupt and 0.55 or 0
		row.arrow.Visible = isCur
		clearChildren(row.chips, "Frame")
		for _, pos in ipairs(Board.OwnableList) do
			local pr = S.props[pos]
			if pr and pr.owner == i then
				local f = Instance.new("Frame")
				f.BackgroundColor3 = Board.TileColor(pos)
				f.BorderSizePixel = 0
				f.BackgroundTransparency = pr.mortgaged and 0.65 or 0
				f.LayoutOrder = pos
				UI.Corner(f, 3)
				f.Parent = row.chips
			end
		end
	end
end

-- action buttons --------------------------------------------------------------------------

refreshButtons = function()
	if not S then
		return
	end
	local b = S.buttons
	for _, btn in pairs(b) do
		btn.Visible = false
	end
	if S.over then
		return
	end
	local me = S.me
	local mp = S.players[me]
	if not mp or mp.bankrupt then
		return
	end
	local pr = S.prompt
	local myPrompt = pr ~= nil and pr.seat == me
	if myPrompt then
		if pr.kind == "roll" then
			b.roll.Visible = true
		elseif pr.kind == "buy" then
			b.buy.Text = "BUY $" .. tostring(pr.price or "?")
			b.buy.Visible = true
			b.auction.Visible = true
		elseif pr.kind == "lockup" then
			b.pay50.Text = "PAY $" .. tostring(pr.fee or 50)
			b.pay50.Visible = true
			b.pass.Visible = pr.canPass == true
			b.rollDbl.Visible = true
		elseif pr.kind == "post" then
			b.endTurn.Visible = true
		elseif pr.kind == "raise" then
			b.payDebt.Text = "PAY $" .. tostring(pr.amount or "?")
			b.payDebt.Visible = true
			b.giveUp.Visible = true
		end
	end
	local raising = myPrompt and pr.kind == "raise"
	if S.current == me or raising then
		b.build.Visible = true
		b.mortgage.Visible = true
	end
	if S.current == me and not raising then
		b.trade.Visible = true
	end
end

-- my properties panel -------------------------------------------------------------------------

local function openPropPanel(mode: string)
	S.propMode = mode
	S.propPanel.Visible = true
	S.UI.Pop(S.propPanel, 1.08)
	refreshPropPanel()
end

refreshPropPanel = function()
	if not S or not S.propPanel.Visible then
		return
	end
	local UI = S.UI
	local list = S.propList
	clearChildren(list)
	S.propTitle.Text = (S.propMode == "build") and "🏠 BUILD / SELL" or "🏦 MORTGAGE"
	local me = S.me
	local count = 0
	for _, pos in ipairs(Board.OwnableList) do
		local pr = S.props[pos]
		if pr and pr.owner == me then
			count += 1
			local t = Board.Tiles[pos]
			local row = Instance.new("Frame")
			row.Size = UDim2.new(1, -8, 0, 44)
			row.BackgroundColor3 = UI.Colors.PanelLight
			row.BorderSizePixel = 0
			row.LayoutOrder = pos
			UI.Corner(row, 8)
			row.Parent = list
			local chip = Instance.new("Frame")
			chip.Size = UDim2.fromOffset(10, 32)
			chip.Position = UDim2.fromOffset(6, 6)
			chip.BackgroundColor3 = Board.TileColor(pos)
			chip.BorderSizePixel = 0
			UI.Corner(chip, 3)
			chip.Parent = row
			local info = ""
			local h = pr.houses or 0
			if h >= 5 then
				info = "  🏙️"
			elseif h > 0 then
				info = "  " .. string.rep("🏠", h)
			end
			if pr.mortgaged then
				info ..= "  (M)"
			end
			leftLabel(row, t.name .. info, 16, {
				Position = UDim2.fromOffset(22, 0),
				Size = UDim2.new(1, -150, 1, 0),
				Font = UI.BodyFont,
			})
			if S.propMode == "build" then
				if t.kind == "street" then
					UI.Button(row, "+🏠", UI.Colors.Green, function()
						if S then
							S.ctx.send("build", { pos = pos })
						end
					end, { Size = UDim2.fromOffset(56, 34), Position = UDim2.new(1, -122, 0, 5), TextSize = 18 })
					UI.Button(row, "SELL", UI.Colors.Red, function()
						if S then
							S.ctx.send("sell", { pos = pos })
						end
					end, { Size = UDim2.fromOffset(56, 34), Position = UDim2.new(1, -62, 0, 5), TextSize = 16 })
				end
			else
				if pr.mortgaged then
					UI.Button(row, "UNDO $" .. Board.UnmortgageCost(pos), UI.Colors.Blue, function()
						if S then
							S.ctx.send("unmortgage", { pos = pos })
						end
					end, { Size = UDim2.fromOffset(118, 34), Position = UDim2.new(1, -122, 0, 5), TextSize = 16 })
				else
					UI.Button(row, "+$" .. Board.MortgageValue(pos), UI.Colors.Purple, function()
						if S then
							S.ctx.send("mortgage", { pos = pos })
						end
					end, { Size = UDim2.fromOffset(118, 34), Position = UDim2.new(1, -122, 0, 5), TextSize = 16 })
				end
			end
		end
	end
	if count == 0 then
		UI.Label(list, "You don't own anything yet!", 18, { Size = UDim2.new(1, -8, 0, 40), Font = UI.BodyFont })
	end
	list.CanvasSize = UDim2.fromOffset(0, count * 48 + 10)
end

-- trade composer ------------------------------------------------------------------------------

local function propChip(parent: Instance, pos: number, selected: boolean, enabled: boolean, onClick: () -> ())
	local UI = S.UI
	local t = Board.Tiles[pos]
	local btn = Instance.new("TextButton")
	btn.Size = UDim2.new(1, -8, 0, 30)
	btn.BackgroundColor3 = selected and UI.Colors.Gold or UI.Colors.PanelLight
	btn.BackgroundTransparency = enabled and 0 or 0.6
	btn.AutoButtonColor = enabled
	btn.Font = UI.BodyFont
	btn.TextSize = 15
	btn.TextColor3 = selected and UI.Colors.Dark or UI.Colors.Text
	btn.Text = "   " .. (selected and "✔ " or "") .. t.name
	btn.TextXAlignment = Enum.TextXAlignment.Left
	btn.LayoutOrder = pos
	UI.Corner(btn, 6)
	local chip = Instance.new("Frame")
	chip.Size = UDim2.fromOffset(8, 22)
	chip.Position = UDim2.fromOffset(4, 4)
	chip.BackgroundColor3 = Board.TileColor(pos)
	chip.BorderSizePixel = 0
	chip.Parent = btn
	btn.Parent = parent
	if enabled then
		btn.Activated:Connect(function()
			UI.Sound("click", 0.3)
			onClick()
		end)
	end
	return btn
end

rebuildTrade = function()
	if not S or not S.trade.frame.Visible then
		return
	end
	local UI = S.UI
	local tr = S.trade
	local sel = S.tradeSel
	-- partners
	clearChildren(tr.partners, "GuiObject")
	for i, pl in pairs(S.players) do
		if i ~= S.me and not pl.bankrupt then
			local isSel = sel.to == i
			UI.Button(tr.partners, (isSel and "▶ " or "") .. seatName(i), isSel and seatColor(i) or UI.Colors.PanelLight, function()
				if not S then
					return
				end
				S.tradeSel = { to = i, give = {}, get = {}, giveCash = 0, getCash = 0 }
				rebuildTrade()
			end, { Size = UDim2.fromOffset(150, 40), TextSize = 18, LayoutOrder = i })
		end
	end
	-- property lists
	clearChildren(tr.giveList, "GuiObject")
	clearChildren(tr.getList, "GuiObject")
	local nGive, nGet = 0, 0
	for _, pos in ipairs(Board.OwnableList) do
		local pr = S.props[pos]
		if pr and pr.owner == S.me then
			nGive += 1
			propChip(tr.giveList, pos, sel.give[pos] == true, tradeable(pos), function()
				sel.give[pos] = not sel.give[pos] or nil
				rebuildTrade()
			end)
		elseif pr and sel.to and pr.owner == sel.to then
			nGet += 1
			propChip(tr.getList, pos, sel.get[pos] == true, tradeable(pos), function()
				sel.get[pos] = not sel.get[pos] or nil
				rebuildTrade()
			end)
		end
	end
	tr.giveList.CanvasSize = UDim2.fromOffset(0, nGive * 34 + 6)
	tr.getList.CanvasSize = UDim2.fromOffset(0, nGet * 34 + 6)
	tr.giveCash.Text = "+ $" .. UI.Comma(sel.giveCash)
	tr.getCash.Text = "+ $" .. UI.Comma(sel.getCash)
	tr.getHeader.Text = sel.to and ("YOU GET from " .. seatName(sel.to)) or "Pick a player"
end

local function openTrade()
	if not S then
		return
	end
	if S.current ~= S.me then
		S.UI.Toast("You can only trade on your turn!", S.UI.Colors.Red)
		return
	end
	local first = nil
	for i, pl in pairs(S.players) do
		if i ~= S.me and not pl.bankrupt and (first == nil or i < first) then
			first = i
		end
	end
	S.tradeSel = { to = first, give = {}, get = {}, giveCash = 0, getCash = 0 }
	S.trade.frame.Visible = true
	S.UI.Pop(S.trade.frame, 1.08)
	rebuildTrade()
end

local function sendTrade()
	if not S then
		return
	end
	local sel = S.tradeSel
	if not sel.to then
		return
	end
	local give, get = {}, {}
	for _, pos in ipairs(Board.OwnableList) do
		if sel.give[pos] then
			table.insert(give, pos)
		end
		if sel.get[pos] then
			table.insert(get, pos)
		end
	end
	if #give == 0 and #get == 0 and sel.giveCash == 0 and sel.getCash == 0 then
		S.UI.Toast("Add something to the deal first!", S.UI.Colors.Red)
		return
	end
	S.ctx.send("trade", { to = sel.to, giveCash = sel.giveCash, getCash = sel.getCash, give = give, get = get })
	S.trade.frame.Visible = false
end

-- UI construction ------------------------------------------------------------------------------

local function buildUI()
	local UI = S.UI
	local gui = UI.Screen("RealtyUI", 10)
	S.gui = gui

	-- players panel
	local n = #S.ctx.seats
	local pp = UI.Panel(gui, {
		Name = "Players",
		Position = UDim2.fromOffset(12, 70),
		Size = UDim2.fromOffset(280, 12 + n * 72),
	})
	for i = 1, n do
		local row = Instance.new("Frame")
		row.Size = UDim2.new(1, -16, 0, 64)
		row.Position = UDim2.fromOffset(8, 8 + (i - 1) * 72)
		row.BackgroundColor3 = UI.Colors.PanelLight
		row.BorderSizePixel = 0
		UI.Corner(row, 10)
		local stroke = UI.Stroke(row, UI.Colors.Dark, 2)
		row.Parent = pp
		local chip = Instance.new("Frame")
		chip.Size = UDim2.fromOffset(12, 50)
		chip.Position = UDim2.fromOffset(6, 7)
		chip.BackgroundColor3 = seatColor(i)
		chip.BorderSizePixel = 0
		UI.Corner(chip, 4)
		chip.Parent = row
		local nameText = seatName(i) .. ((i == S.me) and " (you)" or "")
		leftLabel(row, nameText, 18, { Position = UDim2.fromOffset(24, 3), Size = UDim2.new(1, -130, 0, 24), TextWrapped = false, TextTruncate = Enum.TextTruncate.AtEnd })
		local cash = UI.Label(row, "$" .. UI.Comma(Board.StartCash), 20, {
			Position = UDim2.new(1, -106, 0, 3),
			Size = UDim2.fromOffset(100, 24),
			TextColor3 = Color3.fromRGB(140, 255, 160),
			TextXAlignment = Enum.TextXAlignment.Right,
		})
		local status = UI.Label(row, "", 18, {
			Position = UDim2.new(1, -60, 0, 32),
			Size = UDim2.fromOffset(54, 26),
			TextXAlignment = Enum.TextXAlignment.Right,
		})
		local arrow = UI.Label(row, "◀", 22, {
			Position = UDim2.new(1, 2, 0, 18),
			Size = UDim2.fromOffset(22, 28),
			TextColor3 = UI.Colors.Gold,
			Visible = false,
		})
		local chips = Instance.new("Frame")
		chips.BackgroundTransparency = 1
		chips.Position = UDim2.fromOffset(24, 32)
		chips.Size = UDim2.new(1, -90, 0, 26)
		chips.Parent = row
		local grid = Instance.new("UIGridLayout")
		grid.CellSize = UDim2.fromOffset(10, 11)
		grid.CellPadding = UDim2.fromOffset(2, 2)
		grid.SortOrder = Enum.SortOrder.LayoutOrder
		grid.Parent = chips
		S.rows[i] = { frame = row, stroke = stroke, cash = cash, status = status, arrow = arrow, chips = chips }
	end

	-- turn timer (top centre)
	local tp = UI.Panel(gui, {
		Name = "Timer",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 8),
		Size = UDim2.fromOffset(460, 58),
	})
	S.timerLabel = UI.Label(tp, "Welcome to Bigman Bay!", 20, { Position = UDim2.fromOffset(10, 4), Size = UDim2.new(1, -20, 0, 30) })
	local barBg = Instance.new("Frame")
	barBg.BackgroundColor3 = UI.Colors.Dark
	barBg.BorderSizePixel = 0
	barBg.Position = UDim2.new(0, 14, 1, -18)
	barBg.Size = UDim2.new(1, -28, 0, 8)
	UI.Corner(barBg, 4)
	barBg.Parent = tp
	local fill = Instance.new("Frame")
	fill.BackgroundColor3 = UI.Colors.Gold
	fill.BorderSizePixel = 0
	fill.Size = UDim2.fromScale(0, 1)
	UI.Corner(fill, 4)
	fill.Parent = barBg
	S.timerFill = fill

	-- clock + view toggle (top right)
	local cp = UI.Panel(gui, {
		Name = "Clock",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -12, 0, 8),
		Size = UDim2.fromOffset(150, 44),
	})
	S.clockLabel = UI.Label(cp, "⏱ 20:00", 22, { Size = UDim2.fromScale(1, 1) })
	S.viewBtn = UI.Button(gui, "🎥 BOARD VIEW", UI.Colors.Blue, function()
		if not S then
			return
		end
		S.overview = not S.overview
		S.viewBtn.Text = S.overview and "🎥 FOLLOW" or "🎥 BOARD VIEW"
	end, {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -12, 0, 58),
		Size = UDim2.fromOffset(150, 42),
		TextSize = 18,
	})

	-- action bar
	local bar = Instance.new("Frame")
	bar.Name = "Actions"
	bar.BackgroundTransparency = 1
	bar.AnchorPoint = Vector2.new(0.5, 1)
	bar.Position = UDim2.new(0.5, 0, 1, -14)
	bar.Size = UDim2.new(1, -40, 0, 62)
	bar.Parent = gui
	UI.List(bar, 10, true)
	local function act(key: string, text: string, color: Color3, order: number, fn: () -> ())
		S.buttons[key] = UI.Button(bar, text, color, function()
			if not S then
				return
			end
			fn()
		end, { Size = UDim2.fromOffset(150, 56), LayoutOrder = order, Visible = false, TextSize = 22 })
	end
	local function hideSelf(key: string)
		if S and S.buttons[key] then
			S.buttons[key].Visible = false
		end
	end
	act("roll", "🎲 ROLL", UI.Colors.Green, 1, function()
		S.ctx.send("roll", {})
		hideSelf("roll")
		UI.Sound("dice", 0.6)
	end)
	act("buy", "BUY", UI.Colors.Green, 2, function()
		S.ctx.send("buy", { buy = true })
		hideSelf("buy")
		hideSelf("auction")
	end)
	act("auction", "🔨 AUCTION", UI.Colors.Orange, 3, function()
		S.ctx.send("buy", { buy = false })
		hideSelf("buy")
		hideSelf("auction")
	end)
	act("pay50", "PAY $50", UI.Colors.Yellow, 4, function()
		S.ctx.send("lockup", { choice = "pay" })
	end)
	act("pass", "🎟️ USE PASS", UI.Colors.Purple, 5, function()
		S.ctx.send("lockup", { choice = "pass" })
	end)
	act("rollDbl", "🎲 TRY DOUBLES", UI.Colors.Green, 6, function()
		S.ctx.send("lockup", { choice = "roll" })
	end)
	act("payDebt", "PAY", UI.Colors.Green, 7, function()
		S.ctx.send("pay", {})
	end)
	act("giveUp", "💀 GIVE UP", UI.Colors.Red, 8, function()
		S.ctx.send("bankrupt", {})
	end)
	act("build", "🏠 BUILD", UI.Colors.Blue, 10, function()
		if S.propPanel.Visible and S.propMode == "build" then
			S.propPanel.Visible = false
		else
			openPropPanel("build")
		end
	end)
	act("mortgage", "🏦 MORTGAGE", UI.Colors.Purple, 11, function()
		if S.propPanel.Visible and S.propMode == "mortgage" then
			S.propPanel.Visible = false
		else
			openPropPanel("mortgage")
		end
	end)
	act("trade", "🤝 TRADE", UI.Colors.Orange, 12, function()
		openTrade()
	end)
	act("endTurn", "END TURN ➡", UI.Colors.Red, 20, function()
		S.ctx.send("endTurn", {})
		hideSelf("endTurn")
		S.propPanel.Visible = false
	end)

	-- property card (left-centre)
	do
		local f = UI.Panel(gui, {
			Name = "PropCard",
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.new(0, 300, 0.5, 0),
			Size = UDim2.fromOffset(270, 330),
			BackgroundColor3 = Color3.fromRGB(250, 246, 235),
			Visible = false,
		})
		local header = Instance.new("Frame")
		header.Size = UDim2.new(1, -16, 0, 64)
		header.Position = UDim2.fromOffset(8, 8)
		header.BorderSizePixel = 0
		UI.Corner(header, 10)
		header.Parent = f
		local title = UI.Label(header, "", 24, { Size = UDim2.fromScale(1, 1), TextScaled = true })
		local body = UI.Label(f, "", 17, {
			Position = UDim2.fromOffset(14, 80),
			Size = UDim2.new(1, -28, 1, -90),
			Font = UI.BodyFont,
			TextColor3 = UI.Colors.Dark,
			TextYAlignment = Enum.TextYAlignment.Top,
			TextXAlignment = Enum.TextXAlignment.Left,
			LineHeight = 1.15,
		})
		local st = body:FindFirstChildOfClass("UIStroke")
		if st then
			st.Enabled = false
		end
		S.card = { frame = f, header = header, title = title, body = body }
	end

	-- card flip (centre)
	do
		local f = UI.Panel(gui, {
			Name = "CardFlip",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.42),
			Size = UDim2.fromOffset(FLIP_W, FLIP_H),
			Visible = false,
			ClipsDescendants = true,
		})
		local title = UI.Label(f, "", 22, { Position = UDim2.fromOffset(10, 8), Size = UDim2.new(1, -20, 0, 30) })
		local body = UI.Label(f, "?", 24, { Position = UDim2.fromOffset(16, 44), Size = UDim2.new(1, -32, 1, -56) })
		S.flip = { frame = f, title = title, body = body }
	end

	-- auction panel (above the action bar)
	do
		local f = UI.Panel(gui, {
			Name = "Auction",
			AnchorPoint = Vector2.new(0.5, 1),
			Position = UDim2.new(0.5, 0, 1, -90),
			Size = UDim2.fromOffset(470, 170),
			BackgroundColor3 = Color3.fromRGB(70, 40, 20),
			Visible = false,
		})
		local title = UI.Label(f, "🔨 AUCTION", 24, { Position = UDim2.fromOffset(10, 6), Size = UDim2.new(1, -90, 0, 30) })
		local timer = UI.Label(f, "10", 30, { Position = UDim2.new(1, -80, 0, 4), Size = UDim2.fromOffset(70, 36), TextColor3 = UI.Colors.Gold })
		local info = UI.Label(f, "", 20, { Position = UDim2.fromOffset(10, 42), Size = UDim2.new(1, -20, 0, 28), Font = UI.BodyFont })
		local row = Instance.new("Frame")
		row.BackgroundTransparency = 1
		row.Position = UDim2.fromOffset(10, 86)
		row.Size = UDim2.new(1, -20, 0, 64)
		row.Parent = f
		UI.List(row, 12, true)
		local bids = {}
		for k, inc in ipairs({ 10, 50, 100 }) do
			bids[k] = UI.Button(row, "+$" .. inc, UI.Colors.Green, function()
				if not S or not S.auction then
					return
				end
				local mp = S.players[S.me]
				if not mp or mp.bankrupt or S.auction.highSeat == S.me or mp.cash < S.auction.high + inc then
					UI.Sound("bad", 0.3)
					return
				end
				S.ctx.send("bid", { inc = inc })
			end, { Size = UDim2.fromOffset(130, 56), LayoutOrder = k })
			bids[k]:SetAttribute("Inc", inc)
		end
		S.auctionUI = { frame = f, title = title, timer = timer, info = info, bids = bids }
	end

	-- my properties panel (right)
	do
		local f = UI.Panel(gui, {
			Name = "MyProps",
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.new(1, -12, 0, 110),
			Size = UDim2.fromOffset(360, 420),
			Visible = false,
		})
		S.propTitle = UI.Label(f, "MY PROPERTIES", 22, { Position = UDim2.fromOffset(10, 6), Size = UDim2.new(1, -60, 0, 30) })
		UI.Button(f, "X", UI.Colors.Red, function()
			if S then
				S.propPanel.Visible = false
			end
		end, { Size = UDim2.fromOffset(36, 32), Position = UDim2.new(1, -44, 0, 6), TextSize = 18 })
		local list = Instance.new("ScrollingFrame")
		list.BackgroundTransparency = 1
		list.BorderSizePixel = 0
		list.Position = UDim2.fromOffset(8, 44)
		list.Size = UDim2.new(1, -16, 1, -52)
		list.ScrollBarThickness = 6
		list.CanvasSize = UDim2.new()
		list.Parent = f
		local l = UI.List(list, 4)
		l.VerticalAlignment = Enum.VerticalAlignment.Top
		S.propPanel = f
		S.propList = list
	end

	-- trade composer (centre)
	do
		local f = UI.Panel(gui, {
			Name = "Trade",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromOffset(640, 470),
			Visible = false,
			ZIndex = 5,
		})
		UI.Label(f, "🤝 MAKE A DEAL", 26, { Position = UDim2.fromOffset(10, 6), Size = UDim2.new(1, -20, 0, 32) })
		local partners = Instance.new("Frame")
		partners.BackgroundTransparency = 1
		partners.Position = UDim2.fromOffset(10, 42)
		partners.Size = UDim2.new(1, -20, 0, 46)
		partners.Parent = f
		UI.List(partners, 8, true)

		local function column(x: number, header: string)
			local h = UI.Label(f, header, 18, { Position = UDim2.fromOffset(x, 94), Size = UDim2.fromOffset(300, 24) })
			local list = Instance.new("ScrollingFrame")
			list.BackgroundColor3 = UI.Colors.Bg
			list.BorderSizePixel = 0
			list.Position = UDim2.fromOffset(x, 120)
			list.Size = UDim2.fromOffset(300, 220)
			list.ScrollBarThickness = 6
			list.CanvasSize = UDim2.new()
			UI.Corner(list, 8)
			list.Parent = f
			local l = UI.List(list, 4)
			l.VerticalAlignment = Enum.VerticalAlignment.Top
			return h, list
		end
		local _, giveList = column(12, "YOU GIVE")
		local getHeader, getList = column(328, "YOU GET")

		local function cashRow(x: number, field: string)
			local lbl = UI.Label(f, "+ $0", 20, { Position = UDim2.fromOffset(x + 70, 346), Size = UDim2.fromOffset(160, 36) })
			local function bump(delta: number)
				if not S then
					return
				end
				local sel = S.tradeSel
				local limit
				if field == "giveCash" then
					limit = (S.players[S.me] and S.players[S.me].cash) or 0
				else
					limit = (sel.to and S.players[sel.to] and S.players[sel.to].cash) or 0
				end
				sel[field] = math.clamp(sel[field] + delta, 0, math.max(0, limit))
				rebuildTrade()
			end
			UI.Button(f, "-50", UI.Colors.Red, function()
				bump(-50)
			end, { Position = UDim2.fromOffset(x, 346), Size = UDim2.fromOffset(64, 36), TextSize = 18 })
			UI.Button(f, "+50", UI.Colors.Green, function()
				bump(50)
			end, { Position = UDim2.fromOffset(x + 236, 346), Size = UDim2.fromOffset(64, 36), TextSize = 18 })
			return lbl
		end
		local giveCash = cashRow(12, "giveCash")
		local getCash = cashRow(328, "getCash")

		UI.Button(f, "SEND OFFER", UI.Colors.Green, function()
			sendTrade()
		end, { Position = UDim2.new(0.5, -190, 1, -66), Size = UDim2.fromOffset(180, 54) })
		UI.Button(f, "CANCEL", UI.Colors.Red, function()
			if S then
				S.trade.frame.Visible = false
			end
		end, { Position = UDim2.new(0.5, 10, 1, -66), Size = UDim2.fromOffset(180, 54) })

		S.trade = {
			frame = f,
			partners = partners,
			giveList = giveList,
			getList = getList,
			getHeader = getHeader,
			giveCash = giveCash,
			getCash = getCash,
		}
	end

	-- incoming offer (centre)
	do
		local f = UI.Panel(gui, {
			Name = "Offer",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.45),
			Size = UDim2.fromOffset(460, 300),
			BackgroundColor3 = Color3.fromRGB(30, 60, 50),
			Visible = false,
		})
		local title = UI.Label(f, "🤝 TRADE OFFER", 24, { Position = UDim2.fromOffset(10, 6), Size = UDim2.new(1, -90, 0, 32) })
		local timer = UI.Label(f, "15", 26, { Position = UDim2.new(1, -76, 0, 6), Size = UDim2.fromOffset(66, 32), TextColor3 = UI.Colors.Gold })
		local body = UI.Label(f, "", 18, {
			Position = UDim2.fromOffset(16, 44),
			Size = UDim2.new(1, -32, 1, -120),
			Font = UI.BodyFont,
			TextYAlignment = Enum.TextYAlignment.Top,
			TextXAlignment = Enum.TextXAlignment.Left,
		})
		UI.Button(f, "✔ ACCEPT", UI.Colors.Green, function()
			if S and S.offer then
				S.ctx.send("tradeReply", { id = S.offer.id, accept = true })
				S.offerUI.frame.Visible = false
				S.offer = nil
			end
		end, { Position = UDim2.new(0.5, -190, 1, -66), Size = UDim2.fromOffset(180, 54) })
		UI.Button(f, "✖ DECLINE", UI.Colors.Red, function()
			if S and S.offer then
				S.ctx.send("tradeReply", { id = S.offer.id, accept = false })
				S.offerUI.frame.Visible = false
				S.offer = nil
			end
		end, { Position = UDim2.new(0.5, 10, 1, -66), Size = UDim2.fromOffset(180, 54) })
		S.offerUI = { frame = f, title = title, timer = timer, body = body }
	end

	-- log feed (bottom left)
	do
		local f = Instance.new("Frame")
		f.Name = "Log"
		f.BackgroundColor3 = UI.Colors.Dark
		f.BackgroundTransparency = 0.45
		f.BorderSizePixel = 0
		f.AnchorPoint = Vector2.new(0, 1)
		f.Position = UDim2.new(0, 12, 1, -86)
		f.Size = UDim2.fromOffset(360, 124)
		UI.Corner(f, 10)
		UI.Padding(f, 6)
		f.Parent = gui
		local l = UI.List(f, 2)
		l.VerticalAlignment = Enum.VerticalAlignment.Bottom
		l.HorizontalAlignment = Enum.HorizontalAlignment.Left
		S.logFrame = f
	end
end

-- camera ----------------------------------------------------------------------------------------

local function startCamera()
	local cam = workspace.CurrentCamera
	cam.CameraType = Enum.CameraType.Scriptable
	S.camCF = cam.CFrame
	RunService:BindToRenderStep(CAM_BIND, Enum.RenderPriority.Camera.Value + 1, function(dt)
		if not S then
			return
		end
		local camera = workspace.CurrentCamera
		if camera.CameraType ~= Enum.CameraType.Scriptable then
			camera.CameraType = Enum.CameraType.Scriptable
		end
		local O = S.ctx.origin
		local desired
		if S.overview then
			desired = CFrame.lookAt(O:PointToWorldSpace(Vector3.new(0, 235, 165)), O:PointToWorldSpace(Vector3.new(0, 0, 12)))
		else
			local pl = S.players[S.current]
			local pos = (pl and pl.pos) or 1
			if pl and pl.bankrupt then
				pos = 1
			end
			local c = Board.TileLocal(pos)
			local flat = Vector3.new(c.X, 0, c.Z)
			local out = flat.Magnitude > 1 and flat.Unit or Vector3.new(0, 0, 1)
			local eye = flat + out * 70 + Vector3.new(0, 82, 0)
			local look = flat * 0.7
			desired = CFrame.lookAt(O:PointToWorldSpace(eye), O:PointToWorldSpace(look))
		end
		S.camCF = S.camCF:Lerp(desired, math.min(1, dt * 3))
		camera.CFrame = S.camCF
	end)
end

-- per-frame HUD updates ---------------------------------------------------------------------------

local function onHeartbeat(dt: number)
	if not S then
		return
	end
	local UI = S.UI
	local now = os.clock()
	-- animated cash count
	for i, row in pairs(S.rows) do
		local pl = S.players[i]
		local target = pl and pl.cash or 0
		local d = S.displayCash[i] or target
		if d ~= target then
			d += (target - d) * math.min(1, dt * 6)
			if math.abs(target - d) < 1 then
				d = target
			end
			S.displayCash[i] = d
			row.cash.Text = "$" .. UI.Comma(d)
		end
	end
	-- turn timer
	local pr = S.prompt
	if S.over then
		S.timerLabel.Text = "GAME OVER"
		S.timerFill.Size = UDim2.fromScale(0, 1)
	elseif pr then
		local who = (pr.seat == S.me) and "YOUR TURN" or seatName(pr.seat)
		local what = KIND_TEXT[pr.kind] or "thinking"
		if (pr.time or 0) > 0 then
			local remaining = math.max(0, S.promptDeadline - now)
			S.timerLabel.Text = ("%s — %s (%ds)"):format(who, what, math.ceil(remaining))
			S.timerFill.Size = UDim2.fromScale(math.clamp(remaining / pr.time, 0, 1), 1)
			S.timerFill.BackgroundColor3 = remaining < 5 and UI.Colors.Red or UI.Colors.Gold
		else
			S.timerLabel.Text = ("%s is %s..."):format(who, what)
			S.timerFill.Size = UDim2.fromScale(1, 1)
			S.timerFill.BackgroundColor3 = seatColor(pr.seat)
		end
	else
		-- between prompts (dice rolling, hopping, auctions): clear the stale
		-- prompt text so it doesn't linger over the animation
		local cur = S.players[S.current]
		if cur and not cur.bankrupt then
			S.timerLabel.Text = (S.current == S.me and "YOUR TURN" or seatName(S.current)) .. " — moving…"
		else
			S.timerLabel.Text = "…"
		end
		S.timerFill.Size = UDim2.fromScale(0, 1)
	end
	-- match clock
	local left = math.max(0, S.clockEnd - now)
	S.clockLabel.Text = ("⏱ %d:%02d"):format(math.floor(left / 60), math.floor(left % 60))
	-- auction countdown
	if S.auction then
		S.auctionUI.timer.Text = tostring(math.ceil(math.max(0, S.auctionDeadline - now)))
	end
	-- offer countdown
	if S.offer then
		local r = math.max(0, S.offerDeadline - now)
		S.offerUI.timer.Text = tostring(math.ceil(r))
		if r <= 0 then
			S.offerUI.frame.Visible = false
			S.offer = nil
		end
	end
end

-- events --------------------------------------------------------------------------------------------

local function updateAuctionUI()
	local a = S.auction
	if not a then
		return
	end
	local UI = S.UI
	local au = S.auctionUI
	local t = Board.Tiles[a.pos]
	au.title.Text = "🔨 AUCTION: " .. (t and t.name or "?")
	if (a.highSeat or 0) > 0 then
		au.info.Text = ("High bid $%d — %s"):format(a.high, seatName(a.highSeat))
		au.info.TextColor3 = seatColor(a.highSeat)
	else
		au.info.Text = "No bids yet — start at $10!"
		au.info.TextColor3 = UI.Colors.Text
	end
	local mp = S.players[S.me]
	for _, b in ipairs(au.bids) do
		local inc = b:GetAttribute("Inc") or 10
		local ok = mp ~= nil and not mp.bankrupt and a.highSeat ~= S.me and mp.cash >= a.high + inc
		b.BackgroundTransparency = ok and 0 or 0.6
	end
end

local handlers = {}

function handlers.State(p)
	if type(p.players) == "table" then
		for _, pl in ipairs(p.players) do
			if type(pl) == "table" and type(pl.seat) == "number" then
				S.players[pl.seat] = pl
			end
		end
	end
	if type(p.props) == "table" then
		local props = {}
		for _, pr in ipairs(p.props) do
			if type(pr) == "table" and type(pr.pos) == "number" then
				props[pr.pos] = pr
			end
		end
		S.props = props
	end
	if type(p.current) == "number" then
		S.current = p.current
	end
	if type(p.timeLeft) == "number" then
		S.clockEnd = os.clock() + p.timeLeft
	end
	refreshPlayers()
	refreshButtons()
	refreshPropPanel()
	if S.trade.frame.Visible then
		rebuildTrade()
	end
	if S.auction then
		updateAuctionUI()
	end
end

function handlers.Turn(p)
	if type(p.seat) ~= "number" then
		return
	end
	S.current = p.seat
	refreshPlayers()
	refreshButtons()
	if p.seat == S.me then
		S.UI.Banner("YOUR TURN!", S.UI.Colors.Gold, 1.2)
		S.UI.Sound("swoosh", 0.5)
	else
		S.propPanel.Visible = false
		S.trade.frame.Visible = false
	end
end

function handlers.Prompt(p)
	S.prompt = p
	S.promptDeadline = os.clock() + (tonumber(p.time) or 0)
	refreshButtons()
	if p.seat == S.me then
		if p.kind == "buy" and type(p.pos) == "number" then
			showPropCard(p.pos, true)
			S.UI.Sound("pop", 0.5)
		elseif p.kind == "raise" then
			S.UI.Toast(("You owe $%s! Mortgage or sell to pay."):format(tostring(p.amount)), S.UI.Colors.Red, 4)
			openPropPanel("mortgage")
		elseif p.kind == "lockup" then
			S.UI.Toast("🔒 You're in the Lockup! Pay, use a pass, or roll doubles.", S.UI.Colors.Purple, 3)
		end
	end
end

function handlers.PromptEnd(p)
	local pr = S.prompt
	if pr and pr.seat == p.seat and pr.kind == p.kind then
		S.prompt = nil
	end
	if p.kind == "buy" and p.seat == S.me then
		hidePropCard()
	end
	refreshButtons()
end

function handlers.Dice(p)
	S.UI.Sound("dice", 0.6)
	if p.seat == S.me and p.d1 == p.d2 then
		task.delay(1.1, function()
			if S then
				S.UI.Toast("🎲 DOUBLES!", S.UI.Colors.Gold, 1.5)
			end
		end)
	end
end

function handlers.Hop(p)
	local pl = S.players[p.seat]
	if pl and type(p.pos) == "number" then
		pl.pos = p.pos
	end
	S.UI.Sound("click", 0.12)
end

function handlers.Money(p)
	local pl = S.players[p.seat]
	if pl and type(p.cash) == "number" then
		pl.cash = p.cash
	end
	if type(p.delta) == "number" and type(p.seat) == "number" then
		floatMoney(p.seat, p.delta)
		if p.seat == S.me and p.delta > 0 then
			S.UI.Sound("coin", 0.4)
		end
	end
end

function handlers.Land(p)
	if p.seat == S.me and type(p.pos) == "number" and Board.Ownable[p.pos] then
		local pr = S.props[p.pos]
		if pr and pr.owner and pr.owner > 0 then
			showPropCard(p.pos, false)
		end
	end
end

function handlers.Card(p)
	if type(p.text) == "string" then
		showCardFlip(tostring(p.deck), p.text, p.seat)
		addLog(seatName(p.seat) .. ": " .. p.text)
	end
end

function handlers.Rent(p)
	local UI = S.UI
	local t = Board.Tiles[p.pos]
	local text = ("%s paid $%s rent to %s"):format(seatName(p.from), tostring(p.amount), seatName(p.to))
	if t then
		text ..= " (" .. t.name .. ")"
	end
	local color = UI.Colors.PanelLight
	if p.from == S.me then
		color = UI.Colors.Red
		UI.Sound("bad", 0.4)
	elseif p.to == S.me then
		color = UI.Colors.Green
		UI.Sound("coin", 0.5)
	end
	UI.Toast(text, color, 2.5)
end

function handlers.Auction(p)
	local fresh = S.auction == nil
	S.auction = p
	S.auctionDeadline = os.clock() + (tonumber(p.endsIn) or 0)
	S.auctionUI.frame.Visible = true
	if fresh then
		S.UI.Pop(S.auctionUI.frame, 1.2)
		S.UI.Sound("swoosh", 0.5)
	else
		S.UI.Pop(S.auctionUI.info, 1.3)
		S.UI.Sound("coin", 0.35)
	end
	updateAuctionUI()
end

function handlers.AuctionEnd(p)
	S.auction = nil
	S.auctionUI.frame.Visible = false
	local t = Board.Tiles[p.pos]
	local name = t and t.name or "?"
	if (p.winner or 0) > 0 then
		S.UI.Toast(("🔨 SOLD! %s gets %s for $%s"):format(seatName(p.winner), name, tostring(p.price)), seatColor(p.winner), 3)
		if p.winner == S.me then
			S.UI.Sound("win", 0.4)
		end
	else
		S.UI.Toast("🔨 No bids — " .. name .. " stays with the bank", nil, 2.5)
	end
end

function handlers.Build(p)
	S.UI.Sound("pop", 0.4)
end

function handlers.TradeOffer(p)
	local UI = S.UI
	if p.to == S.me then
		S.offer = p
		S.offerDeadline = os.clock() + (tonumber(p.time) or 15)
		local ou = S.offerUI
		ou.title.Text = "🤝 OFFER from " .. seatName(p.from)
		local give = {}
		if (p.giveCash or 0) > 0 then
			table.insert(give, "$" .. UI.Comma(p.giveCash))
		end
		local gn = propNames(p.give)
		if gn ~= "" then
			table.insert(give, gn)
		end
		local get = {}
		if (p.getCash or 0) > 0 then
			table.insert(get, "$" .. UI.Comma(p.getCash))
		end
		local wn = propNames(p.get)
		if wn ~= "" then
			table.insert(get, wn)
		end
		ou.body.Text = "YOU GET:\n  " .. (#give > 0 and table.concat(give, " + ") or "nothing")
			.. "\n\nYOU GIVE:\n  " .. (#get > 0 and table.concat(get, " + ") or "nothing")
		ou.frame.Visible = true
		UI.Pop(ou.frame, 1.15)
		UI.Sound("swoosh", 0.6)
	elseif p.from == S.me then
		UI.Toast("🤝 Offer sent to " .. seatName(p.to) .. "...", UI.Colors.Blue, 2.5)
	else
		UI.Toast("🤝 " .. seatName(p.from) .. " is offering " .. seatName(p.to) .. " a deal!", nil, 2.5)
	end
end

function handlers.TradeResult(p)
	local UI = S.UI
	if S.offer and S.offer.id == p.id then
		S.offer = nil
		S.offerUI.frame.Visible = false
	end
	if p.accepted then
		UI.Toast(("🤝 DEAL! %s ⇄ %s"):format(seatName(p.from), seatName(p.to)), UI.Colors.Green, 3)
		if p.from == S.me or p.to == S.me then
			UI.Sound("win", 0.4)
		end
	elseif p.from == S.me then
		UI.Toast("❌ " .. seatName(p.to) .. " declined your offer", UI.Colors.Red, 2.5)
	end
end

function handlers.Lockup(p)
	S.UI.Toast("🚔 " .. seatName(p.seat) .. " was thrown in the Lockup!", S.UI.Colors.Purple, 2.5)
	if p.seat == S.me then
		S.UI.Sound("bad", 0.5)
	end
end

function handlers.Bankrupt(p)
	local UI = S.UI
	UI.Banner(seatName(p.seat) .. " BANKRUPT!", UI.Colors.Red, 2)
	UI.Sound("bad", 0.6)
	if p.seat == S.me then
		S.propPanel.Visible = false
		S.trade.frame.Visible = false
		UI.Toast("You're out! Watch from the Bankrupt Bench 💸", UI.Colors.Red, 4)
	end
end

function handlers.GameOver(p)
	local UI = S.UI
	S.over = true
	S.prompt = nil
	S.auction = nil
	S.auctionUI.frame.Visible = false
	S.propPanel.Visible = false
	S.trade.frame.Visible = false
	S.offerUI.frame.Visible = false
	S.offer = nil
	refreshButtons()
	local w = p.winner
	if type(w) == "number" then
		S.current = w
		UI.Banner("🏆 " .. seatName(w) .. " WINS! 🏆", UI.Colors.Gold, 3.5)
		UI.Confetti(160)
		UI.Sound("win", 0.7)
		if p.reason == "time" then
			UI.Toast("Time's up! Richest tycoon wins.", UI.Colors.Gold, 4)
		end
	end
end

function handlers.Log(p)
	if type(p.text) == "string" then
		addLog(p.text)
	end
end

function handlers.CharacterRespawned(_p)
	pcall(function()
		StarterGui:SetCore("ResetButtonCallback", false)
	end)
end

-- contract ------------------------------------------------------------------------------------------

function C.Start(ctx)
	if S then
		C.Stop()
	end
	S = {
		ctx = ctx,
		UI = ctx.UI,
		me = ctx.seatIndex,
		conns = {},
		players = {},
		props = {},
		current = 1,
		prompt = nil,
		promptDeadline = 0,
		clockEnd = os.clock() + 20 * 60,
		overview = false,
		over = false,
		rows = {},
		displayCash = {},
		buttons = {},
		logLines = {},
		logCount = 0,
		cardToken = 0,
		flipToken = 0,
		propMode = "build",
		tradeSel = { to = nil, give = {}, get = {}, giveCash = 0, getCash = 0 },
		auction = nil,
		auctionDeadline = 0,
		offer = nil,
		offerDeadline = 0,
	}
	for i = 1, #ctx.seats do
		S.players[i] = { seat = i, cash = Board.StartCash, pos = 1, bankrupt = false, inLockup = false, escape = 0, worth = Board.StartCash }
		S.displayCash[i] = Board.StartCash
	end
	buildUI()
	refreshPlayers()
	refreshButtons()
	startCamera()
	table.insert(S.conns, RunService.Heartbeat:Connect(onHeartbeat))
	pcall(function()
		StarterGui:SetCore("ResetButtonCallback", false)
	end)
end

function C.OnEvent(msg: string, payload: any)
	if not S then
		return
	end
	local h = handlers[msg]
	if h then
		if type(payload) ~= "table" then
			payload = {}
		end
		h(payload)
	end
end

function C.Stop()
	if not S then
		return
	end
	local s = S
	S = nil
	pcall(function()
		RunService:UnbindFromRenderStep(CAM_BIND)
	end)
	for _, c in ipairs(s.conns) do
		c:Disconnect()
	end
	if s.gui then
		s.gui:Destroy()
	end
	local cam = workspace.CurrentCamera
	cam.CameraType = Enum.CameraType.Custom
	local char = LocalPlayer.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if hum then
		cam.CameraSubject = hum
	end
	pcall(function()
		StarterGui:SetCore("ResetButtonCallback", true)
	end)
end

return C
