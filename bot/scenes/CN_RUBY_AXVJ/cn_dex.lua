-- cn_dex.lua — 美版汉化：图鉴列表 / 条目页 / 分布图 / 叫声 / 体型。
--
-- 【汉化版与日版的操作差异（2026-12-04 实测）】
--   日版条目页按 A 直接进地区图；汉化版（美版基底）顶部是一排 tab：
--     页面 / 分布 / 叫声 / 体型 / B 返回
--   必须先用 RIGHT 把 tab 高亮移到目标项，**再按 A 确认**。
--   只按 A 不会有任何反应（ui_sweep 就是因此卡在 0x1E40）。
--   分布图 DISPCNT = 0x7741，与日版相同。
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")
local api = L.new()

local OW, DEX_LIST, DEX_ENTRY, DEX_AREA = 0x7F60, 0x9F40, 0x1E40, 0x7741

L.preamble(api)
api.shot("cn_ow")

-- ① 图鉴列表（列表 + 右侧预览；RIGHT 一次翻 7 行）
L.open_menu_at(api, L.MENU.DEX)
api.shot("cn_dex_menu_on")
api.tap("A", 4, 60)
api.await{ dispcnt = DEX_LIST, timeout = 1500, tag = "dex_list" }
api.burst("cn_dexlist_f", 12, 6)
api.shot("cn_dexlist")

for i = 1, 6 do
    api.tap("DOWN", 4, 30)
    api.shot(string.format("cn_dexlist_dn%d", i))
end
for _ = 1, 6 do api.tap("UP", 4, 20) end
for i = 1, 4 do
    api.tap("RIGHT", 4, 40)
    api.shot(string.format("cn_dexlist_pg%d", i))
end
for _ = 1, 4 do api.tap("LEFT", 4, 30) end
api.shot("cn_dexlist_back")

-- ② 条目页
api.tap("A", 4, 60)
api.await{ dispcnt = DEX_ENTRY, timeout = 1500, tag = "dex_entry" }
api.burst("cn_dexentry_f", 12, 6)
api.shot("cn_dexentry")

-- ③ 分布 tab：RIGHT 一次 → A 确认
api.tap("RIGHT", 4, 50)
api.wait(30)
api.shot("cn_dex_tab_area")
api.tap("A", 4, 60)
api.await{ dispcnt = DEX_AREA, timeout = 1500, tag = "dex_area" }
api.burst("cn_dexarea_f", 16, 8)
api.shot("cn_dexarea")

for i, d in ipairs({ "RIGHT", "RIGHT", "DOWN", "LEFT", "UP" }) do
    api.tap(d, 4, 40)
    api.wait(40)
    api.shot(string.format("cn_dexarea_%d_%s", i, d:lower()))
end

-- ④ B 回条目页 → 叫声 tab（RIGHT ×2 → A）
api.tap("B", 4, 60)
api.await{ dispcnt = DEX_ENTRY, timeout = 1200, tag = "dex_back_entry" }
api.wait(30)
api.shot("cn_dexentry_back")
api.tap("RIGHT", 4, 50)
api.tap("RIGHT", 4, 50)
api.wait(20)
api.shot("cn_dex_tab_cry")
api.tap("A", 4, 60)
api.burst("cn_dexcry_f", 16, 10)
api.wait(60)
api.shot("cn_dexcry")

-- ⑤ 体型 tab（RIGHT ×3 → A）
api.tap("B", 4, 60)
api.wait(40)
api.tap("RIGHT", 4, 50)
api.wait(20)
api.shot("cn_dex_tab_size")
api.tap("A", 4, 60)
api.burst("cn_dexsize_f", 12, 8)
api.wait(40)
api.shot("cn_dexsize")

-- ⑥ 返回 tab（RIGHT ×4 → A）回到列表
api.tap("B", 4, 60)
api.wait(40)
for _ = 1, 4 do api.tap("RIGHT", 4, 50) end
api.wait(20)
api.shot("cn_dex_tab_back")
api.tap("A", 4, 60)
api.wait(60)
api.shot("cn_dex_after_back")

-- ⑦ 回野外
for _ = 1, 8 do api.tap("B", 4, 60) end
api.await{ dispcnt = OW, timeout = 2000, tag = "dex_exit" }
api.wait(30)
api.shot("cn_dex_exit")

return api.S
