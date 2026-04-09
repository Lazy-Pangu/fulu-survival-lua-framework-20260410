local CJ = require "jass.common"
local japi = require "jass.japi"

local M = {}

local function is_user_playing(p)
    return CJ.GetPlayerController(p) == CJ.MAP_CONTROL_USER and CJ.GetPlayerSlotState(p) == CJ.PLAYER_SLOT_STATE_PLAYING
end

local function broadcast(msg, dur)
    for i = 0, 15 do
        local p = CJ.Player(i)
        if is_user_playing(p) then
            CJ.DisplayTimedTextToPlayer(p, 0, 0, dur or 4.0, msg)
        end
    end
end

local function yellow_tip(p, msg)
    if japi and japi.DzSimpleMessageFrameAddMessage and japi.DzFrameGetWorldFrameMessage and japi.DzGetColor then
        japi.DzSimpleMessageFrameAddMessage(japi.DzFrameGetWorldFrameMessage(), msg, japi.DzGetColor(255, 255, 220, 0), 6.0, false)
        return
    end
    CJ.DisplayTimedTextToPlayer(p, 0, 0, 6.0, msg)
end

local function create_quests_once()
    if _G.__GUIDE_QUEST_CREATED then
        return
    end
    _G.__GUIDE_QUEST_CREATED = true
    local q1 = CJ.CreateQuest()
    CJ.QuestSetTitle(q1, "【主线】守住符箓阵地")
    CJ.QuestSetDescription(q1, "妖潮已经侵入灵脉核心，先稳住战线并完成发育。击杀怪物、收集材料、强化符箓，撑到撤离阶段。")
    CJ.QuestSetIconPath(q1, "ReplaceableTextures\\CommandButtons\\BTNTome.blp")
    CJ.QuestSetRequired(q1, true)
    CJ.QuestSetDiscovered(q1, true)
    CJ.QuestSetEnabled(q1, true)

    local q2 = CJ.CreateQuest()
    CJ.QuestSetTitle(q2, "【主线】打造你的符箓体系")
    CJ.QuestSetDescription(q2, "通过绘符台制作并优化符箓，利用符纸、朱砂、符笔提升完美度与词条，形成稳定输出与生存能力。")
    CJ.QuestSetIconPath(q2, "ReplaceableTextures\\CommandButtons\\BTNRunedBracers.blp")
    CJ.QuestSetRequired(q2, true)
    CJ.QuestSetDiscovered(q2, true)
    CJ.QuestSetEnabled(q2, true)

    local q3 = CJ.CreateQuest()
    CJ.QuestSetTitle(q3, "【终局】完成撤离")
    CJ.QuestSetDescription(q3, "倒计时结束后开启撤离，按提示前往撤离点并成功离场，结算灵石收益。")
    CJ.QuestSetIconPath(q3, "ReplaceableTextures\\CommandButtons\\BTNBootsOfSpeed.blp")
    CJ.QuestSetRequired(q3, true)
    CJ.QuestSetDiscovered(q3, true)
    CJ.QuestSetEnabled(q3, true)

    if CJ.FlashQuestDialogButton then
        CJ.FlashQuestDialogButton()
    end
end

function M.Init()
    if _G.__GUIDE_STORY_STARTED then
        return
    end
    _G.__GUIDE_STORY_STARTED = true
    broadcast("|cff99ccff【剧情】你们已抵达“玄渊秘境”，这里妖兽横行、机缘与凶险并存。|r", 8.0)
end

function M.OnHeroSelected(player)
    create_quests_once()
    CJ.DisplayTimedTextToPlayer(player, 0, 0, 8.0, "|cff99ccff【剧情】你是前来狩猎妖兽的修仙者，需要在秘境中收集材料并强化符箓。|r")
    CJ.DisplayTimedTextToPlayer(player, 0, 0, 8.0, "|cff99ccff【剧情】传送门正在蓄能，必须等待接应点出现后才能撤离。|r")
    CJ.DisplayTimedTextToPlayer(player, 0, 0, 8.0, "|cffffff80【目标】中途死亡将判定失败，请谨慎推进并管理复活资源。|r")
    yellow_tip(player, "|cffffcc00[F9任务]|r 任务系统已开启，按F9可查看当前主线目标。")
end

return M
