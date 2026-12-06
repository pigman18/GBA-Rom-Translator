-- ============================================================================
-- bug37_stone_party.lua — BUG-37 进化石队伍列表状态 `つかえません`
--
-- 流程：背包 → 道具口袋 → DOWN 18 选雷之石（item 96）→ A 子菜单 → A 使用
--       → 进入「要对哪只宝可梦使用？」队伍列表。
-- 预期：不可使用的行显示中文 `不能使用`；可用的伊布行不显示该描述符。
--
-- 存档：用户主存档更新后的副本（2026-12-06，SHA256
--   d6ddd96c9116b68d070c2bf7ef541f571a72a96592bec714a0a99d02a6c2adb1）；
--   运行：
--     python bot/run.py POKEMON_RUBY_AXVJ00 bug37_stone_party \
--       --save work/_bug37_user_test.sav
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")

local function body(api)
    api.shot("bag_open")
    for _ = 1, 18 do api.tap("DOWN", 4, 20) end
    api.shot("stone_selected")
    api.tap("A", 4, 50)           -- item submenu
    api.shot("stone_sub")
    api.tap("A", 4, 60)           -- 使用 -> party list
    api.wait(120)                 -- 等队伍列表完全展开；首版 60 帧会拍到转场
    api.shot("stone_party")
end

return L.make_scene(L.MENU.BAG, "bug37_stone_party", body)