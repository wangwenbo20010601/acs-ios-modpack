local spring = GameMain:GetMod("ACSSpringImp")
local eventId = 23
local triggering = false

function spring:Trigger()
    local w = CS.XiaWorld.World.Instance
    local modes = CS.XiaWorld.g_emGameMode
    if not w or not w.map or GameMain:IsLoading()
        or (w.GameMode ~= modes.Normal and w.GameMode ~= modes.HardCore) then
        return false, "请在门派地图上迎接春节小妖。"
    end
    if triggering then return false, "正在迎接春节小妖。" end
    triggering = true
    local ok, triggered, message = pcall(function()
        local map = w.map
        local list = map.Things:GetNpcsLua(nil)
        if not list then return false, "当前无法读取地图上的小妖。" end
        for i=0,Lib.ToNumber(list.Count)-1 do
            local n = list[i]
            if n and n.IsValid and n.map == map and not n.IsDeath and n.RaceDefName == "NY_Jingguai2" then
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
    return triggered, message
end
