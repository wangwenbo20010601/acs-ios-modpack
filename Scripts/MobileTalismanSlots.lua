local expansion = GameMain:GetMod("MobileTalismanSlots")
local privateField = "_FuThingActiveList"
local lastRepairError

local function currentMap()
    local x = CS.XiaWorld
    local w = x.World.Instance
    local modes = x.g_emGameMode
    if w and (w.GameMode == modes.Normal or w.GameMode == modes.HardCore) then return w.map end
end

local function talismanSlots()
    local equip = CS.XiaWorld.g_emEquipType
    return {equip.Fu1, equip.Fu2, equip.Fu3, equip.Fu4, equip.Fu5, equip.Fu6}
end

local function manage(npc, map)
    return map and npc and npc.IsValid and npc.map == map and npc.ThingType == g_emThingType.Npc
        and npc.Camp == g_emFightCamp.Player and not npc.IsPuppet and not npc.IsCorpse and not npc.IsDeath
        and npc.Equip
end

local function activeList(equip)
    local ok, list = pcall(function() return equip[privateField] end)
    if ok and list then return list end
    if xlua and xlua.access then
        ok, list = pcall(xlua.access, equip, privateField)
        if ok and list then return list end
    end
    local flags = CS.System.Reflection.BindingFlags.__CastFrom(36) -- Instance | NonPublic
    local field = assert(equip:GetType():GetField(privateField, flags), "符咒激活记录不可用")
    return assert(field:GetValue(equip), "无法读取符咒激活记录")
end

local function repair(equip, slots)
    local list = activeList(equip)
    local seen, remove = {}, {}
    -- The native limit uses the list length, while the UI tests for membership.
    -- Preserve the original order and edit only the slot list; the game owns the effects.
    for i = 0, Lib.ToNumber(list.Count) - 1 do
        local index = Lib.ToNumber(list[i])
        local slot = slots[index - 100]
        local item = slot and equip:GetEquip(slot)
        if not item or not item.IsValid or seen[index] then
            remove[#remove + 1] = i
        else
            seen[index] = true
        end
    end
    for i = #remove, 1, -1 do list:RemoveAt(remove[i]) end
end

local function update(npc, map, equipped)
    local equip = manage(npc, map)
    if not equip then return end
    local slots = talismanSlots()
    local ok, why = pcall(repair, equip, slots)
    if not ok and tostring(why) ~= lastRepairError then
        lastRepairError = tostring(why)
        print("[MobileTalismanSlots] " .. lastRepairError)
    end

    local missing = 3 - Lib.ToNumber(npc.AddActiveFuCount)
    if missing > 0 then npc:SetAddActiveFuCount(missing) end

    if not equipped or not equipped.IsValid then return end
    for i, slot in ipairs(slots) do
        if equip:GetEquip(slot) == equipped then
            if not equip:CheackFuThingActive(100 + i) then
                equip:ActiveItemThing(equipped, slot, false, false)
            end
            return
        end
    end
end

local function onSelect(_, npc)
    update(npc, currentMap())
end

local function onEquip(_, npc, args)
    if not args or (args.Length and Lib.ToNumber(args.Length) < 2) or not args[1] then return end
    local state = Lib.ToNumber(args[1])
    if state == 1 then
        update(npc, currentMap(), args[0])
    elseif state == 2 or state == 3 then
        update(npc, currentMap())
    end
end

function expansion:OnEnter()
    if xlua and xlua.private_accessible then
        pcall(function() xlua.private_accessible(CS.XiaWorld.NpcEquipData) end)
    end
    local event = GameMain:GetMod("_Event")
    event:RegisterEvent(g_emEvent.SelectNpc, onSelect, self)
    event:RegisterEvent(g_emEvent.EquipUpdate, onEquip, self)
end

function expansion:OnAfterLoad()
    local map = currentMap()
    local npcs = map and map.Things:GetNpcsLua(nil)
    if not npcs then return end
    for i = 0, Lib.ToNumber(npcs.Count) - 1 do update(npcs[i], map) end
end

function expansion:OnLeave()
    local event = GameMain:GetMod("_Event")
    event:UnRegisterEvent(g_emEvent.SelectNpc, self)
    event:UnRegisterEvent(g_emEvent.EquipUpdate, self)
    lastRepairError = nil
end
