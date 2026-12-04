-- ============================================================================
-- gamecorner_slots.lua — Mauville 游戏厅：老虎机界面（map=10:3）
--
-- 【为什么新建】原 gamecorner_mauville 只走到柜台、没有进老虎机；
--   老虎机 UI 有大量预渲染日文图块（赔率表 / 硬币数 / 中奖线），
--   属于「日文图片」而不是文本引擎，需要单独采 VRAM。
--
-- 【到达】存档必须带传送术（用 pc_warp.sav，和 pc_box 同一份）。
--   bg_events 里 SlotMachine1 在 (2,8)，玩家站在 (1,8) 面朝 EAST 按 A。
--   地图 22×11，碰撞表实测 (1,8) 可走、(2,8) 是机器。
--
-- 【采集】投币前先 poke 硬币 = 500（SaveBlock1+0x494, u16），
--   否则只会弹「没有硬币」。进老虎机后连帧覆盖：赔率表 / 下注 / 转轮。
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")
local api = L.new()

L.preamble(api)
api.shot("slot_start")

-- ① 精确跳到游戏厅 (1,8) —— 老虎机 (2,8) 的左侧
api.warp{ map = "10:3", x = 1, y = 8, mon = 1 }
api.wait(150)
api.burst("slot_inside_f", 14, 8)
api.shot("slot_inside")

-- ② 给硬币，避免「没有硬币」分支
api.poke{
    { sb1 = 0x494, width = 2, value = 500, note = "coins=500" },
}

-- ③ 面朝右（机器在 (2,8)）→ A 进入老虎机
api.tap("RIGHT", 4, 12)
api.shot("slot_face")
api.tap("A", 6, 60)
api.burst("slot_enter_f", 24, 6)
api.shot("slot_enter")        -- 期望：赔率表 / 下注界面

-- ④ SELECT 打开「せつめい」帮助页（底栏写着 SELECT せつめい）
api.tap("SELECT", 4, 60)
api.burst("slot_help_f", 24, 6)
api.shot("slot_help")
for i = 1, 3 do
    api.tap("A", 5, 50)
    api.shot(string.format("slot_help%d", i))
end
api.tap("B", 5, 50)
api.shot("slot_help_back")

-- ⑤ 老虎机内：A 开始下注/转轮；连帧覆盖转轮与中奖线
for i = 1, 6 do
    api.tap("A", 5, 24)
    api.burst(string.format("slot_spin%d_f", i), 10, 5)
    api.shot(string.format("slot_spin%d", i))
end

-- ⑤ 退回到柜台附近，再采一张静态 UI
api.tap("B", 5, 40)
api.shot("slot_back")
api.tap("B", 5, 40)
api.shot("slot_end")

return api.S
