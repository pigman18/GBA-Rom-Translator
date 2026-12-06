-- ============================================================================
-- bug41_switch_cycle.lua — BUG-41：多次战斗换人后队伍摘要红点/红字残留
--
-- 用户 2026-12-06 反馈：BUG-40 修好后怀疑 BUG-41（队伍左侧摘要面板红点）
-- 也可能一并修好；要求多换几次确认。
--
-- 流程：Route110 遇敌 → 梦歌仙人掌先上场 → 换蛇纹熊 → 再换回梦歌仙人掌
--       → 每次换人后打开「宝可梦」队伍列表，抓左侧摘要面板；
--       → 第二轮再换蛇纹熊并再打开一次，共 3 次队伍面板观察。
--
-- 默认存档：bug39_oddish_name_v2.sav（与 BUG-39 V2 / BUG-40 同一份主存档副本）。
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")
local api = L.new()

local ADDR_RNG = 0x03004818
local WILD = 0x083786D0
local FIXED_LV13 = 0x002B0D0D   -- min=13 max=13 species=43 (走路草/Oddish)

L.preamble(api)
api.shot("overworld")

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

-- 开场台词 → 行动菜单 → 宝可梦队伍列表。
for _ = 1, 2 do api.tap("A", 4, 60) end
api.shot("action_menu")
api.tap("DOWN", 4, 24)
api.tap("A", 4, 70)
api.burst("party_initial", 10, 8)
api.shot("party_initial_settled")

-- 当前是梦歌仙人掌；列表行是其余 5 只，DOWN 4 到第 4 行蛇纹熊。
for _ = 1, 4 do api.tap("DOWN", 4, 26) end
api.shot("pick_zigzagoon")
api.tap("A", 4, 60)
api.shot("whattodo_zigzagoon")
api.tap("A", 4, 50)
api.burst("confirm_zigzagoon", 12, 8)
api.shot("confirm_zigzagoon_settled")
api.tap("A", 4, 50)
api.burst("recall_zigzagoon", 20, 6)
api.shot("recall_zigzagoon_settled")
api.tap("A", 4, 50)
api.burst("sendout_zigzagoon", 24, 6)
api.shot("sendout_zigzagoon_settled")
api.tap("A", 4, 50)
api.burst("after_zigzagoon", 24, 4)
api.shot("after_zigzagoon_settled")

-- 第一次队伍面板：当前是蛇纹熊，看左侧摘要是否有红点（用户图 3）。
api.tap("DOWN", 4, 24)
api.tap("A", 4, 70)
api.burst("party_after_zigzagoon", 12, 8)
api.shot("party_after_zigzagoon_settled")

-- 换回梦歌仙人掌：当前蛇纹熊，列表行里梦歌仙人掌是第 4 行，DOWN 4。
for _ = 1, 4 do api.tap("DOWN", 4, 26) end
api.shot("pick_cacturne")
api.tap("A", 4, 60)
api.shot("whattodo_cacturne")
api.tap("A", 4, 50)
api.burst("confirm_cacturne", 12, 8)
api.shot("confirm_cacturne_settled")
api.tap("A", 4, 50)
api.burst("recall_cacturne", 20, 6)
api.shot("recall_cacturne_settled")
api.tap("A", 4, 50)
api.burst("sendout_cacturne", 24, 6)
api.shot("sendout_cacturne_settled")
api.tap("A", 4, 50)
api.burst("after_cacturne", 24, 4)
api.shot("after_cacturne_settled")

-- 第二次队伍面板：当前是梦歌仙人掌，看左侧摘要是否有 2 块红点（用户图 4）。
api.tap("DOWN", 4, 24)
api.tap("A", 4, 70)
api.burst("party_after_cacturne", 12, 8)
api.shot("party_after_cacturne_settled")

-- 再换一次蛇纹熊并打开队伍面板，确认多次换人后是否仍干净。
for _ = 1, 4 do api.tap("DOWN", 4, 26) end
api.shot("pick_zigzagoon_2")
api.tap("A", 4, 60)
api.shot("whattodo_zigzagoon_2")
api.tap("A", 4, 50)
api.burst("confirm_zigzagoon_2", 12, 8)
api.shot("confirm_zigzagoon_2_settled")
api.tap("A", 4, 50)
api.burst("recall_zigzagoon_2", 20, 6)
api.shot("recall_zigzagoon_2_settled")
api.tap("A", 4, 50)
api.burst("sendout_zigzagoon_2", 24, 6)
api.shot("sendout_zigzagoon_2_settled")
api.tap("A", 4, 50)
api.burst("after_zigzagoon_2", 24, 4)
api.shot("after_zigzagoon_2_settled")

api.tap("DOWN", 4, 24)
api.tap("A", 4, 70)
api.burst("party_after_zigzagoon_2", 12, 8)
api.shot("party_after_zigzagoon_2_settled")

return api.S