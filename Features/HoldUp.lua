local _, ns = ...

-- Party Hold-Up & All-Ready step indicator (wakes/sleeps with Lifecycle).
local HoldUp = {}
ns.HoldUp = HoldUp

HoldUp.frame = nil
HoldUp.timer = nil
HoldUp.notifiedReady = {}
HoldUp.notifiedWait = {}

local function FormatObjectiveCounts(member)
    if type(member.counts) == "table" and #member.counts > 0 then
        return table.concat(member.counts, ", ")
    end
    if member.state == "unknown" then
        return "..."
    end
    return nil
end

function HoldUp:GetQuestHoldUp(questID)
    if type(questID) ~= "number" or questID <= 0 then
        return nil
    end
    if not (ns.Party and ns.Party:IsInParty()) then
        return nil
    end
    local _, logSet = ns.Queston:GetMyLogQuests()
    local mine = logSet[questID]
    if not mine then
        return nil
    end
    local group = ns.Queston:GetPartyQuestGroup(questID)
    if not group or type(group.members) ~= "table" then
        return nil
    end

    local onQuestCount = 0
    local allTeammatesReady = true
    local waitingOn = {}

    for _, member in ipairs(group.members) do
        if member.state ~= "none" then
            onQuestCount = onQuestCount + 1
            if member.state ~= "ready" then
                allTeammatesReady = false
                waitingOn[#waitingOn + 1] = {
                    name = member.name,
                    state = member.state,
                    countsText = FormatObjectiveCounts(member),
                    fraction = member.fraction or 0,
                }
            end
        end
    end

    if onQuestCount == 0 then
        return nil
    end

    return {
        questID = questID,
        title = mine.title,
        playerReady = mine.complete == true,
        allReady = (mine.complete == true) and allTeammatesReady,
        waitingOn = waitingOn,
    }
end

function HoldUp:EvaluateFocused()
    if not (ns.db and ns.db.enabled and ns.db.holdUpAlerts ~= false) then
        return
    end
    if not (ns.Party and ns.Party:IsInParty()) then
        return
    end
    local Q = ns.Queston:Get()
    local questID = Q and type(Q.GetFocusedQuestID) == "function" and Q:GetFocusedQuestID() or nil
    if type(questID) ~= "number" or questID <= 0 then
        return
    end

    local info = self:GetQuestHoldUp(questID)
    if not info or not info.playerReady then
        return
    end

    if info.allReady then
        if not self.notifiedReady[questID] then
            self.notifiedReady[questID] = true
            ns.Log:Info(string.format(ns.L.HOLDUP_ALL_READY, info.title), true)
        end
    elseif #info.waitingOn > 0 and not self.notifiedWait[questID] then
        self.notifiedWait[questID] = true
        local parts = {}
        for _, w in ipairs(info.waitingOn) do
            if w.countsText then
                parts[#parts + 1] = string.format("%s (%s)", w.name, w.countsText)
            else
                parts[#parts + 1] = w.name
            end
        end
        ns.Log:Warn(string.format(ns.L.HOLDUP_WAITING, info.title, table.concat(parts, ", ")))
    end
end

function HoldUp:ScheduleEvaluate()
    if self.timer and type(self.timer.Cancel) == "function" then
        self.timer:Cancel()
    end
    if C_Timer and type(C_Timer.NewTimer) == "function" then
        self.timer = C_Timer.NewTimer(0.75, function()
            HoldUp.timer = nil
            HoldUp:EvaluateFocused()
        end)
    else
        self:EvaluateFocused()
    end
end

function HoldUp:OnWake()
    if not self.frame then
        local f = CreateFrame("Frame")
        f:SetScript("OnEvent", function()
            HoldUp:ScheduleEvaluate()
        end)
        self.frame = f
    end
    self.frame:RegisterEvent("QUEST_LOG_UPDATE")
    self.frame:RegisterEvent("UNIT_QUEST_LOG_CHANGED")
    self:ScheduleEvaluate()
end

function HoldUp:OnSleep()
    if self.frame then
        self.frame:UnregisterAllEvents()
    end
    if self.timer and type(self.timer.Cancel) == "function" then
        self.timer:Cancel()
        self.timer = nil
    end
    self.notifiedReady = {}
    self.notifiedWait = {}
end

function HoldUp:Initialize()
    ns.Lifecycle:RegisterModule("HoldUp", self)
end
