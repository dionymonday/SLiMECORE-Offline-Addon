-- SLiMECORE_LobbyPlay: Travels locally when mock_accelbyte.py receives PLAY from Custom Session Lobby
-- Zero impact outside MainMenu; consumes Saved\SaveGames\pending_match_travel.txt written by mock_accelbyte.py

local LOG_PREFIX = "[SLiMECORE_LobbyPlay] "
local function Log(msg)
    print(LOG_PREFIX .. tostring(msg) .. "\n")
end

local ENV_SYNC_DIR = os.getenv("SLIMECORE_SYNC_DIR") or ""
local ENV_SAVE_GAMES_DIR = ""
if #ENV_SYNC_DIR > 0 then
    ENV_SAVE_GAMES_DIR = (ENV_SYNC_DIR:gsub("[/\\]OnlineSync[/\\]?$", "")) .. "\\SaveGames"
end

local TRIGGER_PATHS = {}
if #ENV_SAVE_GAMES_DIR > 0 then
    TRIGGER_PATHS[#TRIGGER_PATHS + 1] = ENV_SAVE_GAMES_DIR .. "\\pending_match_travel.txt"
end
for _, p in ipairs({
    "..\\..\\..\\Saved\\SaveGames\\pending_match_travel.txt",
    "..\\..\\Saved\\SaveGames\\pending_match_travel.txt",
    "GASShooter\\Saved\\SaveGames\\pending_match_travel.txt",
}) do TRIGGER_PATHS[#TRIGGER_PATHS + 1] = p end

local SOLO_BOOT_PATHS = {}
if #ENV_SAVE_GAMES_DIR > 0 then
    SOLO_BOOT_PATHS[#SOLO_BOOT_PATHS + 1] = ENV_SAVE_GAMES_DIR .. "\\pending_solo_boot_travel.txt"
end
for _, p in ipairs({
    "..\\..\\..\\Saved\\SaveGames\\pending_solo_boot_travel.txt",
    "..\\..\\Saved\\SaveGames\\pending_solo_boot_travel.txt",
    "GASShooter\\Saved\\SaveGames\\pending_solo_boot_travel.txt",
}) do SOLO_BOOT_PATHS[#SOLO_BOOT_PATHS + 1] = p end

local function Trim(s)
    if not s then return "" end
    return (s:gsub("^%s*(.-)%s*$", "%1"))
end

local function ConsumeTriggerFrom(paths)
    local found = nil
    for _, path in ipairs(paths) do
        local f = io.open(path, "r")
        if f then
            local content = f:read("*a")
            f:close()
            os.remove(path)
            content = Trim(content)
            if not found and #content > 0 then
                found = content
            end
        end
    end
    return found
end

local function ConsumeTrigger()
    return ConsumeTriggerFrom(TRIGGER_PATHS)
end

local function ConsumeSoloBootTrigger()
    local raw = ConsumeTriggerFrom(SOLO_BOOT_PATHS)
    if not raw then return nil, nil end
    local sep = string.find(raw, "|", 1, true)
    if sep then
        return Trim(string.sub(raw, 1, sep - 1)), Trim(string.sub(raw, sep + 1))
    end
    return raw, nil
end

local function RunExecOnLocalPC(cmd)
    ExecuteInGameThread(function()
        pcall(function()
            local pcs = FindAllOf("PlayerController")
            if not pcs then return end
            local localPC = nil
            for _, pc in ipairs(pcs) do
                if pc and pc:IsValid() then
                    local okFn, fn = pcall(function() return pc:GetFullName() end)
                    if okFn and fn and not string.find(fn, "Default__") then
                        local isLocal = true
                        pcall(function()
                            if pc.IsLocalController then
                                isLocal = (pc:IsLocalController() == true)
                            end
                        end)
                        if isLocal then
                            localPC = pc
                            break
                        end
                    end
                end
            end
            if not localPC then return end
            local ksl = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
            if ksl and ksl:IsValid() then
                Log("Executing: " .. cmd)
                ksl:ExecuteConsoleCommand(localPC, cmd, localPC)
            end
        end)
    end)
end

local function GetConfiguredTeam()
    local cfgPaths = {}
    if #ENV_SYNC_DIR > 0 then
        cfgPaths[#cfgPaths + 1] = ENV_SYNC_DIR .. "\\sync_config.txt"
    end
    for _, p in ipairs({
        "..\\..\\..\\Saved\\OnlineSync\\sync_config.txt",
        "..\\..\\Saved\\OnlineSync\\sync_config.txt",
        "GASShooter\\Saved\\OnlineSync\\sync_config.txt",
    }) do cfgPaths[#cfgPaths + 1] = p end
    for _, path in ipairs(cfgPaths) do
        local f = io.open(path, "r")
        if f then
            local content = f:read("*a")
            f:close()
            if content and content:match("ENABLED=1") then
                local t = content:match("\nTEAM=(-?%d+)") or content:match("^TEAM=(-?%d+)")
                if t and tonumber(t) and tonumber(t) >= 0 then return t end
                local at = content:match("\nAUTH_TEAM=(-?%d+)") or content:match("^AUTH_TEAM=(-?%d+)")
                if at and tonumber(at) and tonumber(at) >= 0 then return at end
            end
        end
    end
    return nil
end

local function IsOnlineJoiner()
    local cfgPaths = {}
    if #ENV_SYNC_DIR > 0 then
        cfgPaths[#cfgPaths + 1] = ENV_SYNC_DIR .. "\\sync_config.txt"
    end
    for _, p in ipairs({
        "..\\..\\..\\Saved\\OnlineSync\\sync_config.txt",
        "..\\..\\Saved\\OnlineSync\\sync_config.txt",
        "GASShooter\\Saved\\OnlineSync\\sync_config.txt",
    }) do cfgPaths[#cfgPaths + 1] = p end
    for _, path in ipairs(cfgPaths) do
        local f = io.open(path, "r")
        if f then
            local content = f:read("*a")
            f:close()
            if content and content:match("ENABLED=1") and content:match("ROLE=JOIN") then
                return true
            end
            return false
        end
    end
    return false
end

local lastTraveledMap = ""
local lastTravelTime = 0

local function TravelToMap(mapPath, extraCmds)
    ExecuteInGameThread(function()
        pcall(function()
            local pcs = FindAllOf("PlayerController")
            local curMap = ""
            if pcs then
                for _, pc in ipairs(pcs) do
                    if pc and pc:IsValid() then
                        local ok, fn = pcall(function() return pc:GetFullName() end)
                        if ok and fn and not string.find(fn, "Default__") then
                            curMap = fn:match("(/Game/[^%.%s:]+)") or ""
                            break
                        end
                    end
                end
            end
            if curMap ~= "" and string.lower(curMap) == string.lower(mapPath) then
                Log("Already in target map " .. mapPath .. ", skipping redundant travel.")
                return
            end
            local now = os.clock()
            if string.lower(lastTraveledMap) == string.lower(mapPath) and (now - lastTravelTime) < 12.0 then
                return
            end
            lastTraveledMap = mapPath
            lastTravelTime = now

            local team = GetConfiguredTeam()
            RunExecOnLocalPC("open " .. mapPath)
            -- Automatically apply team/input unstick once the match map finishes loading
            ExecuteWithDelay(4500, function()
                RunExecOnLocalPC("CHEAT_SetInputModeGameOnly")
                -- Apply launch-authored or P2P-authoritative team (UE5 ATeamState / CHEAT_SetTeam is 1-based: 0->1 Blue, 1->2 Red)
                if team then
                    local tNum = tonumber(team)
                    if tNum == 0 or tNum == 1 then
                        RunExecOnLocalPC("CHEAT_SetTeam " .. tostring(tNum + 1))
                    elseif tNum == 2 then
                        RunExecOnLocalPC("CHEAT_ToggleSpectate")
                    end
                end
                RunExecOnLocalPC("ResetIgnoreMoveInput")
                RunExecOnLocalPC("ResetIgnoreLookInput")
                if extraCmds and #extraCmds > 0 then
                    for cmd in string.gmatch(extraCmds, "([^;]+)") do
                        local c = Trim(cmd)
                        if #c > 0 then
                            RunExecOnLocalPC(c)
                        end
                    end
                end
            end)
        end)
    end)
end

-- Clear any stale Custom Lobby PLAY trigger left over from a previous run
-- (Keep pending_solo_boot_travel.txt until MainMenu finishes LiveConfig + Auth!)
ConsumeTrigger()
Log("Initialized. Watching for pending_match_travel.txt & pending_solo_boot_travel.txt (Press F6 in Main Menu to force-start PvP Arena!).")

-- F6 Escape Hatch in Main Menu: immediately launches PvP Arena & broadcasts map to Room Code friends!
pcall(function()
    RegisterKeyBind(Key.F6, function()
        ExecuteInGameThread(function()
            pcall(function()
                local pcs = FindAllOf("PlayerController")
                local inMainMenu = false
                if pcs then
                    for _, pc in ipairs(pcs) do
                        if pc and pc:IsValid() then
                            local ok, fn = pcall(function() return pc:GetFullName() end)
                            if ok and fn and string.find(fn, "MainMenu", 1, true) then
                                inMainMenu = true
                                break
                            end
                        end
                    end
                end
                if not inMainMenu then return end
                local arenaMap = "/Game/Maps/Assault/Meta_Assault_AI"
                Log("F6 Escape Hatch pressed in Main Menu -> launching PvP Arena " .. arenaMap)
                if not IsOnlineJoiner() then
                    local outPaths = {}
                    if #ENV_SYNC_DIR > 0 then
                        outPaths[#outPaths + 1] = ENV_SYNC_DIR .. "\\outgoing_travel.txt"
                    end
                    for _, p in ipairs({
                        "..\\..\\..\\Saved\\OnlineSync\\outgoing_travel.txt",
                        "..\\..\\Saved\\OnlineSync\\outgoing_travel.txt",
                        "GASShooter\\Saved\\OnlineSync\\outgoing_travel.txt",
                    }) do outPaths[#outPaths + 1] = p end
                    for _, op in ipairs(outPaths) do
                        local f = io.open(op, "w")
                        if f then
                            f:write(arenaMap)
                            f:close()
                            break
                        end
                    end
                end
                TravelToMap(arenaMap)
            end)
        end)
    end)
end)

local soloBootChecked = false
local mainMenuReadyTicks = 0

LoopAsync(500, function()
    local ok, mapPath = pcall(ConsumeTrigger)
    if ok and mapPath then
        soloBootChecked = true
        TravelToMap(mapPath)
        return false
    end

    if not soloBootChecked then
        ExecuteInGameThread(function()
            if soloBootChecked then return end
            pcall(function()
                local pcs = FindAllOf("PlayerController")
                if not pcs then return end
                local inMainMenu = false
                local inOtherMap = false
                for _, pc in ipairs(pcs) do
                    if pc and pc:IsValid() then
                        local okFn, fn = pcall(function() return pc:GetFullName() end)
                        if okFn and fn and not string.find(fn, "Default__") then
                            if string.find(fn, "MainMenu", 1, true) then
                                inMainMenu = true
                            else
                                inOtherMap = true
                            end
                            break
                        end
                    end
                end
                if inMainMenu then
                    mainMenuReadyTicks = mainMenuReadyTicks + 1
                    if mainMenuReadyTicks >= 5 then
                        soloBootChecked = true
                        local soloMap, extraCmds = ConsumeSoloBootTrigger()
                        if soloMap and #soloMap > 0 then
                            Log("Solo staged boot ready (LiveConfig + Auth loaded) -> traveling to " .. soloMap)
                            TravelToMap(soloMap, extraCmds)
                        end
                    end
                elseif inOtherMap then
                    soloBootChecked = true
                    ConsumeSoloBootTrigger()
                end
            end)
        end)
    end
    return false
end)
