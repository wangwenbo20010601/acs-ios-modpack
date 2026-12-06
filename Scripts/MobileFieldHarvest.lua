local harvest = GameMain:GetMod("ACSFieldHarvest")
local title, allTitle = "一键收获", "收获全部田地"
local allHotkey = "ACS_HarvestAllFields"
local active, busy, nextUpdate, registered, host, shown
local button, allButton, destinationButton, gateButton, wallsButton
local uncertain = {}

local function number(v) return type(v)=="number" and v or Lib.ToNumber(v) end
local function mapNow()
    local worldType=CS.XiaWorld and CS.XiaWorld.World
    local current=worldType and worldType.Instance
    return current and current.map
end
local function field(area,map)
    if area and area.map==map and area.def then
        local name=area.def.Name
        if name=="Plant" or name=="DisciplePlant" then return area end
    end
end
local function homeMap()
    local engine=CS.XiaWorld
    local current=engine.World.Instance
    local modes=engine.g_emGameMode
    if current and not GameMain:IsLoading() and (current.GameMode==modes.Normal or current.GameMode==modes.HardCore) then
        return current.map
    end
end
local function allFields(map)
    local engine=CS.XiaWorld
    local manager=engine.AreaMgr.Instance
    local player=engine.Fight.g_emFightCamp.Player
    local fields,seen={},{}
    for _,kind in ipairs({"Plant","DisciplePlant"}) do
        local list=manager:GetAreas(kind)
        for i=0,(list and number(list.Count) or 0)-1 do
            local area=list[i]
            if field(area,map) and area.def.Name==kind and area.Camp==player then
                local id=number(area.ID)
                if not seen[id] then
                    seen[id]=true
                    fields[#fields+1]={id=id,area=area}
                end
            end
        end
    end
    table.sort(fields,function(a,b) return a.id<b.id end)
    return fields
end
local function selected(map)
    local e=CS.XiaWorld
    local mode=e.UILogicMode_Select and e.UILogicMode_Select.Instance
    local logic=e.UILogicMgr and e.UILogicMgr.Instance
    if not mode or not logic or logic:GetCurMode()~=mode then return end
    local area=field(mode.CurSelectArea,map)
    if area then return area end
    if mode.SelectThings and number(mode.SelectThings.Count)>1 then return end
    local t=mode.CurSelectThing
    if not t or not t.IsValid or t.map~=map then return end
    local space=t.ThingType==CS.XiaWorld.g_emThingType.Space and t or t.SpaceThing
    return space and field(space.ParentArea,map)
end
local function worker(map)
    local best,score
    local list=map.Things:GetPlayerActiveNpcs(CS.XiaWorld.g_emNpcRaceType.Wisdom)
    for i=0,number(list.Count)-1 do
        local n=list[i]
        if n.IsValid and n.IsAlive and not n.IsDeath and n.map==map and n.AtG and not n.Hide
            and not n.IsPuppet and n.IsSmartRace and n.IsPlayerThing then
            local s=number(n:GetProperty("PlantHarvestYieldEfficiency"))
            if not best or (best.IsDisciple and not n.IsDisciple)
                or (best.IsDisciple==n.IsDisciple and (s>score or (s==score and number(n.ID)<number(best.ID)))) then
                best,score=n,s
            end
        end
    end
    return best,score
end

local function canReceiveHarvest(map,key,itemType)
    return key>0 and not map.Things:GetThingAtGrid(key,itemType)
        and map:GirdCanDrop(key,1,nil,false,nil)
end

local function canHarvestHere(map,key,itemType)
    if canReceiveHarvest(map,key,itemType) then return true end
    -- The game's harvest drop routines search outward from the plant within
    -- this same radius. Native harvest owns the rolls and their placement.
    local found=false
    GridMgr:DoAroundKeyLua(key,50,function(_,candidate)
        candidate=number(candidate)
        if candidate~=key and canReceiveHarvest(map,candidate,itemType) then
            found=true
            return false
        end
        return true
    end)
    return found
end

local function destinationRoute(map)
    local config=GameMain:GetMod("ACSFieldHarvestDestination",true)
    local spec=config and config.Get and config:Get(map)
    if not spec then return end
    local target,reason=config:Resolve(map,spec)
    if not target then return nil,reason end
    local movement=GameMain:GetMod("TouchStackMove",true)
    if not movement or not movement.HarvestCapacity or not movement.DepositHarvest then
        return nil,"当前无法使用收成直送。请重新加载模组，或先恢复就近落地。"
    end
    local route={movement=movement,keys={}}
    if spec.kind=="storage" then
        route.storage=target
        local cells=target.m_lisGrids
        local ordered,seen={},{}
        for i=0,number(cells.Count)-1 do
            local key=number(cells[i])
            if not seen[key] then
                seen[key]=true
                local xy=GridMgr:Key2P(key)
                ordered[#ordered+1]={key=key,x=number(xy[0]),y=number(xy[1])}
            end
        end
        table.sort(ordered,function(a,b)
            if a.x~=b.x then return a.x<b.x end
            return a.y>b.y
        end)
        for _,cell in ipairs(ordered) do route.keys[#route.keys+1]=cell.key end
        route.name=target.Name and target.Name~="" and "仓库「"..target.Name.."」" or "指定仓库"
    else
        route.point=target
        route.name="指定位置"
        route.keys[1]=target
        local seen={[target]=true}
        GridMgr:DoAroundKeyLua(target,4,function(_,candidate)
            local key=number(candidate)
            if key>0 and not seen[key] and not map:IsInDark(key,true) and map:CheckGridWalkAble(key,false)
                and not map.Things:GetThingAtGrid(key,CS.XiaWorld.g_emThingType.Plant) then
                seen[key]=true
                route.keys[#route.keys+1]=key
            end
            return true
        end)
    end
    return route
end

local function itemOnMap(item,map)
    return item and item.IsValid and item.AtG and item.map==map
        and item.ThingType==CS.XiaWorld.g_emThingType.Item and item.def
end

local function visitNamed(map,manager,names,visit)
    local typed=type(manager.GetThingList)=="function"
    for name in pairs(names) do
        local list=typed and manager:GetThingList(CS.XiaWorld.g_emThingType.Item,name)
            or (not typed and map.Things:GetNameItemList(name))
        if list then
            for i=0,number(list.Count)-1 do
                local item=list[i]
                if not typed then item=manager:FindThingByID(number(item)) end
                if itemOnMap(item,map) and item.def.Name==name then visit(item) end
            end
        end
    end
end

local function capture(map,plant)
    local manager=CS.XiaWorld.ThingMgr.Instance
    local data=plant.def.Harvest
    local names,before={},{}
    local function namesFrom(list)
        if not list or not list.Count then return end
        for i=0,number(list.Count)-1 do
            local entry=list[i]
            local name=entry and entry.ThingDef
            if type(name)=="string" and name~="" then names[name]=true end
        end
    end
    namesFrom(data.HarvestItems)
    namesFrom(data.HighHarvestItems)
    visitNamed(map,manager,names,function(item) before[number(item.ID)]=number(item.Count) end)
    local mid=manager.mid
    return {names=names,before=before,firstId=mid and number(mid),manager=manager,key=number(plant.Key)}
end

local function capturedDrops(map,snapshot,returned)
    local result,seen={},{}
    local function add(item)
        if not itemOnMap(item,map) then return end
        local id=number(item.ID)
        if seen[id] then return end
        local before=snapshot.before[id]
        if not before and (snapshot.names[item.def.Name] or (snapshot.firstId and id>=snapshot.firstId)) then
            before=0
        end
        if before then
            local amount=number(item.Count)-before
            if amount>0 then
                seen[id]=true
                result[#result+1]={item=item,count=amount,new=before==0}
            end
        end
    end
    if returned then for i=0,number(returned.Count)-1 do add(returned[i]) end end
    -- Native returns the regular list. Some versions also emit a separate
    -- high-quality drop list without returning it. Track only declared
    -- harvest definitions and positive count changes in the native radius.
    local origin=GridMgr:Key2P(snapshot.key)
    local x,y=number(origin[0]),number(origin[1])
    visitNamed(map,snapshot.manager,snapshot.names,function(item)
        local id=number(item.ID)
        if not seen[id] and number(item.Count)>(snapshot.before[id] or 0) then
            local point=GridMgr:Key2P(number(item.Key))
            if math.abs(number(point[0])-x)<=50 and math.abs(number(point[1])-y)<=50 then add(item) end
        end
    end)
    table.sort(result,function(a,b) return number(a.item.ID)<number(b.item.ID) end)
    return result
end

local function clearUnclaimedCarry(item)
    local command=item:CheckCommandSingle("Carry",false)
    if command and not command.IsLocked and not command.OnlyWorkOn and command.HaveLocked~=true then
        item:RemoveCommand("Carry",false)
    end
end

local function deliver(map,route,drop)
    local item,remaining=drop.item,drop.count
    local inStorage=route.storage and item.SpaceThing and item.SpaceThing.ParentArea==route.storage
    if (route.point and number(item.Key)==route.point) or (inStorage and not drop.new) then
        if drop.new then clearUnclaimedCarry(item) end
        return remaining
    end
    local empty={}
    local problem
    local function send(key)
        local moved,why=route.movement:DepositHarvest(map,item,key,route.storage,remaining)
        remaining=remaining-moved
        problem=why
        return not why
    end
    local function finish()
        if remaining>0 and drop.new and itemOnMap(item,map) then clearUnclaimedCarry(item) end
        return inStorage and drop.count or drop.count-remaining,problem
    end
    if route.point and route.movement:HarvestCapacity(map,item,route.point)>0 then
        if not send(route.point) or remaining<=0 then return finish() end
    end
    for _,key in ipairs(route.keys) do
        if key~=route.point then
            local room,occupied=route.movement:HarvestCapacity(map,item,key,route.storage)
            if room>0 then
                if occupied then
                    if not send(key) or remaining<=0 then return finish() end
                elseif not inStorage then empty[#empty+1]=key end
            end
        end
    end
    for _,key in ipairs(empty) do
        if not send(key) or remaining<=0 then break end
    end
    return finish()
end

local function harvestFactor(efficiency)
    local driver=CS.XiaWorld.GameEventMgr.Instance:GetCurDriver()
    return efficiency*(1+(driver and number(driver.DropAddp) or 0))
end

local function collect(area,map,route,gate,npc,factor,stats)
    local types=CS.XiaWorld.g_emThingType
    local keys,seen={},{}
    for i=0,number(area.m_lisGrids.Count)-1 do
        local key=number(area.m_lisGrids[i])
        if not seen[key] then keys[#keys+1]=key; seen[key]=true end
    end
    for _,key in ipairs(keys) do
        local space=map.Things:GetThingAtGrid(key,types.Space)
        local plant=space and space.ParentArea==area and space.CurThing
        if plant and plant.ThingType==types.Plant and plant.IsValid and plant.map==map
            and number(plant.Key)==key and map.Things:GetThingAtGrid(key,types.Plant)==plant then
            local id=tostring(number(plant.ID))
            if not plant.IsRiped then
                uncertain[id]=nil
            elseif plant.def.Harvest and plant.def.Harvest.HarvestItems
                and plant.def.Harvest:CheckHarvestTag(CS.XiaWorld.g_emHarvestTag.Harvest)
                and number(plant:GetHarvestValue())>0
                and (not gate or not gate.CanHarvestPlant or gate:CanHarvestPlant(map,area,plant)) then
                local order=plant:CheckCommandSingle("Harvest",false)
                if uncertain[id] then
                    stats.failed=stats.failed+1
                elseif order and (order.IsLocked or order.OnlyWorkOn) then
                    stats.working=stats.working+1
                elseif not canHarvestHere(map,key,types.Item) then
                    stats.blocked=stats.blocked+1
                else
                    local snapshot=route and capture(map,plant)
                    -- DoHarvest itself rolls and places all drops, then consumes or resets the plant.
                    -- Keep this ID if native work throws after dropping but before resetting maturity.
                    uncertain[id]=true
                    local ok,result=pcall(plant.DoHarvest,plant,npc,true,factor)
                    if plant.IsValid and plant.IsRiped then
                        stats.failed=stats.failed+1
                        if not ok then print("[ACSFieldHarvest] "..tostring(result)) end
                    else
                        uncertain[id]=nil
                        stats.done=stats.done+1
                        if gate and gate.RecordHarvest then gate:RecordHarvest(plant) end
                        local drops=route and capturedDrops(map,snapshot,ok and result)
                        if order and plant.IsValid and plant:CheckCommandSingle("Harvest",false)==order then
                            plant:RemoveCommand("Harvest")
                        end
                        if drops then
                            for _,drop in ipairs(drops) do
                                local delivered,amount,why=pcall(deliver,map,route,drop)
                                if delivered then
                                    stats.sent=stats.sent+amount
                                    stats.left=stats.left+drop.count-amount
                                end
                                if not delivered or why then
                                    stats.deliveryErrors=stats.deliveryErrors+1
                                    print("[ACSFieldHarvest] "..tostring(delivered and why or amount))
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end

local function newStats()
    return {done=0,blocked=0,working=0,failed=0,sent=0,left=0,deliveryErrors=0}
end

local function describe(msg,stats,route)
    if stats.blocked>0 then msg=msg.." "..stats.blocked.." 株附近无可用空格，腾出地面后可重试。" end
    if stats.working>0 then msg=msg.." "..stats.working.." 株已有弟子收获。" end
    if stats.failed>0 then msg=msg.." "..stats.failed.." 株的原生收获状态未能确认，本次已跳过。" end
    if route then
        msg=msg.." 已直接送往"..route.name.." "..stats.sent.." 个。"
        if stats.left>0 then msg=msg.." "..stats.left.." 个放不下或仓库不接收，保留在收获处。" end
        if stats.deliveryErrors>0 then msg=msg.." "..stats.deliveryErrors.." 堆的送达状态未能确认，请核对。" end
    end
    return msg
end

local function checkGate(gate,map,area)
    if gate and gate.CanHarvest then return gate:CanHarvest(map,area) end
    return true
end

local function run(caption,action)
    busy=true
    local ok,msg=pcall(action)
    busy=false
    if not ok then
        print("[ACSFieldHarvest] "..tostring(msg))
        msg="收获中断，已完成的作物保留。"
    end
    world:ShowMsgBox(msg,caption)
end

function harvest:Run(map,area)
    if busy or not map or map~=mapNow() or not field(area,map) then return end
    run(title,function()
        local gate=GameMain:GetMod("ACSFieldHarvestGate",true)
        local ready,why=checkGate(gate,map,area)
        if not ready then return why or "等整块田成熟后再收获。" end
        local route,reason=destinationRoute(map)
        if reason then return reason end
        local npc,efficiency=worker(map)
        if not npc then return "当前地图没有可用于结算收成的本门弟子。" end
        local stats=newStats()
        collect(area,map,route,gate,npc,harvestFactor(efficiency),stats)
        return describe("本区域已收获 "..stats.done.." 株。",stats,route)
    end)
end

function harvest:RunAll()
    if busy then return end
    local windows=GameMain:GetMod("Windows",true)
    local picker=windows and windows:GetWindow("ModListWindow")
    if picker and picker.window and picker.window.isShowing then picker:Hide() end
    local map=homeMap()
    if not map then world:ShowMsgBox("请先进入门派主地图。",allTitle);return end
    run(allTitle,function()
        local fields=allFields(map)
        if #fields==0 then return "当前地图没有本门农田或药田。" end
        local route,reason=destinationRoute(map)
        if reason then return reason end
        local npc,efficiency=worker(map)
        if not npc then return "当前地图没有可用于结算收成的本门弟子。" end
        local gate=GameMain:GetMod("ACSFieldHarvestGate",true)
        local factor,stats=harvestFactor(efficiency),newStats()
        local harvested,waiting,faults=0,0,0
        for _,entry in ipairs(fields) do
            local area=entry.area
            local before=stats.done
            local ok,ready=pcall(function()
                if not checkGate(gate,map,area) then return false end
                collect(area,map,route,gate,npc,factor,stats)
                return true
            end)
            if stats.done>before then harvested=harvested+1 end
            if not ok then
                faults=faults+1
                print("[ACSFieldHarvest] "..tostring(ready))
            elseif not ready then waiting=waiting+1 end
        end
        local msg="已收获 "..harvested.." 块田、"..stats.done.." 株作物。"
        if waiting>0 then msg=msg.." "..waiting.." 块田未达到整田收获条件，已跳过。" end
        if faults>0 then msg=msg.." "..faults.." 块田未能完整处理，已完成部分保留。" end
        return describe(msg,stats,route)
    end)
end

local function register()
    local adapter=GameMain:GetMod("Jai_HotkeyAdapter",true)
    if adapter and adapter~=registered and adapter.register then
        adapter:register("地图工具",allTitle,function() harvest:RunAll() end)
        registered=adapter
    end
end

function harvest:OnSetHotKey()
    return {{ID=allHotkey,Name=allTitle,Type="Mod",InitialKey1="",InitialKey2="",IgnoreCombinationkeys=""}}
end
function harvest:OnHotKey(id,state)
    if id==allHotkey and state=="down" then self:RunAll() end
end

function harvest:OnSave() return {uncertain=uncertain} end
function harvest:OnLoad(data) uncertain=(data and data.uncertain) or {} end
function harvest:OnEnter()
    active=true
    nextUpdate=nil
    register()
end
local function disposeButtons()
    if button and not button.isDisposed then button:Dispose() end
    if allButton and not allButton.isDisposed then allButton:Dispose() end
    if destinationButton and not destinationButton.isDisposed then destinationButton:Dispose() end
    if gateButton and not gateButton.isDisposed then gateButton:Dispose() end
    if wallsButton and not wallsButton.isDisposed then wallsButton:Dispose() end
    button,allButton,destinationButton,gateButton,wallsButton,host=nil,nil,nil,nil,nil,nil
end
function harvest:OnLeave()
    active,busy,shown,uncertain=false,false,nil,{}
    disposeButtons()
end
local function addButton(ui,name,caption,action)
    local ok,obj=pcall(UIPackage.CreateObjectFromURL,"ui://ncbwb41mv6076")
    local control=ok and obj and obj.asButton
    if not control then
        if ok and obj then obj:Dispose() end
        control=UIPackage.CreateObject("Jai_HotkeyAdapter","OpenButton")
        control:GetChild("icon").visible=false
    end
    control.name,control.title=name,caption
    control:SetSize(140,48)
    ui:AddChild(control)
    control.onClick:Add(function()
        local current=mapNow()
        local game=CS.Wnd_GameMain and CS.Wnd_GameMain.Instance
        if active and control.visible and not control.isDisposed and shown
            and game and host==ui and ui==game.UIInfo and selected(current)==shown then
            action(current,shown)
        end
    end)
    return control
end
local function place(ui,control,order)
    control.visible=true
    if GameMain.ACSRightButton then GameMain.ACSRightButton(ui,control,order)
    else control:SetXY(math.max(0,ui.width-control.width-12),math.max(0,ui.height*0.25)+(order-41)*52) end
end
local function update()
    local map=mapNow()
    shown=map and selected(map)
    local game=CS.Wnd_GameMain and CS.Wnd_GameMain.Instance
    local ui=game and game.UIInfo
    if not ui or not shown then
        if button and not button.isDisposed then button.visible=false end
        if allButton and not allButton.isDisposed then allButton.visible=false end
        if destinationButton and not destinationButton.isDisposed then destinationButton.visible=false end
        if gateButton and not gateButton.isDisposed then gateButton.visible=false end
        if wallsButton and not wallsButton.isDisposed then wallsButton.visible=false end
        return
    end
    if ui~=host then
        disposeButtons()
        host=ui
    end
    if not button or button.isDisposed then
        button=addButton(ui,"ACSFieldHarvest",title,function(current,area)
            harvest:Run(current,area)
        end)
    end
    place(ui,button,41)
    if not allButton or allButton.isDisposed then
        allButton=addButton(ui,"ACSFieldHarvestAll",allTitle,function() harvest:RunAll() end)
    end
    place(ui,allButton,46)
    local destination=GameMain:GetMod("ACSFieldHarvestDestination",true)
    if destination and destination.Open then
        if not destinationButton or destinationButton.isDisposed then
            destinationButton=addButton(ui,"ACSFieldHarvestDestination","收获去向",function() destination:Open() end)
        end
        place(ui,destinationButton,42)
    end
    local gate=GameMain:GetMod("ACSFieldHarvestGate",true)
    if gate and gate.Toggle then
        if not gateButton or gateButton.isDisposed then
            gateButton=addButton(ui,"ACSFieldHarvestGate","等全熟收获",function() gate:Toggle() end)
        end
        local caption=gate:IsEnabled() and "等全熟收获 · 开" or "等全熟收获 · 关"
        if gateButton.title~=caption then gateButton.title=caption end
        place(ui,gateButton,45)
    end
    local wallMenu=GameMain:GetMod("ACSFieldWallMenu",true)
    if wallMenu and wallMenu.CanOpen and wallMenu:CanOpen(shown) then
        if not wallsButton or wallsButton.isDisposed then
            wallsButton=addButton(ui,"ACSFieldWalls","规划围墙",function(_,area)
                if wallMenu:CanOpen(area) then wallMenu:Open() end
            end)
        end
        place(ui,wallsButton,43)
    elseif wallsButton and not wallsButton.isDisposed then
        wallsButton.visible=false
    end
end
function harvest:OnRender()
    if not active then return end
    local clock=CS.UnityEngine and CS.UnityEngine.Time
    local now=clock and clock.realtimeSinceStartup
    if type(now)=="number" then
        if nextUpdate and now<nextUpdate and now>=nextUpdate-0.2 then return end
        nextUpdate=now+0.2
    end
    local ok,err=pcall(function()
        if not registered then register() end
        update()
    end)
    if not ok and self.lastError~=tostring(err) then
        self.lastError=tostring(err)
        print("[ACSFieldHarvest] "..self.lastError)
    end
end
