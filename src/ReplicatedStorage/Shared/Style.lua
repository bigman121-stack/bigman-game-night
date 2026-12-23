-- Visual style rules shared by server and client.
--
-- Neon on big surfaces (portal pads, the spin wheel, balls, game tiles) glowed
-- so hard it washed out the screen. This watches the workspace and keeps
-- every neon part neon, but dims the colour of LARGE ones so they glow softly.
-- Thin neon (floor seams, rails, outlines, small bulbs) stays full brightness.
--
--   Style.TameNeon(workspace)   -- call once on the server AND once on the client
--
-- Tuning: NeonDim 1 = original glow, 0 = black. NeonMaxThickness = how thick
-- (middle dimension, studs) a part can be before it is dimmed.

local Style = {}

Style.NeonMaxThickness = 2.5
Style.NeonDim = 0.6

local ATTR = "NeonDimmedTo" -- the colour we set; replicates, so the client never dims twice

local function isLarge(part: BasePart): boolean
	local s = part.Size
	local dims = { s.X, s.Y, s.Z }
	table.sort(dims)
	return dims[2] > Style.NeonMaxThickness
end

local function dim(part: BasePart)
	if part.Material ~= Enum.Material.Neon then
		return
	end
	-- Part colours are stored as 0-255 bytes, so compare with a tolerance
	-- (an exact compare would re-dim forever and fade the part to black).
	local c = part.Color
	local was = part:GetAttribute(ATTR)
	if typeof(was) == "Color3" and math.abs(was.R - c.R) < 0.01 and math.abs(was.G - c.G) < 0.01 and math.abs(was.B - c.B) < 0.01 then
		return -- already dimmed, and nobody has recoloured it since
	end
	local k = Style.NeonDim
	local new = Color3.fromRGB(math.floor(c.R * 255 * k + 0.5), math.floor(c.G * 255 * k + 0.5), math.floor(c.B * 255 * k + 0.5))
	part:SetAttribute(ATTR, new)
	part.Color = new
end

local function watch(inst: Instance)
	if not inst:IsA("BasePart") then
		return
	end
	local part = inst :: BasePart
	if not isLarge(part) then
		return
	end
	dim(part)
	task.defer(dim, part)
	-- games recolour tiles/pads (dance floor, highlights): dim those too
	part:GetPropertyChangedSignal("Color"):Connect(function()
		dim(part)
	end)
	part:GetPropertyChangedSignal("Material"):Connect(function()
		dim(part)
	end)
end

local watching: { [Instance]: boolean } = {}

function Style.TameNeon(root: Instance)
	if watching[root] then
		return
	end
	watching[root] = true
	for _, d in ipairs(root:GetDescendants()) do
		watch(d)
	end
	root.DescendantAdded:Connect(watch)
end

return Style
