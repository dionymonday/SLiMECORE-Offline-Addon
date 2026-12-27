-- SLiMECORE_GASWatchdog (Phase 2 + Post-Ult TargetActor Cleanup)
-- Automatically recovers orphaned GAS abilities (e.g., GA_SlimeCreep_ActivateOnDeath_C after respawn,
-- stuck Reload/Ult/Propulsion/Target abilities) and cleans up orphaned GameplayAbilityTargetActors
-- after Ultimates (e.g., GA_Scanner_AirStrike_C) so primary fire, reload, and Slime Charge stay responsive.
-- Zero manual hotkeys required; fully pcall-wrapped with inTick guard and retry rate-limiting.

local LOG_PREFIX = "[GASWatchdog] "
local DIAG_LOG_PATH = "ue4ss\\Mods\\SLiMECORE_GASWatchdog\\GASWatchdog_Diag.log"

local function NowStr()
    return os.date("!%Y-%m-%dT%H:%M:%SZ")
end

local function Log(msg)
    local line = string.format("[%s] %s%s", NowStr(), LOG_PREFIX, tostring(msg))
    print(line .. "\n")
    pcall(function()
        local f = io.open(DIAG_LOG_PATH, "a")
        if f then
            f:write(line .. "\n")
            f:close()
        end
    end)
end

-- Start fresh log each session
pcall(function()
    local f = io.open(DIAG_LOG_PATH, "w")
    if f then
        f:write(string.format("[%s] %s=== SLiMECORE_GASWatchdog Phase 2 + TargetActor Cleanup Initialized ===\n", NowStr(), LOG_PREFIX))
        f:close()
    end
end)

local inTick = false
local inTickSince = 0
local tickCounter = 0
local idleCounter = 0
local postReleaseCheckAt = 0
local attachedWorld = ""
local activeTracker = {} -- key -> { name, cat, firstSeen, pawnFnAtStart, attempts, lastAttempt }
local blockedInputBypass = false
local cachedLocalPC = nil
local cachedLocalASC = nil
local cachedLocalASCAddr = nil
local lastAttachedPawnFn = ""
local wasRDown = false
local prevLMB = false
local prevRMB = false
local justConfirmedUlt = false
local slimeChargeTriggeredThisHold = false
local loggedBypassLMB = false
local loggedBypassR = false
local loggedInput5Abilities = false
local loggedSlimeFormProps = false
local loggedAbilityTagProbe = false
local keyLMB = nil
local keyRMB = nil
local keyR = nil

local IGNORED_PASSIVE_PATTERNS = {
    "ga_passive_",
    "passive",
    "toggle",
    "indicator",
    "ga_golddrip_c",
    "ga_slowonprimary_c",
    "ga_convertmaxhealthtoshield_c",
    "ga_itemstoreundomanager_c",
    "ga_activate_toggleslimeform_c",
    "ga_event_slimeform_staminaindicatorcontroller_c",
    "ga_pausestaminaregenincombat_c",
    "ga_reducestaminaregenincombat_c",
    "ga_siege_teamcaptain_",
    "item_mtrb_timetrial_",
}

local function IsIgnoredPassive(name)
    local low = string.lower(name or "")
    for _, pat in ipairs(IGNORED_PASSIVE_PATTERNS) do
        if string.find(low, pat, 1, true) ~= nil then
            return true
        end
    end
    return false
end

-- Returns category ("ondeath", "reload", "ult", "propulsion", "target", "generic") or nil
local function ClassifyWatchTarget(name)
    if IsIgnoredPassive(name) then return nil end
    local low = string.lower(name or "")
    if string.find(low, "ondeath", 1, true) ~= nil then
        return "ondeath"
    elseif string.find(low, "reload", 1, true) ~= nil then
        return "reload"
    elseif string.find(low, "ult", 1, true) ~= nil or string.find(low, "railgun", 1, true) ~= nil or string.find(low, "airstrike", 1, true) ~= nil then
        return "ult"
    elseif string.find(low, "propulsion", 1, true) ~= nil then
        return "propulsion"
    elseif string.find(low, "target", 1, true) ~= nil then
        return "target"
    end
    return "generic"
end

local function SafeClassName(obj)
    if not obj then return "nil" end
    local ok, res = pcall(function()
        if obj.IsValid and not obj:IsValid() then return "invalid" end
        local cls = obj:GetClass()
        if cls and cls:IsValid() then
            return cls:GetFName():ToString()
        end
        return obj:GetFName():ToString()
    end)
    return (ok and res) or "unknown"
end

local function SafeFullName(obj)
    if not obj then return "" end
    local ok, fn = pcall(function()
        if obj.IsValid and not obj:IsValid() then return "" end
        return obj:GetFullName()
    end)
    return (ok and fn) or ""
end

local function GetLocalPC()
    local pcs = FindAllOf("PlayerController")
    if not pcs then return nil, "" end
    for _, pc in ipairs(pcs) do
        if pc and pc:IsValid() then
            local fn = SafeFullName(pc)
            if fn ~= "" and not string.find(fn, "Default__", 1, true) then
                local isLocal = true
                pcall(function()
                    if pc.IsLocalController then
                        isLocal = (pc:IsLocalController() == true)
                    end
                end)
                if isLocal then
                    return pc, fn
                end
            end
        end
    end
    return nil, ""
end

local function GetLocalPawn(pc)
    if not pc or not pc:IsValid() then return nil end
    local ok, pawn = pcall(function() return pc:K2_GetPawn() end)
    if ok and pawn and pawn:IsValid() then return pawn end
    ok, pawn = pcall(function() return pc.Pawn end)
    if ok and pawn and pawn:IsValid() then return pawn end
    return nil
end

local function IsLivingHeroPawn(pawn)
    if not pawn or not pawn:IsValid() then return false end
    local cls = string.lower(SafeClassName(pawn))
    if cls == "nil" or cls == "invalid" or cls == "unknown" then return false end
    if string.find(cls, "spectator", 1, true) ~= nil then return false end
    return true
end

local function GetLocalASC(pc, pawn)
    if pc and pc:IsValid() then
        local okPs, asc = pcall(function()
            local ps = pc.PlayerState
            if ps and ps:IsValid() and ps.AbilitySystemComponent and ps.AbilitySystemComponent:IsValid() then
                return ps.AbilitySystemComponent
            end
            return nil
        end)
        if okPs and asc then return asc end
    end
    if pawn and pawn:IsValid() then
        local okP, asc = pcall(function()
            if pawn.AbilitySystemComponent and pawn.AbilitySystemComponent:IsValid() then
                return pawn.AbilitySystemComponent
            end
            return nil
        end)
        if okP and asc then return asc end
    end
    return nil
end

local function GetFirstActiveInstance(spec)
    local inst = nil
    pcall(function()
        local pi = spec.PrimaryInstance
        if pi and pi:IsValid() then inst = pi end
    end)
    if inst then return inst end
    pcall(function()
        local ni = spec.NonReplicatedInstances
        if ni and ni:GetArrayNum() > 0 then
            local first = ni[1]
            if first and first:IsValid() then inst = first end
        end
    end)
    if inst then return inst end
    pcall(function()
        local ri = spec.ReplicatedInstances
        if ri and ri:GetArrayNum() > 0 then
            local first = ri[1]
            if first and first:IsValid() then inst = first end
        end
    end)
    return inst
end

local function CancelAbilitySpec(asc, spec)
    local methodUsed = nil
    local inst = GetFirstActiveInstance(spec)
    if inst then
        local ok1 = pcall(function()
            inst:K2_CancelAbility()
            methodUsed = "Inst:K2_CancelAbility"
        end)
        local stillActive = 0
        pcall(function() stillActive = spec.ActiveCount or 0 end)
        if (not ok1) or stillActive > 0 then
            pcall(function()
                inst:K2_EndAbility()
                methodUsed = (methodUsed and (methodUsed .. "+") or "") .. "Inst:K2_EndAbility"
            end)
        end
    end

    local stillActive = 0
    pcall(function() stillActive = spec.ActiveCount or 0 end)
    if stillActive > 0 and asc then
        pcall(function()
            if spec.Handle and spec.ActivationInfo then
                asc:ServerCancelAbility(spec.Handle, spec.ActivationInfo)
                methodUsed = (methodUsed and (methodUsed .. "+") or "") .. "ASC:ServerCancelAbility"
            end
        end)
    end
    return methodUsed
end

local function TryRecoverSpec(asc, spec, name, reason)
    local methodUsed = CancelAbilitySpec(asc, spec)

    local postCount = -1
    pcall(function() postCount = spec.ActiveCount or 0 end)
    Log(string.format("AUTO-RECOVERED stuck ability: %s | Reason=%s | Method=%s | PostActiveCount=%d",
        name, reason, tostring(methodUsed or "none"), postCount))
end

local function IsUltActive(asc)
    local active = false
    if not asc then return false end
    pcall(function()
        if not asc:IsValid() then return end
        local items = asc.ActivatableAbilities.Items
        if not items or not items.ForEach then return end
        items:ForEach(function(_, elem)
            if active then return end
            pcall(function()
                local spec = elem:get()
                if not spec then return end
                local ac = 0
                pcall(function() ac = spec.ActiveCount or 0 end)
                if ac <= 0 then return end
                local ab = spec.Ability
                if ab and ab:IsValid() then
                    local cat = ClassifyWatchTarget(SafeClassName(ab))
                    if cat == "ult" or cat == "target" then
                        active = true
                    end
                end
            end)
        end)
    end)
    return active
end

local function CleanupOrphanedTargetActors(ultName)
    ExecuteWithDelay(500, function()
        ExecuteInGameThread(function()
            pcall(function()
                local pc, pcFn = GetLocalPC()
                if not pc then return end
                local pawn = GetLocalPawn(pc)
                local pawnFn = SafeFullName(pawn)
                local asc = GetLocalASC(pc, pawn)

                -- Never cancel or clean up if a new Ult/targeting ability has already started
                if IsUltActive(asc) then return end

                -- 1. Release GAS targeting bindings on local ASC
                if asc then
                    pcall(function() asc:TargetCancel() end)
                end

                -- 2. Gather unique candidate TargetActors from ASC.SpawnedTargetActors + world FindAllOf
                local candidates = {}
                local seenFn = {}

                local function addCandidate(ta)
                    if not ta then return end
                    local okV, valid = pcall(function() return ta:IsValid() end)
                    if not okV or not valid then return end
                    local fn = SafeFullName(ta)
                    if fn == "" or string.find(fn, "Default__", 1, true) or seenFn[fn] then return end
                    seenFn[fn] = true
                    candidates[#candidates + 1] = ta
                end

                if asc then
                    pcall(function()
                        local spawned = asc.SpawnedTargetActors
                        if spawned and spawned.ForEach then
                            spawned:ForEach(function(_, elem)
                                pcall(function() addCandidate(elem:get()) end)
                            end)
                        end
                    end)
                end

                pcall(function()
                    local tas = FindAllOf("GameplayAbilityTargetActor")
                    if tas then
                        for _, ta in ipairs(tas) do
                            addCandidate(ta)
                        end
                    end
                end)

                -- 3. Narrow cleanup: ONLY local-player-owned GroundTrace / WithTargetingAids
                local cleanedNames = {}
                for _, ta in ipairs(candidates) do
                    local clsName = SafeClassName(ta)
                    local lowCls = string.lower(clsName)
                    if string.find(lowCls, "groundtrace", 1, true) ~= nil
                        or string.find(lowCls, "withtargetingaids", 1, true) ~= nil then
                        local isOwnedByLocal = false
                        pcall(function()
                            local ownFn = SafeFullName(ta:GetOwner())
                            if (pawnFn ~= "" and ownFn == pawnFn) or (pcFn ~= "" and ownFn == pcFn) then
                                isOwnedByLocal = true
                            end
                        end)
                        if not isOwnedByLocal then
                            pcall(function()
                                local srcFn = SafeFullName(ta.SourceActor)
                                if (pawnFn ~= "" and srcFn == pawnFn) or (pcFn ~= "" and srcFn == pcFn) then
                                    isOwnedByLocal = true
                                end
                            end)
                        end
                        if not isOwnedByLocal then
                            pcall(function()
                                local priPcFn = SafeFullName(ta.PrimaryPC)
                                if pcFn ~= "" and priPcFn == pcFn then
                                    isOwnedByLocal = true
                                end
                            end)
                        end
                        if isOwnedByLocal then
                            pcall(function()
                                local hasValidAsc = false
                                pcall(function()
                                    hasValidAsc = (ta.OwningAbility ~= nil and ta.OwningAbility:IsValid())
                                end)
                                if hasValidAsc then
                                    ta:CancelTargeting()
                                end
                            end)
                            pcall(function() ta:K2_DestroyActor() end)
                            cleanedNames[#cleanedNames + 1] = clsName
                        end
                    end
                end

                if #cleanedNames > 0 then
                    Log(string.format("AUTO-CLEANED TargetActors: count=%d (%s) [after %s]",
                        #cleanedNames, table.concat(cleanedNames, ", "), tostring(ultName)))
                else
                    Log(string.format("AUTO-CLEANED TargetActors: count=0 [after %s, TargetCancel called]", tostring(ultName)))
                end
            end)
        end)
    end)
end

local function IsPrimaryShotAbilityName(cname)
    local low = string.lower(cname or "")
    return (string.find(low, "primaryfire", 1, true) ~= nil or string.find(low, "fire", 1, true) ~= nil)
        and string.find(low, "charge", 1, true) == nil
        and string.find(low, "beam", 1, true) == nil
end

local function LogPawnSlimeFormPropsOnce(pawn)
    if loggedSlimeFormProps or not pawn then return end
    local okV, valid = pcall(function() return pawn:IsValid() end)
    if not okV or not valid then return end
    loggedSlimeFormProps = true

    local found = {}
    local seen = {}
    pcall(function()
        local cls = pawn:GetClass()
        local depth = 0
        while cls and cls:IsValid() and depth < 24 do
            depth = depth + 1
            pcall(function()
                cls:ForEachProperty(function(prop)
                    pcall(function()
                        if not prop then return end
                        local pname = prop:GetFName():ToString()
                        if not pname or pname == "" or seen[pname] then return end
                        local low = string.lower(pname)
                        if string.find(low, "slime", 1, true) == nil and string.find(low, "form", 1, true) == nil then
                            return
                        end
                        local propCls = ""
                        pcall(function() propCls = prop:GetClass():GetFName():ToString() end)
                        if string.find(propCls, "Bool", 1, true) == nil
                            and string.find(propCls, "Enum", 1, true) == nil
                            and string.find(propCls, "Byte", 1, true) == nil
                            and string.find(propCls, "Int", 1, true) == nil then
                            return
                        end
                        local okVal, val = pcall(function() return pawn[pname] end)
                        if okVal and (type(val) == "boolean" or type(val) == "number" or type(val) == "string") then
                            seen[pname] = true
                            found[#found + 1] = string.format("%s=%s", pname, tostring(val))
                        end
                    end)
                end)
            end)
            local okSup, sup = pcall(function() return cls:GetSuperStruct() end)
            if not okSup or not sup or not sup:IsValid() then break end
            cls = sup
        end
    end)
    table.sort(found)
    Log(string.format("PAWN_SLIME_PROPS [%s] (%d): %s",
        SafeClassName(pawn), #found, (#found > 0 and table.concat(found, " | ") or "(none)")))
end

local function IsInSlimeForm(asc, pawn)
    if not asc then return false end
    local okValid, valid = pcall(function() return asc:IsValid() end)
    if not okValid or not valid then return false end

    -- Exact tag check proven via ABILITY_TAGS + HAS_TAG_PROBE
    local okTag, hasSlime = pcall(function()
        return asc:HasMatchingGameplayTag({ TagName = FName("State.SlimeForm") })
    end)
    if okTag then
        return (hasSlime == true)
    end
    return false
end

local function LogInput5AbilitiesOnce(asc, tag)
    if loggedInput5Abilities or not asc then return end
    local okV, valid = pcall(function() return asc:IsValid() end)
    if not okV or not valid then return end
    local found = {}
    pcall(function()
        local items = asc.ActivatableAbilities.Items
        if not items or not items.ForEach then return end
        items:ForEach(function(_, elem)
            pcall(function()
                local spec = elem:get()
                if not spec or spec.InputID ~= 5 then return end
                local ab = spec.Ability
                if not ab or not ab:IsValid() then return end
                local ac = 0
                pcall(function() ac = spec.ActiveCount or 0 end)
                found[#found + 1] = string.format("%s(ActiveCount=%d)", SafeClassName(ab), ac)
            end)
        end)
    end)
    if #found > 0 or tag == "PostUlt" then
        loggedInput5Abilities = true
        Log(string.format("INPUT5_ABILITIES [%s] (%d): %s",
            tostring(tag), #found, (#found > 0 and table.concat(found, ", ") or "(none)")))
    end
end

local function CancelActiveSlimeCharge(asc)
    local canceledAny = false
    if not asc then return false end
    pcall(function()
        if not asc:IsValid() then return end
        local items = asc.ActivatableAbilities.Items
        if not items or not items.ForEach then return end

        items:ForEach(function(_, elem)
            pcall(function()
                local spec = elem:get()
                if not spec or spec.InputID ~= 5 then return end
                local ab = spec.Ability
                if not ab or not ab:IsValid() then return end

                if IsPrimaryShotAbilityName(SafeClassName(ab)) then return end

                local ac = 0
                pcall(function() ac = spec.ActiveCount or 0 end)
                if ac <= 0 then return end

                canceledAny = true
                CancelAbilitySpec(asc, spec)
            end)
        end)
    end)
    return canceledAny
end

local function ClearInput5PressedFlags(asc)
    if not asc then return end
    pcall(function()
        if not asc:IsValid() then return end
        local items = asc.ActivatableAbilities.Items
        if not items or not items.ForEach then return end
        items:ForEach(function(_, elem)
            pcall(function()
                local spec = elem:get()
                if spec and spec.InputID == 5 then
                    pcall(function() spec.InputPressed = false end)
                end
            end)
        end)
    end)
end

local function ReadGameplayTagNames(tagContainer)
    local names = {}
    if not tagContainer then return names end
    pcall(function()
        local arr = tagContainer.GameplayTags
        if arr and arr.ForEach then
            arr:ForEach(function(_, elem)
                pcall(function()
                    local tag = elem:get()
                    if tag and tag.TagName then
                        names[#names + 1] = tag.TagName:ToString()
                    end
                end)
            end)
        end
    end)
    return names
end

local function LogAbilityTagsAndHasTagProbeOnce(asc)
    if loggedAbilityTagProbe or not asc then return end
    local okV, valid = pcall(function() return asc:IsValid() end)
    if not okV or not valid then return end
    loggedAbilityTagProbe = true

    local sampleTag = nil
    pcall(function()
        local items = asc.ActivatableAbilities.Items
        if not items or not items.ForEach then return end
        items:ForEach(function(_, elem)
            pcall(function()
                local spec = elem:get()
                if not spec or not spec.Ability or not spec.Ability:IsValid() then return end
                local cname = SafeClassName(spec.Ability)
                local low = string.lower(cname)
                if string.find(low, "primaryfire", 1, true) ~= nil
                    or string.find(low, "slimecharge", 1, true) ~= nil then
                    local req = {}
                    local blk = {}
                    pcall(function() req = ReadGameplayTagNames(spec.Ability.ActivationRequiredTags) end)
                    pcall(function() blk = ReadGameplayTagNames(spec.Ability.ActivationBlockedTags) end)
                    if not sampleTag and #req > 0 then sampleTag = req[1] end
                    if not sampleTag and #blk > 0 then sampleTag = blk[1] end
                    Log(string.format("ABILITY_TAGS[%s]: Required=(%s) | Blocked=(%s)",
                        cname,
                        (#req > 0 and table.concat(req, ", ") or "none"),
                        (#blk > 0 and table.concat(blk, ", ") or "none")))
                end
            end)
        end)
    end)

    local probeTag = sampleTag or "State.SlimeForm"
    local okCall, resVal = pcall(function()
        return asc:HasMatchingGameplayTag({ TagName = FName(probeTag) })
    end)
    if okCall then
        Log(string.format("HAS_TAG_PROBE[tag=%s]: ok=true res=%s", probeTag, tostring(resVal)))
    else
        Log(string.format("HAS_TAG_PROBE[tag=%s]: ok=false err=%s", probeTag, tostring(resVal)))
    end
end

local function LogASCInputProbes(asc, pawn, pc, stage)
    local bindingsObj = nil
    local bindingsLen = 0
    local bindingVals = {}
    local bindingsStr = "not_reflected"

    if asc then
        pcall(function()
            if not asc:IsValid() then return end

            -- 1. Probe BlockedAbilityBindings (TArray<uint8>, 1-indexed in UE4SS: slot 6 = InputID 5, slot 10 = InputID 9)
            local okB, b = pcall(function() return asc.BlockedAbilityBindings end)
            if not okB then
                bindingsStr = "not_reflected(err:" .. tostring(b) .. ")"
            elseif b == nil then
                bindingsStr = "not_reflected(nil)"
            else
                local okLen, len = pcall(function() return b:GetArrayNum() end)
                if okLen and type(len) == "number" then
                    bindingsObj = b
                    bindingsLen = len
                    local parts = {}
                    for i = 1, len do
                        local okE, ev = pcall(function() return b[i] end)
                        local numVal = okE and tonumber(ev) or nil
                        bindingVals[i] = numVal
                        parts[#parts + 1] = string.format("[%d]=%s", i, tostring(okE and ev or "err"))
                    end
                    bindingsStr = string.format("len=%d {%s}", len, (#parts > 0 and table.concat(parts, ",") or ""))
                else
                    bindingsStr = "not_reflected(" .. tostring(b) .. ")"
                end
            end
        end)
    end

    -- 2. Probe GenericConfirmInputID & GenericCancelInputID
    local function probeIntProp(propName)
        if not asc then return "no_asc" end
        local okP, val = pcall(function() return asc[propName] end)
        if not okP then
            return "not_reflected(err:" .. tostring(val) .. ")"
        elseif type(val) ~= "number" then
            return "not_reflected(" .. tostring(val) .. ")"
        end
        return tostring(val)
    end
    local confirmIdStr = probeIntProp("GenericConfirmInputID")
    local cancelIdStr = probeIntProp("GenericCancelInputID")

    -- 3. Fallback: count live GameplayAbilityTargetActor instances & list only local-owned ones
    local pawnFn = SafeFullName(pawn)
    local pcFn = SafeFullName(pc)
    local totalTA = 0
    local localTAs = {}
    pcall(function()
        local tas = FindAllOf("GameplayAbilityTargetActor")
        if tas then
            for _, ta in ipairs(tas) do
                pcall(function()
                    if not ta or not ta:IsValid() then return end
                    local fn = SafeFullName(ta)
                    if fn == "" or string.find(fn, "Default__", 1, true) then return end
                    totalTA = totalTA + 1
                    local isLocal = false
                    pcall(function()
                        local ownFn = SafeFullName(ta:GetOwner())
                        if (pawnFn ~= "" and ownFn == pawnFn) or (pcFn ~= "" and ownFn == pcFn) then isLocal = true end
                    end)
                    if not isLocal then
                        pcall(function()
                            local srcFn = SafeFullName(ta.SourceActor)
                            if (pawnFn ~= "" and srcFn == pawnFn) or (pcFn ~= "" and srcFn == pcFn) then isLocal = true end
                        end)
                    end
                    if not isLocal then
                        pcall(function()
                            local priFn = SafeFullName(ta.PrimaryPC)
                            if pcFn ~= "" and priFn == pcFn then isLocal = true end
                        end)
                    end
                    if isLocal then
                        localTAs[#localTAs + 1] = SafeClassName(ta)
                    end
                end)
            end
        end
    end)

    Log(string.format("ASC_PROBE[%s]: BlockedAbilityBindings=%s | GenericConfirmInputID=%s | GenericCancelInputID=%s | TargetActors(total=%d,local=%d)=%s",
        tostring(stage), bindingsStr, confirmIdStr, cancelIdStr,
        totalTA, #localTAs, (#localTAs > 0 and table.concat(localTAs, ", ") or "none")))

    return bindingsObj, bindingsLen, bindingVals
end

local function CancelStuckPostReleaseAbilities(asc)
    local canceledSlimeCharge = false
    if not asc then return false end
    pcall(function()
        if not asc:IsValid() then return end
        local items = asc.ActivatableAbilities.Items
        if not items or not items.ForEach then return end

        -- Pass 1: check if GA_Event_SlimeCharge_Launch_C is active (never cache spec pointers outside ForEach)
        local launchActive = false
        items:ForEach(function(_, elem)
            pcall(function()
                local spec = elem:get()
                if not spec then return end
                local ac = 0
                pcall(function() ac = spec.ActiveCount or 0 end)
                if ac <= 0 then return end
                local ab = spec.Ability
                if not ab or not ab:IsValid() then return end
                if string.find(string.lower(SafeClassName(ab)), "slimecharge_launch", 1, true) ~= nil then
                    launchActive = true
                end
            end)
        end)

        -- Pass 2: cancel stuck specs directly inside ForEach
        items:ForEach(function(_, elem)
            pcall(function()
                local spec = elem:get()
                if not spec then return end
                local ac = 0
                pcall(function() ac = spec.ActiveCount or 0 end)
                if ac <= 0 then return end
                local ab = spec.Ability
                if not ab or not ab:IsValid() then return end
                local low = string.lower(SafeClassName(ab))
                if string.find(low, "slimecharge_launch", 1, true) ~= nil then
                    return
                elseif string.find(low, "slimecharge", 1, true) ~= nil then
                    if not launchActive then
                        canceledSlimeCharge = true
                        CancelAbilitySpec(asc, spec)
                    end
                elseif string.find(low, "primaryfire_instant", 1, true) ~= nil then
                    CancelAbilitySpec(asc, spec)
                end
            end)
        end)
    end)
    return canceledSlimeCharge
end

local function CleanupStuckBeamVFX(asc, pawn)
    CancelActiveSlimeCharge(asc)

    local pawnFn = SafeFullName(pawn)
    if pawnFn == "" then return end

    pcall(function()
        local cues = FindAllOf("GameplayCueNotify_Actor")
        if cues then
            for _, gc in ipairs(cues) do
                pcall(function()
                    if not gc or not gc:IsValid() then return end
                    local fn = SafeFullName(gc)
                    if fn == "" or string.find(fn, "Default__", 1, true) then return end
                    local ownerFn = ""
                    pcall(function() ownerFn = SafeFullName(gc:GetOwner()) end)
                    if ownerFn ~= pawnFn then return end
                    local low = string.lower(SafeClassName(gc))
                    if string.find(low, "charge", 1, true) ~= nil
                        or string.find(low, "beam", 1, true) ~= nil
                        or string.find(low, "slimecharge", 1, true) ~= nil then
                        pcall(function() gc:K2_DestroyActor() end)
                    end
                end)
            end
        end
    end)

    pcall(function()
        local ncs = FindAllOf("NiagaraComponent")
        if ncs then
            for _, nc in ipairs(ncs) do
                pcall(function()
                    if not nc or not nc:IsValid() then return end
                    local fn = SafeFullName(nc)
                    if fn == "" or string.find(fn, "Default__", 1, true) then return end
                    local ownerFn = ""
                    pcall(function() ownerFn = SafeFullName(nc:GetOwner()) end)
                    if ownerFn ~= pawnFn then return end
                    local low = string.lower(fn)
                    local assetLow = ""
                    pcall(function()
                        if nc.Asset and nc.Asset:IsValid() then
                            assetLow = string.lower(SafeFullName(nc.Asset))
                        end
                    end)
                    if string.find(low, "beam", 1, true) ~= nil
                        or string.find(low, "charge", 1, true) ~= nil
                        or string.find(low, "tether", 1, true) ~= nil
                        or string.find(assetLow, "beam", 1, true) ~= nil
                        or string.find(assetLow, "charge", 1, true) ~= nil
                        or string.find(assetLow, "tether", 1, true) ~= nil then
                        pcall(function() nc:DeactivateImmediate() end)
                    end
                end)
            end
        end
    end)
end

local function RecoverPostUltInput(ultName)
    ExecuteWithDelay(500, function()
        ExecuteInGameThread(function()
            xpcall(function()
                Log("==== POST-ULT INPUT RECOVERY (+0.5s after " .. tostring(ultName) .. ") ====")
                local pc, pcFn = GetLocalPC()
                if not pc then
                    Log("  No local PC.")
                    return
                end
                local pawn = GetLocalPawn(pc)
                local pawnFn = SafeFullName(pawn)
                local asc = GetLocalASC(pc, pawn)

                -- Never interfere if a new Ult/targeting ability has already started
                if IsUltActive(asc) then
                    Log("  Skipped post-ult recovery (new Ult/targeting ability is active).")
                    return
                end

                -- 0. Clear UserAbilityActivationInhibited & stuck spec.InputPressed on ASC
                if asc then
                    local inhibVal = "unreadable"
                    local okProp, pv = pcall(function() return asc.UserAbilityActivationInhibited end)
                    if okProp and pv ~= nil then inhibVal = tostring(pv) end
                    local okFn, fv = pcall(function() return asc:GetUserAbilityActivationInhibited() end)
                    if okFn and fv ~= nil then inhibVal = inhibVal .. " (fn=" .. tostring(fv) .. ")" end
                    Log("  ASC.UserAbilityActivationInhibited=" .. inhibVal)
                    if pv == true or fv == true then
                        pcall(function() asc.UserAbilityActivationInhibited = false end)
                        pcall(function() asc:SetUserAbilityActivationInhibited(false) end)
                        Log("  CLEARED UserAbilityActivationInhibited -> false")
                    end

                    local releasedInputs = {}
                    local keyStates = {}
                    pcall(function()
                        local items = asc.ActivatableAbilities.Items
                        if items and items.ForEach then
                            items:ForEach(function(_, elem)
                                pcall(function()
                                    local spec = elem:get()
                                    if not spec or not spec.Ability then return end
                                    local cname = SafeClassName(spec.Ability)
                                    local low = string.lower(cname)
                                    local inpId = -999
                                    local inpPressed = false
                                    pcall(function() inpId = spec.InputID end)
                                    pcall(function() inpPressed = (spec.InputPressed == true) end)

                                    if string.find(low, "primaryfire", 1, true) ~= nil
                                        or string.find(low, "reload", 1, true) ~= nil
                                        or string.find(low, "slimecharge", 1, true) ~= nil then
                                        keyStates[#keyStates + 1] = string.format("%s(InputID=%s,Pressed=%s)", cname, tostring(inpId), tostring(inpPressed))
                                    end

                                    if inpPressed then
                                        pcall(function() asc:ReleaseInputID(inpId) end)
                                        pcall(function() spec.InputPressed = false end)
                                        releasedInputs[#releasedInputs + 1] = string.format("%s(InputID=%s)", cname, tostring(inpId))
                                    end
                                end)
                            end)
                        end
                    end)
                    Log("  KeyAbilityInputState: " .. (#keyStates > 0 and table.concat(keyStates, " | ") or "(none)"))
                    if #releasedInputs > 0 then
                        Log("  RELEASED_STUCK_INPUTS: " .. table.concat(releasedInputs, ", "))
                    end

                    -- 0b. Call minimal reflected ASC input-reset functions (avoid InputCancel/CLearHeldInputs/FlushPressedKeys)
                    local function callAscReset(label, fn)
                        local ok, err = pcall(fn)
                        if not ok then
                            Log(string.format("  ASC_RESET_ERR[%s]: %s", label, tostring(err)))
                        end
                    end

                    callAscReset("TargetCancel", function() asc:TargetCancel() end)
                    callAscReset("ReleaseInputID(5)", function() asc:ReleaseInputID(5) end)
                    callAscReset("ReleaseInputID(9)", function() asc:ReleaseInputID(9) end)
                    ClearInput5PressedFlags(asc)
                    prevLMB = false
                    slimeChargeTriggeredThisHold = false
                    LogInput5AbilitiesOnce(asc, "PostUlt")
                    LogPawnSlimeFormPropsOnce(pawn)
                    CleanupStuckBeamVFX(asc, pawn)
                end

                -- 2. Scan Enhanced Input Mapping Contexts (IMC_*) & pop any stuck targeting/ult IMCs
                local activeIMCs = {}
                local removedIMCs = {}
                pcall(function()
                    local subs = FindAllOf("EnhancedInputLocalPlayerSubsystem")
                    local sub = nil
                    if subs then
                        for _, s in ipairs(subs) do
                            if s and s:IsValid() and not string.find(SafeFullName(s), "Default__", 1, true) then
                                sub = s
                                break
                            end
                        end
                    end
                    if sub then
                        local imcs = FindAllOf("InputMappingContext")
                        if imcs then
                            for _, imc in ipairs(imcs) do
                                if imc and imc:IsValid() then
                                    local fn = SafeFullName(imc)
                                    if fn ~= "" and not string.find(fn, "Default__", 1, true) then
                                        local shortName = fn:match("([^%.]+)$") or fn
                                        local hasIt = false
                                        pcall(function() hasIt = sub:HasMappingContext(imc) == true end)
                                        if hasIt then
                                            activeIMCs[#activeIMCs + 1] = shortName
                                            local low = string.lower(shortName)
                                            if string.find(low, "airstrike", 1, true) ~= nil
                                                or string.find(low, "target", 1, true) ~= nil
                                                or string.find(low, "ult", 1, true) ~= nil
                                                or string.find(low, "block", 1, true) ~= nil then
                                                pcall(function() sub:RemoveMappingContext(imc) end)
                                                removedIMCs[#removedIMCs + 1] = shortName
                                                Log("  REMOVED_STUCK_IMC: " .. shortName)
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    else
                        Log("  EnhancedInputLocalPlayerSubsystem not found.")
                    end
                end)
                Log(string.format("  ActiveIMCs (%d): %s",
                    #activeIMCs, (#activeIMCs > 0 and table.concat(activeIMCs, ", ") or "(none)")))

                -- 3. Check for any visible targeting/AirStrike/Ult UserWidgets
                local visWidgets = {}
                pcall(function()
                    local widgets = FindAllOf("UserWidget")
                    if widgets then
                        for _, w in ipairs(widgets) do
                            if w and w:IsValid() then
                                local fn = SafeFullName(w)
                                if fn ~= "" and not string.find(fn, "Default__", 1, true) then
                                    local cname = SafeClassName(w)
                                    local low = string.lower(cname)
                                    if string.find(low, "airstrike", 1, true) ~= nil
                                        or string.find(low, "target", 1, true) ~= nil
                                        or string.find(low, "ult", 1, true) ~= nil then
                                        local isVis = false
                                        pcall(function() isVis = w:IsVisible() == true end)
                                        if isVis then
                                            visWidgets[#visWidgets + 1] = cname
                                        end
                                    end
                                end
                            end
                        end
                    end
                end)
                Log(string.format("  VisibleTargetingWidgets (%d): %s",
                    #visWidgets, (#visWidgets > 0 and table.concat(visWidgets, ", ") or "(none)")))
                Log("==== END POST-ULT INPUT RECOVERY ====")
            end, function(err)
                Log("POST_ULT_RECOVERY_ERR: " .. tostring(err))
            end)
        end)
    end)

    -- 1-shot probe + direct PressInputID(5) test (+ guarded zeroing experiment) at +1.0s after ULT_END
    ExecuteWithDelay(1000, function()
        ExecuteInGameThread(function()
            pcall(function()
                local pc, _ = GetLocalPC()
                if not pc then
                    Log("  DIRECT_PRESS_5_TEST: skipped (no PC)")
                    return
                end
                local pawn = GetLocalPawn(pc)
                local asc = GetLocalASC(pc, pawn)
                if not asc or not asc:IsValid() then
                    Log("  DIRECT_PRESS_5_TEST: skipped (ASC invalid)")
                    return
                end
                if IsUltActive(asc) then
                    Log("  DIRECT_PRESS_5_TEST: skipped (new Ult/targeting ability is active)")
                    return
                end

                local bindingsObj, bindingsLen, bindingVals = LogASCInputProbes(asc, pawn, pc, "ULT_END+1.0s")

                local function readPrimaryFireState()
                    local ac, pr = -1, false
                    pcall(function()
                        local items = asc.ActivatableAbilities.Items
                        if items and items.ForEach then
                            items:ForEach(function(_, elem)
                                pcall(function()
                                    local spec = elem:get()
                                    if spec and spec.Ability and string.find(string.lower(SafeClassName(spec.Ability)), "primaryfire", 1, true) ~= nil then
                                        ac = spec.ActiveCount or 0
                                        pr = (spec.InputPressed == true)
                                    end
                                end)
                            end)
                        end
                    end)
                    return ac, pr
                end

                local preActive, _ = readPrimaryFireState()
                if preActive > 0 then
                    Log(string.format("  DIRECT_PRESS_5_TEST: skipped (PrimaryFire already active, preActive=%d)", preActive))
                    return
                end

                local okP, errP = pcall(function() asc:PressInputID(5) end)
                local activeAfter, pressedAfter = readPrimaryFireState()
                local okR, errR = pcall(function() asc:ReleaseInputID(5) end)
                local errInfo = ""
                if not okP then errInfo = errInfo .. " | PressErr=" .. tostring(errP) end
                if not okR then errInfo = errInfo .. " | ReleaseErr=" .. tostring(errR) end
                Log(string.format("  DIRECT_PRESS_5_TEST: ok=%s | PrimaryFire preActive=%d ActiveCount=%d Activated=%s InputPressed=%s%s",
                    tostring(okP), preActive, activeAfter, tostring(activeAfter > 0), tostring(pressedAfter), errInfo))

                -- Guarded zeroing experiment: ONLY if BlockedAbilityBindings[6] (InputID 5) is non-zero
                if bindingsObj and bindingsLen >= 6 and bindingVals[6] and bindingVals[6] > 0 then
                    local okZ6, errZ6 = pcall(function() bindingsObj[6] = 0 end)
                    local rb6 = "err"
                    pcall(function() rb6 = tostring(bindingsObj[6]) end)
                    Log(string.format("  ZERO_EXPERIMENT_SLOT6: was=%d writeOk=%s err=%s readback=%s",
                        bindingVals[6], tostring(okZ6), tostring(okZ6 and "none" or errZ6), rb6))

                    local pre2, _ = readPrimaryFireState()
                    if pre2 == 0 then
                        local okP2, _ = pcall(function() asc:PressInputID(5) end)
                        local ac2, pr2 = readPrimaryFireState()
                        pcall(function() asc:ReleaseInputID(5) end)
                        Log(string.format("  ZERO_EXPERIMENT_RETEST: ok=%s | PrimaryFire ActiveCount=%d Activated=%s InputPressed=%s",
                            tostring(okP2), ac2, tostring(ac2 > 0), tostring(pr2)))
                        if okP2 and ac2 > 0 and pr2 == true then
                            activeAfter = ac2
                            pressedAfter = pr2
                        end
                    end

                    if bindingsLen >= 10 and bindingVals[10] and bindingVals[10] > 0 then
                        local okZ10, errZ10 = pcall(function() bindingsObj[10] = 0 end)
                        local rb10 = "err"
                        pcall(function() rb10 = tostring(bindingsObj[10]) end)
                        Log(string.format("  ZERO_EXPERIMENT_SLOT10: was=%d writeOk=%s err=%s readback=%s",
                            bindingVals[10], tostring(okZ10), tostring(okZ10 and "none" or errZ10), rb10))
                    end
                end

                if okP and activeAfter == 0 and not pressedAfter then
                    if not blockedInputBypass then
                        blockedInputBypass = true
                        Log("  BYPASS_ENABLED: Native BlockedAbilityBindings detected; routing InputID 5/9 to TryActivateAbilityByClass")
                    end
                elseif okP and preActive == 0 and activeAfter > 0 and pressedAfter == true and blockedInputBypass then
                    blockedInputBypass = false
                    Log("  BYPASS_DISABLED: Native input recovered")
                end
            end)
        end)
    end)
end

-- 250ms automatic watchdog tick (invoked on Game Thread from the single unified LoopAsync)
local function RunWatchdogTick()
    pcall(function()
        local pc, pcFn = GetLocalPC()
        if not pc or string.find(pcFn, "MainMenu", 1, true) then
            activeTracker = {}
            attachedWorld = ""
            blockedInputBypass = false
            cachedLocalPC = nil
            cachedLocalASC = nil
            cachedLocalASCAddr = nil
            lastAttachedPawnFn = ""
            wasRDown = false
            prevLMB = false
            prevRMB = false
            justConfirmedUlt = false
            slimeChargeTriggeredThisHold = false
            postReleaseCheckAt = 0
            loggedBypassLMB = false
            loggedBypassR = false
            loggedInput5Abilities = false
            loggedSlimeFormProps = false
            loggedAbilityTagProbe = false
            return
        end

        local pawn = GetLocalPawn(pc)
        local asc = GetLocalASC(pc, pawn)
        if not asc then
            cachedLocalPC = pc
            cachedLocalASC = nil
            return
        end

            local curPawnFn = SafeFullName(pawn)
            local curAscAddr = nil
            pcall(function() curAscAddr = asc:GetAddress() end)

            local worldKey = pcFn:match("([^%.]+)%.") or pcFn
            if attachedWorld ~= worldKey then
                attachedWorld = worldKey
                activeTracker = {}
                blockedInputBypass = false
                cachedLocalPC = pc
                cachedLocalASC = asc
                cachedLocalASCAddr = curAscAddr
                lastAttachedPawnFn = curPawnFn
                wasRDown = false
                prevLMB = false
                prevRMB = false
                justConfirmedUlt = false
                slimeChargeTriggeredThisHold = false
                loggedBypassLMB = false
                loggedBypassR = false
                loggedInput5Abilities = false
                loggedSlimeFormProps = false
                loggedAbilityTagProbe = false
                Log(string.format("Attached to match (%s | Pawn=%s)", worldKey, SafeClassName(pawn)))
                LogInput5AbilitiesOnce(asc, "MatchAttach")
                LogPawnSlimeFormPropsOnce(pawn)
                LogAbilityTagsAndHasTagProbeOnce(asc)
                LogASCInputProbes(asc, pawn, pc, "Baseline")
            elseif curAscAddr ~= nil and curAscAddr ~= cachedLocalASCAddr then
                activeTracker = {}
                blockedInputBypass = false
                cachedLocalPC = pc
                cachedLocalASC = asc
                cachedLocalASCAddr = curAscAddr
                lastAttachedPawnFn = curPawnFn
                wasRDown = false
                prevLMB = false
                prevRMB = false
                justConfirmedUlt = false
                slimeChargeTriggeredThisHold = false
                pcall(function() asc:ReleaseInputID(5) end)
                ClearInput5PressedFlags(asc)
            elseif curPawnFn ~= "" and curPawnFn ~= lastAttachedPawnFn then
                cachedLocalPC = pc
                cachedLocalASC = asc
                cachedLocalASCAddr = curAscAddr
                lastAttachedPawnFn = curPawnFn
                wasRDown = false
                prevLMB = false
                prevRMB = false
                justConfirmedUlt = false
                slimeChargeTriggeredThisHold = false
                pcall(function() asc:ReleaseInputID(5) end)
                ClearInput5PressedFlags(asc)
            else
                cachedLocalPC = pc
                cachedLocalASC = asc
            end

            local now = os.time()
            local livingHero = IsLivingHeroPawn(pawn)
            local seenNow = {}

            pcall(function()
                local items = asc.ActivatableAbilities.Items
                if not items then return end
                items:ForEach(function(idx, elem)
                    local okSpec, spec = pcall(function() return elem:get() end)
                    if not okSpec or not spec then return end

                    local activeCount = 0
                    pcall(function() activeCount = spec.ActiveCount or 0 end)
                    if activeCount <= 0 then return end

                    local abObj = nil
                    pcall(function() abObj = spec.Ability end)
                    local abName = SafeClassName(abObj)
                    local cat = ClassifyWatchTarget(abName)
                    if not cat then return end

                    local key = tostring(idx) .. ":" .. abName
                    seenNow[key] = true

                    local rec = activeTracker[key]
                    if not rec then
                        activeTracker[key] = {
                            name = abName,
                            cat = cat,
                            firstSeen = now,
                            pawnFnAtStart = curPawnFn,
                            attempts = 0,
                            lastAttempt = 0,
                        }
                        if cat == "ult" then
                            Log(string.format("ULT_START: %s (ActiveCount=%d)", abName, activeCount))
                        end
                        return
                    end

                    local dur = now - rec.firstSeen
                    local shouldRecover = false
                    local reason = ""

                    if cat == "ondeath" then
                        if livingHero and curPawnFn ~= "" and curPawnFn ~= rec.pawnFnAtStart and dur >= 2 then
                            shouldRecover = true
                            reason = string.format("respawned_living_hero(%ds)", dur)
                        elseif dur >= 15 then
                            shouldRecover = true
                            reason = string.format("ondeath_hard_timeout(%ds)", dur)
                        end
                    elseif cat == "reload" then
                        if dur >= 5 then
                            shouldRecover = true
                            reason = string.format("reload_timeout(%ds)", dur)
                        end
                    elseif cat == "ult" then
                        if dur >= 15 then
                            shouldRecover = true
                            reason = string.format("ult_timeout(%ds)", dur)
                        end
                    elseif cat == "propulsion" or cat == "target" then
                        if dur >= 8 then
                            shouldRecover = true
                            reason = string.format("%s_timeout(%ds)", cat, dur)
                        end
                    elseif cat == "generic" then
                        if dur > 12 then
                            shouldRecover = true
                            reason = "generic_non_passive(>12s)"
                        end
                    end

                    if shouldRecover and rec.attempts < 5 and (now - rec.lastAttempt) >= 4 then
                        rec.attempts = rec.attempts + 1
                        rec.lastAttempt = now
                        TryRecoverSpec(asc, spec, abName, reason)
                        if cat == "ult" then
                            pcall(function() asc:ReleaseInputID(5) end)
                            ClearInput5PressedFlags(asc)
                            prevLMB = false
                            slimeChargeTriggeredThisHold = false
                            CleanupStuckBeamVFX(asc, pawn)
                        end
                    end
                end)
            end)

            -- Prune abilities that ended cleanly; trigger TargetActor cleanup after Ult ends
            for key, rec in pairs(activeTracker) do
                if not seenNow[key] then
                    if rec.cat == "ult" then
                        Log(string.format("ULT_END: %s (Duration=%ds)", rec.name, now - rec.firstSeen))
                        LogASCInputProbes(asc, pawn, pc, "ULT_END")
                        pcall(function() asc:ReleaseInputID(5) end)
                        ClearInput5PressedFlags(asc)
                        prevLMB = false
                        slimeChargeTriggeredThisHold = false
                        CleanupStuckBeamVFX(asc, pawn)
                        CleanupOrphanedTargetActors(rec.name)
                        RecoverPostUltInput(rec.name)
                    end
                    activeTracker[key] = nil
                end
            end
    end)
end

local function ActivateByInputID(asc, targetId)
    local activatedAny = false
    pcall(function()
        local items = asc.ActivatableAbilities.Items
        if not items or not items.ForEach then return end

        if targetId == 5 then
            local primaryFireActive = false
            local primaryFireClasses = {}

            items:ForEach(function(_, elem)
                pcall(function()
                    local spec = elem:get()
                    if not spec or spec.InputID ~= 5 then return end
                    local ab = spec.Ability
                    if not ab or not ab:IsValid() then return end

                    if not IsPrimaryShotAbilityName(SafeClassName(ab)) then return end

                    local isActive = false
                    pcall(function()
                        if (spec.ActiveCount or 0) > 0 then
                            isActive = true
                        end
                    end)
                    if not isActive then
                        pcall(function()
                            if spec.IsActive and spec:IsActive() then
                                isActive = true
                            end
                        end)
                    end
                    if isActive then
                        primaryFireActive = true
                        return
                    end

                    local abCls = ab:GetClass()
                    if abCls and abCls:IsValid() then
                        pcall(function() spec.InputPressed = true end)
                        primaryFireClasses[#primaryFireClasses + 1] = abCls
                    end
                end)
            end)

            -- Guard: do not spam-restart an already-active primary shot ability every 50ms
            if primaryFireActive then return end

            for _, abCls in ipairs(primaryFireClasses) do
                local okA, resA = pcall(function() return asc:TryActivateAbilityByClass(abCls, true) end)
                if okA and resA == true then
                    activatedAny = true
                    break
                end
            end
            return
        end

        local candidates = {}
        items:ForEach(function(_, elem)
            pcall(function()
                local spec = elem:get()
                if not spec or spec.InputID ~= targetId then return end
                local ab = spec.Ability
                if ab and ab:IsValid() then
                    local abCls = ab:GetClass()
                    if abCls and abCls:IsValid() then
                        candidates[#candidates + 1] = abCls
                    end
                end
            end)
        end)

        for _, abCls in ipairs(candidates) do
            local okA, resA = pcall(function() return asc:TryActivateAbilityByClass(abCls, true) end)
            if okA and resA == true then
                activatedAny = true
                break
            end
        end
    end)
    return activatedAny
end

local function TryActivateSlimeCharge(asc)
    local activated = false
    pcall(function()
        local items = asc.ActivatableAbilities.Items
        if not items or not items.ForEach then return end

        local chargeClasses = {}
        local alreadyActive = false
        items:ForEach(function(_, elem)
            pcall(function()
                local spec = elem:get()
                if not spec or spec.InputID ~= 5 then return end
                local ab = spec.Ability
                if not ab or not ab:IsValid() then return end

                local cname = SafeClassName(ab)
                if IsPrimaryShotAbilityName(cname) then return end

                local ac = 0
                pcall(function() ac = spec.ActiveCount or 0 end)
                if ac > 0 then
                    alreadyActive = true
                    return
                end

                local abCls = ab:GetClass()
                if abCls and abCls:IsValid() then
                    pcall(function() spec.InputPressed = true end)
                    chargeClasses[#chargeClasses + 1] = abCls
                end
            end)
        end)

        if alreadyActive then return end

        for _, abCls in ipairs(chargeClasses) do
            local okA, resA = pcall(function() return asc:TryActivateAbilityByClass(abCls, true) end)
            if okA and resA == true then
                activated = true
                break
            end
        end
    end)
    return activated
end

-- 50ms direct PC key-polling bypass tick (runs on Game Thread inside the single unified LoopAsync)
local function RunKeyBypassTick()
    pcall(function()
        if not blockedInputBypass then return end
        local pc = cachedLocalPC
        local asc = cachedLocalASC
        if not pc or not pc:IsValid() or not asc or not asc:IsValid() then return end
        local pawn = GetLocalPawn(pc)

            -- Run deferred post-release stuck-ability check inline (no per-click ExecuteWithDelay closures)
            if postReleaseCheckAt > 0 and os.clock() >= postReleaseCheckAt then
                postReleaseCheckAt = 0
                if not prevLMB then
                    local canceledCharge = CancelStuckPostReleaseAbilities(asc)
                    if canceledCharge then
                        CleanupStuckBeamVFX(asc, pawn)
                    end
                end
            end

            -- Gate poller when mouse cursor is visible (menus / store / dialogs)
            local cursorShown = false
            pcall(function() cursorShown = (pc.bShowMouseCursor == true) end)
            if cursorShown then
                prevLMB = false
                prevRMB = false
                justConfirmedUlt = false
                wasRDown = false
                return
            end

            if not keyLMB then keyLMB = { KeyName = FName("LeftMouseButton") } end
            if not keyRMB then keyRMB = { KeyName = FName("RightMouseButton") } end
            if not keyR then keyR = { KeyName = FName("R") } end

            -- LMB (InputID=5) & Ult Confirm/Cancel: strictly gated behind blockedInputBypass
            local okLMB, lmbDown = pcall(function() return pc:IsInputKeyDown(keyLMB) end)
            local isLMBDown = (okLMB and lmbDown == true)
            local okRMB, rmbDown = pcall(function() return pc:IsInputKeyDown(keyRMB) end)
            local isRMBDown = (okRMB and rmbDown == true)

            if blockedInputBypass then
                -- If an Ult or targeting ability is actively aiming, route LMB -> Confirm and RMB -> Cancel
                if IsUltActive(asc) then
                    if not prevLMB and isLMBDown then
                        pcall(function() asc:TargetConfirm() end)
                        pcall(function() asc:InputConfirm() end)
                        justConfirmedUlt = true
                        Log("BYPASS_ULT_CONFIRM: LMB")
                    end
                    if not prevRMB and isRMBDown then
                        pcall(function() asc:TargetCancel() end)
                        pcall(function() asc:InputCancel() end)
                        Log("BYPASS_ULT_CANCEL: RMB")
                    end
                    prevLMB = isLMBDown
                    prevRMB = isRMBDown
                else
                    prevRMB = isRMBDown

                    if justConfirmedUlt then
                        if not isLMBDown then
                            justConfirmedUlt = false
                        end
                        prevLMB = isLMBDown
                    else
                        local inSlime = IsInSlimeForm(asc, pawn)

                        if prevLMB and not isLMBDown then
                            slimeChargeTriggeredThisHold = false
                            pcall(function() asc:ReleaseInputID(5) end)
                            ClearInput5PressedFlags(asc)
                            postReleaseCheckAt = os.clock() + 0.35
                        end

                        if isLMBDown then
                            if inSlime then
                                -- Slime Form: activate Slime Charge once per hold; never call PrimaryFire
                                if (not prevLMB) or (not slimeChargeTriggeredThisHold) then
                                    TryActivateSlimeCharge(asc)
                                    slimeChargeTriggeredThisHold = true
                                end
                            else
                                -- Human Form: PrimaryFire only; never call TryActivateSlimeCharge
                                local fired = ActivateByInputID(asc, 5)
                                if fired and not loggedBypassLMB then
                                    loggedBypassLMB = true
                                    Log("BYPASS_KEY_FIRED: LMB")
                                end
                            end
                        end

                        prevLMB = isLMBDown
                    end
                end
            end

            -- R (InputID=9): edge-triggered once per press
            local okR, rDown = pcall(function() return pc:IsInputKeyDown(keyR) end)
            if okR and rDown == true then
                if not wasRDown then
                    wasRDown = true
                    local fired = ActivateByInputID(asc, 9)
                    if fired and not loggedBypassR then
                        loggedBypassR = true
                        Log("BYPASS_KEY_FIRED: R")
                    end
                end
            else
                wasRDown = false
            end
    end)
end

-- Single static Game Thread tick function (zero per-tick closure allocations)
local function GameThreadTick()
    pcall(function()
        if blockedInputBypass then
            RunKeyBypassTick()
            tickCounter = tickCounter + 1
            if (tickCounter % 5) == 0 then
                RunWatchdogTick()
            end
        else
            tickCounter = 0
            RunWatchdogTick()
        end
    end)
    inTick = false
end

-- Single unified LoopAsync (eliminates concurrent Lua worker-thread races on UE4SS lua_State*)
LoopAsync(50, function()
    local nowC = os.clock()
    if inTick and (nowC - inTickSince) < 2.0 then return false end
    if not blockedInputBypass then
        idleCounter = idleCounter + 1
        if (idleCounter % 5) ~= 0 then return false end
    else
        idleCounter = 0
    end
    inTick = true
    inTickSince = nowC
    ExecuteInGameThread(GameThreadTick)
    return false
end)
