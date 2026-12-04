-- ============================================================================
-- contest_run.lua — Verdanturf 华丽大赛：Normal 组正式比赛（map=6:0 → 25:28）
--
-- 【为什么新建】Lilycove 是 Master 组，队伍没有低阶缎带 ⇒ 全部
--   「でられません」；Verdanturf 是 Normal 组（VAR_CONTEST_RANK=0），
--   任何宝可梦都能报名，才能真的进比赛 UI。
--
-- 【到达】存档 pc_warp.sav（mon1 有传送术）。
--   大厅 6:0：报名台 NPC (5,2)，柜台 y=3，玩家站 (5,4) 面朝 UP。
--   报名脚本：有 Contest Pass → 两页招呼 → 菜单(参赛/说明/取消)
--   → 类别菜单(5 类) → 选宝可梦 → 确认 → 走到会场 → warp 25:28。
--
-- 【采集】比赛开场后连帧覆盖：评委、分数、招式说明、名次。
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")
local api = L.new()

L.preamble(api)
api.shot("cr_start")

-- ① 跳进 Verdanturf 大赛大厅，站在报名台前
api.warp{ map = "6:0", x = 5, y = 4, mon = 1 }
api.wait(150)
api.burst("cr_lobby_f", 14, 8)
api.shot("cr_lobby")

-- ② 塞 Contest Pass（Key Items 口袋第 10 格；JP itemId=266）
api.poke{
    { sb1 = 0x5D8, width = 2, value = 266, note = "keyItems[10]=ContestPass" },
    { sb1 = 0x5DA, width = 2, value = 1, note = "qty=1" },
}

-- ③ 面朝柜台按 A
api.tap("UP", 4, 12)
api.tap("A", 6, 60)
api.burst("cr_talk_f", 20, 6)
api.shot("cr_talk")

-- ④ 两页招呼 → 菜单
api.tap("A", 5, 45)
api.shot("cr_msg2")
api.tap("A", 5, 45)
api.burst("cr_menu_f", 16, 6)
api.shot("cr_menu")            -- 期望：参赛 / 说明 / 取消

-- ⑤ 菜单第 1 项「参赛」→ 类别菜单
api.tap("A", 5, 55)
api.burst("cr_cat_f", 20, 6)
api.shot("cr_category")        -- 期望：5 个类别

-- ⑥ 类别第 1 项 → 队伍
api.tap("A", 5, 60)
api.burst("cr_mon_f", 20, 6)
api.shot("cr_mon")             -- 期望：选择宝可梦

-- ⑦ 队伍第 1 只 → 确认 YES
api.tap("A", 5, 60)
api.burst("cr_confirm_f", 18, 6)
api.shot("cr_confirm")
api.tap("A", 5, 90)            -- YES
api.burst("cr_walk_f", 30, 6)
api.shot("cr_walk")

-- ⑧ 等比赛开场：报名确认后还有入场动画/主持人台词，
--    实测约第 8 轮才切到 25:28，所以这里放长循环把整场比赛都覆盖到。
api.wait(240)
api.burst("cr_contest_f", 36, 8)
api.shot("cr_contest1")
for i = 1, 30 do
    api.tap("A", 5, 90)
    api.burst(string.format("cr_seq%02d_f", i), 16, 6)
    api.shot(string.format("cr_seq%02d", i))
end
api.shot("cr_end")

return api.S
