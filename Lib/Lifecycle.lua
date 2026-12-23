local _, ns = ...

-- On-demand activation & solo dormancy manager.
-- Keeps event listeners, tracker decorators, and background handlers asleep while solo.
local Lifecycle = {}
ns.Lifecycle = Lifecycle

Lifecycle.active = false
Lifecycle.testHold = false
Lifecycle.hubOpen = false
Lifecycle.modules = {}
Lifecycle.order = {}

function Lifecycle:RegisterModule(name, hooks)
    if type(name) ~= "string" or type(hooks) ~= "table" then
        return
    end
    if not self.modules[name] then
        self.order[#self.order + 1] = name
    end
    self.modules[name] = hooks
    if self.active and type(hooks.OnWake) == "function" then
        pcall(hooks.OnWake, hooks)
    end
end

function Lifecycle:ShouldBeActive()
    if not (ns.db and ns.db.enabled ~= false) then
        return false
    end
    if self.testHold or self.hubOpen then
        return true
    end
    return ns.Party ~= nil and ns.Party:IsInParty() == true
end

function Lifecycle:Evaluate(reason)
    local want = self:ShouldBeActive()
    if want == self.active then
        return self.active
    end
    self.active = want
    if ns.Log then
        ns.Log:Debug("LIFE", string.format("State -> %s (%s)", want and "AWAKE" or "DORMANT", tostring(reason or "")))
    end

    for i = 1, #self.order do
        local mod = self.modules[self.order[i]]
        if mod then
            if want and type(mod.OnWake) == "function" then
                pcall(mod.OnWake, mod, reason)
            elseif not want and type(mod.OnSleep) == "function" then
                pcall(mod.OnSleep, mod, reason)
            end
        end
    end

    if ns.Minimap and type(ns.Minimap.UpdateVisibility) == "function" then
        ns.Minimap:UpdateVisibility()
    end
    if ns.QuestonHook and type(ns.QuestonHook.Refresh) == "function" then
        ns.QuestonHook:Refresh()
    end
    return self.active
end

function Lifecycle:SetTestHold(on)
    self.testHold = on == true
    return self:Evaluate(on and "test_start" or "test_end")
end

function Lifecycle:SetHubOpen(open)
    self.hubOpen = open == true
    return self:Evaluate(open and "hub_open" or "hub_close")
end

function Lifecycle:IsActive()
    return self.active == true
end

function Lifecycle:Initialize()
    if self.frame then
        return
    end
    local f = CreateFrame("Frame")
    self.frame = f
    f:RegisterEvent("GROUP_ROSTER_UPDATE")
    f:RegisterEvent("PLAYER_ENTERING_WORLD")
    f:SetScript("OnEvent", function(_, event)
        Lifecycle:Evaluate(event)
    end)
    self:Evaluate("init")
end
