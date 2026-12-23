-- Hide & Seek Garden — shared tuning + prop list (no Instances).
-- Used by the server module (authoritative timers / validation) and the
-- client module (HUD text, prop picker).

local R = {}

-- Phase lengths (seconds)
R.INTRO_TIME = 4 -- everyone frozen, roles revealed
R.HIDE_TIME = 25 -- seeker blindfolded in the potting shed, hiders pick a prop
R.SEEK_TIME = 180 -- the 3-minute round
R.CHASE_TIME = 20 -- final part of SEEK_TIME: seeker faster, hiders auto-ping
R.MATCH_CAP = 360 -- hard cap on the whole match

-- Hider abilities
R.PING_COOLDOWN = 20 -- voluntary ping, once per 20 s
R.PING_RADIUS = 45 -- hiders within this distance of the pinger also show up
R.BLIP_TIME = 2.5 -- how long blips stay on the seeker's screen
R.BLIP_FUZZ = 3 -- blips are offset by up to this many studs
R.AUTO_PING_AFTER = 45 -- a hider who hasn't pinged for this long pings anyway
R.CHASE_PING_EVERY = 7 -- during the final chase everyone pings this often
R.FREEZE_COOLDOWN = 0.4

R.STAMINA_MAX = 100
R.STAMINA_DRAIN = 14 -- per second while moving
R.STAMINA_REGEN = 9 -- per second while standing still
R.STAMINA_REGEN_FROZEN = 18 -- per second while frozen
R.STAMINA_RECOVER = 35 -- an exhausted hider can move again at this much

R.HIDER_SPEED = 14
R.HIDE_PHASE_SPEED = 18
R.SEEKER_SPEED = 18
R.SEEKER_CHASE_SPEED = 22
R.STUN_SPEED = 4

-- Seeker tagging
R.TAG_COOLDOWN = 0.8
R.TAG_RADIUS = 4.5 -- click point must be this close to the prop
R.TAG_REACH = 14 -- seeker must be this close to the prop
R.WRONG_STUN = 1.5 -- tagging an innocent garden prop makes you dizzy

R.PROPS = {
	{ id = "pot", name = "Flower Pot", icon = "🪴" },
	{ id = "gnome", name = "Garden Gnome", icon = "🧙" },
	{ id = "can", name = "Watering Can", icon = "🚿" },
	{ id = "hedge", name = "Hedge Cube", icon = "🌳" },
	{ id = "birdbath", name = "Bird Bath", icon = "🐦" },
	{ id = "barrow", name = "Wheelbarrow", icon = "🛒" },
}

function R.PropIndex(id: any): number?
	if type(id) ~= "string" then
		return nil
	end
	for i, p in ipairs(R.PROPS) do
		if p.id == id then
			return i
		end
	end
	return nil
end

function R.PropInfo(id: any)
	local i = R.PropIndex(id)
	return i and R.PROPS[i] or nil
end

function R.FormatTime(sec: number): string
	sec = math.max(0, math.ceil(sec))
	return string.format("%d:%02d", math.floor(sec / 60), sec % 60)
end

return R
