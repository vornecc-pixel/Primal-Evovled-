--!nonstrict
-- PE_Hub (single-file native build): window + Rayfield-compatible shim over the EMBEDDED PrimalUI.
-- Differences from the standalone hub:
--   * no workspace file loading / runtime source patching — the library is embedded and pre-patched
--   * no HttpGet hook — the progression chunk calls the shim directly (see build.py)
--   * dividers become real titled section cards (columns auto-balance), so groups stay together
--   * PE_Players (gear card / nearby list) wired into a Players tab
--   * Menu Key keybind actually rebinds the window toggle key
-- Expects __PE_UI (the embedded library table) as an upvalue; only run inside PrimalEvolved.lua.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GENV = getgenv()
if GENV.PE_Hub and type(GENV.PE_Hub.Unload) == "function" then pcall(GENV.PE_Hub.Unload) end

local ui = __PE_UI
assert(type(ui) == "table", "[PE_Hub] embedded PrimalUI missing (__PE_UI); run the combined PrimalEvolved.lua")

local LP = Players.LocalPlayer
local Hub = { values = {}, controls = {}, tabs = {}, conns = {}, useNewCreatureEsp = true }
GENV.PE_Hub = Hub

local function say(...) print("[PE_Hub]", ...) end

-- 1. Window / tab registry ------------------------------------------------------------------------------------
local window

local MIRROR_CE = {
	["Creature Level"] = "ShowLevel", ["Creature Torpor"] = "ShowTorporBar", ["Creature Owner"] = "ShowOwner",
	["Creature State"] = "ShowState", ["Creature Distance"] = "ShowDistance", ["Creature Box"] = "ShowBox",
	["Creature Tracer"] = "ShowTracer", ["Creature Range"] = "MaxDistance", ["Min Creature Level"] = "MinLevel",
	["Alpha / Dodorex Always"] = "AlphaAlways",
}
local MIRROR_PE = { ["Bow Instant Charge"] = "BowInstantCharge" }

local function mirror(name, v)
	Hub.values[name] = v
	local ce = GENV.PE_Creature
	if ce and MIRROR_CE[name] then ce.Options[MIRROR_CE[name]] = v end
	local pe = GENV.PE_Features
	if pe and MIRROR_PE[name] then pe.Cfg[MIRROR_PE[name]] = v end
end

local function register(name, ctl)
	Hub.controls[name] = ctl
	if name == "Creatures" and Hub.useNewCreatureEsp then
		task.defer(function() pcall(ctl.set, false) end) -- the old creature drawing is replaced by PE_Creature
	end
end

local function safe(fn, ...)
	if type(fn) ~= "function" then return end
	local ok, err = pcall(fn, ...)
	if not ok then warn("[PE_Hub] callback error: " .. tostring(err)) end
end

-- 2. Rayfield-style tab API -> PrimalUI ----------------------------------------------------------------------
-- Every Rayfield tab maps to one PrimalUI tab. CreateDivider starts a NEW titled section card,
-- placed in whichever column is shorter, so a group header never splits away from its controls.
local TabAPI = {}
TabAPI.__index = TabAPI

function TabAPI:_newSection(title)
	local side = (self.rows[1] <= self.rows[2]) and "left" or "right"
	local idx = (side == "left") and 1 or 2
	self.cur = self.pt:Section(title, side)
	self.curIdx = idx
	self.rows[idx] += 2 -- the card header itself costs vertical space
end

function TabAPI:_col()
	if not self.cur then self:_newSection("Main") end
	return self.cur
end
function TabAPI:_row() self.rows[self.curIdx] += 1 end

function TabAPI:CreateDivider(o)
	local text = tostring(o and (o.text or o.name) or "")
	if text ~= "" then self:_newSection(text) end
end

function TabAPI:CreateToggle(o)
	local name = o.name
	local el = self:_col():Toggle({
		title = name, default = o.value == true, notify = false,
		callback = function(v) mirror(name, v) safe(o.callback, v) end,
	})
	self:_row()
	mirror(name, o.value == true)
	register(name, { set = function(v) el:Set(v) end, get = function() return el:Get() end })
	return { Set = function(_, v) el:Set(v) end }
end

function TabAPI:CreateSlider(o)
	local name = o.name
	local lo, hi = o.range and o.range[1] or 0, o.range and o.range[2] or 100
	local inc = o.increment or 1
	local el = self:_col():Slider({
		title = name, min = lo, max = hi, default = o.value or lo, suffix = o.suffix or "", precise = inc < 1,
		callback = function(v)
			v = math.floor(v / inc + 0.5) * inc
			mirror(name, v)
			safe(o.callback, v)
		end,
	})
	self:_row()
	mirror(name, o.value or lo)
	register(name, { set = function(v) el:Set(v) end, get = function() return el.value end })
	return { Set = function(_, v) el:Set(v) end }
end

function TabAPI:CreateDropdown(o)
	local name = o.name
	local el
	if o.multi then
		el = self:_col():MultiDropdown({
			title = name, options = o.options or {}, default = type(o.value) == "table" and o.value or {},
			callback = function(sel) mirror(name, sel) safe(o.callback, sel) end,
		})
	else
		el = self:_col():Dropdown({
			title = name, options = o.options or {}, default = o.value,
			callback = function(v) mirror(name, v) safe(o.callback, v) end,
		})
	end
	self:_row()
	mirror(name, o.value)
	register(name, { set = function(v) if el.Set then el:Set(v) end end })
	return {
		Refresh = function(_, list) if el.RefreshOptions then pcall(el.RefreshOptions, el, list) end end,
		Set = function(_, v) if el.Set then el:Set(v) end end,
	}
end

function TabAPI:CreateButton(o)
	self:_col():Button({ title = o.name, callback = o.callback })
	self:_row()
	return {}
end

function TabAPI:CreateKeybind(o)
	local def = typeof(o.value) == "EnumItem" and o.value or Enum.KeyCode.Unknown
	self:_col():Keybind({ title = o.name, default = def, callback = function(...) safe(o.callback, ...) end })
	self:_row()
	return {}
end

function TabAPI:CreateText(o)
	self:_col():Label({ text = (o.name and (o.name .. ": ") or "") .. tostring(o.text or ""), height = 34 })
	self:_row()
	return {}
end

function TabAPI:CreateCustom(height)
	local f = self:_col():Custom(height)
	self:_row()
	return f
end

-- Tab consolidation: Rayfield tab name -> { top-level tab, sub-page }.
-- 6 top tabs instead of 9 overflowing ones; related suites share a tab as switchable sub-pages.
local GROUP = {
	["ESP & Radar"]     = { top = "ESP", sub = "ESP & Radar" },
	["Creatures"]       = { top = "ESP", sub = "Creatures" },
	["Players"]         = { top = "ESP", sub = "Players" },
	["Combat"]          = { top = "Combat", sub = "Combat" },
	["Player Exploits"] = { top = "Combat", sub = "Exploits" },
	["Extra Modules"]   = { top = "Combat", sub = "Exploits" }, -- user: extra modules live under player exploits
}

local function getTab(name)
	local t = Hub.tabs[name]
	if t then return t end
	local g = GROUP[name]
	local pt = window:Tab(g and g.top or name)
	local st = pt:SubTab(g and g.sub or "Main")
	t = setmetatable({ pt = st, rows = { 0, 0 }, cur = nil, curIdx = 1 }, TabAPI)
	Hub.tabs[name] = t
	return t
end

-- 3. Rayfield shim (native — the progression chunk receives this table directly) -----------------------------
local Shim = {}
local WinAPI = {}
WinAPI.__index = WinAPI
function WinAPI:CreateTab(o) return getTab(o.name) end
function WinAPI:Notify(o)
	if ui then pcall(ui.Notify, ui, { Title = o.title, Text = tostring(o.content or ""), Duration = 4 }) end
end
function WinAPI:Unload() end -- the hub owns the window; Hub.Unload() tears everything down

local progressionSeen = false
local buildWindow, attachModules
function Shim:CreateWindow()
	if progressionSeen then
		-- the progression script was re-run: start from a clean window so tabs are not duplicated
		buildWindow()
		attachModules()
	end
	progressionSeen = true
	return setmetatable({}, WinAPI)
end
GENV.__PE_RAYFIELD = Shim

-- 4. Module controls ------------------------------------------------------------------------------------------
local TAB_MAP = { Combat = "Combat", Movement = "Movement & QoL", Visuals = "ESP & Radar" }

local function attachFeatures()
	local PE = GENV.PE_Features
	if not PE then say("PE_Features not running; run it before the hub to get its controls") return end
	local seenGroup = {}
	for _, c in ipairs(PE.Controls) do
		if c.key ~= "BowInstantCharge" then
			local tab = getTab(TAB_MAP[c.tab] or c.tab)
			local gk = (TAB_MAP[c.tab] or c.tab) .. "/" .. c.group
			if not seenGroup[gk] then seenGroup[gk] = true tab:CreateDivider({ text = c.group }) end
			if c.kind == "toggle" then
				tab:CreateToggle({ name = c.label, value = PE.Cfg[c.key] == true, callback = function(v) PE:Set(c.key, v) end })
			elseif c.kind == "slider" then
				tab:CreateSlider({ name = c.label, range = { c.min, c.max }, increment = c.step or 1, value = PE.Cfg[c.key], callback = function(v) PE:Set(c.key, v) end })
			end
		end
	end
end

local function speciesNames()
	local out = {}
	pcall(function()
		for _, m in ipairs(ReplicatedStorage.BadWave.CreatureArt:GetChildren()) do out[#out + 1] = m.Name:lower() end
	end)
	table.sort(out)
	if #out == 0 then out = { "dodo" } end
	return out
end

local function attachCreatures()
	local CE = GENV.PE_Creature
	if not CE then say("PE_Creature not running; run it before the hub") return end
	CE.Filter = function(_, info)
		local only = Hub.values["Only Checked Species"]
		local sel = Hub.values["ESP Creature Species"]
		if only and type(sel) == "table" and #sel > 0 then
			for _, s in ipairs(sel) do if tostring(s):lower() == info.key then return true end end
			return false
		end
		return true
	end
	local o = CE.Options
	local tab = getTab("Creatures")
	tab:CreateDivider({ text = "Creature ESP" })
	tab:CreateToggle({ name = "New Creature ESP", value = o.Enabled, callback = function(v)
		o.Enabled = v
		Hub.useNewCreatureEsp = v
		local old = Hub.controls["Creatures"]
		if old then pcall(old.set, not v) end
	end })
	tab:CreateToggle({ name = "Show Wild", value = o.ShowWild, callback = function(v) o.ShowWild = v end })
	tab:CreateToggle({ name = "Show Tamed", value = o.ShowTamed, callback = function(v) o.ShowTamed = v end })
	tab:CreateToggle({ name = "Show Dead Creatures", value = o.ShowDead, callback = function(v) o.ShowDead = v end })
	tab:CreateDropdown({ name = "Box Style", options = { "Corner", "Bounds" }, value = o.BoxStyle, callback = function(v) o.BoxStyle = v end })
	tab:CreateToggle({ name = "Creature Name", value = o.ShowName, callback = function(v) o.ShowName = v end })
	tab:CreateToggle({ name = "Health Bar", value = o.ShowHealthBar, callback = function(v) o.ShowHealthBar = v end })
	tab:CreateToggle({ name = "Health Number", value = o.ShowHealthText, callback = function(v) o.ShowHealthText = v end })
	tab:CreateToggle({ name = "Head Dot", value = o.ShowHeadDot, callback = function(v) o.ShowHeadDot = v end })
	tab:CreateSlider({ name = "Max Drawn Creatures", range = { 10, 80 }, increment = 5, value = o.MaxEntries, callback = function(v) o.MaxEntries = v end })
	tab:CreateSlider({ name = "ESP Text Size", range = { 10, 20 }, increment = 1, value = o.TextSize, callback = function(v) o.TextSize = v end })

	tab:CreateDivider({ text = "Target Card" })
	tab:CreateToggle({ name = "Creature Card (game HUD style)", value = o.CardEnabled, callback = function(v)
		o.CardEnabled = v
		if not v and CE.Card then CE.Card:Hide() end
	end })
	tab:CreateSlider({ name = "Card Pick Radius", range = { 60, 500 }, increment = 10, value = o.CardFov, suffix = "px", callback = function(v) o.CardFov = v end })

	tab:CreateDivider({ text = "3D Preview" })
	local holder = tab:CreateCustom(236)
	local pv = CE.NewPreview(holder, UDim2.new(1, -28, 1, -6))
	pv.Root.Position = UDim2.fromOffset(14, 3)
	CE.PreviewObj = pv
	pv.playerOptions = function()
		local v = Hub.values
		return {
			ShowBox = v["Player Box"] ~= false, BoxStyle = "Corner", ShowName = v["Player Name"] ~= false,
			ShowDistance = v["Player Distance"] ~= false, ShowHealthBar = v["Player HP"] ~= false,
			ShowTracer = v["Player Tracer"] == true, ShowTool = v["Player Weapon"] == true, ShowHeadDot = false,
			Color = Color3.fromRGB(255, 95, 95),
		}
	end
	tab:CreateDropdown({ name = "Preview Target", options = { "Creature", "Player" }, value = "Creature", callback = function(v) pv:SetMode(v) end })
	tab:CreateDropdown({ name = "Preview Species", options = speciesNames(), value = "dodo", callback = function(v) pv:SetSpecies(v) end })
	tab:CreateButton({ name = "Refresh Preview Model", callback = function() pv:Refresh() end })
end

local function attachPlayers()
	local PP = GENV.PE_Players
	if not PP then say("PE_Players not running; skipping player widgets tab") return end
	local o = PP.Options
	local tab = getTab("Players")
	tab:CreateDivider({ text = "Gear Card" })
	tab:CreateToggle({ name = "Gear Card", value = o.CardEnabled, callback = function(v) o.CardEnabled = v end })
	tab:CreateSlider({ name = "Card Pick Radius", range = { 60, 500 }, increment = 10, value = o.CardPickRadius, suffix = "px", callback = function(v) o.CardPickRadius = v end })
	tab:CreateSlider({ name = "Card Max Distance", range = { 100, 1500 }, increment = 25, value = o.CardMaxDist, suffix = "m", callback = function(v) o.CardMaxDist = v end })
	tab:CreateDivider({ text = "Nearby List" })
	tab:CreateToggle({ name = "Nearby Player List", value = o.ListEnabled, callback = function(v) o.ListEnabled = v end })
	tab:CreateSlider({ name = "List Rows", range = { 1, 10 }, increment = 1, value = o.ListCount, callback = function(v) o.ListCount = v end })
	tab:CreateSlider({ name = "List Max Distance", range = { 100, 2000 }, increment = 50, value = o.ListMaxDist, suffix = "m", callback = function(v) o.ListMaxDist = v end })
	tab:CreateDivider({ text = "Card Contents" })
	tab:CreateToggle({ name = "Show Held Item", value = o.ShowHeld, callback = function(v) o.ShowHeld = v end })
	tab:CreateToggle({ name = "Show Shield", value = o.ShowShield, callback = function(v) o.ShowShield = v end })
	tab:CreateToggle({ name = "Show Armor", value = o.ShowArmor, callback = function(v) o.ShowArmor = v end })
	tab:CreateToggle({ name = "Show Action", value = o.ShowAction, callback = function(v) o.ShowAction = v end })
	tab:CreateToggle({ name = "Show Tribe", value = o.ShowTribe, callback = function(v) o.ShowTribe = v end })
end

local function attachSettings()
	local tab = getTab("Settings")
	tab:CreateDivider({ text = "Hub" })
	tab:CreateKeybind({ name = "Menu Key", value = Enum.KeyCode.RightShift, callback = function(key)
		if typeof(key) == "EnumItem" and window then pcall(function() window:SetToggleKey(key) end) end
	end })
	if ui and ui.ListThemes then
		local themes = ui:ListThemes()
		if type(themes) == "table" and #themes > 0 then
			tab:CreateDropdown({ name = "Theme", options = themes, value = themes[1], callback = function(v) pcall(ui.SetTheme, ui, v) end })
		end
	end
	if ui and ui.ListFonts then
		local fonts = ui:ListFonts()
		if type(fonts) == "table" and #fonts > 0 then
			tab:CreateDropdown({ name = "UI Font", options = fonts, value = fonts[1], callback = function(v) pcall(ui.SetFont, ui, v) end })
		end
	end
	tab:CreateDivider({ text = "HUD Overlays" })
	tab:CreateButton({ name = "Reset HUD Positions", callback = function()
		if ui then pcall(function() ui:ResetHudPositions() end) end
		say("HUD overlay positions reset to defaults")
	end })
	tab:CreateButton({ name = "Print Shot Report (bow / server check)", callback = function()
		local PE = GENV.PE_Features
		print("[PE] " .. (PE and PE.Report() or "PE_Features not running"))
	end })
	tab:CreateButton({ name = "Unload Hub + Modules", callback = function() Hub.Unload() end })
end

function attachModules()
	pcall(attachFeatures)
	pcall(attachCreatures)
	pcall(attachPlayers)
	task.delay(2.5, function() if not Hub.unloaded then pcall(attachSettings) end end)
end

function buildWindow()
	if ui then pcall(function() ui:Unload() end) end
	table.clear(Hub.tabs)
	table.clear(Hub.controls)
	table.clear(Hub.values)
	window = ui:Window({ title = "PRIMAL EVOLVED", toggleKey = Enum.KeyCode.RightShift })
	return true
end

-- 5. Creature card driver --------------------------------------------------------------------------------------
local lastCard = 0
table.insert(Hub.conns, RunService.RenderStepped:Connect(function()
	local CE = GENV.PE_Creature
	if not CE or not CE.Options.CardEnabled or not CE.Card then return end
	local now = os.clock()
	if now - lastCard < 0.1 then return end
	lastCard = now
	local pick
	local psa = GENV.PSA
	local t = psa and psa.state and psa.state.target
	if t and t.model and t.model.Parent and t.model:GetAttribute("Species") then pick = t.model end
	if not pick then
		local cam = workspace.CurrentCamera
		local f = workspace:FindFirstChild("BadWaveCreatures")
		if cam and f then
			local centre = cam.ViewportSize / 2
			local best
			for _, m in ipairs(f:GetChildren()) do
				local hb = m:IsA("Model") and m:FindFirstChild("Hitbox")
				if hb then
					local sp, on = cam:WorldToViewportPoint(hb.Position)
					if on and sp.Z > 0 and sp.Z < 400 then
						local px = (Vector2.new(sp.X, sp.Y) - centre).Magnitude
						if px < CE.Options.CardFov and (not best or px < best) then best, pick = px, m end
					end
				end
			end
		end
	end
	if pick then CE.Card:Set(pick) else CE.Card:Hide() end
end))

-- Lifecycle -----------------------------------------------------------------------------------------------------
function Hub.Unload()
	if Hub.unloaded then return end
	Hub.unloaded = true
	for _, c in ipairs(Hub.conns) do pcall(function() c:Disconnect() end) end
	GENV.__PE_RAYFIELD = nil
	if ui then pcall(function() ui:Unload() end) end
	for _, k in ipairs({ "PE_Creature", "PE_Features", "PE_Players" }) do
		local m = GENV[k]
		if m and type(m.Unload) == "function" then pcall(m.Unload, m) end
	end
	local suite = GENV.BadWaveSuite
	if suite and type(suite.unload) == "function" then pcall(suite.unload) end
	local psa = GENV.PSA
	if psa and type(psa.unload) == "function" then pcall(psa.unload) end -- aim engine: scan loop, hotkeys, redirect
	GENV.PE_Hub = nil
end

if buildWindow() then
	attachModules()
	say("ready. Progression suite loads next in this file; its tabs appear in this window. Menu key: RightShift.")
end
return Hub
