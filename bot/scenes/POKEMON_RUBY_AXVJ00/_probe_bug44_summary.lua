-- ============================================================================
-- _probe_bug44_summary.lua — 摘要左卡：标题/昵称裁切 + 技能页球体覆盖
--
-- 用户 2026-12-06 截图（梦歌仙人掌 / 蘑蘑菇）：
--   1) 标题显示「状态梦信息」（应为「宝可梦信息」）；
--      昵称前两字上半截缺失；底部「状态」标签异常。
--   2) 「对战技能」页打开详情后，威力/命中框左侧仍露出半个精灵球；
--      日版同页球体完全被框盖住。
--
-- 场景：START → ポケモン → 队伍首只（梦歌仙人掌）→ 查看能力
--       → 信息页 → RIGHT×2 到「对战技能」→ A 打开详情。
-- 默认存档：bug39_oddish_name_v2.sav。
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")

local function body(api)
    api.burst("party_enter", 10, 6)
    api.shot("party_list")

    -- 首只梦歌仙人掌：A → 查看能力
    api.tap("A", 4, 60)
    api.burst("party_action", 8, 6)
    api.shot("party_action_menu")
    api.tap("A", 4, 130)
    api.burst("summary_enter", 10, 8)
    api.shot("summary_info")

    -- RIGHT×2 → 对战技能页
    for i = 2, 3 do
        api.tap("RIGHT", 4, 45)
        api.burst(string.format("summary_tab%d", i), 10, 6)
        api.shot(string.format("summary_tab%d_settled", i))
    end

    -- 打开详情：观察左卡球体是否被威力/命中框完全盖住
    api.tap("A", 4, 2)
    api.burst("move_detail", 30, 1)
    api.shot("move_detail")

    -- 关详情，回信息页再拍一次左卡
    api.tap("A", 4, 30)
    api.burst("detail_close", 20, 2)
    api.tap("LEFT", 4, 45)
    api.burst("back_info", 10, 6)
    api.shot("back_info")

    for _ = 1, 2 do api.tap("B", 4, 45) end
    api.shot("back_to_party")
end

return L.make_scene(L.MENU.POKEMON, "_probe_bug44_summary", body)