local _, ns = ...

local ManualSync = {}
ns.ManualSync = ManualSync

ManualSync.seq = 0
ManualSync.assembler = nil
ManualSync.applyingRemote = false
ManualSync.lastSummary = nil
ManualSync.lastReqReplyAt = 0
ManualSync.planApplyingUntil = 0
ManualSync.pendingWaypoint = nil
ManualSync.pendingWaypointQueue = nil
ManualSync.wqAssembler = {}
ManualSync.planCallbackHooked = false
ManualSync.loopback = {
    capturing = false,
    active = false,
    captured = {},
    fallbackCaptured = {},
}

local function Now()
    return type(GetTime) == "function" and GetTime() or 0
end

local function EnsureAssembler(self)
    if not self.assembler then
        self.assembler = ns.Protocol:NewAssembler(ns.Protocol.DEFAULT_TTL)
    end
    return self.assembler
end

local function LoopbackDeliver(msg)
    local sender = (ns.Party and (ns.Party:FullPlayerName() or ns.Party:PlayerName())) or "Player"
    ManualSync:OnAddonMessage(ns.Protocol.PREFIX, msg, "WHISPER", sender)
end

local function RecordFallback(messages)
    if not ManualSync.loopback.capturing then
        return
    end
    local fb = ManualSync.loopback.fallbackCaptured
    if type(messages) == "string" then
        fb[#fb + 1] = messages
    elseif type(messages) == "table" then
        for i = 1, #messages do
            fb[#fb + 1] = messages[i]
        end
    end
end

local function SendPayload(messages, viaLoopback)
    if viaLoopback then
        RecordFallback(messages)
        return ns.Transport:SendLoopback(ns.Protocol.PREFIX, messages, LoopbackDeliver)
    end
    local channel = ns.Party:GetChannel()
    if not channel then
        return false, "not_in_party"
    end
    if type(messages) == "string" then
        return ns.Transport:Send(ns.Protocol.PREFIX, messages, channel)
    end
    return ns.Transport:SendBatch(ns.Protocol.PREFIX, messages, channel)
end

local function ApplyWaypointNow(self, pkt, senderShort)
    if InCombatLockdown and InCombatLockdown() and ns.CombatQueue then
        ns.CombatQueue:Enqueue("waypoint", "Waypoint", function()
            ApplyWaypointNow(ManualSync, pkt, senderShort)
        end)
        ns.Log:Warn(string.format(ns.L.CHAT_IN_COMBAT, "waypoint"))
        return
    end
    self.applyingRemote = true
    local ok, labelOrErr = ns.Queston:ApplyWaypoint(pkt)
    self.applyingRemote = false
    if ok then
        self.lastSummary = labelOrErr
        ns.Log:Info(string.format(ns.L.CHAT_SYNCED_WAYPOINT, senderShort, labelOrErr), true)
    else
        ns.Log:Warn(string.format(ns.L.CHAT_WAYPOINT_FAILED, senderShort, tostring(labelOrErr)))
    end
end

local function ApplyWaypointQueueNow(self, stops, senderShort)
    if InCombatLockdown and InCombatLockdown() and ns.CombatQueue then
        ns.CombatQueue:Enqueue("waypoint_queue", "Pre-Quest Waypoints", function()
            ApplyWaypointQueueNow(ManualSync, stops, senderShort)
        end)
        ns.Log:Warn(string.format(ns.L.CHAT_IN_COMBAT, "pre-quest waypoints"))
        return
    end
    self.applyingRemote = true
    local ok, firstLabel, count = ns.Queston:ApplyWaypointQueue(stops, "Leader Pre-Quests")
    self.applyingRemote = false
    if ok then
        self.lastSummary = firstLabel
        ns.Log:Info(string.format(ns.L.CHAIN_SYNCED_WP_QUEUE, count, senderShort, tostring(firstLabel or "")), true)
    end
end

function ManualSync:FlushPendingWaypoint()
    local pending = self.pendingWaypoint
    local pendingQ = self.pendingWaypointQueue
    if not pending and not pendingQ then
        return
    end
    self.pendingWaypoint = nil
    self.pendingWaypointQueue = nil
    self.planApplyingUntil = 0
    if pending then
        ApplyWaypointNow(self, pending.pkt, pending.senderShort)
    end
    if pendingQ then
        ApplyWaypointQueueNow(self, pendingQ.stops, pendingQ.senderShort)
    end
end

function ManualSync:PushPlan(viaLoopback, quiet)
    local L = ns.L
    if not (ns.db and ns.db.enabled) then
        ns.Log:Warn(L.CHAT_DISABLED)
        return false, "disabled"
    end
    if not viaLoopback then
        if not ns.Party:IsInParty() then
            ns.Log:Warn(L.CHAT_NOT_IN_PARTY)
            return false, "not_in_party"
        end
        if not ns.Party:IsLeader() then
            ns.Log:Warn(L.CHAT_NOT_LEADER)
            return false, "not_leader"
        end
    end

    local plan, capErr = ns.Queston:CapturePlan()
    if not plan then
        ns.Log:Debug("PLAN", "Capture failed: " .. tostring(capErr))
        if not viaLoopback and not quiet then
            ns.Log:Warn(string.format(L.CHAT_NOTHING_TO_SEND, tostring(capErr)))
        end
        return false, capErr
    end

    self.seq = self.seq + 1
    if not viaLoopback and ns.Presence then
        ns.Presence:MarkPushPending(self.seq)
    end
    local chunks, packErr = ns.Protocol:PackPlan(self.seq, plan.code)
    if not chunks then
        return false, packErr
    end

    local ok, sendErr = SendPayload(chunks, viaLoopback)
    if not ok then
        if not viaLoopback and not quiet then
            ns.Log:Warn(string.format(L.CHAT_NOTHING_TO_SEND, tostring(sendErr)))
        end
        return false, sendErr
    end

    local label = plan.name ~= "" and plan.name or ("Plan #" .. self.seq)
    self.lastSummary = label
    if not viaLoopback then
        ns.Log:Info(string.format(L.CHAT_SENT_PLAN, label, #chunks), false)
    end
    return true, label
end

function ManualSync:PushWaypoint(viaLoopback, quiet)
    local L = ns.L
    if not (ns.db and ns.db.enabled) then
        ns.Log:Warn(L.CHAT_DISABLED)
        return false, "disabled"
    end
    if not viaLoopback then
        if not ns.Party:IsInParty() then
            ns.Log:Warn(L.CHAT_NOT_IN_PARTY)
            return false, "not_in_party"
        end
        if not ns.Party:IsLeader() then
            ns.Log:Warn(L.CHAT_NOT_LEADER)
            return false, "not_leader"
        end
    end

    local wp, capErr = ns.Queston:CaptureWaypoint()
    if not wp then
        ns.Log:Debug("WP", "Capture failed: " .. tostring(capErr))
        if not viaLoopback and not quiet then
            ns.Log:Warn(string.format(L.CHAT_NOTHING_TO_SEND, tostring(capErr)))
        end
        return false, capErr
    end

    local msg, packErr = ns.Protocol:PackWaypoint(wp.questID, wp.mapID, wp.x, wp.y, wp.title)
    if not msg then
        return false, packErr
    end

    local ok, sendErr = SendPayload(msg, viaLoopback)
    if not ok then
        if not viaLoopback and not quiet then
            ns.Log:Warn(string.format(L.CHAT_NOTHING_TO_SEND, tostring(sendErr)))
        end
        return false, sendErr
    end

    local label = wp.title ~= "" and wp.title or (wp.questID > 0 and ("Quest " .. wp.questID) or ("Map " .. wp.mapID))
    self.lastSummary = label
    if not viaLoopback then
        ns.Log:Info(string.format(L.CHAT_SENT_WAYPOINT, label), false)
    end
    return true, label
end

function ManualSync:PushAll(viaLoopback)
    local L = ns.L
    if not (ns.db and ns.db.enabled) then
        ns.Log:Warn(L.CHAT_DISABLED)
        return false, "disabled"
    end
    if not viaLoopback then
        if not ns.Party:IsInParty() then
            ns.Log:Warn(L.CHAT_NOT_IN_PARTY)
            return false, "not_in_party"
        end
        if not ns.Party:IsLeader() then
            ns.Log:Warn(L.CHAT_NOT_LEADER)
            return false, "not_leader"
        end
    end

    local sentAny = false
    local lastErr = "disabled"
    local planErr = nil
    local wpErr = nil

    if not ns.db or ns.db.syncPlan ~= false then
        local okPlan, errPlan = self:PushPlan(viaLoopback, true)
        if okPlan then
            sentAny = true
        else
            planErr = errPlan
            lastErr = errPlan
        end
    end

    if not ns.db or ns.db.syncWaypoint ~= false then
        local okWP, errWP = self:PushWaypoint(viaLoopback, true)
        if okWP then
            sentAny = true
        else
            wpErr = errWP
            if not sentAny then
                lastErr = errWP
            end
        end
    end

    if not viaLoopback then
        if not sentAny then
            ns.Log:Warn(string.format(L.CHAT_NOTHING_TO_SEND, tostring(lastErr)))
        elseif planErr then
            ns.Log:Debug("PLAN", "Skipped plan in PushAll: " .. tostring(planErr))
        elseif wpErr then
            ns.Log:Debug("WP", "Skipped waypoint in PushAll: " .. tostring(wpErr))
        end
    end
    return sentAny, lastErr
end

function ManualSync:RequestSync(viaLoopback)
    local L = ns.L
    if not (ns.db and ns.db.enabled) then
        ns.Log:Warn(L.CHAT_DISABLED)
        return false, "disabled"
    end
    if not viaLoopback then
        if not ns.Party:IsInParty() then
            ns.Log:Warn(L.CHAT_NOT_IN_PARTY)
            return false, "not_in_party"
        end
        if ns.Party:IsLeader() then
            ns.Log:Info(L.CHAT_LEADER_IS_YOU, false)
            return false, "is_leader"
        end
    end

    local ok, err = SendPayload(ns.Protocol:PackRequest(), viaLoopback)
    if not ok then
        ns.Log:Warn(string.format(L.CHAT_REQUEST_FAILED, tostring(err)))
        return false, err
    end
    if not viaLoopback then
        ns.Log:Info(L.CHAT_REQUESTED, false)
    end
    return true, nil
end

function ManualSync:ActionForRole()
    local L = ns.L
    if not (ns.db and ns.db.enabled) then
        ns.Log:Warn(L.CHAT_DISABLED)
        return false
    end
    if ns.Party:IsLeader() then
        return self:PushAll(false)
    end
    if ns.Party:IsInParty() then
        return self:RequestSync(false)
    end
    ns.Log:Warn(L.CHAT_NOT_IN_PARTY)
    return false
end

local function ApplyReceivedPlan(self, code, seq, senderShort, isLoopback)
    self.planApplyingUntil = Now() + 2.5
    self.applyingRemote = true

    local function OnResult(ok, planName, err)
        ManualSync.applyingRemote = false
        if ok then
            local label = (planName and planName ~= "") and planName or "Plan"
            ManualSync.lastSummary = label
            ns.Log:Info(string.format(ns.L.CHAT_SYNCED_PLAN, senderShort, label), true)
            if not isLoopback and ns.Presence then
                ns.Presence:SendAck(seq, "ok")
            end
            if C_Timer and type(C_Timer.After) == "function" then
                C_Timer.After(1.5, function()
                    ManualSync:FlushPendingWaypoint()
                end)
            else
                ManualSync:FlushPendingWaypoint()
            end
        elseif err == "combat" then
            if not isLoopback and ns.Presence then
                ns.Presence:SendAck(seq, "combat")
            end
            if ns.CombatQueue then
                ns.CombatQueue:Enqueue("plan", "Chronicle plan", function()
                    ApplyReceivedPlan(ManualSync, code, seq, senderShort, isLoopback)
                end)
                ns.Log:Warn(string.format(ns.L.CHAT_IN_COMBAT, "Chronicle plan"))
            end
        else
            ManualSync.planApplyingUntil = 0
            ManualSync:FlushPendingWaypoint()
            if not isLoopback and ns.Presence then
                ns.Presence:SendAck(seq, "err")
            end
            ns.Log:Warn(string.format(ns.L.CHAT_PLAN_FAILED, senderShort, tostring(err)))
        end
    end

    ns.Queston:ApplyPlan(code, OnResult)
end

function ManualSync:OnAddonMessage(prefix, text, channel, sender)
    if prefix ~= ns.Protocol.PREFIX then
        return
    end
    if not (ns.db and ns.db.enabled) then
        return
    end

    local isLoopback = (channel == "WHISPER") and (self.loopback.active or self.loopback.capturing) and ns.Party:IsSelf(sender)
    if channel ~= "PARTY" and channel ~= "INSTANCE_CHAT" and not isLoopback then
        return
    end

    ns.Log:Debug("RX", string.format("%s from %s: %s", tostring(channel), tostring(sender), tostring(text)))

    if self.loopback.capturing and isLoopback then
        self.loopback.captured[#self.loopback.captured + 1] = text
        return
    end

    local pkt, parseErr = ns.Protocol:Parse(text)
    if not pkt then
        ns.Log:Debug("PARSE", "Dropped packet: " .. tostring(parseErr))
        return
    end

    local senderShort = ns.Party:ShortName(sender) or tostring(sender or "?")

    if pkt.kind == "HELLO" then
        if ns.Presence then ns.Presence:OnHello(sender, pkt.version, pkt.planSig) end
        return
    elseif pkt.kind == "HELLO_REQ" then
        if ns.Presence then ns.Presence:OnHelloRequest(sender) end
        return
    elseif pkt.kind == "ACK" then
        if ns.Presence then ns.Presence:OnAck(sender, pkt.seq, pkt.status) end
        return
    elseif pkt.kind == "QUEST_LOG" then
        if ns.QuestDiff then ns.QuestDiff:OnQuestLogChunk(sender, pkt) end
        return
    elseif pkt.kind == "QUEST_LOG_REQ" then
        if ns.QuestDiff then ns.QuestDiff:OnQuestLogRequest(sender) end
        return
    elseif pkt.kind == "QUEST_ASK" then
        if ns.QuestDiff then ns.QuestDiff:OnQuestAsk(sender, pkt.questID) end
        return
    elseif pkt.kind == "CHAIN_QUERY" then
        if ns.ChainSync then ns.ChainSync:OnChainQuery(sender, pkt) end
        return
    elseif pkt.kind == "CHAIN_REPLY" then
        if ns.ChainSync then ns.ChainSync:OnChainReply(sender, pkt) end
        return
    end

    if pkt.kind == "REQ" then
        local canReply = (ns.Party:IsLeader() and not ns.Party:IsSelf(sender)) or isLoopback
        if not canReply then
            return
        end
        local now = Now()
        if (now - self.lastReqReplyAt) < 1.0 then
            ns.Log:Debug("REQ", "Rate-limited reply to " .. senderShort)
            return
        end
        self.lastReqReplyAt = now
        self:PushAll(isLoopback)
        return
    end

    if not ns.Party:IsSenderLeader(sender, isLoopback) then
        ns.Log:Debug("AUTH", "Ignored packet from non-leader: " .. tostring(sender))
        return
    end

    if pkt.kind == "PLAN_CHUNK" then
        local asm = EnsureAssembler(self)
        local code, asmErr = asm:Push(senderShort, pkt, Now())
        if asmErr then
            ns.Log:Debug("ASM", "Chunk error: " .. tostring(asmErr))
            return
        end
        if not code then
            return
        end
        ApplyReceivedPlan(self, code, pkt.seq, senderShort, isLoopback)
        return
    end

    if pkt.kind == "WAYPOINT_QUEUE" then
        local entry = self.wqAssembler[senderShort]
        if not entry or entry.total ~= pkt.total then
            entry = { total = pkt.total, received = 0, parts = {} }
            self.wqAssembler[senderShort] = entry
        end
        if not entry.parts[pkt.index] then
            entry.parts[pkt.index] = pkt.stop
            entry.received = entry.received + 1
        end
        if entry.received < entry.total then
            return
        end
        self.wqAssembler[senderShort] = nil
        local stops = {}
        for i = 1, entry.total do
            if entry.parts[i] then
                stops[#stops + 1] = entry.parts[i]
            end
        end
        if Now() < (self.planApplyingUntil or 0) then
            self.pendingWaypointQueue = { stops = stops, senderShort = senderShort }
            if C_Timer and type(C_Timer.After) == "function" then
                C_Timer.After(2.5, function()
                    ManualSync:FlushPendingWaypoint()
                end)
            end
            return
        end
        ApplyWaypointQueueNow(self, stops, senderShort)
        return
    end

    if pkt.kind == "WAYPOINT" then
        if Now() < (self.planApplyingUntil or 0) then
            self.pendingWaypoint = { pkt = pkt, senderShort = senderShort }
            ns.Log:Debug("WP", "Queued waypoint until plan finishes building")
            if C_Timer and type(C_Timer.After) == "function" then
                C_Timer.After(2.5, function()
                    ManualSync:FlushPendingWaypoint()
                end)
            end
            return
        end
        ApplyWaypointNow(self, pkt, senderShort)
    end
end

function ManualSync:TestCapture()
    local L = ns.L
    if ns.Lifecycle then ns.Lifecycle:SetTestHold(true) end
    self.loopback.capturing = true
    self.loopback.captured = {}
    self.loopback.fallbackCaptured = {}
    ns.Log:Info(L.CHAT_TEST_CAPTURE_START, false)

    local ok, err = self:PushAll(true)
    if not ok then
        self.loopback.capturing = false
        if ns.Lifecycle then ns.Lifecycle:SetTestHold(false) end
        ns.Log:Warn(string.format(L.CHAT_NOTHING_TO_SEND, tostring(err)))
        return false
    end

    local finalize = function()
        ManualSync.loopback.capturing = false
        if ns.Lifecycle then ns.Lifecycle:SetTestHold(false) end
        local count = #ManualSync.loopback.captured
        if count == 0 and #ManualSync.loopback.fallbackCaptured > 0 then
            ns.Log:Debug("TEST", "Server dropped self-whisper; using local captured packets")
            ManualSync.loopback.captured = ManualSync.loopback.fallbackCaptured
            count = #ManualSync.loopback.captured
        end
        ManualSync.loopback.fallbackCaptured = {}
        if count > 0 then
            ns.Log:Info(string.format(L.CHAT_TEST_CAPTURE_DONE, count), false)
        else
            ns.Log:Warn(L.CHAT_TEST_CAPTURE_EMPTY)
        end
    end

    if C_Timer and type(C_Timer.After) == "function" then
        C_Timer.After(1.5, finalize)
    else
        finalize()
    end
    return true
end

function ManualSync:TestReplay()
    local L = ns.L
    local list = self.loopback.captured
    if type(list) ~= "table" or #list == 0 then
        ns.Log:Warn(L.CHAT_TEST_REPLAY_EMPTY)
        return false
    end
    if ns.Lifecycle then ns.Lifecycle:SetTestHold(true) end
    local sender = ns.Party:FullPlayerName() or ns.Party:PlayerName() or "Player"
    ns.Log:Info(string.format(L.CHAT_TEST_REPLAY_START, #list), false)
    self.loopback.active = true
    for i = 1, #list do
        self:OnAddonMessage(ns.Protocol.PREFIX, list[i], "WHISPER", sender)
    end
    if C_Timer and type(C_Timer.After) == "function" then
        C_Timer.After(3.0, function()
            ManualSync.loopback.active = false
            if ns.Lifecycle then ns.Lifecycle:SetTestHold(false) end
        end)
    else
        self.loopback.active = false
        if ns.Lifecycle then ns.Lifecycle:SetTestHold(false) end
    end
    return true
end

function ManualSync:TestFull()
    local L = ns.L
    ns.Log:Info(L.CHAT_TEST_FULL_START, false)
    if ns.Lifecycle then ns.Lifecycle:SetTestHold(true) end
    self.loopback.capturing = false
    self.loopback.active = true
    self.lastReqReplyAt = 0

    local ok, err = self:RequestSync(true)
    if not ok then
        self.loopback.active = false
        if ns.Lifecycle then ns.Lifecycle:SetTestHold(false) end
        ns.Log:Warn(string.format(L.CHAT_REQUEST_FAILED, tostring(err)))
        return false
    end

    if C_Timer and type(C_Timer.After) == "function" then
        C_Timer.After(5.0, function()
            ManualSync.loopback.active = false
            if ns.Lifecycle then ns.Lifecycle:SetTestHold(false) end
        end)
    else
        self.loopback.active = false
        if ns.Lifecycle then ns.Lifecycle:SetTestHold(false) end
    end
    return true
end

function ManualSync:OnWake()
    if not self.frame then
        local frame = CreateFrame("Frame")
        self.frame = frame
        frame:SetScript("OnEvent", function(_, event, ...)
            if event == "CHAT_MSG_ADDON" then
                local prefix, text, channel, sender = ...
                ManualSync:OnAddonMessage(prefix, text, channel, sender)
            end
        end)
    end
    self.frame:RegisterEvent("CHAT_MSG_ADDON")

    local Q = ns.Queston:Get()
    if Q and not self.planCallbackHooked and type(Q.RegisterCallback) == "function" then
        self.planCallbackHooked = true
        Q:RegisterCallback("PLAN_CHANGED", "QuestonPartySync", function()
            if not ManualSync.pendingWaypoint and not ManualSync.pendingWaypointQueue then
                return
            end
            if C_Timer and type(C_Timer.After) == "function" then
                C_Timer.After(0.15, function()
                    ManualSync:FlushPendingWaypoint()
                end)
            else
                ManualSync:FlushPendingWaypoint()
            end
        end)
    end
end

function ManualSync:OnSleep()
    if self.frame then
        self.frame:UnregisterEvent("CHAT_MSG_ADDON")
    end
    self.pendingWaypoint = nil
    self.pendingWaypointQueue = nil
    self.wqAssembler = {}
    self.planApplyingUntil = 0
    if self.assembler then
        self.assembler:Clear()
    end
end

function ManualSync:Initialize()
    if not ns.Queston:Get() then
        ns.Log:Warn(ns.L.CHAT_QUESTON_MISSING)
    end
    ns.Lifecycle:RegisterModule("ManualSync", self)
end
