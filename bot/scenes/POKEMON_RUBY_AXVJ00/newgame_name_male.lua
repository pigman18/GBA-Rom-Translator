-- ============================================================================
-- newgame_name_male.lua — 新游戏·男主角（默认名「祐树」）→ 保存
--
-- 【场景性质】translated 单边目标验收，不做 origin/translated 对照。
-- 【前置】空存档（bot/scenes/POKEMON_RUBY_AXVJ00/saves/blank_128k.bin，128KB 全 FF）
--   python bot/run.py POKEMON_RUBY_AXVJ00 newgame_name_male \
--     --save bot/scenes/POKEMON_RUBY_AXVJ00/saves/blank_128k.bin --keep-sav
--
-- 【已实证的流程（2026-12-03 探针 3/5/7/8/9，三轮复现）】
--   标题 0x1741/0x180B → A → 主菜单 0x3140/0x1F08（空存档只有 新游戏/设置，光标默认新游戏）
--   → A 进新游戏 → 16 次 A（每次 wait 70 + shot，节奏稳定）→ 性别问句
--   → A 确认男孩 → 名字候选「自己决定 / 祐树 / 宏明 / 仁司 / 圭」
--   → DOWN 选「祐树」→ A → 「是祐树吧？」是/否 → A 确认
--   → 开场：wait 240 + A ×16 到卡车内部 → START 菜单可用（背包/名字/保存/设置/退出）
--   → DOWN×2 → A → 存档摘要「要把…记录到宝可梦报告里吗？」→ A 保存
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")
local api = L.new()

api.await{ dispcnt = 0x1741, bg0 = 0x180B, timeout = 8000, tag = "title" }
api.shot("title")
api.tap("A", 20, 50)
api.await{ dispcnt = 0x3140, bg0 = 0x1F08, timeout = 8000, tag = "mainmenu" }
api.shot("mainmenu")
api.tap("A", 20, 90)
api.shot("enter_new")

-- 16 次 A → 性别问句（每次截图，保持已验证的稳定节奏）
for i = 1, 16 do
    api.tap("A", 10, 70)
    api.shot(string.format("a%02d", i))
end
api.shot("gender")

-- 男主角
api.tap("A", 20, 90)
api.shot("name_list")
api.tap("DOWN", 20, 40)
api.shot("name_sel")
api.tap("A", 20, 90)
api.shot("name_confirm")
api.tap("A", 20, 60)
api.shot("named")

-- 开场推进到卡车内部（可开菜单）
for i = 1, 16 do
    api.wait(240)
    api.tap("A", 10, 60)
end
api.shot("truck")

-- 菜单保存
api.tap("START", 20, 90)
api.shot("menu")
api.tap("DOWN", 20, 50)
api.shot("menu_2")
api.tap("DOWN", 20, 50)
api.shot("menu_save")
api.tap("A", 20, 100)
api.shot("save_prompt")
api.tap("A", 20, 100)
api.shot("save_done")

return api.S
