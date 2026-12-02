local hunt = GameMain:GetMod("ACSWildHunt")
local title = "一键击杀小动物"
local wild = {Rabbit=true, Chicken=true, Wolf=true, Snake=true, Boar=true, Bear=true,
    Turtle=true, Frog=true, Cat=true, Cattle=true, Tiger=true, Panda=true}
local queue, active, finished = {}, nil, false
local tickTime, scanTime, dirty, scanWarning, entered = 0, 0, true, false, false

local function number(v) return type(v) == "number" and v or Lib.ToNumber(v) end
local function currentMap()
    local worldType = CS.XiaWorld.World
    return worldType and worldType.Instance and worldType.Instance.map
end
local function manager()
    local thingType = CS.XiaWorld.ThingMgr
    return thingType and thingType.Instance
end
local function message(text) world:ShowMsgBox(text, title) end
local function hunter(n, map)
    return n and n.IsValid and n.map == map and n.ThingType == g_emThingType.Npc and n.IsAlive
        and not n.IsDeath and not n.IsPuppet and n.Camp == g_emFightCamp.Player and n.IsSmartRace
end
local function wildlife(n, map)
    return n and n.IsValid and n.map == map and n.ThingType == g_emThingType.Npc
        and n.CanBeHunting and not n.IsDeath and not n.BrAnimalData and not n.IsLingShou
        and n.Camp == g_emFightCamp.None and not n.IsPuppet and wild[n.RaceDefName]
end
local function cancelCommand(n, name)
    if n:CheckCommandSingle(name, false) then n:RemoveCommand(name, false) end
end
local function tag(n, name)
    if not n:CheckCommandSingle(name, false) then n:AddCommandIfNotExist(name) end
end
local function nativeWork(list, map)
    local busy = {}
    if list then
        for i=0,number(list.Count)-1 do
            local worker = list[i]
            if worker and worker.IsValid and worker.map == map and not worker.IsDeath then
                local job = worker.JobEngine and worker.JobEngine.CurJob
                local name = job and job.jobdef and job.jobdef.Name
                if name == "JobHunting" or name == "JobSlaughter" then
                    local target = job.CMD and job.CMD.OwnerThing
                    if target then busy[number(target.ID)] = true end
                end
            end
        end
    end
    return busy
end
local function markCorpse(n, map, busy)
    if not n or not n.IsValid or n.map ~= map or not n.IsCorpse or not n.IsDeath
        or n.IsLingering or n.InTomb or n.Hide or not n.AtG or n.IsSmartRace or n.IsPuppet
        or n.IsLingShou or not n.CanBeSlaughter or busy[number(n.ID)] then return end
    local types = CS.XiaWorld.g_emNpcRaceType
    local kind = n.Race.RaceType
    if kind ~= types.Animal and kind ~= types.Monster then return end
    cancelCommand(n, "Hunting")
    tag(n, "Slaughter")
end
local function scan(map, list, busy)
    if list then
        for i=0,number(list.Count)-1 do markCorpse(list[i], map, busy) end
    end
end
local function stop(text)
    queue, active, finished = {}, nil, false
    if text then message(text) end
end
local function tick(map, busy)
    if active then
        local n = manager():FindThingByID(active)
        if finished then
            -- Native SlaughterFinished precedes DoSlaughter/DestroySelf in the same call.
            if n and n.IsValid and n.map == map then return end
            active, finished = nil, false
        elseif not n or not n.IsValid or n.map ~= map then
            stop("当前目标已离开地图或尸体已消失，未收到屠宰完成通知。后续狩猎已停止。")
            return
        elseif n.IsDeath or n.IsCorpse then
            markCorpse(n, map, busy)
            return
        else
            if not wildlife(n, map) and (n.Camp ~= g_emFightCamp.None or n.BrAnimalData or n.IsLingShou) then
                cancelCommand(n, "Hunting")
                stop("当前目标已被驯养或阵营改变，后续狩猎已停止。")
                return
            end
            -- Suppress only the current quarry's native medical work order.
            cancelCommand(n, "TreatHim")
            if n.CanBeHunting and not busy[active] then tag(n, "Hunting") end
            return
        end
    end
    -- IDs are stored in reverse order, so popping the nearest is constant time.
    while #queue > 0 do
        local id = table.remove(queue)
        local n = manager():FindThingByID(id)
        if wildlife(n, map) then
            active = id
            cancelCommand(n, "TreatHim")
            tag(n, "Hunting")
            return
        end
    end
end
function hunt:All(n)
    local map = currentMap()
    if not hunter(n, map) then message("请先点选一名本门弟子。"); return end
    if active or #queue > 0 then
        local quarry = active and manager():FindThingByID(active)
        if quarry and quarry.IsValid and quarry.map == map and not quarry.IsDeath then cancelCommand(quarry, "Hunting") end
        stop("已取消本轮狩猎。")
        return
    end
    local list = manager():GetThingList(g_emThingType.Npc)
    local order = {}
    local origin = n.Pos
    for i=0,number(list.Count)-1 do
        local target = list[i]
        if wildlife(target, map) then
            local p = target.Pos
            local dx, dz = number(p.x)-number(origin.x), number(p.z)-number(origin.z)
            order[#order+1] = {id=number(target.ID), distance=dx*dx+dz*dz}
        end
    end
    if #order == 0 then message("没有可加入狩猎的普通野生动物。"); return end
    table.sort(order, function(a,b)
        if a.distance == b.distance then return a.id > b.id end
        return a.distance > b.distance
    end)
    for i,row in ipairs(order) do queue[i] = row.id end
    tick(map, {})
    message("共 "..#order.." 只，已为第一只标记狩猎。请给外门弟子开启狩猎工作，屠宰完成后再标记下一只。")
end
function hunt:IsActiveQuarry(n)
    return active ~= nil and n and n.map == currentMap() and number(n.ID) == active
end
function hunt:Selected()
    local list = CS.XiaWorld.UILogicMode_Select.Instance.SelectThings
    self:All(list and number(list.Count) == 1 and list[0] or nil)
end
local function decorate(_, n)
    if not n or not n.IsValid then return end
    n:RemoveBtnData("猎杀此动物")
    if hunter(n, currentMap()) then
        n:RemoveBtnData(title)
        n:AddBtnData(title, "res/Sprs/ui/icon_hunt", "GameMain:GetMod('ACSWildHunt'):All(bind)",
            "依次标记狩猎，屠宰完一只才标记下一只。再点取消。", nil)
    end
end
local function slaughtered(_, worker, objs)
    local target = active and objs and objs[0]
    if target and target.map == currentMap() and number(target.ID) == active then finished = true end
end
local function death() dirty = true end
function hunt:OnEnter()
    dirty, entered = true, true
    local events = GameMain:GetMod("_Event")
    events:RegisterEvent(g_emEvent.SelectNpc, decorate, self)
    events:RegisterEvent(g_emEvent.NpcDeath, death, self)
    events:RegisterEvent(g_emEvent.SlaughterFinished, slaughtered, self)
    local menu = GameMain:GetMod("Jai_HotkeyAdapter", true)
    if menu and menu.register then menu:register("地图工具", title, function() self:Selected() end) end
end
function hunt:OnStep(dt)
    if not entered then return end
    local map = currentMap()
    local mgr = manager()
    if not map or not mgr or type(mgr.GetThingList) ~= "function" or not g_emThingType then return end
    tickTime, scanTime = tickTime+(dt or 0), scanTime+(dt or 0)
    local scanDue = dirty or scanTime >= 5
    local huntDue = (active or #queue > 0) and tickTime >= 0.5
    if not scanDue and not huntDue then return end
    -- The stock hunt drops its command after the fight and appends its own
    -- slaughter toil. Leave that worker in possession until the toil finishes.
    local ok, list, busy = pcall(function()
        local all = mgr:GetThingList(g_emThingType.Npc)
        return all, nativeWork(all, map)
    end)
    if not ok then
        tickTime, scanTime, dirty = 0, 0, false
        if not scanWarning then message("读取狩猎工作失败："..tostring(list)) end
        scanWarning = true
        return
    end
    if scanDue then
        dirty, scanTime = false, 0
        local ok, err = pcall(scan, map, list, busy)
        if not ok and not scanWarning then message("自动屠宰检查失败："..tostring(err)) end
        scanWarning = not ok
    end
    if huntDue then
        tickTime = 0
        local ok, err = pcall(tick, map, busy)
        if not ok then stop("狩猎指令失败："..tostring(err)) end
    end
end
function hunt:OnSave()
    return {active=active, queue=queue, finished=finished}
end
function hunt:OnLoad(data)
    data = type(data) == "table" and data or {}
    queue = {}
    for _, id in ipairs(type(data.queue) == "table" and data.queue or {}) do
        if tonumber(id) then queue[#queue+1] = tonumber(id) end
    end
    active, finished = tonumber(data.active), data.finished == true
    dirty, scanTime, tickTime, scanWarning = true, 0, 0, false
end
function hunt:OnLeave()
    entered = false
    local events = GameMain:GetMod("_Event")
    events:UnRegisterEvent(g_emEvent.SelectNpc, self)
    events:UnRegisterEvent(g_emEvent.NpcDeath, self)
    events:UnRegisterEvent(g_emEvent.SlaughterFinished, self)
    self:OnLoad(nil)
end
