-- ChessBot: iterative-deepening negamax / alpha-beta engine with quiescence search,
-- MVV-LVA move ordering and piece-square tables. Written from scratch.
-- Server-side use only (it yields with task.wait inside long searches).

local Rules = require(script.Parent:WaitForChild("ChessRules"))

local Bot = {}

local TYPE = Rules.TYPE
local COLOR = Rules.COLOR

local VAL = { P = 100, N = 320, B = 330, R = 500, Q = 900, K = 0 }
local INF = 1e9
local MATE = 100000
local MAX_DEPTH = 6
local MARGIN = 14 -- centipawns: moves this close to the best are "near equal"
local YIELD_EVERY = 2500

-- Piece-square tables, written as a diagram: first row = rank 8, last row = rank 1,
-- from White's point of view (a-file on the left).
local PST_DIAGRAM = {
	P = {
		0, 0, 0, 0, 0, 0, 0, 0,
		50, 50, 50, 50, 50, 50, 50, 50,
		10, 10, 20, 30, 30, 20, 10, 10,
		5, 5, 10, 25, 25, 10, 5, 5,
		0, 0, 0, 20, 20, 0, 0, 0,
		5, -5, -10, 0, 0, -10, -5, 5,
		5, 10, 10, -20, -20, 10, 10, 5,
		0, 0, 0, 0, 0, 0, 0, 0,
	},
	N = {
		-50, -40, -30, -30, -30, -30, -40, -50,
		-40, -20, 0, 0, 0, 0, -20, -40,
		-30, 0, 10, 15, 15, 10, 0, -30,
		-30, 5, 15, 20, 20, 15, 5, -30,
		-30, 0, 15, 20, 20, 15, 0, -30,
		-30, 5, 10, 15, 15, 10, 5, -30,
		-40, -20, 0, 5, 5, 0, -20, -40,
		-50, -40, -30, -30, -30, -30, -40, -50,
	},
	B = {
		-20, -10, -10, -10, -10, -10, -10, -20,
		-10, 0, 0, 0, 0, 0, 0, -10,
		-10, 0, 5, 10, 10, 5, 0, -10,
		-10, 5, 5, 10, 10, 5, 5, -10,
		-10, 0, 10, 10, 10, 10, 0, -10,
		-10, 10, 10, 10, 10, 10, 10, -10,
		-10, 5, 0, 0, 0, 0, 5, -10,
		-20, -10, -10, -10, -10, -10, -10, -20,
	},
	R = {
		0, 0, 0, 0, 0, 0, 0, 0,
		5, 10, 10, 10, 10, 10, 10, 5,
		-5, 0, 0, 0, 0, 0, 0, -5,
		-5, 0, 0, 0, 0, 0, 0, -5,
		-5, 0, 0, 0, 0, 0, 0, -5,
		-5, 0, 0, 0, 0, 0, 0, -5,
		-5, 0, 0, 0, 0, 0, 0, -5,
		0, 0, 0, 5, 5, 0, 0, 0,
	},
	Q = {
		-20, -10, -10, -5, -5, -10, -10, -20,
		-10, 0, 0, 0, 0, 0, 0, -10,
		-10, 0, 5, 5, 5, 5, 0, -10,
		-5, 0, 5, 5, 5, 5, 0, -5,
		0, 0, 5, 5, 5, 5, 0, -5,
		-10, 5, 5, 5, 5, 5, 0, -10,
		-10, 0, 5, 0, 0, 0, 0, -10,
		-20, -10, -10, -5, -5, -10, -10, -20,
	},
	K = {
		-30, -40, -40, -50, -50, -40, -40, -30,
		-30, -40, -40, -50, -50, -40, -40, -30,
		-30, -40, -40, -50, -50, -40, -40, -30,
		-30, -40, -40, -50, -50, -40, -40, -30,
		-20, -30, -30, -40, -40, -30, -30, -20,
		-10, -20, -20, -20, -20, -20, -20, -10,
		20, 20, 0, 0, 0, 0, 20, 20,
		20, 30, 10, 0, 0, 10, 30, 20,
	},
	KE = {
		-50, -40, -30, -20, -20, -30, -40, -50,
		-30, -20, -10, 0, 0, -10, -20, -30,
		-30, -10, 20, 30, 30, 20, -10, -30,
		-30, -10, 30, 40, 40, 30, -10, -30,
		-30, -10, 30, 40, 40, 30, -10, -30,
		-30, -10, 20, 30, 30, 20, -10, -30,
		-30, -30, 0, 0, 0, 0, -30, -30,
		-50, -30, -30, -30, -30, -30, -30, -50,
	},
}

-- PST[key][sq]; key = colour .. type, plus "wKE"/"bKE" for endgame kings.
local PST = {}
for name, diagram in pairs(PST_DIAGRAM) do
	for _, color in ipairs({ "w", "b" }) do
		local t = {}
		for sq = 1, 64 do
			local f, r = Rules.fileOf(sq), Rules.rankOf(sq)
			local idx
			if color == "w" then
				idx = (8 - r) * 8 + f
			else
				idx = (r - 1) * 8 + f
			end
			t[sq] = diagram[idx] or 0
		end
		PST[color .. name] = t
	end
end

-- Static evaluation from the point of view of the side to move (centipawns).
local function evaluate(state)
	local b = state.board
	local nonPawn = 0
	for sq = 1, 64 do
		local p = b[sq]
		if p ~= 0 then
			local t = TYPE[p]
			if t ~= "K" and t ~= "P" then
				nonPawn += VAL[t]
			end
		end
	end
	local endgame = nonPawn < 2600
	local score = 0
	for sq = 1, 64 do
		local p = b[sq]
		if p ~= 0 then
			local t = TYPE[p]
			local color = COLOR[p]
			local v = VAL[t]
			if t == "K" then
				v += PST[color .. (endgame and "KE" or "K")][sq]
			else
				v += PST[p][sq]
			end
			if color == "w" then
				score += v
			else
				score -= v
			end
		end
	end
	if state.turn == "w" then
		return score
	end
	return -score
end
Bot.evaluate = evaluate

local function orderMoves(moves, pv)
	for _, m in ipairs(moves) do
		local s = 0
		if m.cap then
			s = 10000 + 10 * VAL[TYPE[m.cap]] - VAL[TYPE[m.piece]] / 10
		end
		if m.promo then
			s += 9000 + VAL[m.promo]
		end
		if m.flag == "castleK" or m.flag == "castleQ" then
			s += 50
		end
		if pv and m.from == pv.from and m.to == pv.to and m.promo == pv.promo then
			s = 1e6
		end
		m.ord = s
	end
	table.sort(moves, function(a, b)
		return a.ord > b.ord
	end)
end

-- Choose a move. src = game state (it is cloned, never mutated).
-- opts: time (seconds), rng (Random), shouldAbort (function -> bool)
-- Returns a move table from the CLONE's move list (match it by from/to/promo), or nil.
function Bot.choose(src, opts)
	opts = opts or {}
	local state = Rules.clone(src)
	local deadline = os.clock() + (opts.time or 1)
	local rng = opts.rng or Random.new()
	local nodes = 0
	local aborted = false

	local function tick()
		nodes += 1
		if nodes % YIELD_EVERY == 0 then
			task.wait()
			if os.clock() > deadline or (opts.shouldAbort and opts.shouldAbort()) then
				aborted = true
			end
		end
	end

	local function quiesce(alpha, beta, qply)
		tick()
		if aborted then
			return 0
		end
		local stand = evaluate(state)
		if stand >= beta then
			return stand
		end
		if stand > alpha then
			alpha = stand
		end
		if qply >= 8 then
			return alpha
		end
		local moves = Rules.legalMoves(state, true)
		orderMoves(moves, nil)
		for _, m in ipairs(moves) do
			local u = Rules.apply(state, m)
			local score = -quiesce(-beta, -alpha, qply + 1)
			Rules.undo(state, m, u)
			if aborted then
				return 0
			end
			if score >= beta then
				return score
			end
			if score > alpha then
				alpha = score
			end
		end
		return alpha
	end

	local function negamax(depth, alpha, beta, ply)
		tick()
		if aborted then
			return 0
		end
		if state.half >= 100 then
			return 0
		end
		local inCheck = Rules.inCheck(state)
		if inCheck and ply < 20 then
			depth += 1
		end
		if depth <= 0 then
			return quiesce(alpha, beta, 0)
		end
		local moves = Rules.legalMoves(state)
		if #moves == 0 then
			if inCheck then
				return -MATE + ply
			end
			return 0
		end
		orderMoves(moves, nil)
		local best = -INF
		for _, m in ipairs(moves) do
			local u = Rules.apply(state, m)
			local score = -negamax(depth - 1, -beta, -alpha, ply + 1)
			Rules.undo(state, m, u)
			if aborted then
				return 0
			end
			if score > best then
				best = score
			end
			if score > alpha then
				alpha = score
			end
			if alpha >= beta then
				break
			end
		end
		return best
	end

	local rootMoves = Rules.legalMoves(state)
	if #rootMoves == 0 then
		return nil
	end
	if #rootMoves == 1 then
		task.wait()
		return rootMoves[1]
	end

	local bestMove = rootMoves[1]
	local maxDepth = opts.maxDepth or MAX_DEPTH
	for depth = 1, maxDepth do
		orderMoves(rootMoves, bestMove)
		local best = -INF
		local scored = {}
		local iterBest = nil
		for _, m in ipairs(rootMoves) do
			local alpha = (best == -INF) and -INF or (best - MARGIN)
			local u = Rules.apply(state, m)
			local score = -negamax(depth - 1, -INF, -alpha, 1)
			Rules.undo(state, m, u)
			if aborted then
				break
			end
			if score > alpha then
				scored[#scored + 1] = { m = m, s = score }
			end
			if score > best then
				best = score
				iterBest = m
			end
		end
		if aborted or not iterBest then
			break
		end
		bestMove = iterBest
		-- near-equal randomisation (never when a mate is on the board)
		if best < MATE - 200 and best > -MATE + 200 then
			local pool = {}
			for _, e in ipairs(scored) do
				if e.s >= best - MARGIN then
					pool[#pool + 1] = e.m
				end
			end
			if #pool > 0 then
				bestMove = pool[rng:NextInteger(1, #pool)]
			end
		else
			if best >= MATE - 200 then
				break -- found a forced mate
			end
		end
		if os.clock() > deadline then
			break
		end
	end
	return bestMove
end

return Bot
