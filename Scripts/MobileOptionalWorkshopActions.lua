-- Bind optional workshop mods only when their own action handlers are present.
-- The touch menu provided by Jai-ACS calls functions with no key events.
local optional = GameMain:GetMod("MobileOptionalWorkshopActions")
local actions = {
    {"GreatPainter", "超级符师", "设置与绘符", "GreatPainter"},
    {"MOREPUPPET", "更多的种植", "开局傀儡", "MOREPUPPET"},
    {"NiaoYoo", "更多的种植", "切换建造模式", "QuickBuild"},
    {"NiaoYoo", "更多的种植", "切换快速工作", "QuickWork"},
    {"AutoTreatDamage", "修仙辅助——自动治疗", "自动治疗设置", "AutoTreatDamage"},
    {"PracticeAssister", "修仙辅助——修炼辅助", "修炼辅助设置", "PracticeAssister"},
    {"FaBaoGuiZhen", "法宝自动归阵", "法宝归阵设置", "FaBaoGuiZhenHotKey"},
    {"multiKill", "批量击杀", "处理已选目标", "KillSelectedAnimals"}
}

local function register(menu, row)
    -- The second parameter prevents the game from creating an absent mod.
    local provider = GameMain:GetMod(row[1], true)
    if not provider or not provider.OnHotKey then return end
    local known = menu.data and menu.data:get(row[2])
    if known and known:get(row[3]) then return end
    menu:register(row[2], row[3], function()
        provider:OnHotKey(row[4], "down")
    end)
end

function optional:OnEnter()
    local menu = GameMain:GetMod("Jai_HotkeyAdapter", true)
    if not menu or not menu.register then return end
    for _, row in ipairs(actions) do
        register(menu, row)
    end
end

