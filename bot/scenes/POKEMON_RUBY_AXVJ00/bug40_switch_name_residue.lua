-- ============================================================================
-- bug40_switch_name_residue.lua — BUG-40：战斗换人后血条名字残留
--
-- 用户 2026-12-06 实机截图：正常遇敌（梦歌仙人掌 Lv5）后，在战斗中换上
-- 蛇纹熊；血条名字显示为「蛇纹熊♀掌 Lv4」——旧 5 字名「梦歌仙人掌」的
-- 末字「掌」残留在新名字右侧。
--
-- 场景：Route110 主存档实际位置（map 0:25, 3:23）DOWN 遇敌；
-- 固定 RNG + 遇敌表为走路草 Lv13，保证两侧同一只。
-- 推进开场台词 → 行动菜单 → 宝可梦 → 队伍列表 → 选蛇纹熊 → 确认替换；
-- 保留换人前后血条的 burst 帧。
--
-- 默认存档：bug39_oddish_name_v2.sav（与 BUG-39 V2 同一份主存档副本）。
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")
local api = L.new()

local ADDR_RNG = 0x03004818
local WILD = 0x083786D0
local FIXED_LV13 = 0x002B0D0D   -- min=13 max=13 species=43 (走路草/Oddish)

L.preamble(api)
api.shot("overworld")

-- 固定 RNG + Route110 land 遇敌表，消除两侧遇敌分叉。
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

-- 开场台词：探针实测第 2 次 A 后落到行动菜单（战斗/背包/宝可梦/逃跑）。
for i = 1, 2 do
    api.tap("A", 4, 60)
end
api.shot("action_menu")

-- 行动菜单：第一项「战斗」→ DOWN 到「宝可梦」→ A 进队伍列表。
api.tap("DOWN", 4, 24)
api.tap("A", 4, 70)
api.burst("party_list", 10, 8)
api.shot("party_list_settled")

-- 战斗队伍列表：当前上场的梦歌仙人掌在左侧摘要面板，列表行是其余 5 只：
-- 菇菇菇 / 蛋 / いYふへそ / 蛇纹熊 / ODDISH。
-- 光标从当前怪开始，按 DOWN 4 次到第 4 行蛇纹熊。
for _ = 1, 4 do api.tap("DOWN", 4, 26) end
api.burst("pick_target", 8, 6)
api.shot("pick_target_settled")

-- 确认替换：A → 「要做什么？」→ A（替换）→ A（はい）
api.tap("A", 4, 60)
api.shot("whattodo")
api.burst("whattodo_burst", 10, 6)
api.tap("A", 4, 50)
api.burst("confirm", 12, 8)
api.shot("confirm_settled")

-- 换宠演出：收回旧宠 + 新宠上场；重点抓新血条名字。
api.tap("A", 4, 50)
api.burst("recall", 20, 6)
api.shot("recall_settled")
api.tap("A", 4, 50)
api.burst("sendout", 24, 6)
api.shot("sendout_settled")
api.tap("A", 4, 50)
api.burst("after_switch", 24, 4)
api.shot("after_switch_settled")

return api.S