local _, ns = ...

-- Party presence & X/Y Synced ACK tracking (wakes/sleeps with Lifecycle).
local Presence = {}
ns.Presence = Presence

local FALLBACK_VERSION = "3.1.0-dev"

local function ResolveAddonVersion()
    local raw = C_AddOns and type(C_AddOns.GetAddOnMetadata) == "function"
        and C_AddOns.GetAddOnMetadata(ns.addonName or "QuestonPartySync", "Version")
        or nil
    if type(raw) == "string" and raw ~= "" and not raw:find("@", 1, true) then
        local cleaned = raw:gsub("^[vV]", "")
        if cleaned ~= "" then
            return cleaned
        end
    end
    return FALLBACK_VERSION
end

Presence.ADDON_VERSION = ResolveAddonVersion()
Presence.peers = {}
Presence.lastHelloAt = 0
Presence.helloTimer = nil
Presence.awake = false

local function Now()
    return type(GetTime) == "function" and GetTime() or 0
end

local function SendToParty(msg)
    local channel = ns.Party and ns.Party:GetChannel() or nil
    if not channel then
        return false
    end
    return ns.Transport:Send(ns.Protocol.PREFIX, msg, channel)
end

function Presence:SendHello(requestToo)
    if not (ns.db and ns.db.enabled) then
        return
    end
    if not (ns.Party and ns.Party:IsInParty()) then
        return
    end
    local now = Now()
    if (now - self.lastHelloAt) < 1.5 then
        return
    end
    self.lastHelloAt = now

    if requestToo then
        SendToParty(ns.Protocol:PackHelloRequest())
    end
    local sig = ns.Queston and ns.Queston:GetPlanSignature() or ""
    SendToParty(ns.Protocol:PackHello(self.ADDON_VERSION, sig))
end

function Presence:ScheduleHello(requestToo)
    if self.helloTimer and type(self.helloTimer.Cancel) == "function" then
        self.helloTimer:Cancel()
    end
    if C_Timer and type(C_Timer.NewTimer) == "function" then
        self.helloTimer = C_Timer.NewTimer(1.5, function()
            Presence.helloTimer = nil
            Presence:SendHello(requestToo)
        end)
    else
        self:SendHello(requestToo)
    end
end

function Presence:SendAck(seq, status)
    if not seq or seq < 1 then
        return
    end
    local msg = ns.Protocol:PackAck(seq, status)
    if msg then
        SendToParty(msg)
    end
end

function Presence:OnHello(sender, version, planSig)
    local short = ns.Party:ShortName(sender)
    if not short or ns.Party:IsSelf(sender) then
        return
    end
    local peer = self.peers[short] or {}
    peer.version = tostring(version or "?")
    peer.planSig = tostring(planSig or "")
    peer.hasAddon = true
    peer.seenAt = Now()
    if not peer.status then
        peer.status = "unknown"
    end
    self.peers[short] = peer

    if ns.PartyHub and type(ns.PartyHub.RefreshIfShown) == "function" then
        ns.PartyHub:RefreshIfShown()
    end
end

function Presence:OnHelloRequest(sender)
    if ns.Party:IsSelf(sender) then
        return
    end
    local sig = ns.Queston and ns.Queston:GetPlanSignature() or ""
    SendToParty(ns.Protocol:PackHello(self.ADDON_VERSION, sig))
end

function Presence:OnAck(sender, seq, status)
    local short = ns.Party:ShortName(sender)
    if not short or ns.Party:IsSelf(sender) then
        return
    end
    local peer = self.peers[short] or {}
    peer.hasAddon = true
    peer.ackSeq = seq
    peer.status = tostring(status or "ok")
    if peer.status == "ok" then
        peer.status = "synced"
    end
    peer.seenAt = Now()
    self.peers[short] = peer

    if ns.PartyHub and type(ns.PartyHub.RefreshIfShown) == "function" then
        ns.PartyHub:RefreshIfShown()
    end
end

function Presence:MarkPushPending(seq)
    for _, peer in pairs(self.peers) do
        if peer.hasAddon then
            peer.status = "pending"
            peer.expectedSeq = seq
        end
    end
end

function Presence:PruneRoster()
    local inParty = {}
    for i = 1, 4 do
        local unit = "party" .. i
        if UnitExists and UnitExists(unit) then
            local short = ns.Party:ShortName(ns.Party:FullUnitName(unit) or (UnitName and UnitName(unit)))
            if short then
                inParty[short] = true
            end
        end
    end
    for name in pairs(self.peers) do
        if not inParty[name] then
            self.peers[name] = nil
        end
    end
end

function Presence:GetMembers()
    local list = {}
    for i = 1, 4 do
        local unit = "party" .. i
        if UnitExists and UnitExists(unit) then
            local short = ns.Party:ShortName(ns.Party:FullUnitName(unit) or (UnitName and UnitName(unit))) or unit
            local classToken
            if UnitClass then
                _, classToken = UnitClass(unit)
            end
            local peer = self.peers[short]
            list[#list + 1] = {
                name = short,
                unit = unit,
                class = classToken,
                isLeader = UnitIsGroupLeader and UnitIsGroupLeader(unit) == true,
                hasAddon = peer and peer.hasAddon == true or false,
                version = peer and peer.version or nil,
                status = peer and peer.status or "unknown",
            }
        end
    end
    return list
end

function Presence:GetSummary()
    local members = self:GetMembers()
    local total = #members
    if total == 0 then
        return { totalParty = 0, addonPeers = 0, syncedCount = 0, combatCount = 0, label = ns.L.ROLE_SOLO }
    end
    local addonPeers, synced, combat = 0, 0, 0
    for _, m in ipairs(members) do
        if m.hasAddon then
            addonPeers = addonPeers + 1
            if m.status == "synced" then
                synced = synced + 1
            elseif m.status == "combat" then
                combat = combat + 1
            end
        end
    end
    local label
    if synced > 0 or combat > 0 then
        if combat > 0 then
            label = string.format(ns.L.PRESENCE_SUMMARY_COMBAT, synced, addonPeers, combat)
        else
            label = string.format(ns.L.PRESENCE_SUMMARY, synced, addonPeers)
        end
    else
        label = string.format(ns.L.PRESENCE_ADDON_COUNT, addonPeers, total)
    end
    return {
        totalParty = total,
        addonPeers = addonPeers,
        syncedCount = synced,
        combatCount = combat,
        label = label,
    }
end

function Presence:OnWake()
    self.awake = true
    self:PruneRoster()
    self:ScheduleHello(true)
end

function Presence:OnSleep()
    self.awake = false
    self.peers = {}
    if self.helloTimer and type(self.helloTimer.Cancel) == "function" then
        self.helloTimer:Cancel()
        self.helloTimer = nil
    end
end

function Presence:Initialize()
    ns.Lifecycle:RegisterModule("Presence", self)
end
