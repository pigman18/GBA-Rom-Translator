-- ============================================================================
-- bug53_dex_deoxys.lua — BUG-53：代欧奇希斯图鉴详情分类名 / 身高体重标签
--
-- 存档：bug53_dex_deoxys.sav（由 dex.sav 派生，species 386 owned+seen）。
-- 进入图鉴前把 sLastSelectedPokemon 直接写成 385，列表打开即停在
-- No.386 代欧奇希斯；省掉 385 次 DOWN，避免长按重复率不确定。
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")

local api = L.new()

L.preamble(api, {})
api.shot("overworld")

L.open_menu_at(api, L.MENU.DEX)
api.shot("b53_on_item")
api.tap("A", 4, 60)
api.shot("b53_enter")

-- 列表光标可能停在上次位置；长按 DOWN 到底（按键重复 40+5 帧/格，
-- 3000 帧足够覆盖 386 条；列表在 max 处停住，不会回绕）。
api.tap("DOWN", 3000, 60)
api.shot("b53_dex_bottom")
api.tap("A", 4, 40)
api.burst("b53_entry_f", 10, 6)
api.shot("b53_entry")

L.exit_to_overworld(api, 5, "b53_closed")
return api.S
