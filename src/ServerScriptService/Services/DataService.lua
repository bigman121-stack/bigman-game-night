-- Player profiles: coins, XP/levels, wins, owned + equipped cosmetics,
-- daily streak, spins. Saved with DataStoreService (falls back to memory when
-- Studio has no API access, so the game still runs while testing).

local Players = game:GetService("Players")
local DataStoreService = game:GetService("DataStoreService")
local MarketplaceService = game:GetService("MarketplaceService")
local PolicyService = game:GetService("PolicyService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Monetization = require(Shared:WaitForChild("Monetization"))
local Net = require(Shared:WaitForChild("Net"))
local Gifts = require(script.Parent:WaitForChild("Gifts"))

local DataService = {}

local STORE_NAME = "GameNightProfile_v1"
local store: DataStore? = nil
local winsBoard: OrderedDataStore? = nil
do
	local ok, err = pcall(function()
		store = DataStoreService:GetDataStore(STORE_NAME)
		winsBoard = DataStoreService:GetOrderedDataStore("GameNightWins_v1")
	end)
	if not ok then
		warn("[DataService] DataStore unavailable, using memory only:", err)
	end
end

local profiles: { [Player]: any } = {}
local passCache: { [Player]: { [string]: boolean } } = {}
local loadedOk: { [Player]: boolean } = {}

local function defaultProfile()
	local owned = {}
	for slot, items in pairs(Config.Cosmetics) do
		owned[slot] = {}
		for _, item in ipairs(items) do
			if item.price == 0 and not item.robuxOnly and not item.levelOnly and not item.eventReward then
				owned[slot][item.id] = true
			end
		end
	end
	local equipped = {}
	for k, v in pairs(Config.DefaultEquipped) do
		equipped[k] = v
	end
	return {
		version = 1,
		coins = Config.Rewards.startingCoins,
		xp = 0,
		level = 1,
		wins = {},
		played = 0,
		totalWins = 0,
		owned = owned,
		equipped = equipped,
		streak = 0,
		lastDaily = 0,
		lastFreeSpin = 0,
		spins = 1, -- first spin is free
		giftsPaid = {}, -- [gift id] = true once an owner gift (Gifts.lua) was paid
		bought = {}, -- one-time products already bought, e.g. StarterPack
		vipChest = 0, -- last time the VIP Skybox chest was opened
		friendBonus = {}, -- [tostring(friendUserId)] = true once the play-with-a-friend bonus was paid
		-- ProgressService (keys are strings: DataStores dislike sparse arrays)
		quests = {}, -- { day, list, bonusPaid }
		gifts = {}, -- { day, seconds, claimed = { ["1"] = true } }
		levelClaimed = {}, -- ["5"] = true
		playedBy = {}, -- [gameId] = matches finished
		firstMatchDay = 0,
		askedFavorite = false,
		winterGifts = {}, -- gift hunt: { day, found = { g1 = true } }
		seenUpdate = "", -- last Config.Version whose "what's new" screen was shown
	}
end

-- Fill any keys added in later versions.
local function reconcile(p)
	local d = defaultProfile()
	for k, v in pairs(d) do
		if p[k] == nil then
			p[k] = v
		end
	end
	for slot, ids in pairs(d.owned) do
		p.owned[slot] = p.owned[slot] or {}
		for id in pairs(ids) do
			p.owned[slot][id] = true
		end
	end
	for slot, id in pairs(d.equipped) do
		if p.equipped[slot] == nil then
			p.equipped[slot] = id
		end
	end
	return p
end

local function keyFor(player: Player)
	return "u_" .. player.UserId
end

local function setupLeaderstats(player: Player, p)
	local ls = Instance.new("Folder")
	ls.Name = "leaderstats"
	local coins = Instance.new("IntValue")
	coins.Name = "Coins"
	coins.Value = p.coins
	coins.Parent = ls
	local wins = Instance.new("IntValue")
	wins.Name = "Wins"
	wins.Value = p.totalWins
	wins.Parent = ls
	local lvl = Instance.new("IntValue")
	lvl.Name = "Level"
	lvl.Value = p.level
	lvl.Parent = ls
	ls.Parent = player
end

local function refreshLeaderstats(player: Player)
	local p = profiles[player]
	local ls = player:FindFirstChild("leaderstats")
	if not p or not ls then
		return
	end
	local stats: any = ls
	stats.Coins.Value = p.coins
	stats.Wins.Value = p.totalWins
	stats.Level.Value = p.level
end

function DataService.Get(player: Player)
	return profiles[player]
end

function DataService.WaitFor(player: Player, timeout: number?)
	local t0 = os.clock()
	while not profiles[player] and player.Parent and os.clock() - t0 < (timeout or 15) do
		task.wait(0.1)
	end
	return profiles[player]
end

function DataService.HasPass(player: Player, key: string): boolean
	local cache = passCache[player]
	if cache and cache[key] ~= nil then
		return cache[key]
	end
	if Gifts.HasPass(player.UserId, key) then
		return true
	end
	local pass = Monetization.Passes[key]
	if not pass or pass.id == 0 then
		return false
	end
	local ok, owns = pcall(function()
		return MarketplaceService:UserOwnsGamePassAsync(player.UserId, pass.id)
	end)
	local result = ok and owns == true
	if cache then
		cache[key] = result
	end
	return result
end

function DataService.GrantPass(player: Player, key: string)
	if passCache[player] then
		passCache[player][key] = true
	end
	local pass = Monetization.Passes[key]
	local p = profiles[player]
	if pass and pass.grants and p then
		for slot, id in pairs(pass.grants) do
			p.owned[slot] = p.owned[slot] or {}
			p.owned[slot][id] = true
		end
	end
	if key == "VIP" and p then
		p.owned.cardBack = p.owned.cardBack or {}
		p.owned.cardBack.neon = true
	end
	DataService.Push(player)
end

-- Roblox policy: paid random items (Lucky Spins for Robux) must not be offered
-- where they are restricted. Until Roblox answers, treat them as restricted.
local policyCache: { [Player]: boolean } = {}
function DataService.PaidRandomRestricted(player: Player): boolean
	return policyCache[player] ~= false
end
local function loadPolicy(player: Player)
	for attempt = 1, 4 do
		local ok, info = pcall(function()
			return PolicyService:GetPolicyInfoForPlayerAsync(player)
		end)
		if not player.Parent then
			return
		end
		print("[DataService] paid random items restricted:", ok and type(info) == "table" and info.ArePaidRandomItemsRestricted, ok and "" or info)
		if ok and type(info) == "table" then
			policyCache[player] = info.ArePaidRandomItemsRestricted == true
			DataService.Push(player)
			return
		end
		task.wait(attempt * 2)
	end
end

-- Sends the client everything the hub UI needs.
function DataService.Push(player: Player)
	local p = profiles[player]
	if not p then
		return
	end
	if DataService.BeforePush then
		DataService.BeforePush(player, p) -- daily quests/gifts roll over
	end
	refreshLeaderstats(player)
	local passes = {}
	for key in pairs(Monetization.Passes) do
		passes[key] = DataService.HasPass(player, key)
	end
	Net.Get("HubEvent"):FireClient(player, "Profile", {
		coins = p.coins,
		xp = p.xp,
		level = p.level,
		xpNeeded = Config.XPForLevel(p.level),
		totalWins = p.totalWins,
		played = p.played,
		owned = p.owned,
		equipped = p.equipped,
		streak = p.streak,
		lastDaily = p.lastDaily,
		lastFreeSpin = p.lastFreeSpin,
		spins = p.spins,
		passes = passes,
		bought = p.bought,
		quests = p.quests,
		gifts = p.gifts,
		levelClaimed = p.levelClaimed,
		playedBy = p.playedBy,
		askedFavorite = p.askedFavorite,
		winterGifts = p.winterGifts,
		seenUpdate = p.seenUpdate,
		noPaidRandom = DataService.PaidRandomRestricted(player),
		serverTime = os.time(),
	})
end

function DataService.AddCoins(player: Player, amount: number)
	local p = profiles[player]
	if not p then
		return
	end
	p.coins = math.max(0, math.floor(p.coins + amount))
end

-- Returns number of levels gained.
function DataService.AddXP(player: Player, amount: number): number
	local p = profiles[player]
	if not p then
		return 0
	end
	p.xp += math.floor(amount)
	local gained = 0
	while p.xp >= Config.XPForLevel(p.level) do
		p.xp -= Config.XPForLevel(p.level)
		p.level += 1
		gained += 1
		p.coins += 50 * p.level -- level-up bonus
	end
	return gained
end

function DataService.Owns(player: Player, slot: string, id: string): boolean
	local p = profiles[player]
	return p ~= nil and p.owned[slot] ~= nil and p.owned[slot][id] == true
end

function DataService.GiveItem(player: Player, slot: string, id: string)
	local p = profiles[player]
	if not p then
		return
	end
	p.owned[slot] = p.owned[slot] or {}
	p.owned[slot][id] = true
end

function DataService.Equip(player: Player, slot: string, id: string): boolean
	local p = profiles[player]
	if not p or not DataService.Owns(player, slot, id) then
		return false
	end
	p.equipped[slot] = id
	return true
end

function DataService.GetEquipped(player: Player, slot: string): string
	local p = profiles[player]
	if p and p.equipped[slot] then
		return p.equipped[slot]
	end
	return Config.DefaultEquipped[slot]
end

function DataService.RecordResult(player: Player, gameId: string, place: number)
	local p = profiles[player]
	if not p then
		return
	end
	p.played += 1
	if place == 1 then
		p.totalWins += 1
		p.wins[gameId] = (p.wins[gameId] or 0) + 1
	end
end

local function save(player: Player)
	local p = profiles[player]
	if not p or not store or not loadedOk[player] then
		return
	end
	local ok, err = pcall(function()
		(store :: DataStore):UpdateAsync(keyFor(player), function()
			return p
		end)
	end)
	if not ok then
		warn("[DataService] save failed", player.Name, err)
	end
	if winsBoard then
		pcall(function()
			(winsBoard :: OrderedDataStore):SetAsync(keyFor(player), p.totalWins)
		end)
	end
end
DataService.Save = save

local function load(player: Player)
	passCache[player] = {}
	local data = nil
	local ok = true
	if store then
		for attempt = 1, 3 do
			ok, data = pcall(function()
				return (store :: DataStore):GetAsync(keyFor(player))
			end)
			if ok then
				break
			end
			task.wait(attempt)
		end
	end
	if not player.Parent then
		return
	end
	-- If loading failed (not "no data"), never save over their real data.
	loadedOk[player] = ok
	if not ok then
		warn("[DataService] load failed for", player.Name, "- progress this session won't be saved")
	end
	local p = reconcile(type(data) == "table" and data or defaultProfile())
	if type(data) ~= "table" then
		p.seenUpdate = Config.Version -- brand-new players don't need "what's new"
	end
	profiles[player] = p
	setupLeaderstats(player, p)
	-- Passes bought while offline grant their cosmetics now.
	for key in pairs(Monetization.Passes) do
		if DataService.HasPass(player, key) then
			DataService.GrantPass(player, key)
		end
	end
	-- Owner gifts: only when their real save loaded, so it can't pay twice.
	local giftCoins, giftSpins
	if ok then
		giftCoins, giftSpins = Gifts.Pay(player.UserId, p)
	end
	DataService.Push(player)
	task.spawn(loadPolicy, player)
	if giftCoins then
		task.spawn(DataService.Save, player)
		task.delay(12, function()
			if player.Parent then
				local ev = Net.Get("HubEvent")
				ev:FireClient(player, "Celebrate", { text = "🎁 YOU GOT A GIFT!" })
				ev:FireClient(player, "Toast", { text = ("🎁 Every pass, +%d coins and +%d spins. Enjoy!"):format(giftCoins, giftSpins), kind = "good" })
			end
		end)
	end
end

-- Top players for the hub leaderboard: { {name, wins}, ... }
function DataService.TopWins(count: number)
	local out = {}
	if not winsBoard then
		for plr, p in pairs(profiles) do
			table.insert(out, { name = plr.DisplayName, wins = p.totalWins })
		end
		table.sort(out, function(a, b)
			return a.wins > b.wins
		end)
		return out
	end
	local ok, pages = pcall(function()
		return (winsBoard :: OrderedDataStore):GetSortedAsync(false, count)
	end)
	if not ok then
		return out
	end
	for _, entry in ipairs(pages:GetCurrentPage()) do
		local userId = tonumber(string.sub(entry.key, 3))
		local name = "Player"
		if userId then
			local okName, n = pcall(function()
				return Players:GetNameFromUserIdAsync(userId)
			end)
			if okName then
				name = n
			end
		end
		table.insert(out, { name = name, wins = entry.value })
	end
	return out
end

function DataService.Init()
	Players.PlayerAdded:Connect(load)
	for _, plr in ipairs(Players:GetPlayers()) do
		task.spawn(load, plr)
	end
	Players.PlayerRemoving:Connect(function(player)
		save(player)
		profiles[player] = nil
		passCache[player] = nil
		policyCache[player] = nil
		loadedOk[player] = nil
	end)
	game:BindToClose(function()
		local threads = 0
		for _, plr in ipairs(Players:GetPlayers()) do
			threads += 1
			task.spawn(function()
				save(plr)
				threads -= 1
			end)
		end
		local t0 = os.clock()
		while threads > 0 and os.clock() - t0 < 25 do
			task.wait(0.2)
		end
	end)
	task.spawn(function()
		while true do
			task.wait(120)
			for _, plr in ipairs(Players:GetPlayers()) do
				task.spawn(save, plr)
			end
		end
	end)
end

return DataService
