-- SLiMECORE_OnlineSync (Target A: Clean PvP Arena + Zero-Disk RAM Pipe + Shared GAS Damage)
-- Works with SLiMECORE_SyncBridge.exe
-- Dormant unless OnlineSync/sync_config.txt has ENABLED=1 (zero impact on offline solo play).
-- Features:
--   * Zero-disk Windows Named Pipe RAM IPC (slimecore_tx_<id> / slimecore_rx_<id>) with file fallback
--   * ~30 Hz smooth proxy interpolation + gravity suppression
--   * Pure PvP Arena: parks/hides unassigned wandering AI bots so only real players fight
--   * Team & Hero-class proxy matching + automatic respawn/round-reset rebinding
--   * Shared PvP Damage: detects HP/Shield drops on enemy proxies -> sends DMG event -> native CHEAT_SelfDamage
--   * F7: print OnlineSync status | F11: synced Bug Bookmark

local LOG_PREFIX = "[SLiMECORE_OnlineSync] "

local FLAG_FIRE      = 1
local FLAG_SPECTATOR = 2
local FLAG_SLIME     = 4
local FLAG_DEAD      = 8
local FLAG_ABIL1     = 16
local FLAG_ABIL2     = 32
local FLAG_ULT       = 64
local FLAG_INARENA   = 128
local FLAG_FALLING   = 256

local RENDER_INTERP_DELAY = 0.045 -- 45ms jitter buffer for frame-accurate 60-120Hz proxy interpolation

local function HasFlag(flags, bit)
    return (math.floor((flags or 0) / bit) % 2) == 1
end

local recentEvents = {}
local function RecordEvent(msg)
    local ts = os.date("!%Y-%m-%d %H:%M:%S UTC")
    local line = string.format("[%s] %s", ts, tostring(msg))
    recentEvents[#recentEvents + 1] = line
    if #recentEvents > 30 then
        table.remove(recentEvents, 1)
    end
end

local function Log(msg)
    RecordEvent(msg)
    print(LOG_PREFIX .. tostring(msg) .. "\n")
end

local function Trim(s)
    if not s then return "" end
    return (s:gsub("^%s*(.-)%s*$", "%1"))
end

local function GetSyncDir()
    local envDir = os.getenv("SLIMECORE_SYNC_DIR")
    if envDir and #envDir > 0 then
        return envDir
    end
    local candidates = {
        "..\\..\\..\\Saved\\OnlineSync",
        "..\\..\\Saved\\OnlineSync",
        "GASShooter\\Saved\\OnlineSync"
    }
    for _, rel in ipairs(candidates) do
        local f = io.open(rel .. "\\sync_config.txt", "r")
        if f then
            f:close()
            return rel
        end
    end
    return "..\\..\\..\\Saved\\OnlineSync"
end

local syncDir = GetSyncDir()
local syncEnabled = false
local myClientId = "local"
local pipeId = ""
local txPipe = nil
local rxPipe = nil
local lastPipeAttemptTick = -999

local mySlot = 0
local myTeam = -1
local myAuthTeam = -1
local appliedArenaTeam = nil
local appliedArenaTeamClock = 0
local liveDetectedTeam = nil
local liveDetectedHero = nil
local lastWrittenMeta = ""
local isSpectator = false
local myRoom = "AUTO"
local myName = "Player"
local myHero = "Basil"

local function GetEffectiveLocalTeam()
    if isSpectator then return 2 end
    if myTeam == 0 or myTeam == 1 or myTeam == 2 then return myTeam end
    if liveDetectedTeam == 0 or liveDetectedTeam == 1 then return liveDetectedTeam end
    if myAuthTeam == 0 or myAuthTeam == 1 or myAuthTeam == 2 then return myAuthTeam end
    if mySlot > 0 then return (mySlot % 2 == 0) and 1 or 0 end
    return 0
end

local remotePlayers = {}     -- clientId -> { slot, name, team, hero, x, y, z, yaw, pitch, vx, vy, vz, flags, snaps }
local pawnAssignments = {}   -- clientId -> UObject (Pawn)
local proxyLastHP = {}       -- clientId -> number (Health + Shield)
local proxyPrevFlags = {}    -- clientId -> integer
local proxyAirborne = {}     -- clientId -> boolean
local proxyMorphState = {}   -- clientId -> { tok = string, attempts = int, lastClock = number, ctrl = UObject }
local pawnVisCache = {}      -- pawnFullName -> boolean
local aiDisabledPawns = {}   -- pawnFullName -> true
local parkedBotPawns = {}    -- pawnFullName -> true
local pendingOutEvents = {}  -- array of "DMG,evId,targetCid,amount"
local pendingInEvents = {}   -- array of "DMG,evId,targetCid,amount"
local handledInEventIds = {} -- evId -> true
local handledInEventCount = 0
local evSeqCounter = 1
local pipeMetaToken = "-1,Basil,"
local lastLocalPawnFn = ""
local localLastHP = nil
local pendingSelfDmgCredit = 0
local recentNativeDmg = 0
local recentNativeDmgClock = 0

local tickCounter = 0
local inGameTick = false
local bootClock = os.clock()
local lastNetSyncClock = 0
local lastIdleConfigClock = 0
local cachedPC = nil
local lastPCScanTick = -999
local startupDelayTicks = 180 -- ~6s at 30Hz before touching UObjects during initial boot
local lastWrittenMap = ""
local botSpawnAttemptsForMap = 0
local lastBotSpawnTick = -999

-- Action replay state
local isHost = false
local damageMode = "SHOOTER"     -- SHOOTER: shooter's DMG events always apply | VICTIM: replayed shots decide
local keyLatch = {}              -- flagBit -> ticks remaining (keeps quick taps visible ~165ms)
local localPrevActive = {}       -- abilityToken -> true (abilities active last tick)
local localAbilitySeeded = false -- first scan only seeds (skips always-on passives)
local lastAbilitySendTick = {}   -- abilityToken -> tick
local proxyReplayOkTime = {}     -- clientId -> os.clock() of last successful ability replay
local proxyBrainTick = {}        -- clientId -> last tick AI brain was re-stopped

-- Synchronized round start state (per map)
local arenaLoadClock = 0
local roundGoSent = false
local roundGoApplied = false
local roundGoPending = false

local function ClosePipes()
    if txPipe then pcall(function() txPipe:close() end); txPipe = nil end
    if rxPipe then pcall(function() rxPipe:close() end); rxPipe = nil end
end

local function CheckConfig()
    syncDir = GetSyncDir()
    local f = io.open(syncDir .. "\\sync_config.txt", "r")
    if not f then
        if syncEnabled then ClosePipes() end
        syncEnabled = false
        return false
    end
    local enabled = false
    local newPipeId = ""
    for line in f:lines() do
        local k, v = line:match("^([^=]+)=(.*)$")
        if k then
            v = Trim(v)
            if k == "ENABLED" and v == "1" then
                enabled = true
            elseif k == "CLIENT_ID" and #v > 0 then
                myClientId = v
            elseif k == "PIPE_ID" then
                newPipeId = v
            elseif k == "TEAM" then
                local cfgTeam = tonumber(v) or -1
                if cfgTeam == -1 and liveDetectedTeam ~= nil and liveDetectedTeam >= 0 then
                    myTeam = liveDetectedTeam
                else
                    myTeam = cfgTeam
                end
            elseif k == "AUTH_TEAM" then
                local at = tonumber(v) or -1
                if at == 0 or at == 1 or at == 2 then
                    myAuthTeam = at
                end
            elseif k == "ROOM" then
                myRoom = v
            elseif k == "PLAYER_NAME" then
                myName = v
            elseif k == "HERO" then
                if liveDetectedHero ~= nil and #liveDetectedHero > 0 then
                    myHero = liveDetectedHero
                else
                    myHero = v
                end
            elseif k == "ROLE" then
                isHost = (string.upper(v) == "HOST")
            elseif k == "DAMAGE_MODE" then
                damageMode = (string.upper(v) == "VICTIM") and "VICTIM" or "SHOOTER"
            end
        end
    end
    f:close()
    isSpectator = (myTeam == 2) or (myTeam == -1 and myAuthTeam == 2)
    if newPipeId ~= pipeId then
        ClosePipes()
        pipeId = newPipeId
    end
    if not enabled and txPipe then
        ClosePipes()
    end
    if enabled ~= syncEnabled then
        syncEnabled = enabled
        Log("OnlineSync " .. (syncEnabled and ("ENABLED [Target A PvP] (room=" .. tostring(myRoom) .. ", team=" .. tostring(myTeam) .. ")") or "DISABLED"))
    end
    return syncEnabled
end

local function EnsurePipes()
    if pipeId == "" then return false end
    if txPipe and rxPipe then return true end
    if (tickCounter - lastPipeAttemptTick) < 30 then return false end
    lastPipeAttemptTick = tickCounter
    ClosePipes()
    local okTx, t = pcall(function() return io.open("\\\\.\\pipe\\slimecore_tx_" .. pipeId, "wb") end)
    if not okTx or not t then return false end
    pcall(function() t:setvbuf("full", 4096) end)
    local okRx, r = pcall(function() return io.open("\\\\.\\pipe\\slimecore_rx_" .. pipeId, "rb") end)
    if not okRx or not r then
        pcall(function() t:close() end)
        return false
    end
    txPipe = t
    rxPipe = r
    Log("Connected zero-disk RAM pipe to SyncBridge (pipeId=" .. pipeId .. ")")
    return true
end

local function GetLocalPlayerController()
    local pcs = FindAllOf("PlayerController")
    if not pcs then return nil end
    for _, pc in ipairs(pcs) do
        if pc and pc:IsValid() then
            local ok, fn = pcall(function() return pc:GetFullName() end)
            if ok and fn and not string.find(fn, "Default__") then
                local isLocal = true
                pcall(function()
                    if pc.IsLocalController then
                        isLocal = pc:IsLocalController()
                    end
                end)
                if isLocal then return pc end
            end
        end
    end
    return nil
end

local function GetLocalPawn(pc)
    if not pc or not pc:IsValid() then return nil end
    local ok, pawn = pcall(function() return pc:K2_GetPawn() end)
    if ok and pawn and pawn:IsValid() then return pawn end
    ok, pawn = pcall(function() return pc.Pawn end)
    if ok and pawn and pawn:IsValid() then return pawn end
    return nil
end

local function GetPawnASC(pawn, pcFallback)
    if pawn and pawn:IsValid() then
        local ok1, asc1 = pcall(function()
            if pawn.AbilitySystemComponent and pawn.AbilitySystemComponent:IsValid() then
                return pawn.AbilitySystemComponent
            end
            return nil
        end)
        if ok1 and asc1 then return asc1 end
        local ok2, asc2 = pcall(function()
            local ps = pawn.PlayerState
            if ps and ps:IsValid() and ps.AbilitySystemComponent and ps.AbilitySystemComponent:IsValid() then
                return ps.AbilitySystemComponent
            end
            return nil
        end)
        if ok2 and asc2 then return asc2 end
    end
    if pcFallback and pcFallback:IsValid() then
        local ok3, asc3 = pcall(function()
            local ps = pcFallback.PlayerState
            if ps and ps:IsValid() and ps.AbilitySystemComponent and ps.AbilitySystemComponent:IsValid() then
                return ps.AbilitySystemComponent
            end
            return nil
        end)
        if ok3 and asc3 then return asc3 end
    end
    return nil
end

local function ReadAttrNumber(field)
    if field == nil then return nil end
    if type(field) == "number" then return field end
    local v = nil
    pcall(function()
        if field.CurrentValue ~= nil then v = tonumber(field.CurrentValue) end
    end)
    if v ~= nil then return v end
    pcall(function()
        if field.BaseValue ~= nil then v = tonumber(field.BaseValue) end
    end)
    return v
end

local function GetPawnHP(pawn, pcFallback)
    if not pawn or not pawn:IsValid() then return nil end
    local total = nil

    -- 1. Try SWHealthComponent first
    pcall(function()
        local hc = pawn.HealthComponent
        if hc and hc:IsValid() then
            local h = nil
            local s = 0
            pcall(function() if hc.GetHealth then h = tonumber(hc:GetHealth()) end end)
            if h == nil then pcall(function() h = ReadAttrNumber(hc.Health) end) end
            pcall(function() if hc.GetShield then s = tonumber(hc:GetShield()) or 0 end end)
            if h ~= nil then total = h + (s or 0) end
        end
    end)
    if total ~= nil then return total end

    -- 2. Try GAS SpawnedAttributes (SWAttributeSetBase: Health + Shield)
    local asc = GetPawnASC(pawn, pcFallback)
    if asc and asc:IsValid() then
        pcall(function()
            local attrs = asc.SpawnedAttributes
            if attrs and attrs.ForEach then
                local hSum = nil
                local sSum = 0
                attrs:ForEach(function(_, elem)
                    local obj = elem and elem.get and elem:get() or elem
                    if obj and obj:IsValid() then
                        local hv = ReadAttrNumber(obj.Health)
                        if hv ~= nil then hSum = hv end
                        local sv = ReadAttrNumber(obj.Shield)
                        if sv ~= nil then sSum = sv end
                    end
                end)
                if hSum ~= nil then total = hSum + sSum end
            end
        end)
    end
    return total
end

-- Short, comma/semicolon/pipe-free token for an ability spec (e.g. "GA_Scanner_PrimaryFire_C")
local function AbilityToken(spec)
    if not spec or not spec.Ability or not spec.Ability:IsValid() then return nil end
    local okN, fn = pcall(function() return spec.Ability:GetFullName() end)
    if not okN or not fn then return nil end
    local tok = fn:match("Default__([%w_]+)") or fn:match("%.([%w_]+)$") or fn:match("([%w_]+)$")
    return tok
end

local function ForEachAbilitySpec(asc, fnCb)
    pcall(function()
        local items = asc.ActivatableAbilities and asc.ActivatableAbilities.Items
        if items and items.ForEach then
            items:ForEach(function(_, elem)
                local spec = elem and elem.get and elem:get() or elem
                if spec then fnCb(spec) end
            end)
        end
    end)
end

local function IsKeyDown(pc, keyName)
    local ok, down = pcall(function()
        return pc:IsInputKeyDown({ KeyName = FName(keyName) })
    end)
    return ok and down == true
end

local function LatchKey(bit, pressed)
    if pressed then
        keyLatch[bit] = 5
    elseif keyLatch[bit] and keyLatch[bit] > 0 then
        keyLatch[bit] = keyLatch[bit] - 1
    end
    return (keyLatch[bit] or 0) > 0
end

-- Detects rising edges of locally activated GAS abilities and queues ABL events for every peer
local function ScanLocalAbilityEdges(asc)
    local nowActive = {}
    ForEachAbilitySpec(asc, function(spec)
        if spec.ActiveCount and spec.ActiveCount > 0 then
            local tok = AbilityToken(spec)
            if tok then nowActive[tok] = true end
        end
    end)
    if localAbilitySeeded then
        for tok, _ in pairs(nowActive) do
            if not localPrevActive[tok] then
                local lastT = lastAbilitySendTick[tok] or -999
                if (tickCounter - lastT) >= 3 then
                    lastAbilitySendTick[tok] = tickCounter
                    evSeqCounter = evSeqCounter + 1
                    local evId = string.format("%s_%d_%d", myClientId, tickCounter, evSeqCounter)
                    pendingOutEvents[#pendingOutEvents + 1] = string.format("ABL,%s,*,%s", evId, tok)
                end
            end
        end
    end
    localAbilitySeeded = true
    localPrevActive = nowActive
end

local function DetectLocalActionFlags(pc, pawn)
    if isSpectator then return FLAG_SPECTATOR end
    if not pawn or not pawn:IsValid() then return FLAG_DEAD end
    local hp = GetPawnHP(pawn, pc)
    if hp ~= nil and hp <= 0.5 then return FLAG_DEAD end

    local flags = FLAG_INARENA

    -- Input-based action detection (robust, independent of ability asset names)
    if LatchKey(FLAG_FIRE, IsKeyDown(pc, "LeftMouseButton")) then flags = flags + FLAG_FIRE end
    if LatchKey(FLAG_ABIL1, IsKeyDown(pc, "F") or IsKeyDown(pc, "C")) then flags = flags + FLAG_ABIL1 end
    if LatchKey(FLAG_ABIL2, IsKeyDown(pc, "E")) then flags = flags + FLAG_ABIL2 end
    if LatchKey(FLAG_ULT, IsKeyDown(pc, "Q")) then flags = flags + FLAG_ULT end

    local slime = false
    local tagChecked = false
    local asc = GetPawnASC(pawn, pc)
    if asc and asc:IsValid() then
        pcall(function()
            slime = asc:HasMatchingGameplayTag({ TagName = FName("State.SlimeForm") }) == true
            tagChecked = true
        end)
        ScanLocalAbilityEdges(asc)
    end
    if not tagChecked then
        slime = IsKeyDown(pc, "LeftShift") or IsKeyDown(pc, "LeftControl")
    end
    if slime then flags = flags + FLAG_SLIME end

    local falling = false
    pcall(function()
        local mc = pawn.CharacterMovement
        if mc and mc:IsValid() then
            if mc.IsFalling then
                falling = (mc:IsFalling() == true)
            elseif mc.MovementMode ~= nil then
                falling = (tonumber(mc.MovementMode) == 3)
            end
        end
    end)
    if not falling then
        pcall(function()
            local v = pawn:GetVelocity()
            if v and math.abs(v.Z or 0) > 85.0 then falling = true end
        end)
    end
    if falling then flags = flags + FLAG_FALLING end

    return flags
end

local function BuildLocalPayload(pc, pawn)
    if isSpectator then
        return "0.00|0.00|0.00|0.00|0.00|0.00|0.00|0.00|2"
    end
    if not pawn or not pawn:IsValid() then
        return "0.00|0.00|0.00|0.00|0.00|0.00|0.00|0.00|8"
    end
    local flags = DetectLocalActionFlags(pc, pawn)
    local ok, payload = pcall(function()
        local loc = pawn:K2_GetActorLocation()
        local rot = pawn:K2_GetActorRotation()
        local vel = { X = 0, Y = 0, Z = 0 }
        pcall(function() vel = pawn:GetVelocity() end)
        local pitch = rot.Pitch or 0
        pcall(function()
            local ctrlRot = pc:GetControlRotation()
            if ctrlRot then pitch = ctrlRot.Pitch or pitch end
        end)
        return string.format("%.2f|%.2f|%.2f|%.2f|%.2f|%.2f|%.2f|%.2f|%d",
            loc.X or 0, loc.Y or 0, loc.Z or 0,
            rot.Yaw or 0, pitch or 0,
            vel.X or 0, vel.Y or 0, vel.Z or 0,
            flags)
    end)
    if ok and payload then return payload end
    return "0.00|0.00|0.00|0.00|0.00|0.00|0.00|0.00|0"
end

local function ParseRemotePeersList(listLine)
    local activeIds = {}
    local nowClock = os.clock()
    if listLine and #Trim(listLine) > 0 then
        for entry in string.gmatch(listLine, "([^;]+)") do
            local fields = {}
            for val in string.gmatch(entry, "([^,]+)") do
                fields[#fields + 1] = val
            end
            if #fields >= 14 then
                local cid = fields[1]
                activeIds[cid] = true
                local nx = tonumber(fields[6]) or 0
                local ny = tonumber(fields[7]) or 0
                local nz = tonumber(fields[8]) or 0
                local nyaw = tonumber(fields[9]) or 0
                local npitch = tonumber(fields[10]) or 0
                local nvx = tonumber(fields[11]) or 0
                local nvy = tonumber(fields[12]) or 0
                local nvz = tonumber(fields[13]) or 0
                local nflags = tonumber(fields[14]) or 0
                local nseq = tonumber(fields[15]) or 0
                local nageMs = tonumber(fields[16]) or 35
                local snapDt = math.max(0.020, math.min(0.140, nageMs / 1000.0))

                local existing = remotePlayers[cid]
                if not existing then
                    Log("Remote player joined arena sync: " .. tostring(fields[3] or cid) .. " (Hero=" .. tostring(fields[5]) .. ", Team=" .. tostring(fields[4]) .. ")")
                    remotePlayers[cid] = {
                        slot = tonumber(fields[2]) or 0,
                        name = fields[3] or "Player",
                        team = tonumber(fields[4]) or 0,
                        hero = fields[5] or "Basil",
                        prevX = nx, prevY = ny, prevZ = nz, prevYaw = nyaw,
                        renderX = nx, renderY = ny, renderZ = nz, renderYaw = nyaw,
                        renderVx = nvx, renderVy = nvy, renderVz = nvz,
                        x = nx, y = ny, z = nz,
                        yaw = nyaw, pitch = npitch,
                        vx = nvx, vy = nvy, vz = nvz,
                        flags = nflags,
                        seq = nseq,
                        snapClock = nowClock,
                        lastRecvClock = nowClock,
                        snapDt = snapDt,
                        snaps = {
                            { t = nowClock - RENDER_INTERP_DELAY, x = nx, y = ny, z = nz, yaw = nyaw, vx = nvx, vy = nvy, vz = nvz },
                            { t = nowClock, x = nx, y = ny, z = nz, yaw = nyaw, vx = nvx, vy = nvy, vz = nvz },
                        }
                    }
                else
                    local isNewSnap = (nseq == 0 and (nx ~= existing.x or ny ~= existing.y or nz ~= existing.z or nyaw ~= existing.yaw))
                        or (nseq > 0 and nseq ~= existing.seq)
                    existing.slot = tonumber(fields[2]) or existing.slot
                    existing.name = fields[3] or existing.name
                    existing.team = tonumber(fields[4]) or existing.team
                    existing.hero = fields[5] or existing.hero
                    existing.flags = nflags
                    existing.pitch = npitch
                    if isNewSnap then
                        local recvDt = math.max(0.014, math.min(0.250, nowClock - (existing.lastRecvClock or (nowClock - snapDt))))
                        local dx = nx - (existing.x or nx)
                        local dy = ny - (existing.y or ny)
                        local dz = nz - (existing.z or nz)
                        local distSq = dx * dx + dy * dy + dz * dz

                        -- Synthesize velocity from displacement when root-motion abilities/dashes report GetVelocity() == 0
                        if distSq < 360000.0 then
                            if (nvx * nvx + nvy * nvy) < 25.0 and (dx * dx + dy * dy) > 16.0 then
                                nvx = math.max(-1600.0, math.min(1600.0, dx / recvDt))
                                nvy = math.max(-1600.0, math.min(1600.0, dy / recvDt))
                            end
                            if math.abs(nvz) < 5.0 and math.abs(dz) > 10.0 then
                                nvz = math.max(-1600.0, math.min(1600.0, dz / recvDt))
                            end
                        end

                        local snaps = existing.snaps or {}
                        if distSq > 360000.0 or #snaps == 0 then
                            -- Large teleport/respawn (>6m): snap cleanly without lerp trail
                            snaps = {
                                { t = nowClock - RENDER_INTERP_DELAY, x = nx, y = ny, z = nz, yaw = nyaw, vx = nvx, vy = nvy, vz = nvz },
                                { t = nowClock, x = nx, y = ny, z = nz, yaw = nyaw, vx = nvx, vy = nvy, vz = nvz },
                            }
                            existing.renderX, existing.renderY, existing.renderZ, existing.renderYaw = nx, ny, nz, nyaw
                        else
                            local lastSnap = snaps[#snaps]
                            local renderCursor = nowClock - RENDER_INTERP_DELAY
                            if lastSnap and renderCursor > lastSnap.t and existing.renderX ~= nil then
                                -- Re-anchor from current rendered pose after a jitter stall so arrival never snaps backward
                                snaps[#snaps + 1] = {
                                    t = renderCursor,
                                    x = existing.renderX,
                                    y = existing.renderY,
                                    z = existing.renderZ,
                                    yaw = existing.renderYaw or existing.yaw,
                                    vx = existing.renderVx or nvx,
                                    vy = existing.renderVy or nvy,
                                    vz = existing.renderVz or nvz,
                                }
                            end
                            local effT = nowClock
                            if snaps[#snaps] and effT <= snaps[#snaps].t then
                                effT = snaps[#snaps].t + 0.005
                            end
                            snaps[#snaps + 1] = {
                                t = effT, x = nx, y = ny, z = nz, yaw = nyaw, vx = nvx, vy = nvy, vz = nvz
                            }
                            while #snaps > 6 do
                                table.remove(snaps, 1)
                            end
                        end

                        existing.snaps = snaps
                        existing.prevX = existing.renderX or existing.x
                        existing.prevY = existing.renderY or existing.y
                        existing.prevZ = existing.renderZ or existing.z
                        existing.prevYaw = existing.renderYaw or existing.yaw
                        existing.x = nx
                        existing.y = ny
                        existing.z = nz
                        existing.yaw = nyaw
                        existing.vx = nvx
                        existing.vy = nvy
                        existing.vz = nvz
                        existing.seq = nseq
                        existing.snapClock = nowClock
                        existing.lastRecvClock = nowClock
                        existing.snapDt = snapDt
                    end
                end
            end
        end
    end

    for cid, rp in pairs(remotePlayers) do
        if not activeIds[cid] then
            Log("Remote player disconnected: " .. tostring(rp.name or cid))
            local oldPawn = pawnAssignments[cid]
            if oldPawn and oldPawn:IsValid() then
                pcall(function() oldPawn:SetActorHiddenInGame(true) end)
                pcall(function() oldPawn:SetActorEnableCollision(false) end)
            end
            remotePlayers[cid] = nil
            pawnAssignments[cid] = nil
            proxyLastHP[cid] = nil
            proxyPrevFlags[cid] = nil
            proxyAirborne[cid] = nil
            proxyMorphState[cid] = nil
            proxyReplayOkTime[cid] = nil
            proxyBrainTick[cid] = nil
        end
    end
end

local function ExchangeStateWithBridge(localPayload)
    local outEvStr = ""
    if #pendingOutEvents > 0 then
        outEvStr = table.concat(pendingOutEvents, ";")
        pendingOutEvents = {}
    end

    -- 1. Primary: Zero-Disk In-Memory Named Pipe (includes live TEAM,HERO,MAP metadata)
    if EnsurePipes() then
        local lineToWrite = localPayload .. "|" .. outEvStr .. "|" .. pipeMetaToken .. "\n"
        local okIO, reply = pcall(function()
            txPipe:write(lineToWrite)
            txPipe:flush()
            return rxPipe:read("*l")
        end)
        if okIO and reply and #reply > 0 then
            -- Format: mySlot|roomCode|remoteList|inEvents
            local p1 = string.find(reply, "|", 1, true)
            local p2 = p1 and string.find(reply, "|", p1 + 1, true) or nil
            local p3 = p2 and string.find(reply, "|", p2 + 1, true) or nil
            if p1 and p2 then
                mySlot = tonumber(string.sub(reply, 1, p1 - 1)) or mySlot
                local rRoom = Trim(string.sub(reply, p1 + 1, p2 - 1))
                if #rRoom > 0 then myRoom = rRoom end
                local rList = p3 and string.sub(reply, p2 + 1, p3 - 1) or string.sub(reply, p2 + 1)
                local inEvs = p3 and Trim(string.sub(reply, p3 + 1)) or ""
                ParseRemotePeersList(rList)
                if #inEvs > 0 then
                    for ev in string.gmatch(inEvs, "([^;]+)") do
                        pendingInEvents[#pendingInEvents + 1] = ev
                    end
                end
                return
            end
        else
            ClosePipes()
        end
    end

    -- 2. Fallback: File IPC if pipe is temporarily reconnecting
    local lf = io.open(syncDir .. "\\local_state.txt", "w")
    if lf then
        lf:write(localPayload .. "\n")
        lf:close()
    end
    local rf = io.open(syncDir .. "\\remote_state.txt", "r")
    if rf then
        local sLine = rf:read("*l")
        local lLine = rf:read("*l")
        local rLine = rf:read("*l")
        rf:close()
        if sLine then mySlot = tonumber(Trim(sLine)) or mySlot end
        if rLine and #Trim(rLine) > 0 then myRoom = Trim(rLine) end
        ParseRemotePeersList(lLine)
    end
end

local function SenderFromEvId(evId)
    return (evId and evId:match("^([^_]+)_")) or ""
end

-- Activates the ability with the same asset token on a remote player's proxy pawn
local function ReplayAbilityOnProxy(cid, tok)
    local pawn = pawnAssignments[cid]
    if not pawn or not pawn:IsValid() then return false end
    local asc = GetPawnASC(pawn, nil)
    if not asc or not asc:IsValid() then return false end
    local activated = false
    local lowTok = string.lower(tok)
    ForEachAbilitySpec(asc, function(spec)
        if activated then return end
        local t = AbilityToken(spec)
        if t and string.lower(t) == lowTok then
            local okA, res = pcall(function() return asc:TryActivateAbility(spec.Handle, true) end)
            if okA and res then activated = true end
        end
    end)
    if activated then
        proxyReplayOkTime[cid] = os.clock()
        -- Auto-confirm proxy target-data abilities (e.g. Anise cone / ground target skills) so they don't hang in WaitTargetData
        ExecuteWithDelay(45, function()
            ExecuteInGameThread(function()
                pcall(function()
                    local pNow = pawnAssignments[cid]
                    if not pNow or not pNow:IsValid() then return end
                    local ascNow = GetPawnASC(pNow, nil)
                    if not ascNow or not ascNow:IsValid() then return end
                    local hasWaitingTarget = false
                    pcall(function()
                        local spawned = ascNow.SpawnedTargetActors
                        if spawned and spawned.ForEach then
                            spawned:ForEach(function(_, elem)
                                local ta = elem and elem.get and elem:get() or elem
                                if ta and ta:IsValid() and ta.OwningAbility and ta.OwningAbility:IsValid() then
                                    hasWaitingTarget = true
                                end
                            end)
                        end
                    end)
                    if hasWaitingTarget then
                        pcall(function() ascNow:TargetConfirm() end)
                    end
                end)
            end)
        end)
    end
    return activated
end

-- Reads the arena round state tag if the component exposes it; returns lowercase string or nil
local function GetRoundStateString()
    local result = nil
    pcall(function()
        local comp = FindFirstOf("SWArenaRoundsComponent")
        if comp and comp:IsValid() then
            local rs = comp.RoundState
            if rs ~= nil then
                local okS, s = pcall(function() return rs.TagName:ToString() end)
                if okS and s then result = string.lower(s) end
            end
        end
    end)
    return result
end

-- Everyone skips the buy-phase lobby at the same moment so the 10s RoundStarting countdown is shared
local function ApplyRoundGo(pc)
    if roundGoApplied then return end
    if not pc or not pc:IsValid() then return end
    roundGoApplied = true
    roundGoPending = false
    local rs = GetRoundStateString()
    local inLobby
    if rs then
        inLobby = string.find(rs, "roundlobby", 1, true) ~= nil
    else
        inLobby = (os.clock() - arenaLoadClock) < 27.0
    end
    if not inLobby then
        Log("Synced round GO received, but local round already past lobby (" .. tostring(rs) .. ")")
        return
    end
    Log("Synced round GO -> skipping buy lobby together (CHEAT_SkipRoundState)")
    pcall(function()
        local ksl = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
        if ksl and ksl:IsValid() then
            ksl:ExecuteConsoleCommand(pc, "CHEAT_SkipRoundState", pc)
        end
    end)
end

-- Pull GO events out early so they survive while this client is still loading the arena
local function ExtractRoundGoEvents()
    if #pendingInEvents == 0 then return end
    local keep = {}
    for _, ev in ipairs(pendingInEvents) do
        if string.sub(ev, 1, 3) == "GO," then
            local parts = {}
            for tok in string.gmatch(ev, "([^,]+)") do parts[#parts + 1] = tok end
            local evId = parts[2] or ""
            local goMap = parts[4] or ""
            if not handledInEventIds[evId] then
                handledInEventIds[evId] = true
                if goMap == "" or lastWrittenMap == "" or string.lower(goMap) == string.lower(lastWrittenMap) then
                    roundGoPending = true
                end
            end
        else
            keep[#keep + 1] = ev
        end
    end
    pendingInEvents = keep
end

local function ProcessInboundCombatEvents(pc, localPawn)
    if #pendingInEvents == 0 then return end
    local events = pendingInEvents
    pendingInEvents = {}
    if not pc or not pc:IsValid() then return end

    local ksl = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")

    for _, ev in ipairs(events) do
        local parts = {}
        for tok in string.gmatch(ev, "([^,]+)") do
            parts[#parts + 1] = tok
        end
        local evType = parts[1]
        local evId = parts[2] or ""
        if #parts >= 4 and not handledInEventIds[evId] then
            handledInEventIds[evId] = true
            handledInEventCount = handledInEventCount + 1
            if handledInEventCount > 512 then
                handledInEventIds = { [evId] = true }
                handledInEventCount = 1
            end
            local sender = SenderFromEvId(evId)

            if evType == "HOST" then
                local becomeHost = (parts[4] == "1")
                if becomeHost ~= isHost then
                    isHost = becomeHost
                    Log("Host authority updated by P2P Bridge -> isHost=" .. tostring(isHost))
                end

            elseif evType == "TEAM" then
                local newAuth = tonumber(parts[4]) or -1
                if (newAuth == 0 or newAuth == 1 or newAuth == 2) and newAuth ~= myAuthTeam then
                    myAuthTeam = newAuth
                    isSpectator = (myTeam == 2) or (myTeam == -1 and myAuthTeam == 2)
                    Log("Authoritative P2P team updated -> authTeam=" .. tostring(myAuthTeam))
                end

            elseif evType == "ABL" then
                local tok = parts[4]
                if remotePlayers[sender] and tok and #tok > 0 then
                    ReplayAbilityOnProxy(sender, tok)
                end

            elseif evType == "DMG" and localPawn and localPawn:IsValid() and ksl and ksl:IsValid() then
                local amount = tonumber(parts[4]) or 0
                -- Victim-side / Hybrid deduplication: if a replayed proxy shot already damaged us
                -- natively within the last 450ms, deduct that native HP drop so hits never double-apply.
                local lastOk = proxyReplayOkTime[sender]
                if damageMode == "VICTIM" and lastOk and (os.clock() - lastOk) < 3.0 then
                    amount = 0
                elseif recentNativeDmg > 0 and (os.clock() - recentNativeDmgClock) <= 0.45 then
                    local absorbed = math.min(amount, recentNativeDmg)
                    amount = amount - absorbed
                    recentNativeDmg = math.max(0, recentNativeDmg - absorbed)
                end
                if amount >= 1 then
                    if amount > 2000 then amount = 2000 end
                    local intAmt = math.floor(amount)
                    pendingSelfDmgCredit = pendingSelfDmgCredit + intAmt
                    Log(string.format("PvP Hit Received! Taking %d damage (ev=%s)", intAmt, evId))
                    pcall(function()
                        ksl:ExecuteConsoleCommand(pc, "CHEAT_SelfDamage " .. tostring(intAmt), pc)
                    end)
                end
            end
        end
    end
end

local function ExtractTeamKeyAndNumber(val)
    if val == nil then return nil, -1 end
    local tp = type(val)
    if tp == "number" then
        if val >= 0 then
            local norm = val
            if val == 1 or val == 2 then
                -- Keep raw key distinct while also supporting 0/1 normalization if needed
                return "num:" .. tostring(val), val
            end
            return "num:" .. tostring(val), norm
        end
        return nil, -1
    end
    local key = nil
    local num = -1
    pcall(function()
        if val.IsValid and val:IsValid() then
            pcall(function()
                if val.TeamIndex ~= nil then num = tonumber(val.TeamIndex) or -1 end
                if num < 0 and val.TeamId ~= nil then num = tonumber(val.TeamId) or -1 end
            end)
            local okF, fn = pcall(function() return val:GetFullName() end)
            if okF and fn and #fn > 0 then
                key = "obj:" .. fn
            end
        elseif val.TeamId ~= nil then
            num = tonumber(val.TeamId) or -1
        end
    end)
    if not key and num >= 0 then
        key = "num:" .. tostring(num)
    end
    return key, num
end

local function GetRawPawnTeamKey(pawn)
    if not pawn or not pawn:IsValid() then return nil, -1 end
    local key, num = nil, -1
    local function tryVal(v)
        if key then return end
        local k, n = ExtractTeamKeyAndNumber(v)
        if k then key, num = k, n end
    end
    pcall(function() if pawn.GetTeam then tryVal(pawn:GetTeam()) end end)
    pcall(function()
        local ps = pawn.PlayerState
        if ps and ps:IsValid() then
            if ps.GetTeam then pcall(function() tryVal(ps:GetTeam()) end) end
            if not key and ps.TeamId ~= nil then tryVal(ps.TeamId) end
            if not key and ps.TeamIndex ~= nil then tryVal(ps.TeamIndex) end
            if not key and ps.GetTeamId then pcall(function() tryVal(ps:GetTeamId()) end) end
        end
    end)
    pcall(function()
        local ctrl = pawn.Controller
        if ctrl and ctrl:IsValid() then
            if ctrl.GetTeam then pcall(function() tryVal(ctrl:GetTeam()) end) end
            if not key and ctrl.TeamComponent and ctrl.TeamComponent:IsValid() then
                tryVal(ctrl.TeamComponent.TeamId)
            end
        end
    end)
    return key, num
end

-- SLiMECORE UE5 ATeamState / CHEAT_SetTeam uses 1-based team IDs (1 = Blue, 2 = Red),
-- while P2P Room protocol & launcher use 0-based team IDs (0 = Blue, 1 = Red, 2 = Spectator).
local function NativeTeamToRoomTeam(nativeNum)
    if nativeNum == 1 then return 0 end
    if nativeNum == 2 then return 1 end
    if nativeNum == 0 then return 0 end
    return -1
end

local function GetPawnTeam(pawn)
    local _, num = GetRawPawnTeamKey(pawn)
    return NativeTeamToRoomTeam(num)
end

local function ForcePawnTeam(pawn, targetRoomTeam)
    if not pawn or not pawn:IsValid() then return end
    local nativeTeam = (targetRoomTeam == 0 or targetRoomTeam == 1) and (targetRoomTeam + 1) or targetRoomTeam
    pcall(function()
        local ps = pawn.PlayerState
        if ps and ps:IsValid() and ps.TeamId ~= nil then
            ps.TeamId = nativeTeam
        end
    end)
    pcall(function()
        if pawn.TeamComponent and pawn.TeamComponent:IsValid() and pawn.TeamComponent.TeamId ~= nil then
            pawn.TeamComponent.TeamId = nativeTeam
        end
    end)
    pcall(function()
        if pawn.SetTeamHueBasedOnAffiliation then
            pawn:SetTeamHueBasedOnAffiliation()
        end
    end)
end

local function EnsureLocalArenaTeamApplied(pc, localPawn)
    if isSpectator or not pc or not pc:IsValid() or not localPawn or not localPawn:IsValid() then return end
    local effTeam = GetEffectiveLocalTeam()
    if effTeam ~= 0 and effTeam ~= 1 then return end
    if appliedArenaTeam == effTeam then return end
    if (os.clock() - appliedArenaTeamClock) < 2.0 then return end
    appliedArenaTeam = effTeam
    appliedArenaTeamClock = os.clock()
    local ueTeamId = effTeam + 1 -- 0 -> CHEAT_SetTeam 1 (Blue), 1 -> CHEAT_SetTeam 2 (Red)
    pcall(function()
        local ksl = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
        if ksl and ksl:IsValid() then
            Log(string.format("Applying authoritative PvP team -> CHEAT_SetTeam %d (roomTeam=%d, slot=%d)", ueTeamId, effTeam, mySlot))
            ksl:ExecuteConsoleCommand(pc, "CHEAT_SetTeam " .. tostring(ueTeamId), pc)
        end
    end)
end

local KNOWN_HERO_TOKENS = {
    { tok = "perfectcell", name = "PerfectCell" },
    { tok = "hercule",     name = "Hercule" },
    { tok = "scanner",     name = "Scanner" },
    { tok = "calico",      name = "Calico" },
    { tok = "cilantro",    name = "Knight" },
    { tok = "selector",    name = "Selector" },
    { tok = "anise",       name = "Anise" },
    { tok = "toxic",       name = "Toxic" },
    { tok = "knight",      name = "Knight" },
    { tok = "buster",      name = "Buster" },
    { tok = "operator",    name = "Operator" },
    { tok = "marker",      name = "Marker" },
    { tok = "sniper",      name = "Sniper" },
    { tok = "glutton",     name = "Glutton" },
    { tok = "juno",        name = "Juno" },
    { tok = "arms",        name = "Arms" },
    { tok = "rem",         name = "Rem" },
    { tok = "basil",       name = "Basil" },
}

local HERO_PAWNDATA_PATHS = {
    anise       = "/Game/Characters/Heroes/Anise/PawnData_Anise.PawnData_Anise",
    basil       = "/Game/Characters/Heroes/Basil/PawnData_Basil.PawnData_Basil",
    calico      = "/Game/Characters/Heroes/Calico/PawnData_Calico.PawnData_Calico",
    knight      = "/Game/Characters/Heroes/Cilantro/PawnData_Knight.PawnData_Knight",
    scanner     = "/Game/Characters/Heroes/Scanner/PawnData_Scanner.PawnData_Scanner",
    selector    = "/Game/Characters/Heroes/Selector/PawnData_Selector.PawnData_Selector",
    toxic       = "/Game/Characters/Heroes/ToxicPersonality/PawnData_ToxicPersonality.PawnData_ToxicPersonality",
    operator    = "/Game/Characters/Heroes/Operator/PawnData_Operator.PawnData_Operator",
    arms        = "/Game/Characters/Heroes/Arms/PawnData_Arms.PawnData_Arms",
    buster      = "/Game/Characters/Heroes/Buster/PawnData_Buster.PawnData_Buster",
    glutton     = "/Game/Characters/Heroes/Glutton/PawnData_Glutton.PawnData_Glutton",
    marker      = "/Game/Characters/Heroes/Marker/PawnData_Marker.PawnData_Marker",
    hercule     = "/Game/Characters/Heroes/Hercule/PawnData_Hercule.PawnData_Hercule",
    perfectcell = "/Game/Characters/Heroes/PerfectCell/PawnData_PerfectCell.PawnData_PerfectCell",
    rem         = "/Game/Characters/Heroes/Rem/PawnData_Rem.PawnData_Rem",
    juno        = "/Game/Characters/Heroes/Juno/PawnData_Juno.PawnData_Juno",
}

local HERO_BP_PACKAGES = {
    anise       = "/Game/Characters/Heroes/Anise/BP_Anise",
    basil       = "/Game/Characters/Heroes/Basil/BP_Basil",
    calico      = "/Game/Characters/Heroes/Calico/BP_Calico",
    knight      = "/Game/Characters/Heroes/Cilantro/BP_Knight",
    scanner     = "/Game/Characters/Heroes/Scanner/BP_Scanner",
    selector    = "/Game/Characters/Heroes/Selector/BP_Selector",
    toxic       = "/Game/Characters/Heroes/ToxicPersonality/BP_Toxic",
    operator    = "/Game/Characters/Heroes/Operator/BP_Operator_Eh",
    arms        = "/Game/Characters/Heroes/Arms/BP_Arms_Eh",
    buster      = "/Game/Characters/Heroes/Buster/BP_Buster_Eh",
    glutton     = "/Game/Characters/Heroes/Glutton/BP_Glutton",
    marker      = "/Game/Characters/Heroes/Marker/BP_Marker",
    hercule     = "/Game/Characters/Heroes/Hercule/BP_Hercule",
    perfectcell = "/Game/Characters/Heroes/PerfectCell/BP_PerfectCell",
    rem         = "/Game/Characters/Heroes/Rem/BP_Rem",
    juno        = "/Game/Characters/Heroes/Juno/BP_Juno",
}

local function DetectLocalHeroName(pawn)
    if not pawn or not pawn:IsValid() then return nil end
    local ok, fn = pcall(function() return pawn:GetFullName() end)
    if not ok or not fn then return nil end
    local low = string.lower(fn)
    for _, entry in ipairs(KNOWN_HERO_TOKENS) do
        if string.find(low, entry.tok, 1, true) then
            return entry.name
        end
    end
    return nil
end

local function UpdateLocalMetaFile(localPawn, pc, inArena)
    if not inArena then
        if liveDetectedTeam ~= nil or liveDetectedHero ~= nil then
            liveDetectedTeam = nil
            liveDetectedHero = nil
        end
        return
    end
    if isSpectator then return end
    -- Only adopt in-game detected team if manual team wasn't locked AND authoritative arena team already settled (>3.5s)
    local allowLiveTeamAdopt = (appliedArenaTeam ~= nil) and ((os.clock() - appliedArenaTeamClock) > 3.5)
    local detTeam = nil
    if allowLiveTeamAdopt then
        if localPawn and localPawn:IsValid() then
            local t = GetPawnTeam(localPawn)
            if t == 0 or t == 1 then detTeam = t end
        end
        if detTeam == nil and pc and pc:IsValid() then
            pcall(function()
                local ps = pc.PlayerState
                if ps and ps:IsValid() and ps.TeamId ~= nil then
                    local t = NativeTeamToRoomTeam(tonumber(ps.TeamId) or -1)
                    if t == 0 or t == 1 then detTeam = t end
                end
            end)
        end
    end
    local detHero = DetectLocalHeroName(localPawn)
    if detTeam ~= nil then
        liveDetectedTeam = detTeam
        if myTeam >= 0 then
            myTeam = detTeam
        end
    end
    if detHero ~= nil then
        liveDetectedHero = detHero
        myHero = detHero
    end
    local effTeam = GetEffectiveLocalTeam()
    local effHero = (liveDetectedHero ~= nil and #liveDetectedHero > 0) and liveDetectedHero or myHero
    local metaTeamReport = (liveDetectedTeam ~= nil) and liveDetectedTeam or myTeam
    pipeMetaToken = string.format("%d,%s,%s", metaTeamReport, tostring(effHero or "Basil"), tostring(lastWrittenMap or ""))
    local metaSnap = string.format("TEAM=%d\nHERO=%s\n", effTeam, tostring(effHero or "Basil"))
    if metaSnap ~= lastWrittenMeta then
        lastWrittenMeta = metaSnap
        pcall(function()
            local mf = io.open(syncDir .. "\\local_meta.txt", "w")
            if mf then
                mf:write(metaSnap)
                mf:close()
            end
        end)
        Log(string.format("Updated live meta -> TEAM=%d HERO=%s (pipe=%s)", effTeam, tostring(effHero), tostring(txPipe ~= nil)))
    end
end

local function HeroToClassToken(heroName)
    local h = string.lower(Trim(heroName or ""))
    if h == "claypool" or h == "klaypool" or h == "knight" or h == "cilantro" then return "knight" end
    if h == "nova" or h == "selector" or h == "hatch" then return "selector" end
    if h == "fugu" or h == "toxic" or h == "toxicpersonality" then return "toxic" end
    if h == "pop" or h == "buster" then return "buster" end
    if h == "vandal" or h == "anise" then return "anise" end
    if h == "momo" or h == "calico" then return "calico" end
    if h == "lyth" or h == "basil" then return "basil" end
    if h == "miku" or h == "glutton" then return "glutton" end
    if h == "cell" or h == "perfectcell" or h == "perfect cell" then return "perfectcell" end
    if #h > 0 then return h end
    return "basil"
end

local function PawnMatchesHero(pawn, heroName)
    if not pawn or not pawn:IsValid() then return false end
    local ok, fn = pcall(function() return pawn:GetFullName() end)
    if not ok or not fn then return false end
    local heroTok = HeroToClassToken(heroName)
    return string.find(string.lower(fn), heroTok, 1, true) ~= nil
end

local function FindOrLoadAssetObject(objPath)
    if not objPath or #objPath == 0 then return nil end
    local obj = nil
    pcall(function() obj = StaticFindObject(objPath) end)
    if obj and obj:IsValid() then return obj end
    local pkgPath = objPath:match("^([^%.]+)") or objPath
    pcall(function()
        if LoadAsset then
            LoadAsset(pkgPath)
        end
    end)
    pcall(function() obj = StaticFindObject(objPath) end)
    if obj and obj:IsValid() then return obj end
    return nil
end

local function FindPawnDataComponentForPlayerState(ps)
    if not ps or not ps:IsValid() then return nil end
    local found = nil
    pcall(function()
        if ps.PawnDataComponent and ps.PawnDataComponent:IsValid() then
            found = ps.PawnDataComponent
        end
    end)
    if found then return found end
    local psFn = ""
    pcall(function() psFn = ps:GetFullName() end)
    if psFn == "" then return nil end
    pcall(function()
        local comps = FindAllOf("SWPawnDataComponent")
        if comps then
            for _, c in ipairs(comps) do
                if c and c:IsValid() then
                    local okO, own = pcall(function() return c:GetOwner() end)
                    if okO and own and own:IsValid() then
                        local okF, ofn = pcall(function() return own:GetFullName() end)
                        if okF and ofn == psFn then
                            found = c
                            break
                        end
                    end
                end
            end
        end
    end)
    return found
end

-- Morphs a spare AI bot into the exact Hero class selected by the remote player (e.g. Nova -> PawnData_Selector -> BP_Selector_C)
-- when Meta_Assault_AI's random 5-bot pool did not spawn that Hero or when the player switches Heroes in the Locker Room.
local function TryMorphProxyToHero(cid, pawn, heroName)
    if not pawn or not pawn:IsValid() then return pawn end
    local heroTok = HeroToClassToken(heroName)
    if PawnMatchesHero(pawn, heroName) then return pawn end

    local pdPath = HERO_PAWNDATA_PATHS[heroTok]
    if not pdPath then return pawn end

    local nowC = os.clock()
    local st = proxyMorphState[cid]
    if not st or st.tok ~= heroTok then
        st = { tok = heroTok, attempts = 0, lastClock = -999, ctrl = nil }
        proxyMorphState[cid] = st
    end
    if st.attempts >= 3 or (nowC - st.lastClock) < 2.0 then
        return pawn
    end
    st.attempts = st.attempts + 1
    st.lastClock = nowC

    local bpPkg = HERO_BP_PACKAGES[heroTok]
    if bpPkg then
        pcall(function()
            if LoadAsset then LoadAsset(bpPkg) end
        end)
    end
    local pdObj = FindOrLoadAssetObject(pdPath)
    if not pdObj or not pdObj:IsValid() then
        Log(string.format("Hero morph skipped for %s: PawnData asset not found (%s)", tostring(heroName), pdPath))
        return pawn
    end

    local ctrl = nil
    local ps = nil
    pcall(function() ctrl = pawn.Controller end)
    if (not ctrl or not ctrl:IsValid()) and st.ctrl and st.ctrl:IsValid() then
        ctrl = st.ctrl
    end
    pcall(function() ps = pawn.PlayerState end)
    if (not ps or not ps:IsValid()) and ctrl and ctrl:IsValid() then
        pcall(function() ps = ctrl.PlayerState end)
    end
    if not ctrl or not ctrl:IsValid() or not ps or not ps:IsValid() then
        return pawn
    end
    st.ctrl = ctrl

    local pdComp = FindPawnDataComponentForPlayerState(ps)
    if not pdComp or not pdComp:IsValid() then
        return pawn
    end

    -- Ensure actor + controller ticking is enabled before requesting class swap / respawn
    pcall(function() pawn:SetActorTickEnabled(true) end)
    pcall(function() ctrl:SetActorTickEnabled(true) end)
    pcall(function() pdComp.AllowClassSwaps = true end)

    -- 1. Try native RequestClassChange(ClassToChangeTo, bTryRestartTryPlayer=true)
    pcall(function() pdComp:RequestClassChange(pdObj, true) end)

    local newPawn = nil
    pcall(function() newPawn = ctrl.Pawn end)
    if newPawn and newPawn:IsValid() and PawnMatchesHero(newPawn, heroName) then
        if pawn and pawn:IsValid() and pawn ~= newPawn then
            pcall(function() pawn:SetActorHiddenInGame(true) end)
            pcall(function() pawn:SetActorEnableCollision(false) end)
        end
        Log(string.format("Morphed PvP proxy to exact hero %s (%s) via RequestClassChange!", tostring(heroName), heroTok))
        return newPawn
    end

    -- 2. Fallback (e.g. after LockerRoom closes): direct SetPawnData + GameModeBase:RestartPlayer(ctrl)
    pcall(function() pdComp:SetPawnData(pdObj) end)
    pcall(function()
        local gms = FindAllOf("GameModeBase")
        if gms then
            for _, gm in ipairs(gms) do
                if gm and gm:IsValid() then
                    local okG, gfn = pcall(function() return gm:GetFullName() end)
                    if okG and gfn and not string.find(gfn, "Default__", 1, true) then
                        if pawn and pawn:IsValid() then
                            pcall(function() ctrl:UnPossess() end)
                            pcall(function() pawn:SetActorHiddenInGame(true) end)
                            pcall(function() pawn:SetActorEnableCollision(false) end)
                            pcall(function() pawn:K2_DestroyActor() end)
                        end
                        pcall(function() gm:RestartPlayer(ctrl) end)
                        break
                    end
                end
            end
        end
    end)

    newPawn = nil
    pcall(function() newPawn = ctrl.Pawn end)
    if newPawn and newPawn:IsValid() then
        Log(string.format("Morphed PvP proxy to exact hero %s (%s) via SetPawnData+RestartPlayer!", tostring(heroName), heroTok))
        return newPawn
    end
    return nil
end

local function DisableAIOnPawn(pawn)
    if not pawn or not pawn:IsValid() then return end
    local okFn, fn = pcall(function() return pawn:GetFullName() end)
    if not okFn or not fn then return end

    if not aiDisabledPawns[fn] then
        pcall(function()
            local ctrl = pawn.Controller
            if ctrl and ctrl:IsValid() then
                pcall(function() ctrl:StopMovement() end)
                pcall(function()
                    local brain = ctrl.BrainComponent
                    if brain and brain:IsValid() then
                        brain:StopLogic("SLiMECORE_OnlineSync_PvP")
                    end
                end)
                -- Keep the controller possessed: GAS abilities (fire/abilities/ult) need an
                -- owning controller to activate and aim. Only the AI brain is stopped.
                pcall(function() ctrl:K2_ClearFocus() end)
            end
        end)
        aiDisabledPawns[fn] = true
    end
end

-- Re-stops the AI brain periodically and points the proxy's controller where the remote player aims
local function DriveProxyController(cid, pawn, rp)
    pcall(function()
        local ctrl = pawn.Controller
        if not ctrl or not ctrl:IsValid() then
            pcall(function() pawn:SpawnDefaultController() end)
            ctrl = pawn.Controller
            if ctrl and ctrl:IsValid() then
                proxyBrainTick[cid] = -999
            end
        end
        if not ctrl or not ctrl:IsValid() then return end
        if (tickCounter - (proxyBrainTick[cid] or -999)) >= 30 then
            proxyBrainTick[cid] = tickCounter
            pcall(function()
                local brain = ctrl.BrainComponent
                if brain and brain:IsValid() then
                    brain:StopLogic("SLiMECORE_OnlineSync_PvP")
                end
            end)
            pcall(function() ctrl:StopMovement() end)
            pcall(function() ctrl:K2_ClearFocus() end)
        end
        pcall(function()
            ctrl:SetControlRotation({ Pitch = rp.pitch or 0.0, Yaw = rp.yaw or 0.0, Roll = 0.0 })
        end)
    end)
end

local function SetPawnActiveVisibility(pawn, visible)
    if not pawn or not pawn:IsValid() then return end
    local fn = nil
    pcall(function() fn = pawn:GetFullName() end)
    local changed = (fn == nil) or (pawnVisCache[fn] ~= visible)
    if fn then pawnVisCache[fn] = visible end

    if changed then
        pcall(function() pawn:SetActorHiddenInGame(not visible) end)
        pcall(function() pawn:SetActorEnableCollision(visible) end)
        pcall(function() pawn:SetActorTickEnabled(visible) end)
        pcall(function()
            local ctrl = pawn.Controller
            if ctrl and ctrl:IsValid() then
                local isLoc = false
                pcall(function() if ctrl.IsLocalController then isLoc = (ctrl:IsLocalController() == true) end end)
                if not isLoc then
                    pcall(function()
                        local brain = ctrl.BrainComponent
                        if brain and brain:IsValid() then
                            brain:StopLogic("SLiMECORE_OnlineSync_PvP")
                        end
                    end)
                    pcall(function() ctrl:SetActorTickEnabled(visible) end)
                end
            end
        end)
    end

    pcall(function()
        local mc = pawn.CharacterMovement
        if mc and mc:IsValid() then
            mc.GravityScale = 0.0
            if not visible then
                mc.Velocity = { X = 0.0, Y = 0.0, Z = 0.0 }
                pcall(function() mc.Acceleration = { X = 0.0, Y = 0.0, Z = 0.0 } end)
            end
        end
    end)
end

local function GatherSpareHeroPawns(localPawn)
    local localFn = ""
    local localTeamKey = nil
    local localLoc = nil
    if not isSpectator and localPawn and localPawn:IsValid() then
        pcall(function() localFn = localPawn:GetFullName() end)
        localTeamKey = GetRawPawnTeamKey(localPawn)
        pcall(function() localLoc = localPawn:K2_GetActorLocation() end)
    end

    local usedFns = {}
    for _, p in pairs(pawnAssignments) do
        if p and p:IsValid() then
            pcall(function() usedFns[p:GetFullName()] = true end)
        end
    end

    local spares = {}
    local pawns = FindAllOf("SWHeroCharacter")
    if not pawns or #pawns == 0 then
        pawns = FindAllOf("Character")
    end
    if not pawns then return spares end

    for _, p in ipairs(pawns) do
        if p and p:IsValid() then
            local ok, fn = pcall(function() return p:GetFullName() end)
            if ok and fn and not string.find(fn, "Default__") and fn ~= localFn and not usedFns[fn] then
                local hp = GetPawnHP(p, nil)
                if hp == nil or hp > 0.5 then
                    local rawKey, teamNum = GetRawPawnTeamKey(p)
                    local isEnemyToLocal = nil
                    if localTeamKey and rawKey then
                        isEnemyToLocal = (rawKey ~= localTeamKey)
                    elseif localLoc then
                        pcall(function()
                            local bloc = p:K2_GetActorLocation()
                            if bloc then
                                local dx = (bloc.X or 0) - (localLoc.X or 0)
                                local dy = (bloc.Y or 0) - (localLoc.Y or 0)
                                -- Opposite spawn base is >45m away horizontally
                                isEnemyToLocal = ((dx * dx + dy * dy) > 20250000.0)
                            end
                        end)
                    end
                    spares[#spares + 1] = {
                        pawn = p,
                        fn = fn,
                        team = teamNum,
                        rawTeamKey = rawKey,
                        isEnemyToLocal = isEnemyToLocal,
                    }
                end
            end
        end
    end
    return spares
end

local function PickBestProxyPawn(spares, rp)
    local heroTok = HeroToClassToken(rp.hero)
    local effMyTeam = GetEffectiveLocalTeam()
    local wantEnemy = (not isSpectator) and (rp.team ~= effMyTeam)
    local bestIdx = nil
    local bestScore = -999
    for i, entry in ipairs(spares) do
        local score = 0
        local lowFn = string.lower(entry.fn)
        -- Strongly prioritize correct friendly vs enemy affiliation so enemy health bars are Red and shootable
        if not isSpectator and entry.isEnemyToLocal ~= nil then
            if entry.isEnemyToLocal == wantEnemy then
                score = score + 40
            else
                score = score - 40
            end
        elseif entry.team == rp.team and entry.team >= 0 then
            score = score + 20
        elseif effMyTeam >= 0 and rp.team ~= effMyTeam and entry.team ~= effMyTeam and entry.team >= 0 then
            score = score + 18
        end
        if string.find(lowFn, heroTok, 1, true) then
            score = score + 55
        end
        if score > bestScore then
            bestScore = score
            bestIdx = i
        end
    end
    if bestIdx then
        local chosen = spares[bestIdx]
        table.remove(spares, bestIdx)
        return chosen.pawn, chosen.fn
    end
    return nil, nil
end

local function SuppressUnassignedWanderingBots(localPawn)
    local spares = GatherSpareHeroPawns(localPawn)
    for _, entry in ipairs(spares) do
        DisableAIOnPawn(entry.pawn)
        if not parkedBotPawns[entry.fn] then
            SetPawnActiveVisibility(entry.pawn, false)
            pcall(function()
                local cur = entry.pawn:K2_GetActorLocation()
                entry.pawn:K2_SetActorLocation({ X = cur.X or 0.0, Y = cur.Y or 0.0, Z = -15000.0 }, false, {}, true)
            end)
            parkedBotPawns[entry.fn] = true
        end
    end
end

local function DetectMapFromObject(obj)
    if not obj or not obj:IsValid() then return "" end
    local ok, fn = pcall(function() return obj:GetFullName() end)
    if not ok or not fn then return "" end
    return fn:match("(/Game/[^%.%s:]+)") or ""
end

local function UpdateCurrentMapFile(pc)
    local curMap = DetectMapFromObject(pc)
    if curMap ~= "" and curMap ~= lastWrittenMap then
        lastWrittenMap = curMap
        botSpawnAttemptsForMap = 0
        pawnAssignments = {}
        proxyLastHP = {}
        proxyPrevFlags = {}
        proxyAirborne = {}
        proxyMorphState = {}
        pawnVisCache = {}
        aiDisabledPawns = {}
        parkedBotPawns = {}
        proxyReplayOkTime = {}
        proxyBrainTick = {}
        appliedArenaTeam = nil
        localPrevActive = {}
        localAbilitySeeded = false
        handledInEventIds = {}
        handledInEventCount = 0
        localLastHP = nil
        pendingSelfDmgCredit = 0
        recentNativeDmg = 0
        arenaLoadClock = os.clock()
        roundGoSent = false
        roundGoApplied = false
        roundGoPending = false
        pipeMetaToken = string.format("%d,%s,%s", myTeam, tostring(myHero or "Basil"), tostring(curMap))
        Log("Active map changed -> " .. curMap)
        pcall(function()
            local f = io.open(syncDir .. "\\current_map.txt", "w")
            if f then
                f:write(curMap .. "\n")
                f:close()
            end
        end)
    end
    return curMap
end

local function TrySpawnProxyBots(pc)
    if botSpawnAttemptsForMap >= 3 then return end
    if (tickCounter - lastBotSpawnTick) < 180 then return end
    lastBotSpawnTick = tickCounter
    botSpawnAttemptsForMap = botSpawnAttemptsForMap + 1
    pcall(function()
        local ksl = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
        if ksl and ksl:IsValid() and pc and pc:IsValid() then
            Log("Spawning proxy bodies for PvP players (attempt " .. tostring(botSpawnAttemptsForMap) .. ")...")
            ksl:ExecuteConsoleCommand(pc, "CHEAT_AddBotsToMatch 2", pc)
        end
    end)
end

local function TryTriggerProxyFireVFX(cid, pawn)
    -- Only used as a fallback when exact ability replay isn't working for this player
    local lastOk = proxyReplayOkTime[cid]
    if lastOk and (os.clock() - lastOk) < 3.0 then return end
    local asc = GetPawnASC(pawn, nil)
    if not asc or not asc:IsValid() then return end
    local done = false
    ForEachAbilitySpec(asc, function(spec)
        if done then return end
        local tok = AbilityToken(spec)
        if tok then
            local low = string.lower(tok)
            if string.find(low, "primary", 1, true) or string.find(low, "fire", 1, true) then
                local okA, res = pcall(function() return asc:TryActivateAbility(spec.Handle, true) end)
                if okA and res then done = true end
            end
        end
    end)
end

local function SyncProxySlimeFormVisual(pawn, wantSlime)
    local asc = GetPawnASC(pawn, nil)
    if not asc or not asc:IsValid() then return end
    local isSlimeNow = false
    local okT = pcall(function()
        isSlimeNow = asc:HasMatchingGameplayTag({ TagName = FName("State.SlimeForm") }) == true
    end)
    if not okT or isSlimeNow == wantSlime then return end
    ForEachAbilitySpec(asc, function(spec)
        local tok = AbilityToken(spec)
        if tok and string.find(string.lower(tok), "toggleslimeform", 1, true) then
            pcall(function() asc:TryActivateAbility(spec.Handle, true) end)
        end
    end)
end

local function ShortestAngleLerp(a, b, t)
    local diff = ((b - a + 540.0) % 360.0) - 180.0
    return a + diff * t
end

local function InterpolateRemoteProxiesVisual()
    local nowC = os.clock()
    local renderTime = nowC - RENDER_INTERP_DELAY

    for cid, rp in pairs(remotePlayers) do
        local remoteDead = ((math.floor((rp.flags or 0) / FLAG_DEAD) % 2) == 1)
        local pawn = pawnAssignments[cid]
        if pawn and pawn:IsValid() and not remoteDead and (rp.x ~= 0 or rp.y ~= 0 or rp.z ~= 0) then
            pcall(function()
                local snaps = rp.snaps
                local interpX, interpY, interpZ = rp.x, rp.y, rp.z
                local interpYaw = rp.yaw or 0.0
                local interpVx, interpVy, interpVz = rp.vx or 0.0, rp.vy or 0.0, rp.vz or 0.0

                if snaps and #snaps >= 2 then
                    local firstS = snaps[1]
                    local lastS = snaps[#snaps]
                    if renderTime <= firstS.t then
                        interpX, interpY, interpZ = firstS.x, firstS.y, firstS.z
                        interpYaw = firstS.yaw
                        interpVx, interpVy, interpVz = firstS.vx, firstS.vy, firstS.vz
                    elseif renderTime >= lastS.t then
                        local extraDt = math.min(0.065, renderTime - lastS.t)
                        -- Gently damp coasting velocity so jitter pauses never overshoot sharply
                        local damp = math.max(0.25, 1.0 - (extraDt * 8.0))
                        interpVx = (lastS.vx or 0.0) * damp
                        interpVy = (lastS.vy or 0.0) * damp
                        interpVz = (lastS.vz or 0.0) * damp
                        interpX = lastS.x + interpVx * extraDt
                        interpY = lastS.y + interpVy * extraDt
                        interpZ = lastS.z + interpVz * extraDt
                        interpYaw = lastS.yaw
                    else
                        for i = 1, (#snaps - 1) do
                            local s0 = snaps[i]
                            local s1 = snaps[i + 1]
                            if renderTime >= s0.t and renderTime <= s1.t then
                                local span = math.max(0.004, s1.t - s0.t)
                                local alpha = math.max(0.0, math.min(1.0, (renderTime - s0.t) / span))
                                interpX = s0.x + (s1.x - s0.x) * alpha
                                interpY = s0.y + (s1.y - s0.y) * alpha
                                interpZ = s0.z + (s1.z - s0.z) * alpha
                                interpYaw = ShortestAngleLerp(s0.yaw or 0.0, s1.yaw or 0.0, alpha)
                                interpVx = (s0.vx or 0.0) + ((s1.vx or 0.0) - (s0.vx or 0.0)) * alpha
                                interpVy = (s0.vy or 0.0) + ((s1.vy or 0.0) - (s0.vy or 0.0)) * alpha
                                interpVz = (s0.vz or 0.0) + ((s1.vz or 0.0) - (s0.vz or 0.0)) * alpha
                                break
                            end
                        end
                    end
                end

                rp.renderX, rp.renderY, rp.renderZ, rp.renderYaw = interpX, interpY, interpZ, interpYaw
                rp.renderVx, rp.renderVy, rp.renderVz = interpVx, interpVy, interpVz

                local isAirborne = HasFlag(rp.flags, FLAG_FALLING) or (math.abs(interpVz) > 85.0)
                -- Add +2.0cm ground clearance while walking so AddMovementInput floor sweeps don't snag static mesh penetration
                local liftZ = isAirborne and interpZ or (interpZ + 2.0)
                local targetLoc = { X = interpX, Y = interpY, Z = liftZ }
                local targetRot = { Pitch = 0.0, Yaw = interpYaw, Roll = 0.0 }
                local okSet = pcall(function()
                    pawn:K2_SetActorLocationAndRotation(targetLoc, targetRot, false, {}, true)
                end)
                if not okSet then
                    pcall(function() pawn:K2_TeleportTo(targetLoc, targetRot) end)
                end

                -- Drive UE5 CharacterMovementComponent + AnimBlueprint every render frame:
                --   * Velocity -> GroundSpeed / LocalVelocityDirectionAngle blendspace
                --   * Acceleration + AddMovementInput -> bShouldMove Walk/Run/Strafe state machine
                --   * SetMovementMode(MOVE_Falling vs MOVE_Walking) -> Jump / Air / Land animations
                local moveComp = pawn.CharacterMovement
                if moveComp and moveComp:IsValid() then
                    moveComp.GravityScale = 0.0
                    local horizSpeed = math.sqrt(interpVx * interpVx + interpVy * interpVy)

                    if isAirborne ~= (proxyAirborne[cid] == true) then
                        proxyAirborne[cid] = isAirborne
                        pcall(function() moveComp:SetMovementMode(isAirborne and 3 or 1, 0) end)
                        moveComp.GravityScale = 0.0
                    end

                    if horizSpeed > 15.0 then
                        local dirX = interpVx / horizSpeed
                        local dirY = interpVy / horizSpeed
                        local moveScale = math.min(1.0, horizSpeed / 600.0)
                        local accelMag = 2048.0 * moveScale
                        moveComp.Velocity = { X = interpVx, Y = interpVy, Z = interpVz }
                        pcall(function()
                            moveComp.Acceleration = { X = dirX * accelMag, Y = dirY * accelMag, Z = 0.0 }
                        end)
                        pcall(function()
                            pawn:AddMovementInput({ X = dirX, Y = dirY, Z = 0.0 }, moveScale, true)
                        end)
                    else
                        moveComp.Velocity = { X = 0.0, Y = 0.0, Z = isAirborne and interpVz or 0.0 }
                        pcall(function()
                            moveComp.Acceleration = { X = 0.0, Y = 0.0, Z = 0.0 }
                        end)
                    end
                end
            end)
        end
    end
end

local function ApplyRemotePlayers(localPawn, pc, curMap)
    local spares = nil
    local missingProxy = false
    local effMyTeam = GetEffectiveLocalTeam()
    local localTeamKey = (not isSpectator and localPawn and localPawn:IsValid()) and GetRawPawnTeamKey(localPawn) or nil

    for cid, rp in pairs(remotePlayers) do
        local remoteDead = ((math.floor((rp.flags or 0) / FLAG_DEAD) % 2) == 1)
        local pawn = pawnAssignments[cid]
        local wantEnemy = (not isSpectator) and (rp.team ~= effMyTeam)

        -- Recover newly respawned pawn if a pending Hero morph controller just completed RestartPlayer
        if (not pawn or not pawn:IsValid()) and proxyMorphState[cid] and proxyMorphState[cid].ctrl then
            local mCtrl = proxyMorphState[cid].ctrl
            if mCtrl and mCtrl:IsValid() then
                local okP, cPawn = pcall(function() return mCtrl.Pawn end)
                if okP and cPawn and cPawn:IsValid() then
                    pawn = cPawn
                    pawnAssignments[cid] = pawn
                    DisableAIOnPawn(pawn)
                    SetPawnActiveVisibility(pawn, true)
                    proxyLastHP[cid] = GetPawnHP(pawn, nil)
                end
            end
        end

        -- Validate existing proxy is still alive, valid, on the right team affiliation, AND matches remote player's Hero!
        if pawn then
            if not pawn:IsValid() then
                pawn = nil
                pawnAssignments[cid] = nil
                proxyLastHP[cid] = nil
                proxyAirborne[cid] = nil
            else
                if localTeamKey then
                    local proxyKey = GetRawPawnTeamKey(pawn)
                    if proxyKey and ((wantEnemy and proxyKey == localTeamKey) or ((not wantEnemy) and proxyKey ~= localTeamKey)) then
                        -- Proxy affiliation no longer matches (e.g. after CHEAT_SetTeam applied); rebind cleanly
                        SetPawnActiveVisibility(pawn, false)
                        pawn = nil
                        pawnAssignments[cid] = nil
                        proxyLastHP[cid] = nil
                        proxyAirborne[cid] = nil
                    end
                end
                -- If remote player switched Heroes (e.g. picked Nova in Locker Room) or bound bot wasn't that Hero yet:
                if pawn and not PawnMatchesHero(pawn, rp.hero) then
                    if not spares then spares = GatherSpareHeroPawns(localPawn) end
                    local hasExactSpare = false
                    local heroTok = HeroToClassToken(rp.hero)
                    for _, sp in ipairs(spares) do
                        if string.find(string.lower(sp.fn), heroTok, 1, true) and (isSpectator or sp.isEnemyToLocal == nil or sp.isEnemyToLocal == wantEnemy) then
                            hasExactSpare = true
                            break
                        end
                    end
                    if hasExactSpare then
                        -- Swap to an already-spawned bot of the exact Hero & Team
                        SetPawnActiveVisibility(pawn, false)
                        pawn = nil
                        pawnAssignments[cid] = nil
                        proxyLastHP[cid] = nil
                        proxyAirborne[cid] = nil
                    else
                        -- Morph this proxy bot's PlayerState PawnData directly into the exact Hero (e.g. PawnData_Selector = Nova)
                        local morphed = TryMorphProxyToHero(cid, pawn, rp.hero)
                        if morphed ~= pawn then
                            pawn = morphed
                            pawnAssignments[cid] = pawn
                            proxyAirborne[cid] = nil
                            if pawn and pawn:IsValid() then
                                local mFn = ""
                                pcall(function() mFn = pawn:GetFullName() end)
                                parkedBotPawns[mFn] = nil
                                aiDisabledPawns[mFn] = nil
                                DisableAIOnPawn(pawn)
                                SetPawnActiveVisibility(pawn, true)
                                proxyLastHP[cid] = GetPawnHP(pawn, nil)
                                Log(string.format("Bound morphed PvP proxy for %s (%s, RoomTeam=%d, MyTeam=%d) -> %s",
                                    tostring(rp.name), tostring(rp.hero), rp.team, effMyTeam, tostring(mFn)))
                            else
                                proxyLastHP[cid] = nil
                            end
                        end
                    end
                end
                if pawn then
                    local curHP = GetPawnHP(pawn, nil)
                    if curHP ~= nil then
                        local prevHP = proxyLastHP[cid]
                        if prevHP ~= nil and (prevHP - curHP) >= 1.0 and (prevHP - curHP) < 3000.0 and not remoteDead then
                            if rp.team ~= effMyTeam then
                                local dmg = math.floor((prevHP - curHP) + 0.5)
                                evSeqCounter = evSeqCounter + 1
                                local evId = string.format("%s_%d_%d", myClientId, tickCounter, evSeqCounter)
                                pendingOutEvents[#pendingOutEvents + 1] = string.format("DMG,%s,%s,%d", evId, cid, dmg)
                                Log(string.format("Landed PvP hit on %s for %d dmg!", tostring(rp.name), dmg))
                            end
                        end
                        if curHP <= 0.5 then
                            -- Proxy died locally; release it so a fresh proxy binds seamlessly
                            SetPawnActiveVisibility(pawn, false)
                            pawn = nil
                            pawnAssignments[cid] = nil
                            proxyLastHP[cid] = nil
                            proxyAirborne[cid] = nil
                        else
                            proxyLastHP[cid] = curHP
                        end
                    end
                end
            end
        end

        if not pawn and not remoteDead then
            if not spares then spares = GatherSpareHeroPawns(localPawn) end
            local chosen, chosenFn = PickBestProxyPawn(spares, rp)
            if chosen then
                if not PawnMatchesHero(chosen, rp.hero) then
                    chosen = TryMorphProxyToHero(cid, chosen, rp.hero)
                    chosenFn = ""
                    if chosen and chosen:IsValid() then
                        pcall(function() chosenFn = chosen:GetFullName() end)
                    end
                end
                if chosen and chosen:IsValid() then
                    pawn = chosen
                    pawnAssignments[cid] = pawn
                    if chosenFn ~= "" then
                        parkedBotPawns[chosenFn] = nil
                        aiDisabledPawns[chosenFn] = nil
                    end
                    proxyAirborne[cid] = nil
                    DisableAIOnPawn(pawn)
                    ForcePawnTeam(pawn, rp.team)
                    SetPawnActiveVisibility(pawn, true)
                    proxyLastHP[cid] = GetPawnHP(pawn, nil)
                    Log(string.format("Bound PvP proxy for %s (%s, RoomTeam=%d, MyTeam=%d) -> %s",
                        tostring(rp.name), tostring(rp.hero), rp.team, effMyTeam, tostring(chosenFn)))
                end
            else
                missingProxy = true
            end
        end

        if pawn and pawn:IsValid() then
            if remoteDead then
                SetPawnActiveVisibility(pawn, false)
            else
                SetPawnActiveVisibility(pawn, true)

                -- Aim proxy where the remote player is aiming (needed for replayed shots)
                DriveProxyController(cid, pawn, rp)

                -- Sync Slime Form morph state when remote flag transitions
                local curSlime = HasFlag(rp.flags, FLAG_SLIME)
                local prevSlime = HasFlag(proxyPrevFlags[cid], FLAG_SLIME)
                if curSlime ~= prevSlime or (tickCounter % 30 == 0) then
                    SyncProxySlimeFormVisual(pawn, curSlime)
                end

                -- Fallback fire trigger: while remote holds fire, re-trigger ~6x/sec
                local curFire = HasFlag(rp.flags, FLAG_FIRE)
                local prevFire = HasFlag(proxyPrevFlags[cid], FLAG_FIRE)
                if curFire and ((not prevFire) or (tickCounter % 5 == 0)) then
                    TryTriggerProxyFireVFX(cid, pawn)
                end
                proxyPrevFlags[cid] = rp.flags or 0
            end
        end
    end

    if missingProxy and localPawn and curMap ~= "" and not string.find(curMap, "MainMenu") then
        TrySpawnProxyBots(pc)
    end
end

local function WriteBookmarkSnapshot(tag)
    local lines = {}
    lines[#lines + 1] = "BOOKMARK_TAG=" .. tostring(tag)
    lines[#lines + 1] = "UTC=" .. os.date("!%Y-%m-%d %H:%M:%S UTC")
    lines[#lines + 1] = string.format("ENABLED=%s | ROOM=%s | SLOT=%d | TEAM=%d | HERO=%s | PIPE=%s",
        tostring(syncEnabled), tostring(myRoom), mySlot, myTeam, tostring(myHero), tostring(txPipe ~= nil))

    for cid, rp in pairs(remotePlayers) do
        local pObj = pawnAssignments[cid]
        local pName = "unassigned"
        if pObj and pObj:IsValid() then pcall(function() pName = pObj:GetFullName() end) end
        lines[#lines + 1] = string.format("REMOTE[%s]: slot=%d name=%s team=%d hero=%s pos=(%.1f,%.1f,%.1f) flags=%d hp=%s proxy=%s",
            cid, rp.slot, rp.name, rp.team, rp.hero, rp.x, rp.y, rp.z, rp.flags or 0, tostring(proxyLastHP[cid]), pName)
    end
    lines[#lines + 1] = "--- RECENT MOD EVENTS ---"
    for _, ev in ipairs(recentEvents) do lines[#lines + 1] = ev end

    local f = io.open(syncDir .. "\\bookmark_state.txt", "w")
    if f then
        f:write(table.concat(lines, "\n") .. "\n")
        f:close()
    end
end

-- Render-frame-paced visual interpolation (~60-120 Hz via EngineTick) + 30 Hz network/GAS sync cadence
LoopAsync(8, function()
    local nowOuter = os.clock()
    if (nowOuter - bootClock) < 5.5 then
        return false
    end

    if not syncEnabled then
        if (nowOuter - lastIdleConfigClock) >= 1.5 then
            lastIdleConfigClock = nowOuter
            CheckConfig()
        end
        return false
    end

    if inGameTick then
        return false
    end
    inGameTick = true

    ExecuteInGameThread(function()
        local ok, err = pcall(function()
            local nowGT = os.clock()
            local doNetSync = ((nowGT - lastNetSyncClock) >= 0.032)

            if doNetSync then
                lastNetSyncClock = nowGT
                tickCounter = tickCounter + 1

                if tickCounter % 120 == 0 then
                    if not CheckConfig() then
                        return
                    end
                end

                if (not cachedPC) or (not cachedPC:IsValid()) or (tickCounter - lastPCScanTick >= 90) then
                    cachedPC = GetLocalPlayerController()
                    lastPCScanTick = tickCounter
                end
                local pc = cachedPC
                if not pc or not pc:IsValid() then return end

                local curMap = UpdateCurrentMapFile(pc)
                local inArena = (curMap ~= "" and not string.find(curMap, "MainMenu"))
                local localPawn = inArena and GetLocalPawn(pc) or nil
                if localPawn and localPawn:IsValid() then
                    EnsureLocalArenaTeamApplied(pc, localPawn)
                    local okFn, pfn = pcall(function() return localPawn:GetFullName() end)
                    if okFn and pfn and pfn ~= lastLocalPawnFn then
                        lastLocalPawnFn = pfn
                        localPrevActive = {}
                        localAbilitySeeded = false
                        localLastHP = GetPawnHP(localPawn, pc)
                        pendingSelfDmgCredit = 0
                        recentNativeDmg = 0
                    else
                        local curLocalHP = GetPawnHP(localPawn, pc)
                        if curLocalHP ~= nil then
                            if localLastHP ~= nil and (localLastHP - curLocalHP) >= 1.0 then
                                local rawDrop = localLastHP - curLocalHP
                                local credited = math.min(rawDrop, pendingSelfDmgCredit)
                                pendingSelfDmgCredit = math.max(0, pendingSelfDmgCredit - credited)
                                local nativeDrop = rawDrop - credited
                                if nativeDrop >= 1.0 then
                                    recentNativeDmg = math.min(2000, recentNativeDmg + nativeDrop)
                                    recentNativeDmgClock = nowGT
                                end
                            end
                            localLastHP = curLocalHP
                        end
                    end
                else
                    lastLocalPawnFn = ""
                    localLastHP = nil
                    pendingSelfDmgCredit = 0
                end
                if tickCounter % 15 == 0 then
                    UpdateLocalMetaFile(localPawn, pc, inArena)
                end

                local localPayload = BuildLocalPayload(pc, localPawn)
                ExchangeStateWithBridge(localPayload)
                ExtractRoundGoEvents()

                if inArena then
                    -- Auto-skip disabled so Buy Phase / Item Shop / Ready Up (X) remain unlocked on arena load.
                    -- Inbound GO events only trigger when Host explicitly presses F2 to sync-skip warmup.
                    if roundGoPending and localPawn and localPawn:IsValid() then
                        roundGoPending = false
                        ApplyRoundGo(pc)
                    end
                    ProcessInboundCombatEvents(pc, localPawn)
                    if next(remotePlayers) ~= nil then
                        ApplyRemotePlayers(localPawn, pc, curMap)
                    end
                    -- Park/hide any extra wandering AI bots once per second for pure Target A PvP
                    if localPawn and (tickCounter % 30 == 0) then
                        SuppressUnassignedWanderingBots(localPawn)
                    end
                else
                    -- Not in an arena: drop stale action events so they don't replay on next load
                    pendingInEvents = {}
                end
            end

            -- Run smooth 45ms-buffered proxy interpolation + AnimBlueprint driving on EVERY rendered frame
            if lastWrittenMap ~= "" and not string.find(lastWrittenMap, "MainMenu") and next(remotePlayers) ~= nil then
                InterpolateRemoteProxiesVisual()
            end
        end)
        if not ok then
            RecordEvent("Tick error: " .. tostring(err))
        end
        inGameTick = false
    end)

    return false
end)

pcall(function()
    RegisterKeyBind(Key.F7, function()
        CheckConfig()
        local count = 0
        for _ in pairs(remotePlayers) do count = count + 1 end
        Log(string.format("Status: enabled=%s | room=%s | slot=%d | team=%d | host=%s | dmgMode=%s | remotePlayers=%d | ramPipe=%s",
            tostring(syncEnabled), tostring(myRoom), mySlot, myTeam, tostring(isHost), damageMode, count, tostring(txPipe ~= nil)))
        -- Diagnostics: list local + proxy ability tokens so mismatches are visible in UE4SS.log
        ExecuteInGameThread(function()
            pcall(function()
                local pc = GetLocalPlayerController()
                local lp = pc and GetLocalPawn(pc) or nil
                local asc = lp and GetPawnASC(lp, pc) or nil
                if asc and asc:IsValid() then
                    local toks = {}
                    ForEachAbilitySpec(asc, function(spec)
                        local t = AbilityToken(spec)
                        if t then toks[#toks + 1] = t end
                    end)
                    Log("Local abilities: " .. table.concat(toks, ", "))
                end
                for cid, p in pairs(pawnAssignments) do
                    if p and p:IsValid() then
                        local pasc = GetPawnASC(p, nil)
                        local hasCtrl = false
                        pcall(function() hasCtrl = p.Controller ~= nil and p.Controller:IsValid() end)
                        local n = 0
                        if pasc and pasc:IsValid() then
                            ForEachAbilitySpec(pasc, function() n = n + 1 end)
                        end
                        local rp = remotePlayers[cid]
                        Log(string.format("Proxy %s: controller=%s abilities=%d flags=%d replayOk=%s",
                            tostring(rp and rp.name or cid), tostring(hasCtrl), n, rp and rp.flags or 0,
                            tostring(proxyReplayOkTime[cid] ~= nil)))
                    end
                end
                Log("Round state: " .. tostring(GetRoundStateString()) .. " | goSent=" .. tostring(roundGoSent) .. " goApplied=" .. tostring(roundGoApplied))
            end)
        end)
    end)
end)

pcall(function()
    RegisterKeyBind(Key.F11, function()
        ExecuteInGameThread(function()
            CheckConfig()
            WriteBookmarkSnapshot("F11_LOCAL_BOOKMARK")
            local tf = io.open(syncDir .. "\\trigger_bookmark.txt", "w")
            if tf then
                tf:write("F11_BOOKMARK\n")
                tf:close()
            end
        end)
    end)
end)

pcall(function()
    RegisterKeyBind(Key.F2, function()
        ExecuteInGameThread(function()
            pcall(function()
                CheckConfig()
                if not syncEnabled or not isHost then return end
                local pc = GetLocalPlayerController()
                if not pc or not pc:IsValid() then return end
                local curMap = lastWrittenMap or ""
                if curMap == "" or string.find(curMap, "MainMenu") then return end
                evSeqCounter = evSeqCounter + 1
                local evId = string.format("%s_%d_%d", myClientId, tickCounter, evSeqCounter)
                pendingOutEvents[#pendingOutEvents + 1] = string.format("GO,%s,*,%s", evId, curMap)
                Log("Host pressed F2 -> broadcasting synced round skip (GO) to peers")
                ApplyRoundGo(pc)
            end)
        end)
    end)
end)

Log("SLiMECORE_OnlineSync Target A PvP loaded (30Hz RAM-Pipe + Shared GAS Damage | F7 = status, F11 = bookmark).")
CheckConfig()
