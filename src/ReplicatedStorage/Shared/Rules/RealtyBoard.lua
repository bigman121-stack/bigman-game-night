-- Realty Rumble: board data + pure rules helpers (no Instances).
-- Every name, place and card text here is ORIGINAL (the city of Bigman Bay).
-- Shared by the server game module and the client UI.

local Board = {}

Board.Size = 200 -- studs, square
Board.Corner = 26 -- corner tile size / side tile depth
Board.TileWidth = (Board.Size - 2 * Board.Corner) / 9
Board.TileCount = 40
Board.StartCash = 1500
Board.PaydayBonus = 200
Board.PaydayPos = 1
Board.LockupPos = 11
Board.ChillPos = 21
Board.GoToLockupPos = 31
Board.LockupFee = 50
Board.MaxLockupTurns = 3

-- Colour sets -----------------------------------------------------------------
Board.Groups = {
	{ name = "Mudflats", color = Color3.fromRGB(150, 95, 60), houseCost = 50 },
	{ name = "Seaside", color = Color3.fromRGB(110, 205, 250), houseCost = 50 },
	{ name = "Arcade Row", color = Color3.fromRGB(236, 72, 153), houseCost = 100 },
	{ name = "Food Court", color = Color3.fromRGB(249, 125, 30), houseCost = 100 },
	{ name = "Party District", color = Color3.fromRGB(220, 38, 38), houseCost = 150 },
	{ name = "Sunny Side", color = Color3.fromRGB(250, 210, 30), houseCost = 150 },
	{ name = "Garden Quarter", color = Color3.fromRGB(30, 160, 80), houseCost = 200 },
	{ name = "Bling Heights", color = Color3.fromRGB(70, 60, 210), houseCost = 200 },
}
Board.StationColor = Color3.fromRGB(60, 60, 70)
Board.UtilityColor = Color3.fromRGB(200, 200, 210)

local function street(name, group, price, rent)
	return { kind = "street", name = name, group = group, price = price, rent = rent }
end

-- rent = { base, 1 house, 2, 3, 4, tower }
Board.Tiles = {
	{ kind = "payday", name = "PAYDAY", icon = "💰", sub = "Collect $200 as you pass" }, -- 1
	street("Pebble Path", 1, 60, { 4, 20, 60, 170, 260, 360 }), -- 2
	{ kind = "townhall", name = "Town Hall", icon = "🏛️" }, -- 3
	street("Puddle Lane", 1, 70, { 5, 25, 75, 200, 300, 420 }), -- 4
	{ kind = "tax", name = "Bigman Bay Tax", icon = "🧾", amount = 200 }, -- 5
	{ kind = "station", name = "Ferry Pier", icon = "⛴️", price = 200 }, -- 6
	street("Seagull Street", 2, 100, { 6, 30, 90, 270, 400, 550 }), -- 7
	{ kind = "lucky", name = "Lucky Draw", icon = "🍀" }, -- 8
	street("Sandcastle Ave", 2, 100, { 6, 30, 90, 270, 400, 550 }), -- 9
	street("Flip-Flop Way", 2, 120, { 8, 40, 100, 300, 450, 600 }), -- 10
	{ kind = "lockup", name = "LOCKUP", icon = "🚔", sub = "or just visiting" }, -- 11
	street("Pixel Parade", 3, 140, { 10, 50, 150, 450, 625, 750 }), -- 12
	{ kind = "utility", name = "Bigman Power Co.", icon = "⚡", price = 150 }, -- 13
	street("Joystick Junction", 3, 140, { 10, 50, 150, 450, 625, 750 }), -- 14
	street("High Score Heights", 3, 160, { 12, 60, 180, 500, 700, 900 }), -- 15
	{ kind = "station", name = "Monorail Central", icon = "🚝", price = 200 }, -- 16
	street("Taco Terrace", 4, 180, { 14, 70, 200, 550, 750, 950 }), -- 17
	{ kind = "townhall", name = "Town Hall", icon = "🏛️" }, -- 18
	street("Pizza Plaza", 4, 180, { 14, 70, 200, 550, 750, 950 }), -- 19
	street("Noodle Nook", 4, 200, { 16, 80, 220, 600, 800, 1000 }), -- 20
	{ kind = "chill", name = "CHILL ZONE", icon = "😎", sub = "Kick back. Nothing happens." }, -- 21
	street("Firework Freeway", 5, 220, { 18, 90, 250, 700, 875, 1050 }), -- 22
	{ kind = "lucky", name = "Lucky Draw", icon = "🍀" }, -- 23
	street("Confetti Court", 5, 220, { 18, 90, 250, 700, 875, 1050 }), -- 24
	street("Disco Drive", 5, 240, { 20, 100, 300, 750, 925, 1100 }), -- 25
	{ kind = "station", name = "Blimp Port", icon = "🎈", price = 200 }, -- 26
	street("Sunflower Street", 6, 260, { 22, 110, 330, 800, 975, 1150 }), -- 27
	street("Honeycomb Hill", 6, 260, { 22, 110, 330, 800, 975, 1150 }), -- 28
	{ kind = "utility", name = "Splashworks Water", icon = "💧", price = 150 }, -- 29
	street("Banana Bend", 6, 280, { 24, 120, 360, 850, 1025, 1200 }), -- 30
	{ kind = "gotolockup", name = "BUSTED!", icon = "🚨", sub = "Straight to the Lockup" }, -- 31
	street("Cactus Crescent", 7, 300, { 26, 130, 390, 900, 1100, 1275 }), -- 32
	street("Willow Walk", 7, 300, { 26, 130, 390, 900, 1100, 1275 }), -- 33
	{ kind = "townhall", name = "Town Hall", icon = "🏛️" }, -- 34
	street("Jade Gardens", 7, 320, { 28, 150, 450, 1000, 1200, 1400 }), -- 35
	{ kind = "station", name = "Hyperloop Hub", icon = "🚄", price = 200 }, -- 36
	{ kind = "lucky", name = "Lucky Draw", icon = "🍀" }, -- 37
	street("Diamond Drive", 8, 350, { 35, 175, 500, 1100, 1300, 1500 }), -- 38
	{ kind = "tax", name = "Bling Tax", icon = "💎", amount = 100 }, -- 39
	street("Billionaire Bluff", 8, 400, { 48, 210, 620, 1380, 1680, 1950 }), -- 40
}

Board.StationRent = { 25, 50, 100, 200 }

-- Derived lookups ------------------------------------------------------------
Board.GroupTiles = {} -- group -> array of positions
Board.Ownable = {} -- pos -> true
Board.OwnableList = {} -- array of positions
Board.Stations = {}
Board.Utilities = {}
for g = 1, #Board.Groups do
	Board.GroupTiles[g] = {}
end
for pos, t in ipairs(Board.Tiles) do
	if t.kind == "street" then
		table.insert(Board.GroupTiles[t.group], pos)
	end
	if t.kind == "street" or t.kind == "station" or t.kind == "utility" then
		Board.Ownable[pos] = true
		table.insert(Board.OwnableList, pos)
	end
	if t.kind == "station" then
		table.insert(Board.Stations, pos)
	elseif t.kind == "utility" then
		table.insert(Board.Utilities, pos)
	end
end

function Board.TileColor(pos: number): Color3
	local t = Board.Tiles[pos]
	if t.kind == "street" then
		return Board.Groups[t.group].color
	elseif t.kind == "station" then
		return Board.StationColor
	elseif t.kind == "utility" then
		return Board.UtilityColor
	end
	return Color3.fromRGB(255, 255, 255)
end

function Board.MortgageValue(pos: number): number
	local t = Board.Tiles[pos]
	return math.floor((t.price or 0) / 2)
end

function Board.UnmortgageCost(pos: number): number
	return math.ceil(Board.MortgageValue(pos) * 1.1)
end

function Board.HouseCost(pos: number): number
	local t = Board.Tiles[pos]
	if t.kind ~= "street" then
		return 0
	end
	return Board.Groups[t.group].houseCost
end

-- Geometry (board-local, Y = 0 at board top surface) ---------------------------
-- Returns centre (Vector3), inward unit vector (Vector3), isCorner, side (0..3)
function Board.TileLocal(pos: number)
	local i = pos - 1
	local side = math.floor(i / 10)
	local k = i % 10
	local H = Board.Size / 2
	local C = Board.Corner
	local W = Board.TileWidth
	local cc = H - C / 2
	local along = (k == 0) and 0 or (H - C - (k - 0.5) * W)
	if side == 0 then
		if k == 0 then
			return Vector3.new(cc, 0, cc), Vector3.new(0, 0, -1), true, side
		end
		return Vector3.new(along, 0, cc), Vector3.new(0, 0, -1), false, side
	elseif side == 1 then
		if k == 0 then
			return Vector3.new(-cc, 0, cc), Vector3.new(1, 0, 0), true, side
		end
		return Vector3.new(-cc, 0, along), Vector3.new(1, 0, 0), false, side
	elseif side == 2 then
		if k == 0 then
			return Vector3.new(-cc, 0, -cc), Vector3.new(0, 0, 1), true, side
		end
		return Vector3.new(-along, 0, -cc), Vector3.new(0, 0, 1), false, side
	else
		if k == 0 then
			return Vector3.new(cc, 0, -cc), Vector3.new(-1, 0, 0), true, side
		end
		return Vector3.new(cc, 0, -along), Vector3.new(-1, 0, 0), false, side
	end
end

function Board.Step(pos: number, steps: number): number
	return ((pos - 1 + steps) % Board.TileCount) + 1
end

-- Rules helpers ----------------------------------------------------------------
-- `st` must have fields: owner (pos->seat), houses (pos->n), mortgaged (pos->bool)

function Board.OwnsGroup(st, seat: number, group: number): boolean
	for _, p in ipairs(Board.GroupTiles[group]) do
		if st.owner[p] ~= seat then
			return false
		end
	end
	return true
end

function Board.GroupHasBuildings(st, group: number): boolean
	for _, p in ipairs(Board.GroupTiles[group]) do
		if (st.houses[p] or 0) > 0 then
			return true
		end
	end
	return false
end

function Board.CountOwned(st, seat: number, list): number
	local n = 0
	for _, p in ipairs(list) do
		if st.owner[p] == seat then
			n += 1
		end
	end
	return n
end

-- Rent owed when landing on `pos`. diceTotal used for utilities.
function Board.Rent(st, pos: number, diceTotal: number): number
	local t = Board.Tiles[pos]
	local owner = st.owner[pos]
	if not owner or st.mortgaged[pos] then
		return 0
	end
	if t.kind == "street" then
		local h = st.houses[pos] or 0
		if h > 0 then
			return t.rent[h + 1]
		end
		if Board.OwnsGroup(st, owner, t.group) then
			return t.rent[1] * 2
		end
		return t.rent[1]
	elseif t.kind == "station" then
		local n = Board.CountOwned(st, owner, Board.Stations)
		return Board.StationRent[math.clamp(n, 1, 4)]
	elseif t.kind == "utility" then
		local n = Board.CountOwned(st, owner, Board.Utilities)
		return (n >= 2 and 10 or 4) * diceTotal
	end
	return 0
end

-- Cards ----------------------------------------------------------------------
-- kind: money(amount) | goto(to) | back(n) | lockup | escape | station | utility
--       repairs(house, tower) | payEach(amount) | collectEach(amount)
Board.LuckyCards = {
	{ text = "A seagull steals your sandwich, then drops a wallet. Collect $50!", kind = "money", amount = 50 },
	{ text = "Rocket-skates engaged! Zoom to PAYDAY and collect $200.", kind = "goto", to = 1 },
	{ text = "Catch the nearest transit ride. If it's owned, pay the owner DOUBLE.", kind = "station" },
	{ text = "Sightseeing trip! Advance to Disco Drive.", kind = "goto", to = 25 },
	{ text = "Your dance video went viral. Collect $150 in ad money!", kind = "money", amount = 150 },
	{ text = "Caught speeding on a pogo stick. Fine: $15.", kind = "money", amount = -15 },
	{ text = "Forgot your phone! Go back 3 spaces.", kind = "back", n = 3 },
	{ text = "Jaywalking in a chicken costume? BUSTED. Go straight to the Lockup!", kind = "lockup" },
	{ text = "ESCAPE PASS! Keep this to walk out of the Lockup for free.", kind = "escape" },
	{ text = "Your hamster's startup just went public. Collect $100!", kind = "money", amount = 100 },
	{ text = "You were Mayor of Bigman Bay for a day. Pay every player $50.", kind = "payEach", amount = 50 },
	{ text = "Surprise inspection! Pay $25 per house and $100 per tower.", kind = "repairs", house = 25, tower = 100 },
	{ text = "Teleporter glitch! Advance to Billionaire Bluff.", kind = "goto", to = 40 },
	{ text = "Power cut! Head to the nearest utility. If owned, pay 10x your roll.", kind = "utility" },
	{ text = "Arcade tournament! Advance to Pixel Parade.", kind = "goto", to = 12 },
	{ text = "You tripped over a lucky penny... and a $20 bill. Collect $20.", kind = "money", amount = 20 },
}

Board.TownCards = {
	{ text = "The town fountain malfunctions and sprays coins. Collect $200!", kind = "money", amount = 200 },
	{ text = "Your goldfish needed braces. Pay $50.", kind = "money", amount = -50 },
	{ text = "You sold your legendary sock collection. Collect $50.", kind = "money", amount = 50 },
	{ text = "ESCAPE PASS! Keep this to walk out of the Lockup for free.", kind = "escape" },
	{ text = "Overfed the pigeons (again). BUSTED - go to the Lockup!", kind = "lockup" },
	{ text = "Block party at your place! Collect $10 from every player.", kind = "collectEach", amount = 10 },
	{ text = "Town Hall found an overpayment. Collect $20.", kind = "money", amount = 20 },
	{ text = "You won the sandcastle championship! Collect $100.", kind = "money", amount = 100 },
	{ text = "Grandma mailed you birthday money. Collect $100.", kind = "money", amount = 100 },
	{ text = "Went down the mega-slide too fast. First-aid tent bill: $100.", kind = "money", amount = -100 },
	{ text = "Your robot vacuum ate the couch. Pay $50.", kind = "money", amount = -50 },
	{ text = "You taught a crab to dance. Consulting fee: collect $25.", kind = "money", amount = 25 },
	{ text = "Street repaving! Pay $40 per house and $115 per tower.", kind = "repairs", house = 40, tower = 115 },
	{ text = "Found a super-rare shiny pebble. Collect $10.", kind = "money", amount = 10 },
	{ text = "Town parade starts at PAYDAY. Advance there and collect $200.", kind = "goto", to = 1 },
	{ text = "You inherited a lemonade stand empire. Collect $100.", kind = "money", amount = 100 },
}

return Board
