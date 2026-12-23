local _, ns = ...

-- Party Quest Log Diff, One-Click Share & Chain Prerequisite Lookup (wakes/sleeps with Lifecycle).
local QuestDiff = {}
ns.QuestDiff = QuestDiff

QuestDiff.remoteLogs = {}
QuestDiff.pendingChunks = {}
QuestDiff.lastRequestAt = 0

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

function QuestDiff:RequestPartyLogs(quiet)
    if not (ns.Party and ns.Party:IsInParty()) then
        return false
    end
    local now = Now()
    if (now - self.lastRequestAt) < 2.0 then
        return false
    end
    self.lastRequestAt = now
    SendToParty(ns.Protocol:PackQuestLogRequest())
    if not quiet then
        ns.Log:Info(ns.L.CHAT_LOGS_REFRESHED, true)
    end
    return true
end

function QuestDiff:SendMyLog()
    if not (ns.Party and ns.Party:IsInParty()) then
        return false
    end
    local myList = ns.Queston:GetMyLogQuests()
    local ids = {}
    for _, entry in ipairs(myList) do
        ids[#ids + 1] = entry.questID
    end
    local chunks = ns.Protocol:PackQuestLog(ids)
    if chunks then
        SendToParty(chunks)
        return true
    end
    return false
end

function QuestDiff:OnQuestLogRequest(sender)
    if ns.Party:IsSelf(sender) then
        return
    end
    self:SendMyLog()
end

function QuestDiff:OnQuestLogChunk(sender, pkt)
    local short = ns.Party:ShortName(sender)
    if not short or ns.Party:IsSelf(sender) then
        return
    end
    local entry = self.pendingChunks[short]
    if not entry or entry.total ~= pkt.total then
        entry = { total = pkt.total, received = 0, parts = {} }
        self.pendingChunks[short] = entry
    end
    if not entry.parts[pkt.index] then
        entry.parts[pkt.index] = pkt.ids
        entry.received = entry.received + 1
    end
    if entry.received < entry.total then
        return
    end

    self.pendingChunks[short] = nil
    local set = {}
    for i = 1, entry.total do
        for _, qid in ipairs(entry.parts[i] or {}) do
            set[qid] = true
        end
    end
    self.remoteLogs[short] = set

    if ns.PartyHub and type(ns.PartyHub.RefreshIfShown) == "function" then
        ns.PartyHub:RefreshIfShown()
    end
    if ns.RowBadges and type(ns.RowBadges.RequestRefresh) == "function" then
        ns.RowBadges:RequestRefresh()
    end
end

function QuestDiff:AskForQuest(questID)
    if not (ns.Party and ns.Party:IsInParty()) then
        ns.Log:Warn(ns.L.CHAT_NOT_IN_PARTY)
        return false
    end
    local msg = ns.Protocol:PackQuestShareAsk(questID)
    if not msg then
        return false
    end
    local ok = SendToParty(msg)
    if ok then
        local title = ns.Queston:ResolveQuestTitle(questID)
        if title == "" then title = "Quest " .. tostring(questID) end
        ns.Log:Info(string.format(ns.L.CHAT_ASK_SENT, title), false)
    end
    return ok
end

function QuestDiff:OnQuestAsk(sender, questID)
    if ns.Party:IsSelf(sender) then
        return
    end
    local short = ns.Party:ShortName(sender) or tostring(sender or "?")
    if not ns.Queston:IsQuestInLog(questID) then
        return
    end
    local title = ns.Queston:ResolveQuestTitle(questID)
    if title == "" then title = "Quest " .. tostring(questID) end
    ns.Log:Info(string.format(ns.L.CHAT_ASK_RECEIVED, short, title), false)

    local Q = ns.Queston:Get()
    if Q and Q.QuestShare and type(Q.QuestShare.Asked) == "function" then
        pcall(Q.QuestShare.Asked, Q.QuestShare, short, { questID })
    end
end

function QuestDiff:ShareOne(questID)
    local ok, res = ns.Queston:ShareQuest(questID)
    if ok then
        ns.Log:Info(string.format(ns.L.CHAT_SHARED_QUEST, res), false)
    elseif res == "combat" then
        ns.CombatQueue:Enqueue("share:" .. tostring(questID), "Share " .. tostring(questID), function()
            QuestDiff:ShareOne(questID)
        end)
        ns.Log:Warn(string.format(ns.L.CHAT_IN_COMBAT, "quest share"))
    else
        ns.Log:Warn(string.format(ns.L.CHAT_SHARE_FAILED, tostring(res)))
    end
    return ok, res
end

function QuestDiff:ShareAllPushable()
    local diff = self:ComputeDiff()
    local targets = {}
    for _, item in ipairs(diff.missingFromParty) do
        if item.pushable then
            targets[#targets + 1] = item.questID
        end
    end
    if #targets == 0 then
        ns.Log:Info(ns.L.CHAT_SHARE_ALL_NONE, false)
        return 0
    end
    ns.Log:Info(string.format(ns.L.CHAT_SHARE_ALL_DONE, #targets), false)
    for idx, qid in ipairs(targets) do
        local delay = (idx - 1) * 0.65
        if delay == 0 or not (C_Timer and type(C_Timer.After) == "function") then
            self:ShareOne(qid)
        else
            C_Timer.After(delay, function()
                QuestDiff:ShareOne(qid)
            end)
        end
    end
    return #targets
end

function QuestDiff:ComputeDiff()
    local result = {
        missingFromParty = {},
        missingFromMe = {},
    }
    if not (ns.Party and ns.Party:IsInParty()) then
        return result
    end

    local myList, mySet = ns.Queston:GetMyLogQuests()
    local ppRemote = ns.Queston:GetKnownRemoteQuests()

    -- Build per-member map of known quests from both Queston PartyProgress & our QL1 snapshots
    local partyMembers = {}
    for i = 1, 4 do
        local unit = "party" .. i
        if UnitExists and UnitExists(unit) then
            local short = ns.Party:ShortName(ns.Party:FullUnitName(unit) or (UnitName and UnitName(unit))) or unit
            partyMembers[#partyMembers + 1] = { name = short, unit = unit }
        end
    end

    -- 1. Missing from party (quests in my log that 1+ party members lack)
    for _, mine in ipairs(myList) do
        local lacking = {}
        local group = ns.Queston:GetPartyQuestGroup(mine.questID)
        if group and type(group.members) == "table" then
            for _, member in ipairs(group.members) do
                if member.state == "none" then
                    lacking[#lacking + 1] = member.name
                end
            end
        end
        if #lacking > 0 then
            result.missingFromParty[#result.missingFromParty + 1] = {
                questID = mine.questID,
                title = mine.title,
                pushable = mine.pushable,
                lacking = lacking,
                prereqs = ns.Queston:GetChainPrerequisites(mine.questID),
            }
        end
    end

    -- 2. Missing from me (quests held by teammates that I don't have and haven't completed)
    local byRemoteQuest = {}
    for _, pm in ipairs(partyMembers) do
        local seenForMember = {}
        local ppQuests = ppRemote[pm.name]
        if type(ppQuests) == "table" then
            for qid in pairs(ppQuests) do
                seenForMember[qid] = true
            end
        end
        local qlQuests = self.remoteLogs[pm.name]
        if type(qlQuests) == "table" then
            for qid in pairs(qlQuests) do
                seenForMember[qid] = true
            end
        end
        for qid in pairs(seenForMember) do
            if not mySet[qid] and not ns.Queston:IsQuestCompleted(qid) then
                byRemoteQuest[qid] = byRemoteQuest[qid] or {}
                byRemoteQuest[qid][#byRemoteQuest[qid] + 1] = pm.name
            end
        end
    end

    for qid, holders in pairs(byRemoteQuest) do
        table.sort(holders)
        local title = ns.Queston:ResolveQuestTitle(qid)
        if title == "" then
            title = "Quest " .. tostring(qid)
        end
        result.missingFromMe[#result.missingFromMe + 1] = {
            questID = qid,
            title = title,
            holders = holders,
            prereqs = ns.Queston:GetChainPrerequisites(qid),
        }
    end

    table.sort(result.missingFromParty, function(a, b) return a.title < b.title end)
    table.sort(result.missingFromMe, function(a, b) return a.title < b.title end)
    return result
end

function QuestDiff:OnWake()
    self:RequestPartyLogs(true)
end

function QuestDiff:OnSleep()
    self.remoteLogs = {}
    self.pendingChunks = {}
end

function QuestDiff:Initialize()
    ns.Lifecycle:RegisterModule("QuestDiff", self)
end
