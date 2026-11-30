local expansion = GameMain:GetMod("MobileTalismanSlots")

local function topUp(_, person)
    if not person or person.ThingType ~= g_emThingType.Npc then return end
    if person.Camp ~= g_emFightCamp.Player or person.IsPuppet then return end
    local missing = 3 - person.AddActiveFuCount
    if missing > 0 then
        person:SetAddActiveFuCount(missing)
    end
end

function expansion:OnInit()
    GameMain:GetMod("_Event"):RegisterEvent(g_emEvent.SelectNpc, topUp, self)
end
