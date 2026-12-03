local limit = GameMain:GetMod("ACSRoomLimit")
local vanilla, default = 400, 2000
local maximum = default
local title, hotkey = "房间面积上限","ACS_RoomAreaLimit"
local recoverSmall, checkOversize, watching, adapter
local generation=0
local map, job, nextCheck, entered, lastError
local descriptions = {}
local cache, dirty, fullAudit = nil, {}, true
local eventNames = {"BuildingFinished","BuildingBroken","MineFinish"}

local function n(value)
    return type(value) == "number" and value or Lib.ToNumber(value)
end

-- Map.CantMakeRoom checks working buildings and wall-forming plants separately.
-- A door counts as a human structure even when its tile can be traversed.
local function structureOf(thing,field)
    local def = thing and thing.def
    return def and def[field]
end
local function positive(value)
    return value ~= nil and n(value) > 0
end
local function readCell(map,key)
    local e = CS.XiaWorld
    local types,things = e.g_emThingType,map.Things
    local building = things:GetThingAtGrid(key,types.Building)
    local def = structureOf(building,"Building")
    if def and building.BuildingState == e.g_emBuildingState.Working and positive(def.CanMakeRoom) then
        return true,true
    end
    local natural = structureOf(things:GetThingAtGrid(key,types.Plant),"Plant")
    return (natural and positive(natural.CanMakeRoom)) or nil, (def and positive(def.IsDoor)) or nil
end
local function boundaries(current,size,yieldFrame)
    local blocked,human = {},{}
    -- m_Things is the backing index of GetThingAtGrid. Copy its keys: the
    -- native list itself can change while the scan yields between frames.
    local ok,keys = pcall(function() return current.Things.m_Things:GetExistDataKeys():ToArray() end)
    local indexed = ok and keys
    local count = indexed and n(keys.Length) or size*size
    for i=0,count-1 do
        local k = indexed and n(keys[i]) or i
        blocked[k],human[k] = readCell(current,k)
        if i % 256 == 255 then yieldFrame() end
    end
    return blocked,human
end

local function findRooms(size,blocked,human,yieldFrame)
    local byKey, candidates, visited = {}, {}, {}
    local total = size * size
    for seed = 0,total-1 do
        if not visited[seed] and not blocked[seed] then
            local cells, head = {seed}, 1
            local outside, manmade = false, false
            visited[seed] = true
            local function visit(k)
                if human[k] then manmade = true end
                if not blocked[k] and not visited[k] then
                    visited[k] = true
                    cells[#cells+1] = k
                end
            end
            while head <= #cells do
                local k = cells[head]
                local x = k % size
                if x == 0 or x == size-1 or k < size or k >= total-size then outside = true end
                if x > 0 then visit(k-1) end
                if x+1 < size then visit(k+1) end
                if k >= size then visit(k-size) end
                if k < total-size then visit(k+size) end
                head = head+1
                if head % 4096 == 0 then yieldFrame() end
            end
            if manmade and not outside and #cells >= 3 and #cells <= maximum then
                for _,k in ipairs(cells) do byKey[k] = cells end
                if #cells > vanilla or recoverSmall or maximum < vanilla then candidates[#candidates+1] = cells end
            end
        end
    end
    return candidates,byKey
end

-- Do all native writes for an individual room in one callback, so a save
-- cannot contain half a room. AddGrid registers occupancy, shadows and life
-- area; UpdateRoom registers walls, doors, roof, temperature and feng shui.
local function removeRoom(mgr,room)
    -- AreaBase.RemoveAllGrid deregisters cells and ID. AreaRoom.OnWallLeave
    -- also releases its wall subscriptions first.
    mgr:RegiestWall(room,room.m_lisWalls,true)
    room:RemoveAllGrid()
end
local function createRoom(map,mgr,cells)
    assert(not mgr:CheckArea(cells[1],"Room"),"该位置已有房间")
    local room
    local ok,err = pcall(function()
        room = assert(mgr:CreateArea("Room",cells[1],map),"未能登记新房间")
        for i=2,#cells do room:AddGrid(cells[i]) end
        assert(n(room.m_lisGrids.Count) == #cells,"登记的房间面积不完整")
        room:UpdateRoom()
    end)
    if not ok then
        -- CreateArea can register its first tile before a bridge call throws.
        room = room or mgr:CheckArea(cells[1],"Room")
        if room then removeRoom(mgr,room) end
        error(err)
    end
end

local function reconcile(map,candidates,byKey)
    local mgr = CS.XiaWorld.AreaMgr.Instance
    local rooms = assert(mgr:GetAreas("Room"))
    local remove, retained, small = {}, {}, {}
    for i=0,n(rooms.Count)-1 do
        local room = rooms[i]
        local keys = room.map == map and room.m_lisGrids
        local count = keys and n(keys.Count) or 0
        if count > 0 and (count > maximum or count > vanilla or #candidates > 0) then
            local first = byKey[n(keys[0])]
            local exact = first and #first == count
            local containsLarge = false
            local parts = {}
            for j=0,count-1 do
                local part = byKey[n(keys[j])]
                if first ~= part then exact = false end
                if part then
                    parts[part] = true
                    if #part > vanilla then containsLarge = true end
                end
            end
            if exact then
                retained[first] = true
            elseif count > maximum or count > vanilla or containsLarge then
                remove[#remove+1] = room
                for part in pairs(parts) do
                    if #part <= vanilla then small[part] = true end
                end
            end
        end
    end
    -- Native CheckRoom sometimes leaves the old registration when every
    -- resulting compartment is outside the vanilla FindRoom limit.
    for _,room in ipairs(remove) do removeRoom(mgr,room) end
    for cells in pairs(small) do
        if maximum >= vanilla and not recoverSmall and not retained[cells] and not mgr:CheckArea(cells[1],"Room") then
            map:CheckRoom(cells[1],false,nil)
        end
    end
    for _,cells in ipairs(candidates) do
        if not retained[cells] and not mgr:CheckArea(cells[1],"Room") then createRoom(map,mgr,cells) end
    end
end

local function readChanges(current,blocked,human)
    local changed=false
    for k in pairs(dirty) do
        local solid,wall=readCell(current,k)
        if solid~=blocked[k] or wall~=human[k] then changed=true end
        blocked[k],human[k]=solid,wall
    end
    dirty={}
    return changed
end

local function noYield() end
local function stillRegistered(cached,mgr)
    if not cached.candidates then return false end
    for _,cells in ipairs(cached.candidates) do
        local room=mgr:CheckArea(cells[1],"Room")
        if not room or room~=cached.owners[cells] or n(room.m_lisGrids.Count)~=#cells then return false end
    end
    return true
end

local function scan(current)
    local size=n(current.Size)
    local blocked,human
    local now=CS.UnityEngine.Time.realtimeSinceStartup
    if not cache or fullAudit or now >= cache.nextAudit then
        dirty,fullAudit={},false
        blocked,human=boundaries(current,size,coroutine.yield)
        cache={blocked=blocked,human=human,nextAudit=now+60}
    else
        blocked,human=cache.blocked,cache.human
    end
    local changed=readChanges(current,blocked,human)
    local candidates,byKey=cache.candidates,cache.byKey
    local mgr=CS.XiaWorld.AreaMgr.Instance
    if not changed and not fullAudit and stillRegistered(cache,mgr) then return end
    if changed or not candidates then candidates,byKey=findRooms(size,blocked,human,coroutine.yield) end
    -- An edit can arrive while the geometric scan yields. Refresh the
    -- affected colliders, then finish one consistent computation before the
    -- next frame. Even a wall completed every frame cannot starve this job.
    if fullAudit then
        fullAudit,dirty=false,{}
        blocked,human=boundaries(current,size,noYield)
        cache={blocked=blocked,human=human,nextAudit=now+60}
        candidates,byKey=findRooms(size,blocked,human,noYield)
    elseif readChanges(current,blocked,human) then
        candidates,byKey=findRooms(size,blocked,human,noYield)
    end
    reconcile(current,candidates,byKey)
    local owners={}
    for _,cells in ipairs(candidates) do owners[cells]=mgr:CheckArea(cells[1],"Room") end
    cache.candidates,cache.byKey,cache.owners=candidates,byKey,owners
    recoverSmall=false
end

local function invalidate()
    job,nextCheck,cache,dirty,fullAudit=nil,0,nil,{},true
end

local function mark(thing)
    if not thing then return false end
    if not map or thing.map~=map then return true end
    local building,plant=structureOf(thing,"Building"),structureOf(thing,"Plant")
    if not (building and (positive(building.IsDoor) or positive(building.CanMakeRoom)))
        and not (plant and positive(plant.CanMakeRoom)) then return true end
    local key=thing.Key and n(thing.Key)
    if not key or key<0 or key>=n(map.Size)^2 then return false end
    dirty[key]=true
    -- Multi-cell walls and mountains may occupy more than their anchor.
    local keys=thing:GetObstacleKeys()
    if keys then
        for i=0,n(keys.Count)-1 do
            local k=n(keys[i])
            if k>=0 and k<n(map.Size)^2 then dirty[k]=true end
        end
    end
    nextCheck=0
    return true
end

local function notify(thing)
    local ok,handled=pcall(mark,thing)
    if not ok or not handled then fullAudit,nextCheck=true,0 end
end
local function restoreDescription()
    for id,saved in pairs(descriptions) do
        if saved.def[saved.field]==saved.changed then saved.def[saved.field]=saved.text end
        descriptions[id]=nil
    end
end
local function patchDescription(id,def,field)
    if not def then return end
    local text=def[field]
    if type(text)~="string" then return end
    local saved=descriptions[id]
    if saved and saved.def==def and text==saved.changed then text=saved.text end
    local changed=text:gsub("%f[%d]400%f[%D]",tostring(maximum))
    if changed~=def[field] then
        def[field]=changed
        descriptions[id]={def=def,field=field,text=text,changed=changed}
    end
end
local function updateDescription()
    local e=CS.XiaWorld
    patchDescription("wall",e.ThingMgr.Instance:GetDef(e.g_emThingType.Building,"Wall",false),"Desc")
    local ui=e.UILogicMgr and e.UILogicMgr.Instance
    if ui and ui.GetHelpDef then patchDescription("roomHelp",ui:GetHelpDef("43"),"Text") end
end

-- Native CheckRoom still creates rooms up to 400 synchronously. With a lower
-- configured limit, remove an oversize registration on the next render, after
-- the engine has finished AddGrid/UpdateRoom. Never mutate its active loop.
local function nativeChanged(_,_,args)
    if maximum>=vanilla or checkOversize then return end
    local room=args and args[0]
    if room and room.map==map and room.def and room.def.Name=="Room"
        and n(room.m_lisGrids.Count)>maximum then checkOversize=true end
end
local function watchNative()
    local id=g_emEvent.AreaChange
    if not id then return end
    local want=entered and maximum<vanilla
    if want and not watching then
        GameMain:GetMod("_Event"):RegisterEvent(id,nativeChanged,limit)
        watching=true
    elseif not want and watching then
        GameMain:GetMod("_Event"):UnRegisterEvent(id,limit)
        watching=false
    end
end
local function pruneOversize(current)
    local mgr=CS.XiaWorld.AreaMgr.Instance
    local rooms=mgr:GetAreas("Room")
    local expired={}
    for i=0,n(rooms.Count)-1 do
        local room=rooms[i]
        if room.map==current and n(room.m_lisGrids.Count)>maximum then expired[#expired+1]=room end
    end
    for _,room in ipairs(expired) do removeRoom(mgr,room) end
end
local function ceiling(current)
    local inner=math.max(0,n(current.Size)-2)
    return inner*inner
end
function limit:GetLimit() return maximum end
function limit:SetLimit(current,value)
    assert(entered and current and CS.XiaWorld.World.Instance.map==current,"请先载入门派地图。")
    local v=tonumber(value)
    if value==nil then v=default
    else
        local cap=ceiling(current)
        assert(v and v>=3 and v<=cap and v==math.floor(v),"请输入 3 至 "..cap.." 的整数。")
    end
    if maximum~=v then
        recoverSmall=recoverSmall or maximum<vanilla
        maximum=v
        generation=generation+1
        checkOversize=true
        invalidate()
        watchNative()
        pcall(updateDescription)
    end
    return maximum
end
function limit:Settings()
    local w=CS.XiaWorld.World.Instance
    local target=w and w.map
    if not entered or not target then return end
    local windows=GameMain:GetMod("Windows",true)
    local list=windows and windows.GetWindow and windows:GetWindow("ModListWindow")
    if list and list.window and list.window.isShowing then list:Hide() end
    local token=generation
    local function valid() return entered and token==generation and CS.XiaWorld.World.Instance.map==target end
    local function apply(v)
        if not valid() then return end
        local ok,result=pcall(limit.SetLimit,limit,target,v)
        world:ShowMsgBox(ok and ("本档房间面积上限为 "..result.." 格。地图会重新识别房间。")
            or tostring(result):gsub("^.-:%d+:%s*",""),title)
    end
    world:ShowSelectBox(title.." · 当前 "..maximum.." 格",{"输入自定义上限","恢复默认（"..default.." 格）"},1,1,function(ids)
        if not valid() or not ids or n(ids.Count)~=1 then return end
        if n(ids[0])==1 then apply(nil);return end
        CS.Wnd_Message.Show(tostring(maximum),2,function(raw)
            if raw~=nil and valid() then apply(tostring(raw):match("^%s*(.-)%s*$")) end
        end,true,"房间面积上限（3 至 "..ceiling(target).." 格）",1,0,"")
    end)
end
local function register()
    local a=GameMain:GetMod("Jai_HotkeyAdapter",true)
    if a and a~=adapter and type(a.register)=="function" then
        a:register("地图工具",title,function() limit:Settings() end)
        adapter=a
    end
end
function limit:OnSetHotKey()
    return {{ID=hotkey,Name=title,Type="Mod",InitialKey1="",InitialKey2="",IgnoreCombinationkeys=""}}
end
function limit:OnHotKey(id,state)
    if id==hotkey and state=="down" then self:Settings() end
end
function limit:OnSave() return {limit=maximum,recoverSmall=recoverSmall or nil} end
function limit:OnLoad(data)
    local v=type(data)=="table" and tonumber(data.limit)
    maximum=(v and v>=3 and v<=2147483647 and v==math.floor(v)) and v or default
    recoverSmall=type(data)=="table" and data.recoverSmall==true
    generation=generation+1
    checkOversize=true
    map=nil
    invalidate()
    watchNative()
    pcall(updateDescription)
end
function limit:OnEnter()
    entered = true
    register()
    watchNative()
    local events = GameMain:GetMod("_Event")
    for _,name in ipairs(eventNames) do
        local id = g_emEvent[name]
        if id then
            if name=="MineFinish" then
                events:RegisterEvent(id,function(_,_,args) notify(args and args[0]) end,self)
            else
                events:RegisterEvent(id,function(_,thing) notify(thing) end,self)
            end
        end
    end
    invalidate()
end
function limit:OnAfterLoad() map=nil;checkOversize=true;invalidate() end
function limit:OnRender()
    if not entered then return end
    local e=CS.XiaWorld
    local w=e and e.World and e.World.Instance
    local modes=e and e.g_emGameMode
    if not w or not w.map or not modes or w.GameMode==nil or (w.GameMode~=modes.Normal and w.GameMode~=modes.HardCore) then
        map,job = nil,nil
        return
    end
    local clock=CS.UnityEngine and CS.UnityEngine.Time
    local now=clock and clock.realtimeSinceStartup
    local areas=e.AreaMgr and e.AreaMgr.Instance
    if type(now)~="number" or not areas or not areas.GetAreas or not w.map.Size or not w.map.Things then return end
    if (e.WorldMgr and not e.WorldMgr.Instance) or GameMain:IsLoading() then return end
    if not adapter then register() end
    local replay=GameMain:GetMod("ACSMapReplay",true)
    if replay and replay.pendingLayout then return end
    if map ~= w.map then map=w.map;checkOversize=true;invalidate() end
    if checkOversize then
        checkOversize=false
        local ok,err=pcall(pruneOversize,map)
        if not ok then print("[ACSRoomLimit] "..tostring(err)) end
    end
    if not job then
        if now < (nextCheck or 0) then return end
        job = coroutine.create(scan)
    end
    local running = job
    local ok,err = coroutine.resume(running,map)
    if running ~= job then return end
    if not ok or coroutine.status(running) == "dead" then
        job=nil
        if not ok then cache=nil end
        nextCheck=(fullAudit or next(dirty)) and 0 or (cache and cache.nextAudit or now+60)
        if ok then
            lastError=nil
            pcall(updateDescription)
        elseif lastError ~= tostring(err) then
            lastError=tostring(err)
            print("[ACSRoomLimit] "..lastError)
            world:ShowMsgBox("大房间识别未完成："..lastError,"房间面积")
        end
    end
end
function limit:OnLeave()
    entered,map,lastError = false,nil,nil
    watchNative()
    maximum,recoverSmall,checkOversize=default,false,false
    generation=generation+1
    adapter=nil
    invalidate()
    local events = GameMain:GetMod("_Event")
    for _,name in ipairs(eventNames) do
        if g_emEvent[name] then events:UnRegisterEvent(g_emEvent[name],self) end
    end
    pcall(restoreDescription)
end
