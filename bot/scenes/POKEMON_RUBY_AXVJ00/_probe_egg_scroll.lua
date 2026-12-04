-- ============================================================================
-- _probe_egg_scroll.lua — 蛋页左紫框：验证 BG3 显示是否用了「另一个纵向卷动」
--   进入蛋摘要页稳定后，直接改 BG3HOFS/BG3VOFS 并截图：
--     · 若屏上紫框随 VOFS 变化 → BG3 滚动生效，短框是滚动造成的；
--     · 若屏上纹丝不动 → 0x0400001E 写入被游戏每帧覆盖/不是显示用值。
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")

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

    local function scroll(label, h, v)
        api.poke{
            { addr = 0x0400001C, width = 2, value = h,
              note = "BG3HOFS=" .. h .. " " .. label },
            { addr = 0x0400001E, width = 2, value = v,
              note = "BG3VOFS=" .. v .. " " .. label },
        }
        api.wait(3)
        api.shot(label)
    end

    scroll("scroll_0_0", 0, 0)
    scroll("scroll_16_16", 16, 16)
    scroll("scroll_16_40", 16, 40)
    scroll("scroll_restore", 0x1C10, 0x1C10)
    api.shot("egg_after")
end

return L.make_scene(L.MENU.POKEMON, "probe_egg_scroll", body)