-- Stack Attack — shared tuning + pure helpers (no Instances).
-- Used by the server module (StackAttack) and the client (StackAttackClient)
-- so both agree on geometry (seat directions, crane slide axis, ranges).

local R = {}

R.TURN_TIME = 20 -- seconds a human has to release
R.MATCH_TIME = 180 -- 3 minute match
R.MAX_BLOCKS = 40 -- or 40 blocks dropped in total
R.SETTLE_TIME = 2 -- seconds the tower settles before scoring
R.RANGE = 9 -- crane slides +-RANGE studs along its rail
R.PAD_TOP = 12 -- local Y of the tower platform's top surface
R.PAD_SIZE = 10 -- platform is PAD_SIZE x PAD_SIZE
R.BALCONY_DIST = 36 -- balcony distance from the tower axis
R.BALCONY_Y = 16 -- balcony floor height
R.BANK_HEIGHT = 14 -- a tower this tall is "banked" for a bonus and reset
R.BANK_BONUS = 3
R.PERFECT_DIST = 0.5 -- within this many studs of the axis = Perfect!
R.COMBO_EVERY = 3 -- every 3rd successful drop in a row = +1 bonus

-- Block kinds. size.X lies along the crane rail.
R.Kinds = {
	{
		id = "brick",
		name = "Brick",
		desc = "solid all-rounder",
		weight = 5,
		size = Vector3.new(6, 2, 4),
		density = 0.9,
		friction = 0.75,
		elasticity = 0.05,
		material = Enum.Material.WoodPlanks,
		tint = 0.3,
	},
	{
		id = "fluff",
		name = "Cloud Puff",
		desc = "LIGHT - easy to knock off",
		weight = 2,
		size = Vector3.new(5.5, 2.4, 4.4),
		density = 0.25,
		friction = 0.9,
		elasticity = 0.15,
		material = Enum.Material.Fabric,
		tint = 0.55,
	},
	{
		id = "anvil",
		name = "Iron Lump",
		desc = "HEAVY - squashes the tower",
		weight = 2,
		size = Vector3.new(4.5, 2, 4),
		density = 3.5,
		friction = 0.6,
		elasticity = 0.02,
		material = Enum.Material.DiamondPlate,
		tint = 0.15,
	},
	{
		id = "plank",
		name = "Long Plank",
		desc = "wide but thin",
		weight = 2,
		size = Vector3.new(9, 1.2, 3.6),
		density = 0.7,
		friction = 0.7,
		elasticity = 0.05,
		material = Enum.Material.WoodPlanks,
		tint = 0.3,
	},
	{
		id = "cube",
		name = "Chunky Cube",
		desc = "tall and tippy",
		weight = 2,
		size = Vector3.new(3.6, 3.6, 3.6),
		density = 1,
		friction = 0.6,
		elasticity = 0.05,
		material = Enum.Material.SmoothPlastic,
		tint = 0.4,
	},
}

function R.PickKind(rng: Random): number
	local total = 0
	for _, k in ipairs(R.Kinds) do
		total += k.weight
	end
	local roll = rng:NextNumber(0, total)
	for i, k in ipairs(R.Kinds) do
		roll -= k.weight
		if roll <= 0 then
			return i
		end
	end
	return 1
end

-- Unit vector (local to the arena origin) from the tower toward seat's balcony.
function R.SeatDir(seat: number): Vector3
	local a = (seat - 1) * math.pi / 2
	return Vector3.new(math.sin(a), 0, math.cos(a))
end

-- Rotation of a thing on seat's side that faces the tower.
function R.SeatRot(seat: number): CFrame
	return CFrame.lookAt(Vector3.zero, -R.SeatDir(seat))
end

-- The crane rail axis for seat: the seated player's "right".
function R.SlideAxis(seat: number): Vector3
	return R.SeatRot(seat).RightVector
end

-- Sweep speed (radians / s) of the auto-swinging claw; faster as the tower grows.
function R.ClawSpeed(towerCount: number): number
	return 1.5 + 0.09 * math.min(towerCount, R.BANK_HEIGHT)
end

-- Sideways sway (studs) of a manually steered claw; grows with tower height.
function R.SwayAmp(towerCount: number): number
	return 0.6 + 0.12 * math.min(towerCount, R.BANK_HEIGHT)
end

function R.Clamp(x: number): number
	return math.clamp(x, -R.RANGE, R.RANGE)
end

-- Bot aim: mostly over the top block, pulled toward the centre as the tower
-- grows; small random error that shrinks a little on tall towers.
function R.BotTarget(rng: Random, towerCount: number, topProj: number): number
	local tall = math.clamp(towerCount / 8, 0, 1)
	local aim = topProj * (1 - tall) * 0.8
	local err = (1.3 - 0.7 * tall) * (rng:NextNumber() * 2 - 1)
	return R.Clamp(aim + err)
end

return R
