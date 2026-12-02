local function addAction(thing, ...)
    return (GameMain.ACSAddAction or thing.AddBtnData)(thing, ...)
end

local function removeAction(thing, ...)
    return (GameMain.ACSRemoveAction or thing.RemoveBtnData)(thing, ...)
end

local guests = GameMain:GetMod("MobileGuestActions")
local catalog = {
    {"宴请访客", "改善访客心情", "cheer"},
    {"收取装备", "请访客放下装备", "gear"},
    {"送客下山", "结束此次来访", "leave"},
    {"招待并送客", "依次招待、收取装备和送客", "all"}
}

local function canHost(person)
    return person and person.ThingType == g_emThingType.Npc and person.IsVistor
        and World.GameMode ~= CS.XiaWorld.g_emGameMode.Fight
end

function guests:Use(person, action)
    if not canHost(person) then return end
    if action == "cheer" or action == "all" then
        for _, mood in ipairs({"Dan_Happiness", "BaseExpect2", "Illusion1", "Magic1", "Tool_PerfectWorld"}) do
            person:AddMood(mood)
        end
    end
    if action == "gear" or action == "all" then
        if person.Equip then person.Equip:UnEquipAll() end
    end
    if action == "leave" or action == "all" then
        person:RemoveModifier("SysVistorModifier")
    end
end

local function showActions(_, person)
    if not canHost(person) then return end
    for _, action in ipairs(catalog) do
        local label, hint, key = action[1], action[2], action[3]
        local command = string.format("GameMain:GetMod('MobileGuestActions'):Use(bind, '%s')", key)
        removeAction(person, label)
        addAction(person, label, "res/Sprs/ui/icon_hand", command, hint, nil)
    end
end

function guests:OnInit()
    GameMain:GetMod("_Event"):RegisterEvent(g_emEvent.SelectNpc, showActions, self)
end
