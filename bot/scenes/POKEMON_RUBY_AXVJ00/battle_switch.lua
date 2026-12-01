-- ============================================================================
-- battle_switch.lua — 战斗中换宠（替换上场）全流程逐帧对比
--
-- 【用户需求（2026-11-28）】
--   新增场景：选择其他宠物进行替换。已知要查的问题：
--     1. 换宠过程有符号错误
--     2. 「XXX上场了」里残留之前的宠物名
--     3. 三角符号 BUG
--   并要求 origin / translated 逐帧对比，不偷懒看图。
--
-- 【流程（Gen3 战斗内换宠）】
--   战斗 → 按 A 走过开场台词 → 行动菜单选「ポケモン」(第 2 项)
--        → 队伍列表选第 2 只 → 「はい」(确认替换) → 原宠收回 + 新宠上场
--
-- 【相关文本模板（静态确认，见 work/_fix_switch.py 头注释）】
--   收回：0x083DBE4B `\00\nもどれ！`            -> `\00\n回来！`
--        0x083DBE3D `\00 もういい！\nもどれ！`
--   上场：0x083DBDCA `\1Fは\n\00を くりだした！`
--        0x083DBDBB `\1Dは\n\00を くりだした！`  -> `\00派出了！`
--        0x083DBDEF `ゆけっ！ \00！`             -> `去吧！\00！`
--
-- 【用法】
--   BOT_SPECIES=354 BOT_LEVEL=25 python bot/run.py POKEMON_RUBY_AXVJ00 battle_switch \
--     --save roms/outputs/POKEMON_RUBY_AXVJ00_translated.sav \
--     --origin work/_us_cn.gba --translated roms/outputs/POKEMON_RUBY_AXVJ00_translated.gba
-- ============================================================================

local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")
local api = L.new()

-- 遇敌表按运行侧区分（origin 与产物布局不同）
local WILD
if os.getenv("BOT_SIDE") == "origin" then
    WILD = tonumber(os.getenv("BOT_WILD_TABLE") or "") or 0x0839C838
else
    WILD = tonumber(os.getenv("BOT_WILD_TABLE") or "") or 0x083786D0
end
local SPECIES = tonumber(os.getenv("BOT_SPECIES") or "") or 354   -- 负电拍拍
local LEVEL   = tonumber(os.getenv("BOT_LEVEL") or "") or 25

L.preamble(api)
api.shot("sw_ov")

-- ── 遇敌表 12 槽全固定同一只，消除 RNG 选槽 ─────────────────────────────────
local word = (SPECIES << 16) | (LEVEL << 8) | LEVEL
local cells = {}
for i = 0, 11 do
    cells[#cells + 1] = { addr = WILD + i * 4, width = 4, value = word,
                          note = "s" .. i }
end
api.pokecart(cells)

-- ── 香甜气息强制遇敌 ───────────────────────────────────────────────────────
L.open_menu_at(api, L.MENU.POKEMON)
api.tap("A", 4, 90)
api.burst("sw_party", 6, 6)
for i = 1, 5 do api.tap("DOWN", 4, 26) end
api.tap("A", 4, 70)
api.shot("sw_action_menu")
api.tap("A", 4, 70)
api.burst("sw_cast", 8, 6)

-- ── 转场 ───────────────────────────────────────────────────────────────────
api.await{ any_of = { 0x0000, 0xBF40 }, timeout = 900, tag = "battle" }
api.burst("sw_transition", 20, 8)

-- ── 开场台词（野生的 XXX 出现了 / 去吧！XXX）──────────────────────────────
for i = 1, 3 do
    api.tap("A", 4, 40)
    api.burst(string.format("sw_intro%d", i), 10, 8)
end

-- ── ★ 把对手和我的「isBadEgg」标记置 1（2026-11-30）────────────────────
--   验证「坏手」BUG：mon+0x13 的 bit0=1 时 GetMonData(NICKNAME) 走蛋分支，
--   原版只拷 5 字节（日文专用），中文「坏蛋」8 字节会被切成半个字。
--   这里强制让双方都变坏蛋，稳定复现该分支。
--   仅在 BOT_FORCE_EGG=1 时启用（默认不影响正常采集）。
if os.getenv("BOT_FORCE_EGG") == "1" then
    api.poke{
        { addr = 0x03004290 + 0x00 + 0x13, width = 1, value = 0x07, note = "我方 isBadEgg=1" },
        { addr = 0x03004290 + 0x64 + 0x13, width = 1, value = 0x07, note = "对手 isBadEgg=1" },
    }
    api.wait(30)
    api.shot("sw_egg_poked")
end

-- ── 行动菜单：★ 选「ポケモン」触发换宠 ────────────────────────────────────
--   ⚠ 2026-11-28 实测：开场台词推完，游戏**直接落在招式列表**（不是行动菜单）。
--     证据：run 20261128T055142 帧 067 底部已是「抓/啄/二连踢/火焰踢」，
--     光标在「抓」；此时按 DOWN 只会在招式里移动，永远不会换宠。
--     正确做法：先按 B 退回行动菜单（たたかう/バッグ/ポケモン/にげる），
--     再 DOWN 到「ポケモン」，再 A 进队伍列表。
--     battle_full.lua 也是这个用法（`api.tap("B")` 退出招式列表回主菜单）。
api.tap("B", 4, 40)                  -- 退出招式列表 → 行动菜单
api.shot("sw_back_to_action")
api.tap("DOWN", 4, 24)               -- たたかう → ポケモン
api.shot("sw_menu_pokemon")
api.tap("A", 4, 70)                  -- 进队伍列表
api.burst("sw_party_list", 10, 8)
api.shot("sw_party_list_settled")

-- ── 队伍列表：选第 2 只（第 1 只是当前上场的那只）──────────────────────────
api.tap("DOWN", 4, 26)
api.burst("sw_pick2", 8, 6)
api.shot("sw_pick2_settled")

-- ── ★ 按 A 弹出「要做什么？」确认菜单（用户截图 2026-11-30 那句话）──────
--   用户实测：队伍列表按 A → 底部出现「要做什么？」+ 右侧「替换/查看能力/取消」。
--   这一步是本次要修的标点 BUG 现场，必须单独 dump。
api.tap("A", 4, 60)
api.shot("sw_whattodo")          -- ★ dump：确认菜单那一帧
-- ★ dump 换人界面「要做什么？」窗口全貌（BUG：末字 3D 渲染成碎片）
if api.probe then
    api.probe{ addr = 0x0202E658, len = 0x24, tag = "party_win" }
end
api.burst("sw_whattodo_burst", 10, 6)

-- ── 确认替换：「はい」 ────────────────────────────────────────────────────
api.tap("A", 4, 50)
api.burst("sw_confirm", 12, 8)
api.shot("sw_confirm_settled")

-- ── ★ 换宠演出：原宠收回 + 新宠上场（核心比对段）────────────────────────
api.tap("A", 4, 50)
api.shot("sw_recall_start")         -- ★ dump：抓换宠开始瞬间的 RAM（查对手名变「坏手」）
api.burst("sw_recall", 20, 6)       -- 「XXX，回来！」
api.shot("sw_recall_settled")

api.tap("A", 4, 50)
api.burst("sw_sendout", 24, 6)      -- 「去吧！XXX！」「XXX 派出了 YYY！」
api.shot("sw_sendout_settled")

api.tap("A", 4, 50)
api.burst("sw_after", 16, 6)        -- 上场后的行动菜单
api.shot("sw_after_settled")

return api.S
