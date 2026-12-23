local _, ns = ...

local Queston = {}
ns.Queston = Queston

local function SafeNumber(Q, val)
    if Q and type(Q.SafeNumber) == "function" then
        return Q:SafeNumber(val)
    end
    local n = tonumber(val)
    if type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge then
        return n
    end
    return nil
end

local function SafeString(Q, val, fallback)
    if Q and type(Q.SafeString) == "function" then
        return Q:SafeString(val, fallback or "")
    end
    if type(val) == "string" then
        return val
    end
    return fallback or ""
end

local function SplitCSV(csv)
    local out = {}
    if type(csv) ~= "string" or csv == "" then
        return out
    end
    for item in csv:gmatch("([^,]+)") do
        if item ~= "" then
            out[#out + 1] = item
        end
    end
    return out
end

local function IsValidRawKey(key)
    if type(key) ~= "string" or key == "" then
        return false
    end
    if key == "turnins" or key == "log" or key == "bagplan" then
        return true
    end
    if key:match("^zone:%d+$")
        or key:match("^dungeon:%-?%d+$")
        or key:match("^chain:.+$")
        or key:match("^quest:%d+$")
        or key:match("^missed:%d+$")
        or key:match("^near:%d+:%d+:%d+$")
        or key:match("^bags:[%d%.]+$") then
        return true
    end
    return false
end

local function ApplyRawKeys(Q, rawKeys, ordered)
    local planner = Q and Q.Planner
    if not planner
        or type(planner.CharState) ~= "function"
        or type(planner.SetMix) ~= "function"
        or type(planner.SetPartsOrdered) ~= "function"
        or type(planner.RequestPlan) ~= "function" then
        return false, "noplanner"
    end

    local validKeys = {}
    for _, key in ipairs(rawKeys or {}) do
        if IsValidRawKey(key) then
            validKeys[#validKeys + 1] = key
        end
    end
    if not validKeys[1] then
        return false, "no_valid_keys"
    end

    pcall(planner.SetMix, planner, validKeys)
    pcall(planner.SetPartsOrdered, planner, ordered == true)

    local okState, state = pcall(planner.CharState, planner)
    if not okState or type(state) ~= "table" then
        return false, "no_char_state"
    end

    if state.mix then
        state.chosen = "mix"
    else
        local zone = validKeys[1]:match("^zone:(%d+)$")
        if zone and type(planner.ChooseZone) == "function" then
            pcall(planner.ChooseZone, planner, tonumber(zone))
        elseif type(planner.Choose) == "function" then
            pcall(planner.Choose, planner, validKeys[1])
        else
            state.chosen = validKeys[1]
        end
    end

    state.following = true
    planner.chosen = nil
    planner.guidedKey = nil

    if Q.GuideBroker and type(Q.GuideBroker.TakeOver) == "function" then
        pcall(Q.GuideBroker.TakeOver, Q.GuideBroker, "plan")
    end
    pcall(planner.RequestPlan, planner, "follow")
    if type(Q.RequestRefresh) == "function" then
        pcall(Q.RequestRefresh, Q, "party-plan-sync")
    end

    local titles = {}
    if type(planner.PartTitle) == "function" then
        for _, key in ipairs(validKeys) do
            local okT, title = pcall(planner.PartTitle, planner, key)
            titles[#titles + 1] = (okT and type(title) == "string" and title ~= "") and title or key
        end
    else
        titles = validKeys
    end
    return true, table.concat(titles, ", ")
end

local function ApplyCarryPlan(Q)
    local planner = Q and Q.Planner
    if not planner or type(planner.CharState) ~= "function" or type(planner.RequestPlan) ~= "function" then
        return false, "noplanner"
    end
    local okState, state = pcall(planner.CharState, planner)
    if not okState or type(state) ~= "table" then
        return false, "no_char_state"
    end

    state.mix = nil
    state.chosen = "carry"
    state.following = true
    planner.chosen = nil
    planner.guidedKey = nil

    if Q.GuideBroker and type(Q.GuideBroker.TakeOver) == "function" then
        pcall(Q.GuideBroker.TakeOver, Q.GuideBroker, "plan")
    end
    pcall(planner.RequestPlan, planner, "follow")
    if type(Q.RequestRefresh) == "function" then
        pcall(Q.RequestRefresh, Q, "party-plan-sync")
    end
    return true, "Your quests"
end

function Queston:Get()
    local q = rawget(_G, "QuestonForever")
    if type(q) == "table" then
        return q
    end
    return nil
end

function Queston:IsQuestInLog(questID)
    if type(questID) ~= "number" or questID <= 0 then
        return false
    end
    local Q = self:Get()
    if Q and Q.QuestState and type(Q.QuestState.InLog) == "function" then
        local ok, inLog = pcall(Q.QuestState.InLog, Q.QuestState, questID)
        if ok and inLog then
            return true
        end
    end
    if C_QuestLog and type(C_QuestLog.IsOnQuest) == "function" then
        local ok, onQuest = pcall(C_QuestLog.IsOnQuest, questID)
        if ok and onQuest == true then
            return true
        end
    end
    return false
end

function Queston:ResolveQuestTitle(questID)
    if not questID or questID <= 0 then
        return ""
    end
    if C_QuestLog and type(C_QuestLog.GetTitleForQuestID) == "function" then
        local ok, title = pcall(C_QuestLog.GetTitleForQuestID, questID)
        if ok and type(title) == "string" and title ~= "" then
            return title
        end
    end
    local Q = self:Get()
    if Q and Q.Data and type(Q.Data.QuestTitle) == "function" then
        local ok, title = pcall(Q.Data.QuestTitle, Q.Data, questID)
        if ok and type(title) == "string" and title ~= "" then
            return title
        end
    end
    return ""
end

function Queston:CapturePlan()
    local Q = self:Get()
    if not Q then
        return nil, "queston_missing"
    end

    local planner = Q.Planner
    local rawKeys = {}
    if planner and type(planner.PlanParts) == "function" then
        local okParts, parts = pcall(planner.PlanParts, planner)
        if okParts and type(parts) == "table" then
            rawKeys = parts
        end
    end

    local charState = {}
    if planner and type(planner.CharState) == "function" then
        local okState, st = pcall(planner.CharState, planner)
        if okState and type(st) == "table" then
            charState = st
        end
    end
    local ordered = charState.mixOrdered == true

    local route, reportOrErr, code, encReason
    local routes = Q.PlanRoutes
    if routes and type(routes.FromPlan) == "function" and type(routes.Encode) == "function" then
        local okFrom, r, rep = pcall(routes.FromPlan, routes)
        if okFrom and type(r) == "table" then
            route = r
            local okEnc, c, er = pcall(routes.Encode, routes, r)
            if okEnc and type(c) == "string" and c ~= "" then
                code = c
            else
                encReason = okEnc and er or c
            end
        else
            reportOrErr = okFrom and rep or r
        end
    end

    local keysCSV = table.concat(rawKeys, ",")
    local wireCode
    if type(code) == "string" and code ~= "" then
        wireCode = string.format("R|%s|%s|%s", ordered and "1" or "0", keysCSV, code)
    elseif #rawKeys > 0 then
        wireCode = string.format("K|%s|%s", ordered and "1" or "0", keysCSV)
    elseif charState.chosen == "carry" then
        wireCode = "C|carry"
    else
        return nil, tostring(reportOrErr or encReason or "no_active_plan")
    end

    local planName = route and route.name or nil
    if (not planName or planName == "") and planner and type(planner.Shown) == "function" then
        local okShown, shown = pcall(planner.Shown, planner)
        if okShown and type(shown) == "table" and type(shown.title) == "string" and shown.title ~= "" then
            planName = shown.title
        end
    end
    if not planName or planName == "" then
        planName = (#rawKeys > 0 and keysCSV) or "Your quests"
    end

    return {
        code = wireCode,
        name = tostring(planName or "Plan"),
        parts = #rawKeys,
    }, nil
end

function Queston:ApplyPlan(wireCode, onResult, attempt)
    local Q = self:Get()
    if not Q then
        if onResult then onResult(false, "", "queston_missing") end
        return false, "queston_missing"
    end
    if InCombatLockdown and InCombatLockdown() then
        if onResult then onResult(false, "", "combat") end
        return false, "combat"
    end

    if type(wireCode) ~= "string" or wireCode == "" then
        if onResult then onResult(false, "", "empty_plan") end
        return false, "empty_plan"
    end

    local kind = wireCode:sub(1, 2)
    if kind == "C|" then
        local okCarry, nameOrErr = ApplyCarryPlan(Q)
        if onResult then onResult(okCarry, okCarry and nameOrErr or "", okCarry and nil or nameOrErr) end
        return okCarry, okCarry and nil or nameOrErr
    end

    if kind == "K|" then
        local ordFlag, keysCSV = wireCode:match("^K|([01])|(.*)$")
        if not ordFlag then
            if onResult then onResult(false, "", "bad_key_plan") end
            return false, "bad_key_plan"
        end
        local okRaw, nameOrErr = ApplyRawKeys(Q, SplitCSV(keysCSV), ordFlag == "1")
        if onResult then onResult(okRaw, okRaw and nameOrErr or "", okRaw and nil or nameOrErr) end
        return okRaw, okRaw and nil or nameOrErr
    end

    local ordered = false
    local rawKeys = {}
    local qrCode = wireCode
    if kind == "R|" then
        local ordFlag, keysCSV, inner = wireCode:match("^R|([01])|([^|]*)|(.+)$")
        if not ordFlag then
            if onResult then onResult(false, "", "bad_route_envelope") end
            return false, "bad_route_envelope"
        end
        ordered = (ordFlag == "1")
        rawKeys = SplitCSV(keysCSV)
        qrCode = inner
    end

    local routes = Q.PlanRoutes
    if routes and type(routes.Decode) == "function" and type(routes.Follow) == "function" then
        local okDec, route, decReason = pcall(routes.Decode, routes, qrCode)
        if okDec and type(route) == "table" then
            local okFollow, applied, followWhy = pcall(routes.Follow, routes, route)
            if okFollow and applied == true then
                if type(Q.RequestRefresh) == "function" then
                    pcall(Q.RequestRefresh, Q, "party-plan-sync")
                end
                if onResult then onResult(true, tostring(route.name or ""), nil) end
                return true, nil
            end

            local tryNum = attempt or 1
            if okFollow and followWhy == "reading" and tryNum < 4 and C_Timer and type(C_Timer.After) == "function" then
                ns.Log:Info(ns.L.CHAT_PLAN_RETRYING, true)
                C_Timer.After(1.0, function()
                    Queston:ApplyPlan(wireCode, onResult, tryNum + 1)
                end)
                return true, "retrying"
            end

            if rawKeys[1] then
                ns.Log:Debug("PLAN", "PlanRoutes:Follow failed (" .. tostring(okFollow and followWhy or applied) .. "), falling back to raw keys")
                local okRaw, nameOrErr = ApplyRawKeys(Q, rawKeys, ordered)
                if okRaw then
                    local label = (route.name and route.name ~= "") and route.name or nameOrErr
                    if onResult then onResult(true, tostring(label), nil) end
                    return true, nil
                end
                if onResult then onResult(false, route.name or "", nameOrErr) end
                return false, nameOrErr
            end

            local err = tostring(okFollow and (followWhy or "follow_failed") or applied)
            if onResult then onResult(false, route.name or "", err) end
            return false, err
        elseif rawKeys[1] then
            ns.Log:Debug("PLAN", "PlanRoutes:Decode failed (" .. tostring(okDec and decReason or route) .. "), falling back to raw keys")
            local okRaw, nameOrErr = ApplyRawKeys(Q, rawKeys, ordered)
            if onResult then onResult(okRaw, okRaw and nameOrErr or "", okRaw and nil or nameOrErr) end
            return okRaw, okRaw and nil or nameOrErr
        else
            local err = tostring(okDec and (decReason or "decode_failed") or route)
            if onResult then onResult(false, "", err) end
            return false, err
        end
    end

    if rawKeys[1] then
        local okRaw, nameOrErr = ApplyRawKeys(Q, rawKeys, ordered)
        if onResult then onResult(okRaw, okRaw and nameOrErr or "", okRaw and nil or nameOrErr) end
        return okRaw, okRaw and nil or nameOrErr
    end

    if onResult then onResult(false, "", "planroutes_unsupported") end
    return false, "planroutes_unsupported"
end

local function ExtractNativeWaypoint(Q)
    if not (C_Map and type(C_Map.HasUserWaypoint) == "function" and type(C_Map.GetUserWaypoint) == "function") then
        return nil
    end
    local hasOK, hasWP = pcall(C_Map.HasUserWaypoint)
    if not hasOK or hasWP ~= true then
        return nil
    end
    local getOK, point = pcall(C_Map.GetUserWaypoint)
    if not getOK or type(point) ~= "table" then
        return nil
    end
    local mapID = SafeNumber(Q, point.uiMapID)
    local pos = point.position
    local x, y
    if type(pos) == "table" then
        if type(pos.GetXY) == "function" then
            local posOK, px, py = pcall(pos.GetXY, pos)
            if posOK then
                x, y = SafeNumber(Q, px), SafeNumber(Q, py)
            end
        else
            x, y = SafeNumber(Q, pos.x), SafeNumber(Q, pos.y)
        end
    end
    if mapID and mapID > 0 and x and y and x >= 0 and x <= 1 and y >= 0 and y <= 1 then
        return math.floor(mapID), x, y
    end
    return nil
end

local function ValidPoint(Q, mapVal, xVal, yVal)
    local m = SafeNumber(Q, mapVal)
    local px = SafeNumber(Q, xVal)
    local py = SafeNumber(Q, yVal)
    if m and m > 0 and px and py and px >= 0 and px <= 1 and py >= 0 and py <= 1 then
        return math.floor(m), px, py
    end
    return nil
end

function Queston:CaptureWaypoint()
    local Q = self:Get()
    if not Q then
        return nil, "queston_missing"
    end

    local questID = 0
    if type(Q.GetFocusedQuestID) == "function" then
        local ok, qid = pcall(Q.GetFocusedQuestID, Q)
        if ok then
            questID = math.floor(SafeNumber(Q, qid) or 0)
        end
    end
    if questID <= 0 and Q.Integrations then
        questID = math.floor(SafeNumber(Q, Q.Integrations.followQuestID) or 0)
    end

    local currentStep = nil
    if Q.Planner and type(Q.Planner.CurrentStep) == "function" then
        local okStep, step = pcall(Q.Planner.CurrentStep, Q.Planner)
        if okStep and type(step) == "table" then
            currentStep = step
        end
    end

    if questID <= 0 and currentStep and Q.Planner and type(Q.Planner.Leads) == "function" and Q.Planner:Leads() then
        if type(Q.Planner.StepFocusQuest) == "function" then
            local okQ, qid = pcall(Q.Planner.StepFocusQuest, Q.Planner, currentStep)
            if okQ then
                questID = math.floor(SafeNumber(Q, qid) or 0)
            end
        end
        if questID <= 0 and type(currentStep.questIDs) == "table" then
            questID = math.floor(SafeNumber(Q, currentStep.questIDs[1]) or 0)
        end
    end
    if questID < 0 then
        questID = 0
    end

    local mapID, x, y, title = 0, 0, 0, ""

    -- 1. ShortestPath active journey
    local sp = Q.ShortestPath
    if sp then
        local guiding = type(sp.IsGuiding) == "function" and sp:IsGuiding() == true
        if guiding and type(sp.active) == "table" then
            local m, px, py = ValidPoint(Q, sp.active.map, sp.active.x, sp.active.y)
            if m then
                mapID, x, y = m, px, py
                title = SafeString(Q, sp.active.title, "")
            end
        end
        -- 2. ShortestPath.asked (valid even in travel mode / PathLab / NavArrow)
        if mapID == 0 and type(sp.asked) == "table" then
            local m, px, py = ValidPoint(Q, sp.asked.map, sp.asked.x, sp.asked.y)
            if m then
                mapID, x, y = m, px, py
                title = SafeString(Q, sp.asked.title, "")
            end
        end
    end

    -- 3. Active Chronicle plan's current step target
    if mapID == 0 and currentStep and Q.Planner and type(Q.Planner.StepTarget) == "function" then
        local okT, sm, sx, sy, st = pcall(Q.Planner.StepTarget, Q.Planner, currentStep)
        if okT then
            local m, px, py = ValidPoint(Q, sm, sx, sy)
            if m then
                mapID, x, y = m, px, py
                title = SafeString(Q, st or currentStep.title, "")
            end
        end
    end

    -- 4. Queston Integrations waypoint
    if mapID == 0 and Q.Integrations and type(Q.Integrations.waypoint) == "table" then
        local wp = Q.Integrations.waypoint
        local m, px, py = ValidPoint(Q, wp.mapID or wp.map, wp.x, wp.y)
        if m then
            mapID, x, y = m, px, py
            title = SafeString(Q, wp.title, "")
        end
    end

    -- 5. Persisted NavArrow asked destination
    if mapID == 0 and type(Q.charDB) == "table" and type(Q.charDB.navArrowAsked) == "table" then
        local kept = Q.charDB.navArrowAsked
        local m, px, py = ValidPoint(Q, kept.map, kept.x, kept.y)
        if m then
            mapID, x, y = m, px, py
            title = SafeString(Q, kept.title, "")
        end
    end

    -- 6. Native Blizzard user waypoint
    if mapID == 0 then
        local nm, nx, ny = ExtractNativeWaypoint(Q)
        if nm then
            mapID, x, y = nm, nx, ny
        end
    end

    -- 7. Fallback: resolve coordinates for the focused quest via Queston Spawns
    if mapID == 0 and questID > 0 and Q.Spawns and type(Q.Spawns.BestTarget) == "function" then
        local okRec, record = pcall(Q.Spawns.BestTarget, Q.Spawns, questID)
        if okRec and type(record) == "table" then
            if Q.Integrations and type(Q.Integrations.Aimed) == "function" then
                local okAim, aimed = pcall(Q.Integrations.Aimed, questID, record)
                if okAim and type(aimed) == "table" then
                    record = aimed
                end
            end
            local m, px, py = ValidPoint(Q, record.uiMapID, record.x, record.y)
            if m then
                mapID, x, y = m, px, py
                if title == "" then
                    title = SafeString(Q, record.objectiveText ~= "" and record.objectiveText or record.label, "")
                end
            end
        end
    end

    if title == "" and questID > 0 then
        title = self:ResolveQuestTitle(questID)
    end

    if questID == 0 and mapID == 0 then
        return nil, "no_active_waypoint"
    end

    return {
        questID = questID,
        mapID = mapID,
        x = x,
        y = y,
        title = title,
    }, nil
end

function Queston:ApplyWaypoint(wp)
    local Q = self:Get()
    if not Q then
        return false, "queston_missing"
    end
    if type(wp) ~= "table" then
        return false, "invalid_waypoint"
    end

    local questID = math.floor(tonumber(wp.questID) or 0)
    local mapID = math.floor(tonumber(wp.mapID) or 0)
    local x = tonumber(wp.x) or 0
    local y = tonumber(wp.y) or 0
    local title = tostring(wp.title or "")

    local planLeads = Q.Planner and type(Q.Planner.Leads) == "function" and Q.Planner:Leads() == true
    local alignedStop = false
    if planLeads and questID > 0 and type(Q.Planner.FollowPick) == "function" then
        local okPick, picked = pcall(Q.Planner.FollowPick, Q.Planner, questID)
        if okPick and picked == true then
            alignedStop = true
        end
    end

    local focused = false
    if questID > 0 and self:IsQuestInLog(questID) and type(Q.SetFocusedQuestID) == "function" then
        local okFocus = pcall(Q.SetFocusedQuestID, Q, questID, "explicit")
        if okFocus then
            focused = true
        end
    end

    local setDest = false
    if mapID > 0 and Q.Integrations and type(Q.Integrations.SetWaypoint) == "function" then
        local displayTitle = title ~= "" and title or self:ResolveQuestTitle(questID)
        if displayTitle == "" then
            displayTitle = questID > 0 and ("Quest " .. questID) or ("Map " .. mapID)
        end
        local item = {
            kind = questID > 0 and "quest" or "point",
            id = questID > 0 and questID or nil,
            title = displayTitle,
            explicitPoint = true,
            waypoint = { mapID = mapID, x = x, y = y },
        }
        local source = planLeads and "chronicle" or "player"
        local okSet, res = pcall(Q.Integrations.SetWaypoint, Q.Integrations, item, { quiet = true, source = source })
        if okSet and res ~= false then
            setDest = true
        end
    end

    if mapID > 0 and not setDest and C_Map and type(C_Map.SetUserWaypoint) == "function"
        and UiMapPoint and type(UiMapPoint.CreateFromCoordinates) == "function" then
        local okPt, point = pcall(UiMapPoint.CreateFromCoordinates, mapID, x, y)
        if okPt and point then
            local okWP = pcall(C_Map.SetUserWaypoint, point)
            if okWP then
                setDest = true
                if C_SuperTrack and type(C_SuperTrack.SetSuperTrackedUserWaypoint) == "function" then
                    pcall(C_SuperTrack.SetSuperTrackedUserWaypoint, true)
                end
            end
        end
    end

    if not setDest and not focused and not alignedStop then
        return false, "nothing_applied"
    end

    local label = title ~= "" and title or self:ResolveQuestTitle(questID)
    if label == "" then
        label = questID > 0 and ("Quest " .. questID) or ("Map " .. mapID)
    end
    return true, label
end

function Queston:GetMyLogQuests()
    local list, set = {}, {}
    local Q = self:Get()
    local ids = {}

    if Q and Q.QuestState and type(Q.QuestState.LogQuestIDs) == "function" then
        local ok, qids = pcall(Q.QuestState.LogQuestIDs, Q.QuestState)
        if ok and type(qids) == "table" then
            ids = qids
        end
    elseif C_QuestLog and type(C_QuestLog.GetNumQuestLogEntries) == "function" and type(C_QuestLog.GetInfo) == "function" then
        local okN, num = pcall(C_QuestLog.GetNumQuestLogEntries)
        for i = 1, (okN and tonumber(num) or 0) do
            local okI, info = pcall(C_QuestLog.GetInfo, i)
            if okI and type(info) == "table" and not info.isHeader and info.questID and info.questID > 0 then
                ids[#ids + 1] = info.questID
            end
        end
    end

    for _, qid in ipairs(ids) do
        local questID = tonumber(qid)
        if questID and questID > 0 and not set[questID] then
            questID = math.floor(questID)
            local title = self:ResolveQuestTitle(questID)
            if title == "" then
                title = "Quest " .. questID
            end
            local complete = false
            if C_QuestLog and type(C_QuestLog.IsComplete) == "function" then
                local okC, c = pcall(C_QuestLog.IsComplete, questID)
                if okC and c == true then
                    complete = true
                end
            end
            local pushable = true
            if C_QuestLog and type(C_QuestLog.IsPushableQuest) == "function" then
                local okP, p = pcall(C_QuestLog.IsPushableQuest, questID)
                if okP then
                    pushable = (p == true)
                end
            end
            local entry = {
                questID = questID,
                title = title,
                complete = complete,
                pushable = pushable,
            }
            set[questID] = entry
            list[#list + 1] = entry
        end
    end
    return list, set
end

function Queston:IsQuestCompleted(questID)
    if type(questID) ~= "number" or questID <= 0 then
        return false
    end
    local Q = self:Get()
    if Q and Q.QuestState and type(Q.QuestState.IsCompleted) == "function" then
        local ok, done = pcall(Q.QuestState.IsCompleted, Q.QuestState, questID)
        if ok and done == true then
            return true
        end
    end
    if C_QuestLog and type(C_QuestLog.IsQuestFlaggedCompleted) == "function" then
        local ok, done = pcall(C_QuestLog.IsQuestFlaggedCompleted, questID)
        if ok and done == true then
            return true
        end
    end
    return false
end

function Queston:GetPartyQuestGroup(questID)
    local Q = self:Get()
    if Q and Q.PartyProgress and type(Q.PartyProgress.Group) == "function" then
        local ok, group = pcall(Q.PartyProgress.Group, Q.PartyProgress, questID)
        if ok and type(group) == "table" then
            return group
        end
    end

    if not (ns.Party and ns.Party:IsInParty()) then
        return nil
    end

    local members = {}
    for i = 1, 4 do
        local unit = "party" .. i
        if UnitExists and UnitExists(unit) then
            local name = (ns.Party and ns.Party:ShortName(ns.Party:FullUnitName(unit) or (UnitName and UnitName(unit)))) or unit
            local on = false
            if C_QuestLog and type(C_QuestLog.IsUnitOnQuest) == "function" then
                local okOn, res = pcall(C_QuestLog.IsUnitOnQuest, unit, questID)
                on = okOn and res == true
            end
            members[#members + 1] = {
                name = name,
                unit = unit,
                state = on and "unknown" or "none",
                fraction = 0,
            }
        end
    end
    return { members = members, others = {} }
end

function Queston:GetKnownRemoteQuests()
    local out = {}
    local Q = self:Get()
    local pp = Q and Q.PartyProgress
    if pp and type(pp.members) == "table" then
        for memberName, quests in pairs(pp.members) do
            local short = (ns.Party and ns.Party:ShortName(memberName)) or memberName
            if short and type(quests) == "table" then
                out[short] = out[short] or {}
                for qid, state in pairs(quests) do
                    local id = tonumber(qid)
                    if id and id > 0 then
                        out[short][id] = state
                    end
                end
            end
        end
    end
    return out
end

local function ReadRawPrereqs(Q, questID)
    local allList, anyList = {}, {}
    local chains = Q and Q.Chains
    if chains then
        local res
        if type(chains.Prerequisites) == "function" then
            local ok, r = pcall(chains.Prerequisites, chains, questID)
            if ok and type(r) == "table" then res = r end
        elseif type(chains.FormalPrerequisites) == "function" then
            local ok, r = pcall(chains.FormalPrerequisites, chains, questID)
            if ok and type(r) == "table" then res = r end
        end
        if type(res) == "table" then
            if type(res.all) == "table" then allList = res.all end
            if type(res.any) == "table" then anyList = res.any end
        end
    end
    if #allList == 0 and #anyList == 0 and Q and Q.Data and type(Q.Data.Quest) == "function" then
        local okG, g = pcall(Q.Data.Quest, Q.Data, questID, "preQuestGroup")
        if okG and type(g) == "table" then allList = g end
        local okS, s = pcall(Q.Data.Quest, Q.Data, questID, "preQuestSingle")
        if okS and type(s) == "table" then anyList = s end
    end
    return allList, anyList
end

function Queston:GetChainPrerequisites(questID)
    local out = {}
    local Q = self:Get()
    if not Q or type(questID) ~= "number" or questID <= 0 then
        return out
    end

    local allList, anyList = ReadRawPrereqs(Q, questID)
    local seen = {}
    local function Add(pid, groupKind)
        local id = tonumber(pid)
        if id and id > 0 then
            id = math.floor(id)
            if not seen[id] then
                seen[id] = true
                local title = self:ResolveQuestTitle(id)
                out[#out + 1] = {
                    questID = id,
                    title = title ~= "" and title or ("Quest " .. id),
                    group = groupKind,
                }
            end
        end
    end

    for _, pid in ipairs(allList) do Add(pid, "all") end
    for _, pid in ipairs(anyList) do Add(pid, "any") end
    return out
end

function Queston:EnsureChainsReady(onReady)
    local Q = self:Get()
    local chains = Q and Q.Chains
    if not chains then
        return false
    end
    if type(chains.IsReady) == "function" and chains:IsReady() == true then
        return true
    end
    if type(chains.Build) == "function" then
        pcall(chains.Build, chains, onReady, false)
    end
    return false
end

function Queston:GetOrderedPrerequisites(questID)
    local Q = self:Get()
    if not Q or type(questID) ~= "number" or questID <= 0 then
        return nil
    end

    local state = Q.QuestState
    local function Eligible(id)
        if state and type(state.ForPlayer) == "function" then
            local ok, yes = pcall(state.ForPlayer, state, id)
            if ok and yes == false then
                return false
            end
        end
        return true
    end

    local chains = Q.Chains
    local chainObj, chainIdx, chainTitle = nil, nil, nil
    local chainSet = {}
    if chains and type(chains.Of) == "function" then
        local okOf, ch, idx = pcall(chains.Of, chains, questID)
        if okOf and type(ch) == "table" then
            chainObj = ch
            chainIdx = tonumber(idx)
            if type(chains.Name) == "function" then
                local okN, cname = pcall(chains.Name, chains, ch)
                if okN and type(cname) == "string" and cname ~= "" then
                    chainTitle = cname
                end
            end
            for _, cq in ipairs(ch.quests or {}) do
                chainSet[cq] = true
            end
        end
    end

    local steps = {}
    local listed = {}
    local visited = {}
    local visits = 0

    local function AddStep(id)
        if id and id > 0 and id ~= questID and not listed[id] and Eligible(id) then
            listed[id] = true
            steps[#steps + 1] = id
        end
    end

    local function Walk(qid, depth)
        if visits >= 30 or depth > 12 or visited[qid] then
            return
        end
        visited[qid] = true
        visits = visits + 1

        local allList, anyList = ReadRawPrereqs(Q, qid)
        for _, pid in ipairs(allList) do
            local id = tonumber(pid)
            if id and id > 0 and Eligible(id) and not visited[id] then
                Walk(id, depth + 1)
                AddStep(id)
            end
        end

        local pickedAny = nil
        for _, pid in ipairs(anyList) do
            local id = tonumber(pid)
            if id and id > 0 and Eligible(id) then
                if chainSet[id] then
                    pickedAny = id
                    break
                elseif not pickedAny then
                    pickedAny = id
                end
            end
        end
        if pickedAny and not visited[pickedAny] then
            Walk(pickedAny, depth + 1)
            AddStep(pickedAny)
        end
    end

    Walk(questID, 0)

    if chainObj and type(chainObj.quests) == "table" and chainIdx and chainIdx > 1 then
        for i = 1, chainIdx - 1 do
            local cq = tonumber(chainObj.quests[i])
            if cq and cq > 0 then
                AddStep(cq)
            end
        end
    end

    if not chainTitle or chainTitle == "" then
        local t = self:ResolveQuestTitle(questID)
        chainTitle = t ~= "" and t or ("Quest " .. tostring(questID))
    end

    return {
        chainTitle = chainTitle,
        steps = steps,
        targetQuestID = questID,
    }
end

function Queston:GetPlanTargetQuests()
    local Q = self:Get()
    local planner = Q and Q.Planner
    if not planner then
        return {}
    end

    local state = Q.QuestState
    local function Eligible(id)
        if state and type(state.ForPlayer) == "function" then
            local ok, yes = pcall(state.ForPlayer, state, id)
            if ok and yes == false then
                return false
            end
        end
        return true
    end

    local out, seen = {}, {}
    local function Add(id)
        local n = tonumber(id)
        if n and n > 0 and #out < 80 then
            n = math.floor(n)
            if not seen[n] and Eligible(n) then
                seen[n] = true
                out[#out + 1] = n
            end
        end
    end

    if type(planner.Shown) == "function" then
        local okS, shown = pcall(planner.Shown, planner)
        if okS and type(shown) == "table" and type(shown.steps) == "table" then
            for _, step in ipairs(shown.steps) do
                for _, qid in ipairs(step.pickups or {}) do Add(qid) end
                for _, qid in ipairs(step.questIDs or {}) do Add(qid) end
            end
        end
    end

    if type(planner.PlanParts) == "function" then
        local okP, parts = pcall(planner.PlanParts, planner)
        if okP and type(parts) == "table" then
            for _, key in ipairs(parts) do
                local k = tostring(key)
                local qid = k:match("^quest:(%d+)$")
                if qid then
                    Add(tonumber(qid))
                elseif k:match("^chain:") and Q.Chains and type(Q.Chains.Get) == "function" then
                    local cid = k:match("^chain:(.+)$")
                    local okC, ch = pcall(Q.Chains.Get, Q.Chains, cid)
                    if (not okC or not ch) and tonumber(cid) then
                        okC, ch = pcall(Q.Chains.Get, Q.Chains, tonumber(cid))
                    end
                    if okC and type(ch) == "table" then
                        for _, cq in ipairs(ch.quests or {}) do Add(cq) end
                    end
                elseif k:match("^dungeon:") and Q.ChronicleData and type(Q.ChronicleData.DungeonIndex) == "function" then
                    local did = tonumber(k:match("^dungeon:(%-?%d+)$") or "")
                    local okI, idx = pcall(Q.ChronicleData.DungeonIndex, Q.ChronicleData)
                    if okI and type(idx) == "table" and did then
                        local nowID = type(Q.ChronicleData.DungeonNow) == "function" and Q.ChronicleData:DungeonNow(did) or did
                        local entry = idx[did] or idx[nowID]
                        if type(entry) == "table" then
                            for _, dq in ipairs(entry.quests or {}) do Add(dq) end
                        end
                    end
                elseif (k:match("^bags:") or k == "bagplan") and type(planner.PartQuests) == "function" then
                    local okB, _, held = pcall(planner.PartQuests, planner, k)
                    if okB and type(held) == "table" then
                        for _, bq in ipairs(held) do Add(bq) end
                    end
                end
            end
        end
    end

    return out
end

function Queston:GetQuestStarterPoint(questID)
    local Q = self:Get()
    if not Q or not Q.Spawns or type(questID) ~= "number" or questID <= 0 then
        return nil
    end

    local records
    if type(Q.Spawns.Starters) == "function" then
        local ok, recs = pcall(Q.Spawns.Starters, Q.Spawns, questID)
        if ok and type(recs) == "table" and recs[1] then
            records = recs
        end
    end
    if not records and type(Q.Spawns.BestTarget) == "function" then
        local ok, rec = pcall(Q.Spawns.BestTarget, Q.Spawns, questID)
        if ok and type(rec) == "table" then
            records = { rec }
        end
    end
    if not records then
        return nil
    end

    local best = nil
    local bestDist = math.huge
    local px, py, pInst
    if type(Q.Spawns.PlayerPosition) == "function" and type(Q.Spawns.DistanceTo) == "function" then
        local okPos, x, y, inst = pcall(Q.Spawns.PlayerPosition, Q.Spawns)
        if okPos then
            px, py, pInst = x, y, inst
        end
    end

    for _, rec in ipairs(records) do
        local m, rx, ry = ValidPoint(Q, rec.uiMapID, rec.x, rec.y)
        if m then
            local dist = math.huge
            if px and py and type(Q.Spawns.DistanceTo) == "function" then
                local okD, d = pcall(Q.Spawns.DistanceTo, Q.Spawns, rec, px, py, pInst)
                if okD and type(d) == "number" then
                    dist = d
                end
            end
            if not best or dist < bestDist then
                best = { rec = rec, mapID = m, x = rx, y = ry }
                bestDist = dist
            end
        end
    end
    if not best then
        return nil
    end

    local zoneName = ""
    if Q.Planner and type(Q.Planner.MapName) == "function" then
        local okZ, zn = pcall(Q.Planner.MapName, Q.Planner, best.mapID)
        if okZ and type(zn) == "string" then zoneName = zn end
    elseif C_Map and type(C_Map.GetMapInfo) == "function" then
        local okM, info = pcall(C_Map.GetMapInfo, best.mapID)
        if okM and type(info) == "table" and type(info.name) == "string" then
            zoneName = info.name
        end
    end

    local qTitle = self:ResolveQuestTitle(questID)
    if qTitle == "" then qTitle = "Quest " .. tostring(questID) end

    return {
        questID = questID,
        mapID = best.mapID,
        x = best.x,
        y = best.y,
        giver = SafeString(Q, best.rec.label, ""),
        zone = zoneName,
        title = qTitle,
    }
end

function Queston:ApplyCatchUpFocus(questIDs, title)
    local Q = self:Get()
    if not Q then
        return false, "queston_missing"
    end
    if InCombatLockdown and InCombatLockdown() then
        return false, "combat"
    end

    local keys, seen = {}, {}
    for _, qid in ipairs(questIDs or {}) do
        local n = tonumber(qid)
        if n and n > 0 then
            n = math.floor(n)
            local k = "quest:" .. tostring(n)
            if not seen[k] then
                seen[k] = true
                keys[#keys + 1] = k
            end
        end
    end
    if not keys[1] then
        return false, "empty_quests"
    end

    local shelf = Q.PlanShelf
    if shelf and type(shelf.Focus) == "function" then
        local okF, res = pcall(shelf.Focus, shelf, keys, title or "Party Catch-Up")
        if okF and res ~= false then
            return true, keys
        end
    end

    local planner = Q.Planner
    if planner and type(planner.PlanParts) == "function" and type(planner.SetMix) == "function" then
        local existing = planner:PlanParts() or {}
        local combined = {}
        for _, k in ipairs(keys) do combined[#combined + 1] = k end
        for _, k in ipairs(existing) do
            if not seen[k] then
                seen[k] = true
                combined[#combined + 1] = k
            end
        end
        local okRaw, errRaw = ApplyRawKeys(Q, combined, true)
        if okRaw then
            return true, combined
        end
        return false, errRaw
    end

    return false, "no_shelf_or_planner"
end

function Queston:HasCatchUpFocus()
    local Q = self:Get()
    local shelf = Q and Q.PlanShelf
    if shelf and type(shelf.Focused) == "function" then
        local ok, focus = pcall(shelf.Focused, shelf)
        return ok and type(focus) == "table"
    end
    return false
end

function Queston:EndCatchUpFocus()
    local Q = self:Get()
    local shelf = Q and Q.PlanShelf
    if shelf and type(shelf.EndFocus) == "function" then
        local ok, res = pcall(shelf.EndFocus, shelf)
        if ok and res ~= false then
            if type(Q.RequestRefresh) == "function" then
                pcall(Q.RequestRefresh, Q, "party-end-catchup")
            end
            return true
        end
    end
    return false
end

function Queston:ApplyWaypointQueue(stops, routeTitle)
    if type(stops) ~= "table" or #stops == 0 then
        return false, "empty_stops", 0
    end
    local okFirst, firstLabel = self:ApplyWaypoint(stops[1])

    local Q = self:Get()
    if #stops >= 2 and Q and Q.WaypointQueues and type(Q.WaypointQueues.CreateQuestonRoute) == "function" and rawget(_G, "TomTom") then
        pcall(Q.WaypointQueues.CreateQuestonRoute, Q.WaypointQueues, routeTitle or "Party Pre-Quests", stops)
    end

    return okFirst, firstLabel, #stops
end

function Queston:ShareQuest(questID)
    if type(questID) ~= "number" or questID <= 0 then
        return false, "invalid_quest"
    end
    if InCombatLockdown and InCombatLockdown() then
        return false, "combat"
    end
    if not (ns.Party and ns.Party:IsInParty()) then
        return false, "not_in_party"
    end
    if C_QuestLog and type(C_QuestLog.IsPushableQuest) == "function" then
        local okP, pushable = pcall(C_QuestLog.IsPushableQuest, questID)
        if okP and pushable == false then
            return false, "not_shareable"
        end
    end
    local logIndex
    if C_QuestLog and type(C_QuestLog.GetLogIndexForQuestID) == "function" then
        local okIdx, idx = pcall(C_QuestLog.GetLogIndexForQuestID, questID)
        if okIdx then
            logIndex = idx
        end
    end
    if not logIndex then
        return false, "not_in_log"
    end
    local push = rawget(_G, "QuestLogPushQuest")
    if type(push) ~= "function" then
        return false, "api_unavailable"
    end
    local ok = pcall(push, logIndex)
    if not ok then
        return false, "push_failed"
    end
    local title = self:ResolveQuestTitle(questID)
    return true, (title ~= "" and title or ("Quest " .. questID))
end

function Queston:FocusOrNavigateQuest(questID)
    local Q = self:Get()
    if not Q or type(questID) ~= "number" or questID <= 0 then
        return false, "invalid"
    end
    if self:IsQuestInLog(questID) and type(Q.SetFocusedQuestID) == "function" then
        pcall(Q.SetFocusedQuestID, Q, questID, "explicit")
        return true, self:ResolveQuestTitle(questID)
    end
    if Q.Spawns and type(Q.Spawns.BestTarget) == "function" then
        local okRec, record = pcall(Q.Spawns.BestTarget, Q.Spawns, questID)
        if okRec and type(record) == "table" then
            local m, px, py = ValidPoint(Q, record.uiMapID, record.x, record.y)
            if m and Q.Integrations and type(Q.Integrations.SetWaypoint) == "function" then
                local title = self:ResolveQuestTitle(questID)
                if title == "" then title = "Quest " .. questID end
                local okSet = pcall(Q.Integrations.SetWaypoint, Q.Integrations, {
                    kind = "quest",
                    id = questID,
                    title = title,
                    explicitPoint = true,
                    waypoint = { mapID = m, x = px, y = py },
                }, { quiet = true, source = "player" })
                if okSet then
                    return true, title
                end
            end
        end
    end
    return false, "no_coords"
end

function Queston:GetPlanSignature()
    local Q = self:Get()
    local planner = Q and Q.Planner
    if not planner then
        return ""
    end
    local parts = {}
    if type(planner.PlanParts) == "function" then
        local ok, p = pcall(planner.PlanParts, planner)
        if ok and type(p) == "table" then
            parts = p
        end
    end
    local stopIdx = 0
    if type(planner.Shown) == "function" and type(planner.CurrentIndex) == "function" then
        local okJ, j = pcall(planner.Shown, planner)
        if okJ and type(j) == "table" then
            local okI, idx = pcall(planner.CurrentIndex, planner, j)
            if okI and type(idx) == "number" then
                stopIdx = math.floor(idx)
            end
        end
    end
    return table.concat(parts, ",") .. "@" .. tostring(stopIdx)
end
