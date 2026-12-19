--[[
	AirRiders greybox prototype builder.

	Run it in Studio (Edit mode) from the Command Bar or through MCP execute_luau.
	It deletes Workspace.Prototype and rebuilds it, so it's safe to rerun after
	changing the numbers below. Not synced by Rojo; nothing here runs in-game.

	Floor is the Baseplate top (Y = 0). Spawn is at the origin.
	Layout: Jump height +Z, Gaps/combos -Z, Slopes/stairs +X, Parkour -X,
	scale references next to the spawn.
]]

local Workspace = game:GetService("Workspace")
local StarterPlayer = game:GetService("StarterPlayer")

local JUMP = StarterPlayer.CharacterUseJumpPower
		and (StarterPlayer.CharacterJumpPower ^ 2) / (2 * Workspace.Gravity)
	or StarterPlayer.CharacterJumpHeight

local GREY = Color3.fromRGB(163, 162, 165)
local DARK = Color3.fromRGB(91, 93, 105)
local WHITE = Color3.fromRGB(240, 240, 240)
local ACCENT = {
	jump = Color3.fromRGB(80, 140, 230),
	gap = Color3.fromRGB(230, 150, 60),
	combo = Color3.fromRGB(200, 90, 200),
	slope = Color3.fromRGB(90, 190, 110),
	parkour = Color3.fromRGB(220, 80, 80),
	scale = Color3.fromRGB(230, 210, 70),
}

local function fmt(n)
	if n == math.floor(n) then
		return tostring(n)
	end
	return string.format("%.1f", n)
end

local function part(parent, name, size, cframe, color)
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = cframe
	p.Anchored = true
	p.Material = Enum.Material.SmoothPlastic
	p.Color = color or GREY
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

-- Floating label above a part (world-space offset, so rotated parts work too).
local function sign(p, text, height, width, color)
	local b = Instance.new("BillboardGui")
	b.Name = "Label"
	b.Size = UDim2.new(width or 8, 0, 2, 0)
	b.StudsOffsetWorldSpace = Vector3.new(0, height or (p.Size.Y / 2 + 2), 0)
	b.MaxDistance = 160
	b.LightInfluence = 0
	b.Adornee = p
	local t = Instance.new("TextLabel")
	t.Size = UDim2.fromScale(1, 1)
	t.BackgroundTransparency = 1
	t.TextScaled = true
	t.Font = Enum.Font.GothamBold
	t.TextColor3 = color or WHITE
	t.TextStrokeTransparency = 0.2
	t.Text = text
	t.Parent = b
	b.Parent = p
	return b
end

local function zone(root, name, titlePos, title, color)
	local f = Instance.new("Folder")
	f.Name = name
	f.Parent = root
	local post = part(f, "Title", Vector3.new(1, 10, 1), CFrame.new(titlePos + Vector3.new(0, 5, 0)), color)
	sign(post, title, 7, 26, color)
	return f
end

-- Rebuild -----------------------------------------------------------------
local old = Workspace:FindFirstChild("Prototype")
if old then
	old:Destroy()
end
local root = Instance.new("Folder")
root.Name = "Prototype"

-- 1. Jump height (+Z) --------------------------------------------------------
do
	local f = zone(root, "1_JumpHeight", Vector3.new(-42, 0, 40), string.format("JUMP HEIGHT  (jump = %s studs)", fmt(JUMP)), ACCENT.jump)
	local heights = { 2, 4, 6, 7, 7.5, 8, 10 }
	for i, h in heights do
		local x = -30 + (i - 1) * 10
		local ok = h <= JUMP
		local p = part(f, "H" .. fmt(h), Vector3.new(6, h, 6), CFrame.new(x, h / 2, 40), ok and ACCENT.jump or DARK)
		sign(p, string.format("H %s %s", fmt(h), ok and "✓" or "✗"))
	end
end
task.wait()

-- Floor ruler: alternating 1-stud segments between two points along -Z.
local function ruler(parent, x, zStart, length)
	for s = 0, length - 1 do
		part(parent, "Tick", Vector3.new(2, 0.1, 1), CFrame.new(x, 0.05, zStart - s - 0.5), s % 2 == 0 and WHITE or DARK)
	end
end

-- 2. Gap distance (-Z) ---------------------------------------------------------
do
	local f = zone(root, "2_Gaps", Vector3.new(-42, 0, -28), "GAP DISTANCE  (edge to edge, 6 studs up)", ACCENT.gap)
	local gaps = { 6, 8, 10, 12, 14, 16, 20 }
	local h, w = 6, 6
	for i, g in gaps do
		local x = -30 + (i - 1) * 10
		local z0 = -30
		local a = part(f, "Gap" .. g .. "_Start", Vector3.new(w, h, w), CFrame.new(x, h / 2, z0), GREY)
		local b = part(f, "Gap" .. g .. "_End", Vector3.new(w, h, w), CFrame.new(x, h / 2, z0 - w - g), ACCENT.gap)
		sign(a, "Gap " .. g)
		sign(b, "Gap " .. g)
		ruler(f, x, z0 - w / 2, g)
	end
end
task.wait()

-- 3. Height + gap combos (-Z, right of the gaps) -------------------------------
do
	local f = zone(root, "3_Combos", Vector3.new(42, 0, -28), "UP + ACROSS  (10-stud gap)", ACCENT.combo)
	local base, gap, w = 6, 10, 6
	for i, rise in { 2, 4, 6 } do
		local x = 50 + (i - 1) * 10
		local z0 = -30
		local a = part(f, "Rise" .. rise .. "_Start", Vector3.new(w, base, w), CFrame.new(x, base / 2, z0), GREY)
		local th = base + rise
		local b = part(f, "Rise" .. rise .. "_End", Vector3.new(w, th, w), CFrame.new(x, th / 2, z0 - w - gap), ACCENT.combo)
		sign(a, "Start " .. base)
		sign(b, string.format("↑%d →%d", rise, gap))
		ruler(f, x, z0 - w / 2, gap)
	end
end
task.wait()

-- 4. Slopes and stairs (+X) -------------------------------------------------------
do
	local f = zone(root, "4_SlopesStairs", Vector3.new(40, 0, 30), "SLOPES + STAIRS", ACCENT.slope)
	local L, w = 20, 6
	for i, deg in { 15, 30, 45, 60, 75 } do
		local z = 22 - (i - 1) * 10
		local x0 = 40
		local t = math.rad(deg)
		local cf = CFrame.new(x0 + (L / 2) * math.cos(t), (L / 2) * math.sin(t), z) * CFrame.Angles(0, 0, t)
		local r = part(f, "Ramp" .. deg, Vector3.new(L, 1, w), cf, ACCENT.slope)
		sign(r, string.format("%d°  (top %s)", deg, fmt(math.floor(L * math.sin(t) * 10 + 0.5) / 10)), L / 2 * math.sin(t) + 3)
	end
	for i, step in { 1, 2, 3 } do
		local z = -30 - (i - 1) * 10 + 0
		local x0 = 70
		local tread = 2
		for s = 1, 8 do
			local h = s * step
			part(f, "Step" .. step .. "_" .. s, Vector3.new(tread, h, w), CFrame.new(x0 + (s - 1) * tread, h / 2, z + 60), s % 2 == 0 and ACCENT.slope or GREY)
		end
		local first = f:FindFirstChild("Step" .. step .. "_1")
		sign(first, "Step " .. step, 4)
	end
end
task.wait()

-- 5. Parkour spiral to a tower (-X) ------------------------------------------------
do
	local f = zone(root, "5_Parkour", Vector3.new(-40, 0, 12), "PARKOUR  (+5 per jump)", ACCENT.parkour)
	local center = Vector3.new(-70, 0, 0)
	local radius, count, rise = 20, 12, 5
	for i = 1, count do
		local a = math.rad(i * 30)
		local h = i * rise
		local s = i == count and 10 or math.max(3, 8 - (i - 1) * 0.5)
		local pos = center + Vector3.new(math.cos(a) * radius, h / 2, math.sin(a) * radius)
		local p = part(f, string.format("P%02d", i), Vector3.new(s, h, s), CFrame.new(pos), i % 2 == 0 and ACCENT.parkour or GREY)
		sign(p, i == count and string.format("TOP %d", h) or string.format("%d", h))
	end
end
task.wait()

-- 6. Scale references next to the spawn ----------------------------------------------
do
	local f = zone(root, "6_Scale", Vector3.new(14, 0, 14), "SCALE", ACCENT.scale)
	local poleX, poleZ = 10, 10
	part(f, "HeightPole", Vector3.new(1, 100, 1), CFrame.new(poleX, 50, poleZ), DARK)
	for y = 5, 100, 5 do
		local band = part(f, "Mark" .. y, Vector3.new(2, 0.3, 2), CFrame.new(poleX, y, poleZ), y % 10 == 0 and ACCENT.scale or WHITE)
		if y % 10 == 0 then
			sign(band, tostring(y), 0, 4, ACCENT.scale)
		end
	end
	-- 10x10 floor square outline
	local cx, cz = -14, 14
	for _, e in {
		{ Vector3.new(10, 0.1, 0.4), Vector3.new(0, 0, 5) },
		{ Vector3.new(10, 0.1, 0.4), Vector3.new(0, 0, -5) },
		{ Vector3.new(0.4, 0.1, 10), Vector3.new(5, 0, 0) },
		{ Vector3.new(0.4, 0.1, 10), Vector3.new(-5, 0, 0) },
	} do
		part(f, "Square10", e[1], CFrame.new(cx + e[2].X, 0.05, cz + e[2].Z), ACCENT.scale)
	end
	local sq = part(f, "Square10_Center", Vector3.new(0.5, 0.1, 0.5), CFrame.new(cx, 0.05, cz), ACCENT.scale)
	sign(sq, "10 x 10", 1)
	local cube = part(f, "Cube5", Vector3.new(5, 5, 5), CFrame.new(14, 2.5, -12), ACCENT.scale)
	sign(cube, "5 x 5 x 5")
end

root.Parent = Workspace
return "Prototype built"
