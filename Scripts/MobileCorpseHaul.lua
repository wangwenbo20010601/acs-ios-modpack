local haul = GameMain:GetMod("ACSCorpseHaul")
local categories = {"corpse","dying","unconscious"}
local areaTypes = {"Storage","Plant","DisciplePlant"}
local routes, orders, filter, autoSlaughter
local interval, cursor = 0, 0

local function fresh()
    routes = {}
    for _,kind in ipairs(categories) do routes[kind] = {enabled=false,sites={}} end
    orders,filter,autoSlaughter,interval,cursor = {},"all",true,0,0
end
fresh()

local function number(v)
    if type(v)=="number" then return v end
    if v~=nil then return Lib.ToNumber(v) end
end
local function current(map)
    local state=CS.XiaWorld.World.Instance
    local mode=CS.XiaWorld.g_emGameMode
    return state and map and state.map==map and not GameMain:IsLoading()
        and (state.GameMode==mode.Normal or state.GameMode==mode.HardCore)
end
local function checker() return GameMain:GetMod("ACSCorpseDestination") end
local function mover() return GameMain:GetMod("ACSCorpseTransport") end
local function allowed(n)
    return filter=="all" or (filter=="human" and n.IsSmartRace) or (filter=="animal" and not n.IsSmartRace)
end

local function cancelIdle(map,kind)
    local move,mgr=mover(),CS.XiaWorld.ThingMgr.Instance
    for id,o in pairs(orders) do
        if o.kind==kind and move:CancelQueued(map,mgr:FindThingByID(id),o.key,o.id) then orders[id]=nil end
    end
end

function haul:GetSettings(map,kind)
    local r=routes[kind or "corpse"]
    if current(map) and r then
        return {key=r.sites[1] and r.sites[1].key,kind=filter,enabled=r.enabled,sites=r.sites}
    end
end
function haul:IsDestination(map,key) return checker():Check(map,key) end
function haul:SetDestination(map,key,kind)
    local r=routes[kind or "corpse"]
    if not r or not current(map) then return false,"请先进入门派地图。" end
    local ok,reason=self:IsDestination(map,key)
    if not ok then return false,reason end
    key=number(key)
    if not r.sites[1] then r.enabled=true end
    for i=#r.sites,2,-1 do if r.sites[i].key==key then table.remove(r.sites,i) end end
    r.sites[1]={key=key}
    return true
end
function haul:AddSite(map,kind,key)
    local r=routes[kind]
    if not r or not current(map) then return false,"请先进入门派地图。" end
    local ok,why=self:IsDestination(map,key)
    if not ok then return false,why end
    key=number(key)
    local zone
    for _,name in ipairs(areaTypes) do
        if CS.XiaWorld.AreaMgr.Instance:CheckArea(key,name) then zone=name;break end
    end
    for _,s in ipairs(r.sites) do
        if s.key==key then return false,"该地点已在列表中。" end
        if zone and s.zone==zone then
            local areas=CS.XiaWorld.AreaMgr.Instance
            if areas:CheckArea(s.key,zone)==areas:CheckArea(key,zone) then return false,"该区域已在列表中。" end
        end
    end
    if #r.sites==0 then r.enabled=true end
    r.sites[#r.sites+1]={key=key,zone=zone}
    return true
end
function haul:EditSite(map,kind,index,promote)
    local r=routes[kind]
    if not current(map) or not r or not r.sites[index] then return false,"地点已失效。" end
    local entry=table.remove(r.sites,index)
    if promote then table.insert(r.sites,1,entry) end
    if #r.sites==0 then r.enabled=false;cancelIdle(map,kind) end
    return true
end
function haul:SetEnabled(map,value,kind)
    local r=routes[kind or "corpse"]
    if not current(map) or not r or (value and not r.sites[1]) then return false,"请先指定搬运地点。" end
    r.enabled=value==true
    if not r.enabled then cancelIdle(map,kind or "corpse") end
    return true
end
function haul:SetKind(map,value)
    if not current(map) or (value~="all" and value~="human" and value~="animal") then return false,"范围无效。" end
    filter=value
    return true
end
function haul:AutoSlaughter() return autoSlaughter end
function haul:ToggleSlaughter() autoSlaughter=not autoSlaughter end

local function target(map,kind)
    local r=routes[kind]
    if not r or not r.enabled then return end
    local check=checker()
    for _,s in ipairs(r.sites) do
        local area
        if s.zone then area=CS.XiaWorld.AreaMgr.Instance:CheckArea(s.key,s.zone) end
        if not s.zone or area then
            if check:Check(map,s.key) then return s.key end
            local cells=area and area.m_lisGrids
            if cells then
                for i=0,number(cells.Count)-1 do
                    local key=number(cells[i])
                    if check:Check(map,key) then return key end
                end
            end
        end
    end
end
local function quarry(n)
    local hunt=GameMain:GetMod("ACSWildHunt",true)
    return hunt and hunt.IsActiveQuarry and hunt:IsActiveQuarry(n)
end
function haul:ShouldHaul(map,n)
    if not current(map) or not n or not n.IsValid or n.map~=map or quarry(n) then return false end
    -- A manual MoveNpc and a carrier holding an NPC retain priority even
    -- after automation has been disabled or its corpse filter changes.
    if n:CheckCommandSingle("MoveNpc",false) or n:HasSpecialFlag(CS.XiaWorld.g_emNpcSpecailFlag.FLAG_BEPICK) then return true end
    if not routes.corpse.enabled or not allowed(n) then return false end
    local key=target(map,"corpse")
    return key~=nil and mover():Classify(map,n)=="corpse" and number(n.Key)~=key
end
local function scan(map)
    local mgr=CS.XiaWorld.ThingMgr.Instance
    local move=mover()
    local dest={}
    for _,kind in ipairs(categories) do dest[kind]=target(map,kind) end
    for id,order in pairs(orders) do
        local n=mgr:FindThingByID(id)
        local status=move:Status(map,n,order.key,order.id)
        if status=="queued" then
            if dest[order.kind]~=order.key or move:Classify(map,n)~=order.kind
                or (order.kind=="corpse" and not allowed(n)) or quarry(n) then
                if move:CancelQueued(map,n,order.key,order.id) then orders[id]=nil end
            end
        elseif status~="carrying" then orders[id]=nil end
    end
    if not next(dest) then return end
    local list=mgr:GetThingList(g_emThingType.Npc)
    local count=number(list.Count)
    if count==0 then return end
    -- Rotate through the list even if the first few targets have manual orders.
    for _=1,math.min(count,40) do
        local n=list[cursor%count]
        cursor=(cursor+1)%count
        local kind=move:Classify(map,n)
        if kind and dest[kind] and not orders[number(n.ID)] and number(n.Key)~=dest[kind]
            and (kind~="corpse" or allowed(n)) and not quarry(n) then
            local ok,id=move:TryAssign(map,n,dest[kind],kind)
            if ok then orders[number(n.ID)]={key=dest[kind],id=id,kind=kind} end
        end
    end
end
function haul:OnStep(dt)
    if not (routes.corpse.enabled or routes.dying.enabled or routes.unconscious.enabled or next(orders)) then return end
    interval=interval+(dt or 0)
    if interval<2 then return end
    interval=0
    local state=CS.XiaWorld.World.Instance
    if state and current(state.map) then scan(state.map) end
end
function haul:OnSave()
    local pending={}
    for npc,data in pairs(orders) do pending[#pending+1]={npc=npc,id=data.id,key=data.key,kind=data.kind} end
    return {routes=routes,filter=filter,autoSlaughter=autoSlaughter,orders=pending}
end
function haul:OnLoad(data)
    fresh()
    if type(data)~="table" then return end
    autoSlaughter=data.autoSlaughter~=false
    if data.filter=="human" or data.filter=="animal" then filter=data.filter end
    for kind,r in pairs(type(data.routes)=="table" and data.routes or {}) do
        if routes[kind] and type(r)=="table" then
            local sorted={}
            for index,s in pairs(type(r.sites)=="table" and r.sites or {}) do
                if tonumber(index) and type(s)=="table" and tonumber(s.key) then
                    sorted[#sorted+1]={index=tonumber(index),key=tonumber(s.key),zone=s.zone}
                end
            end
            table.sort(sorted,function(a,b) return a.index<b.index end)
            for _,s in ipairs(sorted) do
                local zone
                for _,name in ipairs(areaTypes) do if s.zone==name then zone=name end end
                routes[kind].sites[#routes[kind].sites+1]={key=s.key,zone=zone}
            end
            routes[kind].enabled=r.enabled==true and #sorted>0
        end
    end
    for _,s in pairs(type(data.orders)=="table" and data.orders or {}) do
        if type(s)=="table" and routes[s.kind] and tonumber(s.npc) and tonumber(s.id) and tonumber(s.key) then
            orders[tonumber(s.npc)]={id=tonumber(s.id),key=tonumber(s.key),kind=s.kind}
        end
    end
end
function haul:OnLeave() fresh() end
function haul:NeedSyncData() return true end
function haul:OnSyncSave() return self:OnSave() end
function haul:OnSyncLoad(data) self:OnLoad(data) end
