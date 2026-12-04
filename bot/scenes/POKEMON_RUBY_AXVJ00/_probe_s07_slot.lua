-- ============================================================================
-- _probe_s07_slot.lua — S07 验收：按 S07_SLOT 打开队伍第 N 格摘要信息页
-- 用途：验证不同等级位数（Lv4/Lv13/Lv100）和 ♂/♀ 的 C 行位置/颜色。
--   S07_SLOT=0..5，环境变量由 run.py 透传。
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")

local function body(api)
    local slot = tonumber(os.getenv("S07_SLOT") or "5")
    local menu_down = tonumber(os.getenv("S07_MENU_DOWN") or "0")
    api.burst("party_enter", 10, 6)
    api.shot("party_list")
    for _ = 1, slot do api.tap("DOWN", 4, 30) end
    api.shot("party_sel")
    api.tap("A", 4, 60)
    api.burst("party_action", 8, 6)
    api.shot("party_action_menu")
    -- 队伍动作菜单第一项可能是野外技能（如 あまいかおり/Cut/Rock Smash），
    -- 需按 S07_MENU_DOWN 次 DOWN 才落到「查看能力」。
    for i = 1, menu_down do
        api.tap("DOWN", 4, 25)
        api.shot("action_down" .. i)
    end
    api.shot("action_final")
    api.tap("A", 4, 130)
    api.burst("summary_enter", 10, 8)
    api.shot("summary_ability")
end

return L.make_scene(L.MENU.POKEMON, "probe_s07_slot", body)
