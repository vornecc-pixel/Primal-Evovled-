--!nonstrict
-- PE_Features: dino instant turn, FOV changer, bow instant charge, bow rapid fire (legit cadence + optional raw replay),
-- auto shoot (bow + gun), dead body ESP, and a ProjectileSync verifier that reports what the SERVER actually did.
-- Facts used (read live from this game's modules):
--   Fire remote: [9]=draw (0..1), [10]=shotId uint16, rate limit Burst 6 / 4 per sec. Bow def: fullDraw 1.2s, minDraw 0.3s, reload 0.6s.
--   Server spawn/hit events: Net.serverEvent("ProjectileSync") -> array of { k="s"|"h"|..., u=userId, id, vel, hit="creature"|"world"|"none" }.
--   RideDefs.params(...) returns a fresh table with turnRate / swimTurnRate used by RideMath.step on the client.
-- Everything marked UNVERIFIED needs one in-game run; use PE.Report() afterwards.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GENV = getgenv()
if GENV.PE_Features and type(GENV.PE_Features.Unload) == "function" then pcall(GENV.PE_Features.Unload) end

local LP = Players.LocalPlayer
local PE = { Unloaded = false, conns = {}, drawings = {} }
GENV.PE_Features = PE

PE.Cfg = {
	DinoInstantTurn = false, TurnMult = 40,
	FovChanger = false, Fov = 90,
	BowInstantCharge = false,
	BowRapidFire = false,        -- hold LMB: cycles press/release at the fastest cadence the server's own rules allow
	RapidRaw = false,            -- EXPERIMENTAL: replay extra Fire packets after each legit shot. UNVERIFIED
	RapidRawExtra = 2, RapidRawGap = 0.12,
	AutoShoot = false, AutoShootBow = true, AutoShootGun = true, AutoShootMaxDist = 300,
	ShowBodies = false, BodyMaxDist = 600,
	Debug = true,
}
local CFG = PE.Cfg

-- UI manifest: the host script builds controls from this list (tab, group, kind, label, key, range).
PE.Controls = {
	{ tab = "Combat", group = "Weapon Options", kind = "toggle", label = "Bow Instant Charge", key = "BowInstantCharge" },
	{ tab = "Combat", group = "Weapon Options", kind = "toggle", label = "Bow Rapid Fire", key = "BowRapidFire" },
	{ tab = "Combat", group = "Weapon Options", kind = "toggle", label = "Rapid Fire raw replay (experimental)", key = "RapidRaw" },
	{ tab = "Combat", group = "Auto Shoot", kind = "toggle", label = "Auto Shoot", key = "AutoShoot" },
	{ tab = "Combat", group = "Auto Shoot", kind = "toggle", label = "Auto Shoot with bows", key = "AutoShootBow" },
	{ tab = "Combat", group = "Auto Shoot", kind = "toggle", label = "Auto Shoot with guns", key = "AutoShootGun" },
	{ tab = "Combat", group = "Auto Shoot", kind = "slider", label = "Auto Shoot max distance", key = "AutoShootMaxDist", min = 50, max = 600, step = 10 },
	{ tab = "Movement", group = "Dinosaur", kind = "toggle", label = "Dino Instant Turn", key = "DinoInstantTurn" },
	{ tab = "Movement", group = "Dinosaur", kind = "slider", label = "Turn rate multiplier", key = "TurnMult", min = 2, max = 200, step = 1 },
	{ tab = "Visuals", group = "Camera", kind = "toggle", label = "FOV Changer", key = "FovChanger" },
	{ tab = "Visuals", group = "Camera", kind = "slider", label = "Field of view", key = "Fov", min = 40, max = 120, step = 1 },
	{ tab = "Visuals", group = "Player ESP", kind = "toggle", label = "Show dead bodies", key = "ShowBodies" },
	{ tab = "Visuals", group = "Player ESP", kind = "slider", label = "Body ESP distance", key = "BodyMaxDist", min = 50, max = 1500, step = 25 },
}

local function say(...) if CFG.Debug then print("[PE]", ...) end end

-- Held weapon -----------------------------------------------------------------------------------------------
local M = {}
pcall(function()
	local S = ReplicatedStorage.BadWave.Shared
	M.ItemDefs = require(S.ItemDefs)
	M.RideDefs = require(S.RideDefs)
	M.Net = require(S.Net)
	M.InventoryUI = require(ReplicatedStorage.BadWave.Client.InventoryUI)
end)

local function heldRanged()
	if not (M.InventoryUI and M.ItemDefs) then return nil end
	local ok, r = pcall(function()
		local snap = M.InventoryUI.snapshot()
		if not snap or not snap.c then return nil end
		for _, e in snap.c.hotbar do
			if e.s == snap.active then
				local d = M.ItemDefs.get(e.i)
				return d and d.ranged or nil
			end
		end
		return nil
	end)
	return ok and r or nil
end
local function isBow(r) return r ~= nil and r.fullDraw ~= nil end

-- Server verifier ---------------------------------------------------------------------------------------------
local S = { sent = 0, spawned = 0, lastSpeed = 0, speeds = {}, hits = { creature = 0, world = 0, none = 0, other = 0 }, rawSent = 0, track = {} }
PE.Stats = S

local function onSync(batch)
	if type(batch) ~= "table" then return end
	for _, j in pairs(batch) do
		if type(j) == "table" then
			if j.k == "s" and j.u == LP.UserId then
				S.spawned += 1
				if typeof(j.vel) == "Vector3" then
					S.lastSpeed = j.vel.Magnitude
					table.insert(S.speeds, S.lastSpeed)
					if #S.speeds > 12 then table.remove(S.speeds, 1) end
				end
				if j.id then S.track[j.id] = true end
				say(("server spawned your shot id=%s speed=%.1f"):format(tostring(j.id), S.lastSpeed))
			elseif j.hit and j.id and S.track[j.id] then
				S.track[j.id] = nil
				local k = S.hits[j.hit] ~= nil and j.hit or "other"
				S.hits[k] += 1
				say("shot result: " .. tostring(j.hit))
			end
		end
	end
end
pcall(function()
	table.insert(PE.conns, M.Net.serverEvent("ProjectileSync").OnClientEvent:Connect(onSync))
end)

function PE.Report()
	local avg = 0
	for _, v in ipairs(S.speeds) do avg += v end
	if #S.speeds > 0 then avg /= #S.speeds end
	return ("sent %d | server spawned %d | avg spawn speed %.1f | hits: creature %d, world %d, none %d | raw replays sent %d"):format(
		S.sent, S.spawned, avg, S.hits.creature, S.hits.world, S.hits.none, S.rawSent)
end

-- Fire hook (instant charge, packet counting, raw replay) -----------------------------------------------------
local rawBusy = false
local function fireHook(remote, ...)
	if remote.Name ~= "Fire" then return nil end
	local p = remote.Parent
	if not p or p.Name ~= "Remotes" then return nil end
	local a = table.pack(...)
	S.sent += 1
	local changed = false
	if CFG.BowInstantCharge and type(a[9]) == "number" and a[9] < 1 then
		a[9] = 1
		changed = true
	end
	if CFG.RapidRaw and not rawBusy and type(a[10]) == "number" then
		local copy = table.clone(a)
		task.spawn(function()
			rawBusy = true
			for k = 1, CFG.RapidRawExtra do
				task.wait(CFG.RapidRawGap)
				copy[10] = (a[10] + k) % 65536
				if type(copy[11]) == "number" then copy[11] = workspace:GetServerTimeNow() end
				S.rawSent += 1
				pcall(function() remote:FireServer(table.unpack(copy, 1, copy.n)) end)
			end
			rawBusy = false
		end)
	end
	return changed and a or nil
end

if not GENV.__PE_HOOKED then
	local old
	old = hookmetamethod(game, "__namecall", newcclosure(function(self, ...)
		local method = getnamecallmethod()
		local fn = GENV.__PE_FIRE
		if fn and method == "FireServer" and not checkcaller() then
			local ok, packed = pcall(fn, self, ...)
			setnamecallmethod(method)
			if ok and packed then return old(self, table.unpack(packed, 1, packed.n)) end
		end
		setnamecallmethod(method)
		return old(self, ...)
	end))
	GENV.__PE_HOOKED = true
end
GENV.__PE_FIRE = fireHook

-- Dino instant turn -------------------------------------------------------------------------------------------
PE.turnHooked = false
pcall(function()
	if M.RideDefs and not GENV.__PE_TURNHOOK then
		local orig
		orig = hookfunction(M.RideDefs.params, function(...)
			local p = orig(...)
			local cfg = GENV.PE_Features and GENV.PE_Features.Cfg
			if cfg and cfg.DinoInstantTurn and type(p) == "table" then
				if type(p.turnRate) == "number" then
					GENV.PE_Features.Stats.turnBase = GENV.PE_Features.Stats.turnBase or p.turnRate
					p.turnRate = p.turnRate * cfg.TurnMult
				end
				if type(p.swimTurnRate) == "number" then p.swimTurnRate = p.swimTurnRate * cfg.TurnMult end
			end
			return p
		end)
		GENV.__PE_TURNHOOK = true
		PE.turnHooked = true
	end
end)

-- FOV changer ---------------------------------------------------------------------------------------------------
pcall(function()
	RunService:UnbindFromRenderStep("PE_Fov")
end)
RunService:BindToRenderStep("PE_Fov", Enum.RenderPriority.Camera.Value + 5, function()
	if not CFG.FovChanger then return end
	local cam = workspace.CurrentCamera
	if cam and cam.FieldOfView > 45 then cam.FieldOfView = CFG.Fov end -- below ~45 the game is scoped/zoomed; leave it
end)

-- Auto shoot / rapid fire ---------------------------------------------------------------------------------------
local function psaTarget()
	local psa = GENV.PSA
	local t = psa and psa.state and psa.state.target
	if t and t.part and t.part.Parent then return t end
	return nil
end

local function ownTarget()
	local cam = workspace.CurrentCamera
	local f = workspace:FindFirstChild("BadWaveCreatures")
	if not cam or not f then return nil end
	local centre = cam.ViewportSize / 2
	local best, bestPx
	for _, m in ipairs(f:GetChildren()) do
		local hb = m:IsA("Model") and m:FindFirstChild("Hitbox")
		local o = m:GetAttribute("Owner")
		if hb and (o == nil or o == "w") and m:GetAttribute("State") ~= "Dead" then
			local d = (hb.Position - cam.CFrame.Position).Magnitude
			if d <= CFG.AutoShootMaxDist then
				local sp, on = cam:WorldToViewportPoint(hb.Position)
				if on and sp.Z > 0 then
					local px = (Vector2.new(sp.X, sp.Y) - centre).Magnitude
					if px < 160 and (not bestPx or px < bestPx) then best, bestPx = { part = hb, model = m }, px end
				end
			end
		end
	end
	return best
end

local shooting = false
local lastRelease = 0
local function menusOpen()
	if UserInputService:GetFocusedTextBox() then return true end
	local pg = LP:FindFirstChild("PlayerGui")
	for _, n in ipairs({ "BadWaveInventory", "BadWaveMenu" }) do
		local g = pg and pg:FindFirstChild(n)
		if g and g.Enabled then return true end
	end
	return false
end

local function shootLoop()
	while not PE.Unloaded do
		task.wait(0.03)
		local wantAuto = CFG.AutoShoot
		local wantRapid = CFG.BowRapidFire and UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton1)
		if (wantAuto or wantRapid) and not shooting and isrbxactive() and not menusOpen() then
			local r = heldRanged()
			local char = LP.Character
			local hum = char and char:FindFirstChildOfClass("Humanoid")
			if r and hum and hum.Health > 0 then
				local tgt = wantAuto and (psaTarget() or ownTarget()) or true
				local bow = isBow(r)
				if tgt and (not wantAuto or ((bow and CFG.AutoShootBow) or (not bow and CFG.AutoShootGun))) then
					shooting = true
					if bow then
						local reload = (r.reload or 0.6) + 0.06
						if os.clock() - lastRelease >= reload then
							local hold = CFG.BowInstantCharge and ((r.minDraw or 0.3) + 0.08) or (r.fullDraw + 0.05)
							mouse1press()
							local t0 = os.clock()
							while os.clock() - t0 < hold and not PE.Unloaded do task.wait(0.02) end
							mouse1release()
							lastRelease = os.clock()
						end
					else
						mouse1press()
						local t0 = os.clock()
						while os.clock() - t0 < 0.25 and not PE.Unloaded and (CFG.AutoShoot and (psaTarget() or ownTarget())) do task.wait(0.03) end
						mouse1release()
					end
					shooting = false
				end
			end
		end
	end
end
task.spawn(shootLoop)

-- Dead body ESP -------------------------------------------------------------------------------------------------
local function draw(kind, props)
	local ok, o = pcall(Drawing.new, kind)
	if not ok or not o then return nil end
	for k, v in pairs(props or {}) do pcall(function() o[k] = v end) end
	o.Visible = false
	table.insert(PE.drawings, o)
	return o
end
local bodyPool = {}
local function bodyLabel(i)
	if not bodyPool[i] then bodyPool[i] = draw("Text", { Size = 13, Center = true, Outline = true, Font = 2, Color = Color3.fromRGB(210, 210, 215) }) end
	return bodyPool[i]
end

local function bodyList()
	local list = {}
	local sl = workspace:FindFirstChild("BadWaveSleepers")
	if sl then
		for _, m in ipairs(sl:GetChildren()) do list[#list + 1] = { inst = m, name = "Sleeper " .. m.Name:gsub("Sleeper_", "") } end
	end
	for _, plr in ipairs(Players:GetPlayers()) do
		local ch = plr ~= LP and plr.Character
		local hum = ch and ch:FindFirstChildOfClass("Humanoid")
		if hum and hum.Health <= 0 then list[#list + 1] = { inst = ch, name = plr.DisplayName .. " (dead)" } end
	end
	local cont = workspace:FindFirstChild("BadWaveContainers")
	if cont then
		for _, c in ipairs(cont:GetChildren()) do
			local title = tostring(c:GetAttribute("Title") or "")
			local low = title:lower()
			if low:find("body") or low:find("corpse") or low:find("remains") or c:GetAttribute("Corpse") ~= nil or c:GetAttribute("DeathBag") ~= nil then
				list[#list + 1] = { inst = c, name = title ~= "" and title or "Body" }
			end
		end
	end
	return list
end

local bodiesAt, bodies = 0, {}
table.insert(PE.conns, RunService.RenderStepped:Connect(function()
	local cam = workspace.CurrentCamera
	local used = 0
	if CFG.ShowBodies and cam then
		local now = os.clock()
		if now - bodiesAt > 0.5 then bodiesAt = now bodies = bodyList() end
		for _, b in ipairs(bodies) do
			if b.inst.Parent then
				local pos = b.inst:IsA("Model") and b.inst:GetPivot().Position or (b.inst:IsA("BasePart") and b.inst.Position)
				if pos then
					local d = (pos - cam.CFrame.Position).Magnitude
					local sp, on = cam:WorldToViewportPoint(pos)
					if on and sp.Z > 0 and d <= CFG.BodyMaxDist then
						used += 1
						local t = bodyLabel(used)
						t.Text = ("%s  %dm"):format(b.name, d)
						t.Position = Vector2.new(sp.X, sp.Y)
						t.Visible = true
					end
				end
			end
		end
	end
	for i = used + 1, #bodyPool do bodyPool[i].Visible = false end
end))

-- Lifecycle -------------------------------------------------------------------------------------------------------
function PE:Set(key, value)
	if CFG[key] == nil then return false end
	CFG[key] = value
	return true
end

function PE:Unload()
	if self.Unloaded then return end
	self.Unloaded = true
	for _, c in ipairs(self.conns) do pcall(function() c:Disconnect() end) end
	for _, d in ipairs(self.drawings) do pcall(function() d:Remove() end) end
	pcall(function() RunService:UnbindFromRenderStep("PE_Fov") end)
	if GENV.__PE_FIRE == fireHook then GENV.__PE_FIRE = nil end
	GENV.PE_Features = nil
end

print("[PE] features loaded. dino turn hook installed: " .. tostring(PE.turnHooked or GENV.__PE_TURNHOOK == true))
return PE
