local _, ns = ...

local Log = {}
ns.Log = Log

local function Emit(text)
    if DEFAULT_CHAT_FRAME and type(DEFAULT_CHAT_FRAME.AddMessage) == "function" then
        DEFAULT_CHAT_FRAME:AddMessage(text)
    else
        print(text)
    end
end

function Log:Info(msg, isRoutine)
    if isRoutine and ns.db and ns.db.showChatMessages == false then
        return
    end
    local prefix = (ns.L and ns.L.CHAT_PREFIX) or "|cff33ff99[QPS]|r "
    Emit(prefix .. tostring(msg or ""))
end

function Log:Warn(msg)
    local prefix = (ns.L and ns.L.CHAT_WARN_PREFIX) or "|cffffaa33[QPS]|r "
    Emit(prefix .. tostring(msg or ""))
end

function Log:Debug(tag, msg)
    if not (ns.db and ns.db.debug == true) then
        return
    end
    Emit(string.format("|cff88ccff[QPS:%s]|r %s", tostring(tag or "DBG"), tostring(msg or "")))
end
