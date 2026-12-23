std = "lua51"
self = false
max_line_length = false

ignore = {
    "212/_.*",
    "212/self",
    "432/self",
}

exclude_files = {
    ".release/**",
    "node_modules/**",
}

globals = {
    "QuestonPartySyncDB",
    "SLASH_QUESTONPARTYSYNC1",
    "SLASH_QUESTONPARTYSYNC2",
    "SlashCmdList",
    "QuestonPartySync_OnAddonCompartmentClick",
    "QuestonPartySync_RunBinding",
    "BINDING_HEADER_QUESTONPARTYSYNC",
    "BINDING_NAME_QUESTONPARTYSYNC_SYNC",
    "BINDING_NAME_QUESTONPARTYSYNC_HUB",
    "BINDING_NAME_QUESTONPARTYSYNC_MENU",
    "BINDING_NAME_QUESTONPARTYSYNC_SHARE_PLAN",
    "BINDING_NAME_QUESTONPARTYSYNC_SHARE_WAYPOINT",
}

read_globals = {
    "AddonCompartmentFrame",
    "BackdropTemplateMixin",
    "C_AddOns",
    "C_ChatInfo",
    "C_Map",
    "C_QuestLog",
    "C_SuperTrack",
    "C_Timer",
    "C_XMLUtil",
    "CreateFrame",
    "DEFAULT_CHAT_FRAME",
    "DialogBorderTranslucentTemplate",
    "GameTooltip",
    "GetCursorPosition",
    "GetNormalizedRealmName",
    "GetNumGroupMembers",
    "GetQuestLogIndexByID",
    "GetTime",
    "InCombatLockdown",
    "IsInGroup",
    "IsInRaid",
    "IsShiftKeyDown",
    "LE_PARTY_CATEGORY_HOME",
    "LE_PARTY_CATEGORY_INSTANCE",
    "MenuUtil",
    "Minimap",
    "PlaySound",
    "QuestLogPushQuest",
    "QuestonForever",
    "RAID_CLASS_COLORS",
    "SOUNDKIT",
    "SelectQuestLogEntry",
    "Settings",
    "UIParent",
    "UISpecialFrames",
    "UiMapPoint",
    "UnitClass",
    "UnitExists",
    "UnitFullName",
    "UnitIsGroupLeader",
    "UnitName",
    "bit",
    "date",
    "format",
    "hooksecurefunc",
    "strsplit",
    "strtrim",
    "time",
    "tinsert",
    "tremove",
    "wipe",
}

files["tests/**/*.lua"] = {
    std = "lua51",
}
