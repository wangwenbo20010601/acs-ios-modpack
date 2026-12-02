local function addAction(thing, ...)
    return (GameMain.ACSAddAction or thing.AddBtnData)(thing, ...)
end

local function removeAction(thing, ...)
    return (GameMain.ACSRemoveAction or thing.RemoveBtnData)(thing, ...)
end

local mod = GameMain:GetMod("TouchRefugeBell")
local events = GameMain:GetMod("_Event")
local selected = CS.XiaWorld.g_emEvent.SelectBuilding
local camp = CS.XiaWorld.Fight.g_emFightCamp
local health = CS.XiaWorld.g_emNpcHealthState
local alertAction = "Alarmbell"
local label = "敌袭自动鸣钟"
local bellID, commandID
local quiet, elapsed = 0, 0
local muted = false

local function isBell(thing)
    return thing and thing.IsValid and thing.AtG and thing.Camp == camp.Player
       and thing.BuildingState == CS.XiaWorld.g_emBuildingState.Working
       and thing.TagData and thing.TagData:CheckTag("Zhong") > 0
end

local function findBell()
    if bellID then return CS.XiaWorld.ThingMgr.Instance:FindThingByID(bellID) end
end

local function stopOurAlarm(bell)
    if commandID and isBell(bell) then
        local cmd = bell:CheckCommandSingle(alertAction, false)
        if cmd and cmd.ID == commandID then cmd:FinishCommand(true, false, false) end
    end
    commandID = nil
end

local function hostilesOnMap(map)
    local npcs = map.Things.m_lisNpcs
    for i = 0, npcs.Count - 1 do
        local n = npcs[i]
        if n and n.IsValid and n.AtG and n.map == map and n.Camp == camp.Enemy
           and not n.IsDeath and (n.HealthState == health.Normal or n.HealthState == health.Demon)
           and (n.IsSmartRace or n.IsBoss or (n.IsEliteEnemy and not n.EliteEnemyStayInMap)) then
            return true
        end
    end
    return false
end

local function decorate(bell)
    if not isBell(bell) then return end
    removeAction(bell, label)
    local tip = bell.ID == bellID and "已开启，点此关闭。" or "点此指定为门派的警戒钟。"
    addAction(bell, label, "res/Sprs/ui/icon_hand", "GameMain:GetMod('TouchRefugeBell'):Toggle(bind)",
        tip .. "敌方修士、首领或来袭精英入图时鸣钟，游戏按原有规则安排避难。")
end

function mod:Toggle(bell)
    if not isBell(bell) then return end
    local enable = bell.ID ~= bellID
    stopOurAlarm(findBell())
    bellID = enable and bell.ID or nil
    elapsed, quiet, muted = 0, 0, false
    decorate(bell)
    world:ShowMsgBox(enable and "已启用该警戒钟。" or "已关闭此钟的自动警戒。", label)
end

function mod:OnEnter()
    events:RegisterEvent(selected, function(_, building) decorate(building) end, self)
end

function mod:OnStep(dt)
    if not bellID or not dt or dt <= 0 then return end
    elapsed = elapsed + dt
    if elapsed < 1 then return end
    local step = elapsed
    elapsed = 0
    local bell = findBell()
    if not isBell(bell) then return end
    local map = CS.XiaWorld.World.Instance.map
    if not map or bell.map ~= map then return end
    local cmd = bell:CheckCommandSingle(alertAction, false)
    if commandID and (not cmd or cmd.ID ~= commandID) then
        -- If a player silences or replaces this alarm, respect it for this attack.
        commandID, muted = nil, true
    end
    if hostilesOnMap(map) then
        quiet = 0
        if cmd and not commandID then muted = true end
        if not muted and not cmd then
            local started = bell:AddCommand(alertAction)
            if started then commandID = started.ID end
        end
    else
        quiet = math.min(5, quiet + step)
        if quiet >= 5 then
            stopOurAlarm(bell)
            muted = false
        end
    end
end

function mod:OnSave()
    return {bell = bellID, command = commandID, quiet = quiet, muted = muted}
end

function mod:OnLoad(data)
    data = type(data) == "table" and data or {}
    bellID = tonumber(data.bell)
    commandID = bellID and tonumber(data.command) or nil
    quiet = math.min(5, math.max(0, tonumber(data.quiet) or 0))
    muted, elapsed = data.muted == true, 0
end

function mod:NeedSyncData() return true end
function mod:OnSyncSave() return self:OnSave() end
function mod:OnSyncLoad(data) self:OnLoad(data) end
function mod:OnLeave()
    events:UnRegisterEvent(selected, self)
    self:OnLoad(nil)
end
