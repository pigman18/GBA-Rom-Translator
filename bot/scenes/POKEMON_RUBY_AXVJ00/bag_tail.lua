-- ============================================================================
-- bag_tail.lua — 背包道具页「滚到最底部」逐格取证
--
-- 用户路径：打开背包（道具口袋）→ 连续 DOWN 到底 → 底部再按 DOWN
-- 现象：滚到最后几格时列表文字整片消失（只剩数量/图标或全空）
--
-- 与 bag.lua 的区别：不做使用/说明/换口袋，只把「滚动推进」拆成一格一图，
-- 并对底部、越界、回退三个位置各留 steady 帧（带 ram/vram/pal dump）。
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")

local function body(api)
    api.burst("bt_enter", 10, 5)
    api.shot("bt_open")

    -- 先上到顶，保证从第 1 项开始逐格计数
    for _ = 1, 30 do api.tap("UP", 4, 6) end
    api.burst("bt_top_f", 6, 3)
    api.shot("bt_top")

    -- 逐格下移：每格一张 steady 图（文字是否缺失肉眼可判）
    for i = 1, 40 do
        api.tap("DOWN", 4, 10)
        api.burst(string.format("bt_dn%d_f", i), 3, 2)
        api.shot(string.format("bt_dn%d", i))
    end

    -- 到底后继续按（越界），确认是否还有滚动/文字是否更空
    for i = 1, 4 do
        api.tap("DOWN", 4, 12)
        api.burst(string.format("bt_over%d_f", i), 4, 2)
        api.shot(string.format("bt_over%d", i))
    end
    api.burst("bt_end_settle", 10, 4)
    api.shot("bt_end_final")

    -- 从底部往上退一格：看文字是否立刻恢复（区分「绘制没输出」与「本来就是空行」）
    api.tap("UP", 4, 14)
    api.burst("bt_up1_f", 6, 3)
    api.shot("bt_up1")
    api.tap("UP", 4, 14)
    api.shot("bt_up2")
end

return L.make_scene(L.MENU.BAG, "bt", body)
