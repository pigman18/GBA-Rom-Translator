-- ============================================================================
-- bug39_oddish_name_v2.lua — BUG-39 V2：梦歌仙人掌（五字中文名）血条性别核对
--
-- 用户 2026-12-06 实机截图：梦歌仙人掌（五字中文名）Lv5 战斗菜单，
-- 血条名字框左侧仍出现错位性别符号；与 V1 ODDISH 同属 BUG-39。
--
-- 场景：Route110 主存档实际位置（map 0:25, 3:23）向 DOWN 遇敌，推进开场台词到战斗菜单，
--       保留转场/台词/菜单的 burst 帧。
-- 专属存档：bug39_oddish_name_v2.sav（新主存档 SHA
--   7944CFDBE30FFF69596DFFAC66D4C8DCF4A0F6AA9B62611BEE3EC017191837F7
--   直接复制（不改落点；副本 SHA
--   7944CFDBE30FFF69596DFFAC66D4C8DCF4A0F6AA9B62611BEE3EC017191837F7）。
--   由 scene_saves.json 默认解析，不使用 --save 也能跑。
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")
local api = L.new()

local ADDR_RNG = 0x03004818
local WILD = 0x083786D0
local FIXED_LV13 = 0x01380D0D   -- min=13 max=13 species=312 (Masquerain)

L.preamble(api)
api.shot("overworld")

-- 固定 RNG + Route110 land 遇敌表，保证两侧遇到同一只 Lv13 雨翅蛾；
-- 只用于稳定复现，不伪造战斗画面。
api.poke{ { addr = ADDR_RNG, width = 4, value = 0x0000AAAA, note = "钉 RNG" } }
for i = 0, 11 do
    api.pokecart{
        { addr = WILD + i * 4, width = 4, value = FIXED_LV13,
          note = string.format("slot%d fixed lv13", i) },
    }
end
api.hunt{ dir = "DOWN", x = 3, y = 23, steps = 80, timeout = 400 }
api.await{ any_of = { 0x0000, 0xBF40 }, timeout = 1500, tag = "battle" }
api.burst("battle_transition", 20, 8)

-- 开场台词推进到主菜单；底部「ODDISH要怎么做？」在菜单帧。
-- 长按 A 推进三页；本 run 的 073 帧为战斗菜单（origin 同帧）
for i = 1, 3 do
    api.tap("A", 4, 40)
    api.burst(string.format("intro%d", i), 10, 8)
end
api.shot("battle_menu")
api.burst("battle_menu_dense", 20, 4)
api.shot("battle_menu_settled")

-- 退出战斗，回到野外；不改变存档
api.tap("DOWN", 4, 24)
api.tap("RIGHT", 4, 24)
api.tap("A", 4, 120)
api.burst("flee", 12, 8)
api.shot("fled")

return api.S
