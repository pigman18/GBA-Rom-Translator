-- ============================================================================
-- _probe_party_move.lua — 队伍换位后名字残留复现
--   用户存档顺序：梦歌仙人掌(队长) / 蛇纹熊 / 菇菇菇 / 沙漠蜻蜓 / 刺球仙人掌 / 月石
--   用户操作（由截图 8.png 终局反推）：
--     ① 队长(梦歌) 与第 4 格(沙漠蜻蜓) 交换
--     ② 第 4 格(梦歌) 与第 5 格(刺球仙人掌) 交换
--   终局：沙漠蜻蜓(队长) / 蛇纹熊 / 菇菇菇 / 刺球仙人掌 / 梦歌仙人掌 / 月石
--
--   ★ v3：每个关键按键（A 开动作菜单、DOWN 选排序、A 进移动、DOWN 选目标、
--     A 落子）之后都立即逐帧 burst，不放过 1~2 帧的瞬态残字。
--     v2 已证明「落子后到稳定」没有任何名字残留，所以嫌疑集中在
--     菜单/移动光标阶段的瞬时重绘。
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")

-- 当前光标所在格：A 开动作菜单 → DOWN 到「排序」→ A 进移动模式
local function enter_move(api, tag)
    api.tap("A", 4)
    api.burst(tag .. "_menu", 12, 1)
    api.tap("DOWN", 4)
    api.burst(tag .. "_menu_down", 8, 1)
    api.tap("A", 4)
    api.burst(tag .. "_move", 16, 1)
end

local function body(api)
    api.shot("party_before")

    -- ① 队长(梦歌) ↔ 第 4 格(沙漠蜻蜓)：DOWN×3
    enter_move(api, "m1")
    for i = 1, 3 do
        api.tap("DOWN", 4)
        api.burst(string.format("m1_down%d", i), 8, 1)
    end
    api.shot("swap1_dest")
    api.tap("A", 4)
    api.burst("swap1_placed", 40, 1)
    api.wait(30)
    api.shot("after_swap1")

    -- ② 第 4 格(梦歌) ↔ 第 5 格(刺球仙人掌)：DOWN×1
    enter_move(api, "m2")
    api.tap("DOWN", 4)
    api.burst("m2_down1", 8, 1)
    api.shot("swap2_dest")
    api.tap("A", 4)
    api.burst("swap2_placed", 40, 1)
    api.wait(30)
    api.shot("after_swap2")

    -- ③ 光标移回队长格（与用户截图 8.png 同状态），每一步逐帧拍
    for i = 1, 4 do
        api.tap("UP", 4)
        api.burst(string.format("cursor_up%d", i), 8, 1)
    end
    api.wait(40)
    api.shot("cursor_captain")

    -- ④ 退出 → 重进队伍界面：全量重绘后与 cursor_captain 对比
    api.tap("B", 4, 30)
    api.shot("menu_again")
    api.tap("A", 4, 60)
    api.wait(40)
    api.shot("reenter_party")
end

return L.make_scene(L.MENU.POKEMON, "probe_party_move", body)
