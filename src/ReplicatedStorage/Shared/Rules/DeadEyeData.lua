-- Deadeye Shootout: shared tuning + the six bosses (the user's own characters
-- from their web game) and their gangs. Pure data, no Instances.

local D = {}

-- Combat -------------------------------------------------------------------
D.MAX_HP = 100
D.CYLINDER = 6
D.FIRE_INTERVAL = 0.3 -- client-side cadence
D.SERVER_MIN_INTERVAL = 0.2 -- server accepts a little faster (latency jitter)
D.RELOAD_TIME = 1.6
D.BODY_DMG = 20
D.HEAD_MULT = 2.2
D.DEADEYE_MULT = 1.25
D.DRAW_BONUS = 1.5 -- fastest draw's first bullet
D.MARK_MULT = 1.25 -- marked targets take extra damage
D.MARK_TIME = 5
D.RANGE = 350
D.ORIGIN_TOLERANCE = 6 -- studs between claimed shot origin and server head

D.DODGE_COOLDOWN = 2.2
D.DODGE_IFRAMES = 0.45
D.DODGE_SPEED = 55
D.DODGE_TIME = 0.28

D.DEADEYE_SHOTS = 3
D.DEADEYE_TIME = 6
D.DEADEYE_CONE = 35 -- degrees of auto-aim
D.METER_HIT = 12
D.METER_HEAD = 25
D.METER_KILL = 30

D.CROUCH_DROP = 1.6
D.PEEK_TIME = 1.0
D.WALK = 16
D.CROUCH_WALK = 8

-- Flow ---------------------------------------------------------------------
D.ROUND_TIME = 90
D.MATCH_CAP = 480
D.WINS_NEEDED = 2
D.MAX_ROUNDS = 5
D.TELEGRAPH = 0.4
D.STUN_TIME = 1.5
D.DRAW_WINDOW = 1.6
D.GANG_AT = 30 -- seconds into a shootout when a gang rides in

-- Bosses (bots wear these personas) -----------------------------------------
-- react = draw reaction window (s), spread = aim spread (deg), burst = shots per peek
D.BOSSES = {
	{
		name = 'Tommy "Tin Star" Vale',
		short = "Tin Star",
		gang = "Tin Star Posse",
		react = { 0.55, 0.7 },
		spread = 4.5,
		burst = 1,
		interval = 0,
		hat = { 150, 110, 60 },
		taunt = "Try not to bleed on my boots.",
		drawBark = "Nice and slow.",
		hurt = "A scratch!",
		death = "I was only joking…",
	},
	{
		name = 'Silas "Rattler" Boone',
		short = "Rattler",
		gang = "Rattler Gang",
		react = { 0.5, 0.65 },
		spread = 4,
		burst = 1,
		interval = 0,
		hat = { 90, 70, 40 },
		taunt = "You hear that? Your knees.",
		drawBark = "Which one's real?",
		hurt = "Vermin!",
		death = "No fair…",
	},
	{
		name = "Sister Mercy",
		short = "Mercy",
		gang = "Mercy's Flock",
		react = { 0.45, 0.6 },
		spread = 3.5,
		burst = 2,
		interval = 0.3,
		hat = { 30, 30, 35 },
		taunt = "Kneel. I'll do the rest.",
		drawBark = "Judgment.",
		hurt = "I do not break.",
		death = "Mercy… for me.",
	},
	{
		name = "Colt Vane",
		short = "Vane",
		gang = "Vane's Collectors",
		react = { 0.42, 0.55 },
		spread = 3,
		burst = 2,
		interval = 0.22,
		hat = { 60, 40, 30 },
		taunt = "I collect last breaths.",
		drawBark = "Two for the road.",
		hurt = "Impertinent!",
		death = "My… collection.",
	},
	{
		name = "Mama Hex",
		short = "Hex",
		gang = "Hex Coven",
		react = { 0.38, 0.5 },
		spread = 3.8,
		burst = 3,
		interval = 0.22,
		hat = { 80, 30, 90 },
		taunt = "Come get your grave, child.",
		drawBark = "Fan the flames!",
		hurt = "That all?",
		death = "Bury me standing.",
	},
	{
		name = "The Undertaker",
		short = "Undertaker",
		gang = "Pallbearers",
		react = { 0.35, 0.45 },
		spread = 2.5,
		burst = 1,
		interval = 0.22,
		hat = { 15, 15, 15 },
		taunt = "Your coffin was measured years ago.",
		drawBark = "Time.",
		hurt = "Not yet.",
		death = "One… more… client.",
	},
}

-- Gang outlaws that ride in mid-round (they shoot at everyone).
D.GANG = {
	pistolero = { label = "Pistolero", hp = 45, dmg = 8, speed = 13, spread = 4.2, cyl = 6, burst = 2, interval = 0.3, style = "cover", prefMax = 30 },
	rifleman = { label = "Rifleman", hp = 40, dmg = 14, speed = 11, spread = 1.6, cyl = 4, burst = 1, interval = 0, style = "cover", prefMax = 60 },
	rusher = { label = "Rusher", hp = 60, dmg = 6, speed = 18, spread = 7, cyl = 2, burst = 2, interval = 0.12, style = "rush", prefMax = 12 },
}
D.GANG_ORDER = { "pistolero", "rusher", "rifleman" }

return D
