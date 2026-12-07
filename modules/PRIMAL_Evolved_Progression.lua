-- PRIMAL EVOLVED // UNIFIED SUITE
-- aim engine: PSA v3 (ProjectileMath solver) | features: BadWave Suite
--!nonstrict
-- PSA v3: pSilent aim, Bad Wave framework (universe 10775092853).
-- Evidence from this session: with the camera fields synced, the server spawned arrows along our direction and one of
-- four shots registered "hit creature" (ProjectileSync). The misses were flight-path error, so v3 solves the arrow path
-- with the game's own ProjectileMath.position (gravity, drag, fall delay) instead of a straight line.
--   Fire    (bow)  : [1]slot [2]ammoIdx [3-5]origin [6-8]dir [9]draw [10]shotId [11]ts [12-14]camPos [15-17]camLook [18]dist
--   FireGun (gun)  : [1]slot [2-4]origin [5-7]dir [8]ads [9]shotId [10]ts [11-13]camPos [14-16]camLook [17]dist

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Stats = game:GetService("Stats")

local GENV = getgenv()
if GENV.PSA and type(GENV.PSA.unload) == "function" then pcall(GENV.PSA.unload) end

do
	local bw = ReplicatedStorage:FindFirstChild("BadWave")
	local rem = bw and bw:FindFirstChild("Remotes")
	if not (rem and rem:FindFirstChild("Fire") and rem:FindFirstChild("FireGun")) then
		warn("[PSA] Fire/FireGun remotes not found; not loading")
		return
	end
end

local LP = Players.LocalPlayer

local CFG = {
	Enabled = true,
	Targets = "Both",           -- "Creatures" | "Players" | "Both"   (; cycles)
	HeadAim = true,             -- aim at the derived head point instead of hitbox centre
	HeadAimUp = 0.15,           -- extra height as a fraction of hitbox height
	AimTamed = false,           -- tames have Owner like "t:359"; wild creatures are "w"
	Priority = "Crosshair",     -- "Crosshair" | "Distance"
	AimHeight = "Center",       -- "Low" | "Center" | "Upper" (creature hitbox height fraction; ' cycles). Head not calibrated
	PlayerBone = "Head",        -- "Head" | "Torso"
	FOVPixels = 220,            -- base radius (, and . adjust)
	DistFov = true,             -- circle grows when the target is close, shrinks when far
	DistFovRef = 80, DistFovMin = 0.5, DistFovMax = 2.0,
	Sticky = true,              -- keep the current lock unless another target is clearly closer to the crosshair
	StickyPx = 60,
	MaxDistance = 500,
	MinDistance = 3,
	VisibleOnly = false,
	MaxRedirectDeg = 35,
	Lead = true,
	MaxTargetSpeed = 60,        -- studs/s; faster estimates are treated as noise
	LatencyScale = 1.0,         -- multiplies the measured Data Ping (round trip) added to the lead time
	LatencyExtraMs = 0,
	MaxFlightTime = 4,
	BowFullDraw = false,        -- send draw = 1 on every bow shot (/ toggles). Server acceptance UNVERIFIED
	SyncCam = true,             -- rewrite the packet camera look/dist so they agree with the new direction
	GunSpeed = nil,             -- studs/s for FireGun; nil = hitscan (only latency lead). UNKNOWN
	ShowFOV = true, ShowSnapline = true, ShowPredicted = true,
	CustomCrosshair = true,      -- drawn crosshair in the logo purple
	CrosshairFollowMouse = true, -- crosshair + FOV anchor track the cursor (centre when locked)
	CrosshairSize = 9,           -- line length, px
	CrosshairGap = 5,            -- gap from the aim point, px
	FlashSeconds = 0.4,
	Debug = true,
	-- Head calibration (shared with the feature layer so aim, snapline and ESP all land on one point)
	HeadAxisSign = 1,
	-- Backtrack: players only. The server re-winds hitboxes, so shoot the position it still believes.
	BacktrackPlayers = true,
	BacktrackMs = 120,
	-- Silent-aim ignore sets. Keys are state names; true = skip that state.
	IgnorePlayerStates = {},   -- Dead / Unconscious / Sleeping / Alive
	IgnoreCreatureStates = {}, -- Dead / Unconscious / Tamed / Wild
	-- Manipulation: how far the spawn point may be nudged from the player chasing line-of-sight.
	ManipMaxOffset = 10,
}

local STATE = { target = nil, redirected = 0, passed = 0, manip = 0, last = nil, flashUntil = 0, log = {}, conns = {}, drawings = {}, unloaded = false, preview = nil }

-- Streamed-out characters have no body parts, so a local invisible proxy part carries the pivot
-- point. CanQuery=false keeps it out of the visibility raycast; it never replicates.
local playerProxies = setmetatable({}, { __mode = "k" })
local function playerProxy(ch)
	local pr = playerProxies[ch]
	if pr and pr.Parent then return pr end
	local ok, part = pcall(function()
		local p = Instance.new("Part")
		p.Name = "PSA_Point"
		p.Anchored, p.CanCollide, p.CanTouch, p.CanQuery, p.Massless = true, false, false, false, true
		p.Transparency = 1
		p.Size = Vector3.new(0.4, 0.4, 0.4)
		p.Parent = workspace.CurrentCamera or workspace
		return p
	end)
	if ok and part then playerProxies[ch] = part return part end
	return nil
end

local M = {}
pcall(function()
	local Shared = ReplicatedStorage.BadWave.Shared
	M.AimMath = require(Shared.AimMath)
	M.RangedDefs = require(Shared.RangedDefs)
	M.PM = require(Shared.ProjectileMath)
	M.ItemDefs = require(Shared.ItemDefs)
	M.InventoryUI = require(ReplicatedStorage.BadWave.Client.InventoryUI)
end)

local function finite3(x, y, z)
	return type(x) == "number" and type(y) == "number" and type(z) == "number"
		and x == x and y == y and z == z and math.abs(x) < 1e7 and math.abs(y) < 1e7 and math.abs(z) < 1e7
end

local function draw(kind)
	if typeof(Drawing) ~= "table" or type(Drawing.new) ~= "function" then return nil end
	local ok, o = pcall(Drawing.new, kind)
	if ok and o then table.insert(STATE.drawings, o) return o end
	return nil
end

local fovCircle = draw("Circle")
if fovCircle then fovCircle.Thickness = 1 fovCircle.Filled = false fovCircle.Transparency = 0.6 fovCircle.Visible = false end
local targetDot = draw("Circle")
if targetDot then targetDot.Thickness = 2 targetDot.Filled = false targetDot.Radius = 8 targetDot.Visible = false end
local predDot = draw("Circle")
if predDot then predDot.Thickness = 2 predDot.Filled = true predDot.Radius = 4 predDot.Color = Color3.fromRGB(80, 200, 255) predDot.Visible = false end
local snapLine = draw("Line")
if snapLine then snapLine.Transparency = 1 snapLine.Visible = false end
local statusText = draw("Text")
if statusText then statusText.Size = 14 statusText.Center = true statusText.Outline = true statusText.Visible = false end

local YELLOW, RED, GREEN, WHITE = Color3.fromRGB(255, 200, 60), Color3.fromRGB(255, 90, 90), Color3.fromRGB(80, 255, 120), Color3.fromRGB(255, 255, 255)
local PURPLE = Color3.fromRGB(168, 85, 247) -- logo purple: crosshair + FOV ring
local PURPLE_DARK = Color3.fromRGB(26, 10, 40) -- crosshair underlay for contrast

-- Aim anchor: follows the mouse cursor (PlayerMouse is viewport-space, so it stays
-- aligned with the ESP / snapline / FOV drawing space). With a locked cursor
-- (shift-lock / first person) the mouse IS the screen centre, so nothing changes there.
local playerMouse = LP:GetMouse()
local function aimPoint(vp)
	if CFG.CrosshairFollowMouse then
		return Vector2.new(playerMouse.X, playerMouse.Y)
	end
	return Vector2.new(vp.X / 2, vp.Y / 2)
end

-- Custom crosshair (logo purple, dark underlay so it reads on bright terrain)
local xhUnder, xhCore = {}, {}
for i = 1, 4 do
	local u = draw("Line")
	if u then u.Thickness = 4 u.Color = PURPLE_DARK u.Visible = false end
	xhUnder[i] = u
	local c = draw("Line")
	if c then c.Thickness = 2 c.Color = PURPLE c.Visible = false end
	xhCore[i] = c
end
local xhDotU = draw("Circle")
if xhDotU then xhDotU.Filled = true xhDotU.Radius = 3 xhDotU.Color = PURPLE_DARK xhDotU.Visible = false end
local xhDot = draw("Circle")
if xhDot then xhDot.Filled = true xhDot.Radius = 1.5 xhDot.Color = PURPLE xhDot.Visible = false end
local xhRing = draw("Circle")
if xhRing then xhRing.Filled = false xhRing.Thickness = 1 xhRing.Radius = 13 xhRing.Color = PURPLE xhRing.Transparency = 0.75 xhRing.Visible = false end

-- Target tracking ---------------------------------------------------------------------------------------------
local creatureCache, creatureCacheAt = {}, 0
local velocity = setmetatable({}, { __mode = "k" })

local function isWild(m)
	local o = m:GetAttribute("Owner")
	return o == nil or o == "w" or o == ""
end

local function trackVelocity(model, pos, now)
	local rec = velocity[model]
	if not rec then velocity[model] = { pos = pos, t = now, v = Vector3.zero } return end
	local dt = now - rec.t
	if dt >= 0.05 and dt < 0.6 then
		local v = (pos - rec.pos) / dt
		if v.Magnitude > CFG.MaxTargetSpeed then v = rec.v end
		rec.v = rec.v:Lerp(v, 0.5)
		rec.pos, rec.t = pos, now
	elseif dt >= 0.6 then
		rec.pos, rec.t, rec.v = pos, now, Vector3.zero
	end
end

-- Position history for player backtrack. The server rewinds hitboxes to compensate for latency; if
-- we shoot the client's current head while the server tests the shot against a ~120ms-old hitbox, a
-- strafing player is missed by a body width. Keeping a short ring and aiming at now - BacktrackMs
-- puts the shot back where the server's hitbox actually is.
local history = setmetatable({}, { __mode = "k" })
local function recordHistory(model, pos, now)
	local h = history[model]
	if not h then
		h = {}
		history[model] = h
	end
	h[#h + 1] = { t = now, p = pos }
	while #h > 2 and now - h[1].t > 0.6 do
		table.remove(h, 1)
	end
end
local function historyAt(model, now)
	local h = history[model]
	if not h or #h == 0 then return nil end
	local want = now - (CFG.BacktrackMs or 120) / 1000
	for i = #h, 1, -1 do
		if h[i].t <= want then return h[i].p end
	end
	return h[1].p
end

-- Creature "head": horizontal long axis only, pushed to the forward end and biased up. The old
-- version let a tall box put the head straight above the model, which is why side shots drifted.
local function creatureHead(part)
	local size = part.Size
	local cf = part.CFrame
	local horiz = if size.X > size.Z then cf.RightVector else cf.LookVector
	local half = math.max(size.X, size.Z) * 0.5
	local sign = CFG.HeadAxisSign or 1
	local base = part.Position + horiz * (half * 0.92 * sign)
	return base + cf.UpVector * (size.Y * math.max(CFG.HeadAimUp or 0.15, 0.2) + 0.1)
end

local function aimPosition(tgt)
	if tgt.btPos then return tgt.btPos end
	local part = tgt.part
	if tgt.kind == "player" then
		local head = part.Parent and part.Parent:FindFirstChild("Head")
		if head and head:IsA("BasePart") then return head.Position end
		return part.Position
	end
	if tgt.kind == "creature" then
		local model = tgt.model
		local head = model and model:FindFirstChild("Head")
		if head and head:IsA("BasePart") then return head.Position end
		if CFG.HeadAim then return creatureHead(part) end
		local f = CFG.AimHeight == "Upper" and 0.25 or CFG.AimHeight == "Low" and -0.25 or 0
		if f ~= 0 then return part.Position + Vector3.new(0, part.Size.Y * f, 0) end
	end
	return part.Position
end

-- State predicates for the silent-aim ignore dropdowns -------------------------------------------
local function playerStateName(plr, ch, hum)
	if plr:GetAttribute("Dead") == true or (ch and ch:GetAttribute("Dead") == true) then return "Dead" end
	if hum and hum.Health <= 0 then return "Dead" end
	if (ch and ch:GetAttribute("State") == "Unconscious") or (hum and hum:GetState() == Enum.HumanoidStateType.PlatformStanding) then
		return "Unconscious"
	end
	if plr:GetAttribute("Sleeping") == true or plr:GetAttribute("Sleeper") == true then return "Sleeping" end
	return "Alive"
end
local function creatureStateName(cr)
	local st = cr:GetAttribute("State")
	if st == "Dead" then return "Dead" end
	if st == "Unconscious" then return "Unconscious" end
	local o = cr:GetAttribute("Owner")
	if o == nil or o == "w" or o == "" then return "Wild" end
	return "Tamed"
end
local function playerIgnored(plr, ch, hum)
	local s = CFG.IgnorePlayerStates
	return type(s) == "table" and s[playerStateName(plr, ch, hum)] == true
end
local function creatureIgnored(cr)
	local s = CFG.IgnoreCreatureStates
	return type(s) == "table" and s[creatureStateName(cr)] == true
end

local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude
rayParams.IgnoreWater = true
local function visible(camPos, point, model)
	local filter = { model }
	if LP.Character then table.insert(filter, LP.Character) end
	rayParams.FilterDescendantsInstances = filter
	return workspace:Raycast(camPos, point - camPos, rayParams) == nil
end

local function latencySeconds()
	local ms = 80
	pcall(function() ms = Stats.Network.ServerStatsItem["Data Ping"]:GetValue() end)
	return (ms * CFG.LatencyScale + CFG.LatencyExtraMs) / 1000
end

-- Aim solver --------------------------------------------------------------------------------------------------
local function heldRanged(slot)
	if not (M.InventoryUI and M.ItemDefs) then return nil end
	local ok, r = pcall(function()
		local snap = M.InventoryUI.snapshot()
		if not snap or not snap.c then return nil end
		local want = slot or snap.active
		for _, entry in snap.c.hotbar do
			if entry.s == want then
				local d = M.ItemDefs.get(entry.i)
				return d and d.ranged or nil
			end
		end
		return nil
	end)
	return ok and r or nil
end

-- Finds the launch direction whose simulated path (the game's own ProjectileMath.position) meets the moving target.
local function solveArrow(origin, tpos, tvel, speed, r, lat)
	local PM, RD = M.PM, M.RangedDefs
	local g, drag, fall = RD.gravityFor(r), RD.drag(), RD.fallDelayFor(r)
	local zero = Vector3.zero
	local function parts(T)
		local b = PM.position(origin, zero, g, drag, T, fall)
		local a = (PM.position(origin, Vector3.xAxis, g, drag, T, fall) - b).X
		return a, b
	end
	local function at(T) return tpos + tvel * (T + lat) end
	local function f(T)
		local a, b = parts(T)
		return (at(T) - b).Magnitude - a * speed
	end
	local step = 0.03
	local prevT, prevF = step, f(step)
	local T = nil
	local t = step * 2
	while t <= CFG.MaxFlightTime do
		local cur = f(t)
		if prevF > 0 and cur <= 0 then
			local lo, hi = prevT, t
			for _ = 1, 24 do
				local mid = (lo + hi) / 2
				if f(mid) > 0 then lo = mid else hi = mid end
			end
			T = (lo + hi) / 2
			break
		end
		prevT, prevF = t, cur
		t += step
	end
	if not T then return nil end
	local a, b = parts(T)
	local need = (at(T) - b) / (a * speed)
	if need.Magnitude < 0.5 then return nil end
	return need.Unit, at(T), T
end

-- returns dir, point, flightTime, speed, reason
local function computeAim(origin, tgt, r, drawArg, isBow)
	local pos = aimPosition(tgt)
	local rec = velocity[tgt.model]
	local vel = (CFG.Lead and rec) and rec.v or Vector3.zero
	local lat = CFG.Lead and latencySeconds() or 0
	-- If the player point is already rewound, the remaining lead is flight time only: subtracting
	-- the backtrack window avoids aiming a full latency in front of a point that is already behind.
	if tgt.btPos then
		lat = math.max(lat - (CFG.BacktrackMs or 120) / 1000, 0)
	end
	if isBow and r and M.PM and M.RangedDefs then
		local dArg = CFG.BowFullDraw and 1 or drawArg
		if type(dArg) ~= "number" then dArg = 1 end
		local speed = M.PM.launchSpeed(dArg, r.speedMin, r.speedMax)
		local ok, dir, point, T = pcall(solveArrow, origin, pos, vel, speed, r, lat)
		if not ok then return nil, nil, nil, speed, "solver error: " .. tostring(dir) end
		if not dir then return nil, nil, nil, speed, "out of range" end
		return dir, point, T, speed, nil
	end
	local speed = CFG.GunSpeed
	if speed and speed > 1 then
		local t = (pos - origin).Magnitude / speed
		for _ = 1, 2 do t = ((pos + vel * (t + lat)) - origin).Magnitude / speed end
		local point = pos + vel * (t + lat)
		return (point - origin).Unit, point, t, speed, nil
	end
	local point = pos + vel * lat
	local d = point - origin
	if d.Magnitude < 0.5 then return nil, nil, nil, nil, "too close" end
	return d.Unit, point, 0, nil, nil
end

-- Scan ----------------------------------------------------------------------------------------------------------
local function setVisible(on)
	for _, d in ipairs({ fovCircle, targetDot, predDot, snapLine, statusText }) do if d then d.Visible = on end end
end

-- Nearest point to the player, along the aim line, from which the target is actually visible.
-- The old code teleported the origin onto the target, which the server rejects (origin far from the
-- player), so the shot never damaged anything and never consumed ammo. This keeps the origin near
-- the player and only nudges it sideways/up until a wall stops blocking: server-legal, and it routes
-- the projectile around cover instead of through it.
local manipParams = RaycastParams.new()
manipParams.FilterType = Enum.RaycastFilterType.Exclude
manipParams.IgnoreWater = true
local function findSpawnLOS(from, aimPt, tgt)
	local base = aimPt - from
	if base.Magnitude < 0.01 then return nil end
	local fwd = base.Unit
	local right = fwd:Cross(Vector3.yAxis)
	if right.Magnitude < 1e-3 then right = Vector3.xAxis else right = right.Unit end
	local upv = right:Cross(fwd).Unit
	local filt = {}
	if tgt and tgt.model then filt[#filt + 1] = tgt.model end
	if LP.Character then filt[#filt + 1] = LP.Character end
	manipParams.FilterDescendantsInstances = filt
	local maxOff = math.clamp(CFG.ManipMaxOffset or 10, 1, 40)
	local best, bestScore
	for f = 1, maxOff do
		for _, lat in ipairs({ 0, 1, -1, 2, -2 }) do
			for _, vert in ipairs({ 0.5, 1.5, -0.5 }) do
				local cand = from + fwd * f + right * lat + upv * vert
				if not workspace:Raycast(from, cand - from, manipParams) then
					if not workspace:Raycast(cand, aimPt - cand, manipParams) then
						local score = f + math.abs(lat) * 0.6 + math.abs(vert) * 0.3
						if not bestScore or score < bestScore then bestScore = score best = cand end
					end
				end
			end
		end
		if best then break end
	end
	return best
end

local function scan()
	local cam = workspace.CurrentCamera
	if not cam or not LP.Character then STATE.target = nil setVisible(false) return end
	local now = os.clock()
	local minScanGap = if getgenv().PSA_PERF then 0.1 else 1 / 45 -- ~45 scans/s cap; redirects read the cached target
	if now - (STATE.lastScan or 0) < minScanGap then
		return
	end
	STATE.lastScan = now
	local vp = cam.ViewportSize
	local centre = aimPoint(vp) -- crosshair anchor: mouse cursor (or screen centre when locked)
	local camPos = cam.CFrame.Position
	local prev = STATE.target and STATE.target.model
	local best, bestScore, prevEntry = nil, math.huge, nil

	local function consider(model, part, kind)
		trackVelocity(model, part.Position, now)
		local tmp = { model = model, part = part, kind = kind }
		local pos = aimPosition(tmp)
		recordHistory(model, pos, now)
		local dist = (pos - camPos).Magnitude
		if dist > CFG.MaxDistance or dist < CFG.MinDistance then return end
		local sp, onScreen = cam:WorldToViewportPoint(pos)
		if not onScreen or sp.Z <= 0 then return end
		local px = (Vector2.new(sp.X, sp.Y) - centre).Magnitude
		local allowed = CFG.FOVPixels
		if CFG.DistFov then allowed = allowed * math.clamp(CFG.DistFovRef / math.max(dist, 1), CFG.DistFovMin, CFG.DistFovMax) end
		if model == prev and CFG.Sticky then allowed = allowed * 1.25 end
		if px > allowed then return end
		if CFG.VisibleOnly and not visible(camPos, pos, model) then return end
		local entry = { model = model, part = part, kind = kind, t = now, screen = Vector2.new(sp.X, sp.Y), dist = dist, px = px }
		if kind == "player" and CFG.BacktrackPlayers then
			entry.btPos = historyAt(model, now) or pos
		end
		if model == prev then prevEntry = entry end
		local score = CFG.Priority == "Distance" and dist or px
		if score < bestScore then bestScore, best = score, entry end
	end

	if CFG.Targets == "Creatures" or CFG.Targets == "Both" then
		if now - creatureCacheAt > 0.5 then
			creatureCacheAt = now
			local f = workspace:FindFirstChild("BadWaveCreatures")
			creatureCache = f and f:GetChildren() or {}
		end
		for _, m in ipairs(creatureCache) do
			if m.Parent and m:IsA("Model") and m:GetAttribute("State") ~= "Dead" and not creatureIgnored(m) and (CFG.AimTamed or isWild(m)) then
				local p = m:FindFirstChild("Hitbox")
				if p and p:IsA("BasePart") then consider(m, p, "creature") end
			end
		end
	end
	if CFG.Targets == "Players" or CFG.Targets == "Both" then
		for _, plr in ipairs(Players:GetPlayers()) do
			local ch = plr ~= LP and plr.Character
			local hum = ch and ch:FindFirstChildOfClass("Humanoid")
			if hum and hum.Health > 0 and not playerIgnored(plr, ch, hum) then
				local p = (CFG.PlayerBone == "Torso" and ch:FindFirstChild("HumanoidRootPart")) or ch:FindFirstChild("Head") or ch:FindFirstChild("HumanoidRootPart")
				if p and p:IsA("BasePart") then
					consider(ch, p, "player")
				else
					-- characters outside the streamed radius carry no body parts; aim at the
					-- replicated model pivot through a local proxy part instead
					local proxy = playerProxy(ch)
					local ok, pivot = pcall(function() return ch:GetPivot().Position end)
					if proxy and ok and pivot then
						proxy.CFrame = CFrame.new(pivot + Vector3.new(0, 1.7, 0))
						consider(ch, proxy, "player")
					end
				end
			end
		end
	end

	if CFG.Sticky and prevEntry and best and best.model ~= prevEntry.model then
		local diff = (CFG.Priority == "Distance") and (prevEntry.dist - best.dist) or (prevEntry.px - best.px)
		local need = (CFG.Priority == "Distance") and 15 or CFG.StickyPx
		if diff < need then best = prevEntry end
	end
	STATE.target = best

	-- predicted impact marker for the locked target (uses the held bow when there is one)
	STATE.preview = nil
	if best and CFG.ShowPredicted then
		local r = heldRanged(nil)
		local dir, point, T = computeAim(camPos, best, r, 1, r ~= nil and M.PM ~= nil)
		if point then
			local psp, pon = cam:WorldToViewportPoint(point)
			if pon and psp.Z > 0 then STATE.preview = { screen = Vector2.new(psp.X, psp.Y), T = T, lead = (point - aimPosition(best)).Magnitude } end
		end
	end

	local on = CFG.Enabled
	local flashing = now < STATE.flashUntil
	if fovCircle then
		fovCircle.Visible = on and CFG.ShowFOV
		fovCircle.Position = centre
		fovCircle.Radius = CFG.FOVPixels
		fovCircle.Color = PURPLE
	end
	if targetDot then
		targetDot.Visible = on and best ~= nil
		if best then targetDot.Position = best.screen targetDot.Color = flashing and GREEN or RED end
	end
	if snapLine then
		snapLine.Visible = on and CFG.ShowSnapline and best ~= nil
		if best then
			-- Green = clear line to the target, yellow = blocked but manipulation can route around it,
			-- red = blocked with no manipulation. Visibility is tested to the actual part, not the
			-- backtracked point, so the colour reflects the current frame.
			-- LOS colour is cached for 0.15s: findSpawnLOS runs up to ~150 raycasts and was being called every frame.
			local sc = STATE.snapCache
			if not sc or sc.model ~= best.model or now - sc.t > 0.15 then
				local c2 = RED
				if visible(camPos, best.part.Position, best.model) then c2 = GREEN
				elseif CFG.Manip and findSpawnLOS and findSpawnLOS(camPos, aimPosition(best), best) then c2 = YELLOW end
				sc = { model = best.model, t = now, col = c2 }
				STATE.snapCache = sc
			end
			local col = flashing and GREEN or sc.col
			snapLine.From, snapLine.To = centre, best.screen
			snapLine.Color = col
			snapLine.Thickness = flashing and 3.5 or 1.5
		end
	end
	if predDot then
		predDot.Visible = on and STATE.preview ~= nil
		if STATE.preview then predDot.Position = STATE.preview.screen end
	end
	if statusText then
		statusText.Visible = on and (best ~= nil or flashing)
		statusText.Position = Vector2.new(centre.X, centre.Y + CFG.FOVPixels + 12)
		statusText.Color = flashing and GREEN or WHITE
		if flashing and STATE.last then
			statusText.Text = ("REDIRECTED %s  %dm  lead %.1f studs  %.2fs flight"):format(STATE.last.target, STATE.last.dist, STATE.last.lead, STATE.last.T or 0)
		elseif best then
			local p = STATE.preview
			statusText.Text = ("LOCK %s  %dm%s"):format(best.model.Name, best.dist, p and ("  lead %.1f  %.2fs"):format(p.lead, p.T or 0) or "")
		end
	end
end

-- Redirect ----------------------------------------------------------------------------------------------------
local function fmt(t)
	local o = {}
	for i = 1, t.n do local v = t[i] o[i] = type(v) == "number" and string.format("%.3f", v) or tostring(v) end
	return table.concat(o, ",")
end

local function redirect(remote, ...)
	local name = remote.Name
	local isBow = name == "Fire"
	local isGun = name == "FireGun"
	local isThrow = name == "Throw"
	if not (isBow or isGun or isThrow) then return nil end
	local parent = remote.Parent
	if not parent or parent.Name ~= "Remotes" or not parent.Parent or parent.Parent.Name ~= "BadWave" then return nil end
	if not CFG.Enabled or STATE.unloaded then return nil end
	if isThrow and not CFG.BolaAim then return nil end
	local tgt = STATE.target
	if not tgt or not tgt.part.Parent or os.clock() - tgt.t > 0.25 then
		STATE.passed += 1
		if CFG.Debug then print("[PSA] shot passed: no target in FOV") end
		return nil
	end

	local before = table.pack(...)
	local a = table.pack(...)
	-- Wire layouts, read off the server validators in Shared.Net:
	--   Fire     slot, ammo, origin3, dir3, draw,   shotId, ts, cam3, look3, dist
	--   FireGun  slot,       origin3, dir3, ads,    shotId, ts, cam3, look3, dist
	--   Throw    slot, ammo, origin3, dir3,         shotId, ts, cam3, look3, dist, power
	-- Fire and Throw share the origin/dir offset (an ammo byte sits at 2); only FireGun drops it.
	local hasAmmo = isBow or isThrow
	local oi = hasAmmo and 3 or 2
	local di = hasAmmo and 6 or 5
	local ci = isBow and 12 or 11
	local drawi = isBow and 9 or nil
	local adsi = isGun and 8 or nil
	if not finite3(a[oi], a[oi + 1], a[oi + 2]) or not finite3(a[di], a[di + 1], a[di + 2]) then return nil end
	local origin = Vector3.new(a[oi], a[oi + 1], a[oi + 2])
	local orig = Vector3.new(a[di], a[di + 1], a[di + 2])

	local r = isBow and heldRanged(a[1]) or nil
	local dir, point, T, speed, why = computeAim(origin, tgt, r, isBow and (a[drawi] or 1) or 1, isBow)
	if not dir then
		STATE.passed += 1
		if CFG.Debug then print("[PSA] shot passed: " .. tostring(why)) end
		return nil
	end

	local deg = -1
	if orig.Magnitude > 0.5 then
		deg = math.deg(math.acos(math.clamp(orig.Unit:Dot(dir), -1, 1)))
		if deg > CFG.MaxRedirectDeg then
			STATE.passed += 1
			if CFG.Debug then print(("[PSA] shot passed: %.1f deg > MaxRedirectDeg"):format(deg)) end
			return nil
		end
	end

	a[di], a[di + 1], a[di + 2] = dir.X, dir.Y, dir.Z
	if drawi and CFG.BowFullDraw then a[drawi] = 1 end
	if adsi then a[adsi] = true end

	-- Projectile manipulation: spawn on the target instead of at the muzzle. The direction is
	-- untouched and stays unit length, so the packet still passes the server's |dir| test; only
	-- the origin moves, and camPos/camLook/dist are rewritten below to agree with it.
	-- NOTE: this runs before the PSA_CFG alias exists in file order, so it must read the engine CFG.
	local manipOn = CFG.Manip
		and ((isBow and CFG.ManipBow) or (isGun and CFG.ManipFireGun) or (isThrow and CFG.ManipThrow))
	if manipOn then
		local aimPt = aimPosition(tgt)
		local spawn = findSpawnLOS(origin, aimPt, tgt)
		if spawn then
			-- Re-solve from the new origin so direction, lead and flight time all agree with where
			-- the projectile now starts, then write the spawn into the packet.
			local d2, p2, T2, sp2 = computeAim(spawn, tgt, r, isBow and (a[drawi] or 1) or 1, isBow)
			if d2 then
				dir, point, T, speed = d2, p2, T2, sp2
				a[di], a[di + 1], a[di + 2] = dir.X, dir.Y, dir.Z
				a[oi], a[oi + 1], a[oi + 2] = spawn.X, spawn.Y, spawn.Z
				STATE.manip += 1
			end
		end
	end

	if CFG.SyncCam and finite3(a[ci], a[ci + 1], a[ci + 2]) then
		local camPos = Vector3.new(a[ci], a[ci + 1], a[ci + 2])
		local hit = point
		local look = hit - camPos
		if look.Magnitude > 0.5 then
			look = look.Unit
			a[ci + 3], a[ci + 4], a[ci + 5] = look.X, look.Y, look.Z
			a[ci + 6] = math.clamp((hit - camPos):Dot(look), 0, 10000)
		end
	end

	local lead = (point - aimPosition(tgt)).Magnitude
	STATE.last = { remote = name, deg = deg, kind = tgt.kind, target = tgt.model.Name, speed = speed, T = T, lead = lead, dist = (aimPosition(tgt) - origin).Magnitude, manip = manipOn }
	STATE.flashUntil = os.clock() + CFG.FlashSeconds
	STATE.redirected += 1
	if GENV.__PSA_AFTER then pcall(GENV.__PSA_AFTER, name, origin, point, tgt) end
	table.insert(STATE.log, { remote = name, before = fmt(before), after = fmt(a) })
	if #STATE.log > 20 then table.remove(STATE.log, 1) end
	if CFG.Debug then
		print(("[PSA] %s -> %s %dm | turn %.1f deg | lead %.1f studs | flight %.2fs | speed %s%s"):format(
			name, tgt.model.Name, STATE.last.dist, deg, lead, T or 0, tostring(speed), manipOn and " | spawn@head" or ""))
	end
	return a
end

GENV.__PSA_REDIRECT = redirect
if not GENV.__PSA_HOOKED then
	local old
	old = hookmetamethod(game, "__namecall", newcclosure(function(self, ...)
		local method = getnamecallmethod()
		local fn = GENV.__PSA_REDIRECT
		if fn and method == "FireServer" and not checkcaller() then
			local ok, packed = pcall(fn, self, ...)
			setnamecallmethod(method)
			if ok and packed then return old(self, table.unpack(packed, 1, packed.n)) end
		end
		setnamecallmethod(method)
		return old(self, ...)
	end))
	GENV.__PSA_HOOK_OLD = old GENV.__PSA_HOOKED = true
end

-- Lifecycle / hotkeys -------------------------------------------------------------------------------------------
local function unload()
	STATE.unloaded = true
	if GENV.__PSA_REDIRECT == redirect then GENV.__PSA_REDIRECT = nil end
	for _, c in ipairs(STATE.conns) do pcall(function() c:Disconnect() end) end
	for _, d in ipairs(STATE.drawings) do pcall(function() d:Remove() end) end
	table.clear(STATE.conns) table.clear(STATE.drawings)
	for ch, pr in pairs(playerProxies) do pcall(function() pr:Destroy() end) playerProxies[ch] = nil end
	if GENV.__PSA_HOOK_OLD and type(hookmetamethod) == "function" then pcall(function() hookmetamethod(game, "__namecall", GENV.__PSA_HOOK_OLD) end) GENV.__PSA_HOOK_OLD = nil GENV.__PSA_HOOKED = nil end
	GENV.PSA = nil
end

local function cycle(key, list)
	local i = table.find(list, CFG[key]) or 0
	CFG[key] = list[(i % #list) + 1]
	print("[PSA] " .. key .. " = " .. tostring(CFG[key]))
end

table.insert(STATE.conns, RunService.RenderStepped:Connect(function()
	if STATE.unloaded then return end
	local ok, err = xpcall(scan, function(e) return tostring(e) .. "\n" .. debug.traceback() end)
	if not ok then
		STATE.target = nil
		if CFG.Debug then warn("[PSA] scan: " .. tostring(err)) end
	end
end))

-- Custom crosshair: every render frame (cheap — fixed pool of drawings), always
-- anchored at the aim point so it doubles as a "this is where shots go" indicator.
table.insert(STATE.conns, RunService.RenderStepped:Connect(function()
	if STATE.unloaded then return end
	local on = CFG.CustomCrosshair
	local cam = workspace.CurrentCamera
	if not cam then on = false end
	local p = cam and aimPoint(cam.ViewportSize) or Vector2.new()
	local gap, len = CFG.CrosshairGap, CFG.CrosshairSize
	for i = 1, 4 do
		local u, c = xhUnder[i], xhCore[i]
		if u and c then
			local a, b
			if i == 1 then a, b = Vector2.new(p.X, p.Y - gap), Vector2.new(p.X, p.Y - gap - len)
			elseif i == 2 then a, b = Vector2.new(p.X, p.Y + gap), Vector2.new(p.X, p.Y + gap + len)
			elseif i == 3 then a, b = Vector2.new(p.X - gap, p.Y), Vector2.new(p.X - gap - len, p.Y)
			else a, b = Vector2.new(p.X + gap, p.Y), Vector2.new(p.X + gap + len, p.Y) end
			u.From, u.To, u.Visible = a, b, on
			c.From, c.To, c.Visible = a, b, on
		end
	end
	if xhDotU then xhDotU.Position = p xhDotU.Visible = on end
	if xhDot then xhDot.Position = p xhDot.Visible = on end
	if xhRing then xhRing.Position = p xhRing.Visible = on end
end))

table.insert(STATE.conns, UserInputService.InputBegan:Connect(function(input, processed)
	if processed then return end
	local k = input.KeyCode
	if k == Enum.KeyCode.K then
		CFG.Enabled = not CFG.Enabled
		if not CFG.Enabled then STATE.target = nil setVisible(false) end
		print("[PSA] " .. (CFG.Enabled and "on" or "off"))
	elseif k == Enum.KeyCode.Delete then
		unload()
		print("[PSA] unloaded (hook stays as passthrough until rejoin)")
	elseif k == Enum.KeyCode.Comma then
		CFG.FOVPixels = math.max(40, CFG.FOVPixels - 20) print("[PSA] FOVPixels = " .. CFG.FOVPixels)
	elseif k == Enum.KeyCode.Period then
		CFG.FOVPixels = math.min(900, CFG.FOVPixels + 20) print("[PSA] FOVPixels = " .. CFG.FOVPixels)
	elseif k == Enum.KeyCode.Semicolon then
		cycle("Targets", { "Creatures", "Players", "Both" })
	elseif k == Enum.KeyCode.Quote then
		cycle("AimHeight", { "Low", "Center", "Upper" })
	elseif k == Enum.KeyCode.Slash then
		CFG.BowFullDraw = not CFG.BowFullDraw print("[PSA] BowFullDraw = " .. tostring(CFG.BowFullDraw))
	end
end))

GENV.PSA = { cfg = CFG, state = STATE, unload = unload }
print("[PSA] v3 loaded. K on/off, Delete unload, , . FOV, ; targets, ' aim height, / bow full draw. Targets=" .. CFG.Targets)


-- ================= FEATURE LAYER =================

--!strict
-- Bad Wave Complete Suite (Rayfield Gen2 + Drawing ESP + Silent Aim + Farm + Movement + Raid)
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Lighting = game:GetService("Lighting")

local LP = Players.LocalPlayer
local function remote(name: string): RemoteEvent?
	local folder = ReplicatedStorage:FindFirstChild("BadWave")
	local rem = folder and folder:FindFirstChild("Remotes")
	local r = rem and rem:FindFirstChild(name)
	return r and (r :: RemoteEvent) or nil
end
local RemoteHarvest = remote("Harvest")
local RemoteStrike = remote("Strike")
local RemotePickUpAll = remote("PickUpAllNearby")
local RemoteEggAction = remote("EggAction")
local RemoteSetSprint = remote("SetSprint")
local RemoteDrink = remote("Drink")
local RemoteDetonate = remote("Detonate")
local RemoteFireGun = remote("FireGun")
local RemoteFire = remote("Fire")
local RemoteTameAction = remote("TameAction")
local RemotePickUpItem = remote("PickUpItem")
local RemoteTransferAll = remote("TransferAll")
local RemoteRepairItem = remote("RepairItem")
local RemoteMoveItem = remote("MoveItem")
local RemoteContainerAction = remote("ContainerAction")
local Bus = ReplicatedStorage:FindFirstChild("Remotes")
Bus = Bus and Bus:FindFirstChild("RemoteEvent") or nil

local LR_STATE: any = rawget(getfenv(0) :: { [string]: any }, "STATE")

type EspSlot = {
	text: any,
	box: any,
	tracer: any,
}

type CachedEntity = {
	pos: Vector3,
	inst: Instance,
	label: string,
	color: Color3,
	dist: number,
	isBoxed: boolean,
	kind: string,
	wantBox: boolean,
	wantTracer: boolean,
}

type StructEntry = {
	pos: Vector3,
	label: string,
	color: Color3,
	dist: number,
}

type AimTarget = {
	model: Model,
	part: BasePart,
	point: Vector3?,
	vel: Vector3?,
	label: string,
	screen: Vector2,
}

local PICK_TYPES: { [string]: boolean } = {
	Bush = true,
	SmallStone = true,
	PearlBed = true,
	RareFlower = true,
	RareMushroom = true,
	FiberPlant = true,
	SapBurl = true,
	BeeHive = true,
	BlackPearlClam = true,
	CactusSmall = true,
	SilkFlower = true,
}

local ORIG_LIGHTING = {
	Brightness = Lighting.Brightness,
	ClockTime = Lighting.ClockTime,
	FogStart = Lighting.FogStart,
	FogEnd = Lighting.FogEnd,
	FogColor = Lighting.FogColor,
	GlobalShadows = Lighting.GlobalShadows,
	Ambient = Lighting.Ambient,
	OutdoorAmbient = Lighting.OutdoorAmbient,
	AtmDensity = nil :: number?,
}
do
	local atm = Lighting:FindFirstChildOfClass("Atmosphere")
	if atm then
		ORIG_LIGHTING.AtmDensity = atm.Density
	end
end

local ORIG_HUM = {
	WalkSpeed = 12,
	JumpPower = 50,
}
do
	local ch = LP.Character
	local h = ch and ch:FindFirstChildOfClass("Humanoid")
	if h then
		ORIG_HUM.WalkSpeed = h.WalkSpeed
		ORIG_HUM.JumpPower = h.JumpPower
	end
end

local PSA_CFG = CFG -- master FOV and bow draw live in the PSA engine; every overlay reads this table
PSA_CFG.BowFullDraw = true -- PSA owns the namecall hook, so the draw must be set here

-- Long range: MaxDistance gates the *target*, not the weapon's own capsule range, so a bow that
-- the server only simulates for 400 studs still locks at 4k. MaxFlightTime has to clear the
-- drop solve or computeAim refuses the shot before it is ever built.
PSA_CFG.MaxDistance = 4000
PSA_CFG.MaxFlightTime = 6

-- Projectile manipulation. The packet origin is client-supplied and only cross-checked against
-- the camPos/camLook/dist triple that travels in the same packet. The spawn is found by walking the
-- aim line and testing line-of-sight to the target: the first point near the player that can see
-- the target wins, so the projectile routes around cover without teleporting onto the target (which
-- the server rejects, leaving the shot with no damage and no ammo spend).
PSA_CFG.Manip = true
PSA_CFG.ManipMaxOffset = 10
PSA_CFG.ManipBow = true
PSA_CFG.ManipFireGun = true
PSA_CFG.ManipThrow = true -- bola / grenade
PSA_CFG.BolaAim = true

local CFG = {
	-- ESP
	EspEnabled = true,
	PerformanceMode = false, -- skip all drawing projection; keeps aim + farm logic
	EspMaxDist = 800,
	EspRefresh = 0.5,
	EspPlayers = true,
	EspCreatures = true,
	-- player ESP (separate)
	PlayerShowName = true,
	PlayerShowHealth = true,
	PlayerShowDistance = true,
	PlayerShowBox = true,
	PlayerShowTracer = false,
	PlayerMaxDist = 6000, -- streamed-out characters have no parts; pivot ESP still tracks them
	PlayerColor = Color3.fromRGB(90, 210, 255),
	PlayerTeamCheck = false,
	PlayerShowWeapon = true,
	-- NPC / creature ESP (separate)
	CreatureShowLevel = true,
	CreatureShowTorpor = true,
	CreatureShowOwner = true,
	CreatureShowState = true,
	CreatureShowDistance = true,
	CreatureShowBox = true,
	CreatureShowTracer = false,
	CreatureMaxDist = 800,
	CreatureColor = Color3.fromRGB(255, 165, 80),
	CreatureKOColor = Color3.fromRGB(255, 225, 90),
	CreatureOwnedColor = Color3.fromRGB(110, 225, 255),
	EspMinCreatureLvl = 1,
	EspSleepers = true,
	EspDropsEggs = true,
	EspDamsContainers = true,
	EspNodes = false,
	EspBoxes = true,
	EspTracers = false,
	EspInfo = true,

	-- Creature filter: empty table means everything. Populate it and it becomes a whitelist.
	CreatureList = {},
	CreatureOnlyListed = false,
	CreatureListAuto = true, -- seed the list from species the scanner actually sees
	AlphaAlways = true,      -- alpha / dodorex ignore every filter and distance cap
	AlphaColor = Color3.fromRGB(255, 45, 45),
	EspNotes = true,
	NoteColor = Color3.fromRGB(255, 235, 120),
	-- Radar / map render
	RadarEnabled = true,
	RadarSize = 190,
	RadarZoom = 900,
	RadarPlayers = true,
	RadarCreatures = true,
	RadarAlpha = 0.32,
	-- Aim feedback
	Hitmarkers = true,
	HitmarkerSound = true,
	HitmarkerLife = 0.28,
	HitmarkerColor = Color3.fromRGB(120, 255, 120),
	AimIndicators = true,
	ChaseIndicators = true,
	IndicatorDist = 300,
	-- Creature card
	CreatureHudFov = true, -- card only while the creature sits inside the aim FOV
	-- Player panel
	PlayerInfoPanel = true,
	StaffTags = true,
	StaffNames = {}, -- lowercase username -> tag, e.g. ["sonicfax32"] = "ADMIN"
	-- Movement / safety
	Freecam = false,
	FreecamSpeed = 70,
	FreecamBoost = 3,
	NoSandBlind = true,
	NoVenom = true,
	AntiKnockback = true,
	KnockbackLimit = 55,
	BolaTracers = true,

	-- Combat
	SilentAim = true,
	PredictAim = true,       -- lead moving targets using the packet origin
	PredictFactor = 0.9,
	ProjectileSpeed = 180,
	AimTargetMode = "Both", -- "Players" | "Creatures" | "Both"
	AimBone = "Head", -- "Head" | "HumanoidRootPart" | "Hitbox"
	HeadAxisSign = -1, -- creature hitbox front is along local -Z; flip to 1 if head sits on the other end
	AimVisibleOnly = false,
	AimFOV = 500,
	AimMaxDist = 1200,
	ShowFOV = true,
	ShowSnapline = true,
	SnaplineRadius = 120, -- px from crosshair; snapline ignores targets farther out
	SnaplineMaxRange = 250, -- studs; no line beyond this
	BulletTracers = true,
	ArrowTracers = false, -- green arrow lines were too loud; off by default
	TracerLife = 0.09,
	-- kill suite
	InstaHead = true,        -- always resolve the Head part, never the torso
	Hitscan = true,          -- instant hit claim on the same shot id
	MagicBullet = true,
	BulletManip = true,
	InstantHit = true,
	NoSpread = true,         -- force draw=1 and ads on shotguns/guns
	KillAura = false, -- toggle on when wanted; off by default to keep the VM light
	AuraGap = 0.25,
	AuraWeapon = "Auto",     -- "Gun" | "Bow" | "Auto"
	AuraRange = 250,
	-- Bow / gun mods
	BowRapidFire = false,     -- off: only instant full charge is requested
	EokaInstant = false,      -- off: bow-only mod set
	RangeMult = 1,            -- kept at 1: scaling aim breaks the server hit trace
	CreatureStats = true,     -- show live HP bar data in creature ESP
	CreatureHud = true,       -- detailed target card: HP, TOR, owner, following, status
	AutoTame = false,         -- tranq -> knockout -> claim -> feed
	AutoDepositFood = true,   -- put the best food straight into the tame container
	TameRange = 400,
	TameGap = 0.16,
	MeleeAura = false,
	MeleeTargetMode = "Creatures", -- "Creatures" | "Players" | "Both"
	MeleeRange = 16,

	-- Farm & Loot
	AutoHarvest = false,
	HarvestGap = 0.09,
	PickupGap = 0.11,
	HarvestMode = "All", -- "All" | "Pickables Only" | "Trees & Rocks" | "Rare Ores"
	HarvestRange = 18,
	AutoPickup = false,

	-- Movement & QoL
	SpeedEnabled = false,
	WalkSpeed = 24,
	-- adaptive speed: scales with level, burden and posture, ramped to dodge snapbacks
	AutoSpeed = true,
	SpeedBoost = 1.35,
	SpeedLevelGain = 0.02,
	SpeedWeightRef = 120,
	SpeedWeightDrag = 0.45,
	SpeedCrouchMult = 0.62,
	SpeedRunMult = 1.5,
	SpeedRamp = 90,
	AntiSnapback = true,  -- ignore the server's MoveAsk pullback pivot
	JumpEnabled = false,
	JumpPower = 75,
	InfJump = false,
	AutoSprint = false,
	FullBright = true,
	NoFog = true,
	AutoDrink = false,

	-- Raid & Base
	StructEsp = false,
	StructMaxDist = 350,
	StructHideMine = true,
	StructTier = "All", -- "All" | "Thatch/Wood" | "Stone+" | "Metal/Tek"

	-- Chams (Highlight instance per player / creature) ---------------------------
	ChamsPlayers = false,
	ChamsCreatures = false,
	ChamsPlayerColor = Color3.fromRGB(255, 90, 90),
	ChamsCreatureColor = Color3.fromRGB(120, 255, 160),
	ChamsFill = 0.65,

	-- Survival guards -----------------------------------------------------------
	NoFallDamage = true,
	AntiBlinded = true,   -- sand / spit / venom blind overlays
	AntiSlow = true,      -- strip server slow debuffs (sudden WalkSpeed drops)

	-- World ESP -----------------------------------------------------------------
	EspCaveCrates = true,
	EspCaveEntrances = true,
	EspCaveCrateDist = 800,
	EspCaveDist = 2000,
	InvViewer = false,
	ArmorViewer = false,

	-- Tracers -------------------------------------------------------------------
	TracerStyle = "Line", -- "Line" | "Beam" | "Lightning"
	TriggerBowCharge = 1.2, -- seconds to hold for a full bow draw in the charging triggerbot
}

local STATS = {
	redirectedShots = 0,
	meleeHits = 0,
	harvests = 0,
	tameShots = 0,
	knockouts = 0,
	claims = 0,
	feeds = 0,
	deposits = 0,
	pickups = 0,
	blockedPulls = 0,
	tameTargetId = 0,
	tameTargetState = "",
	creatureHealth = {},
	goodSpeed = 16,
}

-- live creature HP from the game's own CreatureHealthSync stream
local RemoteHealthSync = remote("CreatureHealthSync")
local healthConn: RBXScriptConnection? = nil
if RemoteHealthSync then
	healthConn = RemoteHealthSync.OnClientEvent:Connect(function(payload: any)
		if type(payload) ~= "table" then
			return
		end
		for id, v in pairs(payload) do
			local n = tonumber(id)
			if n and type(v) == "table" and type(v[1]) == "number" and type(v[2]) == "number" then
				STATS.creatureHealth[n] = { v[1], v[2] }
			end
		end
	end)
end

local unloaded = false
local windowRef: any = nil
local syncSpeciesDropdown: (() -> ())? = nil -- assigned once the Rayfield dropdown exists
local currentTarget: AimTarget? = nil
local overrideTarget: AimTarget? = nil -- temporary aim for our own automated packets
local lastAimScan = 0
local espFrame = 0

local function isAlive(): boolean
	if unloaded then
		return false
	end
	-- stale STATE from a previous DataModel used to blank every ESP drawing
	local ch = LP.Character
	return ch ~= nil and ch.Parent ~= nil
end

local function notify(title: string, content: string)
	if windowRef then
		pcall(function()
			windowRef:Notify({ title = title, content = content })
		end)
	end
end

-- every suite connection is tracked so unload() actually disconnects them; before this,
-- the render/heartbeat loops stayed live forever after "Unload Suite"
local suiteConns: { RBXScriptConnection } = {}
local function connectSignal(sig: RBXScriptSignal, fn: (...any) -> ()): RBXScriptConnection?
	local c: RBXScriptConnection?
	if type(LR_STATE) == "table" and type(LR_STATE.connect) == "function" then
		c = LR_STATE.connect(sig, fn)
	else
		c = sig:Connect(fn)
	end
	if c then
		table.insert(suiteConns, c)
	end
	return c
end

-- Pooled Drawing objects (viewport-aligned, no NumSides on Circles per Real spec)
local allDrawings: { any } = {}
local function makeDrawing(kind: string): any
	if typeof(Drawing) ~= "table" or type((Drawing :: any).new) ~= "function" then
		return nil
	end
	local ok, obj = pcall((Drawing :: any).new, kind)
	if ok and obj then
		table.insert(allDrawings, obj)
		return obj
	end
	return nil
end

local fovCircle = makeDrawing("Circle")
if fovCircle then
	fovCircle.Thickness = 1
	fovCircle.Filled = false
	fovCircle.Color = Color3.fromRGB(168, 85, 247) -- logo purple, matches the PSA crosshair
	fovCircle.Transparency = 0.6
	fovCircle.Visible = false
end

local snapLine = makeDrawing("Line")
if snapLine then
	snapLine.Thickness = 1.5
	snapLine.Color = Color3.fromRGB(255, 95, 95)
	snapLine.Visible = false
end

local targetRing = makeDrawing("Circle")
if targetRing then
	targetRing.Thickness = 2
	targetRing.Filled = false
	targetRing.Radius = 10
	targetRing.Color = Color3.fromRGB(255, 95, 95)
	targetRing.Visible = false
end

-- Pooled tracers for our own shots. Kinds stay apart because an arrow, a bullet and a bola leave
-- different marks and each carries its own toggle. One extra table (TR) holds the beam pool and
-- sizes so the main chunk does not spend a dozen register slots on tracers alone.
local tracerColors = {
	bullet = Color3.fromRGB(255, 220, 110),
	arrow = Color3.fromRGB(150, 235, 255),
	bola = Color3.fromRGB(190, 140, 255),
}
local tracerLife = { bullet = 0.07, arrow = 0.14, bola = 0.22 }
local TR = { n = 160, max = 24, bp = 16, beams = {}, folder = nil, active = {} }
local tracerPool: { any } = {}
for i = 1, TR.n do
	local l = makeDrawing("Line")
	if l then
		l.Thickness = 1.6
		l.Visible = false
		l.ZIndex = 9
	end
	tracerPool[i] = l
end
local tracerActive = TR.active

-- Beam pool: each slot is two invisible anchored parts carrying attachments and one Beam between
-- them. Parts must live in workspace (parts parented to Camera do not render).
local function beamFolder()
	if TR.folder and TR.folder.Parent then return TR.folder end
	local ok, f = pcall(function()
		local folder = Instance.new("Folder")
		folder.Name = "PRIMAL_TraceViz"
		folder.Parent = workspace
		return folder
	end)
	TR.folder = (ok and f) or nil
	return TR.folder
end
do
	local folder = beamFolder()
	if folder then
		for i = 1, TR.bp do
			pcall(function()
				local function mk()
					local p = Instance.new("Part")
					p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch = true, false, false, false
					p.Transparency = 1
					p.Size = Vector3.new(0.05, 0.05, 0.05)
					p.Parent = folder
					local a = Instance.new("Attachment")
					a.Parent = p
					return p, a
				end
				local p0, a0 = mk()
				local p1, a1 = mk()
				local beam = Instance.new("Beam")
				beam.Attachment0, beam.Attachment1 = a0, a1
				beam.FaceCamera = true
				beam.Width0, beam.Width1 = 0.18, 0.18
				beam.LightEmission = 1
				beam.Enabled = false
				beam.Parent = p0
				TR.beams[i] = { p0 = p0, p1 = p1, beam = beam }
			end)
		end
	end
end

local function tracerEnabled(kind: string): boolean
	if kind == "bullet" then return CFG.BulletTracers end
	if kind == "arrow" then return CFG.ArrowTracers end
	return CFG.BolaTracers
end

local function spawnTracer(from: Vector3, to: Vector3, kind: string)
	if not tracerEnabled(kind) then return end
	table.insert(tracerActive, { from = from, to = to, born = os.clock(), kind = kind })
	while #tracerActive > TR.max do
		table.remove(tracerActive, 1)
	end
end

-- PSA owns the only namecall hook; it pings this after a successful redirect so tracers and
-- shot stats stay in sync with the engine that actually rewrote the packet.
GENV.__PSA_AFTER = function(remoteName, origin, point, tgt)
	STATS.redirectedShots += 1
	local kind = (remoteName == "FireGun" and "bullet") or (remoteName == "Throw" and "bola") or "arrow"
	-- Drawn muzzle -> impact, not manipulated spawn -> impact, so the line matches what the eye
	-- expects while the packet itself still leaves from the head.
	if origin and point then spawnTracer(origin, point, kind) end
	if tgt and GENV.__HIT_PENDING then pcall(GENV.__HIT_PENDING, tgt, kind) end
end

local ESP_POOL_SIZE = 80
local espPool: { EspSlot } = {}
for i = 1, ESP_POOL_SIZE do
	local t = makeDrawing("Text")
	if t then
		t.Size = 13
		t.Font = Drawing.Fonts.Monospace
		t.Center = true
		t.Outline = true
		t.Transparency = 1
		t.ZIndex = 5
		t.Visible = false
	end
	local b = makeDrawing("Square")
	if b then
		b.Thickness = 1.2
		b.Filled = false
		b.Transparency = 1
		b.ZIndex = 4
		b.Visible = false
	end
	local tr = makeDrawing("Line")
	if tr then
		tr.Thickness = 1
		tr.Visible = false
	end
	espPool[i] = { text = t, box = b, tracer = tr }
end

local STRUCT_POOL_SIZE = 15
local structPool: { any } = {}
for i = 1, STRUCT_POOL_SIZE do
	local t = makeDrawing("Text")
	if t then
		t.Size = 12
		t.Center = true
		t.Outline = true
		t.Color = Color3.fromRGB(255, 190, 90)
		t.Visible = false
	end
	structPool[i] = t
end

-- Target creature HUD card (Drawing API, outside PlayerGui so GuiSentinel cannot flag it)
local hudBg = makeDrawing("Square")
local hudBorder = makeDrawing("Square")
local hudLines: { any } = {}
for i = 1, 7 do
	local t = makeDrawing("Text")
	if t then
		t.Size = 13
		t.Font = Drawing.Fonts.UI
		t.Center = true
		t.Outline = true
		t.Color = Color3.fromRGB(225, 235, 235)
		t.ZIndex = 12
		t.Visible = false
	end
	hudLines[i] = t
end
if hudBg then
	hudBg.Filled = true
	hudBg.Transparency = 0.15
	hudBg.Color = Color3.fromRGB(9, 32, 34)
	hudBg.ZIndex = 11
	hudBg.Visible = false
end
if hudBorder then
	hudBorder.Filled = false
	hudBorder.Thickness = 1.5
	hudBorder.Transparency = 0
	hudBorder.Color = Color3.fromRGB(90, 215, 200)
	hudBorder.ZIndex = 12
	hudBorder.Visible = false
end

local function hideAllDrawings()
	if fovCircle then
		fovCircle.Visible = false
	end
	if snapLine then
		snapLine.Visible = false
	end
	if targetRing then
		targetRing.Visible = false
	end
	for _, slot in ipairs(espPool) do
		if slot.text then
			slot.text.Visible = false
		end
		if slot.box then
			slot.box.Visible = false
		end
		if slot.tracer then
			slot.tracer.Visible = false
		end
	end
	for _, st in ipairs(structPool) do
		if st then
			st.Visible = false
		end
	end
	if hudBg then
		hudBg.Visible = false
	end
	if hudBorder then
		hudBorder.Visible = false
	end
	for _, t in ipairs(hudLines) do
		if t then
			t.Visible = false
		end
	end
	for _, l in ipairs(tracerPool) do
		if l then
			l.Visible = false
		end
	end
	for _, b in pairs(TR.beams) do
		if b and b.beam then b.beam.Enabled = false end
	end
end

-- Helpers
local function getRoot(): BasePart?
	local ch = LP.Character
	local r = ch and ch:FindFirstChild("HumanoidRootPart")
	if r and r:IsA("BasePart") then
		return r
	end
	return nil
end

local function getPos(inst: Instance): Vector3?
	if inst:IsA("BasePart") then
		return inst.Position
	elseif inst:IsA("Model") then
		local pp = inst.PrimaryPart or inst:FindFirstChild("HumanoidRootPart") or inst:FindFirstChild("Hitbox") or inst:FindFirstChildWhichIsA("BasePart")
		if pp and pp:IsA("BasePart") then
			return pp.Position
		end
		local ok, cf = pcall(inst.GetPivot, inst)
		if ok then
			return cf.Position
		end
	end
	return nil
end

local function getAimPart(model: Model): BasePart?
	local bone = CFG.InstaHead and "Head" or CFG.AimBone
	local preferred = model:FindFirstChild(bone)
	if preferred and preferred:IsA("BasePart") then
		return preferred
	end
	for _, name in ipairs({ "Head", "Hitbox", "HumanoidRootPart" }) do
		local p = model:FindFirstChild(name)
		if p and p:IsA("BasePart") then
			return p
		end
	end
	return model:FindFirstChildWhichIsA("BasePart")
end

-- Wild creature rigs only expose a Hitbox, so the head is derived from the long axis of it
local function aimPointOf(model: Model): Vector3?
	local bone = model:FindFirstChild("Head")
	if bone and bone:IsA("BasePart") then
		return bone.Position
	end
	local hb = model:FindFirstChild("Hitbox")
	if not hb or not hb:IsA("BasePart") then
		return getPos(model)
	end
	local size = hb.Size :: Vector3
	local cf = hb.CFrame
	local up = cf.UpVector
	local offset: Vector3
	if size.Z >= size.X and size.Z >= size.Y then
		offset = -cf.LookVector * (size.Z * 0.5 * CFG.HeadAxisSign)
	elseif size.X >= size.Y then
		offset = cf.RightVector * (size.X * 0.5 * CFG.HeadAxisSign)
	else
		offset = up * (size.Y * 0.5 * CFG.HeadAxisSign)
	end
	return hb.Position + offset + up * (size.Y * 0.25)
end

local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude
rayParams.IgnoreWater = true

local function hasLineOfSight(origin: Vector3, targetPart: BasePart, targetModel: Model, point: Vector3?): boolean
	local cam = workspace.CurrentCamera
	local filt: { Instance } = {}
	if LP.Character then
		table.insert(filt, LP.Character)
	end
	if cam then
		table.insert(filt, cam)
	end
	rayParams.FilterDescendantsInstances = filt
	local hit = workspace:Raycast(origin, (point or targetPart.Position) - origin, rayParams)
	if not hit then
		return true
	end
	return hit.Instance:IsDescendantOf(targetModel)
end

-- Cached world targets (refreshed on timer, projected on RenderStepped)
local cachedEntities: { CachedEntity } = {}
local cachedStructs: { StructEntry } = {}
local lastHealthPull = 0

-- Alpha / Dodorex detection --------------------------------------------------
-- The server flags these as ordinary creatures with a species prefix or a tier attribute, so the
-- check reads both: the species key for a word, and the model for a boolean/string flag.
local ALPHA_WORDS = { "alpha", "dodorex", "dodo rex", "dodor", "brutal", "primal", "apex" }
local function isAlphaSpecies(key: string, model: Instance?): boolean
	local k = tostring(key or ""):lower()
	for _, w in ipairs(ALPHA_WORDS) do
		if string.find(k, w, 1, true) then return true end
	end
	if model then
		for _, a in ipairs({ "Alpha", "IsAlpha", "Apex", "Elite" }) do
			if model:GetAttribute(a) == true then return true end
		end
		local tier = model:GetAttribute("Tier") or model:GetAttribute("Rank")
		if type(tier) == "string" and string.find(tier:lower(), "alpha", 1, true) then return true end
	end
	return false
end

-- Species the scanner has met but the UI has not built a toggle for yet.
local pendingSpecies: { [string]: boolean } = {}

-- Held item -------------------------------------------------------------------
-- Remote characters only ever carry a proxy Tool named BW_HeldTool, so the real weapon has to
-- come from an attribute or the proxy's own item field. Never fall back to the proxy's name.
local HELD_ATTRS = { "HeldItem", "Held", "Weapon", "EquippedItem", "ActiveItem", "Item" }
local function firstStringAttr(inst: Instance?): string?
	if not inst then return nil end
	for _, n in ipairs(HELD_ATTRS) do
		local v = inst:GetAttribute(n)
		if type(v) == "string" and v ~= "" then return v end
	end
	return nil
end

local function prettyItem(id: string): string
	local s = tostring(id):gsub("^item[%._]", ""):gsub("^res[%._]", ""):gsub("_", " ")
	return (s:gsub("^%l", string.upper))
end

local function heldItemOf(plr: Player): string?
	local raw = firstStringAttr(plr) or firstStringAttr(plr.Character)
	if raw then return prettyItem(raw) end
	local ch = plr.Character
	if not ch then return nil end
	for _, c in ipairs(ch:GetChildren()) do
		if c:IsA("Tool") then
			if c.Name ~= "BW_HeldTool" then return prettyItem(c.Name) end
			local inner = firstStringAttr(c)
			if not inner then
				local sv = c:FindFirstChild("Item") or c:FindFirstChild("ItemId")
				if sv and sv:IsA("StringValue") and sv.Value ~= "" then inner = sv.Value end
			end
			if inner then return prettyItem(inner) end
		elseif c:IsA("StringValue") and (c.Name == "HeldItem" or c.Name == "Weapon" or c.Name == "Equipped") then
			if c.Value ~= "" then return prettyItem(c.Value) end
		end
	end
	return nil
end

-- Staff detection ------------------------------------------------------------
local STAFF_ATTRS = { "Staff", "IsStaff", "Admin", "IsAdmin", "Mod", "IsMod", "Moderator", "Rank", "Role", "BW_Rank", "BW_Admin" }
local function staffTagOf(plr: Player): string?
	local function scan(inst: Instance?): string?
		if not inst then return nil end
		for _, n in ipairs(STAFF_ATTRS) do
			local v = inst:GetAttribute(n)
			if v == true then return n:upper() end
			if type(v) == "string" and v ~= "" then
				local lv = v:lower()
				if string.find(lv, "admin", 1, true) then return "ADMIN" end
				if string.find(lv, "mod", 1, true) then return "MOD" end
				if string.find(lv, "staff", 1, true) then return "STAFF" end
			end
		end
		return nil
	end
	local tag = scan(plr) or scan(plr.Character)
	if tag then return tag end
	return CFG.StaffNames[plr.Name:lower()] or CFG.StaffNames[plr.DisplayName:lower()]
end

local function refreshEspCache()
	local root = getRoot()
	if not root then
		table.clear(cachedEntities)
		table.clear(cachedStructs)
		return
	end
	local myPos = root.Position
	local maxDist = CFG.EspMaxDist
	local nextList: { CachedEntity } = {}

	-- pull the game's own live HP table so ESP works even if the sync fired before we loaded
	if CFG.CreatureStats and os.clock() - lastHealthPull >= 1 then
		lastHealthPull = os.clock()
		pcall(function()
			local snap = require(ReplicatedStorage.BadWave.Client.CreatureHealth).snapshot()
			for id, hp in pairs(snap) do
				if type(hp) == "table" and type(hp[1]) == "number" and type(hp[2]) == "number" then
					STATS.creatureHealth[tonumber(id) or 0] = hp
				end
			end
		end)
	end

	if CFG.EspEnabled then
		if CFG.EspPlayers then
			for _, plr in ipairs(Players:GetPlayers()) do
				if plr ~= LP and plr.Character then
					local p = getPos(plr.Character)
					if p then
						local d = (p - myPos).Magnitude
						if d <= CFG.PlayerMaxDist then
							local h = plr.Character:FindFirstChildOfClass("Humanoid")
							if not h or h.Health > 0 then
								if not CFG.PlayerTeamCheck or plr.Team ~= LP.Team then
									local label = ""
									local staff = CFG.StaffTags and staffTagOf(plr) or nil
									if staff then label ..= "[" .. staff .. "] " end
									if CFG.PlayerShowName then label ..= plr.DisplayName end
									if CFG.PlayerShowHealth and h then
										label ..= string.format(" [%d/%d]", math.floor(h.Health), math.floor(h.MaxHealth))
									end
									if CFG.PlayerShowDistance then
										label ..= string.format(" [%dm]", math.floor(d))
									end
									if CFG.PlayerShowWeapon then
										local held = heldItemOf(plr)
										if held then label ..= " [" .. held .. "]" end
									end
									local pcol = CFG.PlayerColor
									if staff then pcol = Color3.fromRGB(255, 140, 60) end
									table.insert(nextList, {
										pos = p,
										inst = plr.Character :: Instance,
										label = label,
										color = pcol,
										dist = d,
										isBoxed = true,
										kind = "player",
										wantBox = CFG.PlayerShowBox,
										wantTracer = CFG.PlayerShowTracer,
									})
								end
							end
						end
					end
				end
			end
		end

		if CFG.EspCreatures then
			local folder = workspace:FindFirstChild("BadWaveCreatures")
			if folder then
				for _, cr in ipairs(folder:GetChildren()) do
					local spKey = tostring(cr:GetAttribute("Species") or cr.Name):lower()
					local alpha = isAlphaSpecies(spKey, cr)
					local alphaAlways = alpha and CFG.AlphaAlways
					-- auto-register every species the scanner meets so the UI can offer a toggle
					if CFG.CreatureListAuto and CFG.CreatureList[spKey] == nil then
						CFG.CreatureList[spKey] = true
						pendingSpecies[spKey] = true
					end
					local listed = if CFG.CreatureOnlyListed then CFG.CreatureList[spKey] == true else CFG.CreatureList[spKey] ~= false
					local lvl = tonumber(cr:GetAttribute("Level")) or 1
					if (listed or alphaAlways) and (lvl >= CFG.EspMinCreatureLvl or alphaAlways) then
						local p = aimPointOf(cr) or getPos(cr)
						if p then
							local d = (p - myPos).Magnitude
							if d <= CFG.CreatureMaxDist or alphaAlways then
								local sp = tostring(cr:GetAttribute("Species") or cr.Name)
								local state = tostring(cr:GetAttribute("State") or "")
								local owner = tostring(cr:GetAttribute("Owner") or "w")
								local col = CFG.CreatureColor
								if alpha then col = CFG.AlphaColor
								elseif state == "Unconscious" then col = CFG.CreatureKOColor
								elseif owner ~= "w" and CFG.CreatureShowOwner then col = CFG.CreatureOwnedColor end
								local label = ""
								if alpha then label ..= "[ALPHA] " end
								if CFG.CreatureShowLevel then label ..= string.format("%s Lv%d", sp, lvl) else label ..= sp end
								if CFG.CreatureShowState and state == "Unconscious" then label ..= " [KO]" end
								if CFG.CreatureShowState and state == "Dead" then label ..= " [Dead]" end
								if CFG.CreatureStats then
									local cid = tonumber(cr:GetAttribute("CreatureId"))
									local hp = cid and STATS.creatureHealth[cid] or nil
									if hp then label ..= string.format(" HP %d/%d", math.floor(hp[1]), math.floor(hp[2])) end
									local tame = tonumber(cr:GetAttribute("TameId"))
									if tame and CFG.CreatureShowOwner then label ..= " T" .. tame end
									local torpor = tonumber(cr:GetAttribute("Torpor") or 0) or 0
									local maxTorpor = tonumber(cr:GetAttribute("MaxTorpor") or 0) or 0
									if CFG.CreatureShowTorpor and maxTorpor > 0 then
										label ..= string.format(" TOR %d/%d", math.floor(torpor), math.floor(maxTorpor))
									end
								end
								if CFG.CreatureShowDistance then label ..= string.format(" [%dm]", math.floor(d)) end
								table.insert(nextList, {
									pos = p,
									inst = cr,
									label = label,
									color = col,
									dist = d,
									isBoxed = true,
									kind = "creature",
									wantBox = CFG.CreatureShowBox,
									wantTracer = CFG.CreatureShowTracer,
								})
							end
						end
					end
				end
			end
		end

		-- A species the scanner had not seen before triggers a rebuild of the species whitelist so
		-- the operator never has to reload the script to filter a dino they just walked into.
		if next(pendingSpecies) ~= nil and syncSpeciesDropdown then
			table.clear(pendingSpecies)
			pcall(syncSpeciesDropdown)
		end

		if CFG.EspSleepers then
			local folder = workspace:FindFirstChild("BadWaveSleepers")
			if folder then
				for _, sl in ipairs(folder:GetChildren()) do
					local p = getPos(sl)
					if p then
						local d = (p - myPos).Magnitude
						if d <= maxDist then
							table.insert(nextList, {
								pos = p,
								inst = sl,
								label = "Sleeper: " .. sl.Name,
								color = Color3.fromRGB(190, 130, 255),
								dist = d,
								isBoxed = false,
							})
						end
					end
				end
			end
		end

		if CFG.EspDropsEggs then
			for _, fname in ipairs({ "SupplyDrops", "BadWaveEggs" }) do
				local folder = workspace:FindFirstChild(fname)
				if folder then
					for _, obj in ipairs(folder:GetChildren()) do
						local p = getPos(obj)
						if p then
							local d = (p - myPos).Magnitude
							if d <= maxDist then
								local title = tostring(obj:GetAttribute("Title") or obj.Name)
								table.insert(nextList, {
									pos = p,
									inst = obj,
									label = title,
									color = if fname == "SupplyDrops" then Color3.fromRGB(255, 240, 100) else Color3.fromRGB(120, 255, 160),
									dist = d,
									isBoxed = false,
								})
							end
						end
					end
				end
			end
		end

		if CFG.EspDamsContainers then
			local dams = workspace:FindFirstChild("BadWaveBeaverDams")
			if dams then
				for _, dm in ipairs(dams:GetChildren()) do
					local p = getPos(dm)
					if p then
						local d = (p - myPos).Magnitude
						if d <= maxDist then
							table.insert(nextList, {
								pos = p,
								inst = dm,
								label = "Beaver Dam",
								color = Color3.fromRGB(185, 145, 95),
								dist = d,
								isBoxed = false,
							})
						end
					end
				end
			end
			local conts = workspace:FindFirstChild("BadWaveContainers")
			if conts then
				for _, ct in ipairs(conts:GetChildren()) do
					local p = getPos(ct)
					if p then
						local d = (p - myPos).Magnitude
						if d <= maxDist then
							local title = tostring(ct:GetAttribute("Title") or ct.Name)
							table.insert(nextList, {
								pos = p,
								inst = ct,
								label = title,
								color = Color3.fromRGB(140, 200, 255),
								dist = d,
								isBoxed = false,
							})
						end
					end
				end
			end
		end

		if CFG.EspNodes then
			local rn = workspace:FindFirstChild("ResourceNodes")
			if rn then
				for _, desc in ipairs(rn:GetDescendants()) do
					if desc:IsA("Model") and desc:GetAttribute("NodeId") and desc:GetAttribute("Alive") ~= false then
						local p = getPos(desc)
						if p then
							local d = (p - myPos).Magnitude
							if d <= maxDist then
								local nt = tostring(desc:GetAttribute("NodeType") or desc.Name)
								table.insert(nextList, {
									pos = p,
									inst = desc :: Instance,
									label = nt,
									color = Color3.fromRGB(130, 245, 130),
									dist = d,
									isBoxed = false,
								})
							end
						end
					end
				end
			end
		end

		if CFG.EspNotes then
			local noteFolder = workspace:FindFirstChild("BadWaveNotes")
				or workspace:FindFirstChild("ExplorerNotes")
				or workspace:FindFirstChild("BW_Notes")
				or workspace:FindFirstChild("Notes")
			if noteFolder then
				for _, n in ipairs(noteFolder:GetChildren()) do
					if n:IsA("BasePart") or n:IsA("Model") then
						local p = getPos(n)
						if p then
							local d = (p - myPos).Magnitude
							if d <= maxDist then
								table.insert(nextList, {
									pos = p,
									inst = n,
									label = "Note",
									color = CFG.NoteColor,
									dist = d,
									isBoxed = false,
									kind = "note",
									wantBox = false,
									wantTracer = false,
								})
							end
						end
					end
				end
			end
		end

		-- Cave storage boxes. BadWaveContainers holds every placeable (campfires, torches), so only
		-- the storage-named children are crates; the stack-out UI does not reveal contents, but the
		-- label tells the operator which cave's supply cache is nearby.
		if CFG.EspCaveCrates then
			local conts = workspace:FindFirstChild("BadWaveContainers")
			if conts then
				for _, ct in ipairs(conts:GetChildren()) do
					local n = string.lower(ct.Name)
					if string.find(n, "storage", 1, true) or string.find(n, "crate", 1, true)
						or string.find(n, "chest", 1, true) or string.find(n, "box", 1, true) then
						local p = getPos(ct)
						if p then
							local d = (p - myPos).Magnitude
							if d <= CFG.EspCaveCrateDist then
								table.insert(nextList, {
									pos = p,
									inst = ct,
									label = "Crate: " .. prettyItem(ct.Name),
									color = Color3.fromRGB(255, 205, 90),
									dist = d,
									isBoxed = false,
									kind = "crate",
									wantBox = false,
									wantTracer = false,
								})
							end
						end
					end
				end
			end
		end

		-- Cave regions. Every BadWaveCaves child is one named cave model; its pivot is close
		-- enough to the mouth that the label marks the entrance from outside.
		if CFG.EspCaveEntrances then
			local caves = workspace:FindFirstChild("BadWaveCaves")
			if caves then
				for _, cv in ipairs(caves:GetChildren()) do
					if cv:IsA("Model") then
						local p = getPos(cv)
						if p then
							local d = (p - myPos).Magnitude
							if d <= CFG.EspCaveDist then
								table.insert(nextList, {
									pos = p,
									inst = cv,
									label = "Cave: " .. cv.Name,
									color = Color3.fromRGB(110, 220, 255),
									dist = d,
									isBoxed = false,
									kind = "cave",
									wantBox = false,
									wantTracer = false,
								})
							end
						end
					end
				end
			end
		end

		table.sort(nextList, function(a, b)
			return a.dist < b.dist
		end)
	end
	cachedEntities = nextList

	local nextStructs: { StructEntry } = {}
	if CFG.StructEsp then
		local stRoot = workspace:FindFirstChild("BadWaveStructures")
		if stRoot then
			local myKey = "p:" .. tostring(LP.UserId)
			for _, region in ipairs(stRoot:GetChildren()) do
				for _, st in ipairs(region:GetChildren()) do
					if st:GetAttribute("Uid") then
						local owner = tostring(st:GetAttribute("Owner") or "")
						if not (CFG.StructHideMine and owner == myKey) then
							local tier = tostring(st:GetAttribute("Tier") or "")
							local tierLow = string.lower(tier)
							local passTier = CFG.StructTier == "All"
								or (CFG.StructTier == "Thatch/Wood" and (tierLow == "thatch" or tierLow == "wood"))
								or (CFG.StructTier == "Stone+" and (tierLow == "stone" or tierLow == "metal" or tierLow == "tek"))
								or (CFG.StructTier == "Metal/Tek" and (tierLow == "metal" or tierLow == "tek"))
							if passTier then
								local p = getPos(st)
								if p then
									local d = (p - myPos).Magnitude
									if d <= CFG.StructMaxDist then
										local title = tostring(st:GetAttribute("Title") or st.Name)
										local hp = tonumber(st:GetAttribute("Health")) or 0
										local maxHp = tonumber(st:GetAttribute("MaxHealth")) or 0
										local oName = tostring(st:GetAttribute("OwnerName") or owner)
										table.insert(nextStructs, {
											pos = p,
											label = string.format("%s [%d/%d] (%s)", title, math.floor(hp), math.floor(maxHp), oName),
											color = Color3.fromRGB(255, 195, 95),
											dist = d,
										})
									end
								end
							end
						end
					end
				end
			end
			table.sort(nextStructs, function(a, b)
				return a.dist < b.dist
			end)
		end
	end
	cachedStructs = nextStructs
end

-- CFrame-driven creatures report zero AssemblyLinearVelocity, so track their real motion.
local trackedVel: { [Model]: { pos: Vector3, t: number, vel: Vector3 } } = setmetatable({}, { __mode = "k" })
local function trackVelocity(model: Model, point: Vector3): Vector3
	local now = os.clock()
	local e = trackedVel[model]
	if not e then
		trackedVel[model] = { pos = point, t = now, vel = Vector3.zero }
		return Vector3.zero
	end
	local dt = now - e.t
	if dt > 0.005 and dt < 1 then
		local instant = (point - e.pos) / dt
		if instant.Magnitude < 200 then
			e.vel = e.vel:Lerp(instant, 0.55)
		end
	end
	e.pos = point
	e.t = now
	return e.vel
end

-- Silent Aim Target Finder
local function findAimTarget(): AimTarget?
	local cam = workspace.CurrentCamera
	local root = getRoot()
	if not cam or not root then
		return nil
	end
	local vp = cam.ViewportSize
	local center = Vector2.new(vp.X * 0.5, vp.Y * 0.5)
	local bestScore = math.huge
	local best: AimTarget? = nil

	local function considerModel(model: Model, label: string)
		local part = getAimPart(model)
		if not part then
			return
		end
		local point = aimPointOf(model) or part.Position
		local dist = (point - cam.CFrame.Position).Magnitude
		if dist > CFG.AimMaxDist then
			return
		end
		local sp, onScreen = cam:WorldToViewportPoint(point)
		if not onScreen or sp.Z <= 0 then
			return
		end
		local sc = Vector2.new(sp.X, sp.Y)
		local fovDist = (sc - center).Magnitude
		if fovDist > bestScore then
			return
		end
		if CFG.AimVisibleOnly and not hasLineOfSight(cam.CFrame.Position, part, model, point) then
			return
		end
		local score = fovDist + dist * 0.01 -- crosshair distance first, nearest 3D breaks ties
		if score < bestScore then
			bestScore = score
			best = { model = model, part = part, point = point, vel = trackVelocity(model, point), label = label, screen = sc }
		end
	end

	if CFG.AimTargetMode == "Players" or CFG.AimTargetMode == "Both" then
		for _, plr in ipairs(Players:GetPlayers()) do
			if plr ~= LP and plr.Character then
				local h = plr.Character:FindFirstChildOfClass("Humanoid")
				if not h or h.Health > 0 then
					considerModel(plr.Character, plr.DisplayName)
				end
			end
		end
	end

	if CFG.AimTargetMode == "Creatures" or CFG.AimTargetMode == "Both" then
		local folder = workspace:FindFirstChild("BadWaveCreatures")
		if folder then
			for _, cr in ipairs(folder:GetChildren()) do
				if cr:IsA("Model") and cr:GetAttribute("State") ~= "Dead" then
					local sp = tostring(cr:GetAttribute("Species") or cr.Name)
					considerModel(cr, sp)
				end
			end
		end
	end

	return best
end

-- One namecall hook, installed only while Silent Aim is on. It early-exits on every
-- non-FireServer call so the cost stays on the shot path, not the whole game.
local lastTracerAt = 0
local aimHookOld: any = nil
local aimHookInstalled = false
local disabledAskCons: { any } = {}
local askConn: RBXScriptConnection? = nil

local function handleFire(self: Instance, ...: any): ...any
	local rname = self and self.Name or ""
	local args = table.pack(...)
	local changed = false
	local aimChanged = false

	-- bow draw is applied by PSA_CFG.BowFullDraw inside PSA's own redirect
	if rname == "FireGun" and (CFG.NoSpread or CFG.EokaInstant) then
		if type(args[8]) == "boolean" then
			args[8] = true
			changed = true
		elseif args[8] == nil then
			args[8] = true
			args.n = math.max(args.n, 8)
			changed = true
		end
	end

	if CFG.SilentAim then
		local tgt = overrideTarget or currentTarget or findAimTarget()
		if tgt and tgt.part and tgt.part.Parent then
			local origin: Vector3? = nil
			if rname == "Fire" and type(args[3]) == "number" and type(args[4]) == "number" and type(args[5]) == "number" then
				origin = Vector3.new(args[3], args[4], args[5])
			elseif rname == "FireGun" and type(args[2]) == "number" and type(args[3]) == "number" and type(args[4]) == "number" then
				origin = Vector3.new(args[2], args[3], args[4])
			end
			origin = origin or (getRoot() and getRoot().Position) or tgt.part.Position
			local aimPos = tgt.point or tgt.part.Position
			if CFG.PredictAim then
				local vel = tgt.vel
				if not vel or vel.Magnitude < 0.01 then
					local okv, phys = pcall(function()
						return tgt.part.AssemblyLinearVelocity or tgt.part.Velocity
					end)
					if okv and typeof(phys) == "Vector3" then
						vel = phys
					end
				end
				if vel and vel.Magnitude > 0.01 then
					local flight = math.clamp((aimPos - origin).Magnitude / CFG.ProjectileSpeed, 0, 1)
					aimPos += vel * flight * CFG.PredictFactor
				end
			end
			local delta = aimPos - origin
			if delta.Magnitude > 0.05 then
				local dir = delta.Unit
				if rname == "Strike" then
					if type(args[3]) == "number" and type(args[4]) == "number" and type(args[5]) == "number" then
						args[3], args[4], args[5] = dir.X, dir.Y, dir.Z
						aimChanged = true
					end
				elseif rname == "Fire" then
					if type(args[6]) == "number" and type(args[7]) == "number" and type(args[8]) == "number" then
						args[6], args[7], args[8] = dir.X, dir.Y, dir.Z
						aimChanged = true
					end
				elseif rname == "FireGun" then
					if type(args[5]) == "number" and type(args[6]) == "number" and type(args[7]) == "number" then
						args[5], args[6], args[7] = dir.X, dir.Y, dir.Z
						aimChanged = true
					end
				else
					for i = 1, args.n do
						local v = args[i]
						if typeof(v) == "Vector3" and v.Magnitude > 0.02 then
							args[i] = dir * v.Magnitude
							aimChanged = true
						elseif typeof(v) == "CFrame" then
							args[i] = CFrame.new(v.Position, v.Position + dir)
							aimChanged = true
						end
					end
				end
				if aimChanged and (rname == "Fire" or rname == "FireGun") then
					local now = os.clock()
					if now - lastTracerAt >= 0.06 then
						lastTracerAt = now
						spawnTracer(origin, aimPos, (rname == "FireGun" and "bullet") or "arrow")
					end
				end
			end
		end
	end

	if aimChanged then
		STATS.redirectedShots += 1
	end
	return table.unpack(args, 1, args.n)
end

local function installAimHook()
	-- The operator's PSA engine is the single source of truth for silent aim. This script never
	-- installs a competing __namecall hook: two redirects on the same shot overwrite each other
	-- and the winner is whichever ran last, which is exactly how player shots died.
	return
end

local function uninstallAimHook()
	if aimHookInstalled and aimHookOld and type(hookmetamethod) == "function" then
		pcall(function() hookmetamethod(game, "__namecall", aimHookOld) end)
		aimHookOld = nil
		aimHookInstalled = false
	end
end

local function installHooks()
	if CFG.SilentAim then
		installAimHook()
	end
	-- snapbacks: answer MoveAsk ourselves instead of hooking every PivotTo
	if CFG.AntiSnapback and type(getconnections) == "function" then
		local moveAsk = remote("MoveAsk")
		local moveAck = remote("MoveAck")
		if moveAsk and moveAck then
			for _, con in ipairs(getconnections(moveAsk.OnClientEvent)) do
				pcall(function()
					con:Disable()
					disabledAskCons[#disabledAskCons + 1] = con
				end)
			end
			askConn = moveAsk.OnClientEvent:Connect(function(a: any)
				if type(a) == "table" and type(a.id) == "number" then
					STATS.blockedPulls += 1
					pcall(function() moveAck:FireServer(a.id) end)
				end
			end)
		end
	end
end
-- Lighting & Movement application
local function applyLighting()
	-- the game's day/night script rewrites these every frame, so this is also called on a timer
	if CFG.FullBright then
		Lighting.Brightness = 2
		Lighting.ClockTime = 14 -- written once before the guard; never churned per frame
		Lighting.GlobalShadows = false
		Lighting.Ambient = Color3.fromRGB(190, 190, 190)
		Lighting.OutdoorAmbient = Color3.fromRGB(190, 190, 190)
	end
	if CFG.FullBright or CFG.NoFog then
		Lighting.FogStart = 0
		Lighting.FogEnd = 1000000
		Lighting.FogColor = Color3.fromRGB(255, 255, 255)
		local atm = Lighting:FindFirstChildOfClass("Atmosphere")
		if atm then
			atm.Density = 0
			if CFG.FullBright then
				atm.Color = Color3.fromRGB(255, 255, 255)
			end
		end
	else
		Lighting.Brightness = ORIG_LIGHTING.Brightness
		Lighting.ClockTime = ORIG_LIGHTING.ClockTime
		Lighting.FogStart = ORIG_LIGHTING.FogStart
		Lighting.FogEnd = ORIG_LIGHTING.FogEnd
		Lighting.FogColor = ORIG_LIGHTING.FogColor
		Lighting.GlobalShadows = ORIG_LIGHTING.GlobalShadows
		Lighting.Ambient = ORIG_LIGHTING.Ambient
		Lighting.OutdoorAmbient = ORIG_LIGHTING.OutdoorAmbient
		local atm = Lighting:FindFirstChildOfClass("Atmosphere")
		if atm and ORIG_LIGHTING.AtmDensity then
			atm.Density = ORIG_LIGHTING.AtmDensity :: number
		end
	end
end

-- Anti-stutter: never fight the game's lighting each frame. One correction every 5 s
-- is invisible, and shadows are left alone entirely after the initial set.
local lastLightWrite = 0
local function pinLighting()
	if unloaded then
		return
	end
	local now = os.clock()
	if (CFG.FullBright or CFG.NoFog) and Lighting.FogEnd < 900000 then
		Lighting.FogEnd = 1000000
	end
	if CFG.FullBright then
		if Lighting.Brightness < 1.5 then
			Lighting.Brightness = 2
		end
		-- ClockTime is a scalar sun angle: one write per frame holds noon steady and
		-- does not recompile shadows the way toggling GlobalShadows did.
		if Lighting.ClockTime ~= 14 then
			Lighting.ClockTime = 14
		end
	end
end

-- Lighting is applied ONCE (on load and on toggle). No loop: looping ClockTime/Brightness
-- was the flicker/glitch source. Toggle FullBright / No Fog in the UI to re-apply.
pcall(applyLighting)
local function restorePlayerState()
	local ch = LP.Character
	local h = ch and ch:FindFirstChildOfClass("Humanoid")
	if h then
		h.WalkSpeed = ORIG_HUM.WalkSpeed
		h.JumpPower = ORIG_HUM.JumpPower
	end
	CFG.FullBright = false
	applyLighting()
end

-- ============================ New overlay systems ============================
-- Everything below is pooled and throttled. Nothing here runs per-frame except the freecam
-- transform and the tracer fade, and all of it is skipped outright in Performance Mode.
-- Wrapped in a do-block so its ~60 locals release their register slots at the end: the main
-- chunk's 200-local ceiling is real and the systems below would otherwise starve later code.
do
local UIS = game:GetService("UserInputService")

local function makeText(size: number, zindex: number): any
	local t = makeDrawing("Text")
	if t then
		t.Size = size
		t.Font = Drawing.Fonts.Monospace
		t.Center = true
		t.Outline = true
		t.ZIndex = zindex
		t.Visible = false
	end
	return t
end

-- Hitmarker -------------------------------------------------------------------
local HM_SEG = 4
local hmPool: { any } = {}
for i = 1, HM_SEG do
	local l = makeDrawing("Line")
	if l then
		l.Thickness = 2
		l.ZIndex = 30
		l.Visible = false
	end
	hmPool[i] = l
end
local hmUntil, hmAt = 0, 0

local function fireHitmarker()
	if not CFG.Hitmarkers then return end
	hmUntil = os.clock() + (CFG.HitmarkerLife or 0.28)
	hmAt = os.clock()
	if CFG.HitmarkerSound then
		local lib = getgenv().sound
		if type(lib) ~= "table" then
			local ok, g = pcall(getfenv)
			lib = ok and rawget(g, "sound") or nil
		end
		if type(lib) == "table" and type(lib.play) == "function" then
			pcall(lib.play, "rbxassetid://876939830") -- single click; silent if executor lacks it
		end
	end
end

-- A redirect is a requested hit; the CombatEvent listener below confirms it. Marker fires on the
-- request so the feedback lands with the shot rather than a round trip later.
GENV.__HIT_PENDING = function(_tgt, _kind)
	fireHitmarker()
end

do
	local RS = game:GetService("ReplicatedStorage")
	local ce = RS:FindFirstChild("BadWave")
	ce = ce and ce:FindFirstChild("Remotes")
	ce = ce and ce:FindFirstChild("CombatEvent")
	if ce and ce:IsA("RemoteEvent") then
		connectSignal(ce.OnClientEvent, function(...)
			if not CFG.Hitmarkers then return end
			for i = 1, select("#", ...) do
				local v = select(i, ...)
				if typeof(v) == "Instance" then return fireHitmarker() end
				if type(v) == "number" and v > 0 then return fireHitmarker() end
			end
		end)
	end
end

-- Radar -----------------------------------------------------------------------
local RADAR_DOTS = 48
local RADAR_LABELS = 16
local radarBg = makeDrawing("Square")
if radarBg then
	radarBg.Filled = true
	radarBg.Color = Color3.fromRGB(8, 10, 12)
	radarBg.Transparency = 0.45
	radarBg.Thickness = 1
	radarBg.ZIndex = 2
	radarBg.Visible = false
end
local radarBorder = makeDrawing("Square")
if radarBorder then
	radarBorder.Filled = false
	radarBorder.Color = Color3.fromRGB(90, 200, 255)
	radarBorder.Transparency = 0.25
	radarBorder.Thickness = 1.5
	radarBorder.ZIndex = 3
	radarBorder.Visible = false
end
local radarDots: { any } = {}
for i = 1, RADAR_DOTS do
	local c = makeDrawing("Circle")
	if c then
		c.Filled = true
		c.Thickness = 1
		c.Radius = 2
		c.ZIndex = 4
		c.Visible = false
	end
	radarDots[i] = c
end
local radarLabels: { any } = {}
for i = 1, RADAR_LABELS do
	radarLabels[i] = makeText(11, 5)
end

-- aim / chase alert stack
local alertTexts: { any } = {}
for i = 1, 5 do
	alertTexts[i] = makeText(12, 31)
end

-- player info card
local infoTitle = makeText(13, 31)
local infoLines: { any } = {}
for i = 1, 8 do
	infoLines[i] = makeText(11, 31)
end

-- inventory / armor viewer (read-only). Data comes from the game's own InventoryUI.snapshot()
-- for items and from the character's BW_Armor folder for worn pieces. One table so the main chunk
-- spends a single register instead of five.
local INV = {
	title = makeText(13, 31),
	lines = {} :: { any },
	cacheAt = 0,
	snap = nil :: any,
	armor = {} :: { string },
}
for i = 1, 14 do
	INV.lines[i] = makeText(11, 31)
end

-- Freecam ---------------------------------------------------------------------
local freeCF: CFrame? = nil
local lastFreeCam = false
local function restoreFreecam()
	local cam = workspace.CurrentCamera
	if cam and cam.CameraType == Enum.CameraType.Scriptable then
		cam.CameraType = Enum.CameraType.Custom
	end
	freeCF = nil
end

local function stepFreecam(dt: number)
	local cam = workspace.CurrentCamera
	if not cam then return end
	if not CFG.Freecam then
		if lastFreeCam then restoreFreecam() lastFreeCam = false end
		return
	end
	lastFreeCam = true
	if not freeCF then freeCF = cam.CFrame end
	if cam.CameraType ~= Enum.CameraType.Scriptable then
		cam.CameraType = Enum.CameraType.Scriptable
	end
	local rot = freeCF.Rotation
	local mv = Vector3.zero
	if UIS:IsKeyDown(Enum.KeyCode.W) then mv += rot.LookVector end
	if UIS:IsKeyDown(Enum.KeyCode.S) then mv -= rot.LookVector end
	if UIS:IsKeyDown(Enum.KeyCode.D) then mv += rot.RightVector end
	if UIS:IsKeyDown(Enum.KeyCode.A) then mv -= rot.RightVector end
	if UIS:IsKeyDown(Enum.KeyCode.E) then mv += Vector3.yAxis end
	if UIS:IsKeyDown(Enum.KeyCode.Q) then mv -= Vector3.yAxis end
	local speed = CFG.FreecamSpeed
	if UIS:IsKeyDown(Enum.KeyCode.LeftShift) then speed *= (CFG.FreecamBoost or 3) end
	local pos = freeCF.Position + mv * speed * dt
	-- mouse look: raw delta keeps it smooth without fighting the locked cursor
	local md = UIS:GetMouseDelta()
	local yaw = CFrame.fromAxisAngle(Vector3.yAxis, -md.X * 0.0022)
	local pitch = CFrame.fromAxisAngle(rot.RightVector, -md.Y * 0.0022)
	freeCF = CFrame.new(pos) * yaw * pitch * rot
	cam.CFrame = freeCF
end

-- Anti knockback ---------------------------------------------------------------
local kbPrevVel = Vector3.zero
local function stepKnockback(dt: number)
	local root = getRoot()
	if not root then
		kbPrevVel = Vector3.zero
		return
	end
	local v = root.AssemblyLinearVelocity
	if CFG.AntiKnockback and dt > 0 then
		local hv = Vector3.new(v.X, 0, v.Z)
		local prevH = Vector3.new(kbPrevVel.X, 0, kbPrevVel.Z)
		-- A single-frame horizontal jump well above what movement can produce is an impulse, not
		-- locomotion. Restore the pre-impulse horizontal velocity and keep gravity untouched.
		if hv.Magnitude > CFG.KnockbackLimit and (hv - prevH).Magnitude > CFG.KnockbackLimit * 0.8 then
			root.AssemblyLinearVelocity = Vector3.new(prevH.X, math.min(v.Y, math.max(kbPrevVel.Y, -60)), prevH.Z)
			v = root.AssemblyLinearVelocity
		end
	end
	kbPrevVel = v
end

-- Screen guards: sand blind / venom overlays ----------------------------------
local guardAt = 0
local function guardScreen(now: number)
	if now - guardAt < 0.25 then return end
	guardAt = now
	local blindOn, venomOn = CFG.AntiBlinded, CFG.AntiBlinded
	if not blindOn and not venomOn then return end

	-- Only touch effects the game actually named after a blind/venom state. Nuking every
	-- ColorCorrection in Lighting would flatten the game's own colour grade permanently.
	for _, e in ipairs(Lighting:GetChildren()) do
		local n = e.Name:lower()
		local isBlind = blindOn and (string.find(n, "blind", 1, true) or string.find(n, "sand", 1, true))
		local isVenom = venomOn and (string.find(n, "venom", 1, true) or string.find(n, "toxic", 1, true)
			or string.find(n, "spit", 1, true) or string.find(n, "poison", 1, true))
		if isBlind or isVenom then
			if e:IsA("BlurEffect") then
				e.Enabled = false
			elseif e:IsA("ColorCorrectionEffect") then
				e.Enabled = false
			elseif e:IsA("SunRaysEffect") then
				e.Enabled = false
			end
		end
	end

	local pg = LP:FindFirstChildOfClass("PlayerGui")
	if not pg then return end
	for _, gui in ipairs(pg:GetChildren()) do
		if gui:IsA("ScreenGui") then
			for _, f in ipairs(gui:GetChildren()) do
				if (f:IsA("Frame") or f:IsA("ImageLabel")) and f.Visible then
					local n = f.Name:lower()
					local bad = (blindOn and (string.find(n, "blind", 1, true) or string.find(n, "sand", 1, true)))
						or (venomOn and (string.find(n, "venom", 1, true) or string.find(n, "toxic", 1, true)
							or string.find(n, "spit", 1, true) or string.find(n, "poison", 1, true)))
					if bad then f.Visible = false end
				end
			end
		end
	end
end

-- Radar / alerts / info render ------------------------------------------------
local radarAt = 0
local overlaySlowAt = 0
local function renderOverlays(cam: Camera, vp: Vector2)
	local now = os.clock()
	if CFG.PerformanceMode then
		if radarBg then radarBg.Visible = false end
		if radarBorder then radarBorder.Visible = false end
		for _, d in ipairs(radarDots) do if d then d.Visible = false end end
		for _, t in ipairs(radarLabels) do if t then t.Visible = false end end
		for _, t in ipairs(alertTexts) do if t then t.Visible = false end end
		if infoTitle then infoTitle.Visible = false end
		for _, t in ipairs(infoLines) do if t then t.Visible = false end end
		if INV.title then INV.title.Visible = false end
		for _, t in ipairs(INV.lines) do if t then t.Visible = false end end
		for _, l in ipairs(hmPool) do if l then l.Visible = false end end
		return
	end

	-- hitmarker
	local hmOn = now < hmUntil
	for i, l in ipairs(hmPool) do
		if l then
			if hmOn then
				local age = (now - hmAt) / math.max(CFG.HitmarkerLife or 0.28, 0.05)
				local cx, cy = vp.X * 0.5, vp.Y * 0.5
				local gap = 4 + age * 6
				local len = 6 + age * 4
				local dx = (i == 1 or i == 2) and -1 or 1
				local dy = (i == 1 or i == 3) and -1 or 1
				l.From = Vector2.new(cx + dx * gap, cy + dy * gap)
				l.To = Vector2.new(cx + dx * (gap + len), cy + dy * (gap + len))
				l.Color = CFG.HitmarkerColor
				l.Transparency = math.clamp(age, 0, 1)
				l.Visible = true
			else
				l.Visible = false
			end
		end
	end

	-- Alerts, radar and the info card are cheap but not free, so they tick at ~12 Hz. The
	-- hitmarker above stays per-frame so it animates smoothly.
	if now - overlaySlowAt < 0.08 then
		return
	end
	overlaySlowAt = now

	local root = getRoot()
	local myPos = root and root.Position or Vector3.zero

	-- radar
	local showRadar = CFG.RadarEnabled and CFG.EspEnabled
	if radarBg then radarBg.Visible = showRadar end
	if radarBorder then radarBorder.Visible = showRadar end
	if showRadar and now - radarAt > 0.1 then
		radarAt = now
		local size = CFG.RadarSize
		local ox = vp.X - size - 18
		local oy = vp.Y - size - 18
		radarBg.Position = Vector2.new(ox, oy)
		radarBg.Size = Vector2.new(size, size)
		radarBorder.Position = Vector2.new(ox, oy)
		radarBorder.Size = Vector2.new(size, size)

		local half = size * 0.5
		local cx, cy = ox + half, oy + half
		local zoom = math.max(CFG.RadarZoom, 50)
		local dots, labels = 0, 0
		for _, ent in ipairs(cachedEntities) do
			local isPlayer = ent.kind == "player"
			if (isPlayer and CFG.RadarPlayers) or (ent.kind == "creature" and CFG.RadarCreatures) then
				local rx = (ent.pos.X - myPos.X) / zoom * half
				local ry = -(ent.pos.Z - myPos.Z) / zoom * half
				if math.abs(rx) <= half and math.abs(ry) <= half and dots < RADAR_DOTS then
					dots += 1
					local d = radarDots[dots]
					if d then
						d.Position = Vector2.new(cx + rx, cy + ry)
						d.Radius = isPlayer and 3 or 2
						d.Color = ent.color
						d.Transparency = CFG.RadarAlpha
						d.Visible = true
					end
				end
			end
		end
		for i = dots + 1, RADAR_DOTS do
			if radarDots[i] then radarDots[i].Visible = false end
		end
		-- labels: players are name + distance, creatures distance only, exactly as specified
		for _, ent in ipairs(cachedEntities) do
			if labels >= RADAR_LABELS then break end
			local isPlayer = ent.kind == "player"
			if (isPlayer and CFG.RadarPlayers) or (ent.kind == "creature" and CFG.RadarCreatures) then
				local rx = (ent.pos.X - myPos.X) / zoom * half
				local ry = -(ent.pos.Z - myPos.Z) / zoom * half
				if math.abs(rx) <= half - 8 and math.abs(ry) <= half - 8 then
					labels += 1
					local t = radarLabels[labels]
					if t then
						if isPlayer then
							t.Text = string.format("%s %dm", tostring(ent.inst and ent.inst.Name or "?"), math.floor(ent.dist))
						else
							t.Text = string.format("%dm", math.floor(ent.dist))
						end
						t.Position = Vector2.new(cx + rx, cy + ry - 11)
						t.Color = ent.color
						t.Visible = true
					end
				end
			end
		end
		for i = labels + 1, RADAR_LABELS do
			if radarLabels[i] then radarLabels[i].Visible = false end
		end
	end

	-- aim / chase alerts
	local shown = 0
	if CFG.AimIndicators then
		for _, plr in ipairs(Players:GetPlayers()) do
			if shown >= 5 then break end
			if plr ~= LP and plr.Character then
				local hrp = plr.Character:FindFirstChild("HumanoidRootPart")
				if hrp then
					local toMe = myPos - hrp.Position
					local d = toMe.Magnitude
					if d > 1 and d <= CFG.IndicatorDist and toMe.Unit:Dot(hrp.CFrame.LookVector) > 0.965 then
						shown += 1
						local t = alertTexts[shown]
						if t then
							t.Text = string.format("\u{25B6} %s is aiming at you  %dm", plr.DisplayName, math.floor(d))
							t.Position = Vector2.new(vp.X * 0.5, 24 + shown * 16)
							t.Color = Color3.fromRGB(255, 80, 80)
							t.Visible = true
						end
					end
				end
			end
		end
	end
	if CFG.ChaseIndicators then
		for _, ent in ipairs(cachedEntities) do
			if shown >= 5 then break end
			if ent.kind == "creature" and ent.inst and ent.inst:IsA("Model") then
				local st = tostring(ent.inst:GetAttribute("State") or ""):lower()
				if (string.find(st, "chase", 1, true) or string.find(st, "aggro", 1, true) or string.find(st, "attack", 1, true))
					and ent.dist <= CFG.IndicatorDist then
					shown += 1
					local t = alertTexts[shown]
					if t then
						t.Text = string.format("\u{25B6} %s is hunting you  %dm", ent.inst.Name, math.floor(ent.dist))
						t.Position = Vector2.new(vp.X * 0.5, 24 + shown * 16)
						t.Color = Color3.fromRGB(255, 190, 80)
						t.Visible = true
					end
				end
			end
		end
	end
	for i = shown + 1, #alertTexts do
		if alertTexts[i] then alertTexts[i].Visible = false end
	end

	-- player info card
	local infoOn = CFG.PlayerInfoPanel and CFG.EspPlayers
	if infoTitle then infoTitle.Visible = infoOn end
	local li = 0
	if infoOn then
		infoTitle.Text = "PLAYERS"
		infoTitle.Position = Vector2.new(96, 120)
		infoTitle.Color = Color3.fromRGB(150, 220, 255)
		for _, ent in ipairs(cachedEntities) do
			if li >= #infoLines then break end
			if ent.kind == "player" then
				li += 1
				local plr = Players:FindFirstChild(tostring(ent.inst and ent.inst.Name or ""))
				local h = plr and plr.Character and plr.Character:FindFirstChildOfClass("Humanoid")
				local tag = plr and CFG.StaffTags and staffTagOf(plr) or nil
				local held = plr and heldItemOf(plr) or nil
				local t = infoLines[li]
				if t then
					local hpTxt = h and string.format(" %d/%d", math.floor(h.Health), math.floor(h.MaxHealth)) or ""
					t.Text = string.format("%s%s%s%s  %dm",
						tag and ("[" .. tag .. "] ") or "",
						plr and plr.DisplayName or ent.label,
						held and (" [" .. held .. "]") or "",
						hpTxt, math.floor(ent.dist))
					t.Position = Vector2.new(96, 120 + li * 16)
					t.Color = tag and Color3.fromRGB(255, 140, 60) or CFG.PlayerColor
					t.Visible = true
				end
			end
		end
	end
	for i = li + 1, #infoLines do
		if infoLines[i] then infoLines[i].Visible = false end
	end

	-- Inventory / armor viewer (right side, read-only)
	local invOn = CFG.InvViewer or CFG.ArmorViewer
	if INV.title then INV.title.Visible = invOn end
	if invOn then
		if now - INV.cacheAt >= 1 then
			INV.cacheAt = now
			INV.snap = nil
			pcall(function()
				INV.snap = require(ReplicatedStorage.BadWave.Client.InventoryUI).snapshot()
			end)
			table.clear(INV.armor)
			local ch = LP.Character
			local arm = ch and ch:FindFirstChild("BW_Armor")
			if arm then
				for _, c in ipairs(arm:GetChildren()) do INV.armor[#INV.armor + 1] = c.Name end
			end
		end
		local x = math.max(12, vp.X - 320)
		local baseY = 120
		local n = 0
		local function put(txt: string, col: Color3)
			n += 1
			local t = INV.lines[n]
			if t then
				t.Text = txt
				t.Position = Vector2.new(x, baseY + n * 15)
				t.Color = col
				t.Visible = true
			end
		end
		if CFG.InvViewer and type(INV.snap) == "table" then
			INV.title.Text = string.format("INVENTORY  %.1f/%.0f", tonumber(INV.snap.weight) or 0, tonumber(INV.snap.cap) or 0)
			INV.title.Position = Vector2.new(x, baseY)
			INV.title.Color = Color3.fromRGB(160, 255, 210)
			local c = INV.snap.c
			local activeSlot = tonumber(INV.snap.active)
			local function entryLabel(e: any): string
				local nm = prettyItem(tostring(e.i))
				local q = tonumber(e.q) or 1
				local mark = (tonumber(e.s) == activeSlot) and "*" or ""
				return string.format("%s%s x%d", mark, nm, q)
			end
			if type(c) == "table" and type(c.hotbar) == "table" then
				for _, e in ipairs(c.hotbar) do
					if type(e) == "table" and e.i then put(entryLabel(e), Color3.fromRGB(210, 235, 255)) end
				end
			end
			if type(c) == "table" and type(c.inv) == "table" then
				for _, e in ipairs(c.inv) do
					if type(e) == "table" and e.i then put(entryLabel(e), Color3.fromRGB(150, 190, 220)) end
				end
			end
		elseif CFG.ArmorViewer then
			INV.title.Text = "ARMOR"
			INV.title.Position = Vector2.new(x, baseY)
			INV.title.Color = Color3.fromRGB(255, 210, 150)
		end
		if CFG.ArmorViewer then
			if #INV.armor == 0 then
				put("no armor equipped", Color3.fromRGB(160, 160, 160))
			else
				for _, nm in ipairs(INV.armor) do put(prettyItem(nm), Color3.fromRGB(255, 210, 150)) end
			end
		end
		for i = n + 1, #INV.lines do
			if INV.lines[i] then INV.lines[i].Visible = false end
		end
	else
		for _, t in ipairs(INV.lines) do
			if t then t.Visible = false end
		end
	end
end

do
	local lastT = os.clock()
	connectSignal(RunService.Heartbeat, function()
		local now = os.clock()
		local dt = math.min(now - lastT, 0.25)
		lastT = now
		stepFreecam(dt)
		stepKnockback(dt)
		guardScreen(now)
	end)
	connectSignal(RunService.RenderStepped, function()
		local cam = workspace.CurrentCamera
		if not cam then return end
		renderOverlays(cam, cam.ViewportSize)
	end)
end
end

-- ========================== /New overlay systems =============================

-- Unload / Cleanup
	local function unload()
	if unloaded then
		return
	end
	unloaded = true
	hideAllDrawings()
	for _, c in ipairs(suiteConns) do
		pcall(function()
			c:Disconnect()
		end)
	end
	table.clear(suiteConns)
	if getgenv().__PSA_AFTER then
		getgenv().__PSA_AFTER = nil
	end
	if getgenv().__HIT_PENDING then
		getgenv().__HIT_PENDING = nil
	end
	if TR.folder and TR.folder.Parent then
		pcall(function() TR.folder:Destroy() end)
		TR.folder = nil
	end
	for _, d in ipairs(allDrawings) do
		pcall(function()
			d:Remove()
		end)
	end
	table.clear(allDrawings)
	uninstallAimHook()
	if askConn then
		pcall(function() askConn:Disconnect() end)
		askConn = nil
	end
	for _, con in ipairs(disabledAskCons) do
		pcall(function() con:Enable() end)
	end
	table.clear(disabledAskCons)
	if healthConn then
		pcall(function() healthConn:Disconnect() end)
	end
	restorePlayerState()
	if windowRef then
		pcall(function()
			windowRef:Unload()
		end)
		windowRef = nil
	end
	-- Only clear the global if it still belongs to THIS generation. On a live-reload the previous
	-- generation's teardown runs after the new chunk has already published its table; an unguarded
	-- nil there would wipe the fresh suite and leave getgenv().BadWaveSuite nil until the next load.
	local g = getgenv().BadWaveSuite
	if type(g) == "table" and g.__rawUnload == unload then
		getgenv().BadWaveSuite = nil
	end
end

if type(LR_STATE) == "table" and type(LR_STATE.onCleanup) == "function" then
	LR_STATE.onCleanup(unload)
end

-- Build Rayfield Gen2 UI
local okLib, Rayfield = pcall(function()
	return loadstring(game:HttpGet("https://sirius.menu/gen2"))()
end)
if not okLib or type(Rayfield) ~= "table" then
	warn("[BadWaveSuite] Rayfield Gen2 load failed: " .. tostring(Rayfield))
	return
end

-- The whole UI lives in a do-block: its tab locals would otherwise sit live for the rest of the
-- chunk and count against the 200-local ceiling the injector enforces.
do
local window = Rayfield:CreateWindow({
	name = "BAD WAVE // SUITE",
	subtitle = "Rayfield Gen2",
	sidebarLayout = true,
})
windowRef = window

-- Creature species whitelist ---------------------------------------------------
-- Options are the species currently in the world; the map is the truth (false = hidden). The
-- scanner auto-adds new species as true so nothing silently disappears when a dino walks in.
local function currentSpeciesList(): { string }
	local set, out = {}, {}
	local folder = workspace:FindFirstChild("BadWaveCreatures")
	if folder then
		for _, cr in ipairs(folder:GetChildren()) do
			local sp = tostring(cr:GetAttribute("Species") or cr.Name)
			if not set[sp] then
				set[sp] = true
				table.insert(out, sp)
			end
		end
	end
	table.sort(out)
	return out
end

local speciesDropdown: any = nil
local speciesOptions: { string } = currentSpeciesList()

syncSpeciesDropdown = function()
	local list = currentSpeciesList()
	if #list == 0 then
		return
	end
	speciesOptions = list
	if speciesDropdown and type(speciesDropdown.Refresh) == "function" then
		pcall(function()
			speciesDropdown:Refresh(list)
		end)
	end
end

-- Tab 1: ESP & Radar
local espTab = window:CreateTab({ name = "ESP & Radar" })
espTab:CreateDivider({ text = "General" })
espTab:CreateToggle({ name = "ESP Enabled", value = CFG.EspEnabled, callback = function(v) CFG.EspEnabled = v end })
espTab:CreateToggle({ name = "Performance Mode (max FPS)", value = CFG.PerformanceMode, callback = function(v)
	CFG.PerformanceMode = v
	getgenv().PSA_PERF = v
	if v then hideAllDrawings() end
end })
espTab:CreateSlider({ name = "Max Distance", range = { 100, 3000 }, increment = 50, value = CFG.EspMaxDist, suffix = "m", callback = function(v) CFG.EspMaxDist = v end })
espTab:CreateSlider({ name = "Scan Interval", range = { 0.1, 1.0 }, increment = 0.05, value = CFG.EspRefresh, suffix = "s", callback = function(v) CFG.EspRefresh = v end })

espTab:CreateDivider({ text = "Categories" })
espTab:CreateToggle({ name = "Players", value = CFG.EspPlayers, callback = function(v) CFG.EspPlayers = v end })
espTab:CreateToggle({ name = "Creatures", value = CFG.EspCreatures, callback = function(v) CFG.EspCreatures = v end })
espTab:CreateSlider({ name = "Min Creature Level", range = { 1, 150 }, increment = 5, value = CFG.EspMinCreatureLvl, callback = function(v) CFG.EspMinCreatureLvl = v end })

espTab:CreateDivider({ text = "Player ESP" })
espTab:CreateToggle({ name = "Player Name", value = CFG.PlayerShowName, callback = function(v) CFG.PlayerShowName = v end })
espTab:CreateToggle({ name = "Player HP", value = CFG.PlayerShowHealth, callback = function(v) CFG.PlayerShowHealth = v end })
espTab:CreateToggle({ name = "Player Distance", value = CFG.PlayerShowDistance, callback = function(v) CFG.PlayerShowDistance = v end })
espTab:CreateToggle({ name = "Player Weapon", value = CFG.PlayerShowWeapon, callback = function(v) CFG.PlayerShowWeapon = v end })
espTab:CreateToggle({ name = "Player Box", value = CFG.PlayerShowBox, callback = function(v) CFG.PlayerShowBox = v end })
espTab:CreateToggle({ name = "Player Tracer", value = CFG.PlayerShowTracer, callback = function(v) CFG.PlayerShowTracer = v end })
espTab:CreateToggle({ name = "Same-Team Players", value = CFG.PlayerTeamCheck, callback = function(v) CFG.PlayerTeamCheck = v end })
espTab:CreateSlider({ name = "Player Range", range = { 50, 3000 }, increment = 50, value = CFG.PlayerMaxDist, suffix = "m", callback = function(v) CFG.PlayerMaxDist = v end })
espTab:CreateToggle({ name = "Staff / Mod Tags", value = CFG.StaffTags, callback = function(v) CFG.StaffTags = v end })
espTab:CreateToggle({ name = "Player Info Panel (side list)", value = CFG.PlayerInfoPanel, callback = function(v) CFG.PlayerInfoPanel = v end })

espTab:CreateDivider({ text = "NPC / Creature ESP" })
espTab:CreateToggle({ name = "Creature Level", value = CFG.CreatureShowLevel, callback = function(v) CFG.CreatureShowLevel = v end })
espTab:CreateToggle({ name = "Creature Torpor", value = CFG.CreatureShowTorpor, callback = function(v) CFG.CreatureShowTorpor = v end })
espTab:CreateToggle({ name = "Creature Owner", value = CFG.CreatureShowOwner, callback = function(v) CFG.CreatureShowOwner = v end })
espTab:CreateToggle({ name = "Creature State", value = CFG.CreatureShowState, callback = function(v) CFG.CreatureShowState = v end })
espTab:CreateToggle({ name = "Creature Distance", value = CFG.CreatureShowDistance, callback = function(v) CFG.CreatureShowDistance = v end })
espTab:CreateToggle({ name = "Creature Box", value = CFG.CreatureShowBox, callback = function(v) CFG.CreatureShowBox = v end })
espTab:CreateToggle({ name = "Creature Tracer", value = CFG.CreatureShowTracer, callback = function(v) CFG.CreatureShowTracer = v end })
espTab:CreateSlider({ name = "Creature Range", range = { 50, 3000 }, increment = 50, value = CFG.CreatureMaxDist, suffix = "m", callback = function(v) CFG.CreatureMaxDist = v end })
espTab:CreateDivider({ text = "Creature Species Filter" })
speciesDropdown = espTab:CreateDropdown({
	name = "ESP Creature Species",
	options = speciesOptions,
	value = speciesOptions,
	multi = true,
	callback = function(sel)
		-- Ignore the initial creation callback and any empty selection: a Rayfield multiselect
		-- Refresh can fire with nothing selected, and treating that as "hide everything" would
		-- blank the ESP. Use the Show All button to deliberately reset.
		if #speciesOptions == 0 then return end
		local selCount = (type(sel) == "table" and #sel) or (type(sel) == "string" and 1) or 0
		if selCount == 0 then return end
		-- The scanner keys CFG.CreatureList by lowercase species; the dropdown shows display case.
		-- Normalize both sides to lowercase so a selection actually lands on the filter.
		local selMap = {}
		if type(sel) == "table" then
			for _, v in ipairs(sel) do selMap[tostring(v):lower()] = true end
		elseif type(sel) == "string" then
			selMap[sel:lower()] = true
		end
		-- Every known species becomes selected (true) or filtered out (false). A false survives the
		-- scanner's nil-only auto-add, so a deselected dino stays hidden.
		for sp in pairs(CFG.CreatureList) do
			CFG.CreatureList[sp] = selMap[sp] == true
		end
		for _, sp in ipairs(speciesOptions) do
			local k = tostring(sp):lower()
			if CFG.CreatureList[k] == nil then
				CFG.CreatureList[k] = selMap[k] == true
			end
		end
	end,
})
espTab:CreateButton({ name = "Rescan Creature Species", callback = function() syncSpeciesDropdown() notify("ESP", "Species list refreshed") end })
espTab:CreateButton({ name = "Show All Creatures (clear filter)", callback = function()
	table.clear(CFG.CreatureList)
	pendingSpecies = {}
	syncSpeciesDropdown()
	notify("ESP", "Creature filter cleared")
end })
espTab:CreateToggle({ name = "Only Checked Species", value = CFG.CreatureOnlyListed, callback = function(v) CFG.CreatureOnlyListed = v end })
espTab:CreateToggle({ name = "Alpha / Dodorex Always", value = CFG.AlphaAlways, callback = function(v) CFG.AlphaAlways = v end })
espTab:CreateDivider({ text = "Explorer Notes" })
espTab:CreateToggle({ name = "Explorer Notes ESP", value = CFG.EspNotes, callback = function(v) CFG.EspNotes = v end })
espTab:CreateDivider({ text = "Radar / Map" })
espTab:CreateToggle({ name = "Radar Enabled", value = CFG.RadarEnabled, callback = function(v) CFG.RadarEnabled = v end })
espTab:CreateToggle({ name = "Radar: Players", value = CFG.RadarPlayers, callback = function(v) CFG.RadarPlayers = v end })
espTab:CreateToggle({ name = "Radar: Creatures", value = CFG.RadarCreatures, callback = function(v) CFG.RadarCreatures = v end })
espTab:CreateSlider({ name = "Radar Size", range = { 100, 380 }, increment = 10, value = CFG.RadarSize, callback = function(v) CFG.RadarSize = v end })
espTab:CreateSlider({ name = "Radar Zoom Range", range = { 100, 3000 }, increment = 50, value = CFG.RadarZoom, suffix = "m", callback = function(v) CFG.RadarZoom = v end })
espTab:CreateToggle({ name = "Sleepers", value = CFG.EspSleepers, callback = function(v) CFG.EspSleepers = v end })
espTab:CreateToggle({ name = "Supply Drops & Eggs", value = CFG.EspDropsEggs, callback = function(v) CFG.EspDropsEggs = v end })
espTab:CreateToggle({ name = "Beaver Dams & Containers", value = CFG.EspDamsContainers, callback = function(v) CFG.EspDamsContainers = v end })
espTab:CreateToggle({ name = "Resource Nodes", value = CFG.EspNodes, callback = function(v) CFG.EspNodes = v end })

espTab:CreateDivider({ text = "Chams" })
espTab:CreateToggle({ name = "Player Chams", value = CFG.ChamsPlayers, callback = function(v) CFG.ChamsPlayers = v end })
espTab:CreateToggle({ name = "Creature Chams", value = CFG.ChamsCreatures, callback = function(v) CFG.ChamsCreatures = v end })
espTab:CreateSlider({ name = "Chams Fill", range = { 0, 1 }, increment = 0.05, value = CFG.ChamsFill, callback = function(v) CFG.ChamsFill = v end })

espTab:CreateDivider({ text = "World ESP (Caves)" })
espTab:CreateToggle({ name = "Cave Crates / Storage", value = CFG.EspCaveCrates, callback = function(v) CFG.EspCaveCrates = v end })
espTab:CreateSlider({ name = "Crate Range", range = { 100, 3000 }, increment = 50, value = CFG.EspCaveCrateDist, suffix = "m", callback = function(v) CFG.EspCaveCrateDist = v end })
espTab:CreateToggle({ name = "Cave Entrances", value = CFG.EspCaveEntrances, callback = function(v) CFG.EspCaveEntrances = v end })
espTab:CreateSlider({ name = "Cave Range", range = { 200, 5000 }, increment = 100, value = CFG.EspCaveDist, suffix = "m", callback = function(v) CFG.EspCaveDist = v end })

espTab:CreateDivider({ text = "Inventory / Armor Viewer" })
espTab:CreateToggle({ name = "Show Inventory", value = CFG.InvViewer, callback = function(v) CFG.InvViewer = v end })
espTab:CreateToggle({ name = "Show Armor", value = CFG.ArmorViewer, callback = function(v) CFG.ArmorViewer = v end })

espTab:CreateDivider({ text = "Style" })
espTab:CreateToggle({ name = "Show Boxes", value = CFG.EspBoxes, callback = function(v) CFG.EspBoxes = v end })
espTab:CreateToggle({ name = "Show Info Labels", value = CFG.EspInfo, callback = function(v) CFG.EspInfo = v end })
espTab:CreateToggle({ name = "Tracers", value = CFG.EspTracers, callback = function(v) CFG.EspTracers = v end })

-- Tab 2: Combat
local combatTab = window:CreateTab({ name = "Combat" })
combatTab:CreateDivider({ text = "Ranged Silent Aim (PSA engine only)" })
combatTab:CreateToggle({ name = "Silent Aim", value = PSA_CFG.Enabled, callback = function(v) PSA_CFG.Enabled = v end })
combatTab:CreateDivider({ text = "Custom Crosshair" })
combatTab:CreateToggle({ name = "Custom Crosshair", value = PSA_CFG.CustomCrosshair, callback = function(v) PSA_CFG.CustomCrosshair = v end })
combatTab:CreateToggle({ name = "Crosshair Follows Mouse", value = PSA_CFG.CrosshairFollowMouse, callback = function(v) PSA_CFG.CrosshairFollowMouse = v end })
combatTab:CreateSlider({ name = "Crosshair Size", range = { 4, 24 }, increment = 1, value = PSA_CFG.CrosshairSize, suffix = "px", callback = function(v) PSA_CFG.CrosshairSize = v end })
combatTab:CreateSlider({ name = "Crosshair Gap", range = { 0, 16 }, increment = 1, value = PSA_CFG.CrosshairGap, suffix = "px", callback = function(v) PSA_CFG.CrosshairGap = v end })
combatTab:CreateDropdown({ name = "Target Filter", options = { "Both", "Players", "Creatures" }, value = PSA_CFG.Targets, callback = function(v) PSA_CFG.Targets = v end })
combatTab:CreateToggle({ name = "Aim Head (creatures)", value = PSA_CFG.HeadAim, callback = function(v) PSA_CFG.HeadAim = v end })
combatTab:CreateToggle({ name = "Predict Moving Targets", value = PSA_CFG.Lead, callback = function(v) PSA_CFG.Lead = v end })
combatTab:CreateToggle({ name = "Sticky Lock", value = PSA_CFG.Sticky, callback = function(v) PSA_CFG.Sticky = v end })
combatTab:CreateSlider({ name = "FOV Radius (master)", range = { 40, 500 }, increment = 10, value = PSA_CFG.FOVPixels, suffix = "px", callback = function(v) PSA_CFG.FOVPixels = v end })
combatTab:CreateSlider({ name = "Max Redirect Angle", range = { 5, 180 }, increment = 5, value = PSA_CFG.MaxRedirectDeg, suffix = "deg", callback = function(v) PSA_CFG.MaxRedirectDeg = v end })
combatTab:CreateSlider({ name = "Max Aim Range", range = { 20, 5000 }, increment = 20, value = PSA_CFG.MaxDistance, suffix = "m", callback = function(v) PSA_CFG.MaxDistance = v end })
combatTab:CreateDropdown({ name = "Player Bone", options = { "Head", "Torso" }, value = PSA_CFG.PlayerBone, callback = function(v) PSA_CFG.PlayerBone = v end })
combatTab:CreateToggle({ name = "Backtrack Players", value = PSA_CFG.BacktrackPlayers, callback = function(v) PSA_CFG.BacktrackPlayers = v end })
combatTab:CreateSlider({ name = "Backtrack (ms)", range = { 40, 400 }, increment = 10, value = PSA_CFG.BacktrackMs, suffix = "ms", callback = function(v) PSA_CFG.BacktrackMs = v end })
combatTab:CreateDropdown({
	name = "Ignore Player States",
	options = { "Dead", "Unconscious", "Sleeping", "Alive" },
	value = {},
	multi = true,
	callback = function(sel)
		local set = {}
		if type(sel) == "table" then for _, v in ipairs(sel) do set[tostring(v)] = true end
		elseif type(sel) == "string" then set[sel] = true end
		PSA_CFG.IgnorePlayerStates = set
	end,
})
combatTab:CreateDropdown({
	name = "Ignore Creature States",
	options = { "Dead", "Unconscious", "Tamed", "Wild" },
	value = {},
	multi = true,
	callback = function(sel)
		local set = {}
		if type(sel) == "table" then for _, v in ipairs(sel) do set[tostring(v)] = true end
		elseif type(sel) == "string" then set[sel] = true end
		PSA_CFG.IgnoreCreatureStates = set
	end,
})
combatTab:CreateToggle({ name = "Show FOV Circle", value = PSA_CFG.ShowFOV, callback = function(v) PSA_CFG.ShowFOV = v end })
combatTab:CreateToggle({ name = "Show Snapline", value = PSA_CFG.ShowSnapline, callback = function(v) PSA_CFG.ShowSnapline = v end })
combatTab:CreateToggle({ name = "Visible Only (in FOV)", value = PSA_CFG.VisibleOnly, callback = function(v) PSA_CFG.VisibleOnly = v end })
combatTab:CreateToggle({ name = "Bullet Tracers", value = CFG.BulletTracers, callback = function(v) CFG.BulletTracers = v end })
combatTab:CreateToggle({ name = "Arrow Tracers", value = CFG.ArrowTracers, callback = function(v) CFG.ArrowTracers = v end })
combatTab:CreateDivider({ text = "Melee / Kill Suite" })
combatTab:CreateToggle({ name = "Kill Aura", value = CFG.KillAura, callback = function(v) CFG.KillAura = v end })
combatTab:CreateSlider({ name = "Aura Fire Rate", range = { 0.05, 0.6 }, increment = 0.01, value = CFG.AuraGap, suffix = "s", callback = function(v) CFG.AuraGap = v end })
combatTab:CreateDropdown({ name = "Aura Weapon", options = { "Auto", "Gun", "Bow" }, value = CFG.AuraWeapon, callback = function(v) CFG.AuraWeapon = v end })
combatTab:CreateDivider({ text = "Weapon Options" })
combatTab:CreateToggle({ name = "Bow Instant Charge", value = PSA_CFG.BowFullDraw, callback = function(v) PSA_CFG.BowFullDraw = v end })
combatTab:CreateDivider({ text = "Projectile Manipulation" })
combatTab:CreateToggle({ name = "Enable Manip", value = PSA_CFG.Manip, callback = function(v) PSA_CFG.Manip = v end })
combatTab:CreateToggle({ name = "Manip: Arrows", value = PSA_CFG.ManipBow, callback = function(v) PSA_CFG.ManipBow = v end })
combatTab:CreateToggle({ name = "Manip: Bullets", value = PSA_CFG.ManipFireGun, callback = function(v) PSA_CFG.ManipFireGun = v end })
combatTab:CreateToggle({ name = "Manip: Bola / Throw", value = PSA_CFG.ManipThrow, callback = function(v) PSA_CFG.ManipThrow = v end })
combatTab:CreateSlider({ name = "Manip Spawn Offset", range = { 1, 30 }, increment = 1, value = PSA_CFG.ManipMaxOffset, suffix = "studs", callback = function(v) PSA_CFG.ManipMaxOffset = v end })
combatTab:CreateToggle({ name = "Bola Silent Aim", value = PSA_CFG.BolaAim, callback = function(v) PSA_CFG.BolaAim = v end })
combatTab:CreateDivider({ text = "Tracers & Hitmarkers" })
combatTab:CreateDropdown({ name = "Tracer Style", options = { "Line", "Beam", "Lightning" }, value = CFG.TracerStyle, callback = function(v) CFG.TracerStyle = v end })
combatTab:CreateToggle({ name = "Bola Tracers", value = CFG.BolaTracers, callback = function(v) CFG.BolaTracers = v end })
combatTab:CreateToggle({ name = "Hitmarkers", value = CFG.Hitmarkers, callback = function(v) CFG.Hitmarkers = v end })
combatTab:CreateToggle({ name = "Hitmarker Sound", value = CFG.HitmarkerSound, callback = function(v) CFG.HitmarkerSound = v end })
combatTab:CreateDivider({ text = "Creatures: Stats + Auto Tame" })
combatTab:CreateToggle({ name = "Show Dino HP Stats", value = CFG.CreatureStats, callback = function(v) CFG.CreatureStats = v end })
combatTab:CreateToggle({ name = "Creature HUD Card", value = CFG.CreatureHud, callback = function(v) CFG.CreatureHud = v end })
combatTab:CreateToggle({ name = "HUD Card FOV-Aware (only in aim circle)", value = CFG.CreatureHudFov, callback = function(v) CFG.CreatureHudFov = v end })
combatTab:CreateDivider({ text = "Awareness" })
combatTab:CreateToggle({ name = "Aim Indicators (player aiming at you)", value = CFG.AimIndicators, callback = function(v) CFG.AimIndicators = v end })
combatTab:CreateToggle({ name = "Chase Indicators (dino hunting you)", value = CFG.ChaseIndicators, callback = function(v) CFG.ChaseIndicators = v end })
combatTab:CreateSlider({ name = "Indicator Range", range = { 50, 800 }, increment = 10, value = CFG.IndicatorDist, suffix = "m", callback = function(v) CFG.IndicatorDist = v end })
combatTab:CreateToggle({ name = "Auto Tame (tranq > claim > feed)", value = CFG.AutoTame, callback = function(v) CFG.AutoTame = v end })
combatTab:CreateToggle({ name = "Auto Deposit Best Food", value = CFG.AutoDepositFood, callback = function(v) CFG.AutoDepositFood = v end })
combatTab:CreateSlider({ name = "Tame Range", range = { 20, 400 }, increment = 10, value = CFG.TameRange, suffix = "m", callback = function(v) CFG.TameRange = v end })
combatTab:CreateKeybind({
	name = "Toggle Silent Aim Key",
	value = Enum.KeyCode.RightBracket,
	callback = function()
		PSA_CFG.Enabled = not PSA_CFG.Enabled
		notify("Silent Aim", PSA_CFG.Enabled and "Enabled" or "Disabled")
	end,
})

combatTab:CreateDivider({ text = "Melee Aura (Strike)" })
combatTab:CreateToggle({ name = "Melee Aura", value = CFG.MeleeAura, callback = function(v) CFG.MeleeAura = v end })
combatTab:CreateDropdown({ name = "Melee Targets", options = { "Creatures", "Players", "Both" }, value = CFG.MeleeTargetMode, callback = function(v) CFG.MeleeTargetMode = v end })
combatTab:CreateSlider({ name = "Melee Range", range = { 6, 25 }, increment = 1, value = CFG.MeleeRange, suffix = "m", callback = function(v) CFG.MeleeRange = v end })

-- Tab 3: Farm & Loot
local farmTab = window:CreateTab({ name = "Farm & Loot" })
farmTab:CreateDivider({ text = "Auto Harvest" })
farmTab:CreateToggle({ name = "Auto Harvest Nodes", value = CFG.AutoHarvest, callback = function(v) CFG.AutoHarvest = v end })
farmTab:CreateSlider({ name = "Harvest Speed", range = { 0.05, 0.5 }, increment = 0.01, value = CFG.HarvestGap, suffix = "s", callback = function(v) CFG.HarvestGap = v end })
farmTab:CreateDropdown({ name = "Node Filter", options = { "All", "Pickables Only", "Trees & Rocks", "Rare Ores" }, value = CFG.HarvestMode, callback = function(v) CFG.HarvestMode = v end })
farmTab:CreateSlider({ name = "Harvest Range", range = { 8, 30 }, increment = 1, value = CFG.HarvestRange, suffix = "m", callback = function(v) CFG.HarvestRange = v end })

farmTab:CreateDivider({ text = "Loot & Pickups" })
farmTab:CreateToggle({ name = "Auto Pickup Eggs / Nearby", value = CFG.AutoPickup, callback = function(v) CFG.AutoPickup = v end })
farmTab:CreateSlider({ name = "Pickup Speed", range = { 0.06, 0.6 }, increment = 0.01, value = CFG.PickupGap, suffix = "s", callback = function(v) CFG.PickupGap = v end })
farmTab:CreateButton({
	name = "Pick Up Nearest Egg",
	callback = function()
		local root = getRoot()
		local eggs = workspace:FindFirstChild("BadWaveEggs")
		if not root or not eggs then
			notify("Loot", "No eggs folder or character")
			return
		end
		local bestId: number? = nil
		local bestDist = 40
		for _, e in ipairs(eggs:GetChildren()) do
			local eid = tonumber(e:GetAttribute("EggId"))
			local p = getPos(e)
			if eid and p then
				local d = (p - root.Position).Magnitude
				if d < bestDist then
					bestDist = d
					bestId = eid
				end
			end
		end
		if bestId then
			RemoteEggAction:FireServer("pickup", bestId, "")
			notify("Loot", "Tried picking egg #" .. tostring(bestId))
		else
			notify("Loot", "No egg within 40m")
		end
	end,
})

-- Tab 4: Player Exploits
local playerTab = window:CreateTab({ name = "Player Exploits" })
playerTab:CreateDivider({ text = "Inventory / Survival" })
playerTab:CreateButton({
	name = "Grab All From External Container",
	callback = function()
		pcall(function() RemoteTransferAll:FireServer("ext", "inv") end)
		notify("Player", "Transfer ext -> inv sent")
	end,
})
playerTab:CreateButton({
	name = "Dump Inventory To External",
	callback = function()
		pcall(function() RemoteTransferAll:FireServer("inv", "ext") end)
		notify("Player", "Transfer inv -> ext sent")
	end,
})
playerTab:CreateButton({
	name = "Repair Held Item",
	callback = function()
		local slot = tonumber(LP:GetAttribute("EquippedSlot")) or 1
		pcall(function() RemoteRepairItem:FireServer("inv", slot) end)
		notify("Player", "Repair sent for slot " .. tostring(slot))
	end,
})
playerTab:CreateButton({
	name = "Repair Every Slot",
	callback = function()
		local sent = 0
		for slot = 1, 24 do
			pcall(function() RemoteRepairItem:FireServer("inv", slot) end)
			sent += 1
		end
		notify("Player", "Repair sweep sent for " .. sent .. " slots")
	end,
})
playerTab:CreateDivider({ text = "World Actions" })
playerTab:CreateButton({
	name = "Pick Up All Nearby",
	callback = function()
		pcall(function() RemotePickUpAll:FireServer() end)
		notify("Player", "PickUpAllNearby sent")
	end,
})
playerTab:CreateButton({
	name = "Sprint On",
	callback = function() pcall(function() RemoteSetSprint:FireServer(true) end) notify("Player", "Sprint on") end,
})
playerTab:CreateButton({
	name = "Sprint Off",
	callback = function() pcall(function() RemoteSetSprint:FireServer(false) end) notify("Player", "Sprint off") end,
})
playerTab:CreateButton({
	name = "Teleport To Nearest Crate",
	callback = function()
		local root = getRoot()
		local conts = workspace:FindFirstChild("BadWaveContainers")
		if not root or not conts then notify("Player", "No containers") return end
		local best, bestD = nil, math.huge
		for _, ct in ipairs(conts:GetChildren()) do
			local n = string.lower(ct.Name)
			if string.find(n, "storage", 1, true) or string.find(n, "crate", 1, true) or string.find(n, "box", 1, true) then
				local p = getPos(ct)
				if p then
					local d = (p - root.Position).Magnitude
					if d < bestD then bestD = d best = p end
				end
			end
		end
		if best then
			pcall(function() root.CFrame = CFrame.new(best + Vector3.new(0, 4, 0)) end)
			notify("Player", string.format("Teleported to crate %.0fm away", bestD))
		else
			notify("Player", "No crate found")
		end
	end,
})
playerTab:CreateButton({
	name = "Teleport To Nearest Cave",
	callback = function()
		local root = getRoot()
		local caves = workspace:FindFirstChild("BadWaveCaves")
		if not root or not caves then notify("Player", "No caves") return end
		local best, bestName, bestD = nil, "", math.huge
		for _, cv in ipairs(caves:GetChildren()) do
			local p = getPos(cv)
			if p then
				local d = (p - root.Position).Magnitude
				if d < bestD then bestD = d bestName = cv.Name best = p end
			end
		end
		if best then
			pcall(function() root.CFrame = CFrame.new(best + Vector3.new(0, 6, 0)) end)
			notify("Player", string.format("%s (%.0fm)", bestName, bestD))
		else
			notify("Player", "No cave found")
		end
	end,
})
playerTab:CreateDivider({ text = "Read-Only Inspect" })
playerTab:CreateButton({
	name = "List Worn Armor",
	callback = function()
		local ch = LP.Character
		local arm = ch and ch:FindFirstChild("BW_Armor")
		if not arm then notify("Armor", "no BW_Armor folder") return end
		local names = {}
		for _, c in ipairs(arm:GetChildren()) do names[#names + 1] = prettyItem(c.Name) end
		notify("Armor", #names > 0 and table.concat(names, ", ") or "nothing equipped")
	end,
})

-- Tab 5: Movement & QoL
local moveTab = window:CreateTab({ name = "Movement & QoL" })
moveTab:CreateDivider({ text = "Character (Safe - No BodyMovers)" })
moveTab:CreateToggle({
	name = "WalkSpeed Override",
	value = CFG.SpeedEnabled,
	callback = function(v)
		CFG.SpeedEnabled = v
		if not v then
			local ch = LP.Character
			local h = ch and ch:FindFirstChildOfClass("Humanoid")
			if h then
				h.WalkSpeed = ORIG_HUM.WalkSpeed
			end
		end
	end,
})
moveTab:CreateSlider({ name = "WalkSpeed", range = { 12, 60 }, increment = 1, value = CFG.WalkSpeed, callback = function(v) CFG.WalkSpeed = v end })
moveTab:CreateDivider({ text = "Adaptive Speed (level / weight / posture)" })
moveTab:CreateToggle({ name = "Auto Adaptive Speed", value = CFG.AutoSpeed, callback = function(v) CFG.AutoSpeed = v end })
moveTab:CreateToggle({ name = "Bypass Snapbacks", value = CFG.AntiSnapback, callback = function(v) CFG.AntiSnapback = v end })
moveTab:CreateSlider({ name = "Speed Boost", range = { 1, 2.5 }, increment = 0.05, value = CFG.SpeedBoost, suffix = "x", callback = function(v) CFG.SpeedBoost = v end })
moveTab:CreateSlider({ name = "Level Gain", range = { 0, 0.1 }, increment = 0.005, value = CFG.SpeedLevelGain, callback = function(v) CFG.SpeedLevelGain = v end })
moveTab:CreateSlider({ name = "Weight Ref", range = { 40, 400 }, increment = 10, value = CFG.SpeedWeightRef, callback = function(v) CFG.SpeedWeightRef = v end })
moveTab:CreateSlider({ name = "Weight Drag", range = { 0, 1 }, increment = 0.05, value = CFG.SpeedWeightDrag, callback = function(v) CFG.SpeedWeightDrag = v end })
moveTab:CreateSlider({ name = "Ramp Rate", range = { 10, 200 }, increment = 5, value = CFG.SpeedRamp, callback = function(v) CFG.SpeedRamp = v end })
moveTab:CreateToggle({
	name = "JumpPower Override",
	value = CFG.JumpEnabled,
	callback = function(v)
		CFG.JumpEnabled = v
		if not v then
			local ch = LP.Character
			local h = ch and ch:FindFirstChildOfClass("Humanoid")
			if h then
				h.JumpPower = ORIG_HUM.JumpPower
			end
		end
	end,
})
moveTab:CreateSlider({ name = "JumpPower", range = { 50, 140 }, increment = 2, value = CFG.JumpPower, callback = function(v) CFG.JumpPower = v end })
moveTab:CreateToggle({ name = "Infinite Jump", value = CFG.InfJump, callback = function(v) CFG.InfJump = v end })
moveTab:CreateToggle({ name = "Auto Sprint", value = CFG.AutoSprint, callback = function(v) CFG.AutoSprint = v end })

moveTab:CreateDivider({ text = "Environment & Survival" })
moveTab:CreateToggle({
	name = "FullBright & No Fog",
	value = CFG.FullBright,
	callback = function(v)
		CFG.FullBright = v
		applyLighting()
	end,
})
moveTab:CreateToggle({
	name = "No Fog (separate)",
	value = CFG.NoFog,
	callback = function(v)
		CFG.NoFog = v
		applyLighting()
	end,
})
moveTab:CreateToggle({ name = "Auto Drink (when Water < 60)", value = CFG.AutoDrink, callback = function(v) CFG.AutoDrink = v end })
moveTab:CreateButton({
	name = "Drink Now",
	callback = function()
		RemoteDrink:FireServer()
		notify("Survival", "Fired Drink remote")
	end,
})
moveTab:CreateDivider({ text = "Protection" })
moveTab:CreateToggle({ name = "Anti Blinded (sand / spit / venom)", value = CFG.AntiBlinded, callback = function(v) CFG.AntiBlinded = v end })
moveTab:CreateToggle({ name = "Anti Slowed", value = CFG.AntiSlow, callback = function(v) CFG.AntiSlow = v end })
moveTab:CreateToggle({ name = "Anti Knockback", value = CFG.AntiKnockback, callback = function(v) CFG.AntiKnockback = v end })
moveTab:CreateSlider({ name = "Knockback Threshold", range = { 20, 150 }, increment = 5, value = CFG.KnockbackLimit, callback = function(v) CFG.KnockbackLimit = v end })
moveTab:CreateDivider({ text = "Camera" })
moveTab:CreateToggle({ name = "Freecam (WASD + mouse)", value = CFG.Freecam, callback = function(v) CFG.Freecam = v end })
moveTab:CreateSlider({ name = "Freecam Speed", range = { 20, 200 }, increment = 5, value = CFG.FreecamSpeed, callback = function(v) CFG.FreecamSpeed = v end })

-- Tab 5: Raid & Base
local raidTab = window:CreateTab({ name = "Raid & Base" })
raidTab:CreateDivider({ text = "Structure ESP" })
raidTab:CreateToggle({ name = "Structure ESP", value = CFG.StructEsp, callback = function(v) CFG.StructEsp = v end })
raidTab:CreateSlider({ name = "Structure Max Dist", range = { 50, 1500 }, increment = 50, value = CFG.StructMaxDist, suffix = "m", callback = function(v) CFG.StructMaxDist = v end })
raidTab:CreateToggle({ name = "Hide Own Structures", value = CFG.StructHideMine, callback = function(v) CFG.StructHideMine = v end })
raidTab:CreateDropdown({ name = "Tier Filter", options = { "All", "Thatch/Wood", "Stone+", "Metal/Tek" }, value = CFG.StructTier, callback = function(v) CFG.StructTier = v end })

raidTab:CreateDivider({ text = "Actions" })
raidTab:CreateButton({
	name = "Scan Nearby Bases",
	callback = function()
		local root = getRoot()
		local stRoot = workspace:FindFirstChild("BadWaveStructures")
		if not root or not stRoot then
			notify("Raid", "No structures found")
			return
		end
		local byOwner: { [string]: number } = {}
		local total = 0
		for _, reg in ipairs(stRoot:GetChildren()) do
			for _, st in ipairs(reg:GetChildren()) do
				if st:GetAttribute("Uid") then
					local p = getPos(st)
					if p and (p - root.Position).Magnitude <= CFG.StructMaxDist then
						local o = tostring(st:GetAttribute("OwnerName") or st:GetAttribute("Owner") or "unknown")
						byOwner[o] = (byOwner[o] or 0) + 1
						total += 1
					end
				end
			end
		end
		local parts: { string } = {}
		for o, cnt in pairs(byOwner) do
			table.insert(parts, string.format("%s:%d", o, cnt))
		end
		notify("Nearby Bases (" .. tostring(total) .. ")", if #parts > 0 then table.concat(parts, ", ") else "None in range")
	end,
})
raidTab:CreateButton({
	name = "Detonate C4",
	callback = function()
		RemoteDetonate:FireServer()
		notify("Raid", "Detonate fired")
	end,
})

-- Tab 6: Settings
local setTab = window:CreateTab({ name = "Settings" })
setTab:CreateText({ name = "Safety Note", text = "ESP uses Drawing (0 PlayerGui instances). Movement avoids legacy BodyMovers monitored by GuiSentinel." })
setTab:CreateButton({
	name = "Show Live Stats",
	callback = function()
		notify("Stats", string.format("Shots:%d | Melee:%d | Harvests:%d | CachedESP:%d", STATS.redirectedShots, STATS.meleeHits, STATS.harvests, #cachedEntities))
	end,
})
setTab:CreateButton({ name = "Unload Suite", callback = unload })

end -- UI do-block

-- Connections
installHooks()

connectSignal(UserInputService.JumpRequest, function()
	if not isAlive() or not CFG.InfJump then
		return
	end
	local ch = LP.Character
	local h = ch and ch:FindFirstChildOfClass("Humanoid")
	if h then
		h:ChangeState(Enum.HumanoidStateType.Jumping)
	end
end)

local function updateTracers(cam: Camera)
	local now = os.clock()
	for i = #tracerActive, 1, -1 do
		local tr = tracerActive[i]
		local life = tracerLife[tr.kind] or 0.12
		if now - tr.born > life then
			table.remove(tracerActive, i)
		end
	end
	local style = CFG.TracerStyle
	-- hide all line slots; each frame redraws only the live ones
	for i = 1, TR.n do
		local l = tracerPool[i]
		if l then l.Visible = false end
	end
	if style == "Beam" then
		local bi = 0
		for _, tr in ipairs(tracerActive) do
			bi = bi + 1
			local slot = TR.beams[bi]
			if slot then
				local life = tracerLife[tr.kind] or 0.12
				local age = math.clamp((now - tr.born) / math.max(life, 0.001), 0, 1)
				slot.p0.CFrame = CFrame.new(tr.from)
				slot.p1.CFrame = CFrame.new(tr.to)
				slot.beam.Color = ColorSequence.new(tracerColors[tr.kind] or tracerColors.arrow)
				slot.beam.Transparency = NumberSequence.new(age)
				slot.beam.Enabled = true
			end
		end
		for i = bi + 1, TR.bp do
			local slot = TR.beams[i]
			if slot then slot.beam.Enabled = false end
		end
		return
	end
	local li = 0
	for _, tr in ipairs(tracerActive) do
		local life = tracerLife[tr.kind] or 0.12
		local age = math.clamp((now - tr.born) / math.max(life, 0.001), 0, 1)
		local col = tracerColors[tr.kind] or tracerColors.arrow
		local a, onA = cam:WorldToViewportPoint(tr.from)
		local b, onB = cam:WorldToViewportPoint(tr.to)
		if onA and onB and a.Z > 0 and b.Z > 0 then
			if style == "Lightning" then
				local K = 6
				local prev = Vector2.new(a.X, a.Y)
				for s = 1, K do
					local t = s / K
					local wp = tr.from:Lerp(tr.to, t)
					local j = (1 - math.abs(2 * t - 1)) * 1.3
					wp = wp + Vector3.new(math.random() - 0.5, math.random() - 0.5, math.random() - 0.5) * j
					local sp, onS = cam:WorldToViewportPoint(wp)
					if onS and sp.Z > 0 and li < TR.n then
						li = li + 1
						local l = tracerPool[li]
						if l then
							l.From = prev
							l.To = Vector2.new(sp.X, sp.Y)
							l.Color = col
							l.Thickness = 1.3
							l.Transparency = age
							l.Visible = true
						end
						prev = Vector2.new(sp.X, sp.Y)
					end
				end
			elseif li < TR.n then
				li = li + 1
				local l = tracerPool[li]
				if l then
					l.From = Vector2.new(a.X, a.Y)
					l.To = Vector2.new(b.X, b.Y)
					l.Color = col
					l.Thickness = tr.kind == "bola" and 2.4 or 1.6
					l.Transparency = age
					l.Visible = true
				end
			end
		end
	end
	for _, slot in pairs(TR.beams) do
		if slot then slot.beam.Enabled = false end
	end
end

local lastHudAt = 0
local hudTextCache: { string } = {}
local hudPosCache: Vector2? = nil
local hudModelRef: Model? = nil

local function hideHud()
	if hudBg then hudBg.Visible = false end
	if hudBorder then hudBorder.Visible = false end
	for _, t in ipairs(hudLines) do
		if t then t.Visible = false end
	end
	table.clear(hudTextCache)
	hudPosCache = nil
	hudModelRef = nil
	lastHudAt = 0
end

local function attrOf(m: Model, names: { string }): any
	for _, n in ipairs(names) do
		local v = m:GetAttribute(n)
		if v ~= nil then
			return v
		end
	end
	return nil
end

local function titleCase(s: string): string
	return (s:gsub("^%l", string.upper))
end

local function updateCreatureHud(cam: Camera, vp: Vector2)
	if not CFG.CreatureHud then
		hideHud()
		return
	end
	local m = currentTarget and currentTarget.model
	if not m or not m:IsA("Model") or type(m:GetAttribute("CreatureId")) ~= "number" then
		hideHud()
		return
	end
	local point = currentTarget.point or currentTarget.part.Position
	local sp, onScreen = cam:WorldToViewportPoint(point)
	if not onScreen or sp.Z <= 0 then
		hideHud()
		return
	end
	-- FOV aware: the card is part of the aim overlay, so it only exists while the creature is
	-- inside the circle the shot engine is actually willing to redirect toward.
	if CFG.CreatureHudFov then
		local centre2 = aimPoint(vp)
		if (Vector2.new(sp.X, sp.Y) - centre2).Magnitude > PSA_CFG.FOVPixels then
			hideHud()
			return
		end
	end

	local now = os.clock()
	local modelChanged = hudModelRef ~= m
	if not modelChanged and now - lastHudAt < 0.2 then
		return
	end
	lastHudAt = now
	hudModelRef = m

	local species = titleCase(tostring(m:GetAttribute("Species") or m.Name))
	local lvl = tonumber(m:GetAttribute("Level") or 1) or 1
	local state = tostring(m:GetAttribute("State") or "")
	local owner = tostring(m:GetAttribute("Owner") or "w")
	local tameId = tonumber(m:GetAttribute("TameId") or 0) or 0
	local torpor = tonumber(m:GetAttribute("Torpor") or 0) or 0
	local maxTorpor = tonumber(m:GetAttribute("MaxTorpor") or 0) or 0
	local cid = tonumber(m:GetAttribute("CreatureId") or 0) or 0
	local hpRow = STATS.creatureHealth[cid]
	local hpText = "HP ?/?"
	if hpRow then
		hpText = string.format("HP %d/%d", math.floor(hpRow[1]), math.floor(hpRow[2]))
	end
	local followName = tostring(attrOf(m, { "FollowingName", "FollowName", "Following" }) or "")
	local followLvl = tostring(attrOf(m, { "FollowingLevel", "FollowLevel" }) or "")
	local status = {}
	if attrOf(m, { "Saddled" }) == true then status[#status+1] = "[SADDLE]" end
	if attrOf(m, { "MateBoosted" }) == true then status[#status+1] = "[MATE]" end
	if attrOf(m, { "ReadyToMate", "CanMate" }) == true then status[#status+1] = "[READY]" end
	if m:GetAttribute("Baby") == true then status[#status+1] = "[BABY]" end
	if state == "Unconscious" then status[#status+1] = "[KO]" end
	if owner ~= "w" then status[#status+1] = "[TAMED]" end
	local root = getRoot()
	local dist = root and math.floor((point - root.Position).Magnitude) or 0

	local lines = {
		string.format("%s  Lv %d", species, lvl),
		if tameId > 0 then string.format("Tamed by %s (T%d)", owner, tameId) else "Wild creature",
		string.format("%s  TOR %.0f/%.0f", hpText, torpor, maxTorpor),
		if followName ~= "" then string.format("Following: %s (Lv %s)", followName, followLvl) else "State: " .. state,
		table.concat(status, " "),
		string.format("[%dm]", dist),
	}
	local w = 300
	local h = 10 + #lines * 20
	local x = math.clamp(sp.X + 20, 6, math.max(6, vp.X - w - 6))
	local y = math.clamp(sp.Y - h - 10, 6, math.max(6, vp.Y - h - 6))
	local pos = Vector2.new(x, y)
	if hudBg then
		if not hudPosCache or (pos - hudPosCache).Magnitude > 1.5 then
			hudBg.Position = pos
			hudBg.Size = Vector2.new(w, h)
			if hudBorder then
				hudBorder.Position = pos
				hudBorder.Size = Vector2.new(w, h)
			end
			for i, t in ipairs(hudLines) do
				if t then
					t.Position = Vector2.new(x + w * 0.5, y + 10 + (i - 1) * 20)
				end
			end
			hudPosCache = pos
		end
		hudBg.Visible = true
	end
	if hudBorder then
		hudBorder.Visible = true
	end
	for i, t in ipairs(hudLines) do
		if t then
			local s = lines[i]
			if s then
				t.Size = if i == 1 then 17 else 13
				t.Color = if i == 1 then Color3.fromRGB(255, 255, 255) else Color3.fromRGB(220, 232, 232)
				if hudTextCache[i] ~= s then
					t.Text = s
					hudTextCache[i] = s
				end
				t.Visible = true
			else
				t.Visible = false
			end
		end
	end
end
-- RenderStepped: project cached ESP & aim visuals
connectSignal(RunService.RenderStepped, function()
	if not isAlive() or CFG.PerformanceMode then
		hideAllDrawings()
		return
	end
	local cam = workspace.CurrentCamera
	if not cam then
		return
	end
	local vp = cam.ViewportSize
	local center = Vector2.new(vp.X * 0.5, vp.Y * 0.5)

	-- PSA draws the one FOV circle, the one target dot and the one snapline. This layer only
	-- mirrors its lock for the HUD/triggerbot, so a second line can never appear on screen.
	local psState = getgenv().PSA and getgenv().PSA.state
	local psTarget = psState and psState.target
	if psTarget and psTarget.part and psTarget.part.Parent then
		currentTarget = { model = psTarget.model, part = psTarget.part, point = aimPosition(psTarget), screen = psTarget.screen, dist = psTarget.dist }
	else
		currentTarget = nil
	end

	if not CFG.PerformanceMode then
		updateCreatureHud(cam, vp)
		updateTracers(cam)
	end

	-- Pooled ESP projection at 20 Hz; fully skipped in performance mode
	espFrame += 1
	if not CFG.PerformanceMode and espFrame % 3 == 0 then
	local used = 0
	if CFG.EspEnabled then
		for i = 1, math.min(#cachedEntities, ESP_POOL_SIZE) do
			local ent = cachedEntities[i]
			local inst = ent.inst
			-- Validate every frame against the live instance. A player who left, a character that
			-- respawned, or a dino that died/despawned must drop its box on the next projection
			-- instead of hanging in space until the next timer scan.
			local live: Vector3? = nil
			if inst and inst.Parent then
				if ent.kind == "player" then
					local plr = Players:FindFirstChild(inst.Name)
					if plr and plr.Character == inst then
						local hum = inst:FindFirstChildOfClass("Humanoid")
						if not hum or hum.Health > 0 then
							local head = inst:FindFirstChild("Head")
							live = (head and head:IsA("BasePart") and head.Position) or getPos(inst)
						end
					end
				elseif ent.kind == "creature" then
					if inst:GetAttribute("State") ~= "Dead" then
						live = aimPointOf(inst) or getPos(inst)
					end
				else
					live = getPos(inst)
				end
			end
			if not live then
				continue
			end
			ent.pos = live
			local sp, onScreen = cam:WorldToViewportPoint(live)
			if onScreen and sp.Z > 0 then
				used += 1
				local slot = espPool[used]
				if slot.text then
					if CFG.EspInfo then
						slot.text.Text = ent.label
						slot.text.Position = Vector2.new(sp.X, sp.Y - 18)
						slot.text.Color = ent.color
						slot.text.Visible = true
					else
						slot.text.Visible = false
					end
				end
				if slot.box then
					if (if ent.wantBox == nil then CFG.EspBoxes else ent.wantBox) and ent.isBoxed then
						local sz = math.clamp(1600 / math.max(sp.Z, 1), 12, 90)
						slot.box.Size = Vector2.new(sz * 0.7, sz)
						slot.box.Position = Vector2.new(sp.X - sz * 0.35, sp.Y - sz * 0.5)
						slot.box.Color = ent.color
						slot.box.Visible = true
					else
						slot.box.Visible = false
					end
				end
				if slot.tracer then
					if (if ent.wantTracer == nil then CFG.EspTracers else ent.wantTracer) then
						slot.tracer.From = Vector2.new(vp.X * 0.5, vp.Y)
						slot.tracer.To = Vector2.new(sp.X, sp.Y)
						slot.tracer.Color = ent.color
						slot.tracer.Visible = true
					else
						slot.tracer.Visible = false
					end
				end
			end
		end
	end
	for i = used + 1, ESP_POOL_SIZE do
		local slot = espPool[i]
		if slot.text then
			slot.text.Visible = false
		end
		if slot.box then
			slot.box.Visible = false
		end
		if slot.tracer then
			slot.tracer.Visible = false
		end
	end

	-- Project pooled Structure ESP
	local sUsed = 0
	if CFG.StructEsp then
		for i = 1, math.min(#cachedStructs, STRUCT_POOL_SIZE) do
			local st = cachedStructs[i]
			local sp, onScreen = cam:WorldToViewportPoint(st.pos)
			if onScreen and sp.Z > 0 then
				sUsed += 1
				local t = structPool[sUsed]
				if t then
					t.Text = string.format("%s [%dm]", st.label, math.floor(st.dist))
					t.Position = Vector2.new(sp.X, sp.Y)
					t.Color = st.color
					t.Visible = true
				end
			end
		end
	end
	for i = sUsed + 1, STRUCT_POOL_SIZE do
		if structPool[i] then
			structPool[i].Visible = false
		end
	end
	end
end)

-- Heartbeat: apply movement overrides & throttled background scanners
local lastEspScan = 0
local lastLightAt = 0
local lastHarvestAt = 0
local lastMeleeAt = 0
local lastAuraAt = 0
local lastPickupAt = 0
local lastDrinkAt = 0
local lastSprintAt = 0
local lastTameAt = 0
local lastClaimId: number? = nil
local lastFeedAt = 0
local feedOptionIdx = 1
local activeTameId: number? = nil
local nodeCache: { { id: number, type: string, pos: Vector3, pick: boolean } } = {}
local lastNodeScan = 0
local dropCache: { { inst: Instance, id: number?, item: any, pos: Vector3 } } = {}
local lastDropScan = 0
local pickupShape = 0

local function refreshNodeCache(now: number)
	if now - lastNodeScan < 0.8 then
		return
	end
	lastNodeScan = now
	table.clear(nodeCache)
	local rn = workspace:FindFirstChild("ResourceNodes")
	if not rn then
		return
	end
	for _, d in ipairs(rn:GetDescendants()) do
		if d:IsA("Model") and d:GetAttribute("Alive") ~= false then
			local id = tonumber(d:GetAttribute("NodeId"))
			local nt = tostring(d:GetAttribute("NodeType") or "")
			local p = getPos(d)
			if id and nt ~= "" and p then
				nodeCache[#nodeCache + 1] = { id = id, type = nt, pos = p, pick = PICK_TYPES[nt] == true }
			end
		end
	end
end

local function refreshDropCache(now: number)
	if now - lastDropScan < 0.5 then
		return
	end
	lastDropScan = now
	table.clear(dropCache)
	local roots: { Instance } = { workspace }
	for _, name in ipairs({ "BadWaveDrops", "WorldLoot", "SupplyDrops", "BadWaveContainers" }) do
		local f = workspace:FindFirstChild(name)
		if f then
			roots[#roots + 1] = f
		end
	end
	for _, root in ipairs(roots) do
		for _, o in ipairs(root:GetChildren()) do
			if o ~= LP.Character and not o:IsA("Folder") then
				local item = o:GetAttribute("Item") or o:GetAttribute("ItemId")
				local id = tonumber(o:GetAttribute("DropId") or o:GetAttribute("PickupId"))
				local p = getPos(o)
				if p and (type(item) == "string" or id) then
					dropCache[#dropCache + 1] = { inst = o, id = id, item = item, pos = p }
				end
			end
		end
	end
end

local function findCreatureForTame(myPos: Vector3): Model?
	local folder = workspace:FindFirstChild("BadWaveCreatures")
	if not folder then
		return nil
	end
	local best: Model? = nil
	local bestDist = CFG.TameRange
	for _, cr in ipairs(folder:GetChildren()) do
		if cr:IsA("Model") and tostring(cr:GetAttribute("State") or "") ~= "Dead" then
			local cid = tonumber(cr:GetAttribute("CreatureId"))
			local p = getPos(cr)
			if p and cid then
				local d = (p - myPos).Magnitude
				-- stick to the creature already being knocked out so torpor accumulates
				if activeTameId == cid then
					d -= CFG.TameRange
				end
				if d < bestDist then
					bestDist = d
					best = cr
				end
			end
		end
	end
	return best
end

local function feedArgFor(model: Model): string
	local species = tostring(model:GetAttribute("Species") or "")
	local ok, list = pcall(function()
		return require(ReplicatedStorage.BadWave.Shared.TameFeedRules).options(species)
	end)
	if ok and type(list) == "table" and #list > 0 then
		feedOptionIdx = ((feedOptionIdx - 1) % #list) + 1
		local opt = list[feedOptionIdx]
		if type(opt) == "table" and type(opt.arg) == "string" then
			return opt.arg
		end
	end
	return "auto"
end

local depositShape = 0
local lastDepositAt = 0
local foodCache: { [string]: string } = {}
local slotCacheAt = 0
local slotCacheItem = ""
local slotCacheSlot: number? = nil

-- highest-value food the species actually accepts, from the game's own feed rules
local function bestFoodFor(model: Model): string
	local species = tostring(model:GetAttribute("Species") or "")
	if foodCache[species] then
		return foodCache[species]
	end
	local ok, item = pcall(function()
		local shared = ReplicatedStorage.BadWave.Shared
		local defs = require(shared.CreatureDefs)
		local rules = require(shared.TameFeedRules)
		local def = if type(defs.get) == "function" then defs.get(species) else nil
		if not def then
			return nil
		end
		local best: any = nil
		for _, f in ipairs(rules.foods(def) or {}) do
			if type(f) == "table" and type(f.item) == "string" then
				if not best or (tonumber(f.food) or 0) > (tonumber(best.food) or 0) then
					best = f
				end
			end
		end
		return best and best.item or nil
	end)
	if ok and type(item) == "string" then
		foodCache[species] = item
		return item
	end
	foodCache[species] = "auto"
	return "auto"
end

-- find the item's slot in the player's inventory snapshot
local function slotForItem(item: string): number?
	local now = os.clock()
	if item == slotCacheItem and now - slotCacheAt < 0.5 then
		return slotCacheSlot
	end
	slotCacheItem = item
	slotCacheAt = now
	local ok, snap = pcall(function()
		return require(ReplicatedStorage.BadWave.Client.InventoryUI).snapshot()
	end)
	if not ok or type(snap) ~= "table" or type(snap.c) ~= "table" then
		return nil
	end
	local function scan(t: any, depth: number): number?
		if type(t) ~= "table" or depth > 3 then
			return nil
		end
		if t.i == item and type(t.s) == "number" then
			return t.s
		end
		for _, v in pairs(t) do
			local found = scan(v, depth + 1)
			if found then
				return found
			end
		end
		return nil
	end
	slotCacheSlot = scan(snap.c, 0)
	return slotCacheSlot
end

local bowSlotCache: number? = nil
local bowSlotAt = 0
local function bowSlotFor(): number?
	if bowSlotCache and os.clock() - bowSlotAt < 1 then
		return bowSlotCache
	end
	bowSlotAt = os.clock()
	bowSlotCache = nil
	local ok, snap = pcall(function()
		return require(ReplicatedStorage.BadWave.Client.InventoryUI).snapshot()
	end)
	if not ok or type(snap) ~= "table" then
		return nil
	end
	local function scan(t: any, depth: number): number?
		if type(t) ~= "table" or depth > 3 then
			return nil
		end
		if type(t.i) == "string" and type(t.s) == "number" and
			(t.i:find("bow") or t.i:find("crossbow")) then
			return t.s
		end
		for _, v in pairs(t) do
			local f = scan(v, depth + 1)
			if f then
				return f
			end
		end
		return nil
	end
	bowSlotCache = scan(snap.c or snap, 0)
	return bowSlotCache
end

-- deposit the best food straight into the tame container; rotate arg shapes until one lands
local function depositBestFood(model: Model, item: string, now: number): boolean
	if now - lastDepositAt < 0.18 then
		return false
	end
	lastDepositAt = now
	local box = tonumber(model:GetAttribute("TameContainerId"))
	if not box then
		return false
	end
	depositShape = (depositShape % 4) + 1
	local slot = slotForItem(item) or 1
	pcall(function()
		STATS.deposits += 1
		if depositShape == 1 and RemoteMoveItem then
			RemoteMoveItem:FireServer(-1, slot, box, 1, 1)
		elseif depositShape == 2 and RemoteMoveItem then
			RemoteMoveItem:FireServer(slot, box, 1)
		elseif depositShape == 3 and RemoteContainerAction then
			RemoteContainerAction:FireServer(box, "deposit", slot, 1)
		elseif RemoteContainerAction then
			RemoteContainerAction:FireServer(box, "deposit", item, 1)
		end
	end)
	return true
end

-- adaptive speed: base comes from the game's own config, then level/burden/posture scale it
local baseWalkSpeed = 16
pcall(function()
	local B = require(ReplicatedStorage.BadWave.Shared.Config.Balance)
	baseWalkSpeed = tonumber(B.Movement and B.Movement.WalkSpeed) or 16
end)
local curSpeed = baseWalkSpeed
local speedPenaltyUntil = 0
local lastRootPos: Vector3? = nil
local lastSpeedTick = os.clock()

local function speedStateOf(h: Humanoid): string
	if h.Crouching then
		return "crouch"
	end
	if h:GetAttribute("Sprinting") == true or LP:GetAttribute("Sprinting") == true then
		return "run"
	end
	return h.MoveDirection.Magnitude > 0.6 and "walk" or "idle"
end

local function updateAutoSpeed()
	local ch = LP.Character
	local h = ch and ch:FindFirstChildOfClass("Humanoid")
	local root = ch and ch:FindFirstChild("HumanoidRootPart")
	if not h or not root or not root:IsA("BasePart") then
		lastRootPos = nil
		return
	end
	local now = os.clock()
	local dt = math.clamp(now - lastSpeedTick, 0.001, 0.1)
	lastSpeedTick = now

	-- a snapback shows up as a position jump far larger than the speed we asked for
	if lastRootPos and not CFG.AntiSnapback then
		local jump = (root.Position - lastRootPos).Magnitude
		if jump > math.max(4, curSpeed * dt * 2.5) then
			speedPenaltyUntil = now + 0.7
			curSpeed = baseWalkSpeed
		end
	end
	lastRootPos = root.Position

	if now < speedPenaltyUntil then
		if h.WalkSpeed ~= baseWalkSpeed then
			h.WalkSpeed = baseWalkSpeed
		end
		return
	end

	local level = tonumber(LP:GetAttribute("Level") or ch:GetAttribute("Level")) or 1
	local weight = tonumber(LP:GetAttribute("Weight") or ch:GetAttribute("Weight") or LP:GetAttribute("InventoryWeight")) or 0
	local state = speedStateOf(h)
	local levelGain = math.clamp(1 + (level - 1) * CFG.SpeedLevelGain, 1, 3)
	local weightDrag = 1 / (1 + math.max(weight, 0) / CFG.SpeedWeightRef * CFG.SpeedWeightDrag)
	local stateMult = if state == "crouch" then CFG.SpeedCrouchMult
		elseif state == "run" then CFG.SpeedRunMult
		elseif state == "walk" then 1 else 0.9
	local boost = if state == "idle" then 1 else CFG.SpeedBoost
	local target = math.clamp(baseWalkSpeed * levelGain * weightDrag * stateMult * boost, 4, 220)
	local step = CFG.SpeedRamp * dt
	curSpeed += math.clamp(target - curSpeed, -step, step)
	if math.abs(h.WalkSpeed - curSpeed) > 0.05 then
		h.WalkSpeed = curSpeed
	end
end

connectSignal(RunService.PostSimulation, function()
	if not unloaded and CFG.AutoSpeed then
		pcall(updateAutoSpeed)
	end
end)

connectSignal(RunService.Heartbeat, function()
	if not isAlive() then
		return
	end
	local now = os.clock()

	-- Movement
	local ch = LP.Character
	local h = ch and ch:FindFirstChildOfClass("Humanoid")
	local root = ch and ch:FindFirstChild("HumanoidRootPart")
	if h then
		if CFG.SpeedEnabled and not CFG.AutoSpeed and h.WalkSpeed ~= CFG.WalkSpeed then
			h.WalkSpeed = CFG.WalkSpeed
		end
		if CFG.JumpEnabled and h.JumpPower ~= CFG.JumpPower then
			h.JumpPower = CFG.JumpPower
		end
		-- Anti-slow: the server applies slow by dropping WalkSpeed; restore the last speed the game
		-- let us keep and clear the matching debuff attributes. When a speed override is already
		-- running this is redundant but harmless.
		if CFG.AntiSlow then
			if not CFG.AutoSpeed and not CFG.SpeedEnabled then
				if h.WalkSpeed >= 1 then
					if h.WalkSpeed < STATS.goodSpeed - 0.75 then
						h.WalkSpeed = STATS.goodSpeed
					else
						STATS.goodSpeed = h.WalkSpeed
					end
				end
			end
			if h:GetAttribute("Slowed") ~= nil then pcall(function() h:SetAttribute("Slowed", nil) end) end
			if h:GetAttribute("Slow") ~= nil then pcall(function() h:SetAttribute("Slow", nil) end) end
		end
		if CFG.AutoSprint and h.MoveDirection.Magnitude > 0.1 and now - lastSprintAt >= 0.4 then
			lastSprintAt = now
			pcall(function()
				RemoteSetSprint:FireServer(true)
			end)
		end
	end
	-- Fall damage is computed from impact velocity server-side. Clamping the terminal fall speed
	-- is the only client-legal lever: it does not stop the game's own damage formula, but on a
	-- velocity-scaled one it keeps the impact under the threshold.
	if CFG.NoFallDamage and root and root:IsA("BasePart") then
		local v = root.AssemblyLinearVelocity
		if v.Y < -55 then
			root.AssemblyLinearVelocity = Vector3.new(v.X, -55, v.Z)
		end
	end

	-- ESP cache refresh (skipped in performance mode)
	if not CFG.PerformanceMode and now - lastEspScan >= CFG.EspRefresh then
		lastEspScan = now
		pcall(refreshEspCache)
	end

	if not root or not root:IsA("BasePart") then
		return
	end
	local myPos = root.Position

	-- Kill aura: fire the game's own weapon packet at the resolved head
	if CFG.KillAura and now - lastAuraAt >= CFG.AuraGap then
		lastAuraAt = now
		local t = currentTarget or findAimTarget()
		if t and t.part and t.part.Parent then
			local delta = (t.point or t.part.Position) - myPos
			local dir = delta.Magnitude > 0.01 and delta.Unit or Vector3.new(0, 0, -1)
			if dir.Magnitude <= CFG.AuraRange then
				local slot = tonumber(LP:GetAttribute("EquippedSlot")) or 1
				local shotId = math.floor(os.clock() * 1000000)
				local ts = workspace:GetServerTimeNow()
				pcall(function()
					-- Pick the remote the held weapon actually uses. A bow going out as FireGun is
					-- exactly the mismatch that spammed FireGun at 15/s from a bow slot.
					local rdef = heldRanged(slot)
					local heldBow = rdef and (rdef.speedMin or 0) > 0
					local useBow
					if CFG.AuraWeapon == "Bow" then
						useBow = true
					elseif CFG.AuraWeapon == "Gun" then
						useBow = false
					else
						useBow = heldBow == true
					end
					if useBow and RemoteFire then
						RemoteFire:FireServer(slot, 1, myPos.X, myPos.Y, myPos.Z,
							dir.X, dir.Y, dir.Z, 1, shotId, ts)
					elseif RemoteFireGun then
						RemoteFireGun:FireServer(slot, myPos.X, myPos.Y, myPos.Z,
							dir.X, dir.Y, dir.Z, true, shotId, ts)
					elseif RemoteFire then
						RemoteFire:FireServer(slot, 1, myPos.X, myPos.Y, myPos.Z,
							dir.X, dir.Y, dir.Z, 1, shotId, ts)
					end
				end)
				STATS.redirectedShots += 1
			end
		end
	end

	-- Bow rapid fire (standalone when kill aura is off)
	if CFG.BowRapidFire and not CFG.KillAura and RemoteFire and now - lastAuraAt >= CFG.AuraGap then
		lastAuraAt = now
		local t = currentTarget or findAimTarget()
		if t and t.part and t.part.Parent then
			local slot = bowSlotFor() or tonumber(LP:GetAttribute("EquippedSlot")) or 1
			local p = t.point or t.part.Position
			pcall(function()
				RemoteFire:FireServer(slot, 1, myPos.X, myPos.Y, myPos.Z,
					(p - myPos).Unit.X, (p - myPos).Unit.Y, (p - myPos).Unit.Z,
					1, math.floor(os.clock() * 1000000), workspace:GetServerTimeNow())
			end)
			STATS.redirectedShots += 1
		end
	end

	-- Auto tame: fire tranq darts until unconscious, then claim and feed
	if CFG.AutoTame and now - lastTameAt >= CFG.TameGap then
		lastTameAt = now
		local cr = findCreatureForTame(myPos)
		if cr then
			local cid = tonumber(cr:GetAttribute("CreatureId"))
			local state = tostring(cr:GetAttribute("State") or "")
			STATS.tameTargetId = cid or 0
			STATS.tameTargetState = state
			local part = getAimPart(cr)
			local aimPos = aimPointOf(cr) or (part and part.Position)
			if cid and aimPos then
				activeTameId = cid
				local tameTarget: AimTarget = {
					model = cr, part = part or cr, point = aimPos, label = "Tame", screen = Vector2.new(),
				}
				if state == "Unconscious" then
					local best = bestFoodFor(cr)
					if CFG.AutoDepositFood then
						depositBestFood(cr, best, now)
					end
					if lastClaimId ~= cid then
						lastClaimId = cid
						STATS.knockouts += 1
						if RemoteTameAction then
							pcall(function() RemoteTameAction:FireServer(cid, "claimTame", true) end)
							STATS.claims += 1
						end
					end
					if now - lastFeedAt >= 0.8 and RemoteTameAction then
						lastFeedAt = now
						pcall(function() RemoteTameAction:FireServer(cid, "feed", best) end)
						STATS.feeds += 1
					end
				elseif state ~= "Dead" and RemoteFire then
					local delta = aimPos - myPos
					if delta.Magnitude <= CFG.TameRange and delta.Magnitude > 0.05 then
						local dir = delta.Unit
						local slot = bowSlotFor() or tonumber(LP:GetAttribute("EquippedSlot")) or 1
						overrideTarget = tameTarget
						pcall(function()
							RemoteFire:FireServer(slot, 2, myPos.X, myPos.Y, myPos.Z,
								dir.X, dir.Y, dir.Z, 1,
								math.floor(os.clock() * 1000000), workspace:GetServerTimeNow())
						end)
						overrideTarget = nil
						STATS.tameShots += 1
					end
				end
			end
		end
	end

	-- Auto Harvest: cached node list, then only nearest-node math per tick
	if CFG.AutoHarvest and now - lastHarvestAt >= CFG.HarvestGap then
		lastHarvestAt = now
		refreshNodeCache(now)
		local bestNodeId: number? = nil
		local bestPick = false
		local bestDist = CFG.HarvestRange
		for _, node in ipairs(nodeCache) do
			local okMode = CFG.HarvestMode == "All"
				or (CFG.HarvestMode == "Pickables Only" and node.pick)
				or (CFG.HarvestMode == "Trees & Rocks" and (node.type == "Tree" or node.type == "Rock" or node.type == "FlintRock" or node.type == "RiverRock"))
				or (CFG.HarvestMode == "Rare Ores" and (node.type == "MetalRock" or node.type == "RichMetalRock" or node.type == "CrystalRock" or node.type == "ObsidianRock" or node.type == "SulfurRock" or node.type == "OilRock"))
			if okMode then
				local d = (node.pos - myPos).Magnitude
				if d < bestDist then
					bestDist = d
					bestNodeId = node.id
					bestPick = node.pick
				end
			end
		end
		if bestNodeId then
			STATS.harvests += 1
			pcall(function()
				RemoteHarvest:FireServer(bestNodeId, bestPick)
			end)
		end
	end

	-- Auto Pickup: ground drops, eggs, item bags. Rotate arg shapes until one lands.
	if CFG.AutoPickup and now - lastPickupAt >= CFG.PickupGap then
		lastPickupAt = now
		refreshDropCache(now)
		pickupShape = (pickupShape % 3) + 1
		for _, drop in ipairs(dropCache) do
			if (drop.pos - myPos).Magnitude <= CFG.HarvestRange then
				pcall(function()
					if pickupShape == 1 then
						RemotePickUpItem:FireServer(drop.inst)
					elseif pickupShape == 2 and drop.id then
						RemotePickUpItem:FireServer(drop.id)
					elseif drop.item then
						RemotePickUpItem:FireServer(drop.inst, drop.item)
					end
				end)
				STATS.pickups += 1
				break
			end
		end
		local eggs = workspace:FindFirstChild("BadWaveEggs")
		if eggs then
			for _, e in ipairs(eggs:GetChildren()) do
				local eid = tonumber(e:GetAttribute("EggId"))
				local p = getPos(e)
				if eid and p and (p - myPos).Magnitude <= 16 then
					pcall(function() RemoteEggAction:FireServer("pickup", eid, "") end)
					STATS.pickups += 1
					break
				end
			end
		end
		local conts = workspace:FindFirstChild("BadWaveContainers")
		if conts then
			for _, ct in ipairs(conts:GetChildren()) do
				local cid = tonumber(ct:GetAttribute("ContainerId"))
				local p = getPos(ct)
				if cid and ct.Name == "ItemBag" and p and (p - myPos).Magnitude <= 14 then
					pcall(function() RemotePickUpAll:FireServer(cid) end)
					STATS.pickups += 1
					break
				end
			end
		end
	end
	-- Melee Aura
	if CFG.MeleeAura and now - lastMeleeAt >= 0.25 then
		lastMeleeAt = now
		local bestKind: string? = nil
		local bestId: number? = nil
		local bestPos: Vector3? = nil
		local bestDist = CFG.MeleeRange

		if CFG.MeleeTargetMode == "Creatures" or CFG.MeleeTargetMode == "Both" then
			local folder = workspace:FindFirstChild("BadWaveCreatures")
			if folder then
				for _, cr in ipairs(folder:GetChildren()) do
					local cid = tonumber(cr:GetAttribute("CreatureId"))
					if cid and cr:GetAttribute("State") ~= "Dead" then
						local p = getPos(cr)
						if p then
							local d = (p - myPos).Magnitude
							if d < bestDist then
								bestDist = d
								bestKind = "creature"
								bestId = cid
								bestPos = p
							end
						end
					end
				end
			end
		end

		if CFG.MeleeTargetMode == "Players" or CFG.MeleeTargetMode == "Both" then
			for _, plr in ipairs(Players:GetPlayers()) do
				if plr ~= LP and plr.Character then
					local h2 = plr.Character:FindFirstChildOfClass("Humanoid")
					local p = getPos(plr.Character)
					if (not h2 or h2.Health > 0) and p then
						local d = (p - myPos).Magnitude
						if d < bestDist then
							bestDist = d
							bestKind = "survivor"
							bestId = plr.UserId
							bestPos = p
						end
					end
				end
			end
		end

		if bestKind and bestId and bestPos then
			local delta = bestPos - myPos
			local dir = if delta.Magnitude > 0.01 then delta.Unit else Vector3.new(0, 0, -1)
			STATS.meleeHits += 1
			pcall(function()
				RemoteStrike:FireServer(bestKind, bestId, dir.X, dir.Y, dir.Z, bestDist)
			end)
		end
	end

	-- Auto Drink
	if CFG.AutoDrink and now - lastDrinkAt >= 2.0 then
		local water = tonumber(LP:GetAttribute("Water"))
		if water and water < 60 then
			lastDrinkAt = now
			pcall(function()
				RemoteDrink:FireServer()
			end)
		end
	end
end)

getgenv().BadWaveSuite = {
	cfg = CFG,
	stats = STATS,
	unload = unload,
	__rawUnload = unload, -- identity token so a stale generation's teardown never clears the live global
	esp = function()
		local n, p, c = 0, 0, 0
		for _, e in ipairs(cachedEntities) do
			n += 1
			if e.kind == "player" then p += 1 elseif e.kind == "creature" then c += 1 end
		end
		return { total = n, players = p, creatures = c, pool = ESP_POOL_SIZE }
	end,
}

notify("Bad Wave Suite", "Loaded with Rayfield Gen2 | RightShift toggles menu")

-- ================= EXTRA MODULES (merged into unified suite) =================
do
	-- State folded into EX so this block declares only one table, not a dozen locals. The injector
	-- counts every live local against a 200 ceiling, and this block sits at the tail where the
	-- baseline is already highest.
	local EX = {
		Triggerbot = false, TriggerGap = 0.14, TriggerRadius = 45,
		Watermark = true, ConfigFile = "PRIMAL_config.txt",
		conns = {}, highlights = {}, lastTrigger = 0, lastWatermark = 0, lastChams = 0,
		charging = false, chargeStart = 0,
		wm = makeDrawing("Text"),
	}
	if EX.wm then EX.wm.Size = 13 EX.wm.Outline = true EX.wm.Color = Color3.fromRGB(160, 255, 200) EX.wm.Visible = false end

	-- VirtualInputManager drives the game's own click path, so a bow actually draws and a gun
	-- actually fires through RangedController. A synthetic FireServer skips the draw state and is
	-- what leaves a bow shot with no charge. Every send is guarded; some executors lack the service.
	EX.vim = nil
	pcall(function() EX.vim = game:GetService("VirtualInputManager") end)
	EX.mouseDown = function(down: boolean): boolean
		if not EX.vim then return false end
		local cam = workspace.CurrentCamera
		local vp = cam and cam.ViewportSize or Vector2.new(800, 600)
		local ok = pcall(function()
			EX.vim:SendMouseButtonEvent(math.floor(vp.X * 0.5), math.floor(vp.Y * 0.5), 1, down, nil)
		end)
		return ok
	end

	-- Which hotbar slot is equipped, and is it a bow? Resolved from the game's own snapshot rather
	-- than a name guess so a crossbow counts and a rifle does not.
	EX.heldIsBow = function(): boolean
		local ok, snap = pcall(function()
			return require(ReplicatedStorage.BadWave.Client.InventoryUI).snapshot()
		end)
		if not ok or type(snap) ~= "table" or type(snap.c) ~= "table" then
			return bowSlotFor() ~= nil
		end
		local slot = tonumber(LP:GetAttribute("EquippedSlot")) or tonumber(snap.active)
		local id: string? = nil
		if not slot then return bowSlotFor() ~= nil end
		local function scan(t: any, depth: number)
			if type(t) ~= "table" or depth > 3 or id then return end
			if t.s == slot and type(t.i) == "string" then id = t.i return end
			for _, v in pairs(t) do scan(v, depth + 1) end
		end
		scan(snap.c, 0)
		if not id then return false end
		return (id:find("bow") or id:find("crossbow")) ~= nil
	end

	EX.cleanup = function()
		for _, c in ipairs(EX.conns) do pcall(function() c:Disconnect() end) end
		table.clear(EX.conns)
		if EX.charging then pcall(EX.mouseDown, false) EX.charging = false end
		if EX.wm then pcall(function() EX.wm:Remove() end) end
		for _, h in pairs(EX.highlights) do pcall(function() h:Destroy() end) end
		table.clear(EX.highlights)
	end

	EX.updateChams = function()
		local wanted = {}
		if CFG.ChamsPlayers then
			for _, plr in ipairs(Players:GetPlayers()) do
				if plr ~= LP and plr.Character then wanted[plr.Character] = CFG.ChamsPlayerColor end
			end
		end
		if CFG.ChamsCreatures then
			local folder = workspace:FindFirstChild("BadWaveCreatures")
			if folder then
				for _, m in ipairs(folder:GetChildren()) do
					if m:IsA("Model") and m:GetAttribute("State") ~= "Dead" then wanted[m] = CFG.ChamsCreatureColor end
				end
			end
		end
		for model, col in pairs(wanted) do
			local h = EX.highlights[model]
			if not h then
				pcall(function()
					h = Instance.new("Highlight")
					h.FillTransparency = math.clamp(CFG.ChamsFill, 0, 1)
					h.OutlineTransparency = 0.1
					local okH, hh = pcall(function() return gethui and gethui() end)
				h.Parent = (okH and hh) or LP:FindFirstChildOfClass("PlayerGui")
					EX.highlights[model] = h
				end)
			end
			if h then pcall(function() h.Adornee = model h.FillColor = col h.OutlineColor = col end) end
		end
		for model, h in pairs(EX.highlights) do
			if not wanted[model] or not model.Parent then pcall(function() h:Destroy() end) EX.highlights[model] = nil end
		end
	end

	-- Triggerbot: guns click instantly; bows hold the click for a full draw then release, so the
	-- game's RangedController builds a max-power Fire packet instead of a dry tap.
	table.insert(EX.conns, RunService.RenderStepped:Connect(function()
		local now = os.clock()
		local cam = workspace.CurrentCamera
		local t = currentTarget
		local inRange = false
		if t and t.screen and cam then
			inRange = (t.screen - Vector2.new(cam.ViewportSize.X / 2, cam.ViewportSize.Y / 2)).Magnitude <= EX.TriggerRadius
		end
		if EX.Triggerbot then
			local bow = EX.heldIsBow()
			if bow then
				if inRange then
					if not EX.charging then
						if now - EX.lastTrigger >= EX.TriggerGap and EX.mouseDown(true) then
							EX.charging = true
							EX.chargeStart = now
						end
					elseif now - EX.chargeStart >= CFG.TriggerBowCharge then
						EX.mouseDown(false)
						EX.charging = false
						EX.lastTrigger = now
					end
				elseif EX.charging then
					EX.mouseDown(false)
					EX.charging = false
				end
			else
				if EX.charging then EX.mouseDown(false) EX.charging = false end
				if inRange and now - EX.lastTrigger >= EX.TriggerGap then
					EX.lastTrigger = now
					EX.mouseDown(true)
					task.defer(function() pcall(EX.mouseDown, false) end)
				end
			end
		elseif EX.charging then
			EX.mouseDown(false)
			EX.charging = false
		end

		if (CFG.ChamsPlayers or CFG.ChamsCreatures) then
			if now - EX.lastChams >= 0.4 then
				EX.lastChams = now
				pcall(EX.updateChams)
			end
		elseif next(EX.highlights) ~= nil then
			for _, h in pairs(EX.highlights) do pcall(function() h:Destroy() end) end
			table.clear(EX.highlights)
		end

		if EX.Watermark and EX.wm then
			local wdt = now - EX.lastWatermark
			if wdt >= 0.5 then
				EX.lastWatermark = now
				local ping = "?"
				pcall(function() ping = tostring(math.floor(game:GetService("Stats").Network.ServerStatsItem["Data Ping"]:GetValue())) end)
				EX.wm.Text = string.format("PRIMAL EVOLVED  |  FPS %d  |  PING %s  |  TARGET %s", math.floor(1 / math.max(wdt, 0.001)), ping, currentTarget and currentTarget.label or "-")
				EX.wm.Position = Vector2.new(8, 8)
				EX.wm.Visible = true
			end
		end
	end))

	EX.saveConfig = function()
		if type(writefile) ~= "function" then return false end
		local lines = {}
		for k, v in pairs(CFG) do
			if type(v) == "boolean" or type(v) == "number" then lines[#lines + 1] = k .. "=" .. tostring(v) end
		end
		pcall(function() writefile(EX.ConfigFile, table.concat(lines, "\n")) end)
		return true
	end
	EX.loadConfig = function()
		if type(readfile) ~= "function" then return false end
		local ok, data = pcall(readfile, EX.ConfigFile)
		if not ok or type(data) ~= "string" then return false end
		for line in data:gmatch("[^\r\n]+") do
			local k, v = line:match("^([%w_]+)=(.*)$")
			if k and CFG[k] ~= nil then
				if v == "true" then CFG[k] = true elseif v == "false" then CFG[k] = false else CFG[k] = tonumber(v) or CFG[k] end
			end
		end
		return true
	end

	if windowRef then
		local tab = windowRef:CreateTab({ name = "Extra Modules" })
		tab:CreateDivider({ text = "Combat" })
		tab:CreateToggle({ name = "Triggerbot", value = EX.Triggerbot, callback = function(v) EX.Triggerbot = v end })
		tab:CreateSlider({ name = "Trigger Radius", range = { 10, 150 }, increment = 5, value = EX.TriggerRadius, suffix = "px", callback = function(v) EX.TriggerRadius = v end })
		tab:CreateSlider({ name = "Bow Charge Time", range = { 0.2, 2.0 }, increment = 0.05, value = CFG.TriggerBowCharge, suffix = "s", callback = function(v) CFG.TriggerBowCharge = v end })
		tab:CreateDivider({ text = "Visuals" })
		tab:CreateToggle({ name = "Watermark", value = EX.Watermark, callback = function(v) EX.Watermark = v if not v and EX.wm then EX.wm.Visible = false end end })
		tab:CreateButton({ name = "Teleport To Target", callback = function()
			local t = currentTarget
			local root = getRoot()
			if t and root and t.point then pcall(function() root.CFrame = CFrame.new(t.point + Vector3.new(0, 3, 0)) end) end
		end })
		tab:CreateDivider({ text = "Config" })
		tab:CreateButton({ name = "Save Config", callback = function() notify("Config", EX.saveConfig() and "saved" or "unavailable") end })
		tab:CreateButton({ name = "Load Config", callback = function() notify("Config", EX.loadConfig() and "loaded" or "unavailable") end })
	end

	local S = getgenv().BadWaveSuite
	if S and type(S.unload) == "function" then
		local old = S.unload
		S.unload = function()
			EX.cleanup()
			pcall(old)
		end
	end
end