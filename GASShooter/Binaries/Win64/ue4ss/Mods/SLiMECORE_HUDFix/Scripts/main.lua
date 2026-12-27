-- SLiMECORE_HUDFix: Top-Level HUD & Dynamic Hero Reticle Restorer with BindWidget + BindWidgetAnim Binding (Auto + F9)
local LOG_PREFIX = "[SLiMECORE_HUDFix] "

local function Log(msg)
    print(LOG_PREFIX .. tostring(msg) .. "\n")
end

local function SizeStr(w)
    local ok, s = pcall(function()
        local sz = w:GetDesiredSize()
        return string.format("%.0fx%.0f", sz.X or 0, sz.Y or 0)
    end)
    return ok and s or "?"
end

local function GetLocalPlayerController()
    local pcs = FindAllOf("PlayerController")
    if not pcs then return nil end
    for _, pc in ipairs(pcs) do
        if pc and pc:IsValid() and not string.find(pc:GetFullName(), "Default__") then
            return pc
        end
    end
    return nil
end

local panelClass = nil
local contentClass = nil

local function EnsureBaseClasses()
    if not panelClass or not panelClass:IsValid() then
        panelClass = StaticFindObject("/Script/UMG.PanelWidget")
    end
    if not contentClass or not contentClass:IsValid() then
        contentClass = StaticFindObject("/Script/UMG.ContentWidget")
    end
end

-- Binds all BindWidget properties on a UUserWidget from its WidgetTree (like InitializeWidgetStatic does)
local function BindNamedWidgets(userWidget)
    EnsureBaseClasses()
    local bound = 0
    local visited = {}
    local function Walk(w, depth)
        if not w or not w:IsValid() or depth > 12 then return end
        local fn = ""
        pcall(function() fn = w:GetFullName() end)
        if fn == "" or visited[fn] then return end
        visited[fn] = true

        local wname = ""
        pcall(function() wname = w:GetFName():ToString() end)
        if wname ~= "" then
            pcall(function()
                local cur = userWidget[wname]
                if cur == nil or (type(cur) == "userdata" and cur.IsValid and not cur:IsValid()) then
                    userWidget[wname] = w
                    bound = bound + 1
                end
            end)
        end

        local isPanel = false
        pcall(function() isPanel = w:IsA(panelClass) end)
        if isPanel then
            local count = 0
            pcall(function() count = w:GetChildrenCount() end)
            for i = 0, count - 1 do
                pcall(function()
                    local child = w:GetChildAt(i)
                    if child and child:IsValid() then Walk(child, depth + 1) end
                end)
            end
        end

        local isContent = false
        pcall(function() isContent = w:IsA(contentClass) end)
        if isContent then
            pcall(function()
                local content = w:GetContent()
                if content and content:IsValid() then Walk(content, depth + 1) end
            end)
        end
    end

    pcall(function()
        local wt = userWidget.WidgetTree
        if wt and wt:IsValid() and wt.RootWidget and wt.RootWidget:IsValid() then
            Walk(wt.RootWidget, 0)
        end
    end)

    -- Also bind UWidgetAnimation properties (BindWidgetAnim) from cls.Animations!
    local animBound = 0
    pcall(function()
        local cls = userWidget:GetClass()
        local anims = cls.Animations
        if anims and anims.ForEach then
            anims:ForEach(function(_, elem)
                local a = elem:get()
                if a and a:IsValid() then
                    local aname = a:GetFName():ToString()
                    -- Strip "_INST" suffix if present
                    local propName = string.gsub(aname, "_INST$", "")
                    pcall(function()
                        userWidget[propName] = a
                        animBound = animBound + 1
                    end)
                end
            end)
        end
    end)

    return bound, animBound
end

local function SpawnTopLevelModule(pc, wbl, cls, zOrder, label, anchors, alignment)
    if not cls or not cls:IsValid() then
        Log("[" .. label .. "] class is nil/invalid")
        return nil
    end

    local tplWT = nil
    pcall(function() tplWT = cls.WidgetTree end)
    if not tplWT or not tplWT:IsValid() then
        Log("[" .. label .. "] cls.WidgetTree is nil/invalid")
        return nil
    end

    local w = wbl:Create(pc, cls, pc)
    if not w or not w:IsValid() then
        Log("[" .. label .. "] wbl:Create failed")
        return nil
    end

    local okSet, errSet = pcall(function()
        w.WidgetTree = tplWT
    end)
    if not okSet then
        Log("[" .. label .. "] set WidgetTree failed: " .. tostring(errSet))
        return nil
    end

    local boundW, boundA = BindNamedWidgets(w)

    w:AddToViewport(zOrder)
    w:SetVisibility(4)
    w:SetRenderOpacity(1.0)
    if anchors then
        pcall(function() w:SetAnchorsInViewport(anchors) end)
    end
    if alignment then
        pcall(function() w:SetAlignmentInViewport(alignment) end)
    end
    pcall(function() w:ForceLayoutPrepass() end)

    Log("[" .. label .. "] AddToViewport(" .. zOrder .. ") OK! boundW=" .. boundW .. " boundA=" .. boundA .. " isVis=" .. tostring(w:IsVisible()) .. " size=" .. SizeStr(w))
    return w
end

local lastPCName = nil
local lastArenaName = nil
local lastReticleClassName = nil
local screenMsgsDisabled = false
local arenaRebindCount = 0
local spawnedRet = nil
local spawnedMeters = nil
local spawnedAbilities = nil
local spawnedItems = nil
local spawnedArenaStatus = nil
local spawnedMinimap = nil
local spawnedKillFeed = nil
local spawnedAlertBar = nil
local spawnedStore = nil
local storeOpen = false
local inHudTick = false

local function SafeRemove(w)
    if w and w:IsValid() then
        pcall(function() w:RemoveFromParent() end)
    end
end

local function FindOrLoadClass(classPath)
    local cls = StaticFindObject(classPath)
    if cls and cls:IsValid() then return cls end
    local assetPath = string.gsub(classPath, "_C$", "")
    pcall(function()
        if LoadAsset then
            LoadAsset(assetPath)
        end
    end)
    cls = StaticFindObject(classPath)
    if cls and cls:IsValid() then return cls end
    return nil
end

local function GetActiveArena()
    local arenas = FindAllOf("SWArena")
    if not arenas then return nil, "" end
    local best = nil
    local bestName = ""
    for _, a in ipairs(arenas) do
        if a and a:IsValid() then
            local okFn, fn = pcall(function() return a:GetFullName() end)
            if okFn and fn and not string.find(fn, "Default__") then
                best = a
                bestName = fn
            end
        end
    end
    return best, bestName
end

local function RestoreHUD(reason, force)
    local pc = GetLocalPlayerController()
    if not pc or not pc:IsValid() then return false end

    local pcName = pc:GetFullName()
    local activeArena, arenaName = GetActiveArena()
    local arenaChanged = (arenaName ~= "" and arenaName ~= lastArenaName)
    local hud = nil
    pcall(function() hud = pc:GetSWHUD() end)
    local hasPlayerHUD = (hud and hud:IsValid())

    local wbl = StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
    if not wbl or not wbl:IsValid() then return false end

    local retCls = nil
    local retClsName = ""
    if hasPlayerHUD then
        pcall(function()
            local curRet = hud.CurrentReticle
            if curRet and curRet:IsValid() then
                retCls = curRet:GetClass()
                retClsName = retCls:GetFullName()
            end
        end)
    end

    local mapChanged = (pcName ~= lastPCName)
    local needRet = hasPlayerHUD and (force or mapChanged or (retClsName ~= "" and retClsName ~= lastReticleClassName) or not (spawnedRet and spawnedRet:IsValid() and spawnedRet:IsInViewport()))
    local needMeters = hasPlayerHUD and (force or mapChanged or not (spawnedMeters and spawnedMeters:IsValid() and spawnedMeters:IsInViewport()))
    local needAbilities = hasPlayerHUD and (force or mapChanged or not (spawnedAbilities and spawnedAbilities:IsValid() and spawnedAbilities:IsInViewport()))
    local needItems = force or mapChanged or not (spawnedItems and spawnedItems:IsValid() and spawnedItems:IsInViewport())
    local needArenaStatus = force or mapChanged or not (spawnedArenaStatus and spawnedArenaStatus:IsValid() and spawnedArenaStatus:IsInViewport())
    local needMinimap = force or mapChanged or not (spawnedMinimap and spawnedMinimap:IsValid() and spawnedMinimap:IsInViewport())
    local needKillFeed = force or mapChanged or not (spawnedKillFeed and spawnedKillFeed:IsValid() and spawnedKillFeed:IsInViewport())
    local needAlertBar = force or mapChanged or not (spawnedAlertBar and spawnedAlertBar:IsValid() and spawnedAlertBar:IsInViewport())

    if not needRet and not needMeters and not needAbilities and not needItems and not needArenaStatus and not needMinimap and not needKillFeed and not needAlertBar and not arenaChanged and arenaRebindCount >= 3 then
        return true
    end

    Log("=== RestoreHUD (" .. tostring(reason) .. ") PC=" .. pc:GetFName():ToString() .. " ===")
    lastPCName = pcName

    -- Silence ugly red "TEXTURE STREAMING POOL OVER BUDGET" screen messages like the live build
    if not screenMsgsDisabled then
        pcall(function()
            local ksl = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
            if ksl and ksl:IsValid() then
                ksl:ExecuteConsoleCommand(pc, "DisableAllScreenMessages", pc)
                ksl:ExecuteConsoleCommand(pc, "r.Streaming.PoolSize 2500", pc)
                screenMsgsDisabled = true
            end
        end)
    end

    -- 1. Active Hero Reticle (Crosshair + Ammo Arc + Stamina Arc + Resource Bar)
    if needRet and retCls and retCls:IsValid() then
        pcall(function()
            SafeRemove(spawnedRet)
            spawnedRet = SpawnTopLevelModule(pc, wbl, retCls, 20, "HeroReticle:" .. retCls:GetFName():ToString(), nil, nil)
            lastReticleClassName = retClsName
        end)
    end

    -- 2. Vertical Health / Shield / Slimeform Bar (bottom-left)
    if needMeters then
        pcall(function()
            SafeRemove(spawnedMeters)
            local mCls = StaticFindObject("/Game/UI/HUD/UI_PlayerMetersV2_Vertical.UI_PlayerMetersV2_Vertical_C")
            if mCls and mCls:IsValid() then
                spawnedMeters = SpawnTopLevelModule(
                    pc, wbl, mCls, 10, "UI_PlayerMetersV2_Vertical",
                    { Minimum = { X = 0.03, Y = 0.88 }, Maximum = { X = 0.03, Y = 0.88 } },
                    { X = 0.0, Y = 1.0 }
                )
            end
        end)
    end

    -- 3. Ability Bar (E / F / Passive / Q, bottom-center like live match)
    if needAbilities then
        pcall(function()
            SafeRemove(spawnedAbilities)
            local abCls = StaticFindObject("/Game/UI/HUD/StatusModuleV3/AbilityBar/UI_AbilityBarV2.UI_AbilityBarV2_C")
            if abCls and abCls:IsValid() then
                spawnedAbilities = SpawnTopLevelModule(
                    pc, wbl, abCls, 11, "UI_AbilityBarV2",
                    { Minimum = { X = 0.50, Y = 0.97 }, Maximum = { X = 0.50, Y = 0.97 } },
                    { X = 0.5, Y = 1.0 }
                )
                if spawnedAbilities and spawnedAbilities:IsValid() then
                    pcall(function()
                        spawnedAbilities:ReGenerateAbilityIcons()
                        spawnedAbilities:ForceLayoutPrepass()
                        Log("  [UI_AbilityBarV2] After ReGenerateAbilityIcons size=" .. SizeStr(spawnedAbilities))
                    end)
                end
            end
        end)
    end

    -- 4. Items / Gold HUD (bottom-right like live match, works in both Playable & Spectator)
    if needItems then
        pcall(function()
            SafeRemove(spawnedItems)
            local itCls = FindOrLoadClass("/Game/UI/HUD/Items/UI_HUD_Items.UI_HUD_Items_C")
            if itCls and itCls:IsValid() then
                spawnedItems = SpawnTopLevelModule(
                    pc, wbl, itCls, 12, "UI_HUD_Items",
                    { Minimum = { X = 0.98, Y = 0.97 }, Maximum = { X = 0.98, Y = 0.97 } },
                    { X = 1.0, Y = 1.0 }
                )
            end
        end)
    end

    -- 5. Full Master Top Bar + QuestLog (UI_ArenaStatus_V2)
    if needArenaStatus then
        pcall(function()
            SafeRemove(spawnedArenaStatus)
            spawnedArenaStatus = nil
            local stCls = FindOrLoadClass("/Game/UI/HUD/GameMode/MTRB/UI_ArenaStatus_V2.UI_ArenaStatus_V2_C")
            if stCls and stCls:IsValid() then
                spawnedArenaStatus = SpawnTopLevelModule(pc, wbl, stCls, 13, "UI_ArenaStatus_V2", nil, nil)
                arenaRebindCount = 0
            end
        end)
    end

    -- Bind ArenaStatus & its child Team/Timer widgets to the live SWArena
    if spawnedArenaStatus and spawnedArenaStatus:IsValid() and activeArena and activeArena:IsValid() and (needArenaStatus or arenaChanged or force or arenaRebindCount < 3) then
        pcall(function()
            spawnedArenaStatus.Arena = activeArena
            if spawnedArenaStatus.UpdateArena then
                spawnedArenaStatus:UpdateArena(activeArena)
            end
            lastArenaName = arenaName
            arenaRebindCount = arenaRebindCount + 1
            Log("  [UI_ArenaStatus_V2] Bound to live SWArena (pass " .. tostring(arenaRebindCount) .. "): " .. arenaName)
        end)
    end

    -- 5b. Dedicated Top-Right Minimap (UI_Minimap)
    if needMinimap then
        pcall(function()
            SafeRemove(spawnedMinimap)
            local mmCls = FindOrLoadClass("/Game/UI/Minimap/UI_Minimap.UI_Minimap_C")
            if mmCls and mmCls:IsValid() then
                spawnedMinimap = SpawnTopLevelModule(
                    pc, wbl, mmCls, 14, "UI_Minimap",
                    { Minimum = { X = 0.99, Y = 0.03 }, Maximum = { X = 0.99, Y = 0.03 } },
                    { X = 1.0, Y = 0.0 }
                )
            end
        end)
    end

    -- 6. Kill Feed (top-left like live match)
    if needKillFeed then
        pcall(function()
            SafeRemove(spawnedKillFeed)
            local kfCls = FindOrLoadClass("/Game/UI/HUD/KillFeed/UI_KillFeed.UI_KillFeed_C")
            if kfCls and kfCls:IsValid() then
                spawnedKillFeed = SpawnTopLevelModule(
                    pc, wbl, kfCls, 14, "UI_KillFeed",
                    { Minimum = { X = 0.01, Y = 0.06 }, Maximum = { X = 0.01, Y = 0.06 } },
                    { X = 0.0, Y = 0.0 }
                )
            end
        end)
    end

    -- 7. Major Alert / Announcer Banner Bar (top-center below ArenaStatus)
    if needAlertBar then
        pcall(function()
            SafeRemove(spawnedAlertBar)
            local alCls = FindOrLoadClass("/Game/UI/HUD/Abilities/StatusEffects/UI_MajorAlertBar.UI_MajorAlertBar_C")
            if alCls and alCls:IsValid() then
                spawnedAlertBar = SpawnTopLevelModule(
                    pc, wbl, alCls, 15, "UI_MajorAlertBar",
                    { Minimum = { X = 0.50, Y = 0.22 }, Maximum = { X = 0.50, Y = 0.22 } },
                    { X = 0.5, Y = 0.0 }
                )
            end
        end)
    end

    return true
end

local function SwitchViewingTeam(teamIndex, label)
    local pc = GetLocalPlayerController()
    if not pc or not pc:IsValid() then return end

    local ksl = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
    pcall(function()
        if ksl and ksl:IsValid() then
            ksl:ExecuteConsoleCommand(pc, "CHEAT_SetTeam " .. tostring(teamIndex), pc)
        end
    end)

    -- Refresh ArenaStatus & HUD perspective immediately
    pcall(function()
        local activeArena, arenaName = GetActiveArena()
        if spawnedArenaStatus and spawnedArenaStatus:IsValid() and activeArena and activeArena:IsValid() then
            spawnedArenaStatus.Arena = activeArena
            if spawnedArenaStatus.UpdateArena then
                spawnedArenaStatus:UpdateArena(activeArena)
            end
            lastArenaName = arenaName
        end
    end)

    Log("[TeamSwitch] Switched perspective to " .. label .. " (CHEAT_SetTeam " .. tostring(teamIndex) .. ")")
end

local function ToggleItemStore()
    local pc = GetLocalPlayerController()
    if not pc or not pc:IsValid() then return end

    if storeOpen and spawnedStore and spawnedStore:IsValid() then
        pcall(function()
            if spawnedStore.DeactivateWidget then spawnedStore:DeactivateWidget() end
        end)
        SafeRemove(spawnedStore)
        spawnedStore = nil
        storeOpen = false
        pcall(function() pc.bShowMouseCursor = false end)
        Log("[ItemStore] Closed (F6)")
        return
    end

    local wbl = StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
    if not wbl or not wbl:IsValid() then return end

    local storeCls = FindOrLoadClass("/Game/UI/HUD/Items/Store/UI_ItemStore_Panel.UI_ItemStore_Panel_C")
    local storeLabel = "UI_ItemStore_Panel"
    if not (storeCls and storeCls:IsValid()) then
        storeCls = FindOrLoadClass("/Game/Gameplay/Modes/MTRB/UI/Items/UI_BuyMenu_FullStore.UI_BuyMenu_FullStore_C")
        storeLabel = "UI_BuyMenu_FullStore"
    end
    if storeCls and storeCls:IsValid() then
        SafeRemove(spawnedStore)
        spawnedStore = SpawnTopLevelModule(
            pc, wbl, storeCls, 50, storeLabel,
            { Minimum = { X = 0.5, Y = 0.5 }, Maximum = { X = 0.5, Y = 0.5 } },
            { X = 0.5, Y = 0.5 }
        )
        if spawnedStore and spawnedStore:IsValid() then
            pcall(function()
                if spawnedStore.ActivateWidget then spawnedStore:ActivateWidget() end
                spawnedStore:SetVisibility(0) -- Visible
            end)
            storeOpen = true
            pcall(function() pc.bShowMouseCursor = true end)
            Log("[ItemStore] Opened " .. storeLabel .. " with ActivateWidget (F6)")
        end
    else
        Log("[ItemStore] ItemStore class not loaded in memory yet")
    end
end

-- Clears unfinished developer test doors (BP_TwoWayDoorTest_C) & arena round gates in Tutorial_InWorld
-- that otherwise stay permanently locked shut because Tutorial has no RoundBegun / Entity.Player Pawn ASC tag.
local clearedTutorialActors = {}
local function ClearBrokenTutorialDoors()
    local pc = GetLocalPlayerController()
    if not pc or not pc:IsValid() then return end
    local okFn, pcFn = pcall(function() return pc:GetFullName() end)
    if not okFn or not pcFn then return end
    local inTutorial = (string.find(pcFn, "Tutorial", 1, true) ~= nil)

    -- 1. BP_TwoWayDoorTest_C: unfinished vertical test gate that never opens on overlap
    local testDoors = FindAllOf("BP_TwoWayDoorTest_C")
    if testDoors then
        for _, d in ipairs(testDoors) do
            if d and d:IsValid() then
                local okD, dfn = pcall(function() return d:GetFullName() end)
                if okD and dfn and not string.find(dfn, "Default__", 1, true) and not clearedTutorialActors[dfn] then
                    clearedTutorialActors[dfn] = true
                    pcall(function() d:SetActorEnableCollision(false) end)
                    pcall(function() d:SetActorHiddenInGame(true) end)
                    pcall(function() d:K2_DestroyActor() end)
                    Log("[TutorialFix] Removed locked developer test gate: " .. tostring(dfn))
                end
            end
        end
    end

    -- 2. In Tutorial maps only: open/clear Arena StartingGates that wait for OnRoundState_RoundBegun
    if inTutorial then
        for _, clsName in ipairs({ "BP_StartingGate_Medium_C", "BP_StartingGate_Wide_C" }) do
            local gates = FindAllOf(clsName)
            if gates then
                for _, g in ipairs(gates) do
                    if g and g:IsValid() then
                        local okG, gfn = pcall(function() return g:GetFullName() end)
                        if okG and gfn and not string.find(gfn, "Default__", 1, true) and not clearedTutorialActors[gfn] then
                            clearedTutorialActors[gfn] = true
                            pcall(function() g:SetActorEnableCollision(false) end)
                            pcall(function() g:SetActorHiddenInGame(true) end)
                            Log("[TutorialFix] Opened arena starting gate in Tutorial: " .. tostring(gfn))
                        end
                    end
                end
            end
        end
    end
end

LoopAsync(4000, function()
    if inHudTick then return false end
    inHudTick = true
    ExecuteInGameThread(function()
        pcall(function()
            ClearBrokenTutorialDoors()
            RestoreHUD("AutoCheck", false)
        end)
        inHudTick = false
    end)
    return false
end)

RegisterKeyBind(Key.F9, function()
    ExecuteInGameThread(function()
        pcall(function()
            RestoreHUD("F9_Manual", true)
        end)
    end)
end)

RegisterKeyBind(Key.F6, function()
    ExecuteInGameThread(function()
        pcall(function()
            ToggleItemStore()
        end)
    end)
end)

-- PageUp = Switch to Blue Team (Team 0 / Team 1), PageDown = Switch to Red Team (Team 1 / Team 2)
pcall(function()
    RegisterKeyBind(Key.PAGE_UP, function()
        ExecuteInGameThread(function()
            pcall(function() SwitchViewingTeam(0, "BLUE TEAM") end)
        end)
    end)
    RegisterKeyBind(Key.PAGE_DOWN, function()
        ExecuteInGameThread(function()
            pcall(function() SwitchViewingTeam(1, "RED TEAM") end)
        end)
    end)
end)

-- Insert key: take an in-engine Unreal screenshot WITH full UMG HUD (Shot showui)
local function TakeEngineShot(tag)
    local pc = GetLocalPlayerController()
    local ksl = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
    if pc and pc:IsValid() and ksl and ksl:IsValid() then
        ksl:ExecuteConsoleCommand(pc, "Shot showui", pc)
        Log("[HUDFix] Captured in-engine screenshot (Shot showui) tag=" .. tostring(tag))
    end
end

pcall(function()
    RegisterKeyBind(Key.INSERT, function()
        ExecuteInGameThread(function()
            pcall(function() TakeEngineShot("INSERT") end)
        end)
    end)
end)

-- Optional automated visual verification sequence (only active when SLIMECORE_AUTO_SHOT=1)
if os.getenv("SLIMECORE_AUTO_SHOT") == "1" then
    local autoStep = 0
    LoopAsync(5000, function()
        autoStep = autoStep + 1
        ExecuteInGameThread(function()
            pcall(function()
                local pc = GetLocalPlayerController()
                local ksl = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
                if not (pc and pc:IsValid() and ksl and ksl:IsValid()) then return end
                if autoStep == 3 then
                    TakeEngineShot("01_Lobby")
                elseif autoStep == 4 then
                    ToggleItemStore()
                elseif autoStep == 5 then
                    TakeEngineShot("02_ItemStore")
                    ToggleItemStore()
                elseif autoStep == 6 then
                    ksl:ExecuteConsoleCommand(pc, "CHEAT_SkipRoundState", pc)
                elseif autoStep == 7 then
                    ksl:ExecuteConsoleCommand(pc, "CHEAT_SkipRoundState", pc)
                elseif autoStep == 10 then
                    TakeEngineShot("03_Arena")
                elseif autoStep == 14 then
                    TakeEngineShot("04_Combat")
                end
            end)
        end)
        return autoStep >= 15
    end)
end

Log("SLiMECORE_HUDFix loaded (HUD + ArenaStatus + AlertBar + F6 Store + F9 Refresh + PageUp/PageDown Team Switch)!")
