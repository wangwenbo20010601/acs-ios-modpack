local env = GameMain:GetMod("ACSMapEnvironment")
local settings = {rooms={}, growth=1, revealed=false}
local currentMap, revealedMap, driverChange
local locked = {}
local elapsed, generation = 0, 0

local function number(value)
    if type(value) == "number" then return value end
    if type(value) == "string" then return tonumber(value) end
    if value ~= nil then
        local ok, n = pcall(Lib.ToNumber, value)
        if ok and type(n) == "number" then return n end
    end
end

local function homeMap()
    local engine = CS.XiaWorld
    local state = engine.World.Instance
    if not state or not state.map or GameMain:IsLoading() then return nil end
    local mode = state.GameMode
    if mode == engine.g_emGameMode.Normal or mode == engine.g_emGameMode.HardCore then return state.map end
end

local function message(body,title) world:ShowMsgBox(body,title) end

-- The mobile stock RPG maps also call Map:SetNoFog(). The native map serializer
-- stores NoFog and restores the fog renderer on load.
local function reveal(map)
    if revealedMap == map then return end
    if map.NoFog ~= true then map:SetNoFog() end
    if map.NoFog == true then
        -- A mobile camera can be recreated after reading an already revealed map.
        -- Align its renderer once without changing the global GameMain.NoFog flag.
        pcall(function()
            local fog=CS.MapRender.Instance.Fog
            if fog and fog.enabled then fog.enabled=false end
        end)
        settings.revealed, revealedMap = true, map
    end
end

local function roomAt(key)
    return CS.XiaWorld.AreaMgr.Instance:CheckArea(key,"Room")
end

-- AreaRoom.Step subtracts dt and returns early while lastupdate > 0.
-- The same method also handles dirty room data after its temperature loop.
-- Service those flags separately and use a finite delay that expires on its own.
local function pin(room,target)
    if type(room.DoUpdateData) ~= "function" or not number(room.lastupdate)
        or not number(room.m_fTemperature) or not number(room.m_fTemperatureOffset)
        or not number(room.UpdateDataFlag) then
        error("当前版本未开放房间温控字段")
    end
    if number(room.UpdateDataFlag) > 0 then
        room:DoUpdateData()
        room.UpdateDataFlag = 0
    end
    room.m_fTemperature = target
    room.m_fTemperatureOffset = 0
    -- Float field round-off also occurs for values entered with decimals.
    local actual = number(room.Temperature)
    if not actual or math.abs(actual-target) > 0.0001*math.max(1,math.abs(target)) then
        error("未能写入房间温度")
    end
    room.lastupdate = 30
    if number(room.lastupdate) ~= 30 then error("未能暂停该房间的温度运算") end
end

local function release(room)
    pcall(function() room.lastupdate=0 end)
end

local function refreshRooms()
    local active = {}
    -- The newest setting wins if knocking down an interior wall joins two rooms.
    for i=#settings.rooms,1,-1 do
        local entry = settings.rooms[i]
        local room = roomAt(entry.key)
        if room then
            if active[room] then
                table.remove(settings.rooms,i)
            else
                local ok,err = pcall(pin,room,entry.temp)
                if ok then active[room]=true
                elseif not entry.warned then
                    entry.warned=true
                    world:ShowMsgBox("该房间的温控未能启用："..tostring(err),"房间温控")
                end
            end
        end
    end
    for room in pairs(locked) do if not active[room] then release(room) end end
    locked=active
end

local function restoreDriver()
    if not driverChange then return end
    local change=driverChange
    change.driver.GrowAddp=change.base + (number(change.driver.GrowAddp)-change.written)
    driverChange=nil
end

-- Only edit the active event driver's transient growth coefficient. Native
-- save data records the driver ID / difficulty pack, not the driver object.
-- Preserve difficulty/mutation and other mods' additive changes when scaling.
local function grow(factor)
    if factor == 1 then restoreDriver(); return end
    local engine=CS.XiaWorld
    local driver=engine.GameEventMgr.Instance:GetCurDriver()
    -- Older mobile releases expose GrowAddp but have no separate runtime bonus.
    local hasOther,other=pcall(function() return number(engine.RuntimeVar.Var.PlantGrowthAddP) end)
    other=hasOther and other or 0
    local live=number(driver.GrowAddp)
    if not live then error("当前版本未开放植物生长系数") end
    if driverChange and driverChange.driver~=driver then restoreDriver() end
    local base=live
    if driverChange then base=driverChange.base+(live-driverChange.written) end
    local wanted=base+(factor-1)*(1+base+other)
    if live ~= wanted then driver.GrowAddp=wanted end
    local written=number(driver.GrowAddp)
    if not written or math.abs(written-wanted)>0.00001*math.max(1,math.abs(wanted)) then
        driver.GrowAddp=base
        driverChange=nil
        error("游戏未采用新的植物生长系数")
    end
    driverChange={driver=driver,base=base,written=written}
end

local function clearLive()
    for room in pairs(locked) do release(room) end
    locked={}
    pcall(restoreDriver)
    driverChange=nil
    currentMap,revealedMap=nil,nil
    elapsed=0
    generation=generation+1
end

local function syncMap(map)
    if map~=currentMap then
        clearLive()
        currentMap=map
    end
end

local function noticeOnce(self,key,fn,...)
    local ok,err=pcall(fn,...)
    if not ok and not self[key] then
        self[key]=true
        message(tostring(err),"地图环境")
    end
    if ok then self[key]=nil end
end

function env:OnStep(dt)
    elapsed=elapsed+(number(dt) or 0)
    if elapsed<1 then return end
    elapsed=0
    local map=homeMap()
    syncMap(map)
    if not map then return end
    noticeOnce(self,"fogError",reveal,map)
    if #settings.rooms>0 or next(locked) then noticeOnce(self,"roomError",refreshRooms) end
    if settings.growth~=1 or driverChange then noticeOnce(self,"growthError",grow,settings.growth) end
end

function env:OnAfterLoad()
    -- A legacy save has no mod settings. Upgrade it even when loaded on pause.
    self:OnStep(1)
end

local function textEntry(initial,caption,callback)
    CS.Wnd_Message.Show(tostring(initial),2,function(value)
        if value~=nil then callback(tostring(value):match("^%s*(.-)%s*$")) end
    end,true,caption,1,0,"")
end

local function anchor(room,map)
    if not room or room.map~=map then return end
    local keys=room.m_lisGrids
    if keys then
        for i=0,number(keys.Count)-1 do
            local key=number(keys[i])
            if key and roomAt(key)==room then return key end
        end
    end
end

local function shape(room)
    local grids=room.m_lisGrids
    if not grids then return end
    local keys={}
    for i=0,number(grids.Count)-1 do keys[#keys+1]=number(grids[i]) end
    return table.concat(keys,",")
end

local function editTemperatures(map, targets, batch, valid)
    local caption=batch and ("已选 "..#targets.." 间，输入目标温度（℃）或「自动」") or "目标温度（℃），输入「自动」解除"
    local initial=batch and 20 or number(targets[1].room.Temperature)
    if not initial then message("当前版本未能读取房间温度。","房间温控"); return end
    local ok=pcall(textEntry,string.format("%.2f",initial),caption,function(text)
        if not valid(map) then return end
        generation=generation+1
        local automatic=text=="自动"
        local value=tonumber(text)
        if not automatic and (not value or not (value>=-273 and value<math.huge)) then
            message("请输入不低于 -273℃ 的数字，或输入「自动」。","房间温控"); return
        end
        local succeeded,applied,missing,failed={},0,0,0
        local firstError
        for _,entry in ipairs(targets) do
            local room=entry.room
            if roomAt(entry.key)~=room or (entry.shape and shape(room)~=entry.shape) then
                missing=missing+1
            else
                local done,reason=pcall(function()
                    if automatic then
                        if locked[room] then
                            room.lastupdate=0
                            assert(number(room.lastupdate)==0,"未能恢复房间温度运算")
                        end
                    else pin(room,value) end
                end)
                if done then
                    locked[room]=not automatic or nil
                    succeeded[room]=true
                    applied=applied+1
                else
                    firstError=firstError or tostring(reason)
                    failed=failed+1
                end
            end
        end
        local remaining={}
        for _,entry in ipairs(settings.rooms) do
            if not succeeded[roomAt(entry.key)] then remaining[#remaining+1]=entry end
        end
        if not automatic then
            for _,entry in ipairs(targets) do
                if succeeded[entry.room] then remaining[#remaining+1]={key=entry.key,temp=value} end
            end
        end
        settings.rooms=remaining
        if not batch then
            if missing>0 then message("这个房间已经改变，请重新选取。","房间温控")
            elseif failed>0 then message((automatic and "未能解除：" or "未能锁定：")..firstError,"房间温控")
            else message(automatic and "该房间已恢复自然温度运算。" or "该房间已锁定为 "..text.."℃。","房间温控") end
        else
            local msg=automatic and ("已解除所选 "..applied.." 间房的恒温。") or ("已将所选 "..applied.." 间房设为 "..text.."℃。")
            if missing>0 then msg=msg.." 跳过 "..missing.." 间已变化的房间。" end
            if failed>0 then msg=msg.." "..failed.." 间未能设置："..firstError end
            message(msg,"批量房间温控")
        end
    end)
    if not ok then message("未能打开温度输入框。","房间温控") end
end

local function roomSession()
    local map=homeMap()
    if not map then message("请先进入门派主地图。","房间温控"); return end
    syncMap(map)
    generation=generation+1
    local session=generation
    return map,function(m) return session==generation and m==map and homeMap()==map end
end

function env:RoomPicker(selectedRoom,key)
    local map,valid=roomSession()
    if not map then return end
    if selectedRoom then
        if roomAt(key)==selectedRoom then editTemperatures(map,{{room=selectedRoom,key=key}},false,valid) end
        return
    end
    world:EnterUILuaMode("TableCtrl",{
        Self=self, KC="InLight", HeadMsg="点房间内的一格，设置或解除恒温",
        Check=function(_,m,k)
            local key=number(k)
            return valid(m) and key~=nil and roomAt(key)~=nil
        end,
        Apply=function(_,m,k)
            local key=number(k)
            if not valid(m) or not key then return end
            local room=roomAt(key)
            if room then editTemperatures(map,{{room=room,key=key}},false,valid) end
        end
    })
end

local function roomLabel(room,key)
    local name=room.Name
    if type(name)~="string" or name=="" then name="房间" end
    local ok,x,y=pcall(function()
        local p=GridMgr:Key2P(key)
        return number(p[0]),number(p[1])
    end)
    return name.."　"..(ok and x and y and ("("..x..", "..y..")") or ("地格 "..key))
end

function env:BatchRoomPicker()
    local map,valid=roomSession()
    if not map then return end
    local list=CS.XiaWorld.AreaMgr.Instance:GetAreas("Room")
    local rows,seen={},{}
    if list then
        for i=0,number(list.Count)-1 do
            local room=list[i]
            if room and not seen[room] then
                local key=anchor(room,map)
                if key then rows[#rows+1]={key=key,room=room,shape=shape(room)};seen[room]=true end
            end
        end
    end
    if #rows==0 then message("当前地图没有可选的室内房间。","批量房间温控");return end
    table.sort(rows,function(a,b)return a.key<b.key end)
    local names={}
    for i,row in ipairs(rows) do names[i]=roomLabel(row.room,row.key) end
    world:ShowSelectBox("勾选要调温的房间",names,0,#rows,function(indices)
        if not indices or not valid(map) then return end
        local targets,picked={},{}
        for i=0,number(indices.Count)-1 do
            local n=number(indices[i]); local row=n and rows[n+1]
            if row and not picked[row.room] then targets[#targets+1]=row;picked[row.room]=true end
        end
        if #targets>0 then editTemperatures(map,targets,true,valid) end
    end)
end

function env:GrowthPicker()
    local map=homeMap()
    if not map then message("请先进入门派主地图。","植物生长倍率"); return end
    syncMap(map)
    generation=generation+1
    local session=generation
    textEntry(settings.growth,"植物生长倍率（0 暂停，1 为原速，支持小数）",function(text)
        if session~=generation or map~=homeMap() then return end
        generation=generation+1
        local value=tonumber(text)
        if not value or not (value>=0 and value<=1000) then
            message("请输入 0 至 1000 的倍率。","植物生长倍率")
            return
        end
        local ok,err=pcall(grow,value)
        if not ok then message("未能设置生长倍率："..tostring(err),"植物生长倍率"); return end
        settings.growth=value
        message("本存档的植物生长倍率为 "..text.." 倍。","植物生长倍率")
    end)
end

local actions={
    {id="ACSRoomThermostat",label="房间温控",method="RoomPicker"},
    {id="ACSBatchRoomThermostat",label="批量房间温控",method="BatchRoomPicker"},
    {id="ACSPlantMultiplier",label="植物生长倍率",method="GrowthPicker"}
}

local roomHud,roomButtons,displayed,nextHud
local entered=false
local function dropHud()
    if roomButtons then
        for _,b in ipairs(roomButtons) do if not b.isDisposed then b:Dispose() end end
    end
    roomButtons,roomHud,displayed=nil,nil,nil
end

local function selectedRoom()
    local map=homeMap()
    if not map then return end
    local engine=CS.XiaWorld
    local s=engine.UILogicMode_Select.Instance
    local logic=engine.UILogicMgr.Instance
    if not s or (logic and logic:GetCurMode()~=s) then return end
    local kind=engine.g_emSelectThingSort
    local key,room
    if s.CurSelectType==kind.RoomSpace then
        room=s.CurSelectArea
        key=number(s.CurSelectKey)
        if not key or key<0 or roomAt(key)~=room then key=anchor(room,map) end
    elseif s.CurSelectType==kind.Building and s.CurSelectThing then
        local t=s.CurSelectThing
        if not t.IsValid or t.map~=map or (s.SelectThings and number(s.SelectThings.Count)>1) then return end
        key=number(t.Key)
        if key then room=roomAt(key) end
    end
    if room and key then return room,key end
end

local function refreshHud()
    local room=selectedRoom()
    local game=room and CS.Wnd_GameMain.Instance
    local ui=game and game.UIInfo
    local panel=ui and ui:GetChild("thinginfo")
    if panel and not panel.visible then room=nil end
    displayed=room
    if not room or not ui then
        if roomButtons then for _,b in ipairs(roomButtons) do b.visible=false end end
        return
    end
    if roomHud~=ui or not roomButtons then
        dropHud()
        roomHud,roomButtons,displayed=ui,{},room
        for index,title in ipairs({"房间温控","批量房间温控"}) do
            local ok,obj=pcall(UIPackage.CreateObjectFromURL,"ui://ncbwb41mv6076")
            local b=ok and obj and obj.asButton
            if not b then
                if ok and obj then obj:Dispose() end
                b=UIPackage.CreateObject("Jai_HotkeyAdapter","OpenButton")
                b:GetChild("background"):SetSize(144,44)
                b:GetChild("icon").visible=false
                local label=b:GetChild("title")
                label:SetSize(144,44);label:SetXY(0,0)
            end
            roomButtons[index]=b
            b.title=title
            b.name=index==1 and "ACSSelectedRoomTemperature" or "ACSBatchRoomTemperature"
            b:SetSize(144,44)
            ui:AddChild(b)
            b.onClick:Add(function()
                if not roomButtons or roomButtons[index]~=b or not b.visible then return end
                local current,key=selectedRoom()
                if not current or displayed~=current then return end
                if index==1 then env:RoomPicker(current,key) else env:BatchRoomPicker() end
            end)
        end
    end
    local ok,x,y=pcall(function()
        local row=panel:GetChild("cmdbnts")
        local anchor=row and row.visible and row or panel
        local p=ui:GlobalToLocal(anchor:LocalToGlobal(CS.UnityEngine.Vector2(anchor.width/2,0)))
        return p.x,p.y
    end)
    if not ok or not x or y<ui.height*0.4 or y>ui.height then x,y=ui.width/2,ui.height*0.77 end
    local left=math.max(0,math.min(ui.width-296,x-148))
    for i,b in ipairs(roomButtons) do b:SetXY(left+(i-1)*152,math.max(0,y-52));b.visible=true end
end
function env:OnRender()
    if not entered then return end
    local now=CS.UnityEngine and CS.UnityEngine.Time and CS.UnityEngine.Time.realtimeSinceStartup
    if type(now)=="number" then
        if nextHud and now<nextHud and now>=nextHud-0.25 then return end
        nextHud=now+0.25
    end
    local ok,err=pcall(refreshHud)
    if not ok then
        dropHud()
        if self.hudError~=tostring(err) then self.hudError=tostring(err);print("[ACSMapEnvironment] "..self.hudError) end
    end
end

function env:OnEnter()
    entered,nextHud=true,nil
    if xlua and xlua.private_accessible then pcall(xlua.private_accessible,CS.XiaWorld.AreaRoom) end
    local adapter=GameMain:GetMod("Jai_HotkeyAdapter",true)
    if adapter and type(adapter.register)=="function" then
        for _,action in ipairs(actions) do
            adapter:register("地图工具",action.label,function()
                local windows=GameMain:GetMod("Windows",true)
                local picker=windows and windows:GetWindow("ModListWindow")
                if picker and picker.window and picker.window.isShowing then picker:Hide() end
                self[action.method](self)
            end)
        end
    end
end

function env:OnSetHotKey()
    local keys={}
    for _,a in ipairs(actions) do
        keys[#keys+1]={ID=a.id,Name=a.label,Type="Mod",InitialKey1="",InitialKey2="",IgnoreCombinationkeys=""}
    end
    return keys
end

function env:OnHotKey(id,state)
    if state~="down" then return end
    for _,a in ipairs(actions) do if id==a.id then self[a.method](self); return end end
end

function env:OnSave()
    local data={rooms={},growth=settings.growth,revealed=settings.revealed}
    for i,r in ipairs(settings.rooms) do data.rooms[i]={key=r.key,temp=r.temp} end
    return data
end

function env:OnLoad(data)
    clearLive()
    settings={rooms={},growth=1,revealed=false}
    self.fogError,self.roomError,self.growthError=nil,nil,nil
    if type(data)~="table" then return end
    settings.revealed=data.revealed==true
    local factor=tonumber(data.growth)
    if factor and factor>=0 and factor<=1000 then settings.growth=factor end
    if type(data.rooms)=="table" then
        -- Some mod save readers return numeric table keys as strings.
        local entries={}
        for index,r in pairs(data.rooms) do
            if tonumber(index) and type(r)=="table" then
                local key,t=tonumber(r.key),tonumber(r.temp)
                if key and key>=0 and key==math.floor(key) and t and t>=-273 and t<math.huge then
                    entries[#entries+1]={index=tonumber(index),key=key,temp=t}
                end
            end
        end
        table.sort(entries,function(a,b) return a.index<b.index end)
        for _,r in ipairs(entries) do settings.rooms[#settings.rooms+1]={key=r.key,temp=r.temp} end
    end
end

function env:OnLeave() entered=false;dropHud();self:OnLoad(nil) end
function env:NeedSyncData() return true end
function env:OnSyncSave() return self:OnSave() end
function env:OnSyncLoad(data) self:OnLoad(data) end
