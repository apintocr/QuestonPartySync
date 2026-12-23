local _, ns = ...

-- Official QuestonForever.API:RegisterRowDecorator integration for tracker quest rows.
-- Lazy-registered on first party wake via Lifecycle; keeps slot strictly non-protected.
local RowBadges = {}
ns.RowBadges = RowBadges

RowBadges.registered = false

local function IsEnabled()
    return ns.db ~= nil
        and ns.db.enabled ~= false
        and ns.db.showTrackerBadges ~= false
        and ns.Lifecycle ~= nil
        and ns.Lifecycle:IsActive()
        and ns.Party ~= nil
        and ns.Party:IsInParty()
end

local function EvaluateQuestBadge(questID)
    if not IsEnabled() or type(questID) ~= "number" or questID <= 0 then
        return nil
    end

    local group = ns.Queston:GetPartyQuestGroup(questID)
    if not group or type(group.members) ~= "table" then
        return nil
    end

    local missing = {}
    local waitingOn = {}
    for _, member in ipairs(group.members) do
        if member.state == "none" then
            missing[#missing + 1] = member.name
        elseif member.state ~= "ready" then
            local prog = (type(member.counts) == "table" and #member.counts > 0) and table.concat(member.counts, ", ") or nil
            waitingOn[#waitingOn + 1] = prog and string.format("%s (%s)", member.name, prog) or member.name
        end
    end

    if #missing > 0 then
        local pushable = true
        if C_QuestLog and type(C_QuestLog.IsPushableQuest) == "function" then
            local okP, p = pcall(C_QuestLog.IsPushableQuest, questID)
            if okP then pushable = (p == true) end
        end
        return {
            kind = "share",
            missing = missing,
            pushable = pushable,
            prereqs = ns.Queston:GetChainPrerequisites(questID),
        }
    end

    local _, logSet = ns.Queston:GetMyLogQuests()
    local mine = logSet[questID]
    if mine and mine.complete and #waitingOn > 0 then
        return {
            kind = "wait",
            waitingOn = waitingOn,
        }
    end

    return nil
end

local function EnsureSlotButton(slot)
    if slot._qpsBtn then
        return slot._qpsBtn
    end
    local btn = CreateFrame("Button", nil, slot)
    btn:SetAllPoints(slot)
    btn:RegisterForClicks("LeftButtonUp")

    local tex = btn:CreateTexture(nil, "ARTWORK")
    tex:SetAllPoints(btn)
    btn.tex = tex

    local hl = btn:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints(btn)
    hl:SetTexture("Interface\\Buttons\\UI-Common-MouseHilight")
    hl:SetBlendMode("ADD")

    btn:SetScript("OnClick", function(selfBtn)
        local data = selfBtn._badgeData
        local qid = selfBtn._questID
        if not data or not qid then
            return
        end
        if data.kind == "share" and data.pushable and ns.QuestDiff then
            ns.QuestDiff:ShareOne(qid)
        elseif ns.PartyHub then
            ns.PartyHub:Show()
        end
    end)

    btn:SetScript("OnEnter", function(selfBtn)
        local data = selfBtn._badgeData
        if not data or not GameTooltip then
            return
        end
        local L = ns.L
        GameTooltip:SetOwner(selfBtn, "ANCHOR_RIGHT")
        if data.kind == "share" then
            GameTooltip:AddLine(L.BADGE_SHARE_TITLE, 1, 0.72, 0.20)
            GameTooltip:AddLine(string.format(L.BADGE_SHARE_MISSING, table.concat(data.missing, ", ")), 1, 1, 1, true)
            if type(data.prereqs) == "table" and #data.prereqs > 0 then
                local names = {}
                for _, p in ipairs(data.prereqs) do names[#names + 1] = p.title end
                GameTooltip:AddLine(string.format(L.BADGE_SHARE_PREREQ, table.concat(names, ", ")), 0.75, 0.85, 1, true)
            end
            if data.pushable then
                GameTooltip:AddLine(L.BADGE_SHARE_CLICK, 0.20, 0.95, 0.62, true)
            else
                GameTooltip:AddLine(L.BADGE_SHARE_LOCKED, 0.72, 0.72, 0.72, true)
            end
        else
            GameTooltip:AddLine(L.BADGE_WAIT_TITLE, 0.35, 0.78, 1.00)
            GameTooltip:AddLine(table.concat(data.waitingOn, ", "), 1, 1, 1, true)
            GameTooltip:AddLine(L.BADGE_WAIT_CLICK, 0.20, 0.95, 0.62, true)
        end
        GameTooltip:Show()
    end)

    btn:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)

    slot._qpsBtn = btn
    return btn
end

function RowBadges:RequestRefresh()
    local Q = ns.Queston:Get()
    if Q and type(Q.RequestRefresh) == "function" then
        pcall(Q.RequestRefresh, Q, "qps-badges")
    end
end

function RowBadges:RegisterDecorator()
    if self.registered then
        return
    end
    local Q = ns.Queston:Get()
    local api = Q and Q.API
    if type(api) ~= "table" or tonumber(api.version or 0) < 1 or type(api.RegisterRowDecorator) ~= "function" then
        return
    end

    self.registered = true
    pcall(api.RegisterRowDecorator, api, "QuestonPartySync", {
        width = 16,
        height = 16,
        OnAttach = function(slot, questID)
            local data = EvaluateQuestBadge(questID)
            local btn = EnsureSlotButton(slot)
            if not data then
                btn._badgeData = nil
                btn._questID = nil
                btn:Hide()
                return
            end
            btn._badgeData = data
            btn._questID = questID
            if data.kind == "share" then
                btn.tex:SetTexture(ns.Theme.MEDIA.badgeShare)
            else
                btn.tex:SetTexture(ns.Theme.MEDIA.badgeWait)
            end
            btn:Show()
        end,
        OnDetach = function(slot)
            if slot._qpsBtn then
                slot._qpsBtn._badgeData = nil
                slot._qpsBtn._questID = nil
                slot._qpsBtn:Hide()
            end
        end,
    })
end

function RowBadges:OnWake()
    self:RegisterDecorator()
    self:RequestRefresh()
end

function RowBadges:OnSleep()
    if self.registered then
        self:RequestRefresh()
    end
end

function RowBadges:Initialize()
    ns.Lifecycle:RegisterModule("RowBadges", self)
end
