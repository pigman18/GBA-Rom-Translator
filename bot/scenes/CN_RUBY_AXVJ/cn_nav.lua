-- cn_nav.lua — 美版汉化：只跑ポケナビ段（从 ui_sweep ④ 摘出）。
-- 图鉴地区图段在 CN ROM 上会超时，本场景跳过图鉴。
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")
local api = L.new()

local OW, NAV = 0x7F60, 0x3F40

local function to_overworld(tag)
    for _ = 1, 6 do api.tap("B", 4, 40) end
    api.await{ dispcnt = OW, timeout = 1500, tag = tag .. "_ow" }
    api.wait(30)
    api.shot(tag .. "_overworld")
end

local function menu_enter(index)
    L.open_menu_at(api, index)
    api.tap("A", 4, 60)
end

L.preamble(api)
api.shot("cn_ow")

menu_enter(L.MENU.NAV)
api.await{ dispcnt = NAV, timeout = 2000, tag = "nav_open" }
api.burst("ui_nav_boot_f", 16, 8)
api.wait(60)
api.shot("ui_nav_home")

local function nav_back(tag, backs)
    for _ = 1, backs do api.tap("B", 2, 60) end
    api.await{ dispcnt = NAV, timeout = 1200, tag = tag .. "_main" }
    api.wait(40)
    api.shot(tag .. "_back_home")
end

local function nav_enter(tag, body)
    api.shot(tag .. "_on")
    api.tap("A", 4, 90)
    api.burst(tag .. "_enter_f", 12, 8)
    api.wait(70)
    api.shot(tag .. "_screen")
    if body then body() end
end

local function nav_next()
    api.tap("DOWN", 2, 60)
    api.wait(20)
end

-- ① コンディション
nav_next()
nav_enter("ui_navcond", function()
    api.tap("DOWN", 2, 60)
    api.shot("ui_navcond_sub_dn")
    api.tap("UP", 2, 60)
    api.wait(20)
    api.tap("A", 4, 80)
    api.burst("ui_navcond_list_f", 10, 8)
    api.wait(60)
    api.shot("ui_navcond_list")
    api.tap("DOWN", 2, 60)
    api.shot("ui_navcond_list_dn")
    api.tap("B", 2, 60)
    api.shot("ui_navcond_sub_back")
    api.wait(30)
end)
nav_back("ui_navcond", 1)

-- ③ row4 トレーナーアイ
nav_next()
nav_enter("ui_navtr", function()
    for i = 2, 4 do
        api.tap("DOWN", 2, 60)
        api.shot(string.format("ui_navtr_%d", i))
    end
    for _ = 1, 3 do api.tap("UP", 2, 60) end
    api.wait(20)
    api.shot("ui_navtr_top")
    api.tap("A", 4, 90)
    api.burst("ui_navtr_detail_f", 14, 8)
    api.wait(30)
    api.shot("ui_navtr_detail")
    for i, k in ipairs({ "RIGHT", "RIGHT", "LEFT" }) do
        api.tap(k, 2, 60)
        api.burst(string.format("ui_navtr_sw%d_f", i), 6, 5)
        api.shot(string.format("ui_navtr_sw%d", i))
    end
    api.tap("DOWN", 2, 60)
    api.shot("ui_navtr_detail_dn")
    api.tap("B", 2, 60)
    api.shot("ui_navtr_detail_back")
    api.wait(30)
end)
nav_back("ui_navtr", 1)

-- ④ きんりぼん
nav_next()
nav_enter("ui_navrib", function()
    for i = 1, 3 do
        api.tap("DOWN", 2, 60)
        api.shot(string.format("ui_navrib_dn%d", i))
    end
    for _ = 1, 3 do api.tap("UP", 2, 60) end
    api.wait(20)
    api.shot("ui_navrib_top")
    api.tap("A", 4, 90)
    api.burst("ui_navrib_detail_f", 10, 8)
    api.wait(50)
    api.shot("ui_navrib_detail")
    api.tap("B", 2, 60)
    api.shot("ui_navrib_detail_back")
    api.wait(30)
end)
nav_back("ui_navrib", 1)

-- ⑤ row6 スイッチオフ
nav_next()
api.shot("ui_nav_off_on")

-- ⑥ row1 ポケナビマップ
nav_next()
nav_enter("ui_navmap", function()
    for i, d in ipairs({ "RIGHT", "RIGHT", "DOWN", "LEFT", "UP" }) do
        api.tap(d, 2, 60)
        api.burst(string.format("ui_navmap_%s%d_f", d:lower(), i), 6, 5)
        api.shot(string.format("ui_navmap_%s%d", d:lower(), i))
    end
end)
api.tap("B", 2, 60)
to_overworld("ui_nav")

api.await{ dispcnt = OW, timeout = 800, tag = "ui_end" }
api.shot("ui_end")

return api.S
