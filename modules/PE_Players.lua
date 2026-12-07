--!nonstrict
-- PE_Players: gear card + nearby-player list for OTHER players (never the local player), in the game's own HUD style.
-- What the server replicates about other players (read live this session):
--   character:FindFirstChild("BW_HeldTool"):GetAttribute("Item")   held item  ("item.stone_hatchet")
--   character:GetAttribute("ShieldItem")                           shield     ("item.wooden_shield")
--   character:FindFirstChild("BW_Armor")                           worn armor pieces (folder children)
--   character attrs Act (swing/eat/chop/mine/throw/place/gather/drink), AimPitch, Sprinting, Blocking
--   player attrs BW_TribeName, BW_TribeId, BW_Alpha
-- Other players' backpack contents are NOT replicated to clients, so there is nothing to read for a full inventory viewer.
-- Also publishes two hooks used by the patched new_ESP: getgenv().PE_ToolNameFor(character) and PE_TeamNameFor(player).

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local GENV = getgenv()
if GENV.PE_Players and type(GENV.PE_Players.Unload) == "function" then pcall(GENV.PE_Players.Unload) end

local LP = Players.LocalPlayer
local PP = { conns = {}, Unloaded = false }
GENV.PE_Players = PP

PP.Options = {
	CardEnabled = true, CardPickRadius = 260, CardMaxDist = 500,
	ListEnabled = true, ListCount = 6, ListMaxDist = 600,
	ShowHeld = true, ShowShield = true, ShowArmor = true, ShowAction = true, ShowTribe = true,
}
local O = PP.Options

local PAL = {
	Panel = Color3.fromRGB(6, 38, 43), Accent = Color3.fromRGB(0, 146, 138), AccentHi = Color3.fromRGB(0, 190, 176),
	BarBg = Color3.fromRGB(4, 24, 27), Text = Color3.fromRGB(254, 254, 255), Dim = Color3.fromRGB(211, 228, 221),
	Warn = Color3.fromRGB(255, 120, 90), Black = Color3.fromRGB(0, 0, 0),
}

-- parent a ScreenGui where it survives: hidden container -> CoreGui -> PlayerGui.
-- Some executors lack CoreGui (Plugin capability) and some lack gethui entirely,
-- so the actual assignment is what gets tested, never assumed.
local function parentGui(g)
	local ok, h = pcall(function() return gethui and gethui() end)
	if ok and h and pcall(function() g.Parent = h end) then return end
	if pcall(function() g.Parent = game:GetService("CoreGui") end) then return end
	g.Parent = LP:WaitForChild("PlayerGui")
end

local function pretty(item)
	local s = tostring(item or "")
	s = s:gsub("^item%.", ""):gsub("_", " ")
	return (s:gsub("(%a)([%w]*)", function(a, b) return a:upper() .. b:lower() end))
end

-- Data --------------------------------------------------------------------------------------------------------
local function armorOf(char)
	local out = {}
	local f = char:FindFirstChild("BW_Armor")
	if f then
		for _, c in ipairs(f:GetChildren()) do
			local it = c:GetAttribute("Item")
			out[#out + 1] = pretty(it or c.Name)
		end
	end
	return out
end

local function heldOf(char)
	local tool = char:FindFirstChild("BW_HeldTool")
	if not tool then return nil end
	return tool:GetAttribute("Item") or tool.Name
end

local function readPlayer(plr)
	local char = plr.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if not (char and hum and root) then return nil end
	local cam = workspace.CurrentCamera
	local held = heldOf(char)
	local shield = char:GetAttribute("ShieldItem")
	local tribe = tostring(plr:GetAttribute("BW_TribeName") or "")
	return {
		plr = plr, char = char, root = root, name = plr.DisplayName ~= "" and plr.DisplayName or plr.Name,
		tribe = tribe, tribeId = plr:GetAttribute("BW_TribeId"), alpha = plr:GetAttribute("BW_Alpha") == true,
		held = held and pretty(held) or nil, shield = shield and pretty(shield) or nil, armor = armorOf(char),
		act = tostring(char:GetAttribute("Act") or ""), blocking = char:GetAttribute("Blocking") == true,
		hp = hum.Health, maxHp = math.max(hum.MaxHealth, 1), alive = hum.Health > 0,
		dist = cam and (root.Position - cam.CFrame.Position).Magnitude or 0,
	}
end
PP.Read = readPlayer

-- Hooks consumed by the patched new_ESP --------------------------------------------------------------------------
GENV.PE_ToolNameFor = function(char)
	local held = heldOf(char)
	local shield = char:GetAttribute("ShieldItem")
	local parts = {}
	if held then parts[#parts + 1] = pretty(held) end
	if shield then parts[#parts + 1] = pretty(shield) end
	return table.concat(parts, " + ")
end
GENV.PE_TeamNameFor = function(plr)
	local t = tostring(plr:GetAttribute("BW_TribeName") or "")
	return t ~= "" and t or "NO TRIBE"
end

-- Shared viewport helper --------------------------------------------------------------------------------------------
local function clonePose(char)
	local ok, c = pcall(function()
		local was = char.Archivable
		char.Archivable = true
		local clone = char:Clone()
		char.Archivable = was
		return clone
	end)
	if not ok or not c then return nil end
	for _, d in ipairs(c:GetDescendants()) do
		if d:IsA("BasePart") then d.Anchored = true d.CanCollide = false
		elseif d:IsA("Script") or d:IsA("LocalScript") or d:IsA("Sound") or d:IsA("AudioEmitter") or d:IsA("Tool") then d:Destroy() end
		if d:IsA("Humanoid") then d.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None end
	end
	return c
end

-- Gear card -----------------------------------------------------------------------------------------------------------
local gui = Instance.new("ScreenGui")
gui.Name = "PE_PlayerGear"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = 19
	parentGui(gui)

local function label(parent, size, x, y, w, color)
	local t = Instance.new("TextLabel")
	t.BackgroundTransparency = 1 t.Font = Enum.Font.GothamMedium t.TextSize = size
	t.TextColor3 = color or PAL.Text t.TextXAlignment = Enum.TextXAlignment.Left
	t.Position = UDim2.fromOffset(x, y) t.Size = UDim2.fromOffset(w, size + 3)
	t.TextTruncate = Enum.TextTruncate.AtEnd
	t.Parent = parent
	return t
end

local function panelFrame(size, anchor, pos)
	local p = Instance.new("Frame")
	p.AnchorPoint = anchor p.Position = pos p.Size = size
	p.BackgroundColor3 = PAL.Panel p.BackgroundTransparency = 0.28 p.BorderSizePixel = 0
	p.Visible = false p.Parent = gui
	local st = Instance.new("UIStroke") st.Color = PAL.Accent st.Thickness = 1 st.Parent = p
	for _, c in ipairs({ { 0, 0 }, { 1, 0 }, { 0, 1 }, { 1, 1 } }) do
		for _, dims in ipairs({ { 14, 2 }, { 2, 14 } }) do
			local f = Instance.new("Frame")
			f.BackgroundColor3 = PAL.Accent f.BorderSizePixel = 0
			f.AnchorPoint = Vector2.new(c[1], c[2]) f.Position = UDim2.new(c[1], 0, c[2], 0)
			f.Size = UDim2.fromOffset(dims[1], dims[2]) f.Parent = p
		end
	end
	return p
end

local card = panelFrame(UDim2.fromOffset(310, 166), Vector2.new(1, 0.5), UDim2.new(1, -16, 0.5, -40))
local cName = label(card, 19, 10, 6, 290)
local cSub = label(card, 13, 10, 28, 290, PAL.Dim)
local cRule = Instance.new("Frame")
cRule.BackgroundColor3 = PAL.Accent cRule.BackgroundTransparency = 0.45 cRule.BorderSizePixel = 0
cRule.Position = UDim2.fromOffset(10, 48) cRule.Size = UDim2.new(1, -20, 0, 1) cRule.Parent = card
local portrait = Instance.new("Frame")
portrait.BackgroundColor3 = PAL.BarBg portrait.BackgroundTransparency = 0.45 portrait.BorderSizePixel = 0
portrait.Position = UDim2.fromOffset(10, 56) portrait.Size = UDim2.fromOffset(84, 98) portrait.Parent = card
local pvp = Instance.new("ViewportFrame")
pvp.BackgroundTransparency = 1 pvp.Size = UDim2.new(1, 0, 1, 0) pvp.Parent = portrait
local pcam = Instance.new("Camera") pcam.FieldOfView = 30 pvp.CurrentCamera = pcam pcam.Parent = pvp

local hpBg = Instance.new("Frame")
hpBg.BackgroundColor3 = PAL.BarBg hpBg.BackgroundTransparency = 0.25 hpBg.BorderSizePixel = 0
hpBg.Position = UDim2.fromOffset(104, 56) hpBg.Size = UDim2.fromOffset(196, 16) hpBg.Parent = card
local hpStroke = Instance.new("UIStroke") hpStroke.Color = PAL.Black hpStroke.Parent = hpBg
local hpFill = Instance.new("Frame") hpFill.BackgroundColor3 = PAL.AccentHi hpFill.BorderSizePixel = 0 hpFill.Size = UDim2.new(1, 0, 1, 0) hpFill.Parent = hpBg
local hpText = label(hpBg, 11, 0, 0, 196)
hpText.Size = UDim2.new(1, 0, 1, 0) hpText.TextXAlignment = Enum.TextXAlignment.Center hpText.ZIndex = 3

local lHeld = label(card, 12, 104, 78, 196)
local lShield = label(card, 12, 104, 95, 196)
local lArmor = label(card, 12, 104, 112, 196)
local lAct = label(card, 12, 104, 129, 196, PAL.Dim)
lArmor.TextWrapped = true

local mounted
local function mountPortrait(info)
	if mounted == info.plr then return end
	mounted = info.plr
	for _, c in ipairs(pvp:GetChildren()) do if c:IsA("Model") then c:Destroy() end end
	local clone = clonePose(info.char)
	if not clone then return end
	clone.Parent = pvp
	local ok, cf, sz = pcall(function() return clone:GetBoundingBox() end)
	if ok then
		local r = math.max(sz.Y * 1.9, 6)
		pcam.CFrame = CFrame.lookAt(cf.Position + cf.LookVector * r + Vector3.new(0, sz.Y * 0.05, 0), cf.Position)
	end
end

local function setCard(info)
	if not info then card.Visible = false mounted = nil return end
	card.Visible = true
	cName.Text = (info.alpha and "ALPHA  " or "") .. info.name
	local sub = {}
	if O.ShowTribe then sub[#sub + 1] = info.tribe ~= "" and info.tribe or "no tribe" end
	sub[#sub + 1] = math.floor(info.dist) .. "m"
	cSub.Text = table.concat(sub, "  -  ")
	local r = math.clamp(info.hp / info.maxHp, 0, 1)
	hpFill.Size = UDim2.new(r, 0, 1, 0)
	hpFill.BackgroundColor3 = Color3.fromRGB(255, 70, 70):Lerp(PAL.AccentHi, r)
	hpText.Text = ("Health  %d / %d"):format(info.hp, info.maxHp)
	lHeld.Visible, lShield.Visible, lArmor.Visible, lAct.Visible = O.ShowHeld, O.ShowShield, O.ShowArmor, O.ShowAction
	lHeld.Text = "Holding   " .. (info.held or "nothing")
	lShield.Text = "Shield   " .. (info.shield or "none") .. (info.blocking and "  (blocking)" or "")
	lArmor.Text = "Armor   " .. (#info.armor > 0 and table.concat(info.armor, ", ") or "none visible")
	lAct.Text = info.act ~= "" and ("Action   " .. info.act) or "Action   idle"
	mountPortrait(info)
end

-- Nearby list ---------------------------------------------------------------------------------------------------------
local list = panelFrame(UDim2.fromOffset(250, 30), Vector2.new(0, 0), UDim2.new(0, 14, 0, 150))
local listTitle = label(list, 12, 10, 6, 230, PAL.AccentHi)
listTitle.Text = "NEARBY PLAYERS"
local rows = {}
for i = 1, 10 do
	local y = 26 + (i - 1) * 34
	local r = {
		name = label(list, 12, 10, y, 150),
		item = label(list, 11, 10, y + 15, 230, PAL.Dim),
		bg = Instance.new("Frame"),
	}
	r.bg.BackgroundColor3 = PAL.BarBg r.bg.BorderSizePixel = 0 r.bg.Position = UDim2.fromOffset(170, y + 3) r.bg.Size = UDim2.fromOffset(70, 8) r.bg.Parent = list
	r.fill = Instance.new("Frame") r.fill.BorderSizePixel = 0 r.fill.BackgroundColor3 = PAL.AccentHi r.fill.Size = UDim2.new(1, 0, 1, 0) r.fill.Parent = r.bg
	rows[i] = r
end

local function setList(infos)
	local n = math.min(#infos, O.ListCount, #rows)
	if n == 0 then list.Visible = false return end
	list.Visible = true
	list.Size = UDim2.fromOffset(250, 30 + n * 34)
	for i, r in ipairs(rows) do
		local v = i <= n
		r.name.Visible, r.item.Visible, r.bg.Visible = v, v, v
		if v then
			local info = infos[i]
			r.name.Text = ("%s  %dm"):format(info.name, info.dist)
			local bits = {}
			bits[#bits + 1] = info.held or "empty hands"
			if info.shield then bits[#bits + 1] = info.shield end
			if #info.armor > 0 then bits[#bits + 1] = #info.armor .. " armor" end
			if info.tribe ~= "" then bits[#bits + 1] = info.tribe end
			r.item.Text = table.concat(bits, "  |  ")
			local ratio = math.clamp(info.hp / info.maxHp, 0, 1)
			r.fill.Size = UDim2.new(ratio, 0, 1, 0)
			r.fill.BackgroundColor3 = Color3.fromRGB(255, 70, 70):Lerp(PAL.AccentHi, ratio)
		end
	end
end

-- Driver ----------------------------------------------------------------------------------------------------------------
local last = 0
table.insert(PP.conns, RunService.RenderStepped:Connect(function()
	local now = os.clock()
	if now - last < 0.1 then return end
	last = now
	local cam = workspace.CurrentCamera
	if not cam or not LP.Character then card.Visible = false list.Visible = false return end
	local infos = {}
	for _, plr in ipairs(Players:GetPlayers()) do
		if plr ~= LP then
			local info = readPlayer(plr)
			if info and info.alive then infos[#infos + 1] = info end
		end
	end
	-- card target: PSA lock when it is a player, otherwise whoever is closest to the crosshair
	local pick
	if O.CardEnabled then
		local psa = GENV.PSA
		local t = psa and psa.state and psa.state.target
		if t and t.kind == "player" then
			for _, i in ipairs(infos) do if i.char == t.model then pick = i break end end
		end
		if not pick then
			local centre = cam.ViewportSize / 2
			local bestPx
			for _, i in ipairs(infos) do
				if i.dist <= O.CardMaxDist then
					local sp, on = cam:WorldToViewportPoint(i.root.Position)
					if on and sp.Z > 0 then
						local px = (Vector2.new(sp.X, sp.Y) - centre).Magnitude
						if px < O.CardPickRadius and (not bestPx or px < bestPx) then bestPx, pick = px, i end
					end
				end
			end
		end
	end
	setCard(pick)
	if O.ListEnabled then
		local near = {}
		for _, i in ipairs(infos) do if i.dist <= O.ListMaxDist then near[#near + 1] = i end end
		table.sort(near, function(a, b) return a.dist < b.dist end)
		setList(near)
	else
		list.Visible = false
	end
end))

function PP:Set(k, v)
	if O[k] == nil then return false end
	O[k] = v
	return true
end

-- register HUD panels with the UI library (single-file build): drag anywhere + positions persist in configs.
-- __PE_UI is an upvalue in the bundle; plain nil when this file runs standalone.
if __PE_UI and __PE_UI.RegisterHudPanel then
	pcall(function() __PE_UI:RegisterHudPanel("player_card", card) end)
	pcall(function() __PE_UI:RegisterHudPanel("nearby_list", list) end)
end

function PP:Unload()
	if self.Unloaded then return end
	self.Unloaded = true
	for _, c in ipairs(self.conns) do pcall(function() c:Disconnect() end) end
	pcall(function() gui:Destroy() end)
	GENV.PE_ToolNameFor, GENV.PE_TeamNameFor = nil, nil
	GENV.PE_Players = nil
end

print("[PE_Players] loaded (other players only)")
return PP
