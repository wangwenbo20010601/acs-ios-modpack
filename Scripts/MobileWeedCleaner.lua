local cleaner = GameMain:GetMod("ACSWeedCleaner")
local title = "一键清除杂草"
local weed = {Grass=true, IceGrass=true, Reed=true, LongGrass=true}
local pending

local function matches(plant, map)
    return plant and plant.IsValid and plant.map == map and plant.ThingType == g_emThingType.Plant
        and plant.def and weed[plant.def.Name]
end

local function message(s) world:ShowMsgBox(s, title) end

local function process()
    local job = pending
    if not job then return end
    if CS.XiaWorld.World.Instance.map ~= job.map then pending=nil; return end
    local manager = CS.XiaWorld.ThingMgr.Instance
    -- RemoveThing mutates the native list. Find each object anew from the snapshot.
    local last = math.min(job.index + 63, #job.ids)
    for i = job.index, last do
        local plant = manager:FindThingByID(job.ids[i])
        if matches(plant, job.map) then
            manager:RemoveThing(plant, true, true)
            job.count = job.count + 1
        end
        job.index = i + 1
    end
    if job.index > #job.ids then
        pending=nil
        message("本次清除杂草 "..job.count.." 株。")
    end
end

function cleaner:OnRender()
    if pending then
        local ok = pcall(process)
        if not ok then
            local count = pending and pending.count or 0
            pending=nil
            message("清理中止，已处理 "..count.." 株。")
        end
    end
end

function cleaner:Run()
    if pending then message("正在清理，已处理 "..pending.count.." 株。"); return end
    local map = CS.XiaWorld.World.Instance.map
    if not map then message("请先进入门派地图。"); return end
    local plants = CS.XiaWorld.ThingMgr.Instance:GetThingList(g_emThingType.Plant)
    local ids = {}
    if plants then
        for i=0,plants.Count-1 do
            local plant=plants[i]
            if matches(plant,map) then ids[#ids+1]=plant.ID end
        end
    end
    if #ids == 0 then message("这张地图没有可清除的野草、冰草、芦苇或长草。"); return end
    pending={map=map,ids=ids,index=1,count=0}
    self:OnRender()
end

local function decorate(_,npc)
    if npc and npc.IsValid and not npc.IsDeath and npc.Camp==g_emFightCamp.Player and npc.IsSmartRace then
        npc:RemoveBtnData(title)
        npc:AddBtnData(title,"res/Sprs/ui/icon_hand","GameMain:GetMod('ACSWeedCleaner'):Run()",
            "清除本图的野草、冰草、芦苇、长草。",nil)
    end
end

function cleaner:OnEnter()
    GameMain:GetMod("_Event"):RegisterEvent(g_emEvent.SelectNpc,decorate,self)
    local menu=GameMain:GetMod("Jai_HotkeyAdapter",true)
    if menu and menu.register then menu:register("地图工具",title,function() self:Run() end) end
end
function cleaner:OnLeave()
    pending=nil
    GameMain:GetMod("_Event"):UnRegisterEvent(g_emEvent.SelectNpc,self)
end
