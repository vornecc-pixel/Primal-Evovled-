--!nonstrict
-- PE_Creature: creature ESP (Drawing), target card + 3D preview (GUI parented to gethui, never PlayerGui).
-- Palette and layout follow the game's own BadWaveCreatureLabel panel (read live: bg 6,38,43 / accent 0,146,138 /
-- bar bg 4,24,27 / torpor 138,59,151 / imprint 196,110,214 / taming 185,138,74).
-- Data: model attributes Species, Level, State, Owner, OwnerName, TameName, Torpor, MaxTorpor, HpShare, CreatureId, Female
-- and Client.CreatureHealth.snapshot() for absolute HP. Hitbox is the oriented bounds part.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LP = Players.LocalPlayer
local GENV = getgenv()
if GENV.PE_Creature and type(GENV.PE_Creature.Unload) == "function" then pcall(GENV.PE_Creature.Unload) end

local PAL = {
	Panel = Color3.fromRGB(6, 38, 43),
	Accent = Color3.fromRGB(0, 146, 138),
	AccentHi = Color3.fromRGB(0, 190, 176),
	BarBg = Color3.fromRGB(4, 24, 27),
	Torpor = Color3.fromRGB(138, 59, 151),
	Imprint = Color3.fromRGB(196, 110, 214),
	Taming = Color3.fromRGB(185, 138, 74),
	Female = Color3.fromRGB(60, 200, 232),
	Male = Color3.fromRGB(120, 160, 255),
	Text = Color3.fromRGB(254, 254, 255),
	Dim = Color3.fromRGB(211, 228, 221),
	Black = Color3.fromRGB(0, 0, 0),
}

local CE = { Unloaded = false }
CE.Options = {
	Enabled = true,
	MaxDistance = 800,
	MinLevel = 1,
	MaxEntries = 40,
	ShowWild = true,
	ShowTamed = true,
	ShowDead = false,
	ShowBox = true,
	BoxStyle = "Corner", -- "Corner" | "Bounds"
	ShowName = true,
	ShowLevel = true,
	ShowDistance = true,
	ShowHealthBar = true,
	ShowHealthText = true,
	ShowTorporBar = true,
	ShowOwner = true,
	ShowState = true,
	ShowTracer = false,
	ShowHeadDot = false,
	TextSize = 13,
	WildColor = Color3.fromRGB(255, 165, 80),
	TamedColor = Color3.fromRGB(110, 225, 255),
	KOColor = Color3.fromRGB(255, 225, 90),
	AlphaColor = Color3.fromRGB(255, 45, 45),
	AlphaAlways = true,
	-- card
	CardEnabled = true,
	CardOnlyInFov = true,
	CardFov = 220,
}

-- Set by the host script: return false to hide a creature (species whitelist etc).
CE.Filter = nil
-- Set by the host script: return true if the creature counts as an alpha.
CE.IsAlpha = function(model, key)
	return model:GetAttribute("Alpha") == true or key:find("alpha") ~= nil or key == "dodorex"
end

-- Helpers --------------------------------------------------------------------------------------------------
-- parent a ScreenGui where it survives: hidden container -> CoreGui -> PlayerGui.
-- Some executors lack CoreGui (Plugin capability) and some lack gethui entirely,
-- so the actual assignment is what gets tested, never assumed.
local function parentGui(g)
	local ok, h = pcall(function() return gethui and gethui() end)
	if ok and h and pcall(function() g.Parent = h end) then return end
	if pcall(function() g.Parent = game:GetService("CoreGui") end) then return end
	g.Parent = LP:WaitForChild("PlayerGui")
end

local function title(s)
	s = tostring(s or "")
	return (s:gsub("_", " "):gsub("(%a)([%w]*)", function(a, b) return a:upper() .. b:lower() end))
end

local function clamp01(x) return math.clamp(x, 0, 1) end

local healthSnap, healthAt = {}, 0
local function hpOf(model)
	local now = os.clock()
	if now - healthAt > 0.5 then
		healthAt = now
		pcall(function()
			local snap = require(ReplicatedStorage.BadWave.Client.CreatureHealth).snapshot()
			if type(snap) == "table" then healthSnap = snap end
		end)
	end
	local id = tonumber(model:GetAttribute("CreatureId"))
	local rec = id and healthSnap[id]
	if type(rec) == "table" and type(rec[1]) == "number" and type(rec[2]) == "number" and rec[2] > 0 then
		return rec[1], rec[2], clamp01(rec[1] / rec[2])
	end
	local share = tonumber(model:GetAttribute("HpShare"))
	if share then return nil, nil, clamp01(share) end
	return nil, nil, 1
end

local function readInfo(model)
	local species = tostring(model:GetAttribute("Species") or model.Name)
	local key = species:lower()
	local owner = tostring(model:GetAttribute("Owner") or "w")
	local state = tostring(model:GetAttribute("State") or "")
	local tor = tonumber(model:GetAttribute("Torpor")) or 0
	local maxTor = tonumber(model:GetAttribute("MaxTorpor")) or 0
	local hp, maxHp, hpRatio = hpOf(model)
	return {
		species = species, key = key, name = title(species), level = tonumber(model:GetAttribute("Level")) or 1,
		owner = owner, tamed = owner ~= "w" and owner ~= "", ownerName = tostring(model:GetAttribute("OwnerName") or ""),
		tameName = tostring(model:GetAttribute("TameName") or ""), state = state, dead = state == "Dead", ko = state == "Unconscious",
		torpor = tor, maxTorpor = maxTor, torRatio = maxTor > 0 and clamp01(tor / maxTor) or 0,
		hp = hp, maxHp = maxHp, hpRatio = hpRatio, female = model:GetAttribute("Female") == true,
		alpha = CE.IsAlpha(model, key),
	}
end
CE.ReadInfo = readInfo

-- readInfo does ~12 attribute reads per call; caching it briefly keeps per-frame
-- ESP smooth (positions still update every frame) without re-reading attributes
-- for every creature on every render step.
local infoCache = {} -- model -> { t = clock, info = info }
local function infoFor(model, now)
	local c = infoCache[model]
	if c and now - c.t < 0.2 then return c.info end
	local info = readInfo(model)
	infoCache[model] = { t = now, info = info }
	return info
end

-- World ESP ------------------------------------------------------------------------------------------------
local SIGNS = {
	Vector3.new(-1, -1, -1), Vector3.new(1, -1, -1), Vector3.new(1, 1, -1), Vector3.new(-1, 1, -1),
	Vector3.new(-1, -1, 1), Vector3.new(1, -1, 1), Vector3.new(1, 1, 1), Vector3.new(-1, 1, 1),
}

local allDrawings = {}
local function draw(kind, props)
	local ok, o = pcall(Drawing.new, kind)
	if not ok or not o then return nil end
	for k, v in pairs(props or {}) do pcall(function() o[k] = v end) end
	o.Visible = false
	table.insert(allDrawings, o)
	return o
end

local entries = {}
local creatureList, creatureListAt = {}, 0

local function newEntry()
	local e = {}
	e.boxO = draw("Square", { Thickness = 3, Filled = false, Color = PAL.Black, Transparency = 0.7 })
	e.box = draw("Square", { Thickness = 1.5, Filled = false })
	e.cO, e.c = {}, {}
	for i = 1, 8 do
		e.cO[i] = draw("Line", { Thickness = 3.5, Color = PAL.Black, Transparency = 0.7 })
		e.c[i] = draw("Line", { Thickness = 1.5 })
	end
	e.hpBg = draw("Square", { Filled = true, Color = PAL.BarBg, Transparency = 0.8 })
	e.hpFill = draw("Square", { Filled = true, Transparency = 1 })
	e.torBg = draw("Square", { Filled = true, Color = PAL.BarBg, Transparency = 0.8 })
	e.torFill = draw("Square", { Filled = true, Color = PAL.Torpor, Transparency = 1 })
	e.name = draw("Text", { Center = true, Outline = true, Font = 2 })
	e.sub = draw("Text", { Center = true, Outline = true, Font = 2, Color = PAL.Dim })
	e.hpText = draw("Text", { Center = false, Outline = true, Font = 2 })
	e.tracer = draw("Line", { Thickness = 1 })
	e.head = draw("Circle", { Filled = true, NumSides = 12 })
	return e
end

local function hideEntry(e)
	if not e then return end
	for _, k in ipairs({ "boxO", "box", "hpBg", "hpFill", "torBg", "torFill", "name", "sub", "hpText", "tracer", "head" }) do
		if e[k] then e[k].Visible = false end
	end
	for i = 1, 8 do
		if e.c[i] then e.c[i].Visible = false end
		if e.cO[i] then e.cO[i].Visible = false end
	end
end

local function boundsOf(cam, part)
	local cf, half = part.CFrame, part.Size * 0.5
	local minX, minY, maxX, maxY = math.huge, math.huge, -math.huge, -math.huge
	local any = false
	for _, s in ipairs(SIGNS) do
		local v, on = cam:WorldToViewportPoint((cf * CFrame.new(half * s)).Position)
		if v.Z > 0 then
			any = true
			if v.X < minX then minX = v.X end
			if v.Y < minY then minY = v.Y end
			if v.X > maxX then maxX = v.X end
			if v.Y > maxY then maxY = v.Y end
		end
	end
	if not any then return nil end
	return minX, minY, maxX, maxY
end

local function colorFor(i)
	local o = CE.Options
	if i.alpha then return o.AlphaColor end
	if i.ko then return o.KOColor end
	if i.tamed then return o.TamedColor end
	return o.WildColor
end

local function drawCorner(e, x1, y1, x2, y2, col)
	local w, h = x2 - x1, y2 - y1
	local L = math.clamp(math.min(w, h) * 0.28, 6, 18)
	local segs = {
		{ x1, y1, x1 + L, y1 }, { x1, y1, x1, y1 + L }, { x2, y1, x2 - L, y1 }, { x2, y1, x2, y1 + L },
		{ x1, y2, x1 + L, y2 }, { x1, y2, x1, y2 - L }, { x2, y2, x2 - L, y2 }, { x2, y2, x2, y2 - L },
	}
	for i, s in ipairs(segs) do
		local o, l = e.cO[i], e.c[i]
		o.From, o.To, o.Visible = Vector2.new(s[1], s[2]), Vector2.new(s[3], s[4]), true
		l.From, l.To, l.Color, l.Visible = Vector2.new(s[1], s[2]), Vector2.new(s[3], s[4]), col, true
	end
end

local function renderEntry(e, cam, vp, model, part, i, dist)
	local o = CE.Options
	local x1, y1, x2, y2 = boundsOf(cam, part)
	if not x1 then hideEntry(e) return end
	local w, h = x2 - x1, y2 - y1
	if w < 2 or h < 2 or w > vp.X * 3 then hideEntry(e) return end
	local col = colorFor(i)
	local ts = o.TextSize

	if o.ShowBox then
		if o.BoxStyle == "Corner" then
			e.box.Visible, e.boxO.Visible = false, false
			drawCorner(e, x1, y1, x2, y2, col)
		else
			for k = 1, 8 do e.c[k].Visible, e.cO[k].Visible = false, false end
			e.boxO.Position, e.boxO.Size, e.boxO.Visible = Vector2.new(x1, y1), Vector2.new(w, h), true
			e.box.Position, e.box.Size, e.box.Color, e.box.Visible = Vector2.new(x1, y1), Vector2.new(w, h), col, true
		end
	else
		e.box.Visible, e.boxO.Visible = false, false
		for k = 1, 8 do e.c[k].Visible, e.cO[k].Visible = false, false end
	end

	if o.ShowHealthBar and not i.dead then
		local bx = x1 - 6
		e.hpBg.Position, e.hpBg.Size, e.hpBg.Visible = Vector2.new(bx - 1, y1 - 1), Vector2.new(4, h + 2), true
		local fh = math.max(1, h * i.hpRatio)
		e.hpFill.Position, e.hpFill.Size = Vector2.new(bx, y2 - fh), Vector2.new(2, fh)
		e.hpFill.Color = Color3.fromRGB(255, 70, 70):Lerp(PAL.AccentHi, i.hpRatio)
		e.hpFill.Visible = true
		if o.ShowHealthText and i.hp then
			e.hpText.Text = tostring(math.floor(i.hp))
			e.hpText.Size = ts - 3
			e.hpText.Position = Vector2.new(bx - 14 - #e.hpText.Text * 3, y2 - fh - 5)
			e.hpText.Color = PAL.Text
			e.hpText.Visible = true
		else
			e.hpText.Visible = false
		end
	else
		e.hpBg.Visible, e.hpFill.Visible, e.hpText.Visible = false, false, false
	end

	if o.ShowTorporBar and i.maxTorpor > 0 then
		local by = y2 + 3
		e.torBg.Position, e.torBg.Size, e.torBg.Visible = Vector2.new(x1 - 1, by - 1), Vector2.new(w + 2, 5), true
		e.torFill.Position, e.torFill.Size = Vector2.new(x1, by), Vector2.new(math.max(1, w * i.torRatio), 3)
		e.torFill.Visible = i.torRatio > 0.005
	else
		e.torBg.Visible, e.torFill.Visible = false, false
	end

	local cx = (x1 + x2) * 0.5
	if o.ShowName then
		local t = (i.alpha and "ALPHA " or "") .. i.name
		if o.ShowLevel then t ..= "  Lv" .. i.level end
		e.name.Text, e.name.Size, e.name.Color = t, ts, col
		e.name.Position, e.name.Visible = Vector2.new(cx, y1 - ts - 5), true
	else
		e.name.Visible = false
	end

	local parts = {}
	if o.ShowDistance then parts[#parts + 1] = math.floor(dist) .. "m" end
	if o.ShowState and (i.ko or i.dead) then parts[#parts + 1] = i.dead and "DEAD" or "KO" end
	if o.ShowOwner and i.tamed then
		parts[#parts + 1] = i.tameName ~= "" and i.tameName or (i.ownerName ~= "" and i.ownerName or i.owner)
	end
	if #parts > 0 then
		e.sub.Text, e.sub.Size = table.concat(parts, "  "), ts - 1
		e.sub.Position = Vector2.new(cx, y2 + ((o.ShowTorporBar and i.maxTorpor > 0) and 9 or 3))
		e.sub.Visible = true
	else
		e.sub.Visible = false
	end

	if o.ShowTracer then
		e.tracer.From, e.tracer.To = Vector2.new(vp.X * 0.5, vp.Y), Vector2.new(cx, y2)
		e.tracer.Color, e.tracer.Visible = col, true
	else
		e.tracer.Visible = false
	end
	if o.ShowHeadDot then
		e.head.Position, e.head.Radius, e.head.Color, e.head.Visible = Vector2.new(cx, y1 + h * 0.18), 3, col, true
	else
		e.head.Visible = false
	end
end

local function step()
	local o = CE.Options
	local cam = workspace.CurrentCamera
	if not cam or not o.Enabled then
		for _, e in pairs(entries) do hideEntry(e) end
		return
	end
	local now = os.clock()
	if now - creatureListAt > 0.4 then
		creatureListAt = now
		local f = workspace:FindFirstChild("BadWaveCreatures")
		creatureList = f and f:GetChildren() or {}
		-- drop info-cache entries for creatures that no longer exist
		local alive = {}
		for _, m in ipairs(creatureList) do alive[m] = true end
		for m in pairs(infoCache) do
			if not alive[m] then infoCache[m] = nil end
		end
	end
	local camPos = cam.CFrame.Position
	local vp = cam.ViewportSize
	local cands = {}
	for _, m in ipairs(creatureList) do
		local part = m.Parent and m:IsA("Model") and m:FindFirstChild("Hitbox")
		if part and part:IsA("BasePart") then
			local d = (part.Position - camPos).Magnitude
			local info = infoFor(m, now)
			local want = (info.tamed and o.ShowTamed or (not info.tamed and o.ShowWild)) and (o.ShowDead or not info.dead)
			if want and info.level >= o.MinLevel and (d <= o.MaxDistance or (info.alpha and o.AlphaAlways)) then
				if not CE.Filter or CE.Filter(m, info) then
					cands[#cands + 1] = { m = m, p = part, i = info, d = d }
				end
			end
		end
	end
	table.sort(cands, function(a, b) return a.d < b.d end)
	local used = {}
	for n = 1, math.min(#cands, o.MaxEntries) do
		local c = cands[n]
		local e = entries[c.m]
		if not e then e = newEntry() entries[c.m] = e end
		used[c.m] = true
		renderEntry(e, cam, vp, c.m, c.p, c.i, c.d)
	end
	for m, e in pairs(entries) do
		if not used[m] then
			hideEntry(e)
			if not m.Parent then
				for _, k in ipairs({ "boxO", "box", "hpBg", "hpFill", "torBg", "torFill", "name", "sub", "hpText", "tracer", "head" }) do
					if e[k] then pcall(function() e[k]:Remove() end) end
				end
				for k = 1, 8 do pcall(function() e.c[k]:Remove() e.cO[k]:Remove() end) end
				entries[m] = nil
			end
		end
	end
end

-- Model cloning for viewports ------------------------------------------------------------------------------
local function artFor(species)
	local art = ReplicatedStorage:FindFirstChild("BadWave") and ReplicatedStorage.BadWave:FindFirstChild("CreatureArt")
	if not art then return nil end
	local want = tostring(species):upper()
	local m = art:FindFirstChild(want)
	if m then return m end
	for _, c in ipairs(art:GetChildren()) do
		if c.Name:upper() == want then return c end
	end
	return nil
end

local function prepClone(src)
	local ok, clone = pcall(function()
		local wasArch = src.Archivable
		src.Archivable = true
		local c = src:Clone()
		src.Archivable = wasArch
		return c
	end)
	if not ok or not clone then return nil end
	for _, d in ipairs(clone:GetDescendants()) do
		if d:IsA("BasePart") then d.Anchored = true d.CanCollide = false
		elseif d:IsA("Script") or d:IsA("LocalScript") or d:IsA("Sound") or d:IsA("BillboardGui") then d:Destroy() end
	end
	return clone
end

local function mountModel(vpf, cam, model)
	for _, c in ipairs(vpf:GetChildren()) do
		if c:IsA("Model") then c:Destroy() end
	end
	model.Parent = vpf
	local ok, cf, size = pcall(function() return model:GetBoundingBox() end)
	if not ok then return nil end
	return cf, size
end

-- 3D preview (mock ESP over a rotating model) --------------------------------------------------------------
local function project(camCF, fovDeg, w, h, p)
	local r = camCF:PointToObjectSpace(p)
	if r.Z > -0.05 then return nil end
	local t = math.tan(math.rad(fovDeg) * 0.5)
	local nx = (r.X / -r.Z) / (t * (w / h))
	local ny = (r.Y / -r.Z) / t
	return Vector2.new((nx + 1) * 0.5 * w, (1 - ny) * 0.5 * h)
end

function CE.NewPreview(parent, size)
	local P = { mode = "Creature", species = "dodo", conns = {}, spin = 0, playerOptions = nil }
	size = size or UDim2.new(1, -16, 0, 230)
	local root = Instance.new("Frame")
	root.Name = "PE_Preview"
	root.BackgroundColor3 = PAL.Panel
	root.BackgroundTransparency = 0.12
	root.BorderSizePixel = 0
	root.Size = size
	root.ClipsDescendants = true
	root.Parent = parent
	local stroke = Instance.new("UIStroke") stroke.Color = PAL.Accent stroke.Thickness = 1 stroke.Parent = root

	local vpf = Instance.new("ViewportFrame")
	vpf.BackgroundTransparency = 1
	vpf.Size = UDim2.new(1, 0, 1, 0)
	vpf.Ambient = Color3.fromRGB(150, 150, 150)
	vpf.LightColor = Color3.fromRGB(255, 255, 255)
	vpf.Parent = root
	local cam = Instance.new("Camera")
	cam.FieldOfView = 40
	vpf.CurrentCamera = cam
	cam.Parent = vpf

	local ov = Instance.new("Frame")
	ov.BackgroundTransparency = 1
	ov.Size = UDim2.new(1, 0, 1, 0)
	ov.ZIndex = 5
	ov.Parent = root

	local function mk(class, props)
		local o = Instance.new(class)
		o.BorderSizePixel = 0
		for k, v in pairs(props) do o[k] = v end
		o.Parent = ov
		return o
	end
	local function lbl(sz) return mk("TextLabel", { BackgroundTransparency = 1, TextSize = sz, Font = Enum.Font.GothamMedium, TextColor3 = PAL.Text, ZIndex = 6, Visible = false, TextStrokeTransparency = 0.4 }) end
	local boxFrame = mk("Frame", { BackgroundTransparency = 1, ZIndex = 6, Visible = false })
	local bs = Instance.new("UIStroke") bs.Thickness = 1.5 bs.Parent = boxFrame
	local corners = {}
	for k = 1, 8 do corners[k] = mk("Frame", { ZIndex = 6, Visible = false }) end
	local hpBg = mk("Frame", { BackgroundColor3 = PAL.BarBg, ZIndex = 6, Visible = false })
	local hpFill = mk("Frame", { ZIndex = 7, Visible = false })
	local torBg = mk("Frame", { BackgroundColor3 = PAL.BarBg, ZIndex = 6, Visible = false })
	local torFill = mk("Frame", { BackgroundColor3 = PAL.Torpor, ZIndex = 7, Visible = false })
	local nameL, subL, hpT = lbl(13), lbl(12), lbl(10)
	local headDot = mk("Frame", { ZIndex = 7, Visible = false, Size = UDim2.fromOffset(6, 6) })
	Instance.new("UICorner", headDot).CornerRadius = UDim.new(1, 0)
	local tracer = mk("Frame", { ZIndex = 6, Visible = false, AnchorPoint = Vector2.new(0.5, 0.5) })
	local hint = lbl(11)
	hint.Visible = true hint.Position = UDim2.new(0, 8, 1, -18) hint.Size = UDim2.new(1, -16, 0, 14)
	hint.TextXAlignment = Enum.TextXAlignment.Left hint.TextColor3 = PAL.Dim hint.Text = ""

	local current, curSize, curCF
	local function setModel(model)
		if current then current:Destroy() end
		current = model
		if not model then hint.Text = "model unavailable" return end
		local cf, sz = mountModel(vpf, cam, model)
		curCF, curSize = cf, sz
		hint.Text = P.mode .. ": " .. title(P.species)
	end

	function P:Refresh()
		local model
		if self.mode == "Player" then
			local ch = LP.Character
			model = ch and prepClone(ch)
			if model then
				for _, d in ipairs(model:GetDescendants()) do
					if d:IsA("Humanoid") then d.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None end
				end
			end
		else
			local src = artFor(self.species)
			if not src then
				local f = workspace:FindFirstChild("BadWaveCreatures")
				if f then
					for _, m in ipairs(f:GetChildren()) do
						if tostring(m:GetAttribute("Species") or ""):lower() == self.species:lower() and m:FindFirstChild("Rig") then src = m.Rig break end
					end
				end
			end
			model = src and prepClone(src)
		end
		setModel(model)
	end

	local function boxCorners(cf, sz)
		local pts = {}
		for _, s in ipairs(SIGNS) do pts[#pts + 1] = (cf * CFrame.new(sz * 0.5 * s)).Position end
		return pts
	end

	local function hideOverlay()
		for _, o in ipairs({ boxFrame, hpBg, hpFill, torBg, torFill, nameL, subL, hpT, headDot, tracer }) do o.Visible = false end
		for k = 1, 8 do corners[k].Visible = false end
	end

	local function frame()
		if not root.Visible or not root.AbsoluteSize or root.AbsoluteSize.X < 10 then return end
		if not current or not curCF then hideOverlay() return end
		P.spin += 0.012
		local radius = math.max(curSize.X, curSize.Y, curSize.Z) * 1.9
		local center = curCF.Position
		local camPos = center + Vector3.new(math.sin(P.spin) * radius, curSize.Y * 0.15, math.cos(P.spin) * radius)
		cam.CFrame = CFrame.lookAt(camPos, center)
		local w, h = root.AbsoluteSize.X, root.AbsoluteSize.Y
		local o = P.mode == "Creature" and CE.Options or (P.playerOptions and P.playerOptions() or nil)
		if not o then hideOverlay() return end

		local minX, minY, maxX, maxY, any = math.huge, math.huge, -math.huge, -math.huge, false
		for _, pt in ipairs(boxCorners(curCF, curSize)) do
			local s = project(cam.CFrame, cam.FieldOfView, w, h, pt)
			if s then
				any = true
				minX, minY, maxX, maxY = math.min(minX, s.X), math.min(minY, s.Y), math.max(maxX, s.X), math.max(maxY, s.Y)
			end
		end
		if not any then hideOverlay() return end
		local bw, bh = maxX - minX, maxY - minY
		local col = P.mode == "Creature" and o.WildColor or (o.Color or PAL.AccentHi)
		local showBox = o.ShowBox
		local corner = o.BoxStyle == "Corner"
		boxFrame.Visible = showBox and not corner
		boxFrame.Position, boxFrame.Size = UDim2.fromOffset(minX, minY), UDim2.fromOffset(bw, bh)
		bs.Color = col
		local L = math.clamp(math.min(bw, bh) * 0.28, 6, 18)
		local segs = {
			{ minX, minY, L, 2 }, { minX, minY, 2, L }, { maxX - L, minY, L, 2 }, { maxX - 2, minY, 2, L },
			{ minX, maxY - 2, L, 2 }, { minX, maxY - L, 2, L }, { maxX - L, maxY - 2, L, 2 }, { maxX - 2, maxY - L, 2, L },
		}
		for k = 1, 8 do
			local c, s = corners[k], segs[k]
			c.Visible = showBox and corner
			c.BackgroundColor3 = col
			c.Position, c.Size = UDim2.fromOffset(s[1], s[2]), UDim2.fromOffset(s[3], s[4])
		end

		local hpRatio = 0.82
		local showHp = o.ShowHealthBar
		hpBg.Visible, hpFill.Visible = showHp, showHp
		hpBg.Position, hpBg.Size = UDim2.fromOffset(minX - 7, minY - 1), UDim2.fromOffset(4, bh + 2)
		hpFill.Position, hpFill.Size = UDim2.fromOffset(minX - 6, maxY - bh * hpRatio), UDim2.fromOffset(2, bh * hpRatio)
		hpFill.BackgroundColor3 = Color3.fromRGB(255, 70, 70):Lerp(PAL.AccentHi, hpRatio)
		hpT.Visible = showHp and (o.ShowHealthText == true or o.ShowHealthText == nil and false)
		hpT.Text = "820"
		hpT.Position, hpT.Size = UDim2.fromOffset(minX - 40, maxY - bh * hpRatio - 7), UDim2.fromOffset(30, 12)
		hpT.TextXAlignment = Enum.TextXAlignment.Right

		local showTor = o.ShowTorporBar == true
		torBg.Visible, torFill.Visible = showTor, showTor
		torBg.Position, torBg.Size = UDim2.fromOffset(minX - 1, maxY + 3), UDim2.fromOffset(bw + 2, 5)
		torFill.Position, torFill.Size = UDim2.fromOffset(minX, maxY + 4), UDim2.fromOffset(bw * 0.35, 3)

		local nm = P.mode == "Creature" and (title(P.species) .. (o.ShowLevel and "  Lv150" or "")) or (LP.DisplayName)
		nameL.Visible = o.ShowName == true
		nameL.Text, nameL.TextColor3 = nm, col
		nameL.Position, nameL.Size = UDim2.fromOffset(minX - 40, minY - 18), UDim2.fromOffset(bw + 80, 14)
		local parts = {}
		if o.ShowDistance then parts[#parts + 1] = "42m" end
		if P.mode == "Creature" and o.ShowOwner then parts[#parts + 1] = "wild" end
		if P.mode == "Player" and o.ShowTool then parts[#parts + 1] = "Bow" end
		subL.Visible = #parts > 0
		subL.Text = table.concat(parts, "  ")
		subL.TextColor3 = PAL.Dim
		subL.Position, subL.Size = UDim2.fromOffset(minX - 40, maxY + (showTor and 9 or 3)), UDim2.fromOffset(bw + 80, 13)

		headDot.Visible = (o.ShowHeadDot == true)
		headDot.BackgroundColor3 = col
		headDot.Position = UDim2.fromOffset((minX + maxX) * 0.5 - 3, minY + bh * 0.16)

		tracer.Visible = (o.ShowTracer == true)
		if tracer.Visible then
			local fx, fy = w * 0.5, h
			local tx, ty = (minX + maxX) * 0.5, maxY
			local len = math.sqrt((tx - fx) ^ 2 + (ty - fy) ^ 2)
			tracer.BackgroundColor3 = col
			tracer.Size = UDim2.fromOffset(len, 1)
			tracer.Position = UDim2.fromOffset((fx + tx) * 0.5, (fy + ty) * 0.5)
			tracer.Rotation = math.deg(math.atan2(ty - fy, tx - fx))
		end
	end

	table.insert(P.conns, RunService.RenderStepped:Connect(function()
		local ok = pcall(frame)
		if not ok then hideOverlay() end
	end))

	function P:SetMode(mode) self.mode = mode self:Refresh() end
	function P:SetSpecies(s) self.species = tostring(s):lower() if self.mode == "Creature" then self:Refresh() end end
	function P:Destroy()
		for _, c in ipairs(self.conns) do pcall(function() c:Disconnect() end) end
		root:Destroy()
	end
	P.Root = root
	P:Refresh()
	return P
end

-- Target card (game-HUD style) -------------------------------------------------------------------------------
function CE.NewCard()
	local C = { conns = {}, model = nil }
	local gui = Instance.new("ScreenGui")
	gui.Name = "PE_CreatureCard"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 20
	parentGui(gui)
	local panel = Instance.new("Frame")
	panel.Name = "Panel"
	panel.AnchorPoint = Vector2.new(0.5, 0)
	panel.Position = UDim2.new(0.5, 0, 0, 74)
	panel.Size = UDim2.fromOffset(330, 150)
	panel.BackgroundColor3 = PAL.Panel
	panel.BackgroundTransparency = 0.28
	panel.BorderSizePixel = 0
	panel.Visible = false
	panel.Parent = gui
	local st = Instance.new("UIStroke") st.Color = PAL.Accent st.Thickness = 1 st.Parent = panel
	local function bracket(x, y, w, h, ax, ay)
		local f = Instance.new("Frame")
		f.BackgroundColor3 = PAL.Accent f.BorderSizePixel = 0
		f.AnchorPoint = Vector2.new(ax, ay)
		f.Position = UDim2.new(ax, 0, ay, 0)
		f.Size = UDim2.fromOffset(w, h)
		f.Parent = panel
	end
	for _, c in ipairs({ { 0, 0 }, { 1, 0 }, { 0, 1 }, { 1, 1 } }) do
		bracket(0, 0, 14, 2, c[1], c[2])
		bracket(0, 0, 2, 14, c[1], c[2])
	end
	local function txt(sz, x, y, w, color)
		local t = Instance.new("TextLabel")
		t.BackgroundTransparency = 1 t.Font = Enum.Font.GothamMedium t.TextSize = sz
		t.TextColor3 = color or PAL.Text t.TextXAlignment = Enum.TextXAlignment.Left
		t.Position = UDim2.fromOffset(x, y) t.Size = UDim2.fromOffset(w, sz + 3)
		t.TextTruncate = Enum.TextTruncate.AtEnd
		t.Parent = panel
		return t
	end
	local nameL = txt(19, 10, 6, 310)
	local subL = txt(13, 10, 28, 310, PAL.Dim)
	local rule = Instance.new("Frame")
	rule.BackgroundColor3 = PAL.Accent rule.BackgroundTransparency = 0.45 rule.BorderSizePixel = 0
	rule.Position = UDim2.fromOffset(10, 48) rule.Size = UDim2.new(1, -20, 0, 1) rule.Parent = panel
	local portrait = Instance.new("Frame")
	portrait.BackgroundColor3 = PAL.BarBg portrait.BackgroundTransparency = 0.45 portrait.BorderSizePixel = 0
	portrait.Position = UDim2.fromOffset(10, 56) portrait.Size = UDim2.fromOffset(76, 76) portrait.Parent = panel
	local pvp = Instance.new("ViewportFrame")
	pvp.BackgroundTransparency = 1 pvp.Size = UDim2.new(1, 0, 1, 0) pvp.Parent = portrait
	local pcam = Instance.new("Camera") pcam.FieldOfView = 35 pvp.CurrentCamera = pcam pcam.Parent = pvp
	local sexBadge = Instance.new("Frame")
	sexBadge.BorderSizePixel = 0 sexBadge.Size = UDim2.fromOffset(10, 10) sexBadge.Position = UDim2.fromOffset(2, 2)
	sexBadge.ZIndex = 3 sexBadge.Parent = portrait

	local function bar(y, fillColor, label)
		local bg = Instance.new("Frame")
		bg.BackgroundColor3 = PAL.BarBg bg.BackgroundTransparency = 0.25 bg.BorderSizePixel = 0
		bg.Position = UDim2.fromOffset(96, y) bg.Size = UDim2.fromOffset(224, 16) bg.Parent = panel
		local s = Instance.new("UIStroke") s.Color = PAL.Black s.Parent = bg
		local fill = Instance.new("Frame")
		fill.BackgroundColor3 = fillColor fill.BorderSizePixel = 0 fill.Size = UDim2.new(0, 0, 1, 0) fill.Parent = bg
		local t = Instance.new("TextLabel")
		t.BackgroundTransparency = 1 t.Font = Enum.Font.GothamMedium t.TextSize = 11 t.TextColor3 = PAL.Text
		t.Size = UDim2.new(1, 0, 1, 0) t.Text = label t.ZIndex = 3 t.TextStrokeTransparency = 0.5 t.Parent = bg
		return fill, t
	end
	local hpFill, hpT = bar(56, PAL.AccentHi, "")
	local torFill, torT = bar(76, PAL.Torpor, "")
	local tameFill, tameT = bar(96, PAL.Taming, "")
	local line = txt(12, 96, 116, 224, PAL.Dim)

	local mountedKey
	local function mountPortrait(model)
		local key = model and (tostring(model:GetAttribute("Species")) or model.Name)
		if key == mountedKey then return end
		mountedKey = key
		for _, c in ipairs(pvp:GetChildren()) do if c:IsA("Model") then c:Destroy() end end
		local src = model and (artFor(model:GetAttribute("Species") or model.Name) or model:FindFirstChild("Rig"))
		local clone = src and prepClone(src)
		if not clone then return end
		clone.Parent = pvp
		local ok, cf, sz = pcall(function() return clone:GetBoundingBox() end)
		if ok then
			local r = math.max(sz.X, sz.Y, sz.Z) * 1.8
			pcam.CFrame = CFrame.lookAt(cf.Position + Vector3.new(r * 0.75, sz.Y * 0.2, r * 0.7), cf.Position)
		end
	end

	function C:Set(model)
		self.model = model
		if not model or not model.Parent then panel.Visible = false mountedKey = nil return end
		local i = readInfo(model)
		panel.Visible = CE.Options.CardEnabled
		nameL.Text = (i.alpha and "ALPHA " or "") .. i.name
		local who = i.tamed and (i.tameName ~= "" and i.tameName or "Tamed") or "Wild"
		subL.Text = ("Lv %d  -  %s  -  %s"):format(i.level, who, i.state ~= "" and i.state or "Idle")
		sexBadge.BackgroundColor3 = i.female and PAL.Female or PAL.Male
		hpFill.Size = UDim2.new(i.hpRatio, 0, 1, 0)
		hpT.Text = i.hp and ("Health  %d / %d"):format(i.hp, i.maxHp) or ("Health  %d%%"):format(i.hpRatio * 100)
		torFill.Size = UDim2.new(i.torRatio, 0, 1, 0)
		torT.Text = i.maxTorpor > 0 and ("Torpor  %d / %d"):format(i.torpor, i.maxTorpor) or "Torpor  -"
		local eff = tonumber(model:GetAttribute("TameEffectiveness"))
		tameFill.Parent.Visible = eff ~= nil
		if eff then
			tameFill.Size = UDim2.new(clamp01(eff), 0, 1, 0)
			tameT.Text = ("Taming effectiveness  %d%%"):format(eff * 100)
		end
		local owner = i.ownerName ~= "" and i.ownerName or (i.tamed and i.owner or "")
		line.Text = owner ~= "" and owner or ("Id " .. tostring(model:GetAttribute("CreatureId") or "?"))
		mountPortrait(model)
	end
	function C:Hide() panel.Visible = false end
	function C:Destroy() gui:Destroy() end
	C.Panel = panel -- exposed so the UI library can make it draggable + persist its position
	return C
end

-- Lifecycle ------------------------------------------------------------------------------------------------
function CE:SetOption(k, v)
	if self.Options[k] == nil then return false end
	self.Options[k] = v
	return true
end
function CE:GetOption(k) return self.Options[k] end

function CE:Start()
	if self.conn then return end
	self.conn = RunService.RenderStepped:Connect(function()
		local ok, err = pcall(step)
		if not ok and CE.Debug then warn("[PE_Creature] " .. tostring(err)) end
	end)
end

function CE:Unload()
	if self.Unloaded then return end
	self.Unloaded = true
	if self.conn then self.conn:Disconnect() self.conn = nil end
	for _, d in ipairs(allDrawings) do pcall(function() d:Remove() end) end
	table.clear(allDrawings)
	table.clear(entries)
	if self.CardObj then pcall(function() self.CardObj:Destroy() end) end
	if self.PreviewObj then pcall(function() self.PreviewObj:Destroy() end) end
	GENV.PE_Creature = nil
end

CE.Card = CE.NewCard()
CE.CardObj = CE.Card
-- register with the UI library (single-file build): drag anywhere + position persists in configs.
-- __PE_UI is an upvalue in the bundle; plain nil when this file runs standalone.
if __PE_UI and __PE_UI.RegisterHudPanel and CE.Card.Panel then
	pcall(function() __PE_UI:RegisterHudPanel("creature_card", CE.Card.Panel) end)
end
CE:Start()
GENV.PE_Creature = CE
return CE
