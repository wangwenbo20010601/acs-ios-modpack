local spring = GameMain:GetMod("ACSSpringImp")
local eventId = 23
local disabledFlag = "ACSCommunityIOS_SpringImpNaturalVisitBlocked"
local triggering = false
local enabled, entered, suppressed = true, false, nil

local function currentWorld(allowLoading)
    local w = CS.XiaWorld.World.Instance
    local modes = CS.XiaWorld.g_emGameMode
    if w and w.map and (allowLoading or not GameMain:IsLoading())
        and (w.GameMode == modes.Normal or w.GameMode == modes.HardCore) then
        return w
    end
end

local function stockEvent()
    local mgr = CS.XiaWorld.GameEventMgr.Instance
    local event = mgr and mgr:GetEventData(eventId)
    if event and event.ClassName == "EventSpringXiaoYao" then return mgr, event end
end

local function restore()
    if not suppressed then return end
    local event = suppressed.event
    if event.RuntimeFlag == disabledFlag then
        event.RuntimeFlag = suppressed.previous
        assert(event.RuntimeFlag == suppressed.previous, "无法恢复原版小妖精事件的触发条件。")
    end
    suppressed = nil
end

local function block()
    local _, event = stockEvent()
    if suppressed and suppressed.event ~= event then restore() end
    assert(event, "未找到原版小妖精事件。")
    if suppressed then
        assert(event.RuntimeFlag == disabledFlag, "小妖精事件的触发条件已被其他规则修改。")
        return
    end
    -- FirstCheck rejects an unset flag without the NO_ prefix. This also
    -- lets the native scheduler reroll any already queued visit of this kind.
    -- The original weight and dynamic modifiers stay in the native tables.
    local previous = event.RuntimeFlag
    assert(previous ~= disabledFlag, "小妖精事件已使用同名限制。")
    suppressed = {event=event,previous=previous}
    event.RuntimeFlag = disabledFlag
    assert(event.RuntimeFlag == disabledFlag, "无法设置小妖精事件的触发条件。")
end

local function refresh()
    local ok, why = pcall(function()
        if entered and not enabled and currentWorld(true) then block() else restore() end
    end)
    if not ok then print("[ACSSpringImp] " .. tostring(why)) end
    return ok
end

function spring:Trigger()
    local w = currentWorld()
    if not w then return false, "请在门派地图上迎接春节小妖。" end
    if triggering then return false, "正在迎接春节小妖。" end
    triggering = true
    local temporarilyRestored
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
        local mgr, event = stockEvent()
        if not event then return false, "当前版本没有找到「奇怪的小妖精」事件。" end
        if suppressed and suppressed.event == event and event.RuntimeFlag == disabledFlag then
            temporarilyRestored = suppressed
            restore()
        end
        if not mgr:TriggerEvent(eventId) then return false, "游戏当前未接受春节小妖事件。" end
        return true, "春节小妖已从地图边缘进入，在它附近燃放爆竹即可试着取宝。"
    end)
    local restored = true
    if temporarilyRestored and entered and not enabled and currentWorld(true) == w then
        local result, unchanged = pcall(function()
            return temporarilyRestored.event.RuntimeFlag == temporarilyRestored.previous
        end)
        restored = result and unchanged and refresh()
    end
    triggering = false
    if not restored then
        enabled = true
        refresh()
        local result = ok and message or "当前版本未能读取或触发春节小妖事件。"
        return ok and triggered, result .. " 自动出现设置已交还原版。"
    end
    if not ok then return false, "当前版本未能读取或触发春节小妖事件。" end
    return triggered, message
end

function spring:IsAutomatic()
    return enabled
end

function spring:SetAutomatic(value)
    local before = enabled
    enabled = value == true
    if refresh() then return true end
    enabled = before
    refresh()
    if world and world.ShowMsgBox then world:ShowMsgBox("当前无法更改小妖精的自动出现状态。","春节小妖") end
    return false
end

function spring:OnSave()
    return {automatic=enabled}
end

function spring:OnLoad(data)
    enabled = type(data) ~= "table" or data.automatic ~= false
    local ok, why = pcall(restore)
    if not ok then print("[ACSSpringImp] " .. tostring(why)) end
    refresh()
end

function spring:OnEnter()
    entered = true
    refresh()
end

function spring:OnAfterLoad() refresh() end
function spring:NeedSyncData() return true end
function spring:OnSyncSave() return self:OnSave() end
function spring:OnSyncLoad(data) self:OnLoad(data) end

function spring:OnLeave()
    entered = false
    self:OnLoad()
end
