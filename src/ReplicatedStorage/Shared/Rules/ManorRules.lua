-- Mystery at Mallow Manor — shared data + pure logic (no Instances).
-- 100% original cast, items and rooms. Used by the server (dealing, bots,
-- pathing) and by the client (notebook, pickers, "which room am I in").
--
-- Cards are plain strings: "S1".."S6" (suspects), "I1".."I6" (items),
-- "R1".."R9" (rooms) — RemoteEvent-safe and easy to validate.

local Rules = {}

Rules.SUSPECTS = {
	{
		name = "Duke Ivory",
		title = "Jazz Pianist",
		emoji = "🎹",
		color = Color3.fromRGB(70, 110, 235),
		bio = "Smooth as a B-flat. Hums when nervous.",
		quips = { "I was improvising, darling!", "That's a minor accusation.", "Ba-dum-tss... wait, no." },
	},
	{
		name = "Rhonda 'Crash' Kowalski",
		title = "Retired Stunt Double",
		emoji = "🏍️",
		color = Color3.fromRGB(245, 140, 40),
		bio = "Has fallen off 400 buildings. On purpose.",
		quips = { "I do my OWN stunts. Not crimes.", "I was mid-cartwheel!", "Somebody call my agent!" },
	},
	{
		name = "Dr. Fern Thistlewood",
		title = "Botanist",
		emoji = "🌱",
		color = Color3.fromRGB(60, 185, 95),
		bio = "Talks to plants. The plants talk back.",
		quips = { "My ferns will vouch for me!", "Leaf me alone!", "I was repotting, honest." },
	},
	{
		name = "Baroness Bubbles von Fizz",
		title = "Soda Heiress",
		emoji = "🫧",
		color = Color3.fromRGB(240, 110, 195),
		bio = "Owns 12 yachts. Has never opened a door herself.",
		quips = { "How POSITIVELY rude!", "Do you know who I am?!", "My lawyer is a goose. A rich goose." },
	},
	{
		name = "Chef Gaston Gravy",
		title = "Disgraced Pastry Chef",
		emoji = "🥐",
		color = Color3.fromRGB(165, 105, 60),
		bio = "Banned from three bake-offs for 'excessive flair'.",
		quips = { "Sacré bleu! I was whisking!", "My soufflé has an alibi!", "Zis is a half-baked theory!" },
	},
	{
		name = "Pip Spooksworth",
		title = "Ghost-Hunting Streamer",
		emoji = "📸",
		color = Color3.fromRGB(40, 205, 215),
		bio = "Live 24/7. Has never once seen a ghost.",
		quips = { "Hit that like button, detective!", "Chat says I'm innocent!", "Is this... CONTENT?!" },
	},
}

Rules.ITEMS = {
	{ name = "Rubber Chicken", emoji = "🐔", color = Color3.fromRGB(250, 210, 50) },
	{ name = "Frozen Baguette", emoji = "🥖", color = Color3.fromRGB(215, 170, 100) },
	{ name = "Haunted Ukulele", emoji = "🪕", color = Color3.fromRGB(160, 100, 60) },
	{ name = "Giant Teaspoon", emoji = "🥄", color = Color3.fromRGB(200, 205, 215) },
	{ name = "Cursed Snow Globe", emoji = "🔮", color = Color3.fromRGB(150, 200, 255) },
	{ name = "Squeaky Mallet", emoji = "🔨", color = Color3.fromRGB(230, 60, 70) },
}

-- Manor layout (arena-relative studs, floor top at Y = 0).
-- rect = {x0, x1, z0, z1}; door = which wall opens onto the hallway.
Rules.ROOMS = {
	{ name = "Gloomhouse", emoji = "🌿", color = Color3.fromRGB(70, 120, 70), rect = { -129, -64.5, -98, -42 }, door = "S" },
	{ name = "Whispering Library", emoji = "📚", color = Color3.fromRGB(110, 70, 45), rect = { -64.5, 0, -98, -42 }, door = "S" },
	{ name = "Portrait Gallery", emoji = "🖼️", color = Color3.fromRGB(120, 40, 60), rect = { 0, 64.5, -98, -42 }, door = "S" },
	{ name = "Stargazer Observatory", emoji = "🔭", color = Color3.fromRGB(40, 50, 110), rect = { 64.5, 129, -98, -42 }, door = "S" },
	{ name = "Pudding Kitchen", emoji = "🍮", color = Color3.fromRGB(190, 170, 120), rect = { -129, -79, -26, 26 }, door = "E" },
	{ name = "Velvet Music Room", emoji = "🎻", color = Color3.fromRGB(100, 30, 90), rect = { 79, 129, -26, 26 }, door = "W" },
	{ name = "Cobweb Cellar", emoji = "🕸️", color = Color3.fromRGB(70, 65, 70), rect = { -129, -43, 42, 98 }, door = "N" },
	{ name = "Moonlit Ballroom", emoji = "🌙", color = Color3.fromRGB(60, 60, 120), rect = { -43, 43, 42, 98 }, door = "N" },
	{ name = "Trophy Den", emoji = "🏆", color = Color3.fromRGB(120, 85, 30), rect = { 43, 129, 42, 98 }, door = "N" },
}
Rules.GRAND_HALL = { name = "Grand Hall", emoji = "🏛️", rect = { -50, 50, -26, 26 } }
Rules.GH_INDEX = 10
Rules.FOOTPRINT = { -129.5, 129.5, -98.5, 98.5 }
Rules.WALL_H = 16
Rules.DOOR_W = 10

-- Secret passages between opposite corner rooms.
Rules.PASSAGES = { [1] = 9, [9] = 1, [4] = 7, [7] = 4 }

-- Envelope pedestal in the Grand Hall (relative position of the envelope).
Rules.ENVELOPE = Vector3.new(0, 4.6, 0)

local HALL_N, HALL_S, HALL_W, HALL_E = -34, 34, -64.5, 64.5
local CORNERS = {
	Vector3.new(HALL_W, 0, HALL_N),
	Vector3.new(HALL_E, 0, HALL_N),
	Vector3.new(HALL_W, 0, HALL_S),
	Vector3.new(HALL_E, 0, HALL_S),
}

---------------------------------------------------------------------------
-- Cards
---------------------------------------------------------------------------
Rules.CATS = { "S", "I", "R" }
Rules.CAT_NAMES = { S = "Suspect", I = "Item", R = "Room" }
Rules.CARDS_BY_CAT = { S = {}, I = {}, R = {} }
Rules.ALL_CARDS = {}
for i = 1, #Rules.SUSPECTS do
	table.insert(Rules.CARDS_BY_CAT.S, "S" .. i)
end
for i = 1, #Rules.ITEMS do
	table.insert(Rules.CARDS_BY_CAT.I, "I" .. i)
end
for i = 1, #Rules.ROOMS do
	table.insert(Rules.CARDS_BY_CAT.R, "R" .. i)
end
for _, cat in ipairs(Rules.CATS) do
	for _, c in ipairs(Rules.CARDS_BY_CAT[cat]) do
		table.insert(Rules.ALL_CARDS, c)
	end
end
local IS_CARD = {}
for _, c in ipairs(Rules.ALL_CARDS) do
	IS_CARD[c] = true
end

function Rules.IsCard(c: any): boolean
	return type(c) == "string" and IS_CARD[c] == true
end

function Rules.Cat(c: string): string
	return string.sub(c, 1, 1)
end

function Rules.Idx(c: string): number
	return tonumber(string.sub(c, 2)) or 0
end

function Rules.RoomCard(roomIndex: number): string
	return "R" .. roomIndex
end

function Rules.Info(c: string)
	local cat, i = Rules.Cat(c), Rules.Idx(c)
	if cat == "S" then
		return Rules.SUSPECTS[i]
	elseif cat == "I" then
		return Rules.ITEMS[i]
	end
	return Rules.ROOMS[i]
end

function Rules.CardName(c: string): string
	local info = Rules.IsCard(c) and Rules.Info(c)
	return info and info.name or "?"
end

function Rules.CardEmoji(c: string): string
	local info = Rules.IsCard(c) and Rules.Info(c)
	return info and info.emoji or "❔"
end

function Rules.CardColor(c: string): Color3
	local info = Rules.IsCard(c) and Rules.Info(c)
	return info and info.color or Color3.fromRGB(120, 120, 120)
end

function Rules.RegionName(r: number): string
	if r == Rules.GH_INDEX then
		return Rules.GRAND_HALL.name
	elseif Rules.ROOMS[r] then
		return Rules.ROOMS[r].name
	end
	return "Hallway"
end

-- Picks the secret solution and deals everything else round-robin.
-- Returns solution {S=,I=,R=} and hands (array per seat).
function Rules.Deal(rng: Random, numSeats: number)
	local solution = {}
	local rest = {}
	for _, cat in ipairs(Rules.CATS) do
		local list = Rules.CARDS_BY_CAT[cat]
		local pick = list[rng:NextInteger(1, #list)]
		solution[cat] = pick
		for _, c in ipairs(list) do
			if c ~= pick then
				table.insert(rest, c)
			end
		end
	end
	for i = #rest, 2, -1 do
		local j = rng:NextInteger(1, i)
		rest[i], rest[j] = rest[j], rest[i]
	end
	local hands = {}
	for s = 1, numSeats do
		hands[s] = {}
	end
	for k, c in ipairs(rest) do
		table.insert(hands[((k - 1) % numSeats) + 1], c)
	end
	return solution, hands
end

---------------------------------------------------------------------------
-- Geometry / navigation (relative coordinates, Y ignored)
---------------------------------------------------------------------------
local function inRect(rect, x: number, z: number, inset: number): boolean
	return x >= rect[1] + inset and x <= rect[2] - inset and z >= rect[3] + inset and z <= rect[4] - inset
end

-- 1..9 = room, 10 = Grand Hall, 0 = hallway, -1 = outside the manor
function Rules.RegionAt(x: number, z: number): number
	for i, r in ipairs(Rules.ROOMS) do
		if inRect(r.rect, x, z, 1.5) then
			return i
		end
	end
	if inRect(Rules.GRAND_HALL.rect, x, z, 1.5) then
		return Rules.GH_INDEX
	end
	local f = Rules.FOOTPRINT
	if x >= f[1] and x <= f[2] and z >= f[3] and z <= f[4] then
		return 0
	end
	return -1
end

function Rules.RegionRect(r: number)
	if r == Rules.GH_INDEX then
		return Rules.GRAND_HALL.rect
	end
	return Rules.ROOMS[r] and Rules.ROOMS[r].rect
end

function Rules.RegionCenter(r: number): Vector3
	local rect = Rules.RegionRect(r)
	if not rect then
		return Vector3.zero
	end
	return Vector3.new((rect[1] + rect[2]) / 2, 0, (rect[3] + rect[4]) / 2)
end

local function clamp(v: number, a: number, b: number): number
	return math.max(a, math.min(b, v))
end

local function flat(a: Vector3, b: Vector3): number
	return Vector3.new(a.X - b.X, 0, a.Z - b.Z).Magnitude
end

-- Nearest point on the hallway ring/strips.
function Rules.HallProject(p: Vector3): Vector3
	local cands = {
		Vector3.new(clamp(p.X, -124, 124), 0, HALL_N),
		Vector3.new(clamp(p.X, -124, 124), 0, HALL_S),
		Vector3.new(HALL_W, 0, clamp(p.Z, HALL_N, HALL_S)),
		Vector3.new(HALL_E, 0, clamp(p.Z, HALL_N, HALL_S)),
	}
	local best, bestD = cands[1], math.huge
	for _, c in ipairs(cands) do
		local d = flat(c, p)
		if d < bestD then
			best, bestD = c, d
		end
	end
	return best
end

-- Doors: {pos = on the wall, inside = a few studs in, hall = on the hallway line}
local function makeDoor(side: string, rect)
	local x0, x1, z0, z1 = rect[1], rect[2], rect[3], rect[4]
	local cx, cz = (x0 + x1) / 2, (z0 + z1) / 2
	local pos, inward
	if side == "S" then
		pos, inward = Vector3.new(cx, 0, z1), Vector3.new(0, 0, -1)
	elseif side == "N" then
		pos, inward = Vector3.new(cx, 0, z0), Vector3.new(0, 0, 1)
	elseif side == "E" then
		pos, inward = Vector3.new(x1, 0, cz), Vector3.new(-1, 0, 0)
	else
		pos, inward = Vector3.new(x0, 0, cz), Vector3.new(1, 0, 0)
	end
	return {
		side = side,
		pos = pos,
		inside = pos + inward * 5,
		hall = Rules.HallProject(pos - inward * 4),
	}
end

Rules.DOORS = {}
for i, r in ipairs(Rules.ROOMS) do
	Rules.DOORS[i] = { makeDoor(r.door, r.rect) }
end
Rules.DOORS[Rules.GH_INDEX] = {
	makeDoor("N", Rules.GRAND_HALL.rect),
	makeDoor("S", Rules.GRAND_HALL.rect),
	makeDoor("W", Rules.GRAND_HALL.rect),
	makeDoor("E", Rules.GRAND_HALL.rect),
}

-- Secret passage pad (corner rooms only), relative position.
function Rules.PassagePad(r: number): Vector3?
	if not Rules.PASSAGES[r] then
		return nil
	end
	local rect = Rules.ROOMS[r].rect
	local cx, cz = (rect[1] + rect[2]) / 2, (rect[3] + rect[4]) / 2
	local x = cx < 0 and rect[1] + 6 or rect[2] - 6
	local z = cz < 0 and rect[3] + 6 or rect[4] - 6
	return Vector3.new(x, 0, z)
end

local function strips(p: Vector3)
	local s = {}
	if math.abs(p.Z - HALL_N) < 0.6 then
		s.N = true
	end
	if math.abs(p.Z - HALL_S) < 0.6 then
		s.S = true
	end
	if math.abs(p.X - HALL_W) < 0.6 and p.Z >= HALL_N - 0.6 and p.Z <= HALL_S + 0.6 then
		s.W = true
	end
	if math.abs(p.X - HALL_E) < 0.6 and p.Z >= HALL_N - 0.6 and p.Z <= HALL_S + 0.6 then
		s.E = true
	end
	return s
end

-- Intermediate corner waypoints to get from hall point a to hall point b.
function Rules.HallRoute(a: Vector3, b: Vector3): { Vector3 }
	local nodes = { a, b, CORNERS[1], CORNERS[2], CORNERS[3], CORNERS[4] }
	local ss = {}
	for i, p in ipairs(nodes) do
		ss[i] = strips(p)
	end
	local function linked(i: number, j: number): boolean
		for k in pairs(ss[i]) do
			if ss[j][k] then
				return true
			end
		end
		return false
	end
	local dist, prev, done = { [1] = 0 }, {}, {}
	for _ = 1, #nodes do
		local u, best = nil, math.huge
		for i = 1, #nodes do
			if not done[i] and dist[i] and dist[i] < best then
				u, best = i, dist[i]
			end
		end
		if not u then
			break
		end
		done[u] = true
		for v = 1, #nodes do
			if not done[v] and linked(u, v) then
				local nd = best + flat(nodes[u], nodes[v])
				if not dist[v] or nd < dist[v] then
					dist[v] = nd
					prev[v] = u
				end
			end
		end
	end
	if not dist[2] then
		return {}
	end
	local out = {}
	local cur = prev[2]
	while cur and cur ~= 1 do
		table.insert(out, 1, nodes[cur])
		cur = prev[cur]
	end
	return out
end

local function nearestDoor(r: number, ref: Vector3)
	local best, bestD = nil, math.huge
	for _, d in ipairs(Rules.DOORS[r] or {}) do
		local dd = flat(d.hall, ref)
		if dd < bestD then
			best, bestD = d, dd
		end
	end
	return best
end

-- Waypoints (relative, Y = 0) to walk from `from` to `to` through doors/hallways.
function Rules.PlanPath(from: Vector3, to: Vector3): { Vector3 }
	local fr = Rules.RegionAt(from.X, from.Z)
	local tr = Rules.RegionAt(to.X, to.Z)
	if fr >= 1 and fr == tr then
		return { to }
	end
	local pts = {}
	local startHall
	if fr >= 1 then
		local d = nearestDoor(fr, to)
		table.insert(pts, d.inside)
		table.insert(pts, d.hall)
		startHall = d.hall
	else
		startHall = Rules.HallProject(from)
		table.insert(pts, startHall)
	end
	local endHall, tail
	if tr >= 1 then
		local d = nearestDoor(tr, startHall)
		endHall = d.hall
		tail = { d.hall, d.inside, to }
	else
		endHall = Rules.HallProject(to)
		tail = { endHall, to }
	end
	for _, p in ipairs(Rules.HallRoute(startHall, endHall)) do
		table.insert(pts, p)
	end
	for _, p in ipairs(tail) do
		table.insert(pts, p)
	end
	return pts
end

---------------------------------------------------------------------------
-- Deduction brain. One per seat on the server: plays for bots / AFK humans
-- and measures "how much has this seat narrowed down" for time-cap ranking.
-- It is fed ONLY information that seat legitimately observed.
---------------------------------------------------------------------------
local Brain = {}
Brain.__index = Brain
Rules.Brain = Brain

function Brain.new(seat: number, numSeats: number, hand: { string }, handSizes: { number })
	local self = setmetatable({}, Brain)
	self.seat = seat
	self.n = numSeats
	self.handSizes = table.clone(handSizes)
	self.owner = {} -- card -> seat known to hold it
	self.lacks = {} -- [seat][card] = true when that seat surely doesn't hold it
	for s = 1, numSeats do
		self.lacks[s] = {}
	end
	self.notSol = {} -- card -> true: definitely not in the envelope
	self.isSol = {} -- card -> true: definitely in the envelope
	self.constraints = {} -- {seat=, cards={...}}: seat holds at least one of these
	self.wrong = {} -- failed accusations (triples)
	self.shownTo = {} -- [seat][card] = true: cards I already showed that seat
	local mine = {}
	for _, c in ipairs(hand) do
		mine[c] = true
	end
	for _, c in ipairs(Rules.ALL_CARDS) do
		if mine[c] then
			self:_setOwner(c, seat)
		else
			self.lacks[seat][c] = true
		end
	end
	self:_propagate()
	return self
end

function Brain:_setOwner(card: string, s: number): boolean
	if self.owner[card] ~= nil then
		return false
	end
	self.owner[card] = s
	self.notSol[card] = true
	for o = 1, self.n do
		if o ~= s then
			self.lacks[o][card] = true
		end
	end
	return true
end

function Brain:_markSol(card: string)
	self.isSol[card] = true
	for s = 1, self.n do
		self.lacks[s][card] = true
	end
	for _, o in ipairs(Rules.CARDS_BY_CAT[Rules.Cat(card)]) do
		if o ~= card then
			self.notSol[o] = true
		end
	end
end

function Brain:_propagate()
	local changed = true
	local guard = 0
	while changed and guard < 60 do
		changed = false
		guard += 1

		-- "seat X holds one of these" constraints
		local keep = {}
		for _, con in ipairs(self.constraints) do
			local satisfied = false
			local remaining = {}
			for _, c in ipairs(con.cards) do
				if self.owner[c] == con.seat then
					satisfied = true
					break
				end
				if not self.lacks[con.seat][c] then
					table.insert(remaining, c)
				end
			end
			if not satisfied then
				if #remaining == 1 then
					if self:_setOwner(remaining[1], con.seat) then
						changed = true
					end
				elseif #remaining > 1 then
					con.cards = remaining
					table.insert(keep, con)
				end
			end
		end
		self.constraints = keep

		-- seats whose whole hand is known hold nothing else
		local counts = {}
		for _, o in pairs(self.owner) do
			counts[o] = (counts[o] or 0) + 1
		end
		for s = 1, self.n do
			if (counts[s] or 0) >= (self.handSizes[s] or 0) then
				for _, c in ipairs(Rules.ALL_CARDS) do
					if self.owner[c] ~= s and not self.lacks[s][c] then
						self.lacks[s][c] = true
						changed = true
					end
				end
			end
		end

		-- nobody can hold it -> envelope; known non-solution with one possible holder -> that holder
		for _, c in ipairs(Rules.ALL_CARDS) do
			if self.owner[c] == nil then
				local possible = nil
				local count = 0
				for s = 1, self.n do
					if not self.lacks[s][c] then
						count += 1
						possible = s
					end
				end
				if count == 0 then
					if not self.isSol[c] and not self.notSol[c] then
						self:_markSol(c)
						changed = true
					end
				elseif count == 1 and self.notSol[c] and possible then
					if self:_setOwner(c, possible) then
						changed = true
					end
				end
			end
		end

		-- only one candidate left in a category -> envelope
		for _, cat in ipairs(Rules.CATS) do
			local cands = {}
			for _, c in ipairs(Rules.CARDS_BY_CAT[cat]) do
				if not self.notSol[c] then
					table.insert(cands, c)
				end
			end
			if #cands == 1 and not self.isSol[cands[1]] then
				self:_markSol(cands[1])
				changed = true
			end
		end

		-- a failed accusation with two confirmed parts clears the third
		for _, acc in ipairs(self.wrong) do
			local solCount, other = 0, nil
			for _, c in ipairs(acc) do
				if self.isSol[c] then
					solCount += 1
				else
					other = c
				end
			end
			if solCount == 2 and other and not self.notSol[other] then
				self.notSol[other] = true
				changed = true
			end
		end
	end
end

-- I suggested and `from` showed me `card`.
function Brain:SawCard(card: string, from: number)
	if self.owner[card] == nil then
		self:_setOwner(card, from)
	end
	self:_propagate()
end

-- Seat s had none of the three.
function Brain:NoCard(s: number, triple: { string })
	for _, c in ipairs(triple) do
		if self.owner[c] ~= s then
			self.lacks[s][c] = true
		end
	end
	self:_propagate()
end

-- Seat s showed someone else one of the three (I didn't see which).
function Brain:SomeoneShowed(s: number, triple: { string })
	if s == self.seat then
		return
	end
	table.insert(self.constraints, { seat = s, cards = table.clone(triple) })
	self:_propagate()
end

-- A Clue Hunt whisper: card is not in the envelope.
function Brain:Whisper(card: string)
	self.notSol[card] = true
	self:_propagate()
end

function Brain:WrongAccusation(triple: { string })
	table.insert(self.wrong, table.clone(triple))
	self:_propagate()
end

function Brain:RecordShown(to: number, card: string)
	self.shownTo[to] = self.shownTo[to] or {}
	self.shownTo[to][card] = true
end

function Brain:Candidates(cat: string): { string }
	local out = {}
	for _, c in ipairs(Rules.CARDS_BY_CAT[cat]) do
		if self.isSol[c] then
			return { c }
		end
		if not self.notSol[c] then
			table.insert(out, c)
		end
	end
	return out
end

function Brain:Solved(cat: string): string?
	local c = self:Candidates(cat)
	if #c == 1 then
		return c[1]
	end
	return nil
end

function Brain:Ready(): boolean
	return self:Solved("S") ~= nil and self:Solved("I") ~= nil and self:Solved("R") ~= nil
end

function Brain:CandidateProduct(): number
	local p = 1
	for _, cat in ipairs(Rules.CATS) do
		p *= math.max(1, #self:Candidates(cat))
	end
	return p
end

-- Higher = closer to cracking the case.
function Brain:Score(): number
	local score = 0
	for _, cat in ipairs(Rules.CATS) do
		if self:Solved(cat) then
			score += 100
		end
	end
	for _ in pairs(self.notSol) do
		score += 1
	end
	return score
end

function Brain:Guess(rng: Random)
	local out = {}
	for _, cat in ipairs(Rules.CATS) do
		local c = self:Candidates(cat)
		if #c == 0 then
			c = Rules.CARDS_BY_CAT[cat]
		end
		out[cat] = c[rng:NextInteger(1, #c)]
	end
	return out
end

function Brain:_pick(rng: Random, cat: string): string
	local solved = self:Solved(cat)
	if solved then
		-- Name one of my own cards so the answers teach me about other categories.
		local own = {}
		for _, c in ipairs(Rules.CARDS_BY_CAT[cat]) do
			if self.owner[c] == self.seat then
				table.insert(own, c)
			end
		end
		if #own > 0 and rng:NextNumber() < 0.75 then
			return own[rng:NextInteger(1, #own)]
		end
		return solved
	end
	local cands = self:Candidates(cat)
	if #cands == 0 then
		cands = Rules.CARDS_BY_CAT[cat]
	end
	return cands[rng:NextInteger(1, #cands)]
end

function Brain:ChooseSuggestion(rng: Random): (string, string)
	return self:_pick(rng, "S"), self:_pick(rng, "I")
end

-- Which room to head for next (index 1..9), avoiding `exclude`.
function Brain:ChooseRoom(rng: Random, exclude: number?): number
	local list = {}
	if not self:Solved("R") then
		for _, c in ipairs(self:Candidates("R")) do
			local i = Rules.Idx(c)
			if i ~= exclude then
				table.insert(list, i)
			end
		end
	else
		for _, c in ipairs(Rules.CARDS_BY_CAT.R) do
			local i = Rules.Idx(c)
			if i ~= exclude and (self.owner[c] == self.seat or self.isSol[c]) then
				table.insert(list, i)
			end
		end
	end
	if #list == 0 then
		for i = 1, #Rules.ROOMS do
			if i ~= exclude then
				table.insert(list, i)
			end
		end
	end
	return list[rng:NextInteger(1, #list)]
end

function Brain:IsUsefulRoom(r: number): boolean
	local c = Rules.RoomCard(r)
	if self:Solved("R") then
		return self.owner[c] == self.seat or self.isSol[c] == true
	end
	return not self.notSol[c]
end

-- Which matching card to reveal to `to`: reuse one they've already seen.
function Brain:ChooseShow(rng: Random, to: number, matches: { string }): string
	local seen = self.shownTo[to]
	if seen then
		for _, c in ipairs(matches) do
			if seen[c] then
				return c
			end
		end
	end
	local c = matches[rng:NextInteger(1, #matches)]
	self:RecordShown(to, c)
	return c
end

return Rules
