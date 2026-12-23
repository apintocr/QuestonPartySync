local _, ns = ...

-- Lazy-constructed Branded Party Co-op Hub (zero frames allocated until first opened).
-- Supports mouse, keyboard, and gamepad navigation (D-Pad Up/Down, A/Enter, LB/RB/Tab, B/Esc).
local PartyHub = {}
ns.PartyHub = PartyHub

PartyHub.frame = nil
PartyHub.activeTab = 1
PartyHub.selectedRow = 1
PartyHub.rows = {}
PartyHub.rowData = {}

local FRAME_W, FRAME_H = 600, 450
local ROW_H = 48
local NUM_TABS = 4

local function CreateShell(self)
    local L = ns.L
    local T = ns.Theme

    local template = BackdropTemplateMixin and "BackdropTemplate" or nil
    local f = CreateFrame("Frame", "QuestonPartySyncHubFrame", UIParent, template)
    f:SetSize(FRAME_W, FRAME_H)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 20)
    f:SetFrameStrata("DIALOG")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:EnableKeyboard(true)
    f:SetClampedToScreen(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(selfFrame) selfFrame:StartMoving() end)
    f:SetScript("OnDragStop", function(selfFrame) selfFrame:StopMovingOrSizing() end)
    f:Hide()

    if DialogBorderTranslucentTemplate or (C_XMLUtil and C_XMLUtil.GetTemplateInfo and C_XMLUtil.GetTemplateInfo("DialogBorderTranslucentTemplate")) then
        local border = CreateFrame("Frame", nil, f, "DialogBorderTranslucentTemplate")
        border:SetAllPoints(f)
        border:SetFrameLevel(math.max(0, f:GetFrameLevel() - 1))
    else
        T:ApplyCardBackdrop(f, T.COLORS.OBSIDIAN, T.COLORS.BORDER)
    end

    if type(_G.UISpecialFrames) == "table" then
        local found = false
        for _, name in ipairs(_G.UISpecialFrames) do
            if name == "QuestonPartySyncHubFrame" then
                found = true
                break
            end
        end
        if not found then
            table.insert(_G.UISpecialFrames, "QuestonPartySyncHubFrame")
        end
    end

    local closeBtn = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    closeBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", -4, -4)
    closeBtn:SetScript("OnClick", function() PartyHub:Hide() end)

    local icon = f:CreateTexture(nil, "ARTWORK")
    icon:SetSize(28, 28)
    icon:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -14)
    icon:SetTexture(T.MEDIA.icon)

    local title = f:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("LEFT", icon, "RIGHT", 10, 4)
    title:SetText(L.HUB_TITLE)
    title:SetTextColor(T.COLORS.GOLD[1], T.COLORS.GOLD[2], T.COLORS.GOLD[3])

    local roleText = f:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    roleText:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -2)
    f.roleText = roleText

    local syncBtn = T:CreatePillButton(f, L.HUB_BTN_SYNC_LEADER, 112, 22)
    syncBtn:SetPoint("TOPLEFT", icon, "BOTTOMLEFT", 0, -12)
    syncBtn:SetScript("OnClick", function()
        if ns.ManualSync then ns.ManualSync:ActionForRole() end
        PartyHub:Refresh()
    end)
    f.syncBtn = syncBtn

    local refreshBtn = T:CreatePillButton(f, L.HUB_BTN_REFRESH, 102, 22)
    refreshBtn:SetPoint("LEFT", syncBtn, "RIGHT", 8, 0)
    refreshBtn:SetScript("OnClick", function()
        if ns.QuestDiff then ns.QuestDiff:RequestPartyLogs(false) end
        if ns.ChainSync then ns.ChainSync:RequestChainStatus(true) end
        PartyHub:Refresh()
    end)
    f.refreshBtn = refreshBtn

    local contextBtn = T:CreatePillButton(f, L.HUB_BTN_SHARE_ALL, 122, 22)
    contextBtn:SetPoint("LEFT", refreshBtn, "RIGHT", 8, 0)
    f.contextBtn = contextBtn

    local tabs = {}
    for i = 1, NUM_TABS do
        local tabBtn = T:CreatePillButton(f, "", 136, 24)
        if i == 1 then
            tabBtn:SetPoint("TOPLEFT", syncBtn, "BOTTOMLEFT", 0, -10)
        else
            tabBtn:SetPoint("LEFT", tabs[i - 1], "RIGHT", 6, 0)
        end
        tabBtn:SetScript("OnClick", function()
            PartyHub.activeTab = i
            PartyHub.selectedRow = 1
            PartyHub:Refresh()
        end)
        tabs[i] = tabBtn
    end
    f.tabs = tabs

    local listFrame = CreateFrame("Frame", nil, f, template)
    listFrame:SetPoint("TOPLEFT", tabs[1], "BOTTOMLEFT", 0, -8)
    listFrame:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -16, 36)
    T:ApplyCardBackdrop(listFrame, { 0.05, 0.06, 0.09, 0.85 }, { 0.78, 0.64, 0.32, 0.35 })

    local scroll = CreateFrame("ScrollFrame", "QuestonPartySyncHubScroll", listFrame, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", listFrame, "TOPLEFT", 6, -6)
    scroll:SetPoint("BOTTOMRIGHT", listFrame, "BOTTOMRIGHT", -26, 6)
    scroll:EnableMouseWheel(true)
    f.scroll = scroll

    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(FRAME_W - 64, 260)
    scroll:SetScrollChild(content)
    f.content = content

    local emptyText = content:CreateFontString(nil, "ARTWORK", "GameFontDisable")
    emptyText:SetPoint("TOPLEFT", content, "TOPLEFT", 12, -24)
    emptyText:SetPoint("TOPRIGHT", content, "TOPRIGHT", -12, -24)
    emptyText:SetJustifyH("CENTER")
    emptyText:SetWordWrap(true)
    f.emptyText = emptyText

    local hint = f:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    hint:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 16, 12)
    hint:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -16, 12)
    hint:SetJustifyH("CENTER")
    hint:SetText(L.HUB_CONTROLLER_HINT)
    f.hint = hint

    f:SetScript("OnKeyDown", function(selfFrame, key)
        if InCombatLockdown and InCombatLockdown() then
            if type(selfFrame.SetPropagateKeyboardInput) == "function" then
                selfFrame:SetPropagateKeyboardInput(true)
            end
            return
        end
        local handled = false
        if key == "ESCAPE" then
            PartyHub:Hide()
            handled = true
        elseif key == "TAB" then
            PartyHub.activeTab = (PartyHub.activeTab % NUM_TABS) + 1
            PartyHub.selectedRow = 1
            PartyHub:Refresh()
            handled = true
        elseif key == "UP" then
            PartyHub:MoveSelection(-1)
            handled = true
        elseif key == "DOWN" then
            PartyHub:MoveSelection(1)
            handled = true
        elseif key == "ENTER" then
            PartyHub:ActivateSelected()
            handled = true
        end
        if type(selfFrame.SetPropagateKeyboardInput) == "function" then
            selfFrame:SetPropagateKeyboardInput(not handled)
        end
    end)

    f:SetScript("OnGamePadButtonDown", function(_, button)
        if button == "PAD2" then
            PartyHub:Hide()
            return true
        elseif button == "PADLSHOULDER" then
            PartyHub.activeTab = ((PartyHub.activeTab - 2) % NUM_TABS) + 1
            PartyHub.selectedRow = 1
            PartyHub:Refresh()
            return true
        elseif button == "PADRSHOULDER" then
            PartyHub.activeTab = (PartyHub.activeTab % NUM_TABS) + 1
            PartyHub.selectedRow = 1
            PartyHub:Refresh()
            return true
        elseif button == "PADDUP" then
            PartyHub:MoveSelection(-1)
            return true
        elseif button == "PADDDOWN" then
            PartyHub:MoveSelection(1)
            return true
        elseif button == "PAD1" then
            PartyHub:ActivateSelected()
            return true
        end
        return false
    end)

    f:SetScript("OnShow", function()
        if ns.Lifecycle then ns.Lifecycle:SetHubOpen(true) end
        PartyHub:Refresh()
    end)
    f:SetScript("OnHide", function()
        if ns.Lifecycle then ns.Lifecycle:SetHubOpen(false) end
    end)

    self.frame = f
    return f
end

local function EnsureRow(self, index)
    if self.rows[index] then
        return self.rows[index]
    end
    local T = ns.Theme
    local content = self.frame.content
    local template = BackdropTemplateMixin and "BackdropTemplate" or nil
    local row = CreateFrame("Button", nil, content, template)
    row:SetHeight(ROW_H)
    row:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -((index - 1) * (ROW_H + 4)))
    row:SetPoint("TOPRIGHT", content, "TOPRIGHT", 0, -((index - 1) * (ROW_H + 4)))
    T:ApplyCardBackdrop(row, T.COLORS.ROW_ALT, { 0.35, 0.35, 0.40, 0.35 })

    local dot = T:CreateStatusDot(row, 8)
    dot:SetPoint("TOPLEFT", row, "TOPLEFT", 8, -11)
    row.dot = dot

    local title = row:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    title:SetPoint("TOPLEFT", dot, "TOPRIGHT", 6, 2)
    title:SetPoint("RIGHT", row, "RIGHT", -158, 0)
    title:SetJustifyH("LEFT")
    title:SetWordWrap(false)
    row.title = title

    local sub = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
    sub:SetPoint("RIGHT", row, "RIGHT", -158, 0)
    sub:SetJustifyH("LEFT")
    sub:SetWordWrap(false)
    row.sub = sub

    local act1 = T:CreatePillButton(row, "", 70, 22)
    act1:SetPoint("RIGHT", row, "RIGHT", -6, 0)
    row.act1 = act1

    local act2 = T:CreatePillButton(row, "", 70, 22)
    act2:SetPoint("RIGHT", act1, "LEFT", -6, 0)
    row.act2 = act2

    row:SetScript("OnClick", function()
        PartyHub.selectedRow = index
        PartyHub:UpdateRowSelection()
    end)

    row:SetScript("OnEnter", function(selfRow)
        local data = PartyHub.rowData[index]
        if data and type(data.onTooltip) == "function" and GameTooltip then
            GameTooltip:SetOwner(selfRow, "ANCHOR_RIGHT")
            data.onTooltip(GameTooltip)
            GameTooltip:Show()
        end
    end)

    row:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)

    self.rows[index] = row
    return row
end

function PartyHub:UpdateRowSelection()
    local T = ns.Theme
    for i, row in ipairs(self.rows) do
        if row:IsShown() then
            if i == self.selectedRow then
                T:ApplyCardBackdrop(row, T.COLORS.ROW_SEL, T.COLORS.GOLD)
            else
                T:ApplyCardBackdrop(row, T.COLORS.ROW_ALT, { 0.35, 0.35, 0.40, 0.35 })
            end
        end
    end
end

function PartyHub:MoveSelection(delta)
    local count = #self.rowData
    if count == 0 then
        return
    end
    self.selectedRow = ((self.selectedRow - 1 + delta) % count) + 1
    self:UpdateRowSelection()

    local scroll = self.frame and self.frame.scroll
    if scroll and type(scroll.SetVerticalScroll) == "function" then
        local targetY = math.max(0, (self.selectedRow - 1) * (ROW_H + 4) - 80)
        scroll:SetVerticalScroll(targetY)
    end
end

function PartyHub:ActivateSelected()
    local entry = self.rowData[self.selectedRow]
    if entry and type(entry.primaryAction) == "function" then
        entry.primaryAction()
    end
end

function PartyHub:Refresh()
    if not self.frame or not self.frame:IsShown() then
        return
    end
    local L = ns.L
    local T = ns.Theme
    local f = self.frame

    local roleKey = ns.Party:GetRoleKey()
    local roleName = (roleKey == "leader" and L.ROLE_LEADER) or (roleKey == "member" and L.ROLE_MEMBER) or L.ROLE_SOLO
    local summary = ns.Presence and ns.Presence:GetSummary() or { label = roleName }
    f.roleText:SetText(string.format("%s  |cff2ee59d·|r  %s", roleName, summary.label))

    if roleKey == "leader" then
        f.syncBtn.label:SetText(L.HUB_BTN_SYNC_LEADER)
        f.syncBtn.label:SetTextColor(T.COLORS.EMERALD[1], T.COLORS.EMERALD[2], T.COLORS.EMERALD[3])
    elseif roleKey == "member" then
        f.syncBtn.label:SetText(L.HUB_BTN_SYNC_MEMBER)
        f.syncBtn.label:SetTextColor(T.COLORS.AZURE[1], T.COLORS.AZURE[2], T.COLORS.AZURE[3])
    else
        f.syncBtn.label:SetText(L.QBTN_SOLO)
        f.syncBtn.label:SetTextColor(T.COLORS.MUTED[1], T.COLORS.MUTED[2], T.COLORS.MUTED[3])
    end

    if ns.Queston then
        ns.Queston:EnsureChainsReady(function()
            PartyHub:RefreshIfShown()
        end)
    end

    local diff = ns.QuestDiff and ns.QuestDiff:ComputeDiff() or { missingFromParty = {}, missingFromMe = {} }
    local chains = ns.ChainSync and ns.ChainSync:Analyze() or {}

    f.tabs[1].label:SetText(string.format(L.HUB_TAB_PARTY_MISSING, #diff.missingFromParty))
    f.tabs[2].label:SetText(string.format(L.HUB_TAB_MY_MISSING, #diff.missingFromMe))
    f.tabs[3].label:SetText(string.format(L.HUB_TAB_CHAINS, #chains))
    f.tabs[4].label:SetText(L.HUB_TAB_STATUS)

    for i = 1, NUM_TABS do
        if i == self.activeTab then
            T:ApplyCardBackdrop(f.tabs[i], T.COLORS.ROW_SEL, T.COLORS.GOLD)
            f.tabs[i].label:SetTextColor(T.COLORS.GOLD[1], T.COLORS.GOLD[2], T.COLORS.GOLD[3])
        else
            T:ApplyCardBackdrop(f.tabs[i], T.COLORS.CARD_BG, { 0.45, 0.45, 0.50, 0.45 })
            f.tabs[i].label:SetTextColor(T.COLORS.WHITE[1], T.COLORS.WHITE[2], T.COLORS.WHITE[3])
        end
    end

    if self.activeTab == 3 then
        if ns.Queston and ns.Queston:HasCatchUpFocus() then
            f.contextBtn.label:SetText(L.HUB_BTN_END_CATCHUP)
            f.contextBtn.label:SetTextColor(T.COLORS.AMBER[1], T.COLORS.AMBER[2], T.COLORS.AMBER[3])
            f.contextBtn:SetScript("OnClick", function()
                if ns.ChainSync then ns.ChainSync:EndCatchUpAndSync() end
            end)
            f.contextBtn:Show()
        elseif #chains > 0 then
            f.contextBtn.label:SetText(L.HUB_BTN_SYNC_CHAINS)
            f.contextBtn.label:SetTextColor(T.COLORS.EMERALD[1], T.COLORS.EMERALD[2], T.COLORS.EMERALD[3])
            f.contextBtn:SetScript("OnClick", function()
                if ns.ChainSync then ns.ChainSync:SyncCatchUpPlan(nil) end
            end)
            f.contextBtn:Show()
        else
            f.contextBtn:Hide()
        end
    else
        f.contextBtn.label:SetText(L.HUB_BTN_SHARE_ALL)
        f.contextBtn.label:SetTextColor(T.COLORS.WHITE[1], T.COLORS.WHITE[2], T.COLORS.WHITE[3])
        f.contextBtn:SetScript("OnClick", function()
            if ns.QuestDiff then ns.QuestDiff:ShareAllPushable() end
        end)
        f.contextBtn:Show()
    end

    for _, row in ipairs(self.rows) do
        row:Hide()
    end
    self.rowData = {}

    -- Tabs 1, 2, 4 require a party; Tab 3 (Chain Sync) works both in party AND solo for active plan pre-quests
    if self.activeTab ~= 3 and not ns.Party:IsInParty() then
        f.emptyText:SetText(L.HUB_EMPTY_SOLO)
        f.emptyText:Show()
        f.content:SetHeight(120)
        return
    end

    if self.activeTab == 1 then
        if #diff.missingFromParty == 0 then
            f.emptyText:SetText(L.HUB_EMPTY_PARTY_MISSING)
            f.emptyText:Show()
            f.content:SetHeight(120)
            return
        end
        f.emptyText:Hide()
        for idx, item in ipairs(diff.missingFromParty) do
            local row = EnsureRow(self, idx)
            T:SetDotState(row.dot, item.pushable and "amber" or "crimson")
            row.title:SetText(item.title)

            local subParts = { string.format(L.HUB_LACKING, table.concat(item.lacking, ", ")) }
            if #item.prereqs > 0 then
                local pNames = {}
                for _, p in ipairs(item.prereqs) do pNames[#pNames + 1] = p.title end
                subParts[#subParts + 1] = string.format(L.HUB_PREREQ, table.concat(pNames, ", "))
            elseif not item.pushable then
                subParts[#subParts + 1] = L.HUB_NOT_PUSHABLE
            end
            row.sub:SetText(table.concat(subParts, " · "))

            row.act2:Hide()
            if item.pushable then
                row.act1.label:SetText(L.HUB_BTN_SHARE)
                row.act1.label:SetTextColor(T.COLORS.EMERALD[1], T.COLORS.EMERALD[2], T.COLORS.EMERALD[3])
                row.act1:SetScript("OnClick", function()
                    ns.QuestDiff:ShareOne(item.questID)
                end)
                row.act1:Show()
            else
                row.act1:Hide()
            end

            row:Show()
            self.rowData[idx] = {
                primaryAction = item.pushable and function() ns.QuestDiff:ShareOne(item.questID) end or nil,
            }
        end
    elseif self.activeTab == 2 then
        if #diff.missingFromMe == 0 then
            f.emptyText:SetText(L.HUB_EMPTY_MY_MISSING)
            f.emptyText:Show()
            f.content:SetHeight(120)
            return
        end
        f.emptyText:Hide()
        for idx, item in ipairs(diff.missingFromMe) do
            local row = EnsureRow(self, idx)
            T:SetDotState(row.dot, "azure")
            row.title:SetText(item.title)

            local subParts = { string.format(L.HUB_HOLDERS, table.concat(item.holders, ", ")) }
            if #item.prereqs > 0 then
                local pNames = {}
                for _, p in ipairs(item.prereqs) do pNames[#pNames + 1] = p.title end
                subParts[#subParts + 1] = string.format(L.HUB_PREREQ, table.concat(pNames, ", "))
            end
            row.sub:SetText(table.concat(subParts, " · "))

            row.act1.label:SetText(L.HUB_BTN_ASK)
            row.act1.label:SetTextColor(T.COLORS.EMERALD[1], T.COLORS.EMERALD[2], T.COLORS.EMERALD[3])
            row.act1:SetScript("OnClick", function()
                ns.QuestDiff:AskForQuest(item.questID)
            end)
            row.act1:Show()

            row.act2.label:SetText(L.HUB_BTN_LOCATE)
            row.act2.label:SetTextColor(T.COLORS.AZURE[1], T.COLORS.AZURE[2], T.COLORS.AZURE[3])
            row.act2:SetScript("OnClick", function()
                local ok, res = ns.Queston:FocusOrNavigateQuest(item.questID)
                if ok then
                    ns.Log:Info(string.format(L.CHAT_LOCATE_SET, res), false)
                else
                    ns.Log:Warn(string.format(L.CHAT_LOCATE_NONE, item.title))
                end
            end)
            row.act2:Show()

            row:Show()
            self.rowData[idx] = {
                primaryAction = function() ns.QuestDiff:AskForQuest(item.questID) end,
            }
        end
    elseif self.activeTab == 3 then
        if #chains == 0 then
            f.emptyText:SetText(L.HUB_EMPTY_CHAINS)
            f.emptyText:Show()
            f.content:SetHeight(120)
            return
        end
        f.emptyText:Hide()
        for idx, entry in ipairs(chains) do
            local row = EnsureRow(self, idx)
            local isEveryone = entry.mode == "everyone"
            T:SetDotState(row.dot, isEveryone and "crimson" or "amber")

            local tag = isEveryone and ("|cffff5555" .. L.CHAIN_TAG_EVERYONE .. "|r") or ("|cffffb033" .. L.CHAIN_TAG_CATCHUP .. "|r")
            row.title:SetText(tag .. entry.chainTitle .. " -> " .. entry.targetTitle)

            local first = entry.missingSteps[1]
            local whoText = first.everyoneMissing and "Everyone" or table.concat(first.neededBy, ", ")
            local whereText = ""
            if first.starter then
                local parts = {}
                if first.starter.giver and first.starter.giver ~= "" then parts[#parts + 1] = first.starter.giver end
                if first.starter.zone and first.starter.zone ~= "" then parts[#parts + 1] = first.starter.zone end
                if #parts > 0 then
                    whereText = " · " .. table.concat(parts, " (") .. (parts[2] and ")" or "")
                end
            end
            row.sub:SetText(string.format("%d pre-quest(s): %s · Need: %s%s", #entry.missingSteps, first.title, whoText, whereText))

            row.act1.label:SetText(L.HUB_BTN_SYNC_PLAN)
            row.act1.label:SetTextColor(T.COLORS.EMERALD[1], T.COLORS.EMERALD[2], T.COLORS.EMERALD[3])
            row.act1:SetScript("OnClick", function()
                ns.ChainSync:SyncCatchUpPlan(entry)
            end)
            row.act1:Show()

            row.act2.label:SetText(L.HUB_BTN_WAYPOINTS)
            row.act2.label:SetTextColor(T.COLORS.AZURE[1], T.COLORS.AZURE[2], T.COLORS.AZURE[3])
            row.act2:SetScript("OnClick", function()
                ns.ChainSync:SyncPreQuestWaypoints(entry)
            end)
            row.act2:Show()

            row:Show()
            self.rowData[idx] = {
                primaryAction = function() ns.ChainSync:SyncCatchUpPlan(entry) end,
                onTooltip = function(tip)
                    tip:AddLine(entry.chainTitle .. " -> " .. entry.targetTitle, 1, 0.82, 0)
                    for stepNum, st in ipairs(entry.missingSteps) do
                        local who = st.everyoneMissing and "Everyone" or table.concat(st.neededBy, ", ")
                        tip:AddLine(string.format("%d. %s (Need: %s)", stepNum, st.title, who), 1, 1, 1, true)
                        if st.starter then
                            tip:AddLine(string.format("   Pickup: %s · %s (%.1f, %.1f)",
                                st.starter.giver ~= "" and st.starter.giver or "Starter",
                                st.starter.zone ~= "" and st.starter.zone or ("Map " .. st.starter.mapID),
                                st.starter.x * 100, st.starter.y * 100), 0.65, 0.82, 1, true)
                        end
                    end
                end,
            }
        end
    else
        f.emptyText:Hide()
        local members = ns.Presence and ns.Presence:GetMembers() or {}
        local idx = 0
        for _, m in ipairs(members) do
            idx = idx + 1
            local row = EnsureRow(self, idx)
            local dotState = (not m.hasAddon and "azure") or m.status
            T:SetDotState(row.dot, dotState)
            row.title:SetText(m.name .. (m.isLeader and " (Leader)" or ""))

            local addonText = m.hasAddon and string.format(L.HUB_PEER_ADDON, tostring(m.version or "?")) or L.HUB_PEER_QUESTON_ONLY
            local stateText = (m.status == "synced" and L.HUB_STATE_SYNCED)
                or (m.status == "combat" and L.HUB_STATE_COMBAT)
                or (m.status == "pending" and L.HUB_STATE_PENDING)
                or (m.status == "err" and L.HUB_STATE_ERR)
                or L.HUB_STATE_UNKNOWN
            row.sub:SetText(addonText .. " · " .. stateText)
            row.act1:Hide()
            row.act2:Hide()
            row:Show()
            self.rowData[idx] = {}
        end

        local Q = ns.Queston:Get()
        local focusedID = Q and type(Q.GetFocusedQuestID) == "function" and Q:GetFocusedQuestID() or nil
        if type(focusedID) == "number" and focusedID > 0 and ns.HoldUp then
            local hu = ns.HoldUp:GetQuestHoldUp(focusedID)
            if hu then
                idx = idx + 1
                local row = EnsureRow(self, idx)
                T:SetDotState(row.dot, hu.allReady and "emerald" or "amber")
                row.title:SetText(L.HUB_STATUS_HEADER_HOLDUP .. ": " .. hu.title)
                if hu.allReady then
                    row.sub:SetText(string.format(L.HOLDUP_ALL_READY, hu.title))
                elseif #hu.waitingOn > 0 then
                    local parts = {}
                    for _, w in ipairs(hu.waitingOn) do
                        parts[#parts + 1] = w.countsText and (w.name .. " (" .. w.countsText .. ")") or w.name
                    end
                    row.sub:SetText("Waiting on: " .. table.concat(parts, ", "))
                else
                    row.sub:SetText(L.HOLDUP_READY_SHORT)
                end
                row.act1:Hide()
                row.act2:Hide()
                row:Show()
                self.rowData[idx] = {}
            end
        end
    end

    if self.selectedRow > #self.rowData then
        self.selectedRow = math.max(1, #self.rowData)
    end
    f.content:SetHeight(math.max(120, #self.rowData * (ROW_H + 4)))
    self:UpdateRowSelection()
end

function PartyHub:RefreshIfShown()
    if self.frame and self.frame:IsShown() then
        self:Refresh()
    end
end

function PartyHub:Show()
    local f = self.frame or CreateShell(self)
    f:Show()
end

function PartyHub:Hide()
    if self.frame then
        self.frame:Hide()
    end
end

function PartyHub:Toggle()
    if self.frame and self.frame:IsShown() then
        self:Hide()
    else
        self:Show()
    end
end
