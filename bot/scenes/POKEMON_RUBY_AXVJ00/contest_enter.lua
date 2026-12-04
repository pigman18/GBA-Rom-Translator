-- ============================================================================
-- contest_enter.lua — Lilycove 华丽大赛：从报名台进入正式比赛（map=13:4 → 25:28）
--
-- 【为什么新建】原 contest_lilycove 只在大厅乱走，实际 warp 失败后掉进
--   野外战斗；正式比赛 UI（评委/分数/招式说明/名次）从未采到。
--
-- 【到达】存档用 pc_warp.sav（mon1 已植入传送术）。
--   大厅 13:4：左报名台 NPC 在 (6,2)，柜台在 y=3，玩家站 (6,4) 面朝 UP。
--   报名脚本：无通行证 → 询问是否领取 → 说明 → 菜单(参赛/说明/取消)
--   → 类别菜单(5 类) → 选宝可梦 → 确认 → warp 到 LinkContestRoom1 (25:28)。
--
-- 【采集】每个菜单都连帧 + 截图，确保拿到类别名/评委台词/分数面板。
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")
local api = L.new()

L.preamble(api)
api.shot("ce_start")

-- ① 跳到 Lilycove 大赛大厅，站在左报名台前
api.warp{ map = "13:4", x = 6, y = 4, mon = 1 }
api.wait(150)
api.burst("ce_lobby_f", 14, 8)
api.shot("ce_lobby")

-- ② 先塞一张 Contest Pass（JP itemId=266，Key Items 口袋第 10 格），
--    否则 Lilycove 只提示去 Slateport。0x5B0 + 10*4 = 0x5D8。
api.poke{
    { sb1 = 0x5D8, width = 2, value = 266, note = "keyItems[10]=ContestPass" },
    { sb1 = 0x5DA, width = 2, value = 1, note = "qty=1" },
}

-- ③ 面朝柜台按 A，进入报名对话
api.tap("UP", 4, 12)
api.tap("A", 6, 60)
api.burst("ce_talk_f", 20, 6)
api.shot("ce_talk")

-- ④ 连按 A 推进：有通行证 → 说明 → 主菜单
for i = 1, 4 do
    api.tap("A", 5, 45)
    api.shot(string.format("ce_msg%d", i))
end
api.burst("ce_menu_f", 16, 6)
api.shot("ce_menu")            -- 期望：参赛 / 说明 / 取消

-- ④ 主菜单第 1 项「参赛」
api.tap("A", 5, 55)
api.burst("ce_cat_f", 20, 6)
api.shot("ce_category")        -- 期望：5 个类别（帅气/可爱/…）

-- ⑤ 类别菜单第 1 项
api.tap("A", 5, 60)
api.burst("ce_mon_f", 20, 6)
api.shot("ce_mon")             -- 期望：选择宝可梦

-- ⑥ 队伍第 1 只 → 确认
api.tap("A", 5, 60)
api.burst("ce_confirm_f", 18, 6)
api.shot("ce_confirm")
api.tap("A", 5, 90)            -- YES
api.burst("ce_warp_f", 24, 6)
api.shot("ce_warp")

-- ⑦ 等比赛开场，覆盖评委/分数/招式
api.wait(180)
api.burst("ce_contest_f", 30, 8)
api.shot("ce_contest1")
for i = 1, 6 do
    api.tap("A", 5, 70)
    api.burst(string.format("ce_round%d_f", i), 20, 6)
    api.shot(string.format("ce_round%d", i))
end
api.shot("ce_end")

return api.S
