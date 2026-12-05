-- ============================================================================
-- _probe_hp_slash.lua — 进队伍界面后立刻拍一帧，用 GRID_DIAG 版 ROM 抓
--   「第 6 格 HP 斜杠残留红点」的绘制记录（RAM 0x0203E000 环形日志）。
--   本场景只用于定位，不提交。
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")

local function body(api)
    api.wait(60)
    api.shot("party_slash")
end

return L.make_scene(L.MENU.POKEMON, "probe_hp_slash", body)
