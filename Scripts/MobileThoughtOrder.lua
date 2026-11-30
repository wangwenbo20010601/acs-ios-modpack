local order = GameMain:GetMod("MobileThoughtOrder")

local function rankByName()
    local names = {}
    local position = 0
    for _, entry in pairs(CS.XiaWorld.HumanoidEvolutionMgr.Instance.Fragments.ForEachKey) do
        position = position + 1
        names[tostring(entry.Name)] = position
    end
    return names
end

local function arrange(items, ranks)
    if not items or items.Count < 2 then return end
    local sorted = {}
    for slot = 0, items.Count - 1 do
        local item = items[slot]
        local fragments = item.frags
        -- Some modded fragments have no first entry.
        local ok, kind = pcall(function() return fragments[0] end)
        sorted[slot + 1] = {value = item, rank = ok and ranks[tostring(kind)] or math.huge, slot = slot}
    end
    table.sort(sorted, function(a, b)
        if a.rank == b.rank then return a.slot < b.slot end
        return a.rank < b.rank
    end)
    for i, row in ipairs(sorted) do
        items[i - 1] = row.value
    end
end

local function windowChanged(_, thing, event)
    if not event or event[1] ~= 1 or event[0] ~= CS.Wnd_A2HCreateAgg.Instance then return end
    local ranks = rankByName()
    for _, animal in pairs(Map.Things:GetPlayerActiveNpcs(g_emNpcRaceType.Animal)) do
        local mind = animal.A2H
        if mind then
            arrange(mind.thinkFrags, ranks)
            arrange(mind.thinkFragCaches, ranks)
        end
    end
end

function order:OnInit()
    GameMain:GetMod("_Event"):RegisterEvent(g_emEvent.WindowEvent, windowChanged, self)
end
