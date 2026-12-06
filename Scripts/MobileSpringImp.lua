local spring = GameMain:GetMod("ACSSpringImp")
local eventId = 23
local triggering = false
local enabled, entered, checkedDay, elapsed = true, false, nil, 0

local function currentWorld()
    local w = CS.XiaWorld.World.Instance
    local modes = CS.XiaWorld.g_emGameMode
    if w and w.map and not GameMain:IsLoading()
        and (w.GameMode == modes.Normal or w.GameMode == modes.HardCore) then
        return w
    end
end

local function dayOf(w)
    local value = w.DayCount
    if value == nil then return end
    return type(value) == "number" and value or Lib.ToNumber(value)
end

function spring:Trigger()
    local w = currentWorld()
    if not w then return false, "请在门派地图上迎接春节小妖。" end
    if triggering then return false, "正在迎接春节小妖。" end
    triggering = true
    local ok, triggered, message = pcall(function()
        local map = w.map
        local list = map.Things:GetNpcsLua(nil)
        if not list then return false, "当前无法读取地图上的小妖。" end
        for i=0,Lib.ToNumber(list.Count)-1 do
            local n = list[i]
            if n and n.IsValid and n.map == map and not n.IsDeath and not n.IsCorpse
                and n.RaceDefName == "NY_Jingguai2" then
                return false, "这张地图上已经有春节小妖。可以在它附近燃放爆竹。"
            end
        end
        local mgr = CS.XiaWorld.GameEventMgr.Instance
        local event = mgr and mgr:GetEventData(eventId)
        if not event or event.ClassName ~= "EventSpringXiaoYao" then
            return false, "当前版本没有找到「奇怪的小妖精」事件。"
        end
        if not mgr:TriggerEvent(eventId) then return false, "游戏当前未接受春节小妖事件。" end
        return true, "春节小妖已从地图边缘进入，在它附近燃放爆竹即可试着取宝。"
    end)
    triggering = false
    if not ok then return false, "当前版本未能读取或触发春节小妖事件。" end
    if triggered then checkedDay = dayOf(w) or checkedDay end
    return triggered, message
end

function spring:IsAutomatic()
    return enabled
end

function spring:SetAutomatic(value)
    enabled = value == true
end

function spring:OnStep(dt)
    if not entered or not enabled or triggering then return end
    elapsed = elapsed + (dt or 0)
    if elapsed < 1 then return end
    elapsed = 0
    local w = currentWorld()
    local game = CS.GameMain and CS.GameMain.Instance
    if not w or (game and game.NoEvent) then return end
    local day = dayOf(w)
    if not day or day == checkedDay then return end
    checkedDay = day
    -- The stock event owns arrival, behaviour, escape and rewards. If it has
    -- already put an imp on the map, Trigger leaves that visit in place.
    self:Trigger()
end

function spring:OnSave()
    return {automatic=enabled,checkedDay=checkedDay}
end

function spring:OnLoad(data)
    enabled = type(data) ~= "table" or data.automatic ~= false
    checkedDay = type(data) == "table" and tonumber(data.checkedDay) or nil
    elapsed = 0
end

function spring:OnEnter()
    entered, elapsed = true, 0
end

function spring:OnLeave()
    entered = false
    self:OnLoad()
end
