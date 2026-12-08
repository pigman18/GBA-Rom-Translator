-- ============================================================================
-- _probe_egg_panel.lua — 蛋页左侧紫色栏下延验收（停留 >120 帧）
--   probe_egg_panel.sav：队伍第 3 格是蛋（slot index 2）。
--   先连拍进页转场，再等待/连拍，最后 shot 带五件套。
--   判据：蛋页稳定后左侧紫色栏应到 y151，精灵球落在紫色上，
--        蛋名「蛋」仍在左上原位（不得挪到球行）。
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
    api.burst("summary_enter", 24, 4)
    api.shot("egg_a")
    -- 诊断：EGG_POKE=1 时从 bot 直接往 BG3 写同样的紫色面板，
    -- 用来判断「屏上不显示」是游戏每帧回写，还是 VRAM 根本没上屏。
    if os.getenv("EGG_POKE") == "1" then
        local w = {}
        local function put(tx, ty, v)
            w[#w + 1] = { addr = 0x0600E000 + (ty * 32 + tx) * 2,
                          width = 2, value = v, note = "egg panel poke" }
        end
        for ty = 15, 17 do
            put(0, ty, 0x001F)
            for tx = 1, 8 do put(tx, ty, 0x0014) end
            put(9, ty, 0x001C)
        end
        put(0, 18, 0x080F)
        for tx = 1, 8 do put(tx, 18, 0x081A) end
        put(9, 18, 0x080C)
        api.poke(w)
        -- EGG_POKE_EVERY=1：每帧都写一次，看屏上是否最终变紫；
        -- 每次 poke 日志的「旧值」还能判断游戏是否在帧内把紫色覆盖回去。
        if os.getenv("EGG_POKE_EVERY") == "1" then
            for _ = 1, 30 do
                api.poke(w)
                api.wait(1)
            end
        end
        -- EGG_POKE_BROWN=1：把 15..17 行刷成棕色（0x0001），
        -- 用「棕色出现在屏上哪一段」直接反推 BG3 的纵向卷动。
        if os.getenv("EGG_POKE_BROWN") == "1" then
            local b = {}
            for ty = 15, 17 do
                for tx = 0, 9 do
                    b[#b + 1] = { addr = 0x0600E000 + (ty * 32 + tx) * 2,
                                  width = 2, value = 0x0001, note = "egg brown probe" }
                end
            end
            for _ = 1, 20 do
                api.poke(b)
                api.wait(1)
            end
        end
    end
    api.wait(120)
    api.burst("egg_stay", 32, 4)
    api.shot("egg_b")
    api.wait(60)
    api.burst("egg_stay2", 16, 4)
    api.shot("egg_c")
end

return L.make_scene(L.MENU.POKEMON, "probe_egg_panel", body)
