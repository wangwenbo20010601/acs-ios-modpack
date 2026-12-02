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

function env:RoomPicker()
    local map=homeMap()
    if not map then message("请先进入门派主地图。","房间温控"); return end
    syncMap(map)
    generation=generation+1
    local session=generation
    local function valid(m) return session==generation and m==map and homeMap()==map end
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
            if not room then return end
            local target=number(room.Temperature)
            if not target then message("当前版本未能读取房间温度。","房间温控"); return end
            local ok=pcall(textEntry,string.format("%.2f",target),"目标温度（℃），输入「自动」解除",function(text)
                if not valid(m) or roomAt(key)~=room then return end
                generation=generation+1
                local value=tonumber(text)
                if text~="自动" then
                    if not value or not (value>=-273 and value<math.huge) then
                        message("请输入不低于 -273℃ 的数字，或输入「自动」。","房间温控")
                        return
                    end
                    local applied,err=pcall(pin,room,value)
                    if not applied then message("未能锁定："..tostring(err),"房间温控"); return end
                end
                for i=#settings.rooms,1,-1 do
                    local old=settings.rooms[i]
                    if old.key==key or roomAt(old.key)==room then table.remove(settings.rooms,i) end
                end
                if text=="自动" then
                    if locked[room] then release(room); locked[room]=nil end
                    message("该房间已恢复自然温度运算。","房间温控")
                else
                    settings.rooms[#settings.rooms+1]={key=key,temp=value}
                    locked[room]=true
                    message("该房间已锁定为 "..text.."℃。","房间温控")
                end
            end)
            if not ok then message("未能打开温度输入框。","房间温控") end
        end
    })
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
    {id="ACSPlantMultiplier",label="植物生长倍率",method="GrowthPicker"}
}

function env:OnEnter()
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

function env:OnLeave() self:OnLoad(nil) end
function env:NeedSyncData() return true end
function env:OnSyncSave() return self:OnSave() end
function env:OnSyncLoad(data) self:OnLoad(data) end
