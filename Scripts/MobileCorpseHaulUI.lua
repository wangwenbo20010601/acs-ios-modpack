local ui = GameMain:GetMod("ACSCorpseHaulUI")
local legacyTitle = "自动搬运尸体"

-- Earlier shortcuts can still invoke the old module. Keep one settings flow.
function ui:Open()
    local menu = GameMain:GetMod("ACSAutoWorkMenu", true)
    if menu then return menu:Open() end
end

local function removeLegacyAction(_, npc)
    if not npc or not npc.IsValid then return end
    local remove = GameMain.ACSRemoveAction or npc.RemoveBtnData
    remove(npc, legacyTitle)
end

function ui:OnEnter()
    GameMain:GetMod("_Event"):RegisterEvent(g_emEvent.SelectNpc, removeLegacyAction, self)
end

function ui:OnLeave()
    GameMain:GetMod("_Event"):UnRegisterEvent(g_emEvent.SelectNpc, self)
end
