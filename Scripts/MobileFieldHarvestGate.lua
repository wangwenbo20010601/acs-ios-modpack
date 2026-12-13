local gate = GameMain:GetMod("ACSFieldHarvestGate")
local fieldTypes = {"Plant", "DisciplePlant"}
local enabled, batches, parked, elapsed = false, {}, {}, 0
local lastError, ripeEvent, harvestEvent
local dirty, sweep = {}, {}

local function number(value)
    if type(value)=="number" then return value end
    if value~=nil then return Lib.ToNumber(value) end
end

local function homeMap()
    local engine=CS.XiaWorld
    local world=engine.World.Instance
    local modes=engine.g_emGameMode
    if world and not GameMain:IsLoading()
        and (world.GameMode==modes.Normal or world.GameMode==modes.HardCore) then
        return world.map
    end
end

local function isField(map, area)
    local name=area and area.def and area.def.Name
    return (name=="Plant" or name=="DisciplePlant") and area.map==map
end

local function ripe(plant)
    return plant.IsRiped and (number(plant:GetHarvestValue()) or 0)>0
end

local function isCrop(map, plant, key)
    local engine=CS.XiaWorld
    if not plant or plant.ThingType~=engine.g_emThingType.Plant or not plant.IsValid
        or not plant.IsAlive or plant.Actable==false or plant.map~=map or number(plant.Key)~=key then return false end
    local state, states=plant.PlantState,engine.g_emPlantState
    if state==states.HarvestedDie or state==states.FireDie then return false end
    local data=plant.def.Harvest
    return data and data.HarvestItems and data:CheckHarvestTag(engine.g_emHarvestTag.Harvest)
end

local function command(plant)
    return plant:CheckCommandSingle("Harvest",false)
end

local function release(plant, keep)
    local record=parked[plant]
    if not record then return end
    local cmd=record.command
    if cmd.ActDisable then
        if record.created and not keep and plant.IsValid and command(plant)==cmd
            and not cmd.IsLocked and not cmd.OnlyWorkOn then
            plant:RemoveCommand("Harvest")
        else
            cmd.ActDisable=false
        end
    end
    parked[plant]=nil
end

local function wouldSchedule(area, plant)
    return area.PlantName==plant.def.Name and ripe(plant)
end

local function releaseAll()
    for plant,record in pairs(parked) do
        release(plant,plant.IsValid and isField(plant.map,record.area)
            and plant.SpaceThing and plant.SpaceThing.ParentArea==record.area
            and wouldSchedule(record.area,plant))
    end
end

local function waitForBatch(area, plant, cmd, ready)
    local record=parked[plant]
    if record then
        if record.command==cmd and cmd.ActDisable then
            record.area=area
            return
        end
        if record.command~=cmd then release(plant,false) end
    end
    local created=false
    if not cmd and ready and wouldSchedule(area,plant) then
        -- PlantRiped is raised before AreaPlant.SpaceStep registers this order.
        -- Register the same command now so native workers never see it enabled.
        cmd=plant:AddCommandIfNotExist("Harvest")
        created=true
    end
    if cmd and not cmd.ActDisable and not cmd.IsLocked and not cmd.OnlyWorkOn then
        cmd.ActDisable=true
        parked[plant]={command=cmd,area=area,created=created or (record and record.command==cmd and record.created)}
    end
end

local function reconcile(map, area, visited)
    local areaId=number(area.ID)
    local previous=batches[areaId]
    local crops, ready, remaining = {}, {}, {}
    local growing=0
    local cells,types=area.m_lisGrids,CS.XiaWorld.g_emThingType
    for i=0,number(cells.Count)-1 do
        local key=number(cells[i])
        local space=map.Things:GetThingAtGrid(key,types.Space)
        local plant=space and space.ParentArea==area and space.CurThing
        if isCrop(map,plant,key) then
            local id=number(plant.ID)
            local cmd=command(plant)
            local isReady=ripe(plant)
            crops[#crops+1]={plant=plant,id=id,cmd=cmd,ready=isReady}
            if visited then visited[plant]=true end
            if not plant.IsRiped then growing=growing+1 end
            if isReady and (not cmd or not cmd.ActDisable or (parked[plant] and parked[plant].command==cmd)) then
                ready[id]=true
                if previous and previous[id] then remaining[id]=true end
            end
        end
    end
    -- Regrowth and new sowing belong to the next cycle even if they mature
    -- before the last plant from this cycle is harvested.
    local batch
    if next(remaining) then
        batch=remaining
    elseif growing==0 and next(ready) then
        batch=ready
    end
    batches[areaId]=batch
    for _,crop in ipairs(crops) do
        if batch and batch[crop.id] then
            release(crop.plant,true)
        elseif not crop.ready and parked[crop.plant] and parked[crop.plant].created then
            release(crop.plant,false)
        else
            waitForBatch(area,crop.plant,crop.cmd,crop.ready)
        end
    end
    return batch~=nil, growing
end

local function scan(map,incremental)
    sweep={}
    local mgr=CS.XiaWorld.AreaMgr.Instance
    local areas, plants={}, {}
    for _,kind in ipairs(fieldTypes) do
        local list=mgr:GetAreas(kind)
        for i=0,(list and number(list.Count) or 0)-1 do
            local area=list[i]
            if isField(map,area) then
                areas[number(area.ID)]=area
                if incremental then sweep[#sweep+1]=area
                else reconcile(map,area,plants) end
            end
        end
    end
    for id in pairs(batches) do
        if not areas[id] then batches[id]=nil end
    end
    for plant,record in pairs(parked) do
        local area=record.area
        local present=incremental and areas[number(area.ID)]==area and plant.IsValid
            and plant.SpaceThing and plant.SpaceThing.ParentArea==area and plant.SpaceThing.CurThing==plant
        if not present and not plants[plant] then release(plant,false) end
    end
end

local function run(fn,...)
    local ok,err=pcall(fn,...)
    if not ok and lastError~=tostring(err) then
        lastError=tostring(err)
        print("[ACSFieldHarvestGate] "..lastError)
    end
end

local function forgetCrop(plant)
    local id=number(plant.ID)
    if not id then return end
    for areaId,batch in pairs(batches) do
        if batch[id] then
            batch[id]=nil
            dirty[areaId]=true
        end
    end
end

local function onRipen(_,plant)
    if not enabled or not plant then return end
    local map=homeMap()
    local space=map and plant.map==map and plant.SpaceThing
    local area=space and space.ParentArea
    if isField(map,area) and space.CurThing==plant and isCrop(map,plant,number(plant.Key)) then
        forgetCrop(plant)
        -- Park this order synchronously, then check the whole field once in
        -- OnStep even when many plants mature during a single game tick.
        run(function() waitForBatch(area,plant,command(plant),ripe(plant)) end)
        dirty[number(area.ID)]=true
    end
end

local function onHarvest(_,_,args)
    local plant=enabled and args and args[0]
    -- The native toil emits this after DoHarvest, which may destroy an annual
    -- and clear its SpaceThing before the callback is dispatched.
    if plant then gate:RecordHarvest(plant) end
end

local function event(name)
    local ok,value=pcall(function() return g_emEvent and g_emEvent[name] end)
    if ok then return value end
end

function gate:IsEnabled() return enabled end

function gate:CanHarvest(map,area)
    if not enabled or not isField(map,area) then return true end
    local allowed,growing=reconcile(map,area)
    if allowed then return true end
    if growing>0 then return false,"整田成熟后才收获。还有 "..growing.." 株作物未成熟。" end
    return false,"当前田地没有可收获的作物。"
end

function gate:CanHarvestPlant(map,area,plant)
    if not enabled or not isField(map,area) then return true end
    local batch=batches[number(area.ID)]
    return batch~=nil and batch[number(plant.ID)]==true
end

function gate:RecordHarvest(plant)
    if not enabled or not plant then return end
    run(function()
        if not plant.IsValid or not ripe(plant) then
            forgetCrop(plant)
            local area=plant.IsValid and plant.SpaceThing and plant.SpaceThing.ParentArea
            if area and isField(plant.map,area) then dirty[number(area.ID)]=true end
        end
    end)
end

function gate:Toggle()
    enabled=not enabled
    if enabled then self:OnAfterLoad() else releaseAll();batches,dirty,sweep={},{},{} end
    return enabled
end

function gate:OnEnter()
    local events=GameMain:GetMod("_Event")
    ripeEvent,harvestEvent=event("PlantRiped"),event("PlantHarvest")
    if ripeEvent then events:RegisterEvent(ripeEvent,onRipen,self) end
    if harvestEvent then events:RegisterEvent(harvestEvent,onHarvest,self) end
end

local function scanDirty(map)
    local changed=dirty
    dirty={}
    local mgr=CS.XiaWorld.AreaMgr.Instance
    for _,kind in ipairs(fieldTypes) do
        local list=mgr:GetAreas(kind)
        for i=0,(list and number(list.Count) or 0)-1 do
            local area=list[i]
            if isField(map,area) and changed[number(area.ID)] then run(reconcile,map,area) end
        end
    end
end

function gate:OnStep(dt)
    if not enabled then return end
    elapsed=elapsed+(dt or 0)
    local interval=ripeEvent and (GameMain.ACSBackgroundInterval and GameMain.ACSBackgroundInterval(15) or 15) or 1
    if elapsed<interval and not next(dirty) and #sweep==0 then return end
    local map=homeMap()
    if not map then return end
    if elapsed>=interval and #sweep==0 then
        elapsed=0
        if not ripeEvent then
            dirty={}
            run(scan,map)
            return
        end
        run(scan,map,true)
    end
    local pending=dirty
    if next(pending) then run(scanDirty,map) end
    if #sweep>0 then
        -- Other fields still need the occasional pass even during a long
        -- run of crop events. Avoid reconciling the same field twice.
        local area=table.remove(sweep)
        if isField(map,area) and not pending[number(area.ID)] then run(reconcile,map,area) end
    end
end

function gate:OnAfterLoad()
    dirty,sweep,elapsed={},{},0
    local map=enabled and homeMap()
    if map then run(scan,map) end
end

function gate:OnSave()
    local saved={}
    for area,batch in pairs(batches) do
        local plants={}
        for id in pairs(batch) do plants[#plants+1]=id end
        saved[#saved+1]={area=area,plants=plants}
    end
    return {enabled=enabled,batches=saved}
end

function gate:OnLoad(data)
    -- Command.ActDisable is runtime-only. Never infer ownership from a loaded
    -- command; inspect the native order again once the map is ready.
    run(releaseAll)
    enabled=type(data)=="table" and data.enabled==true
    batches,parked,elapsed,lastError={},{},0,nil
    dirty,sweep={},{}
    if enabled and type(data.batches)=="table" then
        for _,record in ipairs(data.batches) do
            if type(record)=="table" and type(record.area)=="number" and type(record.plants)=="table" then
                local batch={}
                for _,id in ipairs(record.plants) do
                    if type(id)=="number" then batch[id]=true end
                end
                if next(batch) then batches[record.area]=batch end
            end
        end
    end
end

function gate:NeedSyncData() return true end
function gate:OnSyncSave() return self:OnSave() end
function gate:OnSyncLoad(data) self:OnLoad(data) end

function gate:OnLeave()
    local events=GameMain:GetMod("_Event")
    if ripeEvent then events:UnRegisterEvent(ripeEvent,self) end
    if harvestEvent then events:UnRegisterEvent(harvestEvent,self) end
    ripeEvent,harvestEvent=nil,nil
    self:OnLoad(nil)
end
