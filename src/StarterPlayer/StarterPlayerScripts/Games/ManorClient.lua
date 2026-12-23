-- Mystery at Mallow Manor — client module (game id "manor").
-- Walk-around client: free camera, your avatar roams the manor. This module
-- adds the HUD (whose turn, where everyone is), an auto-updating detective
-- notebook (your hand, cards shown to you, whispers, ruled-outs), and the
-- three pickers the server drives: suggestion, show-a-card, and accusation.
-- The envelope accusation is gated (on this client) to standing at the sealed
-- envelope in the Grand Hall, matching the server's ProximityPrompt; the
-- server re-validates everything anyway.

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Rules = require(
	ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Rules"):WaitForChild("ManorRules")
)

local C = {}
local S = nil -- active session

local localPlayer = Players.LocalPlayer

local function seatName(s, i)
	if type(i) ~= "number" then
		return "Someone"
	end
	local sd = s.ctx.seats[i]
	return (sd and sd.name) or ("Seat " .. i)
end

local function cardLabel(card)
	if not Rules.IsCard(card) then
		return "?"
	end
	return Rules.CardEmoji(card) .. " " .. Rules.CardName(card)
end

local function roomName(r)
	if type(r) ~= "number" then
		return "Hallway"
	end
	return Rules.RegionName(r)
end

local function fmtTime(sec)
	sec = math.max(0, math.floor(sec or 0))
	return string.format("%d:%02d", math.floor(sec / 60), sec % 60)
end

local function addFeed(s, text)
	table.insert(s.feed, text)
	while #s.feed > 40 do
		table.remove(s.feed, 1)
	end
	if s.logLabels then
		for i, lab in ipairs(s.logLabels) do
			lab.Text = s.feed[#s.feed - i + 1] or ""
		end
	end
end

-- Sound deduction from what this seat has legitimately observed. Mirrors the
-- server Brain's propagation (ManorRules): known owners, "seat holds one of
-- these" constraints from observed shows, full-hand elimination, envelope
-- deduction when nobody can hold a card, and wrong-accusation triples.
local function setOwner(s, card, seat)
	if s.owner[card] ~= nil then
		return false
	end
	s.owner[card] = seat
	s.notSol[card] = true
	s.isSol[card] = nil
	for o = 1, s.n do
		if o ~= seat then
			s.lacks[o] = s.lacks[o] or {}
			s.lacks[o][card] = true
		end
	end
	return true
end

local function markSol(s, card)
	if s.isSol[card] then
		return false
	end
	s.isSol[card] = true
	for o = 1, s.n do
		s.lacks[o] = s.lacks[o] or {}
		s.lacks[o][card] = true
	end
	for _, o in ipairs(Rules.CARDS_BY_CAT[Rules.Cat(card)]) do
		if o ~= card then
			s.notSol[o] = true
		end
	end
	return true
end

local function derive(s)
	s.constraints = s.constraints or {}
	s.isSol = s.isSol or {}
	local changed = true
	local guard = 0
	while changed and guard < 30 do
		changed = false
		guard += 1

		-- known owners are not in the envelope, and nobody else holds them
		for _, card in ipairs(Rules.ALL_CARDS) do
			local o = s.owner[card]
			if o ~= nil then
				if not s.notSol[card] then
					s.notSol[card] = true
					changed = true
				end
				for seat = 1, s.n do
					if seat ~= o then
						s.lacks[seat] = s.lacks[seat] or {}
						if not s.lacks[seat][card] then
							s.lacks[seat][card] = true
							changed = true
						end
					end
				end
			end
		end

		-- "seat X holds one of these" constraints (from shows I observed)
		local keep = {}
		for _, con in ipairs(s.constraints) do
			local satisfied = false
			local remaining = {}
			for _, c in ipairs(con.cards) do
				if s.owner[c] == con.seat then
					satisfied = true
					break
				end
				if not (s.lacks[con.seat] and s.lacks[con.seat][c]) then
					table.insert(remaining, c)
				end
			end
			if not satisfied then
				if #remaining == 1 then
					if setOwner(s, remaining[1], con.seat) then
						changed = true
					end
				elseif #remaining > 1 then
					con.cards = remaining
					table.insert(keep, con)
				end
			end
		end
		s.constraints = keep

		-- seats whose whole hand is known hold nothing else
		local counts = {}
		for _, o in pairs(s.owner) do
			counts[o] = (counts[o] or 0) + 1
		end
		for seat = 1, s.n do
			local sz = s.handSizes[seat]
			if sz and sz > 0 and (counts[seat] or 0) >= sz then
				for _, c in ipairs(Rules.ALL_CARDS) do
					if s.owner[c] ~= seat and not (s.lacks[seat] and s.lacks[seat][c]) then
						s.lacks[seat] = s.lacks[seat] or {}
						s.lacks[seat][c] = true
						changed = true
					end
				end
			end
		end

		-- nobody can hold it -> envelope; known non-solution with one
		-- possible holder -> that holder
		for _, card in ipairs(Rules.ALL_CARDS) do
			if s.owner[card] == nil then
				local possible = nil
				local count = 0
				for seat = 1, s.n do
					if not (s.lacks[seat] and s.lacks[seat][card]) then
						count += 1
						possible = seat
					end
				end
				if count == 0 then
					if markSol(s, card) then
						changed = true
					end
				elseif count == 1 and s.notSol[card] and possible then
					if setOwner(s, card, possible) then
						changed = true
					end
				end
			end
		end

		-- only one candidate left in a category -> envelope
		for _, cat in ipairs(Rules.CATS) do
			local cands = {}
			for _, c in ipairs(Rules.CARDS_BY_CAT[cat]) do
				if not s.notSol[c] then
					table.insert(cands, c)
				end
			end
			if #cands == 1 and markSol(s, cands[1]) then
				changed = true
			end
		end

		-- a failed accusation with two confirmed parts clears the third
		for _, acc in ipairs(s.wrongTriples) do
			local solCount, other = 0, nil
			for _, c in ipairs(acc) do
				if s.isSol[c] then
					solCount += 1
				else
					other = c
				end
			end
			if solCount == 2 and other and not s.notSol[other] then
				s.notSol[other] = true
				changed = true
			end
		end
	end
end

local function cardStatus(s, card)
	local cat = Rules.Cat(card)
	if s.solution then
		if s.solution[cat] == card then
			return "IN THE ENVELOPE", s.UI.Colors.Gold
		elseif s.myHandSet[card] then
			return "In your hand", s.UI.Colors.Green
		elseif s.owner[card] then
			return seatName(s, s.owner[card]) .. " has it", s.UI.Colors.Blue
		elseif s.notSol[card] then
			return "Not in envelope", s.UI.Colors.Purple
		end
		return "Unknown", s.UI.Colors.Muted
	end
	if s.myHandSet[card] then
		return "In your hand", s.UI.Colors.Green
	end
	if s.owner[card] then
		if s.owner[card] == s.seat then
			return "In your hand", s.UI.Colors.Green
		end
		return seatName(s, s.owner[card]) .. " has it", s.UI.Colors.Blue
	end
	if s.isSol and s.isSol[card] then
		return "IN THE ENVELOPE (deduced!)", s.UI.Colors.Gold
	end
	-- deduced envelope card: the only card in its category not yet ruled out
	local cand = {}
	for _, cc in ipairs(Rules.CARDS_BY_CAT[cat]) do
		if not s.myHandSet[cc] and s.owner[cc] == nil and not s.notSol[cc] then
			table.insert(cand, cc)
		end
	end
	if #cand == 1 and cand[1] == card then
		return "ENVELOPE (deduced!)", s.UI.Colors.Gold
	end
	if s.notSol[card] then
		return "Not in envelope", s.UI.Colors.Purple
	end
	for _, triple in ipairs(s.wrongTriples) do
		if triple[1] == card or triple[2] == card or triple[3] == card then
			return "Unknown · in a wrong guess", s.UI.Colors.Muted
		end
	end
	return "Unknown", s.UI.Colors.Muted
end

local function refreshChips(s)
	for i, chip in ipairs(s.chips) do
		local active = (i == s.turn)
		if entry.tag then
			-- only YOU + whose turn, so clustered detectives don't pile up names
			entry.tag.Visible = (i == s.seat) or active
		end
		local stroke = chip.frame:FindFirstChildOfClass("UIStroke")
		if stroke then
			stroke.Color = active and Color3.fromRGB(255, 255, 255) or Color3.fromRGB(15, 12, 28)
			stroke.Thickness = active and 5 or 3
		end
		local out = s.eliminated[i] == true
		local room = s.seatRooms[i]
		if out then
			chip.room.Text = "OUT"
			chip.room.TextColor3 = s.UI.Colors.Red
		else
			chip.room.Text = roomName(room)
			chip.room.TextColor3 = Color3.fromRGB(235, 230, 250)
		end
		local count = s.handSizes[i]
		chip.name.Text = (i == s.seat) and (seatName(s, i) .. " (you)") or seatName(s, i)
		if count then
			chip.count.Text = "🃏 " .. count
		end
	end
end

local function refreshNotebook(s)
	if not s.nbScroll then
		return
	end
	derive(s)
	for _, ch in ipairs(s.nbScroll:GetChildren()) do
		ch:Destroy()
	end
	local UI = s.UI
	local order = 0
	local function nextOrder()
		order += 1
		return order
	end
	local lay = Instance.new("UIListLayout")
	lay.Padding = UDim.new(0, 6)
	lay.SortOrder = Enum.SortOrder.LayoutOrder
	lay.Parent = s.nbScroll

	if s.solution then
		local sol = UI.Label(s.nbScroll, "✉️ CASE CLOSED: " .. cardLabel(s.solution.S) .. " · " .. cardLabel(s.solution.I) .. " · " .. cardLabel(s.solution.R), 20, {
			LayoutOrder = nextOrder(),
			Size = UDim2.new(1, 0, 0, 58),
			TextColor3 = UI.Colors.Gold,
		})
		sol.TextWrapped = true
	end

	local cats = { { "S", "SUSPECTS" }, { "I", "ITEMS" }, { "R", "ROOMS" } }
	for _, entry in ipairs(cats) do
		local cat, title = entry[1], entry[2]
		UI.Label(s.nbScroll, "— " .. title .. " —", 20, {
			LayoutOrder = nextOrder(),
			Size = UDim2.new(1, 0, 0, 30),
			TextColor3 = UI.Colors.Gold,
		})
		for _, card in ipairs(Rules.CARDS_BY_CAT[cat]) do
			local status, statusColor = cardStatus(s, card)
			local mark = s.marks[card]
			local prefix = ""
			if mark == "star" then
				prefix = "⭐ "
			elseif mark == "cross" then
				prefix = "❌ "
			end
			local bg = statusColor:Lerp(UI.Colors.PanelLight, 0.45)
			local theCard = card
			UI.Button(s.nbScroll, prefix .. cardLabel(card) .. "\n" .. status, bg, function()
				if s.stopped then
					return
				end
				if s.marks[theCard] == nil then
					s.marks[theCard] = "star"
				elseif s.marks[theCard] == "star" then
					s.marks[theCard] = "cross"
				else
					s.marks[theCard] = nil
				end
				refreshNotebook(s)
			end, {
				LayoutOrder = nextOrder(),
				Size = UDim2.new(1, 0, 0, 56),
				TextSize = 18,
			})
		end
	end

	UI.Label(s.nbScroll, "— CASE FEED —", 20, {
		LayoutOrder = nextOrder(),
		Size = UDim2.new(1, 0, 0, 30),
		TextColor3 = UI.Colors.Gold,
	})
	for i = #s.feed, 1, -1 do
		local lab = UI.Label(s.nbScroll, s.feed[i], 17, {
			LayoutOrder = nextOrder(),
			Size = UDim2.new(1, 0, 0, 46),
			TextXAlignment = Enum.TextXAlignment.Left,
			TextColor3 = Color3.fromRGB(215, 210, 235),
			Font = UI.BodyFont,
		})
		lab.TextWrapped = true
	end
end

local function setNotebook(s, open)
	s.nbOpen = open
	if s.nbPanel then
		s.nbPanel.Visible = open
	end
	if open and s.bigMapOpen and s.bigMapPanel then
		s.bigMapOpen = false
		s.bigMapPanel.Visible = false
	end
	if open then
		refreshNotebook(s)
	end
end

local function closePicker(s)
	s.pickerType = nil
	s.pickerDeadline = 0
	if s.picker then
		s.picker.Visible = false
	end
end

local function updateObjective(s)
	if s.stopped or not s.info then
		return
	end
	local UI = s.UI
	if s.solution then
		s.info.Text = "Case closed! Check the notebook for the full story."
	elseif s.awaitingShow then
		s.info.Text = "🃏 Someone is asking you — show a card!"
	elseif s.eliminated[s.seat] then
		s.info.Text = "🚫 You're out — but still show cards when asked!"
	elseif s.turn == s.seat then
		if s.phase == "move" then
			local r = s.myRoom
			if r >= 1 and r <= 9 then
				s.info.Text = "🔍 You're in the " .. roomName(r) .. " — get ready to suggest…"
			else
				s.info.Text = "🚶 YOUR TURN! Walk into a new room to question suspects (see the map)"
			end
		elseif s.phase == "suggest" then
			s.info.Text = "🔎 Pick a suspect + item for the " .. roomName(s.suggestRoom) .. "!"
		elseif s.phase == "post" then
			s.info.Text = "✉️ Accuse at the Grand Hall envelope — or End Turn."
		elseif s.phase == "disprove" then
			s.info.Text = "Your suggestion is being tested…"
		elseif s.phase == "accuse" then
			s.info.Text = "The envelope opens…"
		else
			s.info.Text = "Your turn…"
		end
	else
		local who = seatName(s, s.turn)
		if s.phase == "move" then
			s.info.Text = who .. " is snooping around… Grab a 🔍 CLUE sparkle while you wait!"
		else
			s.info.Text = who .. " is questioning suspects… Watch the case feed!"
		end
	end
	if s.accuseBtn then
		local canAccuse = s.turn == s.seat
			and not s.eliminated[s.seat]
			and (s.phase == "move" or s.phase == "post")
			and not s.solution
		s.accuseBtn.Visible = canAccuse == true
		if canAccuse then
			if s.nearEnvelope then
				s.accuseBtn.Text = "✉️ ACCUSE HERE!"
				s.accuseBtn.BackgroundColor3 = UI.Colors.Gold
				s.accuseBtn.TextColor3 = UI.Colors.Dark
			else
				s.accuseBtn.Text = "✉️ Envelope: Grand Hall"
				s.accuseBtn.BackgroundColor3 = UI.Colors.Purple
				s.accuseBtn.TextColor3 = UI.Colors.Text
			end
		end
	end
	if s.endTurnBtn then
		s.endTurnBtn.Visible = (s.turn == s.seat and s.phase == "post" and not s.solution)
	end
end

local function myRegion(s)
	local char = localPlayer.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if not hrp then
		return nil, nil
	end
	local rel = s.ctx.origin:Inverse() * hrp.Position
	return Rules.RegionAt(rel.X, rel.Z), hrp
end

local function nearEnvelope(s)
	local region, hrp = myRegion(s)
	if not hrp then
		return false
	end
	local envWorld = s.ctx.origin * Rules.ENVELOPE
	-- 12 matches the server's envelope check and the prompt's range
	return (hrp.Position - envWorld).Magnitude < 12 and region == Rules.GH_INDEX
end

-- ------------------------------------------------------------------ pickers
local function pickerBase(s, ptype, title, seconds)
	local UI = s.UI
	s.pickerType = ptype
	s.pickerDeadline = os.clock() + math.max(1, seconds or 15)
	for _, ch in ipairs(s.pickerContent:GetChildren()) do
		ch:Destroy()
	end
	s.pickerTitle.Text = title
	if s.pickerCloseBtn then
		s.pickerCloseBtn.Visible = (ptype == "accuse")
	end
	s.picker.Size = UDim2.fromOffset(640, ptype == "accuse" and 670 or 620)
	s.picker.Visible = true
	UI.Pop(s.picker, 1.06)
end

local function gridButtons(s, cards, cols, startY, btnW, btnH, selected, onPick)
	local UI = s.UI
	local gap = 8
	local y = startY
	local col = 0
	for i, card in ipairs(cards) do
		local row = math.floor((i - 1) / cols)
		col = (i - 1) % cols
		local x = 16 + col * (btnW + gap)
		local yy = y + row * (btnH + gap)
		local info = Rules.Info(card)
		local col3 = (info and info.color) or UI.Colors.PanelLight
		local bg = col3:Lerp(Color3.new(0, 0, 0), 0.3)
		if selected == card then
			bg = UI.Colors.Gold
		end
		local theCard = card
		local b = UI.Button(s.pickerContent, cardLabel(card), bg, function()
			if not s.stopped then
				onPick(theCard)
			end
		end, {
			Position = UDim2.fromOffset(x, yy),
			Size = UDim2.fromOffset(btnW, btnH),
			TextSize = 17,
		})
		b.TextWrapped = true
		if selected == card then
			b.TextColor3 = UI.Colors.Dark
		end
	end
	local rows = math.ceil(#cards / math.max(cols, 1))
	return y + rows * (btnH + gap)
end

local function sectionLabel(s, text, y)
	local lab = s.UI.Label(s.pickerContent, text, 20, {
		Position = UDim2.fromOffset(16, y),
		Size = UDim2.new(1, -32, 0, 30),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = s.UI.Colors.Gold,
	})
	return y + 36
end

local function renderSuggest(s)
	local UI = s.UI
	for _, ch in ipairs(s.pickerContent:GetChildren()) do
		ch:Destroy()
	end
	local y = 6
	y = sectionLabel(s, "WHO? Pick a suspect:", y)
	y = gridButtons(s, Rules.CARDS_BY_CAT.S, 3, y, 190, 48, s.selS, function(card)
		s.selS = card
		renderSuggest(s)
	end)
	y = sectionLabel(s, "WITH WHAT? Pick an item:", y)
	y = gridButtons(s, Rules.CARDS_BY_CAT.I, 3, y, 190, 48, s.selI, function(card)
		s.selI = card
		renderSuggest(s)
	end)
	y = sectionLabel(s, "WHERE? The " .. roomName(s.suggestRoom) .. " (where you're standing)", y)
	local ready = s.selS ~= nil and s.selI ~= nil
	UI.Button(s.pickerContent, ready and "🔎 MAKE THIS SUGGESTION!" or "Pick a suspect + item first…", ready and UI.Colors.Green or UI.Colors.PanelLight, function()
		if s.stopped then
			return
		end
		if s.selS == nil or s.selI == nil then
			UI.Toast("Pick a suspect AND an item first!")
			return
		end
		local S1, I1 = s.selS, s.selI
		closePicker(s)
		s.ctx.send("suggest", { S = S1, I = I1 })
		s.info.Text = "Suggestion made! Now everyone gets asked…"
	end, {
		Position = UDim2.fromOffset(16, y + 4),
		Size = UDim2.fromOffset(330, 56),
		TextSize = 22,
	})
	UI.Button(s.pickerContent, "Skip this room ⏭", UI.Colors.Red, function()
		if s.stopped then
			return
		end
		closePicker(s)
		s.ctx.send("skipRoom", {})
	end, {
		Position = UDim2.fromOffset(358, y + 4),
		Size = UDim2.fromOffset(240, 56),
		TextSize = 22,
	})
end

local function renderAccuse(s)
	local UI = s.UI
	for _, ch in ipairs(s.pickerContent:GetChildren()) do
		ch:Destroy()
	end
	local y = 4
	y = sectionLabel(s, "WHO did it?", y)
	y = gridButtons(s, Rules.CARDS_BY_CAT.S, 3, y, 190, 46, s.selS, function(card)
		s.selS = card
		renderAccuse(s)
	end)
	y = sectionLabel(s, "WITH WHAT?", y)
	y = gridButtons(s, Rules.CARDS_BY_CAT.I, 3, y, 190, 46, s.selI, function(card)
		s.selI = card
		renderAccuse(s)
	end)
	y = sectionLabel(s, "WHERE?", y)
	y = gridButtons(s, Rules.CARDS_BY_CAT.R, 3, y, 190, 46, s.selR, function(card)
		s.selR = card
		renderAccuse(s)
	end)
	local ready = s.selS ~= nil and s.selI ~= nil and s.selR ~= nil
	UI.Label(s.pickerContent, "⚠️ Wrong accusation and you're OUT of the case!", 18, {
		Position = UDim2.fromOffset(16, y + 2),
		Size = UDim2.new(1, -32, 0, 28),
		TextColor3 = UI.Colors.Red,
	})
	UI.Button(s.pickerContent, ready and "✉️ MAKE THE ACCUSATION!" or "Pick all three first…", ready and UI.Colors.Gold or UI.Colors.PanelLight, function()
		if s.stopped then
			return
		end
		if s.selS == nil or s.selI == nil or s.selR == nil then
			UI.Toast("Pick a suspect, an item AND a room!")
			return
		end
		local A, B, Cc = s.selS, s.selI, s.selR
		closePicker(s)
		s.ctx.send("accuse", { S = A, I = B, R = Cc })
	end, {
		Position = UDim2.fromOffset(16, y + 36),
		Size = UDim2.fromOffset(380, 58),
		TextSize = 24,
	})
end

local function openSuggest(s, p)
	if type(p) == "table" and type(p.room) == "number" then
		s.suggestRoom = p.room
	end
	s.selS, s.selI, s.selR = nil, nil, nil
	pickerBase(s, "suggest", "🔎 Suggestion — " .. roomName(s.suggestRoom), (p and p.time) or 20)
	renderSuggest(s)
end

local function openAccuse(s)
	if s.eliminated[s.seat] then
		s.UI.Toast("🚫 You already made a wrong accusation!")
		return
	end
	s.selS, s.selI, s.selR = nil, nil, nil
	pickerBase(s, "accuse", "✉️ The Sealed Envelope — Accuse!", 25)
	renderAccuse(s)
end

local function openShow(s, p)
	local UI = s.UI
	s.awaitingShow = true
	pickerBase(s, "show", "🃏 " .. seatName(s, p.to) .. " asks: show a card!", p.time or 15)
	local y = 8
	if p.S and p.I and p.R then
		s.curTriple = { p.S, p.I, p.R }
	end
	UI.Label(s.pickerContent, "They suggested: " .. cardLabel(p.S or "?") .. " · " .. cardLabel(p.I or "?") .. " · " .. cardLabel(p.R or "?"), 19, {
		Position = UDim2.fromOffset(16, y),
		Size = UDim2.new(1, -32, 0, 34),
		TextColor3 = UI.Colors.Text,
	})
	y += 42
	UI.Label(s.pickerContent, "Tap ONE of these cards to show (privately):", 18, {
		Position = UDim2.fromOffset(16, y),
		Size = UDim2.new(1, -32, 0, 30),
		TextColor3 = UI.Colors.Gold,
	})
	y += 38
	local cards = type(p.cards) == "table" and p.cards or {}
	for _, card in ipairs(cards) do
		local theCard = card
		local info = Rules.Info(card)
		local bg = ((info and info.color) or UI.Colors.Blue):Lerp(Color3.new(0, 0, 0), 0.25)
		UI.Button(s.pickerContent, cardLabel(card), bg, function()
			if s.stopped then
				return
			end
			s.awaitingShow = false
			closePicker(s)
			s.ctx.send("show", { card = theCard })
			refreshChips(s)
			updateObjective(s)
		end, {
			Position = UDim2.fromOffset(96, y),
			Size = UDim2.fromOffset(420, 60),
			TextSize = 24,
		})
		y += 70
	end
end

local function tryAccuse(s)
	local UI = s.UI
	if s.stopped or s.solution then
		return
	end
	if s.eliminated[s.seat] then
		UI.Toast("🚫 You already made a wrong accusation — keep disproving!")
		return
	end
	if s.turn ~= s.seat or (s.phase ~= "move" and s.phase ~= "post") then
		UI.Toast("⏳ You can only accuse on your own turn — go snoop first!")
		return
	end
	if not nearEnvelope(s) then
		UI.Toast("🏛 Head to the sealed envelope in the Grand Hall (use the prompt, or tap Accuse when you're there)!")
		UI.Sound("bad", 0.4)
		return
	end
	-- the picker opens only on the server's OpenAccuse acknowledgement
	s.ctx.send("accusing", {})
end

-- ---------------------------------------------------------------------- map
-- A top-down plan of the manor (north up), built from the same room rects
-- the server uses. Two copies: a small always-on map at the left, and a big
-- one (M / tap the small map). Dots are every detective's live position.
local SHORT_NAMES = { "Gloomhouse", "Library", "Gallery", "Observatory", "Kitchen", "Music Room", "Cellar", "Ballroom", "Trophy Den" }
local HALL_COLOR = Color3.fromRGB(72, 58, 50)
local MAP_INK = Color3.fromRGB(18, 14, 22)

local function mapUV(x, z)
	local f = Rules.FOOTPRINT
	return (x - f[1]) / (f[2] - f[1]), (z - f[3]) / (f[4] - f[3])
end

local function mapRect(parent, rect, color, z)
	local u0, v0 = mapUV(rect[1], rect[3])
	local u1, v1 = mapUV(rect[2], rect[4])
	local fr = Instance.new("Frame")
	fr.Position = UDim2.fromScale(u0, v0)
	fr.Size = UDim2.fromScale(u1 - u0, v1 - v0)
	fr.BackgroundColor3 = color
	fr.BorderSizePixel = 0
	fr.ZIndex = z or 1
	fr.Parent = parent
	return fr
end

local function mapText(parent, text, maxSize, z)
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Size = UDim2.fromScale(1, 1)
	l.Text = text
	l.TextScaled = true
	l.TextWrapped = true
	l.Font = Enum.Font.FredokaOne
	l.TextColor3 = Color3.new(1, 1, 1)
	l.ZIndex = z or 2
	local c = Instance.new("UITextSizeConstraint")
	c.MaxTextSize = maxSize
	c.MinTextSize = 7
	c.Parent = l
	local st = Instance.new("UIStroke")
	st.Thickness = 1.5
	st.Color = MAP_INK
	st.Parent = l
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, 3)
	pad.PaddingRight = UDim.new(0, 3)
	pad.PaddingTop = UDim.new(0, 2)
	pad.PaddingBottom = UDim.new(0, 2)
	pad.Parent = l
	l.Parent = parent
	return l
end

local function mapIcon(parent, text, rel, px, z)
	local u, v = mapUV(rel.X, rel.Z)
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.AnchorPoint = Vector2.new(0.5, 0.5)
	l.Position = UDim2.fromScale(u, v)
	l.Size = UDim2.fromOffset(px, px)
	l.Text = text
	l.TextScaled = true
	l.Font = Enum.Font.FredokaOne
	l.ZIndex = z or 4
	l.Parent = parent
	return l
end

local function buildMap(s, parent, big)
	local UI = s.UI
	local m = { roomStrokes = {}, dots = {}, big = big }
	local base = Instance.new("Frame")
	base.Name = "ManorMap"
	base.Size = UDim2.fromScale(1, 1)
	base.BackgroundColor3 = HALL_COLOR
	base.BorderSizePixel = 0
	base.ClipsDescendants = true
	base.Parent = parent
	UI.Corner(base, big and 10 or 8)
	m.base = base

	local function region(r, rect, color, label)
		local fr = mapRect(base, rect, color, 1)
		local st = Instance.new("UIStroke")
		st.Color = MAP_INK
		st.Thickness = big and 2 or 1
		st.Parent = fr
		m.roomStrokes[r] = st
		return mapText(fr, label, big and 20 or 12, 2)
	end
	local function door(d)
		local w = Rules.DOOR_W
		local horizontal = d.side == "N" or d.side == "S"
		local rect = horizontal and { d.pos.X - w / 2, d.pos.X + w / 2, d.pos.Z - 2, d.pos.Z + 2 }
			or { d.pos.X - 2, d.pos.X + 2, d.pos.Z - w / 2, d.pos.Z + w / 2 }
		mapRect(base, rect, Color3.fromRGB(235, 205, 140), 3)
	end

	for i, r in ipairs(Rules.ROOMS) do
		local label = big and (r.emoji .. " " .. r.name) or (r.emoji .. " " .. (SHORT_NAMES[i] or r.name))
		region(i, r.rect, r.color:Lerp(Color3.fromRGB(28, 26, 36), 0.3), label)
		door(Rules.DOORS[i][1])
		local pad = Rules.PassagePad(i)
		if pad then
			mapIcon(base, "🌀", pad, big and 22 or 13, 4)
		end
	end
	local ghLabel = region(Rules.GH_INDEX, Rules.GRAND_HALL.rect, Color3.fromRGB(150, 118, 86), big and "🏛️ Grand Hall" or "🏛️ Hall")
	ghLabel.Size = UDim2.fromScale(1, 0.42)
	for _, d in ipairs(Rules.DOORS[Rules.GH_INDEX]) do
		door(d)
	end
	mapIcon(base, "✉️", Rules.ENVELOPE + Vector3.new(0, 0, 6), big and 24 or 15, 4)

	m.clue = mapIcon(base, "🔍", Vector3.zero, big and 26 or 16, 5)
	m.clue.Visible = false

	for i = 1, s.n do
		local sd = s.ctx.seats[i]
		local mine = (i == s.seat)
		local px = big and (mine and 22 or 18) or (mine and 13 or 10)
		local dot = Instance.new("Frame")
		dot.AnchorPoint = Vector2.new(0.5, 0.5)
		dot.Size = UDim2.fromOffset(px, px)
		dot.BackgroundColor3 = (sd and sd.color) or UI.Colors.Blue
		dot.BorderSizePixel = 0
		dot.ZIndex = mine and 8 or 6
		dot.Visible = false
		dot.Parent = base
		UI.Corner(dot, px)
		local st = Instance.new("UIStroke")
		st.Color = Color3.new(1, 1, 1)
		st.Thickness = big and 2 or 1.5
		st.Parent = dot
		local entry = { frame = dot, stroke = st }
		if mine then
			-- facing arrow: rotates around the dot's centre
			local arrow = Instance.new("TextLabel")
			arrow.BackgroundTransparency = 1
			arrow.AnchorPoint = Vector2.new(0.5, 0.5)
			arrow.Position = UDim2.fromScale(0.5, 0.5)
			arrow.Size = UDim2.fromOffset(px * 2.6, px * 2.6)
			arrow.Text = "▲"
			arrow.TextSize = big and 14 or 9
			arrow.TextYAlignment = Enum.TextYAlignment.Top
			arrow.TextColor3 = Color3.new(1, 1, 1)
			arrow.Font = Enum.Font.GothamBold
			arrow.ZIndex = 9
			arrow.Parent = dot
			entry.arrow = arrow
		end
		if big then
			local tag = Instance.new("TextLabel")
			tag.BackgroundTransparency = 1
			tag.AnchorPoint = Vector2.new(0.5, 1)
			tag.Position = UDim2.new(0.5, 0, 0, -3)
			tag.Size = UDim2.fromOffset(120, 18)
			tag.Text = mine and "YOU" or seatName(s, i)
			tag.TextSize = 15
			tag.Font = Enum.Font.FredokaOne
			tag.TextColor3 = Color3.new(1, 1, 1)
			tag.ZIndex = 9
			local tst = Instance.new("UIStroke")
			tst.Thickness = 1.5
			tst.Color = MAP_INK
			tst.Parent = tag
			tag.Parent = dot
			entry.tag = tag
		end
		m.dots[i] = entry
	end
	return m
end

-- Live world position of a seat's detective (player character or bot NPC).
local function seatRoot(s, i)
	local sd = s.ctx.seats[i]
	if sd and not sd.isBot and type(sd.userId) == "number" and sd.userId > 0 then
		local plr = Players:GetPlayerByUserId(sd.userId)
		local hrp = plr and plr.Character and plr.Character:FindFirstChild("HumanoidRootPart")
		if hrp then
			return hrp
		end
	end
	if not (s.npcFolder and s.npcFolder.Parent) and os.clock() >= (s.npcSearchAt or 0) then
		s.npcSearchAt = os.clock() + 2
		s.npcFolder = workspace:FindFirstChild("MallowManor", true)
	end
	local npc = s.npcFolder and s.npcFolder:FindFirstChild("Detective_" .. i)
	return npc and npc:FindFirstChild("HumanoidRootPart")
end

local function updateMap(s, m)
	if not m or not m.base.Parent or not m.base.Parent.Visible then
		return
	end
	local inv = s.ctx.origin:Inverse()
	for i, entry in ipairs(m.dots) do
		local root = seatRoot(s, i)
		local rel
		if root then
			rel = inv * root.Position
		else
			local r = s.seatRooms[i]
			if type(r) == "number" and Rules.RegionRect(r) then
				rel = Rules.RegionCenter(r) + Vector3.new((i - (s.n + 1) / 2) * 4, 0, 0)
			end
		end
		if rel then
			local u, v = mapUV(rel.X, rel.Z)
			entry.frame.Position = UDim2.fromScale(math.clamp(u, 0.01, 0.99), math.clamp(v, 0.01, 0.99))
			entry.frame.Visible = true
			entry.frame.BackgroundTransparency = s.eliminated[i] and 0.6 or 0
		else
			entry.frame.Visible = false
		end
		local active = (i == s.turn)
		if entry.tag then
			-- only YOU + whose turn, so clustered detectives don't pile up names
			entry.tag.Visible = (i == s.seat) or active
		end
		entry.stroke.Color = active and s.UI.Colors.Gold or Color3.new(1, 1, 1)
		entry.stroke.Thickness = (active and (m.big and 4 or 2.5)) or (m.big and 2 or 1.5)
		if entry.arrow and root then
			local look = s.ctx.origin:VectorToObjectSpace(root.CFrame.LookVector)
			entry.arrow.Rotation = math.deg(math.atan2(look.X, -look.Z))
		end
	end
	for r, st in pairs(m.roomStrokes) do
		local here = (r == s.myRoom)
		st.Color = here and Color3.new(1, 1, 1) or MAP_INK
		st.Thickness = here and (m.big and 4 or 2.5) or (m.big and 2 or 1)
	end
	if s.clueRel then
		local u, v = mapUV(s.clueRel.X, s.clueRel.Z)
		m.clue.Position = UDim2.fromScale(u, v)
		m.clue.Visible = true
	else
		m.clue.Visible = false
	end
end

local function setBigMap(s, open)
	s.bigMapOpen = open
	if s.bigMapPanel then
		s.bigMapPanel.Visible = open
	end
	if open and s.nbOpen then
		s.nbOpen = false
		if s.nbPanel then
			s.nbPanel.Visible = false
		end
	end
	if open then
		updateMap(s, s.bigMap)
	end
end

-- --------------------------------------------------------------------- Start
function C.Start(ctx)
	if S then
		C.Stop()
	end
	local UI = ctx.UI
	local s = {
		ctx = ctx,
		UI = UI,
		seat = ctx.seatIndex,
		n = #ctx.seats,
		conns = {},
		stopped = false,
		turn = 0,
		phase = "intro",
		deadline = 0,
		total = 1,
		capDeadline = 0,
		myRoom = Rules.GH_INDEX,
		seatRooms = {},
		eliminated = {},
		handSizes = {},
		maxWhispers = 2,
		whispersLeft = 2,
		myHandSet = {},
		owner = {},
		notSol = {},
		lacks = {},
		marks = {},
		feed = {},
		constraints = {},
		isSol = {},
		wrongTriples = {},
		curTriple = nil,
		curSuggester = 0,
		lastAccuse = nil,
		suggestRoom = 0,
		awaitingShow = false,
		solution = nil,
		pickerType = nil,
		pickerDeadline = 0,
		selS = nil,
		selI = nil,
		selR = nil,
		nearEnvelope = false,
		nbOpen = false,
		chips = {},
		logLabels = {},
	}
	S = s
	for i = 1, s.n do
		s.seatRooms[i] = Rules.GH_INDEX
		s.lacks[i] = {}
	end

	local player = localPlayer

	-- walk-around camera: leave it free/third-person like the hub
	local cam = workspace.CurrentCamera
	cam.CameraType = Enum.CameraType.Custom
	UserInputService.MouseBehavior = Enum.MouseBehavior.Default
	task.spawn(function()
		local char = player.Character
		if not char then
			char = player.CharacterAdded:Wait()
		end
		if s.stopped then
			return
		end
		local hum = char:FindFirstChildOfClass("Humanoid")
		if hum then
			cam.CameraSubject = hum
		end
	end)

	-- HUD root
	local gui = UI.Screen("ManorUI", 10)
	s.gui = gui

	-- lightning flash overlay (under the HUD widgets added later)
	local flash = Instance.new("Frame")
	flash.Name = "LightningFlash"
	flash.Size = UDim2.fromScale(1, 1)
	flash.BackgroundColor3 = Color3.fromRGB(220, 230, 255)
	flash.BackgroundTransparency = 1
	flash.BorderSizePixel = 0
	flash.ZIndex = 1
	flash.Parent = gui
	s.flash = flash

	-- seat chips
	local bar = Instance.new("Frame")
	bar.Name = "SeatBar"
	bar.BackgroundTransparency = 1
	bar.AnchorPoint = Vector2.new(0.5, 0)
	bar.Position = UDim2.new(0.5, 0, 0, 8)
	bar.Size = UDim2.new(0.94, 0, 0, 60)
	bar.Parent = gui
	local bsc = Instance.new("UISizeConstraint")
	bsc.MaxSize = Vector2.new(760, 70)
	bsc.Parent = bar
	local blay = Instance.new("UIListLayout")
	blay.FillDirection = Enum.FillDirection.Horizontal
	blay.HorizontalAlignment = Enum.HorizontalAlignment.Center
	blay.VerticalAlignment = Enum.VerticalAlignment.Center
	blay.Padding = UDim.new(0, 6)
	blay.SortOrder = Enum.SortOrder.LayoutOrder
	blay.Parent = bar

	for i = 1, s.n do
		local sd = ctx.seats[i]
		local frame = UI.Panel(bar, {
			Size = UDim2.new(1 / math.max(s.n, 1), -6, 1, 0),
			BackgroundColor3 = (sd and sd.color or UI.Colors.Blue):Lerp(Color3.new(0, 0, 0), 0.5),
			LayoutOrder = i,
		})
		local nameLab = Instance.new("TextLabel")
		nameLab.BackgroundTransparency = 1
		nameLab.Position = UDim2.new(0, 8, 0, 2)
		nameLab.Size = UDim2.new(1, -16, 0, 26)
		nameLab.Text = seatName(s, i)
		nameLab.TextScaled = true
		nameLab.Font = UI.Font
		nameLab.TextColor3 = UI.Colors.Text
		nameLab.TextXAlignment = Enum.TextXAlignment.Left
		nameLab.Parent = frame
		local roomLab = Instance.new("TextLabel")
		roomLab.BackgroundTransparency = 1
		roomLab.Position = UDim2.new(0, 8, 0, 30)
		roomLab.Size = UDim2.new(0.62, 0, 0, 24)
		roomLab.Text = "Grand Hall"
		roomLab.TextScaled = true
		roomLab.Font = UI.BodyFont
		roomLab.TextColor3 = UI.Colors.Muted
		roomLab.TextXAlignment = Enum.TextXAlignment.Left
		roomLab.Parent = frame
		local countLab = Instance.new("TextLabel")
		countLab.BackgroundTransparency = 1
		countLab.Position = UDim2.new(0.62, 0, 0, 30)
		countLab.Size = UDim2.new(0.36, 0, 0, 24)
		countLab.Text = ""
		countLab.TextScaled = true
		countLab.Font = UI.BodyFont
		countLab.TextColor3 = UI.Colors.Text
		countLab.TextXAlignment = Enum.TextXAlignment.Right
		countLab.Parent = frame
		s.chips[i] = { frame = frame, name = nameLab, room = roomLab, count = countLab }
	end

	s.info = UI.Label(gui, "Welcome to Mallow Manor…", 22, {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 74),
		Size = UDim2.new(0.92, 0, 0, 42),
		BackgroundColor3 = UI.Colors.Dark,
		BackgroundTransparency = 0.3,
	})
	UI.Corner(s.info, 10)
	s.info.TextScaled = true
	local infoMax = Instance.new("UITextSizeConstraint")
	infoMax.MaxTextSize = 22
	infoMax.MinTextSize = 12
	infoMax.Parent = s.info
	local infoPad = Instance.new("UIPadding")
	infoPad.PaddingLeft = UDim.new(0, 10)
	infoPad.PaddingRight = UDim.new(0, 10)
	infoPad.Parent = s.info
	local isc = Instance.new("UISizeConstraint")
	isc.MaxSize = Vector2.new(760, 48)
	isc.Parent = s.info

	-- turn timer
	local timerPanel = UI.Panel(gui, {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 120),
		Size = UDim2.fromOffset(340, 16),
		BackgroundColor3 = UI.Colors.Dark,
		Visible = false,
	})
	local fill = Instance.new("Frame")
	fill.Size = UDim2.fromScale(1, 1)
	fill.BackgroundColor3 = UI.Colors.Green
	fill.BorderSizePixel = 0
	fill.Parent = timerPanel
	UI.Corner(fill, 8)
	s.timerPanel = timerPanel
	s.timerFill = fill

	-- top-right: match clock + whispers
	local clockPanel = UI.Panel(gui, {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -12, 0, 76),
		Size = UDim2.fromOffset(210, 64),
	})
	s.capLabel = UI.Label(clockPanel, "⏳ Case: --:--", 20, {
		Position = UDim2.fromOffset(10, 4),
		Size = UDim2.new(1, -20, 0, 26),
		TextXAlignment = Enum.TextXAlignment.Left,
	})
	s.whisperLabel = UI.Label(clockPanel, "🔍 Whispers: 2", 18, {
		Position = UDim2.fromOffset(10, 32),
		Size = UDim2.new(1, -20, 0, 26),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = UI.Colors.Gold,
	})

	-- bottom-left: last case-feed lines
	local logPanel = UI.Panel(gui, {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 12, 1, -12),
		Size = UDim2.fromOffset(420, 122),
		BackgroundColor3 = UI.Colors.Panel:Lerp(Color3.new(0, 0, 0), 0.25),
	})
	for i = 1, 3 do
		local lab = UI.Label(logPanel, "", 17, {
			Position = UDim2.fromOffset(10, 6 + (i - 1) * 38),
			Size = UDim2.new(1, -20, 0, 36),
			TextXAlignment = Enum.TextXAlignment.Left,
			TextColor3 = i == 1 and UI.Colors.Text or Color3.fromRGB(200, 195, 220),
			Font = UI.BodyFont,
		})
		lab.TextWrapped = true
		s.logLabels[i] = lab
	end

	-- bottom-right action buttons (manual stacking; visibility toggles)
	s.accuseBtn = UI.Button(gui, "✉️ Accuse", UI.Colors.Purple, function()
		tryAccuse(s)
	end, {
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -12, 1, -76),
		Size = UDim2.fromOffset(240, 52),
		TextSize = 20,
		Visible = false,
	})
	s.endTurnBtn = UI.Button(gui, "⏭ End Turn", UI.Colors.Blue, function()
		if s.stopped then
			return
		end
		s.ctx.send("endTurn", {})
	end, {
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -12, 1, -136),
		Size = UDim2.fromOffset(240, 52),
		TextSize = 20,
		Visible = false,
	})
	s.nbBtn = UI.Button(gui, "📓 Notebook (N)", UI.Colors.PanelLight, function()
		setNotebook(s, not s.nbOpen)
	end, {
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -12, 1, -12),
		Size = UDim2.fromOffset(240, 52),
		TextSize = 20,
	})

	-- notebook panel (right side)
	local nb = UI.Panel(gui, {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -12, 0.5, 0),
		Size = UDim2.fromOffset(420, 620),
		Visible = false,
	})
	nb.ZIndex = 25
	local nbsc = Instance.new("UISizeConstraint")
	nbsc.MaxSize = Vector2.new(440, 640)
	nbsc.Parent = nb
	s.nbPanel = nb
	UI.Label(nb, "📓 DETECTIVE NOTEBOOK", 24, {
		Position = UDim2.fromOffset(12, 8),
		Size = UDim2.new(1, -24, 0, 32),
		TextColor3 = UI.Colors.Gold,
	})
	UI.Label(nb, "Tap a card to mark it ⭐ interesting / ❌ ruled out (your notes only).", 16, {
		Position = UDim2.fromOffset(12, 42),
		Size = UDim2.new(1, -24, 0, 36),
		TextColor3 = UI.Colors.Muted,
		Font = UI.BodyFont,
	})
	local scroll = Instance.new("ScrollingFrame")
	scroll.Name = "NbScroll"
	scroll.Position = UDim2.fromOffset(12, 86)
	scroll.Size = UDim2.new(1, -24, 1, -98)
	scroll.BackgroundTransparency = 1
	scroll.BorderSizePixel = 0
	scroll.ScrollBarThickness = 6
	scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroll.CanvasSize = UDim2.fromScale(1, 0)
	scroll.Parent = nb
	s.nbScroll = scroll

	-- centre picker panel (rebuilt per picker type)
	local picker = UI.Panel(gui, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(640, 620),
		Visible = false,
	})
	picker.ZIndex = 30
	local psc = Instance.new("UISizeConstraint")
	psc.MaxSize = Vector2.new(660, 700)
	psc.Parent = picker
	s.picker = picker
	s.pickerTitle = UI.Label(picker, "", 26, {
		Position = UDim2.fromOffset(12, 8),
		Size = UDim2.new(1, -90, 0, 40),
		TextColor3 = UI.Colors.Gold,
	})
	s.pickerTimer = UI.Label(picker, "", 22, {
		Position = UDim2.fromOffset(12, 48),
		Size = UDim2.new(1, -24, 0, 28),
		TextColor3 = UI.Colors.Red,
	})
	s.pickerCloseBtn = UI.Button(picker, "Close", UI.Colors.Red, function()
		closePicker(s)
	end, {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -12, 0, 10),
		Size = UDim2.fromOffset(110, 44),
		TextSize = 18,
		Visible = false,
	})
	local pcontent = Instance.new("Frame")
	pcontent.Name = "PickerContent"
	pcontent.Position = UDim2.fromOffset(8, 84)
	pcontent.Size = UDim2.new(1, -16, 1, -96)
	pcontent.BackgroundTransparency = 1
	pcontent.BorderSizePixel = 0
	pcontent.Parent = picker
	s.pickerContent = pcontent

	-- small map (left side) — tap it, or press M, for the big map
	local miniW = 250
	local miniPanel = UI.Panel(gui, {
		Position = UDim2.fromOffset(12, 150),
		Size = UDim2.fromOffset(miniW + 16, math.floor(miniW / 1.315) + 46),
		BackgroundColor3 = UI.Colors.Panel:Lerp(Color3.new(0, 0, 0), 0.25),
	})
	UI.Label(miniPanel, "🗺️ MAP  ·  M = bigger", 16, {
		Position = UDim2.fromOffset(8, 4),
		Size = UDim2.new(1, -16, 0, 24),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = UI.Colors.Gold,
	})
	local miniHolder = Instance.new("Frame")
	miniHolder.BackgroundTransparency = 1
	miniHolder.Position = UDim2.fromOffset(8, 32)
	miniHolder.Size = UDim2.fromOffset(miniW, math.floor(miniW / 1.315))
	miniHolder.Parent = miniPanel
	s.miniPanel = miniPanel
	s.miniMap = buildMap(s, miniHolder, false)
	local miniHit = Instance.new("TextButton")
	miniHit.BackgroundTransparency = 1
	miniHit.Text = ""
	miniHit.Size = UDim2.fromScale(1, 1)
	miniHit.ZIndex = 20
	miniHit.Parent = miniPanel
	miniHit.Activated:Connect(function()
		setBigMap(s, not s.bigMapOpen)
	end)

	-- big map (centre)
	local bigW = 620
	local bigH = math.floor(bigW / 1.315)
	local bigPanel = UI.Panel(gui, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0.5, 20),
		Size = UDim2.fromOffset(bigW + 28, bigH + 96),
		Visible = false,
	})
	bigPanel.ZIndex = 26
	s.bigMapPanel = bigPanel
	UI.Label(bigPanel, "🗺️ MALLOW MANOR", 26, {
		Position = UDim2.fromOffset(14, 8),
		Size = UDim2.new(1, -140, 0, 36),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = UI.Colors.Gold,
	})
	UI.Button(bigPanel, "Close (M)", UI.Colors.Red, function()
		setBigMap(s, false)
	end, {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -12, 0, 8),
		Size = UDim2.fromOffset(120, 38),
		TextSize = 18,
	})
	local bigHolder = Instance.new("Frame")
	bigHolder.BackgroundTransparency = 1
	bigHolder.Position = UDim2.fromOffset(14, 52)
	bigHolder.Size = UDim2.fromOffset(bigW, bigH)
	bigHolder.Parent = bigPanel
	s.bigMap = buildMap(s, bigHolder, true)
	UI.Label(bigPanel, "● dot colours match the player bar  ·  gold ring = whose turn  ·  🌀 secret passage  ·  ✉️ accuse here  ·  🔍 clue", 15, {
		Position = UDim2.fromOffset(14, 56 + bigH),
		Size = UDim2.new(1, -28, 0, 30),
		Font = UI.BodyFont,
		TextColor3 = Color3.fromRGB(230, 225, 245),
	})

	-- keyboard: N = notebook, M = map, E = accuse attempt, Space = end turn (post phase)
	table.insert(
		s.conns,
		UserInputService.InputBegan:Connect(function(input, processed)
			if s.stopped then
				return
			end
			-- Space is normally "processed" (character jump), so it must be
			-- special-cased before the processed check; never steal it from
			-- a focused text box or an open picker.
			if input.KeyCode == Enum.KeyCode.Space then
				if not UserInputService:GetFocusedTextBox() and not (s.picker and s.picker.Visible) and s.turn == s.seat and s.phase == "post" then
					s.ctx.send("endTurn", {})
				end
				return
			end
			if processed then
				return
			end
			local k = input.KeyCode
			if k == Enum.KeyCode.N then
				setNotebook(s, not s.nbOpen)
			elseif k == Enum.KeyCode.M then
				setBigMap(s, not s.bigMapOpen)
			elseif k == Enum.KeyCode.E then
				tryAccuse(s)
			end
		end)
	)

	-- render loop: timers, picker clock, own-region polling
	task.spawn(function()
		local tick = 0
		while not s.stopped do
			tick += 1
			if s.timerPanel then
				local showTimer = s.deadline > 0 and s.phase ~= "intro" and s.phase ~= "between" and s.phase ~= "ended" and s.phase ~= "disprove" and s.phase ~= "accuse"
				s.timerPanel.Visible = showTimer == true
				if showTimer then
					local left = math.max(0, s.deadline - os.clock())
					local frac = math.clamp(left / math.max(s.total, 1), 0, 1)
					s.timerFill.Size = UDim2.fromScale(frac, 1)
					local c = UI.Colors.Green
					if frac < 0.3 then
						c = UI.Colors.Red
					elseif frac < 0.6 then
						c = UI.Colors.Yellow
					end
					s.timerFill.BackgroundColor3 = c
				end
			end
			if s.capDeadline > 0 and s.capLabel then
				s.capLabel.Text = "⏳ Case closes in " .. fmtTime(s.capDeadline - os.clock())
			end
			if s.whisperLabel then
				s.whisperLabel.Text = "🔍 Whispers left: " .. s.whispersLeft .. " / " .. s.maxWhispers
			end
			if s.pickerType and s.picker and s.picker.Visible then
				local left = math.max(0, s.pickerDeadline - os.clock())
				s.pickerTimer.Text = "⏰ " .. math.ceil(left) .. "s"
				if left <= 0 then
					closePicker(s)
				end
			end
			if tick % 2 == 0 then
				updateMap(s, s.miniMap)
				if s.bigMapOpen then
					updateMap(s, s.bigMap)
				end
			end
			if tick % 3 == 0 then
				local region = myRegion(s)
				if region ~= nil and region >= 0 and region ~= s.myRoom then
					s.myRoom = region
					s.seatRooms[s.seat] = region
					refreshChips(s)
					updateObjective(s)
				end
				local near = nearEnvelope(s)
				if near ~= s.nearEnvelope then
					s.nearEnvelope = near
					updateObjective(s)
				end
			end
			task.wait(0.1)
		end
	end)

	refreshChips(s)
	updateObjective(s)
	addFeed(s, "🔍 Case opened! Your hand is dealt — check your Notebook (N).")
end

-- ------------------------------------------------------------------ OnEvent
function C.OnEvent(msg, p)
	local s = S
	if not s or s.stopped then
		return
	end
	local UI = s.UI
	if type(p) ~= "table" then
		p = {}
	end

	if msg == "Setup" then
		if type(p.handSizes) == "table" then
			s.handSizes = p.handSizes
		end
		if type(p.maxWhispers) == "number" then
			s.maxWhispers = p.maxWhispers
			s.whispersLeft = p.maxWhispers
		end
		refreshChips(s)
	elseif msg == "Hand" then
		s.myHandSet = {}
		if type(p.cards) == "table" then
			for _, card in ipairs(p.cards) do
				if Rules.IsCard(card) then
					s.myHandSet[card] = true
					s.owner[card] = s.seat
					s.notSol[card] = true
					s.lacks[s.seat] = s.lacks[s.seat] or {}
					s.lacks[s.seat][card] = false
				end
			end
		end
		derive(s)
		if type(p.cards) == "table" then
			s.handSizes[s.seat] = #p.cards
		end
		refreshChips(s)
		if s.nbOpen then
			refreshNotebook(s)
		end
	elseif msg == "Toast" then
		if type(p.text) == "string" then
			UI.Toast(p.text)
			addFeed(s, p.text)
		end
	elseif msg == "Turn" then
		local prevPhase = s.phase
		s.turn = p.seat
		s.phase = p.phase or s.phase
		if type(p.time) == "number" then
			s.total = math.max(p.time, 0.1)
			s.deadline = os.clock() + p.time
		end
		if type(p.capLeft) == "number" and p.capLeft > 0 then
			s.capDeadline = os.clock() + p.capLeft
		end
		if p.phase == "suggest" and p.seat == s.seat and type(p.room) == "number" then
			s.suggestRoom = p.room
		end
		if s.pickerType == "suggest" and not (p.phase == "suggest" and p.seat == s.seat) then
			closePicker(s)
		end
		if
			s.pickerType == "accuse"
			and not (p.seat == s.seat and (p.phase == "move" or p.phase == "post"))
		then
			closePicker(s)
		end
		if p.seat == s.seat and p.phase == "move" and prevPhase ~= "move" then
			local sd = s.ctx.seats[s.seat]
			UI.Toast("🔍 Your turn — find a room!", sd and sd.color or UI.Colors.Green, 1.8)
			UI.Sound("pop", 0.4)
		end
		refreshChips(s)
		updateObjective(s)
	elseif msg == "PickSuggestion" then
		openSuggest(s, p)
	elseif msg == "Suggestion" then
		s.curTriple = { p.S, p.I, p.R }
		s.curSuggester = p.seat
		if s.pickerType == "suggest" then
			closePicker(s)
		end
		local text = "🔎 " .. seatName(s, p.seat) .. " suggests: " .. cardLabel(p.S or "?") .. " + " .. cardLabel(p.I or "?") .. " in " .. cardLabel(p.R or "?") .. "!"
		addFeed(s, text)
		if p.seat == s.seat then
			UI.Toast("Your suggestion is out! Waiting for disprovals…")
		end
		refreshChips(s)
		updateObjective(s)
	elseif msg == "Asking" then
		addFeed(s, "… asks " .. seatName(s, p.seat) .. " (suggested by " .. seatName(s, p.suggester) .. ")")
	elseif msg == "NoCard" then
		local seat = p.seat
		if type(seat) == "number" and s.curTriple then
			s.lacks[seat] = s.lacks[seat] or {}
			for _, card in ipairs(s.curTriple) do
				if s.owner[card] ~= seat then
					s.lacks[seat][card] = true
				end
			end
		end
		addFeed(s, seatName(s, seat) .. " has none of those!")
		derive(s)
		if s.nbOpen then
			refreshNotebook(s)
		end
	elseif msg == "ChooseShow" then
		openShow(s, p)
	elseif msg == "AutoShown" then
		s.awaitingShow = false
		if s.pickerType == "show" then
			closePicker(s)
		end
		addFeed(s, "You showed " .. cardLabel(p.card or "?") .. " to " .. seatName(s, p.to) .. ".")
		updateObjective(s)
	elseif msg == "WaitingShow" then
		s.info.Text = "⏳ Waiting for " .. seatName(s, p.seat) .. " to show a card to " .. seatName(s, p.to) .. "…"
	elseif msg == "Shown" then
		local card = p.card
		local from = p.from
		if Rules.IsCard(card) and type(from) == "number" then
			s.owner[card] = from
			s.notSol[card] = true
		end
		UI.Toast("👁 " .. seatName(s, from) .. " showed you: " .. cardLabel(card or "?"), UI.Colors.Blue, 3)
		UI.Sound("pop", 0.4)
		addFeed(s, seatName(s, from) .. " showed you " .. cardLabel(card or "?") .. ".")
		derive(s)
		if s.nbOpen then
			refreshNotebook(s)
		end
	elseif msg == "ShowedCard" then
		addFeed(s, seatName(s, p.from) .. " showed a card to " .. seatName(s, p.to) .. ".")
		-- observed show (neither side is me): `from` holds one of the triple
		if type(p.from) == "number" and p.from ~= s.seat and p.to ~= s.seat and s.curTriple then
			local cards = {}
			for _, c in ipairs(s.curTriple) do
				if Rules.IsCard(c) then
					table.insert(cards, c)
				end
			end
			if #cards > 0 then
				table.insert(s.constraints, { seat = p.from, cards = cards })
				derive(s)
				if s.nbOpen then
					refreshNotebook(s)
				end
			end
		end
	elseif msg == "NoneDisproved" then
		local text = "😮 Nobody could disprove " .. seatName(s, p.seat) .. ": " .. cardLabel(p.S or "?") .. " + " .. cardLabel(p.I or "?") .. " in " .. cardLabel(p.R or "?") .. "!"
		addFeed(s, text)
		UI.Toast(text, UI.Colors.Purple, 3)
	elseif msg == "SeatRoom" then
		if type(p.seat) == "number" then
			s.seatRooms[p.seat] = p.room
			if p.seat == s.seat and type(p.room) == "number" and p.room >= 0 then
				s.myRoom = p.room
			end
			refreshChips(s)
			updateObjective(s)
		end
	elseif msg == "ClueSpawn" then
		if typeof(p.pos) == "Vector3" then
			s.clueRel = s.ctx.origin:Inverse() * p.pos
		end
		UI.Toast("🔍 A CLUE sparkle appeared in the " .. roomName(p.room) .. "! Race for a Whisper!", UI.Colors.Gold, 3)
		UI.Sound("coin", 0.4)
		addFeed(s, "🔍 Clue sparkle in the " .. roomName(p.room) .. "!")
	elseif msg == "Whisper" then
		local card = p.card
		if Rules.IsCard(card) then
			s.notSol[card] = true
		end
		if type(p.left) == "number" then
			s.whispersLeft = p.left
		end
		UI.Toast("🔍 Whisper: " .. cardLabel(card or "?") .. " is NOT in the envelope!", UI.Colors.Purple, 3.5)
		UI.Sound("coin", 0.5)
		addFeed(s, "🔍 Whisper: " .. cardLabel(card or "?") .. " is not in the envelope.")
		derive(s)
		if s.nbOpen then
			refreshNotebook(s)
		end
	elseif msg == "ClueGrabbed" then
		s.clueRel = nil
		if p.seat == s.seat and type(p.left) == "number" then
			s.whispersLeft = p.left
		end
		addFeed(s, "🔍 " .. seatName(s, p.seat) .. " grabbed a clue sparkle!")
	elseif msg == "Passage" then
		addFeed(s, "🌀 " .. seatName(s, p.seat) .. " used a secret passage!")
		if p.seat == s.seat then
			UI.Toast("🌀 Whoosh! Secret passage to the " .. roomName(p.to) .. "!", UI.Colors.Purple, 2)
			UI.Sound("swoosh", 0.5)
		end
	elseif msg == "Lightning" then
		if s.flash then
			s.flash.BackgroundTransparency = 0.88
			TweenService:Create(s.flash, TweenInfo.new(0.6), { BackgroundTransparency = 1 }):Play()
		end
	elseif msg == "OpenAccuse" then
		openAccuse(s)
	elseif msg == "AccuseStart" then
		s.lastAccuse = { seat = p.seat, S = p.S, I = p.I, R = p.R }
		if p.seat == s.seat and s.pickerType == "accuse" then
			closePicker(s)
		end
		local text = "✉️ " .. seatName(s, p.seat) .. " ACCUSES: " .. cardLabel(p.S or "?") .. " · " .. cardLabel(p.I or "?") .. " · " .. cardLabel(p.R or "?")
		addFeed(s, text)
		UI.Banner(text, UI.Colors.Gold, 2.2)
		UI.Sound("pop", 0.5)
		updateObjective(s)
	elseif msg == "AccuseResult" then
		local acc = s.lastAccuse
		local tripleText = ""
		if acc and acc.seat == p.seat then
			tripleText = " (" .. cardLabel(acc.S or "?") .. " · " .. cardLabel(acc.I or "?") .. " · " .. cardLabel(acc.R or "?") .. ")"
			if p.correct == false then
				table.insert(s.wrongTriples, { acc.S, acc.I, acc.R })
			end
		end
		if p.correct then
			if p.seat == s.seat then
				UI.Banner("🎉 YOU SOLVED IT!", UI.Colors.Gold, 2.5)
				UI.Confetti(120)
			else
				UI.Banner("🎉 CASE SOLVED!", UI.Colors.Gold, 2.2)
			end
			addFeed(s, "🎉 " .. seatName(s, p.seat) .. " solved the case!" .. tripleText)
		else
			s.eliminated[p.seat] = true
			if p.seat == s.seat then
				UI.Banner("❌ WRONG! You're out!", UI.Colors.Red, 2.5)
			else
				UI.Banner("❌ WRONG!", UI.Colors.Red, 1.8)
			end
			UI.Sound("bad", 0.5)
			addFeed(s, "❌ " .. seatName(s, p.seat) .. " accused wrong" .. tripleText .. " and is OUT!")
		end
		derive(s)
		refreshChips(s)
		updateObjective(s)
		if s.nbOpen then
			refreshNotebook(s)
		end
	elseif msg == "Reveal" then
		s.solution = { S = p.S, I = p.I, R = p.R }
		s.clueRel = nil
		s.awaitingShow = false
		closePicker(s)
		local solText = cardLabel(p.S or "?") .. " · " .. cardLabel(p.I or "?") .. " · " .. cardLabel(p.R or "?")
		local reasonText = ""
		if p.reason == "time" then
			reasonText = "⏰ Time's up — case closed on points!"
		elseif p.reason == "allwrong" then
			reasonText = "😵 Everybody accused wrong!"
		end
		if type(p.winner) == "number" and p.winner > 0 then
			if p.winner == s.seat then
				UI.Banner("🏆 YOU WIN THE CASE!", UI.Colors.Gold, 3)
				UI.Confetti(160)
				UI.Sound("win", 0.6)
			else
				UI.Banner("🏆 " .. seatName(s, p.winner) .. " SOLVED IT!", UI.Colors.Gold, 3)
			end
		else
			UI.Banner("CASE CLOSED", UI.Colors.Gold, 2.5)
		end
		addFeed(s, "✉️ The envelope held: " .. solText .. ". " .. reasonText)
		setNotebook(s, true)
		refreshChips(s)
		updateObjective(s)
	end
	-- CharacterRespawned and anything else: intentionally ignored.
end

function C.Stop()
	local s = S
	if not s then
		return
	end
	S = nil
	s.stopped = true
	for _, conn in ipairs(s.conns) do
		conn:Disconnect()
	end
	s.conns = {}
	if s.gui then
		s.gui:Destroy()
	end
	UserInputService.MouseBehavior = Enum.MouseBehavior.Default
	local cam = workspace.CurrentCamera
	cam.CameraType = Enum.CameraType.Custom
	local char = localPlayer.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if hum then
		cam.CameraSubject = hum
	end
end

return C
