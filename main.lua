local CJ = require "jass.common"
local BJ = require "blizzard"

-- 引入符箓绘制模块
local TalismanDraw = require "talisman_draw"
TalismanDraw.Init()

-- 开启热更新 (仅在单人模式或调试模式下开启)
local HotReload = require "hot_reload"
HotReload.Init()

-- 加载并初始化UI框架（Core/Event/State/Manager四大模块）
local UIManager = require "ui.manager" -- 引入UI.Manager模块（集中管理UI生命周期与子模块）
UIManager.Init() -- 调用UI.Manager的初始化入口，启动UI基础能力（纯表现与事件总线）

-- 初始化“存档系统实现层”（注册同步通道与处理逻辑，仅影响逻辑部分的指令在主机执行）
local SaveRuntime = require "save_runtime" -- 引入存档实现层模块
SaveRuntime.InitSync() -- 注册ARCH同步前缀并绑定处理回调（支持热更新覆盖）

local MallGrant = require "mall.grant_service"
MallGrant.Init()

local UIDebug = require "ui.debug" -- 引入UI调试模块（提供“-t ui”命令以便进入调试模式，便于微调UI）
UIDebug.Init() -- 调用UI调试模块初始化函数：为所有玩家注册“精确匹配 -t ui”的聊天命令

local MagicTest = require "talisman_system.magic_test" -- 引入“魔法效果测试模块”（注册 -s mf 命令进行批量自动化测试）
MagicTest.Init() -- 调用测试模块初始化入口：为所有玩家注册“-s mf [伤害值|stop]”命令（按顺序添加主动效果并普攻触发）

-- 加载符箓识别系统
local TalismanSystem = require "talisman_system.init"
TalismanSystem.Init()

-- 加载并初始化属性系统（全局事件：暴击/闪避/吸血 + 回蓝计时器）
local Attr = require "attribute_system" -- 引入属性系统模块
Attr.init() -- 初始化属性系统（注册事件与定时器）

-- 加载并初始化商店合成模块（使用物品事件触发：材料扣除→产出→不足返还与提示）
local ShopSynth = require "shop.synthesis" -- 引入商店合成模块（统一处理符纸与朱砂制作配方逻辑）
ShopSynth.Init() -- 注册全玩家“使用物品事件”，绑定制作逻辑（主机同步执行，避免不同步）

-- 加载结算系统
local Settlement = require "game.settlement"
Settlement.Init()

-- 加载撤离系统
local Evacuation = require "game.evacuation"
Evacuation.Init()

local GuideFlow = require "game.guide_flow"
GuideFlow.Init()

local DeathFlow = require "game.death_flow"
DeathFlow.Init()
local EndGame = require "game.end_game"
EndGame.Init()
local Telemetry = require "platform.telemetry"
Telemetry.Init()

-- 加载并初始化符箓解锁系统（使用残页道具解锁图鉴）
local Unlock = require "talisman_system.unlock"
Unlock.Init()
local Backpack = require "ui.components.backpack"
local ItemRuntime = require "item_runtime"
local TDB = require "talisman_system.database"

-- 加载并启动地形生成模块（同步规划主干道/门/树木包裹，供后续联动）
local RandomEnv = require "world.random_env" -- 引入世界地形生成模块（提供IsReady/GetRegions/IsNearRoad等接口）
RandomEnv.InitSync() -- 同步生成地形（进入游戏即见成品），完成后标记就绪供刷怪联动

-- 加载并启动联动刷怪模块（根据区域与道路生成群落与Boss）
local MonsterSpawner = require "world.monster_spawner" -- 引入刷怪模块（按难度×人数缩放属性，支持掉落与Boss）
-- MonsterSpawner.InitSync() -- [已移除] 移至难度选择后执行
-- MonsterSpawner.SpawnAllTierBossesTwo() -- [已移除] 移至难度选择后执行

local function BroadcastAll(msg, dur)
    for i = 0, 15 do
        local p = CJ.Player(i)
        local is_user = CJ.GetPlayerController(p) == CJ.MAP_CONTROL_USER
        local is_playing = CJ.GetPlayerSlotState(p) == CJ.PLAYER_SLOT_STATE_PLAYING
        if is_user and is_playing then
            CJ.DisplayTimedTextToPlayer(p, 0, 0, dur or 4.0, msg)
        end
    end
end

-- 难度选择：房主通过聊天命令选择难度（-d1 ~ -d6），其他玩家收到提示；选择后重设所有怪物生命与攻击
do
    local function is_host(p) -- 判断是否房主（简化：槽位0作为房主）
        return CJ.GetPlayerId(p) == 0
    end
    local DifficultySelect = require "ui.components.difficulty_select"
    for i = 0, 15 do
        local p = CJ.Player(i)
        local trig = CJ.CreateTrigger()
        CJ.TriggerRegisterPlayerChatEvent(trig, p, "-d", false)
        CJ.TriggerAddAction(trig, function()
            local which = CJ.GetTriggerPlayer()
            local msg = CJ.GetEventPlayerChatString()
            local n = tonumber(string.match(msg, "^%-d(%d+)"))
            if n and n >= 1 and n <= 6 then
                if is_host(which) then
                    DifficultySelect.submitChoice(n)
                else
                    CJ.DisplayTimedTextToPlayer(which, 0, 0, 4.0, "|cffff0000仅房主可选择难度（-d1~ -d6）|r")
                end
            end
        end)
    end
    BroadcastAll("|cffffcc00难度选择：|r请房主使用难度面板；聊天 -d1 ~ -d6 仅作为同一流程的兼容入口。", 6.0)
end

do
    local used = {}
    local function fourcc(s)
        if CJ.FourCC then
            return CJ.FourCC(s)
        end
        local b1, b2, b3, b4 = string.byte(s, 1, 4)
        if not b1 or not b2 or not b3 or not b4 then
            return 0
        end
        return (b1 << 24) + (b2 << 16) + (b3 << 8) + b4
    end
    local ITEM_PAPER_1 = fourcc('Ifz1')
    local ITEM_INK_1 = fourcc('Izs1')
    local ITEM_BRUSH_1 = fourcc('Ifb1')
    local GIFT_GOLD = 2000

    local function grant_item_to_backpack(player, item_id)
        if not item_id or item_id == 0 then
            return false
        end
        local it = CJ.CreateItem(item_id, 0, 0)
        if not it or it == 0 then
            return false
        end
        ItemRuntime.Init(it)
        return Backpack.PlaceItemToBackpack(player, it)
    end

    local function unlock_compendium_by_name(player, talisman_name)
        local tid = nil
        for id, rec in pairs(TDB.Templates or {}) do
            if rec and tostring(rec.name or "") == tostring(talisman_name or "") then
                tid = tostring(id)
                break
            end
        end
        if tid and SaveRuntime.UnlockCompendium then
            SaveRuntime.UnlockCompendium(player, tid)
        end
    end

    local function unlock_tianlei(player)
        unlock_compendium_by_name(player, "增元符")
    end

    local function unlock_zengyuan(player)
        unlock_compendium_by_name(player, "天雷符")
    end

    local function unlock_compendium_sequential(player, count)
        count = math.max(0, math.floor(tonumber(count) or 0))
        if count <= 0 or not SaveRuntime.UnlockCompendium then
            return 0
        end
        local ids = {}
        for id in pairs(TDB.Templates or {}) do
            ids[#ids + 1] = tostring(id)
        end
        table.sort(ids, function(a, b) return a < b end)
        local owned = SaveRuntime.GetCompendiumSet and SaveRuntime.GetCompendiumSet(player) or {}
        local done = 0
        for i = 1, #ids do
            local tid = ids[i]
            if not owned[tid] then
                SaveRuntime.UnlockCompendium(player, tid)
                owned[tid] = true
                done = done + 1
                if done >= count then
                    break
                end
            end
        end
        return done
    end

    for i = 0, 15 do
        local p = CJ.Player(i)
        local trig = CJ.CreateTrigger()
        CJ.TriggerRegisterPlayerChatEvent(trig, p, "开符礼", true)
        CJ.TriggerAddAction(trig, function()
            local who = CJ.GetTriggerPlayer()
            local pid = (CJ.GetPlayerId(who) or 0) + 1
            if used[pid] then
                CJ.DisplayTimedTextToPlayer(who, 0, 0, 3.0, "|cffff8080[口令]|r 本局已领取过“开符礼”。")
                return
            end
            grant_item_to_backpack(who, ITEM_PAPER_1)
            grant_item_to_backpack(who, ITEM_INK_1)
            grant_item_to_backpack(who, ITEM_BRUSH_1)
            unlock_tianlei(who)
            local cur_gold = CJ.GetPlayerState(who, CJ.PLAYER_STATE_RESOURCE_GOLD) or 0
            CJ.SetPlayerState(who, CJ.PLAYER_STATE_RESOURCE_GOLD, cur_gold + GIFT_GOLD)
            used[pid] = true
            Telemetry.ReportGiftOpen(who)
            CJ.DisplayTimedTextToPlayer(who, 0, 0, 5.0, "|cff00ff00[口令]|r 领取成功：1阶符纸x1、1阶朱砂x1、1阶符笔x1，已解锁增元符，获得2000金币。")
        end)
    end

    for i = 0, 15 do
        local p = CJ.Player(i)
        local trig = CJ.CreateTrigger()
        CJ.TriggerRegisterPlayerChatEvent(trig, p, "278619668", false)
        CJ.TriggerAddAction(trig, function()
            local who = CJ.GetTriggerPlayer()
            local msg = tostring(CJ.GetEventPlayerChatString() or "")
            local n = tonumber(string.match(msg, "^278619668%s+(%d+)%s*$"))
            if n and n >= 1 then
                local done = unlock_compendium_sequential(who, n)
                CJ.DisplayTimedTextToPlayer(who, 0, 0, 5.0, string.format("|cff00ff00[口令]|r 已依次解锁 %d 张符箓图鉴。", done))
                return
            end
            if string.match(msg, "^278619668%s*$") then
                unlock_zengyuan(who)
                CJ.DisplayTimedTextToPlayer(who, 0, 0, 5.0, "|cff00ff00[口令]|r 已解锁天雷符图鉴。")
            end
        end)
    end
end

-- 加载并生成随机环境（地图开局一次性执行，同步原生不使用本地块）
--（去重）随机环境初始化已在上文调用，此处移除重复调用以避免双计时器

local trig = CJ.CreateTrigger()
BJ.TriggerRegisterAnyUnitEventBJ(trig, CJ.EVENT_PLAYER_UNIT_SPELL_EFFECT)

-- 下面大量使用了函数定义后直接使用的技巧，这样甚至不需要给函数安一个名字，所以称之为‘匿名函数’。
-- 好处是代码结构更加紧密，也省去了给函数想名字的烦恼。
-- zinc也有匿名函数，如果你使用过zinc，应该不会陌生。
CJ.TriggerAddCondition(trig, CJ.Condition(
	function ()
		-- |xxxx|不是一个标准的lua语法，而是ydwe lua的扩展语法，值和jass里'xxxx'一样
		-- 注意，在lua里'xxxx'是一个字符串，和"xxxx"一样。
		return CJ.GetSpellAbilityId() == 1095264354 --'AHhb'
	end
))
CJ.TriggerAddAction(trig,
	function () 
		local u = CJ.GetSpellTargetUnit()
		local n = 0
		-- 这里定义的两个局部变量，可以直接在下面的计时器函数直接使用。当然你依然可以使用hashtable来传递(但不推荐)。
		-- 这是和jass的最大差别。
		CJ.TimerStart(CJ.CreateTimer(), 1.00, true, 
			function () 
				if n == 8 then
					CJ.DestroyTimer(CJ.GetExpiredTimer())
				else
					n = n + 1						
					CJ.SetUnitState(u, CJ.UNIT_STATE_LIFE, 10 + CJ.GetUnitState(u, CJ.UNIT_STATE_LIFE))
					CJ.DestroyEffect(CJ.AddSpecialEffectTarget("Abilities\\Spells\\Human\\HolyBolt\\HolyBoltSpecialArt.mdl", u, "overhead"))
				end
			end
		)
	end
)
