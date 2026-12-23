-- Client side of the winter event: snowfall around the camera while you're in
-- the hub, twinkling tree lights, and hiding the gifts you already found.

local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))

local Seasonal = {}

local started = false
local inHub = true
local flakes: ParticleEmitter? = nil
local found: { [string]: boolean } = {}
local watchedGifts: Instance? = nil

local function buildCloud()
	local p = Instance.new("Part")
	p.Name = "SnowCloud"
	p.Anchored = true
	p.CanCollide = false
	p.CanTouch = false
	p.CanQuery = false
	p.Transparency = 1
	p.Size = Vector3.new(110, 1, 110)
	local e = Instance.new("ParticleEmitter")
	e.EmissionDirection = Enum.NormalId.Bottom
	e.Rate = 140
	e.Lifetime = NumberRange.new(5, 7)
	e.Speed = NumberRange.new(6, 9)
	e.SpreadAngle = Vector2.new(18, 18)
	e.Size = NumberSequence.new(0.35)
	e.Rotation = NumberRange.new(0, 360)
	e.Color = ColorSequence.new(Color3.new(1, 1, 1))
	e.Transparency = NumberSequence.new(0.15, 0.6)
	e.LightEmission = 0.4
	e.Enabled = inHub
	e.Parent = p
	p.Parent = workspace
	flakes = e
	RunService.Heartbeat:Connect(function()
		local cam = workspace.CurrentCamera
		if cam and e.Enabled then
			p.CFrame = CFrame.new(cam.CFrame.Position + Vector3.new(0, 28, 0))
		end
	end)
end

local function setGiftVisible(model: Instance, visible: boolean)
	for _, d in ipairs(model:GetDescendants()) do
		if d:IsA("BasePart") and d.Name ~= "Trigger" then
			d.Transparency = visible and 0 or 1
		elseif d:IsA("ParticleEmitter") or d:IsA("PointLight") then
			d.Enabled = visible
		end
	end
end

local function refreshGifts()
	local hub = workspace:FindFirstChild("Hub")
	local winter = hub and hub:FindFirstChild("Winter")
	local gifts = winter and winter:FindFirstChild("Gifts")
	if not gifts then
		return
	end
	if gifts ~= watchedGifts then
		-- a new day's folder: its models may still be arriving
		watchedGifts = gifts
		gifts.DescendantAdded:Connect(function(d)
			local model = d:FindFirstAncestorOfClass("Model")
			if model and found[model.Name] then
				task.defer(setGiftVisible, model, false)
			end
		end)
	end
	for _, model in ipairs(gifts:GetChildren()) do
		setGiftVisible(model, not found[model.Name])
	end
end

-- How many of today's gifts this player has found.
function Seasonal.FoundCount(hunt): number
	local n = 0
	for _ in pairs(hunt and hunt.found or {}) do
		n += 1
	end
	return n
end

-- Call with profile.winterGifts whenever the profile changes.
function Seasonal.ApplyGifts(hunt)
	found = hunt and hunt.found or {}
	refreshGifts()
end

-- Snow only falls in the hub; arenas have their own look (and roofs).
function Seasonal.SetInHub(value: boolean)
	inHub = value
	if flakes then
		flakes.Enabled = value
		if not value then
			flakes:Clear()
		end
	end
end

function Seasonal.Start(now: number)
	if started or not Config.EventActive(now) then
		return
	end
	started = true
	buildCloud()
	task.spawn(function()
		local hub = workspace:WaitForChild("Hub", 30)
		local winter = hub and hub:WaitForChild("Winter", 30)
		if not winter then
			return
		end
		-- today's gifts are swapped out at midnight UTC
		winter.ChildAdded:Connect(function(c)
			if c.Name == "Gifts" then
				task.defer(refreshGifts)
			end
		end)
		refreshGifts()
		local step = 0
		while winter.Parent do
			step += 1
			if inHub then
				local n = 0
				for _, d in ipairs(winter:GetChildren()) do
					if d.Name == "TreeBulb" then
						n += 1
						d.Material = (n + step) % 3 == 0 and Enum.Material.SmoothPlastic or Enum.Material.Neon
					end
				end
			end
			task.wait(0.7)
		end
	end)
end

return Seasonal
