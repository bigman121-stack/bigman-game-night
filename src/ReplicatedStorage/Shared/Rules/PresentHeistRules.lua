-- Present Heist — shared tuning constants & tiny helpers (pure Lua, no Instances).
-- "Whoever steals the most presents wins": grab presents around Pinemist Village,
-- carry them to your sleigh to bank them, and rob rivals' sacks or sleigh stashes.
-- Original characters, place names and text only (see COPYRIGHT_NOTES.md).

local R = {}

R.INTRO_TIME = 5
R.PLAY_TIME = 150 -- 2.5 minutes of heisting
R.END_SHOW_TIME = 3.5 -- winner celebration before MatchService takes over
R.MATCH_CAP = 260 -- hard safety cap on total match length (seconds)

R.BASE_WALK_SPEED = 18
R.CARRY_CAP = 14 -- max presents in your sack (can be stolen until banked)
R.PICKUP_RADIUS = 5.5 -- walk over a present to grab it
R.BANK_RADIUS = 11 -- stand in your sleigh ring to deposit your sack
R.BANK_COOLDOWN = 0.8

R.STEAL_RANGE = 12 -- pickpocket range (studs)
R.STEAL_AMOUNT = 2 -- presents snatched from a rival's sack per steal
R.FINAL_STEAL_AMOUNT = 4 -- doubled during FINAL HEIST
R.STEAL_COOLDOWN = 1.6 -- thief cooldown between steals
R.STEAL_SHIELD = 2.2 -- protection a victim gets right after being robbed

R.STASH_RAID_AMOUNT = 5 -- max banked presents taken when raiding a rival's sleigh
R.STASH_RAID_COOLDOWN = 8 -- per-thief cooldown between sleigh raids
R.STASH_RAID_SHIELD = 3.5 -- per-sleigh immunity right after being raided
R.WANTED_TIME = 6 -- a sleigh raider is highlighted as WANTED for this long

R.DASH_COOLDOWN = 5

R.MAX_LOOSE = 42 -- target loose presents on the map
R.AIRDROP_AT = 95 -- seconds remaining when the big air drop arrives
R.FINAL_AT = 45 -- seconds remaining when FINAL HEIST begins

function R.FormatTime(seconds: number): string
	local s = math.max(0, math.ceil(seconds))
	return string.format("%d:%02d", s // 60, s % 60)
end

return R
