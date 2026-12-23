local _, ns = ...

-- Defers protected/plan actions when InCombatLockdown() and flushes on PLAYER_REGEN_ENABLED.
local CombatQueue = {}
ns.CombatQueue = CombatQueue

CombatQueue.queue = {}
CombatQueue.order = {}
CombatQueue.frame = nil

local function EnsureFrame(self)
    if self.frame then
        return self.frame
    end
    local f = CreateFrame("Frame")
    f:SetScript("OnEvent", function(_, event)
        if event == "PLAYER_REGEN_ENABLED" then
            f:UnregisterEvent("PLAYER_REGEN_ENABLED")
            if C_Timer and type(C_Timer.After) == "function" then
                C_Timer.After(0.2, function()
                    CombatQueue:Flush()
                end)
            else
                CombatQueue:Flush()
            end
        end
    end)
    self.frame = f
    return f
end

function CombatQueue:Enqueue(key, label, fn)
    if type(key) ~= "string" or type(fn) ~= "function" then
        return false
    end
    if not self.queue[key] then
        self.order[#self.order + 1] = key
    end
    self.queue[key] = {
        label = tostring(label or key),
        fn = fn,
    }
    EnsureFrame(self):RegisterEvent("PLAYER_REGEN_ENABLED")
    ns.Log:Debug("COMBAT", "Queued action after combat: " .. tostring(label or key))
    return true
end

function CombatQueue:HasPending()
    return next(self.queue) ~= nil
end

function CombatQueue:PendingSummary()
    local labels = {}
    for _, key in ipairs(self.order) do
        local item = self.queue[key]
        if item then
            labels[#labels + 1] = item.label
        end
    end
    return table.concat(labels, ", ")
end

function CombatQueue:Clear()
    self.queue = {}
    self.order = {}
    if self.frame then
        self.frame:UnregisterEvent("PLAYER_REGEN_ENABLED")
    end
end

function CombatQueue:Flush()
    if InCombatLockdown and InCombatLockdown() then
        EnsureFrame(self):RegisterEvent("PLAYER_REGEN_ENABLED")
        return
    end
    if not self:HasPending() then
        return
    end

    local items = {}
    for _, key in ipairs(self.order) do
        if self.queue[key] then
            items[#items + 1] = self.queue[key]
        end
    end
    self:Clear()

    ns.Log:Info(ns.L.CHAT_COMBAT_FLUSH, true)
    for _, item in ipairs(items) do
        local ok, err = pcall(item.fn)
        if not ok then
            ns.Log:Debug("COMBAT", "Flush error (" .. item.label .. "): " .. tostring(err))
        end
    end
end
