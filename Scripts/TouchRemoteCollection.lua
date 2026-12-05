local function addAction(thing, ...)
    return (GameMain.ACSAddAction or thing.AddBtnData)(thing, ...)
end

local function removeAction(thing, ...)
    return (GameMain.ACSRemoveAction or thing.RemoveBtnData)(thing, ...)
end

local mod=GameMain:GetMod("TouchRemoteCollection")
local events=GameMain:GetMod("_Event")
local x=CS.XiaWorld
local selected=x.g_emEvent.SelectBuilding
local changed=x.g_emEvent.WarehouseItemChange
local title="小乾坤界自动收纳"
local defaultInterval,graceSeconds=10,180
local enabled,interval,nextScan=false,defaultInterval,0
local observed,balances,protected=nil,{},{}
local changingCount=false
local scanMode

local function num(value)
    if type(value)=="number" then return value end
    if type(value)=="string" then return tonumber(value) end
    return value~=nil and Lib.ToNumber(value) or nil
end
local function now() return CS.UnityEngine.Time.realtimeSinceStartup end
local function currentMap()
    local worldState=x.World.Instance
    return worldState and worldState.map
end
local function storage(map)
    local ring=map and map.SpaceRing
    return ring and ring.CanUse and ring or nil
end
local function read(ring,id) return math.max(0,num(ring:GetItemCount(id)) or 0) end
local function setGrace(id,stamp)
    protected[id]=stamp+graceSeconds
end

-- Native storage notifications give the item type but no target pile ID.
-- A type-level hold also covers withdrawals merged into an existing pile.
local function sample(ring)
    if observed~=ring then observed,balances,scanMode=ring,{},nil end
    local stamp,recent=now(),{}
    if scanMode~="types" and scanMode~="events" then
        local ok=pcall(function()
            ring:ForeachItemInStorage(function(id,count) recent[id]=num(count) end)
        end)
        if ok then
            scanMode="inventory"
        else
            scanMode,recent="types",{}
        end
    end
    if scanMode=="types" then
        local ok=pcall(function()
            local iter=x.ThingMgr.RemoteItemType:GetEnumerator()
            while iter:MoveNext() do
                local id=iter.Current.Key
                recent[id]=read(ring,id)
            end
        end)
        if not ok then scanMode="events" end
    end
    if scanMode=="events" then return end
    for id,old in pairs(balances) do
        if old>(recent[id] or 0) then setGrace(id,stamp) end
    end
    balances=recent
end
local function onStockChange(_,_,args)
    local id=args and args[0]
    if type(id)~="string" then return end
    local ring=storage(currentMap())
    if not ring then return end
    local initialized=ring==observed
    if not initialized then sample(ring) end
    local old,count=balances[id],read(ring,id)
    if not changingCount and ((old and count<old) or not initialized
        or (scanMode=="events" and old==nil)) then
        setGrace(id,now())
    end
    balances[id]=count>0 and count or nil
end

function mod:Count(map,id)
    if type(id)~="string" or id=="" then return 0 end
    local ring=storage(map)
    return ring and read(ring,id) or 0
end

-- AddStorage keeps the native virtual stack and its stock counters in sync.
-- The rollback uses the original native storage object and may only run once.
local function changeStock(ring,id,delta)
    local before=read(ring,id)
    if before+delta<0 or before+delta>2147483647 then return false end
    local wasChanging=changingCount
    changingCount=true
    pcall(ring.AddStorage,ring,id,delta,false)
    changingCount=wasChanging
    local after=read(ring,id)
    if observed==ring then balances[id]=after>0 and after or nil end
    return after==before+delta
end

function mod:Reserve(map,id,count)
    local ring=storage(map)
    if map~=currentMap() or not ring or type(id)~="string" or id=="" or type(count)~="number"
        or count<1 or count~=math.floor(count) or count>read(ring,id) then return end
    if not changeStock(ring,id,-count) then return end
    local restored=false
    return function()
        if restored then return true end
        restored=changeStock(ring,id,count)
        return restored
    end
end

local function portalReady(portal,map)
    return map and portal and portal.IsValid and portal.map==map and portal:IsSleeveSpace()
        and portal.BuildingState==x.g_emBuildingState.Working
end

local function addButton(building)
    if not building or not building.IsValid or not building:IsSleeveSpace() then return end
    removeAction(building, "自动收纳")
    if not portalReady(building,currentMap()) then return end
    addAction(building, "自动收纳","res/Sprs/ui/icon_hand",
        "GameMain:GetMod('TouchRemoteCollection'):Settings(bind)",
        (enabled and "已开启" or "已关闭").."，间隔 "..interval.." 秒。点击设置。")
end

function mod:Settings(building)
    local map=currentMap()
    if not portalReady(building,map) then return end
    local function valid() return currentMap()==map and portalReady(building,map) end
    local function update()
        nextScan=now()+interval
        addButton(building)
    end
    world:ShowSelectBox(title.." · "..(enabled and "已开启" or "已关闭").." · 间隔 "..interval.." 秒\n"
        .."取出后，同类物品 3 分钟内暂缓自动收纳。",{
        enabled and "关闭自动收纳" or "开启自动收纳","设置收纳间隔","恢复默认间隔（10 秒）"
    },1,1,function(ids)
        if not valid() or not ids or num(ids.Count)~=1 then return end
        local choice=num(ids[0])
        if choice==0 then
            enabled=not enabled
            update()
        elseif choice==1 then
            CS.Wnd_Message.Show(tostring(interval),2,function(raw)
                if not valid() or raw==nil then return end
                local v=tonumber(raw)
                if not v or v<1 or v>3600 or v~=math.floor(v) then
                    world:ShowMsgBox("请输入 1 至 3600 的整数。",title)
                    return
                end
                interval=v
                update()
            end,true,"自动收纳间隔（秒）",1,0,"")
        elseif choice==2 then
            interval=defaultInterval
            update()
        end
    end)
end

local function remainingHolds(stamp)
    local result={}
    for id,expires in pairs(protected) do
        if expires>stamp then result[id]=expires-stamp else protected[id]=nil end
    end
    return result
end

-- Follow the native collection predicate for unprotected types. Read the item
-- candidates before changing counts because destroying a pile can reindex it.
local function collectOtherTypes(map,ring,holds)
    local types=x.ThingMgr.RemoteItemType
    local mgr=x.ThingMgr.Instance
    local awaken=x.TongLingMgr.Instance
    local plan={}
    local iter=types:GetEnumerator()
    while iter:MoveNext() do
        local id=iter.Current.Key
        local list=not holds[id] and map.Things:GetNameItemList(id)
        if list then
            for i=0,num(list.Count)-1 do
                local item=mgr:FindThingByID(num(list[i]))
                if item and item.IsValid and item.AtG and item.map==map and not item.IsInRemote
                    and item.Actable and not item.InDark and item.CanStack
                    and num(item.InWhoseBag)<=0 and num(item.InWhoseHand)<=0
                    and not awaken:GetTongLingData(num(item.ID)) then
                    local n=num(item.FreeCount)
                    if n>0 then plan[#plan+1]={id=id,item=item,count=n} end
                end
            end
        end
    end
    for _,row in ipairs(plan) do
        local item,id=row.item,row.id
        if item.IsValid and item.AtG and item.map==map then
            local before=num(item.Count)
            local take=math.min(row.count,num(item.FreeCount),before)
            if take>0 and changeStock(ring,id,take) then
                pcall(item.ChangeCount,item,before-take,false)
                local after=item.IsValid and num(item.Count) or 0
                local undeducted=math.max(0,take-(before-after))
                if undeducted>0 then changeStock(ring,id,-undeducted) end
            end
        end
    end
end

function mod:OnEnter()
    events:RegisterEvent(selected,function(_,building) addButton(building) end,self)
    events:RegisterEvent(changed,onStockChange,self)
    local ring=storage(currentMap())
    if ring then sample(ring) end
end

function mod:OnStep(delta)
    if not delta or delta<=0 then return end
    local map=currentMap()
    local ring=storage(map)
    if not ring then return end
    local stamp=now()
    if observed~=ring then sample(ring) end
    if not enabled or stamp<nextScan then return end
    nextScan=stamp+interval
    sample(ring)
    local portal=ring:GetFirstWorkThing()
    if not portalReady(portal,map) then return end
    local holds=remainingHolds(stamp)
    if not next(holds) then
        map:CollectToRemoteStorage(portal.Key)
    else
        -- Some versions trim the Lua bindings for filtered collection. In
        -- that case this cycle waits without collecting protected goods.
        pcall(collectOtherTypes,map,ring,holds)
    end
end

function mod:OnSave()
    return {enabled=enabled,interval=interval,protected=remainingHolds(now())}
end
function mod:OnLoad(data)
    local saved=type(data)=="table" and data or {}
    enabled=saved.enabled==true
    local seconds=num(saved.interval)
    interval=seconds and seconds==math.floor(seconds) and seconds>=1 and seconds<=3600 and seconds or defaultInterval
    local stamp=now()
    protected={}
    for id,left in pairs(type(saved.protected)=="table" and saved.protected or {}) do
        if type(id)=="string" and type(left)=="number" and left>0 then
            protected[id]=stamp+math.min(left,graceSeconds)
        end
    end
    observed,balances,scanMode=nil,{},nil
    nextScan=stamp+interval
end
function mod:NeedSyncData() return true end
function mod:OnSyncSave() return self:OnSave() end
function mod:OnSyncLoad(data) self:OnLoad(data) end
function mod:OnLeave()
    events:UnRegisterEvent(selected,self)
    events:UnRegisterEvent(changed,self)
    self:OnLoad(nil)
end
