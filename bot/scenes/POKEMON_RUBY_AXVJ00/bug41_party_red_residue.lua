-- ============================================================================
-- bug41_party_red_residue.lua — BUG-41：队伍/摘要面板红字/红点残留
--
-- 用户 2026-12-06 实机截图：战斗换人后打开宝可梦队伍，左侧摘要面板在
-- 蛇纹熊/梦歌仙人掌的 Lv/性别行附近残留红色像素（旧 Lv/性别/状态字）。
-- 本场景只做野外队伍菜单的静态复现：打开 START → ポケモン，上下移动光标，
-- 逐帧抓左侧摘要面板，确认红点是否只靠切换光标即可复现。
--
-- 默认存档：bug39_oddish_name_v2.sav（与 BUG-39 V2 同一份主存档副本）。
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")
local api = L.new()

L.preamble(api)
api.shot("overworld")

-- 打开 START 菜单并进入宝可梦队伍列表。
L.open_menu_at(api, L.MENU.POKEMON)
api.shot("menu_on_pokemon")
api.tap("A", 4, 60)
api.burst("party_open", 12, 6)
api.shot("party_open_settled")

-- 队伍顺序（用户截图）：菇菇菇 / 蛋 / 蛇纹熊 / 梦歌仙人掌 / ODDISH。
-- 从当前光标向上、向下各走几格，覆盖 5 只怪的摘要面板。
for i = 1, 4 do
    api.tap("UP", 4, 26)
    api.burst(string.format("party_up%d", i), 6, 6)
    api.shot(string.format("party_up%d_settled", i))
end
for i = 1, 4 do
    api.tap("DOWN", 4, 26)
    api.burst(string.format("party_down%d", i), 6, 6)
    api.shot(string.format("party_down%d_settled", i))
end

-- 回到队伍，按 B 退出，不改存档。
api.tap("B", 4, 40)
api.shot("back_to_menu")
api.tap("B", 4, 60)
api.shot("back_to_field")

return api.S