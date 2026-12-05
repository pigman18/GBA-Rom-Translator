-- ============================================================================
-- _probe_party_swap_residue.lua — 按用户截图 9~15 的顺序复现「换位后名字残字」
--
--   存档（用户当前档）：沙漠蜻蜓(队长) / 蛇纹熊 / 菇菇菇 / 刺球仙人掌 / 梦歌仙人掌 / 月石
--   用户操作：
--     ① 光标从队长 DOWN×3 到第 4 格「刺球仙人掌」（10.png）
--     ② A 打开动作菜单，DOWN 到「排序」（11/12.png）
--     ③ A 进入移动模式（13.png），UP×3 把目标光标移回队长（14.png）
--     ④ A 落子（15.png）
--   结果：队长变「刺球仙人掌」，第 4 格显示「刺沙漠蜻蜓」。
--   假设：旧 5 字名运行时左移到 x15，新 4 字名从 x16 重绘，
--         tx15 残留旧首字「刺」的左半格（x120..127）。
--   本场景只做复现取证，判据是 after_swap 帧的 x120..127 像素。
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")

local function body(api)
    api.shot("party_before")                         -- 9.png

    for i = 1, 3 do
        api.tap("DOWN", 4)
        api.burst(string.format("down%d", i), 8, 1)
    end
    api.shot("cursor_ball")                          -- 10.png

    api.tap("A", 4)
    api.burst("menu_open", 12, 1)
    api.shot("menu_open")                            -- 11.png

    api.tap("DOWN", 4)
    api.burst("menu_down", 8, 1)
    api.shot("menu_sort")                            -- 12.png

    api.tap("A", 4)
    api.burst("move_start", 16, 1)
    api.shot("move_start")                           -- 13.png

    for i = 1, 3 do
        api.tap("UP", 4)
        api.burst(string.format("up%d", i), 8, 1)
    end
    api.shot("move_captain")                         -- 14.png

    api.tap("A", 4)
    api.burst("placed", 40, 1)
    api.wait(30)
    api.shot("after_swap")                           -- 15.png

    -- 退出重进队伍界面：残字若经全量重绘仍在，就排除了瞬态
    api.tap("B", 4, 30)
    api.shot("menu_again")
    api.tap("A", 4, 60)
    api.wait(40)
    api.shot("reenter_party")
end

return L.make_scene(L.MENU.POKEMON, "probe_party_swap_residue", body)
