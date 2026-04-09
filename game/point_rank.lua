local SaveRuntime = require "save_runtime"

local japi = nil
pcall(function()
    japi = require "jass.japi"
end)

local M = {}

local CUSTOM_RANK_ID = 1

function M.GetRankId()
    return CUSTOM_RANK_ID
end

function M.GetPlayerRank(player)
    if japi and japi.DzAPI_Map_CustomRank then
        local v = japi.DzAPI_Map_CustomRank(player, CUSTOM_RANK_ID) or 0
        return math.max(0, math.floor(v))
    end
    return 0
end

function M.GetTopN(n)
    local res = {}
    if not japi then
        return res
    end
    local topn = math.max(1, math.floor(tonumber(n) or 10))
    for i = 1, topn do
        local name = ""
        local value = 0
        if japi.DzAPI_Map_CustomRankPlayerName then
            name = tostring(japi.DzAPI_Map_CustomRankPlayerName(CUSTOM_RANK_ID, i) or "")
        end
        if japi.DzAPI_Map_CustomRankValue then
            value = math.max(0, math.floor(japi.DzAPI_Map_CustomRankValue(CUSTOM_RANK_ID, i) or 0))
        end
        res[#res + 1] = { rank = i, name = name, value = value }
    end
    return res
end

function M.ReportGain(player, gained_points)
    local add = math.max(0, math.floor(tonumber(gained_points) or 0))
    local total = SaveRuntime.GetPoints(player)
    if add > 0 then
        total = SaveRuntime.AddPoints(player, add)
    end
    local rank = M.GetPlayerRank(player)
    return total, rank
end

return M
