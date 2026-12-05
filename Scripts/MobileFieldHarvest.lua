local harvest = GameMain:GetMod("ACSFieldHarvest")
local title = "一键收获"
local active, busy, nextUpdate, button, wallsButton, host, shown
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

local function collect(area,map)
    local npc,efficiency=worker(map)
    if not npc then return "当前地图没有可用于结算收成的本门弟子。" end
    local driver=CS.XiaWorld.GameEventMgr.Instance:GetCurDriver()
    local factor=efficiency*(1+(driver and number(driver.DropAddp) or 0))
    local types=CS.XiaWorld.g_emThingType
    local keys,seen={},{}
    for i=0,number(area.m_lisGrids.Count)-1 do
        local key=number(area.m_lisGrids[i])
        if not seen[key] then keys[#keys+1]=key; seen[key]=true end
    end
    local done,blocked,working,failed=0,0,0,0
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
                and number(plant:GetHarvestValue())>0 then
                local order=plant:CheckCommandSingle("Harvest",false)
                if uncertain[id] then
                    failed=failed+1
                elseif order and (order.IsLocked or order.OnlyWorkOn) then
                    working=working+1
                elseif not canHarvestHere(map,key,types.Item) then
                    blocked=blocked+1
                else
                    -- DoHarvest itself rolls and places all drops, then consumes or resets the plant.
                    -- Keep this ID if native work throws after dropping but before resetting maturity.
                    uncertain[id]=true
                    local ok,err=pcall(function() plant:DoHarvest(npc,true,factor) end)
                    if plant.IsValid and plant.IsRiped then
                        failed=failed+1
                        if not ok then print("[ACSFieldHarvest] "..tostring(err)) end
                    else
                        uncertain[id]=nil
                        done=done+1
                        if order and plant.IsValid and plant:CheckCommandSingle("Harvest",false)==order then
                            plant:RemoveCommand("Harvest")
                        end
                    end
                end
            end
        end
    end
    local msg="本区域已收获 "..done.." 株。"
    if blocked>0 then msg=msg.." "..blocked.." 株附近无可用空格，腾出地面后可重试。" end
    if working>0 then msg=msg.." "..working.." 株已有弟子收获。" end
    if failed>0 then msg=msg.." "..failed.." 株的原生收获状态未能确认，本次已跳过。" end
    return msg
end
function harvest:Run(map,area)
    if busy or not map or map~=mapNow() or not field(area,map) then return end
    busy=true
    local ok,msg=pcall(collect,area,map)
    busy=false
    if not ok then
        print("[ACSFieldHarvest] "..tostring(msg))
        msg="收获中断，已完成的作物保留。"
    end
    world:ShowMsgBox(msg,title)
end
function harvest:OnSave() return {uncertain=uncertain} end
function harvest:OnLoad(data) uncertain=(data and data.uncertain) or {} end
function harvest:OnEnter() active=true; nextUpdate=nil end
local function disposeButtons()
    if button and not button.isDisposed then button:Dispose() end
    if wallsButton and not wallsButton.isDisposed then wallsButton:Dispose() end
    button,wallsButton,host=nil,nil,nil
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
    local ok,err=pcall(update)
    if not ok and self.lastError~=tostring(err) then
        self.lastError=tostring(err)
        print("[ACSFieldHarvest] "..self.lastError)
    end
end
