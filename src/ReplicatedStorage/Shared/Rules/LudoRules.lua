-- Dash Home (race board game) — pure board / move logic. No Instances.
--
-- Pawn position encoding for a seat:
--   -1        in base
--   0..50     on the 52-square ring, relative to the seat's own start square
--   51..56    on the seat's private home lane (6 squares, safe)
--   57        HOME (finished)
-- Ring squares are numbered 0..51 clockwise ("absolute"). Seat s starts at
-- absolute square (s-1)*13. Star squares + start squares are safe.
--
-- Geometry is a 15x15 cell grid: (col,row), col right, row down, centre (7,7).

local R = {}

R.TRACK_LEN = 52
R.LAST_TRACK_POS = 50
R.LANE_FIRST = 51
R.FINISH = 57
R.START_SPACING = 13

R.SAFE = {
	[0] = true, [13] = true, [26] = true, [39] = true, -- start squares
	[8] = true, [21] = true, [34] = true, [47] = true, -- star squares
}

-- {startCol, startRow, dCol, dRow, count}  — clockwise, 52 cells total
local SEGMENTS = {
	{ 1, 6, 1, 0, 5 },
	{ 6, 5, 0, -1, 6 },
	{ 7, 0, 1, 0, 2 },
	{ 8, 1, 0, 1, 5 },
	{ 9, 6, 1, 0, 6 },
	{ 14, 7, 0, 1, 2 },
	{ 13, 8, -1, 0, 5 },
	{ 8, 9, 0, 1, 6 },
	{ 7, 14, -1, 0, 2 },
	{ 6, 13, 0, -1, 5 },
	{ 5, 8, -1, 0, 6 },
	{ 0, 7, 0, -1, 2 },
}

R.TrackCells = {} -- index abs+1 -> {col,row}
for _, seg in ipairs(SEGMENTS) do
	for k = 0, seg[5] - 1 do
		table.insert(R.TrackCells, { seg[1] + seg[3] * k, seg[2] + seg[4] * k })
	end
end
assert(#R.TrackCells == 52, "Dash Home track must have 52 squares")

-- rotate a grid point 90 degrees clockwise k times about the board centre
local function rotate(c: number, r: number, k: number)
	for _ = 1, k do
		c, r = 14 - r, c
	end
	return c, r
end
R.Rotate = rotate

local BASE_SLOTS = { { 1.5, 1.5 }, { 3.5, 1.5 }, { 1.5, 3.5 }, { 3.5, 3.5 } }

function R.StartIndex(seat: number): number
	return ((seat - 1) * R.START_SPACING) % R.TRACK_LEN
end

-- absolute ring index, or nil when the pawn is not on the ring
function R.AbsIndex(seat: number, pos: number): number?
	if pos >= 0 and pos <= R.LAST_TRACK_POS then
		return (R.StartIndex(seat) + pos) % R.TRACK_LEN
	end
	return nil
end

-- grid cell for pos 0..57 (57 = centre)
function R.CellOf(seat: number, pos: number)
	if pos <= R.LAST_TRACK_POS then
		local a = (R.StartIndex(seat) + pos) % R.TRACK_LEN
		local cell = R.TrackCells[a + 1]
		return cell[1], cell[2]
	end
	return rotate(pos - 50, 7, seat - 1)
end

-- grid point of base slot i (1..4)
function R.BaseSlot(seat: number, i: number)
	local s = BASE_SLOTS[i]
	return rotate(s[1], s[2], seat - 1)
end

-- centre of the 6x6 base block
function R.BaseCenter(seat: number)
	return rotate(2.5, 2.5, seat - 1)
end

function R.LegalMoves(pawns, seat: number, roll: number)
	local out = {}
	local mine = pawns[seat]
	for i = 1, 4 do
		local pos = mine[i]
		if pos == -1 then
			if roll == 6 then
				table.insert(out, i)
			end
		elseif pos + roll <= R.FINISH then
			table.insert(out, i)
		end
	end
	return out
end

-- Opponent pawns that would be bonked by `seat` landing on `newPos`.
function R.Victims(pawns, seat: number, newPos: number)
	local out = {}
	local abs = R.AbsIndex(seat, newPos)
	if abs == nil or R.SAFE[abs] then
		return out
	end
	for o = 1, #pawns do
		if o ~= seat then
			for j = 1, 4 do
				local p = pawns[o][j]
				if p >= 0 and p <= R.LAST_TRACK_POS and R.AbsIndex(o, p) == abs then
					table.insert(out, { seat = o, pawn = j })
				end
			end
		end
	end
	return out
end

function R.Progress(pawns, seat: number): number
	local sum = 0
	for i = 1, 4 do
		local p = pawns[seat][i]
		if p >= 0 then
			sum += p + 1
		end
	end
	return sum
end

function R.AllHome(pawns, seat: number): boolean
	for i = 1, 4 do
		if pawns[seat][i] ~= R.FINISH then
			return false
		end
	end
	return true
end

-- number of enemy pawns that could land on ring square `abs` next turn
local function threat(pawns, seat: number, abs: number?): number
	if abs == nil or R.SAFE[abs] then
		return 0
	end
	local t = 0
	for o = 1, #pawns do
		if o ~= seat then
			for j = 1, 4 do
				local p = pawns[o][j]
				if p >= 0 and p <= R.LAST_TRACK_POS then
					local a = R.AbsIndex(o, p) :: number
					local d = (abs - a) % R.TRACK_LEN
					if d >= 1 and d <= 6 and p + d <= R.LAST_TRACK_POS then
						t += 1
					end
				end
			end
		end
	end
	return t
end

-- Heuristic bot: finish > capture > leave base > lane/safety > escape danger.
function R.ChooseBot(pawns, seat: number, roll: number, legal, rng)
	local best = legal[1]
	local bestScore = -1e9
	local mine = pawns[seat]
	for _, i in ipairs(legal) do
		local pos = mine[i]
		local np = (pos == -1) and 0 or (pos + roll)
		local score = 0
		if np == R.FINISH then
			score += 120
		end
		local victims = R.Victims(pawns, seat, np)
		if #victims > 0 then
			score += 90
			for _, v in ipairs(victims) do
				score += pawns[v.seat][v.pawn] * 0.5
			end
		end
		if pos == -1 then
			score += 55
		else
			score += roll
		end
		if np >= R.LANE_FIRST and pos < R.LANE_FIRST then
			score += 35
		end
		local nabs = R.AbsIndex(seat, np)
		if nabs ~= nil and R.SAFE[nabs] then
			score += 22
		end
		local cabs = (pos >= 0) and R.AbsIndex(seat, pos) or nil
		score += (threat(pawns, seat, cabs) - threat(pawns, seat, nabs)) * 18
		score += np * 0.15
		if rng then
			score += rng:NextNumber() * 3
		end
		if score > bestScore then
			bestScore = score
			best = i
		end
	end
	return best
end

return R
