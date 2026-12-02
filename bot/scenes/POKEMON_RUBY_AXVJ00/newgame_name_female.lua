-- ============================================================================
-- newgame_name_female.lua — 新游戏·女主角（默认名「小遥」）→ 保存
--
-- 【场景性质】translated 单边目标验收，不做 origin/translated 对照。
-- 【前置】空存档（bot/scenes/POKEMON_RUBY_AXVJ00/saves/blank_128k.bin，128KB 全 FF）
--   python bot/run.py POKEMON_RUBY_AXVJ00 newgame_name_female \
--     --save bot/scenes/POKEMON_RUBY_AXVJ00/saves/blank_128k.bin --keep-sav
--
-- 【与 male 的唯一差别】性别问句处 DOWN 一次选「女孩」，再 A。
--   女孩名字候选列表第 2 项 =「小遥」（player.asm 0x083E9658 的 ハルカ 经渲染层映射）。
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

for i = 1, 16 do
    api.tap("A", 10, 70)
    api.shot(string.format("a%02d", i))
end
api.shot("gender")

-- 女主角：DOWN 一次再 A
api.tap("DOWN", 20, 40)
api.shot("gender_sel")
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
