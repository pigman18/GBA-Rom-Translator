-- ============================================================================
-- _show_boxes386.lua — 补全 sav 验收：读档 → 直接在 PC 前开盒子看内容
-- 用「站在 Mauville PC 前」的存档当 --save（10:5, pos 10,2），不需要传送术。
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")
local api = L.new()

L.preamble(api)
api.shot("bx_start")

-- 站在电脑前：A 打开电脑菜单 → 真由美的电脑 → 连接/载入消息 → 四项主菜单
api.tap("A", 6, 50)
api.burst("bx_pcmenu_f", 12, 8)
api.shot("bx_pcmenu")
api.tap("A", 6, 50)
api.shot("bx_connect")
api.tap("A", 6, 50)
api.shot("bx_load")
api.tap("A", 6, 60)
api.shot("bx_main")

-- 有时「调出了…」消息多一帧，先按一次 A 兜住再进菜单
api.tap("A", 6, 60)
api.shot("bx_main2")

-- 第 3 项「整理盒子」→ 盒子网格
api.tap("DOWN", 4, 24)
api.tap("DOWN", 4, 24)
api.shot("bx_on_organize")
api.tap("A", 6, 60)
api.burst("bx_box_f", 24, 6)
api.shot("bx_box1")

api.tap("RIGHT", 2, 30)
api.shot("bx_r1")
api.tap("DOWN", 2, 30)
api.shot("bx_d1")
api.tap("DOWN", 2, 30)
api.shot("bx_d2")

return api.S