-- ============================================================================
-- _probe_egg_paint.lua — 蛋页左紫框：BG3 map 写入到底上不上屏
--   稳定后依次把 ty15..17 的 map 项改成棕色 / 紫色 / 另一调色板，各等 2 帧截图。
--   判据：若屏上跟着变 → map 生效，短框是游戏在帧内又改回去；
--         若屏上纹丝不动 → 屏上那块不是 0xE000 这段 map 画的。
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")

local function panel(pal)
    local w = {}
    for ty = 15, 17 do
        w[#w + 1] = { addr = 0x0600E000 + (ty * 32 + 0) * 2, width = 2,
                      value = 0x001F, note = "panel row" }
        for tx = 1, 8 do
            w[#w + 1] = { addr = 0x0600E000 + (ty * 32 + tx) * 2, width = 2,
                          value = 0x0014, note = "panel row" }
        end
        w[#w + 1] = { addr = 0x0600E000 + (ty * 32 + 9) * 2, width = 2,
                      value = 0x001C, note = "panel row" }
    end
    if pal then
        for _, e in ipairs(w) do e.value = e.value + pal end
    end
    return w
end

local function body(api)
    api.burst("party_enter", 10, 6)
    api.shot("party_list")
    for _ = 1, 2 do api.tap("DOWN", 4, 30) end
    api.shot("party_sel")
    api.tap("A", 4, 60)
    api.burst("party_action", 8, 6)
    api.shot("party_action_menu")
    api.tap("A", 4, 130)
    api.burst("summary_enter", 30, 4)
    api.shot("egg_stable")

    -- 先把三行刷成棕色（和原版短框下方同色），等 2 帧
    local brown = {}
    for ty = 15, 17 do
        for tx = 0, 9 do
            brown[#brown + 1] = { addr = 0x0600E000 + (ty * 32 + tx) * 2,
                                  width = 2, value = 0x0001, note = "brown row" }
        end
    end
    api.poke(brown)
    api.wait(2)
    api.shot("rows_brown")

    api.poke(panel(nil))
    api.wait(2)
    api.shot("rows_purple")

    api.poke(panel(0x3000))   -- 调色板 3 的紫色（若上屏会是另一种颜色）
    api.wait(2)
    api.shot("rows_pal3")

    api.poke(panel(nil))
    api.wait(2)
    api.shot("egg_after")
end

return L.make_scene(L.MENU.POKEMON, "probe_egg_paint", body)