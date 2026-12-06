-- ============================================================================
-- bug41_party_after_switch.lua — BUG-41：换人后打开队伍，看左侧摘要红点
--
-- 用户 2026-12-06 截图（mGBA 帧 6523）：战斗换上蛇纹熊后，打开宝可梦队伍，
-- 左侧摘要面板在 Lv/性别行附近有红色像素。本场景只做一次换人（梦歌仙人掌
-- → 蛇纹熊），然后在行动菜单打开宝可梦队伍，抓摘要面板。
--
-- 默认存档：bug39_oddish_name_v2.sav。
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")
local api = L.new()

local ADDR_RNG = 0x03004818
local WILD = 0x083786D0
local FIXED_LV13 = 0x002B0D0D

-- 队伍列表已打开（当前怪在左侧摘要，列表行是其余 5 只）时：
-- DOWN 4 选目标（第 4 行 = 蛇纹熊/梦歌仙人掌，取决于当前怪）→ 换人
-- → 招式列表 B 回行动菜单 → DOWN 到宝可梦 → 再开队伍 → 抓摘要面板。
local function switch_and_open_party(tag, downs)
    for _ = 1, downs do api.tap("DOWN", 4, 26) end
    api.shot("pick_" .. tag)
    api.tap("A", 4, 60)
    api.shot("whattodo_" .. tag)
    api.tap("A", 4, 50)
    api.burst("confirm_" .. tag, 12, 8)
    api.shot("confirm_" .. tag .. "_settled")
    api.tap("A", 4, 50)
    api.burst("recall_" .. tag, 20, 6)
    api.shot("recall_" .. tag .. "_settled")
    api.tap("A", 4, 50)
    api.burst("sendout_" .. tag, 24, 6)
    api.shot("sendout_" .. tag .. "_settled")
    api.tap("A", 4, 50)
    api.burst("move_list_" .. tag, 12, 6)
    api.shot("move_list_" .. tag .. "_settled")
    api.tap("B", 4, 40)
    api.shot("back_to_action_" .. tag)
    api.tap("DOWN", 4, 24)
    api.tap("A", 4, 70)
    api.burst("party_" .. tag, 12, 8)
    api.shot("party_" .. tag .. "_settled")
end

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

-- ★ 只固定对手招式（不碰玩家 HP/队伍）：敌方 battler1 的 4 招全改成
--   香甜气息（230）/PP 30，避免吸取把蛇纹熊打残、打断多次换人。
--   gBattleMons=0x020247E0，battler1=+0x58；moves=+0x0C，PP=+0x24。
local ENEMY_MOVES = {
    { addr = 0x02024844, width = 2, value = 0x00E6, note = "enemy move0" },
    { addr = 0x02024846, width = 2, value = 0x00E6, note = "enemy move1" },
    { addr = 0x02024848, width = 2, value = 0x00E6, note = "enemy move2" },
    { addr = 0x0202484A, width = 2, value = 0x00E6, note = "enemy move3" },
    { addr = 0x0202485C, width = 1, value = 30, note = "enemy pp0" },
    { addr = 0x0202485D, width = 1, value = 30, note = "enemy pp1" },
    { addr = 0x0202485E, width = 1, value = 30, note = "enemy pp2" },
    { addr = 0x0202485F, width = 1, value = 30, note = "enemy pp3" },
}
api.poke(ENEMY_MOVES)

for i = 1, 2 do
    api.tap("A", 4, 60)
    if i == 1 then api.poke(ENEMY_MOVES) end
end
api.shot("action_menu")
api.tap("DOWN", 4, 24)
api.tap("A", 4, 70)
api.burst("party_initial", 10, 8)
api.shot("party_initial_settled")

-- 当前梦歌仙人掌 → DOWN 4 选蛇纹熊
for _ = 1, 4 do api.tap("DOWN", 4, 26) end
api.shot("pick_zigzagoon")
api.tap("A", 4, 60)
api.shot("whattodo")
api.tap("A", 4, 50)
api.burst("confirm", 12, 8)
api.shot("confirm_settled")
api.tap("A", 4, 50)
api.burst("recall", 20, 6)
api.shot("recall_settled")
api.tap("A", 4, 50)
api.burst("sendout", 24, 6)
api.shot("sendout_settled")
api.tap("A", 4, 50)
api.burst("after_switch", 24, 4)
api.shot("after_switch_settled")

-- 换人完成后游戏落在招式列表（蛇纹熊有招）；先 B 退回行动菜单，
-- 再 DOWN 到「宝可梦」打开队伍看左侧摘要（用户图 3）。
api.tap("B", 4, 40)
api.shot("back_to_action")
api.tap("DOWN", 4, 24)
api.tap("A", 4, 70)
api.burst("party_after_switch", 12, 8)
api.shot("party_after_switch_settled")

-- 多换两次：蛇纹熊 → 梦歌仙人掌 → 蛇纹熊，每次都再开队伍抓摘要。
switch_and_open_party("cacturne", 4)
switch_and_open_party("zigzagoon_3", 4)

return api.S