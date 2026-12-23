local _, ns = ...

-- Opt-in low-spam Milestone Auto-Sync (off by default).
-- Only broadcasts as party leader on: roster growth, leadership change, or plan stop milestone change.
local AutoSync = {}
ns.AutoSync = AutoSync

AutoSync.frame = nil
AutoSync.timer = nil
AutoSync.lastPartyCount = 0
AutoSync.lastPushedSig = ""
AutoSync.lastPushAt = 0
AutoSync.callbackHooked = false

local function Now()
    return type(GetTime) == "function" and GetTime() or 0
end

local function PartyCount()
    if GetNumGroupMembers then
        return tonumber(GetNumGroupMembers()) or 0
    end
    return 0
end

function AutoSync:IsEnabled()
    return ns.db ~= nil and ns.db.enabled == true and ns.db.autoSyncMilestones == true
end

function AutoSync:SchedulePush(delaySeconds, reason)
    if not self:IsEnabled() or not (ns.Party and ns.Party:IsLeader()) then
        return
    end
    if ns.ManualSync and ns.ManualSync.applyingRemote then
        return
    end
    if self.timer and type(self.timer.Cancel) == "function" then
        self.timer:Cancel()
    end
    local wait = tonumber(delaySeconds) or 1.5
    if C_Timer and type(C_Timer.NewTimer) == "function" then
        self.timer = C_Timer.NewTimer(wait, function()
            AutoSync.timer = nil
            if not AutoSync:IsEnabled() or not (ns.Party and ns.Party:IsLeader()) then
                return
            end
            local now = Now()
            if (now - AutoSync.lastPushAt) < 4.0 and reason == "milestone" then
                return
            end
            AutoSync.lastPushAt = now
            AutoSync.lastPushedSig = ns.Queston:GetPlanSignature()
            ns.Log:Debug("AUTO", "Milestone auto-sync triggered (" .. tostring(reason) .. ")")
            ns.ManualSync:PushAll(false)
        end)
    end
end

function AutoSync:OnWake()
    self.lastPartyCount = PartyCount()
    if not self.frame then
        local f = CreateFrame("Frame")
        f:SetScript("OnEvent", function(_, event)
            if not AutoSync:IsEnabled() then
                return
            end
            if event == "GROUP_ROSTER_UPDATE" then
                local count = PartyCount()
                if count > AutoSync.lastPartyCount then
                    AutoSync.lastPartyCount = count
                    AutoSync:SchedulePush(2.0, "member_joined")
                else
                    AutoSync.lastPartyCount = count
                end
            elseif event == "PARTY_LEADER_CHANGED" then
                AutoSync:SchedulePush(1.5, "leader_changed")
            end
        end)
        self.frame = f
    end
    self.frame:RegisterEvent("GROUP_ROSTER_UPDATE")
    self.frame:RegisterEvent("PARTY_LEADER_CHANGED")

    local Q = ns.Queston and ns.Queston:Get()
    if Q and not self.callbackHooked and type(Q.RegisterCallback) == "function" then
        self.callbackHooked = true
        Q:RegisterCallback("PLAN_CHANGED", "QuestonPartySync_Auto", function()
            if not AutoSync:IsEnabled() or not ns.Lifecycle:IsActive() then
                return
            end
            if not (ns.Party and ns.Party:IsLeader()) then
                return
            end
            local sig = ns.Queston:GetPlanSignature()
            if sig ~= "" and sig ~= AutoSync.lastPushedSig then
                AutoSync:SchedulePush(1.5, "milestone")
            end
        end)
    end
end

function AutoSync:OnSleep()
    if self.frame then
        self.frame:UnregisterAllEvents()
    end
    if self.timer and type(self.timer.Cancel) == "function" then
        self.timer:Cancel()
        self.timer = nil
    end
    self.lastPartyCount = 0
end

function AutoSync:Initialize()
    ns.Lifecycle:RegisterModule("AutoSync", self)
end
