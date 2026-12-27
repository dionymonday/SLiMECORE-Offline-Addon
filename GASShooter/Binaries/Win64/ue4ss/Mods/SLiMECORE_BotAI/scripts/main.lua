-- SLiMECORE_BotAI: Smart Tactical AI Director for AIController_MTRB
-- Upgrades SLiMECORE's pre-alpha bots via their Blackboard (Enemy, MoveLocation) + LineOfSightTo:
--   1. Anti-Wall-Shooting: Clears/swaps targets that fail LineOfSightTo so bots stop shooting walls.
--   2. Objective Focus: Steers bots to active Corewalkers (BP_Siege_Objective) & Capture Points (BP_SlimeCreepCapture).
--   3. Anti-Stuck: Detects wedged bots and re-routes them to a fresh flanking waypoint.
--   4. Crash-Safe: 10s startup grace period, re-entrancy guard, full pcall wrapping.

local LOG_PREFIX = "[SLiMECORE_BotAI] "
local function Log(msg)
    print(LOG_PREFIX .. tostring(msg) .. "\n")
end

local tickCount = 0
local inBotTick = false
local startupDelayTicks = 10 -- ~15s at 1.5s interval so map + bots finish spawning cleanly

local function IsP2PNonHostOrStopped()
    local envDir = os.getenv("SLIMECORE_SYNC_DIR") or ""
    local candidates = {}
    if #envDir > 0 then
        candidates[#candidates + 1] = envDir .. "\\sync_config.txt"
    end
    candidates[#candidates + 1] = "..\\..\\..\\Saved\\OnlineSync\\sync_config.txt"
    candidates[#candidates + 1] = "..\\..\\Saved\\OnlineSync\\sync_config.txt"
    candidates[#candidates + 1] = "GASShooter\\Saved\\OnlineSync\\sync_config.txt"
    for _, p in ipairs(candidates) do
        local f = io.open(p, "r")
        if f then
            local txt = f:read("*a") or ""
            f:close()
            if txt:match("ENABLED=1") then
                -- In Online P2P, only the Host runs the tactical AI/objective director (prevents joiner AI divergence)
                if txt:match("ROLE=JOIN") then
                    return true
                end
            end
            return false
        end
    end
    return false
end

local function IsBrainRunningOnController(ctrl)
    local running = true
    pcall(function()
        local brain = ctrl.BrainComponent
        if brain and brain:IsValid() and brain.IsRunning then
            running = (brain:IsRunning() == true)
        end
    end)
    return running
end

-- Per-bot tracking by controller FullName
local botMemory = {} -- fn -> { lastX, lastY, lastZ, stuckCount, lastObjectiveIdx }
local stats = {
    losClears = 0,
    objMoves = 0,
    unstucks = 0,
    corewalkerFocus = 0,
    ticks = 0
}

local function DistSq(a, b)
    local dx = (a.X or 0) - (b.X or 0)
    local dy = (a.Y or 0) - (b.Y or 0)
    local dz = (a.Z or 0) - (b.Z or 0)
    return dx * dx + dy * dy + dz * dz
end

local function SafeGetLoc(actor)
    if not actor or not actor:IsValid() then return nil end
    local ok, loc = pcall(function() return actor:K2_GetActorLocation() end)
    if ok and loc and loc.X ~= nil then
        return { X = loc.X, Y = loc.Y, Z = loc.Z }
    end
    return nil
end

local function GetControllerTeam(ctrl)
    local team = -1
    pcall(function()
        local ps = ctrl.PlayerState
        if ps and ps:IsValid() then
            if ps.TeamId ~= nil then team = ps.TeamId end
            if team == -1 and ps.GetTeamId then team = ps:GetTeamId() end
        end
    end)
    if team == -1 then
        pcall(function()
            local tc = ctrl.TeamComponent
            if tc and tc:IsValid() and tc.TeamId ~= nil then
                team = tc.TeamId
            end
        end)
    end
    return team
end

local function GatherObjectives()
    local corewalkers = {}
    local captures = {}

    pcall(function()
        local objs = FindAllOf("BP_Siege_Objective_C")
        if objs then
            for _, o in ipairs(objs) do
                if o and o:IsValid() then
                    local okFn, fn = pcall(function() return o:GetFullName() end)
                    if okFn and fn and not string.find(fn, "Default__") then
                        local loc = SafeGetLoc(o)
                        if loc and (math.abs(loc.X) > 10 or math.abs(loc.Y) > 10) and loc.Z > -5000 and loc.Z < 5000 then
                            corewalkers[#corewalkers + 1] = { actor = o, loc = loc, fn = fn }
                        end
                    end
                end
            end
        end
    end)

    pcall(function()
        local caps = FindAllOf("SWSlimeCreepCapture")
        if caps then
            for _, c in ipairs(caps) do
                if c and c:IsValid() then
                    local okFn, fn = pcall(function() return c:GetFullName() end)
                    if okFn and fn and not string.find(fn, "Default__") then
                        local loc = SafeGetLoc(c)
                        if loc and (math.abs(loc.X) > 10 or math.abs(loc.Y) > 10) and loc.Z > -5000 and loc.Z < 5000 then
                            captures[#captures + 1] = { actor = c, loc = loc, fn = fn }
                        end
                    end
                end
            end
        end
    end)

    table.sort(corewalkers, function(a, b)
        if math.abs(a.loc.X - b.loc.X) > 1.0 then return a.loc.X < b.loc.X end
        return a.loc.Y < b.loc.Y
    end)
    table.sort(captures, function(a, b)
        if math.abs(a.loc.X - b.loc.X) > 1.0 then return a.loc.X < b.loc.X end
        return a.loc.Y < b.loc.Y
    end)
    return corewalkers, captures
end

local function GatherVisibleEnemy(ctrl, myPawn, myLoc, myTeam, allPawns)
    local bestActor = nil
    local bestDistSq = 999999999999
    local myFn = ""
    pcall(function() myFn = myPawn:GetFullName() end)

    for _, other in ipairs(allPawns) do
        if other.actor and other.actor:IsValid() and other.fn ~= myFn then
            -- Skip teammates if we know both teams
            if myTeam == -1 or other.team == -1 or other.team ~= myTeam then
                local d2 = DistSq(myLoc, other.loc)
                if d2 < 2200 * 2200 and d2 < bestDistSq then
                    local hasLOS = false
                    pcall(function()
                        hasLOS = ctrl:LineOfSightTo(other.actor, { X = 0.0, Y = 0.0, Z = 0.0 }, false)
                    end)
                    if hasLOS then
                        bestDistSq = d2
                        bestActor = other.actor
                    end
                end
            end
        end
    end
    return bestActor, bestDistSq
end

local function RunBotDirectorTick()
    if IsP2PNonHostOrStopped() then return end
    local ctrls = FindAllOf("AIController_MTRB_C")
    if not ctrls or #ctrls == 0 then return end

    -- Gather active bot pawns for LOS target swapping (skip OnlineSync PvP proxy pawns whose BrainComponent is stopped)
    local allPawns = {}
    local activeCtrls = {}
    for _, ctrl in ipairs(ctrls) do
        if ctrl and ctrl:IsValid() then
            local okFn, fn = pcall(function() return ctrl:GetFullName() end)
            if okFn and fn and not string.find(fn, "Default__") then
                local pawn = nil
                pcall(function() pawn = ctrl:K2_GetPawn() end)
                if pawn and pawn:IsValid() then
                    local loc = SafeGetLoc(pawn)
                    -- Skip bots still sitting in the Locker Room (Z > 4000) or parked underground (Z < -4000)
                    if loc and loc.Z < 3000 and loc.Z > -4000 then
                        local team = GetControllerTeam(ctrl)
                        local okPfn, pfn = pcall(function() return pawn:GetFullName() end)
                        allPawns[#allPawns + 1] = { actor = pawn, loc = loc, team = team, fn = okPfn and pfn or "" }
                        if IsBrainRunningOnController(ctrl) then
                            activeCtrls[#activeCtrls + 1] = { ctrl = ctrl, fn = fn, pawn = pawn, loc = loc, team = team }
                        end
                    end
                end
            end
        end
    end

    if #activeCtrls == 0 then return end

    local corewalkers, captures = GatherObjectives()
    stats.ticks = stats.ticks + 1
    if stats.ticks % 10 == 0 then
        Log(string.format("Periodic Stats: bots=%d | corewalkers=%d | captures=%d | wallShotsCleared=%d | objMoves=%d | corewalkerFocus=%d | unstucks=%d",
            #activeCtrls, #corewalkers, #captures, stats.losClears, stats.objMoves, stats.corewalkerFocus, stats.unstucks))
    end

    local keyEnemy = FName("Enemy")
    local keyMoveLoc = FName("MoveLocation")

    for idx, entry in ipairs(activeCtrls) do
        pcall(function()
            local ctrl = entry.ctrl
            local pawn = entry.pawn
            local myLoc = entry.loc
            local myTeam = entry.team
            local fn = entry.fn

            local bb = nil
            pcall(function() bb = ctrl.Blackboard end)
            if not bb or not bb:IsValid() then return end

            local mem = botMemory[fn]
            if not mem then
                mem = { lastX = myLoc.X, lastY = myLoc.Y, lastZ = myLoc.Z, stuckCount = 0, objIdx = idx }
                botMemory[fn] = mem
            end

            -- 1. Anti-Stuck detection
            local movedSq = DistSq(myLoc, { X = mem.lastX, Y = mem.lastY, Z = mem.lastZ })
            if movedSq < 55 * 55 then
                mem.stuckCount = mem.stuckCount + 1
            else
                mem.stuckCount = 0
            end
            mem.lastX, mem.lastY, mem.lastZ = myLoc.X, myLoc.Y, myLoc.Z

            -- 2. Anti-Wall-Shooting (LineOfSight check on current Enemy)
            local curEnemy = nil
            pcall(function() curEnemy = bb:GetValueAsObject(keyEnemy) end)
            local hasValidVisibleEnemy = false

            if curEnemy and curEnemy:IsValid() then
                local hasLOS = false
                pcall(function()
                    hasLOS = ctrl:LineOfSightTo(curEnemy, { X = 0.0, Y = 0.0, Z = 0.0 }, false)
                end)
                if hasLOS then
                    hasValidVisibleEnemy = true
                else
                    -- Target is behind a wall! Stop shooting the wall and look for a visible enemy instead
                    pcall(function() ctrl:K2_ClearFocus() end)
                    local visEnemy = GatherVisibleEnemy(ctrl, pawn, myLoc, myTeam, allPawns)
                    if visEnemy and visEnemy:IsValid() then
                        pcall(function() bb:SetValueAsObject(keyEnemy, visEnemy) end)
                        pcall(function() ctrl:K2_SetFocus(visEnemy) end)
                        hasValidVisibleEnemy = true
                    else
                        pcall(function() bb:ClearValue(keyEnemy) end)
                    end
                    stats.losClears = stats.losClears + 1
                end
            else
                -- No current enemy: acquire nearest visible enemy if in combat range
                local visEnemy = GatherVisibleEnemy(ctrl, pawn, myLoc, myTeam, allPawns)
                if visEnemy and visEnemy:IsValid() then
                    pcall(function() bb:SetValueAsObject(keyEnemy, visEnemy) end)
                    hasValidVisibleEnemy = true
                end
            end

            -- 3. Objective & Corewalker Prioritization
            local goalLoc = nil
            local goalActor = nil

            -- Priority A: If a Corewalker is active and within engagement range (or bot has no visible enemy)
            if #corewalkers > 0 then
                local bestCW = nil
                local bestDist = 999999999999
                for _, cw in ipairs(corewalkers) do
                    local d2 = DistSq(myLoc, cw.loc)
                    if d2 < bestDist then
                        bestDist = d2
                        bestCW = cw
                    end
                end
                if bestCW and (not hasValidVisibleEnemy or bestDist < 1600 * 1600) then
                    goalLoc = bestCW.loc
                    goalActor = bestCW.actor
                end
            end

            -- Priority B: Capture Points / Lane Objectives when not locked in a visible duel
            if not goalLoc and #captures > 0 and (not hasValidVisibleEnemy or mem.stuckCount >= 2) then
                if mem.stuckCount >= 2 then
                    mem.objIdx = (mem.objIdx % #captures) + 1
                end
                local pick = captures[((mem.objIdx - 1) % #captures) + 1]
                if pick then
                    goalLoc = pick.loc
                end
            end

            -- Apply tactical MoveLocation + small per-bot spread so teammates fan out
            if goalLoc then
                local angle = (idx * 1.15) + (stats.ticks * 0.1)
                local spread = 220.0
                local targetVec = {
                    X = goalLoc.X + math.cos(angle) * spread,
                    Y = goalLoc.Y + math.sin(angle) * spread,
                    Z = goalLoc.Z
                }

                if mem.stuckCount >= 3 then
                    -- Truly stuck: clear Movement and route toward arena mid-point (average of capture pads)
                    pcall(function() ctrl:StopMovement() end)
                    if #captures > 0 then
                        local cx, cy, cz = 0, 0, 0
                        for _, c in ipairs(captures) do
                            cx = cx + c.loc.X
                            cy = cy + c.loc.Y
                            cz = cz + c.loc.Z
                        end
                        targetVec = {
                            X = (cx / #captures) + math.cos(angle) * 300.0,
                            Y = (cy / #captures) + math.sin(angle) * 300.0,
                            Z = cz / #captures
                        }
                    end
                    pcall(function() bb:SetValueAsVector(keyMoveLoc, targetVec) end)
                    mem.stuckCount = 0
                    stats.unstucks = stats.unstucks + 1
                elseif not hasValidVisibleEnemy then
                    -- Let BT_MTRB_PlayerBot's own BTTask_MoveTo handle NavMesh pathing cleanly (no raw MoveToLocation fights)
                    pcall(function() bb:SetValueAsVector(keyMoveLoc, targetVec) end)
                    stats.objMoves = stats.objMoves + 1
                end

                -- If Corewalker is visible and no enemy hero is in LOS, focus the Corewalker!
                if goalActor and goalActor:IsValid() and not hasValidVisibleEnemy then
                    local cwLOS = false
                    pcall(function() cwLOS = ctrl:LineOfSightTo(goalActor, { X = 0.0, Y = 0.0, Z = 0.0 }, false) end)
                    if cwLOS then
                        pcall(function() bb:SetValueAsObject(keyEnemy, goalActor) end)
                        pcall(function() ctrl:K2_SetFocus(goalActor) end)
                        stats.corewalkerFocus = stats.corewalkerFocus + 1
                    end
                end
            end
        end)
    end
end

-- Run Bot Director every 1.5s (lightweight, zero stutter)
LoopAsync(1500, function()
    tickCount = tickCount + 1
    if tickCount < startupDelayTicks then return false end
    if inBotTick then return false end
    inBotTick = true

    ExecuteInGameThread(function()
        local ok, err = pcall(RunBotDirectorTick)
        if not ok then
            Log("Tick error: " .. tostring(err))
        end
        inBotTick = false
    end)
    return false
end)

-- F12 hotkey: log live Bot AI Director stats to UE4SS.log
pcall(function()
    RegisterKeyBind(Key.F12, function()
        Log(string.format("Stats: ticks=%d | wallShotsCleared=%d | objMoves=%d | corewalkerFocus=%d | unstucks=%d",
            stats.ticks, stats.losClears, stats.objMoves, stats.corewalkerFocus, stats.unstucks))
    end)
end)

Log("SLiMECORE_BotAI loaded (Anti-Wall-Shooting + Objective/Corewalker Focus + Anti-Stuck | F12 = Stats).")
