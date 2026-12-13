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
local rules,ownedTypes={},{}
local view,nextView,active=nil,0,false
local changingCount=false
local scanMode
local managementTitle="收录管理"
local customGroup="自定义收纳"
local remoteWindowURL="ui://0xrxw6g7h0gv2ovtu"
local itemGroups={
    Wood="材料",WoodBlock="材料",Rock="材料",RockBlock="材料",Metal="材料",MetalBlock="材料",
    Plant="材料",PlantProduct="材料",BambooBlock="材料",LeftoverMaterial="材料",Bone="材料",LingStone="材料",
    Food="食物",Ingredient="食物",Meat="食物",Drug="药物",Cloth="布革",Leather="布革",Dan="灵丹",
    SpellPaper="其他",SoulCrystal="其他"
}
local restrictedLabels={
    Spell=true,Clothes=true,FightFabao=true,TreasureFabao=true,Hat=true,Trousers=true,
    Weapon=true,Esoterica=true,Cape=true,Horse=true,SPStuffCategories=true
}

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

local function itemDefinition(id)
    local mgr=x.ThingMgr.Instance
    local def=mgr:GetDef(x.g_emThingType.Item,id,false)
    if not def or def.Name~=id or not def.Item or (num(def.Disable) or 0)>0 then return end
    if mgr.GetDLCThing then
        local requirement=mgr:GetDLCThing(id)
        if requirement then
            local dlc=({[0]="Panda",[1]="WuDang"})[num(requirement.DLC)]
            if not dlc or not world:IsDlcInstalled(dlc) then return end
        end
    end
    return def
end

local function labelName(value)
    local label=tostring(value)
    local enums=x.g_emItemLable
    if enums and not itemGroups[label] and not restrictedLabels[label] then
        for _,group in ipairs({itemGroups,restrictedLabels}) do
            for name in pairs(group) do if enums[name]==value then return name end end
        end
    end
    return label
end

local function eligibleGroup(def)
    local item=def.Item
    if def.Name:sub(-4)=="Base" or (num(def.MaxStack) or 0)<=1 or item.Equip or item.Fabao
        or not x.GameDefine or not x.GameDefine.CheckLableHasQuality then return end
    local label=labelName(item.Lable)
    if restrictedLabels[label] or x.GameDefine.CheckLableHasQuality(item.Lable) then return end
    if itemGroups[label] then return itemGroups[label] end
    if (not item.UseLua or item.UseLua=="") and not item.Fish then return customGroup end
end

local function registered(id)
    local remote=x.ThingMgr.RemoteItemType
    local found,category=remote:TryGetValue(id)
    return found and category or nil
end

local function itemRule(id)
    local rule=rules[id]
    if rule then return rule.enabled end
    return registered(id)~=nil
end

local function registerAdditional(id,group)
    if registered(id) then return true end
    local remote=x.ThingMgr.RemoteItemType
    remote:set_Item(id,group)
    if registered(id)~=group then return false end
    ownedTypes[id]={remote=remote,group=group}
    return true
end

local function restoreAdditional()
    for id,entry in pairs(ownedTypes) do
        pcall(function()
            local exists,group=entry.remote:TryGetValue(id)
            if exists and group==entry.group then entry.remote:Remove(id) end
        end)
    end
    ownedTypes={}
end

local function loadAdditional()
    for id,rule in pairs(rules) do
        if rule.custom then
            pcall(function()
                local def=itemDefinition(id)
                local group=def and eligibleGroup(def)
                if group then registerAdditional(id,group) end
            end)
        end
    end
end

local function setItemRule(id,allow)
    local def=itemDefinition(id)
    if not def then return end
    local existing=rules[id]
    local custom=ownedTypes[id]~=nil or (existing and existing.custom==true)
    if not registered(id) then
        local group=allow and eligibleGroup(def)
        if not group or not registerAdditional(id,group) then return end
        custom=true
    end
    if allow and not custom then rules[id]=nil
    else rules[id]={enabled=allow,custom=custom==true} end
    return true
end

local function addButton(building)
    if not building or not building.IsValid or not building:IsSleeveSpace() then return end
    removeAction(building, "自动收纳")
    removeAction(building, managementTitle)
    if not portalReady(building,currentMap()) then return end
    addAction(building, "自动收纳","res/Sprs/ui/icon_hand",
        "GameMain:GetMod('TouchRemoteCollection'):Settings(bind)",
        (enabled and "已开启" or "已关闭").."，间隔 "..interval.." 秒。点击设置。")
    addAction(building, managementTitle,"res/Sprs/ui/icon_hand",
        "GameMain:GetMod('TouchRemoteCollection'):Manage(bind)",
        "搜索物品，设置是否参与自动收纳。")
end

local function ruleCaption(allow) return allow and "✓ 收录" or "× 不收录" end

function mod:Manage(building)
    local map=currentMap()
    local function valid() return currentMap()==map and storage(map) and portalReady(building,map) end
    if not valid() then return end
    local menu=GameMain:GetMod("ACSMobileScrollMenu",true)
    if not menu then return end
    local source,seen={},{}
    local function add(id)
        if type(id)~="string" or seen[id] then return end
        seen[id]=true
        local def=itemDefinition(id)
        if def and (registered(id) or eligibleGroup(def)) then
            local name=def.ThingName or id
            source[#source+1]={id=id,name=name~="" and name or id}
        end
    end
    local types=x.ThingMgr.RemoteItemType:GetEnumerator()
    while types:MoveNext() do add(types.Current.Key) end
    local names=x.ThingMgr.s_AllItemNames
    if names then
        for i=0,num(names.Count)-1 do add(names[i]) end
    end
    table.sort(source,function(a,b) return a.name==b.name and a.id<b.id or a.name<b.name end)
    local mode,show,refresh=0,nil,false
    local function close()
        menu:Close(mod)
        if refresh and valid() and view and view.map==map and view.window.isShowing then
            -- The native tab list is rebuilt by ShowStorage. On clients
            -- without that Lua binding it refreshes the next time it opens.
            pcall(function() view.window:ShowStorage(view.portal) end)
        end
    end
    show=function(query,offset)
        if not valid() then close();return end
        local rows={}
        for _,entry in ipairs(source) do
            local id=entry.id
            local allow=itemRule(id)
            if mode==0 or (allow and mode==1) or (not allow and mode==2) then
                rows[#rows+1]={
                    id=id,label=entry.name,search=entry.name.." "..id,
                    detail=registered(id) or "可添加至小乾坤界",
                    actions={{label=ruleCaption(allow),run=function(q,y)
                        if not valid() then return end
                        local wasRegistered=registered(id)~=nil
                        if not setItemRule(id,not itemRule(id)) then
                            world:ShowMsgBox("此物品无法注册到小乾坤界。",managementTitle)
                            return
                        end
                        if not wasRegistered then refresh=true end
                        show(q,y)
                    end}}
                }
            end
        end
        local controls={}
        for index,label in ipairs({"全部物品","已收录","不收录"}) do
            local filter=index-1
            controls[index]={label=mode==filter and "✓ "..label or label,run=function(q)
                mode=filter
                show(q,0)
            end}
        end
        local ok,err=menu:Show(mod,{
            title="小乾坤界 · 收录管理", rows=rows, searchable=true, searchPrompt="搜索名称或物品编号",
            rowActions=true, actions=controls, query=query, offset=offset, active=valid, back=close, close=close
        })
        if not ok and err then world:ShowMsgBox("无法打开收录管理。",managementTitle) end
    end
    show()
end

local function nativeWindow()
    local window
    pcall(function()
        local kind=CS.Wnd_RemoteStorage
        if kind and kind.HasInstance==true then window=kind.Instance end
    end)
    if not window then
        local root=CS.FairyGUI.GRoot.inst
        window=root and root:GetTopWindow()
        if view and window~=view.window then window=view.window end
    end
    local pane=window and window.isShowing and window.contentPane
    if pane and not pane.isDisposed and pane.resourceURL==remoteWindowURL then return window,pane end
end

local function closeView()
    local old=view
    view=nil
    if not old then return end
    for _,entry in ipairs(old.listeners) do pcall(function() entry[1]:Remove(entry[2]) end) end
    for _,button in ipairs(old.buttons) do
        if not button.isDisposed then
            button:RemoveFromParent()
            button:Dispose()
        end
    end
end

local function validView(v)
    return v==view and v.window.isShowing and v.window.contentPane==v.pane
        and currentMap()==v.map and storage(v.map)==v.ring and portalReady(v.portal,v.map)
end

local function updateCurrent(v)
    local button=v.buttons[1]
    local id=v.id
    local caption=id and ruleCaption(itemRule(id)) or "收录规则"
    if button.title~=caption then button.title=caption end
    button.grayed,button.touchable=id==nil,id~=nil
    button.tooltips=id and ((v.itemName or id).."的自动收纳规则，手动取放照常。") or "点选物品后可切换收录状态。"
    local batch=v.buttons[3]
    if batch then
        local ready=id~=nil and read(v.ring,id)>0
        batch.grayed,batch.touchable=not ready,ready
        batch.tooltips=ready and "对选中的物品使用批量操作。" or "点选库存中的物品后使用。"
    end
end

local function fitButton(button,width)
    local gui=CS.FairyGUI
    button:SetSize(width,26)
    local background=button:GetChild("n6")
    if background then background:SetXY(0,0);background:SetSize(width,26) end
    local caption=button:GetTextField()
    if caption then
        local format=caption.textFormat
        format.size=17
        caption.textFormat=format
        caption:SetXY(2,0)
        caption:SetSize(width-4,26)
        caption.autoSize=gui.AutoSizeType.Shrink
        caption.align,caption.verticalAlign=gui.AlignType.Center,gui.VertAlignType.Middle
    end
end

local function addNativeButton(v,name,caption,width)
    local button=CS.FairyGUI.UIPackage.CreateObject("InGame","WndBnt3_Freesize").asButton
    button.name,button.title=name,caption
    fitButton(button,width)
    v.pane:AddChild(button)
    v.buttons[#v.buttons+1]=button
    return button
end

local function bindListener(v,listener,action)
    listener:Add(action)
    v.listeners[#v.listeners+1]={listener,action}
end

local function syncView()
    local window,pane=nativeWindow()
    if view and (view.window~=window or view.pane~=pane or not validView(view)) then closeView() end
    if not pane then return end
    if not view then
        local map=currentMap()
        local ring=storage(map)
        local portal=ring and ring:GetFirstWorkThing()
        local grid=pane:GetChild("n5")
        if not grid or not grid.asList or not portalReady(portal,map) then return end
        local v={window=window,pane=pane,map=map,ring=ring,portal=portal,buttons={},listeners={}}
        view=v
        local batch=GameMain:GetMod("ACSMobileBatchActions",true)
        local batchAvailable=batch and type(batch.OpenRemote)=="function"
        local toggle=addNativeButton(v,"ACSRemoteItemRule","收录规则",96)
        local manage=addNativeButton(v,"ACSRemoteRuleManagement",managementTitle,86)
        if batchAvailable then
            local operations=addNativeButton(v,"ACSRemoteBatchOperations","批量操作",80)
            operations:SetXY(30,36)
            operations.onClick:Add(function()
                if validView(v) and v.id and read(v.ring,v.id)>0 then batch:OpenRemote(v.id) end
            end)
        end
        toggle.onClick:Add(function()
            if validView(v) and v.id and setItemRule(v.id,not itemRule(v.id)) then updateCurrent(v) end
        end)
        manage.onClick:Add(function() if validView(v) then mod:Manage(v.portal) end end)
        local function clear()
            if validView(v) then v.id,v.itemName=nil,nil;updateCurrent(v) end
        end
        bindListener(v,grid.asList.onClickItem,function(ctx)
            if not validView(v) then return end
            local row=ctx and ctx.data
            local id=row and row.data
            if type(id)~="string" then clear();return end
            local def=itemDefinition(id)
            if def and registered(id) then
                v.id,v.itemName=id,def.ThingName
                updateCurrent(v)
            else clear() end
        end)
        local tabs=pane:GetChild("Head")
        if tabs and tabs.asList then bindListener(v,tabs.asList.onClickItem,clear) end
        local search=pane:GetChild("n8")
        if search and search.asTextInput then bindListener(v,search.asTextInput.onChanged,clear) end
        updateCurrent(v)
    end
    local right=pane.width-30
    local manage,toggle=view.buttons[2],view.buttons[1]
    if view.right~=right then
        view.right=right
        manage:SetXY(right-manage.width,36)
        toggle:SetXY(manage.x-toggle.width-6,36)
    end
    if view.id then updateCurrent(view) end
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
local function available(item,map)
    return item and item.IsValid and item.AtG and item.map==map and not item.IsInRemote
        and item.Actable and not item.InDark and item.CanStack
        and (num(item.InWhoseBag) or 0)<=0 and (num(item.InWhoseHand) or 0)<=0
        and (num(item.EquipByWho) or 0)<=0 and (num(item.TaskFlag) or 0)==0
        and (num(item.Bind2Npc) or 0)==0 and not item.IsArt and not item.IsFaBao and not item.IsEnemyThing
        and not item.IsEsoterica and not item.IsMiBao and not item.LockSelf
end

local function collectOtherTypes(map,ring,holds)
    local types=x.ThingMgr.RemoteItemType
    local mgr=x.ThingMgr.Instance
    local awaken=x.TongLingMgr.Instance
    local plan={}
    local iter=types:GetEnumerator()
    while iter:MoveNext() do
        local id=iter.Current.Key
        local rule=rules[id]
        local list=not holds[id] and (not rule or rule.enabled) and map.Things:GetNameItemList(id)
        if list then
            for i=0,num(list.Count)-1 do
                local item=mgr:FindThingByID(num(list[i]))
                if available(item,map) and not awaken:GetTongLingData(num(item.ID)) then
                    local n=num(item.FreeCount)
                    if n>0 then plan[#plan+1]={id=id,item=item,count=n} end
                end
            end
        end
    end
    for _,row in ipairs(plan) do
        local item,id=row.item,row.id
        if available(item,map) and item.def and item.def.Name==id then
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
    active,nextView=true,0
    events:RegisterEvent(selected,function(_,building) addButton(building) end,self)
    events:RegisterEvent(changed,onStockChange,self)
    loadAdditional()
    local ring=storage(currentMap())
    if ring then sample(ring) end
end

function mod:OnRender()
    if not active or not CS.FairyGUI then return end
    local stamp=now()
    if stamp<nextView and stamp>=nextView-0.2 then return end
    nextView=stamp+0.2
    local ok,err=pcall(syncView)
    if not ok then
        closeView()
        if self.lastViewError~=err then
            self.lastViewError=err
            print("[TouchRemoteCollection] "..tostring(err))
        end
    end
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
    if not next(holds) and not next(rules) then
        map:CollectToRemoteStorage(portal.Key)
    else
        -- Some versions trim the Lua bindings for filtered collection. In
        -- that case this cycle waits without collecting protected goods.
        pcall(collectOtherTypes,map,ring,holds)
    end
end

function mod:AutomationStatus()
    if not enabled then return "关闭 · 点小乾坤界调整自动收纳" end
    local map=currentMap()
    local ring=storage(map)
    if not ring then return "已开启 · 等待小乾坤界可用" end
    if not portalReady(ring:GetFirstWorkThing(),map) then return "已开启 · 等待入口正常工作" end
    local held,stamp=0,now()
    for _,expires in pairs(protected) do if expires>stamp then held=held+1 end end
    return "每 "..interval.." 秒收纳 · 取出保护中 "..held.." 类"
end

function mod:OnSave()
    local copy={}
    for id,rule in pairs(rules) do copy[id]={enabled=rule.enabled,custom=rule.custom} end
    return {enabled=enabled,interval=interval,protected=remainingHolds(now()),rules=copy}
end
function mod:OnLoad(data)
    closeView()
    local menu=GameMain:GetMod("ACSMobileScrollMenu",true)
    if menu and menu.Close then menu:Close(mod) end
    restoreAdditional()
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
    rules={}
    for id,rule in pairs(type(saved.rules)=="table" and saved.rules or {}) do
        if type(id)=="string" and id~="" and type(rule)=="table" and type(rule.enabled)=="boolean" then
            rules[id]={enabled=rule.enabled,custom=rule.custom==true}
        end
    end
    if active then loadAdditional() end
    observed,balances,scanMode=nil,{},nil
    nextScan=stamp+interval
end
function mod:NeedSyncData() return true end
function mod:OnSyncSave() return self:OnSave() end
function mod:OnSyncLoad(data) self:OnLoad(data) end
function mod:OnLeave()
    active=false
    events:UnRegisterEvent(selected,self)
    events:UnRegisterEvent(changed,self)
    self:OnLoad(nil)
    self.lastViewError=nil
end
