-- ChessRules: pure chess logic (no Instances). Written from scratch.
-- Squares are integers 1..64: sq = (rank-1)*8 + file, a1 = 1, h1 = 8, a8 = 57, h8 = 64.
-- Pieces are strings: "wP","wN","wB","wR","wQ","wK","bP",... ; empty = 0.
--
-- state = {
--   board = {[1..64]}, turn = "w"|"b",
--   castling = {wK=bool,wQ=bool,bK=bool,bQ=bool},
--   ep = 0 | square (en-passant target), half = halfmove clock, full = fullmove number,
--   king = {w=sq, b=sq}, rep = {[positionKey]=count}, plies = number of plies played
-- }
-- move = {from, to, piece, cap (piece string|nil), capSq, promo ("Q"|"R"|"B"|"N"|nil),
--         flag (nil|"double"|"ep"|"castleK"|"castleQ")}

local Rules = {}

local FILES = "abcdefgh"

local function opp(c)
	return c == "w" and "b" or "w"
end
Rules.opp = opp

local COLOR, TYPE = {}, {}
for _, c in ipairs({ "w", "b" }) do
	for _, t in ipairs({ "P", "N", "B", "R", "Q", "K" }) do
		COLOR[c .. t] = c
		TYPE[c .. t] = t
	end
end
Rules.COLOR = COLOR
Rules.TYPE = TYPE

local FILE, RANK = {}, {}
for sq = 1, 64 do
	FILE[sq] = (sq - 1) % 8 + 1
	RANK[sq] = math.floor((sq - 1) / 8) + 1
end

function Rules.fileOf(sq)
	return FILE[sq]
end
function Rules.rankOf(sq)
	return RANK[sq]
end
function Rules.sq(file, rank)
	return (rank - 1) * 8 + file
end
function Rules.sqName(sq)
	return FILES:sub(FILE[sq], FILE[sq]) .. tostring(RANK[sq])
end
function Rules.nameToSq(name)
	if type(name) ~= "string" or #name ~= 2 then
		return nil
	end
	local f = string.find(FILES, name:sub(1, 1), 1, true)
	local r = tonumber(name:sub(2, 2))
	if not f or not r or r < 1 or r > 8 then
		return nil
	end
	return (r - 1) * 8 + f
end
-- 0 = dark square, 1 = light square
function Rules.sqShade(sq)
	return (FILE[sq] + RANK[sq]) % 2
end

-- Precomputed geometry ------------------------------------------------------
local KNIGHT, KING, PAWN_ATT, RAYS_B, RAYS_R = {}, {}, { w = {}, b = {} }, {}, {}

local function onBoard(f, r)
	return f >= 1 and f <= 8 and r >= 1 and r <= 8
end

local KN_D = { { 1, 2 }, { 2, 1 }, { 2, -1 }, { 1, -2 }, { -1, -2 }, { -2, -1 }, { -2, 1 }, { -1, 2 } }
local KG_D = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 }, { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 } }
local DIAG = { { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 } }
local ORTH = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }

local function buildRays(dirs, sq)
	local rays = {}
	for _, d in ipairs(dirs) do
		local ray = {}
		local f, r = FILE[sq] + d[1], RANK[sq] + d[2]
		while onBoard(f, r) do
			ray[#ray + 1] = (r - 1) * 8 + f
			f += d[1]
			r += d[2]
		end
		if #ray > 0 then
			rays[#rays + 1] = ray
		end
	end
	return rays
end

for sq = 1, 64 do
	local f, r = FILE[sq], RANK[sq]
	KNIGHT[sq], KING[sq], PAWN_ATT.w[sq], PAWN_ATT.b[sq] = {}, {}, {}, {}
	for _, d in ipairs(KN_D) do
		if onBoard(f + d[1], r + d[2]) then
			table.insert(KNIGHT[sq], (r + d[2] - 1) * 8 + f + d[1])
		end
	end
	for _, d in ipairs(KG_D) do
		if onBoard(f + d[1], r + d[2]) then
			table.insert(KING[sq], (r + d[2] - 1) * 8 + f + d[1])
		end
	end
	for _, df in ipairs({ -1, 1 }) do
		if onBoard(f + df, r + 1) then
			table.insert(PAWN_ATT.w[sq], r * 8 + f + df)
		end
		if onBoard(f + df, r - 1) then
			table.insert(PAWN_ATT.b[sq], (r - 2) * 8 + f + df)
		end
	end
	RAYS_B[sq] = buildRays(DIAG, sq)
	RAYS_R[sq] = buildRays(ORTH, sq)
end

-- castling-right removal by touched square
local RIGHTS_BY_SQ = {
	[1] = { "wQ" },
	[8] = { "wK" },
	[5] = { "wK", "wQ" },
	[57] = { "bQ" },
	[64] = { "bK" },
	[61] = { "bK", "bQ" },
}

-- Attack test: is `sq` attacked by any piece of colour `by`?
local function isAttacked(b, sq, by)
	local enemy = opp(by)
	local pawn = by == "w" and "wP" or "bP"
	for _, s in ipairs(PAWN_ATT[enemy][sq]) do
		if b[s] == pawn then
			return true
		end
	end
	local knight = by == "w" and "wN" or "bN"
	for _, s in ipairs(KNIGHT[sq]) do
		if b[s] == knight then
			return true
		end
	end
	local king = by == "w" and "wK" or "bK"
	for _, s in ipairs(KING[sq]) do
		if b[s] == king then
			return true
		end
	end
	local rook = by == "w" and "wR" or "bR"
	local bishop = by == "w" and "wB" or "bB"
	local queen = by == "w" and "wQ" or "bQ"
	for _, ray in ipairs(RAYS_R[sq]) do
		for _, s in ipairs(ray) do
			local p = b[s]
			if p ~= 0 then
				if p == rook or p == queen then
					return true
				end
				break
			end
		end
	end
	for _, ray in ipairs(RAYS_B[sq]) do
		for _, s in ipairs(ray) do
			local p = b[s]
			if p ~= 0 then
				if p == bishop or p == queen then
					return true
				end
				break
			end
		end
	end
	return false
end
Rules.isAttacked = isAttacked

-- State ---------------------------------------------------------------------
function Rules.new()
	local b = table.create(64, 0)
	local back = { "R", "N", "B", "Q", "K", "B", "N", "R" }
	for f = 1, 8 do
		b[f] = "w" .. back[f]
		b[8 + f] = "wP"
		b[48 + f] = "bP"
		b[56 + f] = "b" .. back[f]
	end
	local state = {
		board = b,
		turn = "w",
		castling = { wK = true, wQ = true, bK = true, bQ = true },
		ep = 0,
		half = 0,
		full = 1,
		king = { w = 5, b = 61 },
		rep = {},
		plies = 0,
	}
	state.rep[Rules.key(state)] = 1
	return state
end

-- Copy for search (repetition table is NOT copied).
function Rules.clone(s)
	local b = table.create(64, 0)
	for i = 1, 64 do
		b[i] = s.board[i]
	end
	return {
		board = b,
		turn = s.turn,
		castling = { wK = s.castling.wK, wQ = s.castling.wQ, bK = s.castling.bK, bQ = s.castling.bQ },
		ep = s.ep,
		half = s.half,
		full = s.full,
		king = { w = s.king.w, b = s.king.b },
		rep = {},
		plies = s.plies,
	}
end

-- Position key for repetition (en-passant only counted if a capture is possible).
function Rules.key(state)
	local b = state.board
	local parts = table.create(67, "")
	for i = 1, 64 do
		local p = b[i]
		parts[i] = (p == 0) and "-" or p
	end
	local c = state.castling
	parts[65] = state.turn
	parts[66] = (c.wK and "K" or "") .. (c.wQ and "Q" or "") .. (c.bK and "k" or "") .. (c.bQ and "q" or "")
	local epk = ""
	if state.ep ~= 0 then
		local mine = state.turn == "w" and "wP" or "bP"
		for _, s in ipairs(PAWN_ATT[opp(state.turn)][state.ep]) do
			if b[s] == mine then
				epk = tostring(state.ep)
				break
			end
		end
	end
	parts[67] = epk
	return table.concat(parts)
end

-- Move generation ------------------------------------------------------------
local PROMOS = { "Q", "R", "B", "N" }

local function addMove(list, from, to, piece, cap, capSq, flag, promo)
	list[#list + 1] = { from = from, to = to, piece = piece, cap = cap, capSq = capSq, flag = flag, promo = promo }
end

local function addPawnTarget(list, sq, to, p, cap, capSq, flag, promoting)
	if promoting then
		for _, pr in ipairs(PROMOS) do
			addMove(list, sq, to, p, cap, capSq, flag, pr)
		end
	else
		addMove(list, sq, to, p, cap, capSq, flag)
	end
end

-- Pseudo-legal moves (may leave own king in check). capsOnly: captures + promotions.
function Rules.pseudoMoves(state, capsOnly)
	local b = state.board
	local turn = state.turn
	local enemy = opp(turn)
	local list = {}
	for sq = 1, 64 do
		local p = b[sq]
		if p ~= 0 and COLOR[p] == turn then
			local t = TYPE[p]
			if t == "P" then
				local dir = turn == "w" and 1 or -1
				local r = RANK[sq]
				local promoRank = turn == "w" and 8 or 1
				local startRank = turn == "w" and 2 or 7
				local promoting = (r + dir == promoRank)
				local fwd = sq + 8 * dir
				if b[fwd] == 0 then
					if promoting then
						addPawnTarget(list, sq, fwd, p, nil, nil, nil, true)
					elseif not capsOnly then
						addMove(list, sq, fwd, p)
						if r == startRank and b[fwd + 8 * dir] == 0 then
							addMove(list, sq, fwd + 8 * dir, p, nil, nil, "double")
						end
					end
				end
				for _, to in ipairs(PAWN_ATT[turn][sq]) do
					local tp = b[to]
					if tp ~= 0 then
						if COLOR[tp] == enemy then
							addPawnTarget(list, sq, to, p, tp, to, nil, promoting)
						end
					elseif to == state.ep then
						addMove(list, sq, to, p, enemy .. "P", to - 8 * dir, "ep")
					end
				end
			elseif t == "N" or t == "K" then
				local targets = (t == "N") and KNIGHT[sq] or KING[sq]
				for _, to in ipairs(targets) do
					local tp = b[to]
					if tp == 0 then
						if not capsOnly then
							addMove(list, sq, to, p)
						end
					elseif COLOR[tp] == enemy then
						addMove(list, sq, to, p, tp, to)
					end
				end
				if t == "K" and not capsOnly then
					local c = state.castling
					if turn == "w" and sq == 5 then
						if
							c.wK
							and b[8] == "wR"
							and b[6] == 0
							and b[7] == 0
							and not isAttacked(b, 5, "b")
							and not isAttacked(b, 6, "b")
							and not isAttacked(b, 7, "b")
						then
							addMove(list, 5, 7, p, nil, nil, "castleK")
						end
						if
							c.wQ
							and b[1] == "wR"
							and b[2] == 0
							and b[3] == 0
							and b[4] == 0
							and not isAttacked(b, 5, "b")
							and not isAttacked(b, 4, "b")
							and not isAttacked(b, 3, "b")
						then
							addMove(list, 5, 3, p, nil, nil, "castleQ")
						end
					elseif turn == "b" and sq == 61 then
						if
							c.bK
							and b[64] == "bR"
							and b[62] == 0
							and b[63] == 0
							and not isAttacked(b, 61, "w")
							and not isAttacked(b, 62, "w")
							and not isAttacked(b, 63, "w")
						then
							addMove(list, 61, 63, p, nil, nil, "castleK")
						end
						if
							c.bQ
							and b[57] == "bR"
							and b[58] == 0
							and b[59] == 0
							and b[60] == 0
							and not isAttacked(b, 61, "w")
							and not isAttacked(b, 60, "w")
							and not isAttacked(b, 59, "w")
						then
							addMove(list, 61, 59, p, nil, nil, "castleQ")
						end
					end
				end
			else
				local diag = (t == "B" or t == "Q")
				local orth = (t == "R" or t == "Q")
				for pass = 1, 2 do
					local rays
					if pass == 1 and diag then
						rays = RAYS_B[sq]
					elseif pass == 2 and orth then
						rays = RAYS_R[sq]
					end
					if rays then
						for _, ray in ipairs(rays) do
							for _, to in ipairs(ray) do
								local tp = b[to]
								if tp == 0 then
									if not capsOnly then
										addMove(list, sq, to, p)
									end
								else
									if COLOR[tp] == enemy then
										addMove(list, sq, to, p, tp, to)
									end
									break
								end
							end
						end
					end
				end
			end
		end
	end
	return list
end

-- Does the move leave the mover's king safe? (temporary edit + restore)
local function isSafe(state, m)
	local b = state.board
	local color = state.turn
	local fromP, toP = b[m.from], b[m.to]
	local capP = nil
	b[m.to] = fromP
	b[m.from] = 0
	if m.flag == "ep" then
		capP = b[m.capSq]
		b[m.capSq] = 0
	end
	local ksq = (TYPE[m.piece] == "K") and m.to or state.king[color]
	local ok = not isAttacked(b, ksq, opp(color))
	b[m.from] = fromP
	b[m.to] = toP
	if m.flag == "ep" then
		b[m.capSq] = capP
	end
	return ok
end

function Rules.legalMoves(state, capsOnly)
	local pseudo = Rules.pseudoMoves(state, capsOnly)
	local legal = {}
	for _, m in ipairs(pseudo) do
		if isSafe(state, m) then
			legal[#legal + 1] = m
		end
	end
	return legal
end

function Rules.inCheck(state)
	return isAttacked(state.board, state.king[state.turn], opp(state.turn))
end

-- Apply / undo (used by the engine and by commit) ----------------------------
function Rules.apply(state, m)
	local b, c = state.board, state.castling
	local u = { c.wK, c.wQ, c.bK, c.bQ, state.ep, state.half, state.full }
	local color = state.turn
	b[m.from] = 0
	if m.cap then
		b[m.capSq] = 0
	end
	if m.promo then
		b[m.to] = color .. m.promo
	else
		b[m.to] = m.piece
	end
	if m.flag == "castleK" then
		b[m.to - 1] = b[m.to + 1]
		b[m.to + 1] = 0
	elseif m.flag == "castleQ" then
		b[m.to + 1] = b[m.to - 2]
		b[m.to - 2] = 0
	end
	if TYPE[m.piece] == "K" then
		state.king[color] = m.to
	end
	local rf = RIGHTS_BY_SQ[m.from]
	if rf then
		for _, k in ipairs(rf) do
			c[k] = false
		end
	end
	local rt = RIGHTS_BY_SQ[m.to]
	if rt then
		for _, k in ipairs(rt) do
			c[k] = false
		end
	end
	if m.flag == "double" then
		state.ep = (m.from + m.to) / 2
	else
		state.ep = 0
	end
	if TYPE[m.piece] == "P" or m.cap then
		state.half = 0
	else
		state.half += 1
	end
	if color == "b" then
		state.full += 1
	end
	state.turn = opp(color)
	return u
end

function Rules.undo(state, m, u)
	local b, c = state.board, state.castling
	local color = opp(state.turn)
	state.turn = color
	b[m.to] = 0
	b[m.from] = m.piece
	if m.cap then
		b[m.capSq] = m.cap
	end
	if m.flag == "castleK" then
		b[m.to + 1] = b[m.to - 1]
		b[m.to - 1] = 0
	elseif m.flag == "castleQ" then
		b[m.to - 2] = b[m.to + 1]
		b[m.to + 1] = 0
	end
	if TYPE[m.piece] == "K" then
		state.king[color] = m.from
	end
	c.wK, c.wQ, c.bK, c.bQ = u[1], u[2], u[3], u[4]
	state.ep, state.half, state.full = u[5], u[6], u[7]
end

-- SAN -------------------------------------------------------------------------
-- Base SAN (no check/mate suffix). `legal` = legal moves BEFORE the move.
function Rules.baseSAN(state, m, legal)
	if m.flag == "castleK" then
		return "O-O"
	elseif m.flag == "castleQ" then
		return "O-O-O"
	end
	local t = TYPE[m.piece]
	local fileLetter = FILES:sub(FILE[m.from], FILE[m.from])
	local s
	if t == "P" then
		s = ""
		if m.cap then
			s = fileLetter .. "x"
		end
		s = s .. Rules.sqName(m.to)
		if m.promo then
			s = s .. "=" .. m.promo
		end
		return s
	end
	s = t
	local other, sameFile, sameRank = false, false, false
	for _, o in ipairs(legal) do
		if o.piece == m.piece and o.to == m.to and o.from ~= m.from then
			other = true
			if FILE[o.from] == FILE[m.from] then
				sameFile = true
			end
			if RANK[o.from] == RANK[m.from] then
				sameRank = true
			end
		end
	end
	if other then
		if not sameFile then
			s = s .. fileLetter
		elseif not sameRank then
			s = s .. tostring(RANK[m.from])
		else
			s = s .. fileLetter .. tostring(RANK[m.from])
		end
	end
	if m.cap then
		s = s .. "x"
	end
	return s .. Rules.sqName(m.to)
end

-- Find the legal move matching from/to(/promo). promo defaults to "Q".
function Rules.findMove(legal, from, to, promo)
	local want = promo or "Q"
	for _, m in ipairs(legal) do
		if m.from == from and m.to == to then
			if not m.promo or m.promo == want then
				return m
			end
		end
	end
	return nil
end

function Rules.moveStr(m)
	return Rules.sqName(m.from) .. Rules.sqName(m.to) .. (m.promo and m.promo:lower() or "")
end

function Rules.parseMoveStr(s)
	if type(s) ~= "string" or #s < 4 then
		return nil
	end
	local from = Rules.nameToSq(s:sub(1, 2))
	local to = Rules.nameToSq(s:sub(3, 4))
	local promo = #s >= 5 and s:sub(5, 5):upper() or nil
	return from, to, promo
end

-- Play a (legal) move for real: updates repetition table, returns SAN with
-- check/mate suffix, whether the new side to move is in check, and its legal moves.
function Rules.commit(state, m, legal)
	legal = legal or Rules.legalMoves(state)
	local san = Rules.baseSAN(state, m, legal)
	Rules.apply(state, m)
	state.plies += 1
	local k = Rules.key(state)
	state.rep[k] = (state.rep[k] or 0) + 1
	local nlegal = Rules.legalMoves(state)
	local check = Rules.inCheck(state)
	if check then
		san = san .. (#nlegal == 0 and "#" or "+")
	end
	return san, check, nlegal
end

-- Material ---------------------------------------------------------------------
function Rules.insufficient(state)
	local b = state.board
	local minors = {}
	for sq = 1, 64 do
		local p = b[sq]
		if p ~= 0 then
			local t = TYPE[p]
			if t == "P" or t == "R" or t == "Q" then
				return false
			elseif t == "N" or t == "B" then
				minors[#minors + 1] = { t = t, sq = sq }
			end
		end
	end
	if #minors <= 1 then
		return true
	end
	local shade = nil
	for _, mi in ipairs(minors) do
		if mi.t ~= "B" then
			return false
		end
		local sh = Rules.sqShade(mi.sq)
		if shade == nil then
			shade = sh
		elseif shade ~= sh then
			return false
		end
	end
	return true -- only same-coloured bishops
end

-- Can `color` possibly deliver mate? (false => a flag fall against them is a draw)
function Rules.canMate(state, color)
	local b = state.board
	local minors = 0
	for sq = 1, 64 do
		local p = b[sq]
		if p ~= 0 and COLOR[p] == color then
			local t = TYPE[p]
			if t == "P" or t == "R" or t == "Q" then
				return true
			elseif t == "N" or t == "B" then
				minors += 1
			end
		end
	end
	return minors >= 2
end

-- Game status: nil while ongoing, else "checkmate","stalemate","insufficient","fifty","threefold"
function Rules.status(state, legal)
	legal = legal or Rules.legalMoves(state)
	if #legal == 0 then
		return Rules.inCheck(state) and "checkmate" or "stalemate"
	end
	if Rules.insufficient(state) then
		return "insufficient"
	end
	if state.half >= 100 then
		return "fifty"
	end
	if (state.rep[Rules.key(state)] or 0) >= 3 then
		return "threefold"
	end
	return nil
end

return Rules
