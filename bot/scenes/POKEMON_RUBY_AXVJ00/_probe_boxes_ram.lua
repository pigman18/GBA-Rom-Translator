-- ============================================================================
-- _probe_boxes_ram.lua — 读档后 dump EWRAM，确认「补全 sav」的 386 只已进内存
-- 用标准 Route118 基础存档（各场景通用、读档可靠）。只做 preamble + 一张 shot，
-- 然后离线扫描该 shot 的 ram.bin 里是否出现我们注入的 unique PID。
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")
local api = L.new()
L.preamble(api)
api.shot("boxes_ov")
return api.S
