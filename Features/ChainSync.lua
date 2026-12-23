local _, ns = ...

-- Party Chain Lookup & Pre-Quest Catch-Up Sync (wakes/sleeps with Lifecycle).
-- Detects both out-of-sync chains (teammates behind) and pre-quests that everyone is missing.
local ChainSync = {}
ns.ChainSync = ChainSync

ChainSync.remoteCompleted = {}
ChainSync.pendingQueries = {}
ChainSync.pendingReplies = {}
ChainSync.lastQueryAt = 0

local function Now()
    return type(GetTime) == "function" and GetTime() or 0
end

local function SendToParty(messages)
    local channel = ns.Party and ns.Party:GetChannel() or nil
    if not channel then
        return false, "not_in_party"
    end
    if type(messages) == "string" then
        return ns.Transport:Send(ns.Protocol.PREFIX, messages, channel)
    end
    return ns.Transport:SendBatch(ns.Protocol.PREFIX, messages, channel)
end

local function GetPartyMemberList()
    local members = {}
    for i = 1, 4 do
        local unit = "party" .. i
        if UnitExists and UnitExists(unit) then
            local short = ns.Party:ShortName(ns.Party:FullUnitName(unit) or (UnitName and UnitName(unit))) or unit
            members[#members + 1] = { name = short, unit = unit }
        end
    end
    return members
end

function ChainSync:GatherCandidateChainQuests()
    local out, seen = {}, {}
    local function Add(id)
        local n = tonumber(id)
        if n and n > 0 and #out < 60 then
            n = math.floor(n)
            if not seen[n] then
                seen[n] = true
                out[#out + 1] = n
            end
        end
    end

    local seeds, seedSeen = {}, {}
    local function AddSeed(id)
        local n = tonumber(id)
        if n and n > 0 and not seedSeen[n] then
            n = math.floor(n)
            seedSeen[n] = true
            seeds[#seeds + 1] = n
        end
    end

    local myList = ns.Queston:GetMyLogQuests()
    for _, entry in ipairs(myList) do
        AddSeed(entry.questID)
    end

    local ppRemote = ns.Queston:GetKnownRemoteQuests()
    for _, m in ipairs(GetPartyMemberList()) do
        for qid in pairs(ppRemote[m.name] or {}) do AddSeed(qid) end
        if ns.QuestDiff and ns.QuestDiff.remoteLogs[m.name] then
            for qid in pairs(ns.QuestDiff.remoteLogs[m.name]) do AddSeed(qid) end
        end
    end

    for _, qid in ipairs(ns.Queston:GetPlanTargetQuests()) do
        AddSeed(qid)
    end

    for _, seedID in ipairs(seeds) do
        local ordered = ns.Queston:GetOrderedPrerequisites(seedID)
        if ordered and #ordered.steps > 0 then
            for _, pq in ipairs(ordered.steps) do
                Add(pq)
            end
            Add(seedID)
        end
    end

    return out
end

function ChainSync:RequestChainStatus(quiet)
    if not (ns.Party and ns.Party:IsInParty()) then
        return false
    end
    local now = Now()
    if (now - self.lastQueryAt) < 2.0 then
        return false
    end
    self.lastQueryAt = now

    if ns.QuestDiff then
        ns.QuestDiff:RequestPartyLogs(true)
    end

    local candidates = self:GatherCandidateChainQuests()
    if #candidates == 0 then
        return false
    end

    local chunks = ns.Protocol:PackChainQuery(candidates)
    if chunks then
        SendToParty(chunks)
        if not quiet then
            ns.Log:Info(ns.L.CHAT_LOGS_REFRESHED, true)
        end
        return true
    end
    return false
end

function ChainSync:OnChainQuery(sender, pkt)
    if ns.Party:IsSelf(sender) then
        return
    end
    local short = ns.Party:ShortName(sender) or tostring(sender or "?")
    local entry = self.pendingQueries[short]
    if not entry or entry.total ~= pkt.total then
        entry = { total = pkt.total, received = 0, parts = {} }
        self.pendingQueries[short] = entry
    end
    if not entry.parts[pkt.index] then
        entry.parts[pkt.index] = pkt.ids
        entry.received = entry.received + 1
    end
    if entry.received < entry.total then
        return
    end
    self.pendingQueries[short] = nil

    local completed = {}
    for i = 1, entry.total do
        for _, qid in ipairs(entry.parts[i] or {}) do
            if ns.Queston:IsQuestCompleted(qid) then
                completed[#completed + 1] = qid
            end
        end
    end

    local replyChunks = ns.Protocol:PackChainReply(completed)
    if replyChunks then
        SendToParty(replyChunks)
    end
end

function ChainSync:OnChainReply(sender, pkt)
    if ns.Party:IsSelf(sender) then
        return
    end
    local short = ns.Party:ShortName(sender)
    if not short then
        return
    end

    local entry = self.pendingReplies[short]
    if not entry or entry.total ~= pkt.total then
        entry = { total = pkt.total, received = 0, parts = {} }
        self.pendingReplies[short] = entry
    end
    if not entry.parts[pkt.index] then
        entry.parts[pkt.index] = pkt.ids
        entry.received = entry.received + 1
    end
    if entry.received < entry.total then
        return
    end
    self.pendingReplies[short] = nil

    local set = self.remoteCompleted[short] or {}
    for i = 1, entry.total do
        for _, qid in ipairs(entry.parts[i] or {}) do
            set[qid] = true
        end
    end
    self.remoteCompleted[short] = set

    if ns.PartyHub and type(ns.PartyHub.RefreshIfShown) == "function" then
        ns.PartyHub:RefreshIfShown()
    end
end

function ChainSync:MemberHasOrDone(memberName, unit, questID, orderedQuests, stepPos, mySet, ppRemote)
    if memberName == "player" then
        local inLog = mySet[questID] ~= nil
        local done = ns.Queston:IsQuestCompleted(questID)
        return inLog, done
    end

    local inLog = false
    if ns.QuestDiff and ns.QuestDiff.remoteLogs[memberName] and ns.QuestDiff.remoteLogs[memberName][questID] then
        inLog = true
    elseif ppRemote[memberName] and ppRemote[memberName][questID] ~= nil then
        inLog = true
    elseif unit and C_QuestLog and type(C_QuestLog.IsUnitOnQuest) == "function" then
        local okOn, res = pcall(C_QuestLog.IsUnitOnQuest, unit, questID)
        if okOn and res == true then
            inLog = true
        end
    end

    local done = false
    if self.remoteCompleted[memberName] and self.remoteCompleted[memberName][questID] then
        done = true
    elseif orderedQuests and stepPos then
        -- Chain-order deduction: if teammate holds or completed a strictly later step, earlier steps are done
        for laterPos = stepPos + 1, #orderedQuests do
            local laterQ = orderedQuests[laterPos]
            local laterInLog = (ns.QuestDiff and ns.QuestDiff.remoteLogs[memberName] and ns.QuestDiff.remoteLogs[memberName][laterQ])
                or (ppRemote[memberName] and ppRemote[memberName][laterQ] ~= nil)
            if not laterInLog and unit and C_QuestLog and type(C_QuestLog.IsUnitOnQuest) == "function" then
                local okOn, res = pcall(C_QuestLog.IsUnitOnQuest, unit, laterQ)
                laterInLog = okOn and res == true
            end
            local laterDone = self.remoteCompleted[memberName] and self.remoteCompleted[memberName][laterQ]
            if laterInLog or laterDone then
                done = true
                break
            end
        end
    end

    return inLog, done
end

function ChainSync:Analyze()
    local entries = {}
    local inParty = ns.Party and ns.Party:IsInParty()
    local myList, mySet = ns.Queston:GetMyLogQuests()
    local ppRemote = ns.Queston:GetKnownRemoteQuests()
    local partyMembers = inParty and GetPartyMemberList() or {}

    local allActors = { { name = "You", key = "player", unit = "player" } }
    for _, pm in ipairs(partyMembers) do
        allActors[#allActors + 1] = { name = pm.name, key = pm.name, unit = pm.unit }
    end

    local targets, targetSeen = {}, {}
    local function AddTarget(id)
        local n = tonumber(id)
        if n and n > 0 and not targetSeen[n] then
            n = math.floor(n)
            targetSeen[n] = true
            targets[#targets + 1] = n
        end
    end

    for _, entry in ipairs(myList) do AddTarget(entry.questID) end
    for _, pm in ipairs(partyMembers) do
        for qid in pairs(ppRemote[pm.name] or {}) do AddTarget(qid) end
        if ns.QuestDiff and ns.QuestDiff.remoteLogs[pm.name] then
            for qid in pairs(ns.QuestDiff.remoteLogs[pm.name]) do AddTarget(qid) end
        end
    end
    for _, qid in ipairs(ns.Queston:GetPlanTargetQuests()) do AddTarget(qid) end

    local byChain = {}
    for _, targetQ in ipairs(targets) do
        local info = ns.Queston:GetOrderedPrerequisites(targetQ)
        if info and #info.steps > 0 then
            local ordered = {}
            for _, pq in ipairs(info.steps) do ordered[#ordered + 1] = pq end
            ordered[#ordered + 1] = targetQ

            local rootKey = tostring(ordered[1]) .. ":" .. tostring(info.chainTitle)
            if not byChain[rootKey] or #ordered > #byChain[rootKey].orderedQuests then
                local tTitle = ns.Queston:ResolveQuestTitle(targetQ)
                if tTitle == "" then tTitle = "Quest " .. tostring(targetQ) end
                byChain[rootKey] = {
                    chainKey = rootKey,
                    chainTitle = info.chainTitle,
                    targetQuestID = targetQ,
                    targetTitle = tTitle,
                    orderedQuests = ordered,
                }
            end
        end
    end

    for _, chain in pairs(byChain) do
        local ordered = chain.orderedQuests
        local missingSteps = {}
        local anyAhead = false

        for pos = 1, #ordered - 1 do
            local qid = ordered[pos]
            local neededBy = {}
            local hasOrDoneCount = 0

            for _, actor in ipairs(allActors) do
                local inLog, done = self:MemberHasOrDone(actor.key, actor.unit, qid, ordered, pos, mySet, ppRemote)
                if inLog or done then
                    hasOrDoneCount = hasOrDoneCount + 1
                    anyAhead = true
                else
                    neededBy[#neededBy + 1] = actor.name
                end
            end

            if #neededBy > 0 then
                local qTitle = ns.Queston:ResolveQuestTitle(qid)
                if qTitle == "" then qTitle = "Quest " .. tostring(qid) end
                missingSteps[#missingSteps + 1] = {
                    questID = qid,
                    title = qTitle,
                    neededBy = neededBy,
                    everyoneMissing = (hasOrDoneCount == 0),
                    starter = ns.Queston:GetQuestStarterPoint(qid),
                }
            end
        end

        if #missingSteps > 0 then
            local mode = (not anyAhead and missingSteps[1].everyoneMissing) and "everyone" or "catchup"
            entries[#entries + 1] = {
                chainKey = chain.chainKey,
                chainTitle = chain.chainTitle,
                targetQuestID = chain.targetQuestID,
                targetTitle = chain.targetTitle,
                orderedQuests = ordered,
                missingSteps = missingSteps,
                mode = mode,
            }
        end
    end

    table.sort(entries, function(a, b)
        if a.mode ~= b.mode then
            return a.mode == "catchup"
        end
        return a.chainTitle < b.chainTitle
    end)

    return entries
end

local function CollectPlanAndStops(entries)
    local questIDs, qSeen = {}, {}
    local stops, sSeen = {}, {}
    local function AddQ(id)
        if id and id > 0 and not qSeen[id] then
            qSeen[id] = true
            questIDs[#questIDs + 1] = id
        end
    end
    local function AddStop(st, stepTitle)
        if not st or #stops >= 8 then
            return
        end
        if not sSeen[st.questID] then
            sSeen[st.questID] = true
            local label = "Pick up: " .. tostring(stepTitle or st.title or ("Quest " .. st.questID))
            if st.giver and st.giver ~= "" then
                label = label .. " (" .. st.giver .. ")"
            end
            stops[#stops + 1] = {
                questID = st.questID,
                mapID = st.mapID,
                x = st.x,
                y = st.y,
                title = label,
            }
        end
    end

    for _, entry in ipairs(entries) do
        for _, step in ipairs(entry.missingSteps or {}) do
            AddQ(step.questID)
            AddStop(step.starter, step.title)
        end
        AddQ(entry.targetQuestID)
    end
    return questIDs, stops
end

local function BroadcastWaypointQueue(stops)
    if #stops == 0 then
        return false, "no_stops"
    end
    local packets, err = ns.Protocol:PackWaypointQueue(stops)
    if not packets then
        return false, err
    end
    return SendToParty(packets)
end

function ChainSync:SyncCatchUpPlan(entryOrNil)
    local list = entryOrNil and { entryOrNil } or self:Analyze()
    if #list == 0 then
        ns.Log:Warn(ns.L.CHAIN_NONE_NEEDED)
        return false
    end

    local questIDs, stops = CollectPlanAndStops(list)
    local title = entryOrNil and entryOrNil.chainTitle or ns.L.CHAIN_CATCHUP_TITLE

    local okPlan, planErr = ns.Queston:ApplyCatchUpFocus(questIDs, title)
    if not okPlan then
        if planErr == "combat" then
            ns.CombatQueue:Enqueue("catchup", title, function()
                ChainSync:SyncCatchUpPlan(entryOrNil)
            end)
            ns.Log:Warn(string.format(ns.L.CHAT_IN_COMBAT, title))
            return false
        end
        ns.Log:Warn(string.format(ns.L.CHAIN_PLAN_FAILED, tostring(planErr)))
        return false
    end

    if #stops > 0 then
        ns.Queston:ApplyWaypointQueue(stops, title)
    end

    if ns.Party and ns.Party:IsInParty() then
        if ns.Party:IsLeader() then
            if ns.ManualSync then
                ns.ManualSync:PushPlan(false, false)
            end
            if #stops > 0 then
                BroadcastWaypointQueue(stops)
                ns.Log:Info(string.format(ns.L.CHAIN_SENT_PLAN_AND_WP, title, #stops), false)
            end
        else
            ns.Log:Info(string.format(ns.L.CHAIN_LOCAL_MEMBER_ONLY, title, #stops), false)
        end
    else
        ns.Log:Info(string.format(ns.L.CHAIN_LOCAL_SOLO, title, #stops), false)
    end

    if ns.PartyHub and type(ns.PartyHub.RefreshIfShown) == "function" then
        ns.PartyHub:RefreshIfShown()
    end
    return true
end

function ChainSync:SyncPreQuestWaypoints(entryOrNil)
    local list = entryOrNil and { entryOrNil } or self:Analyze()
    if #list == 0 then
        ns.Log:Warn(ns.L.CHAIN_NONE_NEEDED)
        return false
    end

    local _, stops = CollectPlanAndStops(list)
    if #stops == 0 then
        ns.Log:Warn(ns.L.CHAIN_NO_WAYPOINTS)
        return false
    end

    local title = entryOrNil and entryOrNil.chainTitle or ns.L.CHAIN_CATCHUP_TITLE
    ns.Queston:ApplyWaypointQueue(stops, title)

    if ns.Party and ns.Party:IsInParty() then
        if ns.Party:IsLeader() then
            BroadcastWaypointQueue(stops)
            ns.Log:Info(string.format(ns.L.CHAIN_SENT_WP_ONLY, #stops, title), false)
        else
            ns.Log:Info(string.format(ns.L.CHAIN_LOCAL_WP_ONLY, #stops, title), false)
        end
    else
        ns.Log:Info(string.format(ns.L.CHAIN_LOCAL_WP_ONLY, #stops, title), false)
    end
    return true
end

function ChainSync:EndCatchUpAndSync()
    local ended = ns.Queston:EndCatchUpFocus()
    if not ended then
        return false
    end
    ns.Log:Info(ns.L.CHAIN_ENDED_CATCHUP, false)
    if ns.Party and ns.Party:IsLeader() and ns.ManualSync then
        if C_Timer and type(C_Timer.After) == "function" then
            C_Timer.After(0.3, function()
                ns.ManualSync:PushAll(false)
            end)
        else
            ns.ManualSync:PushAll(false)
        end
    end
    if ns.PartyHub and type(ns.PartyHub.RefreshIfShown) == "function" then
        ns.PartyHub:RefreshIfShown()
    end
    return true
end

function ChainSync:OnWake()
    self:RequestChainStatus(true)
end

function ChainSync:OnSleep()
    self.remoteCompleted = {}
    self.pendingQueries = {}
    self.pendingReplies = {}
end

function ChainSync:Initialize()
    ns.Lifecycle:RegisterModule("ChainSync", self)
end
