local utilities = GameMain:GetMod("ACSAutoUtilities")
local enabled, announced, lastSupplyDay, heldSupplies, entered, nextCards, failures
local captions = {ripe="历练灵植成熟提醒", supplies="每日领取势力点物资", cards="淬体自动翻卡"}

-- MapStory_FillingLv2 records the next harvest day separately for each site.
-- Wild roots use discovery / protection flags on either side of that day flag.
local schoolSites = {
    {71, "飞云涧", "琅琊果", "Place_TianJi1", 3},
    {72, "神木林", "木枯藤", "Place_LongHu2", 5},
    {73, "五龙池", "五色金莲", "Place_DanXia3", 1},
    {74, "凝碧崖", "朱果", "Place_Shu1", 6},
    {75, "龙脉洞窟", "赭黄精", "Place_KunLun2", 2},
}
local wildSites = {
    {57,"卢山","琅琊果"}, {60,"虫谷","木枯藤"}, {63,"玉晶潭","五色金莲"},
    {66,"火穴","朱果"}, {69,"炼丹峰","赭黄精"},
}
local function number(v) return type(v)=="number" and v or Lib.ToNumber(v) end
local function flag(id) return number(world:GetWorldFlag(id)) end

local function reminders(day)
    local places, schools = CS.XiaWorld.PlacesMgr.Instance, CS.XiaWorld.SchoolMgr.Instance
    if not places or not schools then return end
    local notes, cycles = {}, {}
    local function add(id,cycle,line)
        id = tostring(id)
        if announced[id] ~= cycle then
            cycles[id]=cycle
            notes[#notes+1]=line
        end
    end
    for _,s in ipairs(schoolSites) do
        local due = flag(s[1])
        if due <= day and not places:IsLocked(s[4]) and
            (number(schools:GetSchoolRelation(s[5])) > 600 or world:IsSchoolSubmissionToPlayer(s[5])) then
            add(s[1],due,s[2].." · "..s[3])
        end
    end
    for _,s in ipairs(wildSites) do
        local id=s[1]
        if flag(id-1)==1 then
            local due=flag(id)
            if due<=day and (due==0 or day<=due+5 or flag(id+1)==1) then
                add(id,due,s[2].." · "..s[3])
            end
        end
    end
    local seed=flag(46)
    if seed>0 and day>seed+112 then add(46,seed,"奇特空洞 · 造化玉籽") end
    if #notes>0 then
        world:ShowMsgBox("下列历练地点可前往采集：\n"..table.concat(notes,"\n"),captions.ripe)
        for id,cycle in pairs(cycles) do announced[id]=cycle end
    end
end

local function collect(day)
    if lastSupplyDay==day then return end
    local mgr=CS.XiaWorld.OutspreadMgr.Instance
    if not mgr then return end
    local names=mgr:GetAllRegionName()
    if not names then return end
    -- Receiving stock through the native action delivers it to the sect and
    -- consumes ProductStorage. Never issue the same day's withdrawal twice.
    lastSupplyDay=day
    for i=0,number(names.Count)-1 do
        local r=mgr:GetRegion(names[i])
        if r and r.def and r.def.Type=="Rural" and r.ProductStorage then
            local name=names[i]
            if number(r.ProductStorage.Count)==0 then heldSupplies[name]=nil
            elseif not heldSupplies[name] then
                local ok=pcall(mgr.TakeProductFromStorage,mgr,r)
                -- The stock method creates the item stacks before clearing
                -- storage. A partially failing call cannot be safely replayed.
                if not ok and number(r.ProductStorage.Count)>0 then
                    heldSupplies[name]=true
                    world:ShowMsgBox((r.def.DisplayName or name).."的物资未能全部确认送达。请手动检查并领空该地库存，之后会恢复自动领取。",captions.supplies)
                end
            end
        end
    end
end

local function flipCards()
    local w=CS.Wnd_BodyRollLabel.Instance
    if not w or not w.isShowing then return end
    local engine=GameMain:GetMod("ACSQuenchGame",true)
    local planner=GameMain:GetMod("ACSQuenchPlan",true)
    if engine and engine.VisibleRoll and planner and planner.GetPlan then
        local ok,npc,part,window=pcall(engine.VisibleRoll,engine)
        if ok and npc and window==w then
            local plan=planner:GetPlan(npc.ID,part)
            if plan and plan.enabled then return end
        end
    end
    local pane=w.contentPane
    local cards=pane and (pane.m_n71 or pane:GetChild("n71"))
    if not cards then return end
    for i=0,cards.numChildren-1 do
        local card=cards:GetChildAt(i)
        local show=card.m_Show or card:GetController("Show")
        if show and show.selectedIndex==0 then show.selectedIndex=1 end
    end
end

local function run(id,action,...)
    local ok,why=pcall(action,...)
    if not ok and not failures[id] then
        failures[id]=true
        world:ShowMsgBox("无法执行"..captions[id].."。\n"..tostring(why),captions[id])
    end
end
local function dayChanged()
    local w=CS.XiaWorld.World.Instance
    local modes=CS.XiaWorld.g_emGameMode
    if not entered or GameMain:IsLoading() or not w or not w.map
        or (w.GameMode~=modes.Normal and w.GameMode~=modes.HardCore) then return end
    local day=number(w.DayCount)
    if enabled.ripe then run("ripe",reminders,day) end
    if enabled.supplies then run("supplies",collect,day) end
end
function utilities:OnRender()
    if not entered or not enabled.cards then return end
    local now=CS.UnityEngine.Time.realtimeSinceStartup
    if nextCards and now>=nextCards-0.35 and now<nextCards then return end
    nextCards=now+0.35
    run("cards",flipCards)
end
function utilities:HasFailed(id) return failures and failures[id] end
function utilities:IsEnabled(id) return enabled[id]==true end
function utilities:SetEnabled(id,value)
    if not captions[id] or type(value)~="boolean" then return false end
    enabled[id]=value
    failures[id]=nil
    return true
end
function utilities:Toggle(id)
    return self:SetEnabled(id,not self:IsEnabled(id))
end
function utilities:OnEnter()
    entered=true
    local events=GameMain:GetMod("_Event")
    events:RegisterEvent(g_emEvent.DayChange,dayChanged,self)
    if g_emEvent.OutsRegionChange then
        events:RegisterEvent(g_emEvent.OutsRegionChange,function(_,_,args)
            local name=args and args[0]
            if name and heldSupplies[name] then
                local mgr=CS.XiaWorld.OutspreadMgr.Instance
                local r=mgr and mgr:GetRegion(name)
                if r and r.ProductStorage and number(r.ProductStorage.Count)==0 then heldSupplies[name]=nil end
            end
        end,self)
    end
end
function utilities:OnSave()
    local data={announced={},heldSupplies={},lastSupplyDay=lastSupplyDay}
    for id in pairs(captions) do data[id]=enabled[id] end
    for id,cycle in pairs(announced) do data.announced[id]=cycle end
    for id in pairs(heldSupplies) do data.heldSupplies[id]=true end
    return data
end
function utilities:OnLoad(data)
    enabled,announced,failures,heldSupplies,nextCards,lastSupplyDay={},{},{},{},nil,nil
    if type(data)~="table" then return end
    for id in pairs(captions) do enabled[id]=data[id]==true end
    lastSupplyDay=tonumber(data.lastSupplyDay)
    if type(data.heldSupplies)=="table" then
        for id,v in pairs(data.heldSupplies) do if v==true then heldSupplies[id]=true end end
    end
    if type(data.announced)=="table" then
        for id,cycle in pairs(data.announced) do
            if tonumber(cycle) then announced[tostring(id)]=tonumber(cycle) end
        end
    end
end
function utilities:OnLeave()
    entered=false
    local events=GameMain:GetMod("_Event")
    events:UnRegisterEvent(g_emEvent.DayChange,self)
    if g_emEvent.OutsRegionChange then events:UnRegisterEvent(g_emEvent.OutsRegionChange,self) end
    self:OnLoad(nil)
end
function utilities:NeedSyncData() return true end
function utilities:OnSyncSave() return self:OnSave() end
function utilities:OnSyncLoad(data) self:OnLoad(data) end
utilities:OnLoad(nil)
