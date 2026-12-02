local fields=GameMain:GetMod("ACSFieldPlan")
local labels={Plant="农田",DisciplePlant="药田"}
local active,loaded,afterLoad
local resumeSaved

local function n(v) return type(v)=="number" and v or Lib.ToNumber(v) end
local function current(map)
    local w=CS.XiaWorld.World.Instance
    return map and w and w.map==map
end
local function checkContext(map,kind)
    assert(current(map),"请先进入门派地图。")
    assert(labels[kind],"请选择农田或药田。")
    local mgr=CS.XiaWorld.AreaMgr.Instance
    local def=mgr:GetDef(kind)
    assert(def and def.Name==kind and def.AreaType=="Building","找不到原生田地定义。")
    return mgr
end

local function emptySoil(map,key,mgr,allow,soil)
    local e=CS.XiaWorld
    if not map:KeyVaild(key) then return nil,"请选择地图内的地面。" end
    local land=map.Terrain:GetTerrain(key)
    if not land or (soil and land.Name~=soil) then return nil,"地形已经改变。" end
    if land.IsWater or n(land.IsFloor)>0 or n(land.Fertility)<=0 or not land:CheckVaild(e.g_emTerrainType.Ground) then
        return nil,"这格不是可耕种的土壤。"
    end
    if map:IsInDark(key,true) or not map:CheckGridWalkAble(key,false) then return nil,"请选择已探索、可通行的土地。" end
    local types,things=e.g_emThingType,map.Things
    local space=things:GetThingAtGrid(key,types.Space)
    if space and (not allow or space.ParentArea~=allow) then return nil,"这格已经属于其他区域。" end
    if not space and mgr:CheckType(key,"Building") then return nil,"这格已经划为其他区域。" end
    -- The native field tool permits normal vegetation and loose items.
    -- AddGrid adds a PlantSpace in its own layer, retaining their contents.
    local plant=things:GetThingAtGrid(key,types.Plant)
    if things:GetThingAtGrid(key,types.Building) or (plant and plant.bLingPlant) then
        return nil,"这格有建筑或灵植，不能划田。"
    end
    local virtual=things:GetVirtualBuildings(key)
    if virtual and n(virtual.Count)>0 then return nil,"这格已有建筑规划。" end
    return land
end

local function checkedSeed(map,kind,key)
    local mgr=checkContext(map,kind)
    key=n(key)
    assert(key==math.floor(key),"请选择有效地块。")
    return emptySoil(map,key,mgr)
end
local function message(why)
    return tostring(why):match("^.-:%d+:%s*(.+)$") or tostring(why)
end
function fields:CheckSeed(map,kind,key)
    local ok,land,why=pcall(checkedSeed,map,kind,key)
    if not ok then return false,message(land) end
    return land~=nil,why
end

local function scan(j,allow)
    local map,mgr=j.map,checkContext(j.map,j.kind)
    local size=n(map.Size)
    local land,why=emptySoil(map,j.key,mgr,allow)
    assert(land,why)
    local soil=land.Name
    local keys,seen={j.key},{[j.key]=true}
    local head=1
    local function visit(k)
        if not seen[k] then
            seen[k]=true
            if emptySoil(map,k,mgr,allow,soil) then keys[#keys+1]=k end
        end
    end
    while head<=#keys do
        local k=keys[head]
        local x=k%size
        if x>0 then visit(k-1) end
        if x+1<size then visit(k+1) end
        if k>=size then visit(k-size) end
        if k<size*(size-1) then visit(k+size) end
        if head%96==0 then j.yieldFrame() end
        head=head+1
    end
    return {map=map,kind=j.kind,key=j.key,size=size,terrain=soil,terrainLabel=land.DisplayName or soil,
        cropLabel="未选择",count=#keys,keys=keys}
end

local function registered(j)
    return j.area and j.mgr:FindAreaByID(n(j.area.ID))==j.area
end
local function owns(j,key)
    local space=j.map.Things:GetThingAtGrid(key,CS.XiaWorld.g_emThingType.Space)
    return space and space.ParentArea==j.area and j.area:GridInArea(key)
end

local function rollback(j)
    if not j.area or not current(j.map) or not registered(j) then return "" end
    -- Leave any subsequent player edits alone. A partial field is itself a
    -- valid native area; report its presence if another owner changed it.
    local a,keys=j.area,j.plan.keys
    local count=n(a.m_lisGrids.Count)
    if (a.PlantName and a.PlantName~="") or a.Name~=j.areaName or count>j.made+1 then
        return " 田区已被另外编辑，现有田格已保留。"
    end
    for i=1,count do
        if n(a.m_lisGrids[i-1])~=keys[i] then return " 田区已被另外编辑，现有田格已保留。" end
    end
    local pending=j.pending and j.map.Things:GetThingAtGrid(j.pending,CS.XiaWorld.g_emThingType.Space)
    j.mgr:RemoveArea(a)
    assert(not registered(j),"未能撤回新田区，请检查已生成的田格。")
    -- A bridge exception can interrupt AddGrid after creating the native
    -- PlantSpace but before adding it to the area's list.
    if pending and pending.IsValid and pending.def.Name=="PlantSpace"
        and j.map.Things:GetThingAtGrid(j.pending,CS.XiaWorld.g_emThingType.Space)==pending
        and (not pending.ParentArea or pending.ParentArea==a) then
        CS.XiaWorld.ThingMgr.Instance:RemoveThing(pending,true,false)
    end
    return " 本次新建的田区已撤回。"
end

local function createArea(j)
    local before=j.mgr:GetAreas(j.kind)
    local ids={}
    for i=0,n(before.Count)-1 do ids[n(before[i].ID)]=true end
    local ok,area=pcall(function() return j.mgr:MustCreateArea(j.kind) end)
    if ok and area then
        j.area=area
    else
        -- A bridge error after registration can still leave a new empty area.
        local after=j.mgr:GetAreas(j.kind)
        for i=0,n(after.Count)-1 do
            local candidate=after[i]
            if not ids[n(candidate.ID)] and n(candidate.m_lisGrids.Count)==0 then
                if j.area then j.area=nil;break end
                j.area=candidate
            end
        end
    end
    if j.area then j.areaName=j.area.Name end
    assert(ok and area,"游戏未能建立新的田区。")
end

local function commit(j)
    local plan=j.plan
    assert(plan.map==j.map and plan.kind==j.kind and plan.key==j.key,"预览与当前地图不一致。")
    j.mgr=checkContext(j.map,j.kind)
    local again=scan(j,j.area)
    assert(plan.terrain==again.terrain and plan.count==again.count,"相连土地或占用已经变化，请重新预览。")
    for i,k in ipairs(again.keys) do assert(k==plan.keys[i],"相连土地已经变化，请重新预览。") end
    if not j.area then createArea(j) end
    assert(registered(j) and j.area.def.Name==j.kind and j.area.Camp==CS.XiaWorld.Fight.g_emFightCamp.Player,
        "新田区没有在本门地图中登记。")
    assert(n(j.area.m_lisGrids.Count)==j.made,"田区已被另外编辑。")
    for i=1,j.made do
        assert(owns(j,plan.keys[i]),"原有田格已被另外编辑。")
        if i%96==0 then j.yieldFrame() end
    end
    for i=j.made+1,plan.count do
        assert(current(j.map) and registered(j) and n(j.area.m_lisGrids.Count)==j.made
            and j.area.Name==j.areaName and j.area.PlantName=="","田区已被另外编辑。")
        local k=plan.keys[i]
        local land,reason=emptySoil(j.map,k,j.mgr,nil,plan.terrain)
        assert(land,reason)
        j.pending=k
        j.area:AddGrid(k)
        assert(owns(j,k) and n(j.area.m_lisGrids.Count)==i,"游戏未能登记全部田格。")
        j.pending=nil
        j.made=i
        if (i-j.frameStart+1)%24==0 and i<plan.count then j.yieldFrame() end
    end
    for i,k in ipairs(plan.keys) do
        assert(owns(j,k),"已登记的田格被另外编辑。")
        if i%96==0 and i<plan.count then j.yieldFrame() end
    end
    assert(registered(j) and n(j.area.m_lisGrids.Count)==plan.count,"田区已被另外编辑。")
    return true,labels[j.kind].."已建好，共 "..j.made.." 格。选中田区，点「种植」选择作物。",j.area
end

local function run(j)
    assert(current(j.map),"地图已切换，规划已停止。")
    if j.mode=="preview" then return scan(j) end
    return commit(j)
end
local function failed(j,why)
    local ok,details=pcall(rollback,j)
    return message(why)..(ok and details or " "..message(details))
end
local function makeJob(mode,map,kind,key,plan,fn)
    return {mode=mode,map=map,kind=kind,key=key,plan=plan,callback=fn,made=0,frameStart=1}
end
function fields:Preview(map,kind,key)
    local j=makeJob("preview",map,kind,n(key))
    j.yieldFrame=function()end
    local ok,p=pcall(run,j)
    if ok then return p end
    return nil,message(p)
end
function fields:Apply(map,plan)
    if active or loaded or not plan then return false,"已有规划正在处理，或缺少预览。" end
    local j=makeJob("apply",map,plan.kind,plan.key,plan)
    j.yieldFrame=function()end
    local ok,done,msg,a=pcall(run,j)
    if not ok then return false,failed(j,done) end
    return done,msg,a
end

local function start(j)
    if active or loaded then return false,"已有田地规划正在处理。" end
    j.yieldFrame=coroutine.yield
    j.thread=coroutine.create(function()return run(j) end)
    active=j
    return true
end
function fields:BeginPreview(map,kind,key,fn)
    local ok,why=self:CheckSeed(map,kind,key)
    if not ok then return false,why end
    return start(makeJob("preview",map,kind,n(key),nil,fn))
end
function fields:BeginApply(map,plan,fn)
    if not plan or plan.map~=map or not current(map) then return false,"请在原地图重新预览。" end
    return start(makeJob("apply",map,plan.kind,plan.key,plan,fn))
end
function fields:CancelPreview(fn)
    if active and active.mode=="preview" and active.callback==fn then active=nil;return true end
    return false
end

function fields:OnRender()
    if loaded and afterLoad and not active then resumeSaved() end
    local j=active
    if not j then return end
    local ok,a,b,c
    if current(j.map) then ok,a,b,c=coroutine.resume(j.thread)
    else ok,a=false,"地图已切换。" end
    if ok and coroutine.status(j.thread)~="dead" then return end
    active=nil
    if not ok then
        b=failed(j,a)
        if j.mode=="apply" then a=false else a=nil end
    end
    if j.callback then j.callback(a,b,c) end
end

-- Only the in-flight write needs persistence. The native save already
-- contains its registered PlantSpaces. Resume after the save's world exists.
function fields:OnSave()
    local j=active
    if j and j.area and j.mode=="apply" and registered(j) then
        local p=j.plan
        return {id=n(j.area.ID),areaName=j.areaName,kind=p.kind,seed=p.key,size=p.size,soil=p.terrain,
            keys=table.concat(p.keys,","),made=j.made}
    end
    return loaded or {}
end
function fields:OnLoad(data) active=nil;loaded=data and data.id and data or nil end
function fields:OnAfterLoad() afterLoad=true end
resumeSaved=function()
    -- OnEnter can run while a new game is still choosing characters. The
    -- stock OnAfterLoad marks systems ready, and may run at map transitions.
    local w=CS.XiaWorld.World.Instance
    local map=w and w.map
    local mgr=CS.XiaWorld.AreaMgr.Instance
    if not map or not mgr or GameMain:IsLoading() then return end
    local data=loaded
    loaded=nil
    local a=mgr:FindAreaByID(n(data.id))
    if not a or not labels[data.kind] or a.def.Name~=data.kind or a.Name~=data.areaName
        or a.Camp~=CS.XiaWorld.Fight.g_emFightCamp.Player or n(map.Size)~=n(data.size) then return end
    local keys={}
    for k in data.keys:gmatch("%d+") do keys[#keys+1]=tonumber(k) end
    local made=n(data.made)
    if made<0 or made>#keys or made~=n(a.m_lisGrids.Count) or keys[1]~=n(data.seed) then return end
    for i=1,made do if keys[i]~=n(a.m_lisGrids[i-1]) then return end end
    local plan={map=map,size=n(data.size),kind=data.kind,key=n(data.seed),terrain=data.soil,count=#keys,keys=keys}
    local j=makeJob("apply",map,plan.kind,plan.key,plan,function(_,msg) world:ShowMsgBox(msg,"田地规划") end)
    j.mgr,j.area,j.areaName,j.made,j.frameStart=mgr,a,a.Name,made,made+1
    start(j)
end
function fields:OnLeave() active=nil;loaded=nil;afterLoad=false end
function fields:OnBeforeInit() active=nil;loaded=nil;afterLoad=false end
