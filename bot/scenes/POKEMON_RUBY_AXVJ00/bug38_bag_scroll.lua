-- ============================================================================
-- bug38_bag_scroll.lua — BUG-38 背包道具页「白银喷雾」向上移动缺字
--
-- 用户路径（2026-12-06，主存档）：
--   打开背包 → 道具口袋 → 光标移到「白银喷雾」→ 再向上移动。
-- 现象：列表内道具名出现缺字/空白（截图见 work 下对应 run）。
--
-- 场景：从列表顶部重新计数，逐格下移到第 12 行「白银喷雾」，
--       再逐格上移并保留每步定型帧；同时保留首次上移的 burst 帧，
--       便于区分「转场残影」和「稳定缺字」。
--
-- 存档：主存档只读副本（SHA256
--   d6ddd96c9116b68d070c2bf7ef541f571a72a96592bec714a0a99d02a6c2adb1）；
-- 运行：
--   python bot/run.py POKEMON_RUBY_AXVJ00 bug38_bag_scroll \
--     --save work/_bug38_user_test.sav
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")

local function body(api)
    api.burst("bag_enter", 10, 5)
    api.shot("bag_open")

    -- 从顶部开始，保证「白银喷雾」的行号可重复
    for _ = 1, 30 do api.tap("UP", 4, 6) end
    api.wait(30)
    api.shot("bag_top")

    -- 学习装置 0 … 先制之爪 4 … 白银喷雾 11（截图中的第 8 行）
    -- 保存的背包在截图顶部之前还有 4 项；从真正顶部数到白银喷雾是 11 格
    for i = 1, 11 do
        api.tap("DOWN", 4, 28)
        api.shot(string.format("down_%02d", i))
    end
    api.wait(60)
    api.shot("silver_selected")

    -- 首次向上移动：保留 burst + 定型帧
    api.tap("UP", 4, 24)
    api.burst("up1_f", 10, 4)
    api.shot("up_01")

    -- 继续向上，覆盖用户连续上移的路径
    for i = 2, 4 do
        api.tap("UP", 4, 24)
        api.shot(string.format("up_%02d", i))
    end

    -- 再下回到白银喷雾，确认是否可重复触发
    for i = 1, 4 do
        api.tap("DOWN", 4, 24)
        api.shot(string.format("back_down_%02d", i))
    end
    api.wait(120)
    api.shot("settle")
end

return L.make_scene(L.MENU.BAG, "bug38_bag_scroll", body)
