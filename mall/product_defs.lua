local CJ = require "jass.common"

local M = {}

local function fourcc(s)
    if CJ.FourCC then
        return CJ.FourCC(s)
    end
    local b1, b2, b3, b4 = string.byte(s, 1, 4)
    return (b1 << 24) + (b2 << 16) + (b3 << 8) + b4
end

local function make_detail(lines, grant_mode, duration)
    local out = { "【商品详情】" }
    for i = 1, #(lines or {}) do
        out[#out + 1] = tostring(lines[i])
    end
    if grant_mode == "duration" then
        if duration == "1d" then
            out[#out + 1] = "【生效方式】购买后1天内每局自动激活"
        elseif duration == "7d" then
            out[#out + 1] = "【生效方式】购买后7天内每局自动激活"
        else
            out[#out + 1] = "【生效方式】永久拥有，每局自动激活"
        end
    elseif grant_mode == "count" then
        out[#out + 1] = "【领取方式】开局或实时购入时自动领取并扣除平台库存"
    elseif grant_mode == "round" then
        out[#out + 1] = "【生效方式】每局自动消耗1次剩余局数并立即生效"
    end
    return table.concat(out, "\n")
end

local function product(def)
    local key = tostring(def.key or "")
    local icon = def.icon
    if key ~= "" then
        icon = "scdj\\" .. key .. ".tga"
    end
    return {
        key = def.key,
        name = def.name,
        icon = icon,
        detail = make_detail(def.lines, def.grant_mode, def.duration),
        effects = def.effects or {},
        price = def.price,
        tier = def.tier,
        grant_mode = def.grant_mode,
        duration = def.duration,
        show_count = def.grant_mode == "count" or def.grant_mode == "round",
    }
end

local function grant_item(token, count)
    return { type = "grant_item", item_type_id = fourcc(token), count = count or 1 }
end

local function grant_random_talisman(min_tier, max_tier, count)
    return { type = "grant_random_talisman", min_tier = min_tier, max_tier = max_tier, count = count or 1 }
end

local function grant_save_item(save_item_id, count)
    return { type = "grant_save_item", save_item_id = save_item_id, count = count or 1 }
end

local function grant_gold(count)
    return { type = "grant_gold", value = count or 0 }
end

M.SAVE_ITEM_IDS = {
    revive_coin = 900101,
    talisman_box = 900102,
}

M.PLATFORM_KEYS = {
    -- 1元 (残)
    MANA_T1 = "MALL000001",
    CRIT_T1 = "MALL000002",
    REVIVE_T1 = "MALL000003",
    -- 6元 (凡)
    HP_T2 = "MALL000004",
    CRIT_T2 = "MALL000005",
    CD_T2 = "MALL000006",
    FINAL_T2 = "MALL000007",
    MANA_T2 = "MALL000008",
    STONE_T2 = "MALL000009",
    -- 18元 (灵)
    HP_T3 = "MALL000010",
    CRIT_T3 = "MALL000011",
    CD_T3 = "MALL000012",
    FINAL_T3 = "MALL000013",
    MANA_T3 = "MALL000014",
    STONE_T3 = "MALL000015",
    REVIVE_T3 = "MALL000016",
    -- 38元 (玄)
    HP_T4 = "MALL000017",
    CRIT_T4 = "MALL000018",
    CD_T4 = "MALL000019",
    FINAL_T4 = "MALL000020",
    MANA_T4 = "MALL000021",
    STONE_T4 = "MALL000022",
    -- 88元 (地)
    HP_T5 = "MALL000023",
    CRIT_T5 = "MALL000024",
    CD_T5 = "MALL000025",
    FINAL_T5 = "MALL000026",
    MANA_T5 = "MALL000027",
    STONE_T5 = "MALL000028",
    BOX_T5 = "MALL000029",
    -- 168元 (仙)
    HP_T6 = "MALL000030",
    CRIT_T6 = "MALL000031",
    CD_T6 = "MALL000032",
    FINAL_T6 = "MALL000033",
    MANA_T6 = "MALL000034",
    STONE_T6 = "MALL000035",
    BOX_T6 = "MALL000036",
    STARTER_T1 = "MALL000037",
    SUPPLY_T1 = "MALL000038",
    INK_T1 = "MALL000039",
    PAPER_T1 = "MALL000040",
    TALISMAN_T1 = "MALL000041",
    COMPENDIUM_T3 = "MALL000042",
    SUPPLY_T2 = "MALL000043",
    INK_T2 = "MALL000044",
    PAPER_T2 = "MALL000045",
    TALISMAN_T2 = "MALL000046",
    SUPPLY_T3 = "MALL000047",
    INK_T3 = "MALL000048",
    PAPER_T3 = "MALL000049",
    TALISMAN_T3 = "MALL000050",
    SUPPLY_T4 = "MALL000051",
    INK_T4 = "MALL000052",
    PAPER_T4 = "MALL000053",
    TALISMAN_T4 = "MALL000054",
    SUPPLY_T5 = "MALL000055",
    INK_T5 = "MALL000056",
    PAPER_T5 = "MALL000057",
    TALISMAN_T5 = "MALL000058",
    SUPPLY_T6 = "MALL000059",
    INK_T6 = "MALL000060",
    PAPER_T6 = "MALL000061",
    TALISMAN_T6 = "MALL000062",
    -- 灵石礼包系列
    STONE_PACK_1 = "MALL000063",
    STONE_PACK_6 = "MALL000064",
    STONE_PACK_18 = "MALL000065",
    STONE_PACK_38 = "MALL000066",
    STONE_PACK_88 = "MALL000067",
    STONE_PACK_168 = "MALL000068",
    GOLD_PACK_10K = "MALL000069",
    GOLD_PACK_100K = "MALL000070",
    BRUSH_T1 = "MALL000071",
    BRUSH_T2 = "MALL000072",
    BRUSH_T3 = "MALL000073",
    BRUSH_T4 = "MALL000074",
    BRUSH_T5 = "MALL000075",
    BRUSH_T6 = "MALL000076",
}

M.PLATFORM_PRODUCTS = {
    -- ==================== 1元（残阶） ====================
    product {
        key = M.PLATFORM_KEYS.MANA_T1,
        name = "聚灵法阵·残",
        icon = "scdj\\mana_regen_stack.tag",
        price = 1, tier = 0, grant_mode = "duration", duration = "1d",
        lines = { "符箓每秒灵力回复 +1" },
        effects = { { type = "talisman_mana_regen", value = 1 } },
    },
    product {
        key = M.PLATFORM_KEYS.CRIT_T1,
        name = "破法真诀·残",
        icon = "scdj\\talisman_crit_stack.tag",
        price = 1, tier = 0, grant_mode = "duration", duration = "1d",
        lines = { "符箓暴击 +2%" },
        effects = { { type = "spell_crit_pct", value = 2 } },
    },
    product {
        key = M.PLATFORM_KEYS.REVIVE_T1,
        name = "回魂金币·残",
        icon = "scdj\\revive_coin_pack.tag",
        price = 1, tier = 0, grant_mode = "count",
        lines = { "复活币 +1", "死亡时可消耗1枚复活币原地复活" },
        effects = { grant_save_item(M.SAVE_ITEM_IDS.revive_coin, 1) },
    },

    -- ==================== 6元（凡阶） ====================
    product {
        key = M.PLATFORM_KEYS.HP_T2,
        name = "玄龟护符·凡",
        icon = "scdj\\hp_flat_stack.tag",
        price = 6, tier = 1, grant_mode = "duration", duration = "permanent",
        lines = { "最大生命 +300", "移动速度 +10" },
        effects = { { type = "max_life", value = 300 }, { type = "move_speed", value = 10 } },
    },
    product {
        key = M.PLATFORM_KEYS.CRIT_T2,
        name = "破法真诀·凡",
        icon = "scdj\\talisman_crit_stack.tag",
        price = 6, tier = 1, grant_mode = "duration", duration = "permanent",
        lines = { "符箓暴击 +3%" },
        effects = { { type = "spell_crit_pct", value = 3 } },
    },
    product {
        key = M.PLATFORM_KEYS.CD_T2,
        name = "太乙沙漏·凡",
        icon = "scdj\\talisman_cd_stack.tag",
        price = 6, tier = 1, grant_mode = "duration", duration = "permanent",
        lines = { "主动符箓冷却缩减 +4%" },
        effects = { { type = "active_cd_reduce_pct", value = 4 } },
    },
    product {
        key = M.PLATFORM_KEYS.FINAL_T2,
        name = "万法天书·凡",
        icon = "scdj\\reserved.tag",
        price = 6, tier = 1, grant_mode = "duration", duration = "permanent",
        lines = { "符箓最终效果 +5%" },
        effects = { { type = "talisman_final_pct", value = 5 } },
    },
    product {
        key = M.PLATFORM_KEYS.MANA_T2,
        name = "聚灵法阵·凡",
        icon = "scdj\\mana_regen_stack.tag",
        price = 6, tier = 1, grant_mode = "duration", duration = "permanent",
        lines = { "符箓每秒灵力回复 +2" },
        effects = { { type = "talisman_mana_regen", value = 2 } },
    },
    product {
        key = M.PLATFORM_KEYS.STONE_T2,
        name = "贪婪聚宝·凡",
        icon = "scdj\\kill_stone_flat.tag",
        price = 6, tier = 1, grant_mode = "duration", duration = "permanent",
        lines = { "击杀额外灵石 +1" },
        effects = { { type = "kill_stone_flat", value = 1 } },
    },

    -- ==================== 18元（灵阶） ====================
    product {
        key = M.PLATFORM_KEYS.HP_T3,
        name = "玄龟护符·灵",
        icon = "scdj\\hp_flat_stack.tag",
        price = 18, tier = 2, grant_mode = "duration", duration = "permanent",
        lines = { "最大生命 +800", "移动速度 +20" },
        effects = { { type = "max_life", value = 800 }, { type = "move_speed", value = 20 } },
    },
    product {
        key = M.PLATFORM_KEYS.CRIT_T3,
        name = "破法真诀·灵",
        icon = "scdj\\talisman_crit_stack.tag",
        price = 18, tier = 2, grant_mode = "duration", duration = "permanent",
        lines = { "符箓暴击 +6%" },
        effects = { { type = "spell_crit_pct", value = 6 } },
    },
    product {
        key = M.PLATFORM_KEYS.CD_T3,
        name = "太乙沙漏·灵",
        icon = "scdj\\talisman_cd_stack.tag",
        price = 18, tier = 2, grant_mode = "duration", duration = "permanent",
        lines = { "主动符箓冷却缩减 +8%" },
        effects = { { type = "active_cd_reduce_pct", value = 8 } },
    },
    product {
        key = M.PLATFORM_KEYS.FINAL_T3,
        name = "万法天书·灵",
        icon = "scdj\\reserved.tag",
        price = 18, tier = 2, grant_mode = "duration", duration = "permanent",
        lines = { "符箓最终效果 +12%" },
        effects = { { type = "talisman_final_pct", value = 12 } },
    },
    product {
        key = M.PLATFORM_KEYS.MANA_T3,
        name = "聚灵法阵·灵",
        icon = "scdj\\mana_regen_stack.tag",
        price = 18, tier = 2, grant_mode = "duration", duration = "permanent",
        lines = { "符箓每秒灵力回复 +4" },
        effects = { { type = "talisman_mana_regen", value = 4 } },
    },
    product {
        key = M.PLATFORM_KEYS.STONE_T3,
        name = "贪婪聚宝·灵",
        icon = "scdj\\kill_stone_flat.tag",
        price = 18, tier = 2, grant_mode = "duration", duration = "permanent",
        lines = { "击杀额外灵石 +2", "灵石结算增幅 +10%" },
        effects = { { type = "kill_stone_flat", value = 2 }, { type = "settlement_stone_pct", value = 10 } },
    },
    product {
        key = M.PLATFORM_KEYS.REVIVE_T3,
        name = "回魂钱袋·灵",
        icon = "scdj\\revive_coin_pack.tag",
        price = 18, tier = 2, grant_mode = "count",
        lines = { "复活币 +7", "死亡时可消耗1枚复活币原地复活" },
        effects = { grant_save_item(M.SAVE_ITEM_IDS.revive_coin, 7) },
    },

    -- ==================== 38元（玄阶） ====================
    product {
        key = M.PLATFORM_KEYS.HP_T4,
        name = "玄龟护符·玄",
        icon = "scdj\\hp_flat_stack.tag",
        price = 38, tier = 2, grant_mode = "duration", duration = "permanent",
        lines = { "最大生命 +2000", "移动速度 +40" },
        effects = { { type = "max_life", value = 2000 }, { type = "move_speed", value = 40 } },
    },
    product {
        key = M.PLATFORM_KEYS.CRIT_T4,
        name = "破法真诀·玄",
        icon = "scdj\\talisman_crit_stack.tag",
        price = 38, tier = 2, grant_mode = "duration", duration = "permanent",
        lines = { "符箓暴击 +12%" },
        effects = { { type = "spell_crit_pct", value = 12 } },
    },
    product {
        key = M.PLATFORM_KEYS.CD_T4,
        name = "太乙沙漏·玄",
        icon = "scdj\\talisman_cd_stack.tag",
        price = 38, tier = 2, grant_mode = "duration", duration = "permanent",
        lines = { "主动符箓冷却缩减 +15%" },
        effects = { { type = "active_cd_reduce_pct", value = 15 } },
    },
    product {
        key = M.PLATFORM_KEYS.FINAL_T4,
        name = "万法天书·玄",
        icon = "scdj\\reserved.tag",
        price = 38, tier = 2, grant_mode = "duration", duration = "permanent",
        lines = { "符箓最终效果 +25%" },
        effects = { { type = "talisman_final_pct", value = 25 } },
    },
    product {
        key = M.PLATFORM_KEYS.MANA_T4,
        name = "聚灵法阵·玄",
        icon = "scdj\\mana_regen_stack.tag",
        price = 38, tier = 2, grant_mode = "duration", duration = "permanent",
        lines = { "符箓每秒灵力回复 +8" },
        effects = { { type = "talisman_mana_regen", value = 8 } },
    },
    product {
        key = M.PLATFORM_KEYS.STONE_T4,
        name = "贪婪聚宝·玄",
        icon = "scdj\\kill_stone_flat.tag",
        price = 38, tier = 2, grant_mode = "duration", duration = "permanent",
        lines = { "击杀额外灵石 +4", "灵石结算增幅 +25%" },
        effects = { { type = "kill_stone_flat", value = 4 }, { type = "settlement_stone_pct", value = 25 } },
    },

    -- ==================== 88元（地阶） ====================
    product {
        key = M.PLATFORM_KEYS.HP_T5,
        name = "玄龟护符·地",
        icon = "scdj\\hp_flat_stack.tag",
        price = 88, tier = 3, grant_mode = "duration", duration = "permanent",
        lines = { "最大生命 +5000", "移动速度 +80" },
        effects = { { type = "max_life", value = 5000 }, { type = "move_speed", value = 80 } },
    },
    product {
        key = M.PLATFORM_KEYS.CRIT_T5,
        name = "破法真诀·地",
        icon = "scdj\\talisman_crit_stack.tag",
        price = 88, tier = 3, grant_mode = "duration", duration = "permanent",
        lines = { "符箓暴击 +25%" },
        effects = { { type = "spell_crit_pct", value = 25 } },
    },
    product {
        key = M.PLATFORM_KEYS.CD_T5,
        name = "太乙沙漏·地",
        icon = "scdj\\talisman_cd_stack.tag",
        price = 88, tier = 3, grant_mode = "duration", duration = "permanent",
        lines = { "主动符箓冷却缩减 +30%" },
        effects = { { type = "active_cd_reduce_pct", value = 30 } },
    },
    product {
        key = M.PLATFORM_KEYS.FINAL_T5,
        name = "万法天书·地",
        icon = "scdj\\reserved.tag",
        price = 88, tier = 3, grant_mode = "duration", duration = "permanent",
        lines = { "符箓最终效果 +60%" },
        effects = { { type = "talisman_final_pct", value = 60 } },
    },
    product {
        key = M.PLATFORM_KEYS.MANA_T5,
        name = "聚灵法阵·地",
        icon = "scdj\\mana_regen_stack.tag",
        price = 88, tier = 3, grant_mode = "duration", duration = "permanent",
        lines = { "符箓每秒灵力回复 +15" },
        effects = { { type = "talisman_mana_regen", value = 15 } },
    },
    product {
        key = M.PLATFORM_KEYS.STONE_T5,
        name = "贪婪聚宝·地",
        icon = "scdj\\kill_stone_flat.tag",
        price = 88, tier = 3, grant_mode = "duration", duration = "permanent",
        lines = { "击杀额外灵石 +10", "灵石结算增幅 +60%" },
        effects = { { type = "kill_stone_flat", value = 10 }, { type = "settlement_stone_pct", value = 60 } },
    },
    product {
        key = M.PLATFORM_KEYS.BOX_T5,
        name = "仙缘盲盒·地",
        icon = "scdj\\random_talisman_box.tag",
        price = 88, tier = 3, grant_mode = "count",
        lines = {
            "随机5阶符箓 ×3",
            "5阶符纸 ×3",
            "5阶朱砂 ×3",
            "5阶符笔 ×1",
        },
        effects = {
            grant_random_talisman(5, 5, 3),
            grant_item("Ifz5", 3),
            grant_item("Izs5", 3),
            grant_item("Ifb5", 1),
        },
    },

    -- ==================== 168元（仙阶） ====================
    product {
        key = M.PLATFORM_KEYS.HP_T6,
        name = "玄龟护符·仙",
        icon = "scdj\\hp_flat_stack.tag",
        price = 168, tier = 4, grant_mode = "duration", duration = "permanent",
        lines = { "最大生命 +15000", "移动速度 +150" },
        effects = { { type = "max_life", value = 15000 }, { type = "move_speed", value = 150 } },
    },
    product {
        key = M.PLATFORM_KEYS.CRIT_T6,
        name = "破法真诀·仙",
        icon = "scdj\\talisman_crit_stack.tag",
        price = 168, tier = 4, grant_mode = "duration", duration = "permanent",
        lines = { "符箓暴击 +50%" },
        effects = { { type = "spell_crit_pct", value = 50 } },
    },
    product {
        key = M.PLATFORM_KEYS.CD_T6,
        name = "太乙沙漏·仙",
        icon = "scdj\\talisman_cd_stack.tag",
        price = 168, tier = 4, grant_mode = "duration", duration = "permanent",
        lines = { "主动符箓冷却缩减 +60%" },
        effects = { { type = "active_cd_reduce_pct", value = 60 } },
    },
    product {
        key = M.PLATFORM_KEYS.FINAL_T6,
        name = "万法天书·仙",
        icon = "scdj\\reserved.tag",
        price = 168, tier = 4, grant_mode = "duration", duration = "permanent",
        lines = { "符箓最终效果 +150%" },
        effects = { { type = "talisman_final_pct", value = 150 } },
    },
    product {
        key = M.PLATFORM_KEYS.MANA_T6,
        name = "聚灵法阵·仙",
        icon = "scdj\\mana_regen_stack.tag",
        price = 168, tier = 4, grant_mode = "duration", duration = "permanent",
        lines = { "符箓每秒灵力回复 +30" },
        effects = { { type = "talisman_mana_regen", value = 30 } },
    },
    product {
        key = M.PLATFORM_KEYS.STONE_T6,
        name = "贪婪聚宝·仙",
        icon = "scdj\\kill_stone_flat.tag",
        price = 168, tier = 4, grant_mode = "duration", duration = "permanent",
        lines = { "击杀额外灵石 +25", "灵石结算增幅 +150%" },
        effects = { { type = "kill_stone_flat", value = 25 }, { type = "settlement_stone_pct", value = 150 } },
    },
    product {
        key = M.PLATFORM_KEYS.BOX_T6,
        name = "仙缘盲盒·仙",
        icon = "scdj\\random_talisman_box.tag",
        price = 168, tier = 4, grant_mode = "count",
        lines = {
            "随机6阶符箓 ×3",
            "6阶符纸 ×3",
            "6阶朱砂 ×3",
            "6阶符笔 ×1",
        },
        effects = {
            grant_random_talisman(6, 6, 3),
            grant_item("Ifz6", 3),
            grant_item("Izs6", 3),
            grant_item("Ifb6", 1),
        },
    },
    product {
        key = M.PLATFORM_KEYS.STARTER_T1,
        name = "新手开符礼·残",
        icon = "scdj\\starter_t1.tag",
        price = 1, tier = 0, grant_mode = "count",
        lines = { "1阶符纸 ×1", "1阶朱砂 ×1" },
        effects = { grant_item("Ifz1", 1), grant_item("Izs1", 1) },
    },
    product {
        key = M.PLATFORM_KEYS.SUPPLY_T1,
        name = "一阶战备匣",
        icon = "scdj\\supply_t1.tag",
        price = 6, tier = 1, grant_mode = "count",
        lines = { "1阶符纸 ×2", "1阶朱砂 ×2", "1阶符笔 ×1" },
        effects = { grant_item("Ifz1", 2), grant_item("Izs1", 2), grant_item("Ifb1", 1) },
    },
    product {
        key = M.PLATFORM_KEYS.INK_T1,
        name = "一阶朱砂瓶",
        icon = "scdj\\ink_t1.tag",
        price = 6, tier = 1, grant_mode = "count",
        lines = { "1阶朱砂 ×2" },
        effects = { grant_item("Izs1", 2) },
    },
    product {
        key = M.PLATFORM_KEYS.PAPER_T1,
        name = "一阶符纸匣",
        icon = "scdj\\paper_t1.tag",
        price = 6, tier = 1, grant_mode = "count",
        lines = { "1阶符纸 ×2" },
        effects = { grant_item("Ifz1", 2) },
    },
    product {
        key = M.PLATFORM_KEYS.TALISMAN_T1,
        name = "一阶符箓宝箱",
        icon = "scdj\\talisman_t1.tag",
        price = 6, tier = 1, grant_mode = "count",
        lines = { "随机1阶符箓 ×2" },
        effects = { grant_random_talisman(1, 1, 2) },
    },
    product {
        key = M.PLATFORM_KEYS.COMPENDIUM_T3,
        name = "图鉴盲盒·灵",
        icon = "scdj\\compendium_t3.tag",
        price = 18, tier = 2, grant_mode = "count",
        lines = { "随机解锁1个未拥有符箓图鉴", "若已全收集则转化为 500 灵石" },
        effects = { { type = "unlock_random_compendium", count = 1 } },
    },
    product {
        key = M.PLATFORM_KEYS.SUPPLY_T2,
        name = "二阶战备匣",
        icon = "scdj\\supply_t2.tag",
        price = 18, tier = 2, grant_mode = "count",
        lines = { "2阶符纸 ×2", "2阶朱砂 ×2", "2阶符笔 ×1" },
        effects = { grant_item("Ifz2", 2), grant_item("Izs2", 2), grant_item("Ifb2", 1) },
    },
    product {
        key = M.PLATFORM_KEYS.INK_T2,
        name = "二阶朱砂瓶",
        icon = "scdj\\ink_t2.tag",
        price = 18, tier = 2, grant_mode = "count",
        lines = { "2阶朱砂 ×2" },
        effects = { grant_item("Izs2", 2) },
    },
    product {
        key = M.PLATFORM_KEYS.PAPER_T2,
        name = "二阶符纸匣",
        icon = "scdj\\paper_t2.tag",
        price = 18, tier = 2, grant_mode = "count",
        lines = { "2阶符纸 ×2" },
        effects = { grant_item("Ifz2", 2) },
    },
    product {
        key = M.PLATFORM_KEYS.TALISMAN_T2,
        name = "二阶符箓宝箱",
        icon = "scdj\\talisman_t2.tag",
        price = 18, tier = 2, grant_mode = "count",
        lines = { "随机2阶符箓 ×2" },
        effects = { grant_random_talisman(2, 2, 2) },
    },
    product {
        key = M.PLATFORM_KEYS.SUPPLY_T3,
        name = "三阶战备匣",
        icon = "scdj\\supply_t3.tag",
        price = 38, tier = 2, grant_mode = "count",
        lines = { "3阶符纸 ×2", "3阶朱砂 ×2", "3阶符笔 ×1" },
        effects = { grant_item("Ifz3", 2), grant_item("Izs3", 2), grant_item("Ifb3", 1) },
    },
    product {
        key = M.PLATFORM_KEYS.INK_T3,
        name = "三阶朱砂瓶",
        icon = "scdj\\ink_t3.tag",
        price = 38, tier = 2, grant_mode = "count",
        lines = { "3阶朱砂 ×2" },
        effects = { grant_item("Izs3", 2) },
    },
    product {
        key = M.PLATFORM_KEYS.PAPER_T3,
        name = "三阶符纸匣",
        icon = "scdj\\paper_t3.tag",
        price = 38, tier = 2, grant_mode = "count",
        lines = { "3阶符纸 ×2" },
        effects = { grant_item("Ifz3", 2) },
    },
    product {
        key = M.PLATFORM_KEYS.TALISMAN_T3,
        name = "三阶符箓宝箱",
        icon = "scdj\\talisman_t3.tag",
        price = 38, tier = 2, grant_mode = "count",
        lines = { "随机3阶符箓 ×2" },
        effects = { grant_random_talisman(3, 3, 2) },
    },
    product {
        key = M.PLATFORM_KEYS.SUPPLY_T4,
        name = "四阶战备匣",
        icon = "scdj\\supply_t4.tag",
        price = 88, tier = 3, grant_mode = "count",
        lines = { "4阶符纸 ×2", "4阶朱砂 ×2", "4阶符笔 ×1" },
        effects = { grant_item("Ifz4", 2), grant_item("Izs4", 2), grant_item("Ifb4", 1) },
    },
    product {
        key = M.PLATFORM_KEYS.INK_T4,
        name = "四阶朱砂瓶",
        icon = "scdj\\ink_t4.tag",
        price = 88, tier = 3, grant_mode = "count",
        lines = { "4阶朱砂 ×2" },
        effects = { grant_item("Izs4", 2) },
    },
    product {
        key = M.PLATFORM_KEYS.PAPER_T4,
        name = "四阶符纸匣",
        icon = "scdj\\paper_t4.tag",
        price = 88, tier = 3, grant_mode = "count",
        lines = { "4阶符纸 ×2" },
        effects = { grant_item("Ifz4", 2) },
    },
    product {
        key = M.PLATFORM_KEYS.TALISMAN_T4,
        name = "四阶符箓宝箱",
        icon = "scdj\\talisman_t4.tag",
        price = 88, tier = 3, grant_mode = "count",
        lines = { "随机4阶符箓 ×2" },
        effects = { grant_random_talisman(4, 4, 2) },
    },
    product {
        key = M.PLATFORM_KEYS.SUPPLY_T5,
        name = "五阶战备匣",
        icon = "scdj\\supply_t5.tag",
        price = 168, tier = 4, grant_mode = "count",
        lines = { "5阶符纸 ×2", "5阶朱砂 ×2", "5阶符笔 ×1" },
        effects = { grant_item("Ifz5", 2), grant_item("Izs5", 2), grant_item("Ifb5", 1) },
    },
    product {
        key = M.PLATFORM_KEYS.INK_T5,
        name = "五阶朱砂瓶",
        icon = "scdj\\ink_t5.tag",
        price = 168, tier = 4, grant_mode = "count",
        lines = { "5阶朱砂 ×2" },
        effects = { grant_item("Izs5", 2) },
    },
    product {
        key = M.PLATFORM_KEYS.PAPER_T5,
        name = "五阶符纸匣",
        icon = "scdj\\paper_t5.tag",
        price = 168, tier = 4, grant_mode = "count",
        lines = { "5阶符纸 ×2" },
        effects = { grant_item("Ifz5", 2) },
    },
    product {
        key = M.PLATFORM_KEYS.TALISMAN_T5,
        name = "五阶符箓宝箱",
        icon = "scdj\\talisman_t5.tag",
        price = 168, tier = 4, grant_mode = "count",
        lines = { "随机5阶符箓 ×2" },
        effects = { grant_random_talisman(5, 5, 2) },
    },
    product {
        key = M.PLATFORM_KEYS.SUPPLY_T6,
        name = "六阶战备匣",
        icon = "scdj\\supply_t6.tag",
        price = 168, tier = 4, grant_mode = "count",
        lines = { "6阶符纸 ×2", "6阶朱砂 ×2", "6阶符笔 ×1" },
        effects = { grant_item("Ifz6", 2), grant_item("Izs6", 2), grant_item("Ifb6", 1) },
    },
    product {
        key = M.PLATFORM_KEYS.INK_T6,
        name = "六阶朱砂瓶",
        icon = "scdj\\ink_t6.tag",
        price = 168, tier = 4, grant_mode = "count",
        lines = { "6阶朱砂 ×2" },
        effects = { grant_item("Izs6", 2) },
    },
    product {
        key = M.PLATFORM_KEYS.PAPER_T6,
        name = "六阶符纸匣",
        icon = "scdj\\paper_t6.tag",
        price = 168, tier = 4, grant_mode = "count",
        lines = { "6阶符纸 ×2" },
        effects = { grant_item("Ifz6", 2) },
    },
    product {
        key = M.PLATFORM_KEYS.TALISMAN_T6,
        name = "六阶符箓宝箱",
        icon = "scdj\\talisman_t6.tag",
        price = 168, tier = 4, grant_mode = "count",
        lines = { "随机6阶符箓 ×2" },
        effects = { grant_random_talisman(6, 6, 2) },
    },

    -- ==================== 灵石礼包系列（1元~168元） ====================
    product {
        key = M.PLATFORM_KEYS.STONE_PACK_1,
        name = "一元灵石袋",
        icon = "scdj\\stone_pack_t1.tag",
        price = 1, tier = 0, grant_mode = "count",
        lines = { "开启后立即获得 1200 灵石" },
        effects = { { type = "grant_save_stone", value = 1200 } },
    },
    product {
        key = M.PLATFORM_KEYS.STONE_PACK_6,
        name = "六元灵石箱",
        icon = "scdj\\stone_pack_t2.tag",
        price = 6, tier = 1, grant_mode = "count",
        lines = { "开启后立即获得 7200 灵石" },
        effects = { { type = "grant_save_stone", value = 7200 } },
    },
    product {
        key = M.PLATFORM_KEYS.STONE_PACK_18,
        name = "十八元灵石鼎",
        icon = "scdj\\stone_pack_t3.tag",
        price = 18, tier = 2, grant_mode = "count",
        lines = { "开启后立即获得 21600 灵石" },
        effects = { { type = "grant_save_stone", value = 21600 } },
    },
    product {
        key = M.PLATFORM_KEYS.STONE_PACK_38,
        name = "三八元灵石渊",
        icon = "scdj\\stone_pack_t4.tag",
        price = 38, tier = 2, grant_mode = "count",
        lines = { "开启后立即获得 45600 灵石" },
        effects = { { type = "grant_save_stone", value = 45600 } },
    },
    product {
        key = M.PLATFORM_KEYS.STONE_PACK_88,
        name = "八八元灵脉",
        icon = "scdj\\stone_pack_t5.tag",
        price = 88, tier = 3, grant_mode = "count",
        lines = { "开启后立即获得 105600 灵石" },
        effects = { { type = "grant_save_stone", value = 105600 } },
    },
    product {
        key = M.PLATFORM_KEYS.STONE_PACK_168,
        name = "一六八元灵海",
        icon = "scdj\\stone_pack_t6.tag",
        price = 168, tier = 4, grant_mode = "count",
        lines = { "开启后立即获得 201600 灵石" },
        effects = { { type = "grant_save_stone", value = 201600 } },
    },
    product {
        key = M.PLATFORM_KEYS.GOLD_PACK_10K,
        name = "金币袋",
        icon = "scdj\\gold_pack_t1.tag",
        price = 1, tier = 0, grant_mode = "count",
        lines = { "开启后立即获得 10000 金币" },
        effects = { grant_gold(10000) },
    },
    product {
        key = M.PLATFORM_KEYS.GOLD_PACK_100K,
        name = "金币箱",
        icon = "scdj\\gold_pack_t2.tag",
        price = 6, tier = 1, grant_mode = "count",
        lines = { "开启后立即获得 100000 金币" },
        effects = { grant_gold(100000) },
    },
    product {
        key = M.PLATFORM_KEYS.BRUSH_T1,
        name = "一阶符笔",
        icon = "scdj\\brush_t1.tag",
        price = 1, tier = 0, grant_mode = "count",
        lines = { "开启后立即获得 1阶符笔 ×1" },
        effects = { grant_item("Ifb1", 1) },
    },
    product {
        key = M.PLATFORM_KEYS.BRUSH_T2,
        name = "二阶符笔",
        icon = "scdj\\brush_t2.tag",
        price = 6, tier = 1, grant_mode = "count",
        lines = { "开启后立即获得 2阶符笔 ×1" },
        effects = { grant_item("Ifb2", 1) },
    },
    product {
        key = M.PLATFORM_KEYS.BRUSH_T3,
        name = "三阶符笔",
        icon = "scdj\\brush_t3.tag",
        price = 18, tier = 2, grant_mode = "count",
        lines = { "开启后立即获得 3阶符笔 ×1" },
        effects = { grant_item("Ifb3", 1) },
    },
    product {
        key = M.PLATFORM_KEYS.BRUSH_T4,
        name = "四阶符笔",
        icon = "scdj\\brush_t4.tag",
        price = 38, tier = 2, grant_mode = "count",
        lines = { "开启后立即获得 4阶符笔 ×1" },
        effects = { grant_item("Ifb4", 1) },
    },
    product {
        key = M.PLATFORM_KEYS.BRUSH_T5,
        name = "五阶符笔",
        icon = "scdj\\brush_t5.tag",
        price = 88, tier = 3, grant_mode = "count",
        lines = { "开启后立即获得 5阶符笔 ×1" },
        effects = { grant_item("Ifb5", 1) },
    },
    product {
        key = M.PLATFORM_KEYS.BRUSH_T6,
        name = "六阶符笔",
        icon = "scdj\\brush_t6.tag",
        price = 168, tier = 4, grant_mode = "count",
        lines = { "开启后立即获得 6阶符笔 ×1" },
        effects = { grant_item("Ifb6", 1) },
    },
}

local _platform_by_key = {}
for i = 1, #M.PLATFORM_PRODUCTS do
    local cfg = M.PLATFORM_PRODUCTS[i]
    _platform_by_key[tostring(cfg.key)] = cfg
end

M.SAVE_ITEMS = {
    [M.SAVE_ITEM_IDS.revive_coin] = {
        id = M.SAVE_ITEM_IDS.revive_coin,
        name = "复活币",
        icon = "scdj\\revive_coin_pack.tag",
        detail = "【存档道具】\n死亡后可消耗1枚原地复活",
        effects = {
            { type = "revive_coin", value = 1 },
        },
    },
    [M.SAVE_ITEM_IDS.talisman_box] = {
        id = M.SAVE_ITEM_IDS.talisman_box,
        name = "符箓宝箱",
        icon = "scdj\\talisman_box.tag",
        detail = "【存档道具】\n开启后随机获得符箓",
        effects = {
            { type = "grant_random_talisman", min_tier = 1, max_tier = 6, count = 1 },
        },
    },
}

function M.GetPlatformProducts()
    return M.PLATFORM_PRODUCTS
end

function M.GetPlatformProductByKey(key)
    return _platform_by_key[tostring(key or "")]
end

function M.GetSaveItemDef(id)
    return M.SAVE_ITEMS[tonumber(id) or 0]
end

return M
