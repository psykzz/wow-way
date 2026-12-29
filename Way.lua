-- Way: a minimal /way command that drops a world/minimap waypoint pin,
-- using the same UiMapPoint / C_Map user-waypoint API that powers retail's
-- built-in map-pin feature. Only registers /way if no other addon
-- (e.g. TomTom) has already claimed that slash command.

local PREFIX = "|cff33ff99Way|r: "

-- Scan every existing SLASH_* global to see if something already owns /way.
local function IsSlashTaken(token)
    token = token:upper()
    for key, value in pairs(_G) do
        if type(key) == "string" and key:match("^SLASH_") and type(value) == "string" and value:upper() == token then
            return true
        end
    end
    return false
end

local function GetCurrentMapID()
    return C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
end

local function MakeMapPoint(mapID, x, y)
    if UiMapPoint and UiMapPoint.CreateFromCoordinates then
        return UiMapPoint.CreateFromCoordinates(mapID, x, y)
    end
    -- Fallback: build the raw table shape C_Map.SetUserWaypoint expects.
    return { uiMapID = mapID, position = { x = x, y = y } }
end

local function ParseCoords(msg)
    -- Accept "45.2,67.8" or "45.2 67.8"
    local x, y = msg:match("^(%d+%.?%d*)%s*,%s*(%d+%.?%d*)$")
    if not x then
        x, y = msg:match("^(%d+%.?%d*)%s+(%d+%.?%d*)$")
    end
    if not x or not y then
        return nil
    end
    x, y = tonumber(x), tonumber(y)
    if not x or not y then
        return nil
    end
    -- Accept either 0-1 fractions or 0-100 percentages.
    if x > 1 then x = x / 100 end
    if y > 1 then y = y / 100 end
    return x, y
end

local function NormalizeName(name)
    return name and name:lower():gsub("%s+", " ") or ""
end

local function FindMapByName(zoneName)
    if not C_Map or not C_Map.GetMapInfo then
        return nil
    end

    zoneName = strtrim(zoneName):gsub("%s+", " ")
    local target = NormalizeName(zoneName)
    if target == "" then
        return nil
    end

    local maps = {}
    local seedIDs = {}
    local currentMapID = GetCurrentMapID()

    local function AddSeed(mapID)
        if mapID and not seedIDs[mapID] then
            seedIDs[mapID] = true
            maps[#maps + 1] = mapID
        end
    end

    AddSeed(currentMapID)

    local mapID = currentMapID
    while mapID do
        local info = C_Map.GetMapInfo(mapID)
        if not info then
            break
        end
        mapID = info.parentMapID
        AddSeed(mapID)
    end

    for i = 1, #maps do
        local mapID = maps[i]
        if C_Map.GetMapChildrenInfo then
            local children = C_Map.GetMapChildrenInfo(mapID, nil, true) or {}
            for _, child in ipairs(children) do
                AddSeed(child.mapID)
            end
        end
    end

    local matches = {}
    for i = 1, #maps do
        local mapID = maps[i]
        local info = C_Map.GetMapInfo(mapID)
        if info and NormalizeName(info.name) == target then
            matches[#matches + 1] = mapID
        end
    end

    if #matches == 1 then
        return matches[1]
    end
    return nil, #matches
end

local function ParseZoneCoords(msg)
    local numericID, coords = msg:match("^(%d+)%s+(.+)$")
    if numericID then
        local x, y = ParseCoords(coords)
        if x then
            local mapID = tonumber(numericID)
            if C_Map and C_Map.GetMapInfo then
                local info = C_Map.GetMapInfo(mapID)
                if not info then
                    print(PREFIX .. "could not find map ID " .. numericID .. ".")
                    return nil
                end
            end
            return mapID, x, y
        end
    end

    local zoneName, xText, yText = msg:match("^(.-)%s+(%d+%.?%d*)%s*,%s*(%d+%.?%d*)$")
    if not zoneName then
        zoneName, xText, yText = msg:match("^(.-)%s+(%d+%.?%d*)%s+(%d+%.?%d*)$")
    end
    if not zoneName then
        return nil
    end

    zoneName = strtrim(zoneName)
    if zoneName == "" then
        return nil
    end

    local mapID, matchCount = FindMapByName(zoneName)
    if not mapID then
        if matchCount and matchCount > 1 then
            print(PREFIX .. "multiple zones match \"" .. zoneName .. "\".")
        else
            print(PREFIX .. "could not find a zone named \"" .. zoneName .. "\".")
        end
        return nil
    end

    local x, y = tonumber(xText), tonumber(yText)
    if x > 1 then x = x / 100 end
    if y > 1 then y = y / 100 end
    return mapID, x, y
end

local function HandleWay(msg)
    msg = strtrim(msg or "")

    if msg == "" or msg:lower() == "clear" or msg:lower() == "off" then
        if C_Map and C_Map.ClearUserWaypoint then
            C_Map.ClearUserWaypoint()
            print(PREFIX .. "waypoint cleared.")
        end
        return
    end

    local mapID
    local x, y = ParseCoords(msg)
    if not x then
        mapID, x, y = ParseZoneCoords(msg)
        if not mapID then
            if not msg:match("%d+%.?%d*%s*,?%s*%d+%.?%d*$") then
                print(PREFIX .. "usage: /way x,y  or /way zone x,y")
            end
            return
        end
    end

    if not C_Map or not C_Map.SetUserWaypoint then
        print(PREFIX .. "this client does not support map waypoint pins.")
        return
    end

    if not mapID then
        mapID = GetCurrentMapID()
        if not mapID then
            print(PREFIX .. "could not determine your current map.")
            return
        end
    end

    local point = MakeMapPoint(mapID, x, y)
    C_Map.SetUserWaypoint(point)

    if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
        C_SuperTrack.SetSuperTrackedUserWaypoint(true)
    end

    print(PREFIX .. string.format("waypoint set at %.1f, %.1f", x * 100, y * 100))
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_LOGIN")
frame:SetScript("OnEvent", function()
    -- Wait until PLAYER_LOGIN so every other addon has had a chance to
    -- register its own /way (or equivalent) slash command first.
    if IsSlashTaken("/WAY") then
        return
    end
    SLASH_WAY1 = "/way"
    SlashCmdList["WAY"] = HandleWay
end)
