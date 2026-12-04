local function addAction(thing, ...)
    return (GameMain.ACSAddAction or thing.AddBtnData)(thing, ...)
end

local function removeAction(thing, ...)
    return (GameMain.ACSRemoveAction or thing.RemoveBtnData)(thing, ...)
end

local mod=GameMain:GetMod("ACSExpeditionPlan")
local function x() return CS.XiaWorld end
local function mgr() return x().PlacesMgr.Instance end
local function num(v) return type(v)=="number" and v or Lib.ToNumber(v) end
local function duration(value,elapsed)
    return x().GameDefine.Time2String(math.max(0,value),elapsed or false)
end
local function disciple(n)
    return n and n.IsPlayerThing and n.IsDisciple and not n.IsDeath and not n.IsVistor and not n.IsRent
end
local function identity(map,n)
    assert(map==x().World.Instance.map and disciple(n) and x().ThingMgr.Instance:FindThingByID(n.ID)==n,
        "地图或弟子已经改变，请重新打开地图探索")
end
local function trip(n)
    local all=mgr().MapExplors
    for i=0,num(all.Count)-1 do
        local v=all[i]
        if num(v.NpcID)==num(n.ID) then return v end
    end
end
local function queued(n)
    -- Dormant/off-map disciples still have a saved command. Cancelled
    -- commands can remain in the manager until the next simulation tick.
    local commands=n:CheckCommand("GoMapExplore",true)
    if commands then
        for i=0,num(commands.Count)-1 do
            if commands[i].m_bValid then return commands[i] end
        end
    end
end
local function destination(id)
    if type(id)~="string" or id=="" or id:sub(1,1)=="_" or mgr():IsLocked(id) then return end
    local pd=mgr():GetPlaceData(id)
    return pd and pd.UnLock and mgr():GetPlaceDef(id)
end
local function sort(rows)
    table.sort(rows,function(a,b) return a.label==b.label and a.id<b.id or a.label<b.label end)
    return rows
end
local function mustStay(n,pr,flags)
    -- Wnd_World.MustStayInMap is a desktop-window helper. The native
    -- predicate uses these three flags and the last 30 units before the neck.
    return pr.GongStateLevel==x().g_emGongStageLevel.God2 and
        (n:HasSpecialFlag(flags.In_ZhenId) or n:HasSpecialFlag(flags.FLAG_THUNDERING)
        or n:HasSpecialFlag(flags.FLAG_MAGIC) or num(pr:GetNeckCountdown())<=30)
end
function mod:Places()
    local rows={}
    local it=mgr().Places:GetEnumerator()
    while it:MoveNext() do
        local id=it.Current.Key
        local def=destination(id)
        if def and def.DisplayName and def.DisplayName~="" then rows[#rows+1]={id=id,label=def.DisplayName.." · "..id} end
    end
    return sort(rows)
end
function mod:People(map)
    local seen,rows={},{}
    local function add(n)
        if disciple(n) then
            local id=num(n.ID)
            if not seen[id] then
                seen[id]=true;rows[#rows+1]={id=id,npc=n,label=n:GetName().." · #"..id}
            end
        end
    end
    local npcs=map.Things:GetPlayerActiveNpcs(x().g_emNpcRaceType.Wisdom)
    for i=0,num(npcs.Count)-1 do add(npcs[i]) end
    local all=mgr().MapExplors
    for i=0,num(all.Count)-1 do add(x().ThingMgr.Instance:FindThingByID(all[i].NpcID)) end
    return sort(rows)
end
function mod:Dispatch(map,n,id,mode)
    identity(map,n)
    assert(mode=="once" or mode=="stay" or mode=="loop","未知的外出方式")
    assert(destination(id),"目的地尚未解锁")
    assert(x().SchoolMgr.Instance.Created,"建立门派后才能派遣弟子")
    assert(n.IsValid and n.AtG and n.map==map and not trip(n) and not queued(n),"弟子不在门派或已有外出安排")
    assert(not map.Things:OnlyBossExist(),"凶兽在场，门派暂时不能外出")
    local flags=x().g_emNpcSpecailFlag
    local pr=n.PropertyMgr.Practice
    assert(pr and not mustStay(n,pr,flags),"此弟子当前必须留在地图")
    assert(not (pr.TouchNeck and pr.CurNeck and num(pr.CurNeck.NeckCountdown)>0 and not n:HasSpecialFlag(flags.FLAG_PRACTICEDIE)),
        "瓶颈期限将至，目前不能出发")
    local god=pr.GodPracticeData
    assert(not god or num(god.FaithJieColdDown)<=0 and num(god.FeishengJieColdDown)<=0,"神修劫期将至，目前不能出发")
    assert(not n:HasSpecialFlag(flags.FLAG_CANTEXPLORESTAY),"弟子正在静修，暂时不能外出")
    -- Native OnInit unboxes optional argument 3 as System.Int32. Set the
    -- typed field to avoid an object[] containing a boxed Lua double on iOS.
    local c=assert(n:AddCommand("GoMapExplore",id,mode=="stay"),"游戏未接受派遣")
    if mode=="loop" then
        local ok=pcall(function() c.count=-1; assert(num(c.count)==-1) end)
        if not ok then
            n:RemoveCommand("GoMapExplore",false)
            error("本版本未开放原生循环次数，已取消本次派遣")
        end
    end
end
function mod:Cancel(map,n,cmd)
    identity(map,n)
    assert(cmd and not trip(n) and n.AtG and n.map==map and queued(n)==cmd,"原派遣已改变，请刷新后操作")
    n:RemoveCommand("GoMapExplore",false)
    assert(queued(n)~=cmd,"游戏未取消本次派遣")
end
local function canRecall(n,t,cmd)
    return t and (num(t.Stage)~=2 or (cmd and num(cmd.count)~=0)) and num(t.PunishTime)<=0
        and not n:HasSpecialFlag(x().g_emNpcSpecailFlag.EnterFightMapReal)
end
function mod:Recall(map,n,t)
    identity(map,n)
    local cmd=queued(n)
    assert(t and trip(n)==t and canRecall(n,t,cmd),"当前行程已变更或暂时不能召回")
    local returning=num(t.Stage)==2
    local recalled=mgr():CallBackNpc(n)
    -- While returning the native method finishes the repeat order and
    -- returns false because the disciple was already headed home.
    assert(recalled or (returning and queued(n)~=cmd),"游戏未接受召回")
end
function mod:Status(n,t,cmd)
    local id=t and t.Place or cmd and cmd.place
    if not id then return "在门派" end
    local def=mgr():GetPlaceDef(id)
    local place=def and def.DisplayName or id
    if not t then
        return place.." · 待出发 · "..(cmd.istary and "驻扎" or num(cmd.count)<0 and "循环历练" or "历练")
    end
    if num(t.PunishTime)>0 then return place.." · 被迫服役 · 剩余"..duration(num(t.PunishTimeLeft)) end
    if n:HasSpecialFlag(x().g_emNpcSpecailFlag.EnterFightMapReal) then return place.." · 场景探索中" end
    local stage,p,cost=num(t.Stage),num(t.StageP),num(t.NeedTime)
    local loop=cmd and num(cmd.count)<0 and " · 循环历练" or ""
    if stage==0 then return "前往"..place.." · 抵达还需"..duration(cost-p)..loop end
    if stage==2 then return "从"..place.."返回 · 还需"..duration(cost-p)..loop end
    if stage==1 and t.IsStay then
        local story=num(t.Story)
        return place.." · 已驻扎"..duration(p,true)..(story>0 and " · 下次事件约"..duration(story) or "")
    end
    if stage==1 then return place.." · 历练中 · 预计返派还需"..duration(120-p+cost)..loop end
    return place.." · 阶段 "..stage
end
function mod:Open(npc)
    local worldState=x().World.Instance
    local map=worldState and worldState.map
    if npc and (not map or not npc.IsValid or not npc.AtG or npc.map~=map or not disciple(npc)
        or x().ThingMgr.Instance:FindThingByID(npc.ID)~=npc) then return end
    local s=GameMain:GetMod("ACSModifierTouch"):Session(npc)
    local connector=GameMain:GetMod("ACSMobileShortcutMenu",true)
    local returnTo=not npc and connector and connector:CaptureReturn()
    local w=GameMain:GetMod("Windows"):GetWindow("ModListWindow")
    if w and w.window and w.window.isShowing then w:Hide() end

    local function close()
        s.close()
        if returnTo then returnTo() end
    end
    local function detail(n,back,note)
        identity(map,n)
        local t,cmd=trip(n),queued(n)
        local rows={}
        local function apply(fn)
            local ok,err=pcall(fn)
            detail(n,back,ok and "已提交给游戏" or tostring(err):gsub("^.-:%d+:%s*",""))
        end
        if t then
            if canRecall(n,t,cmd) then
                local label=num(t.Stage)==2 and "取消后续历练" or "召回弟子"
                rows[#rows+1]={label,function() apply(function() mod:Recall(map,n,t) end) end}
            end
        elseif cmd then
            rows[#rows+1]={"取消待出发派遣",function() apply(function() mod:Cancel(map,n,cmd) end) end}
        else
            for _,op in ipairs({{"单次历练","once"},{"自动循环历练","loop"},{"驻扎","stay"}}) do
                local label,mode=op[1],op[2]
                rows[#rows+1]={label,function()
                    s.browse(label.." · 选择目的地",mod:Places(),function(r,_,_,list)
                        local estimate=duration(num(mgr():GetCost(n,r.id)))
                        s.pick(label.." · "..n:GetName().." → "..r.label.."\n预计单程 "..estimate,{
                            {"确认派遣",function() apply(function() mod:Dispatch(map,n,r.id,mode) end) end},
                            {"返回上级",list}})
                    end,function() detail(n,back) end)
                end}
            end
        end
        rows[#rows+1]={"刷新行程",function() detail(n,back) end}
        rows[#rows+1]={"返回上级",back}
        s.pick(n:GetName().." · "..mod:Status(n,t,cmd)..(note and "\n"..note or ""),rows)
    end
    local function people(query,offset)
        s.browse("历练管理 · 选择弟子",mod:People(map),function(row,q,y)
            detail(row.npc,function() people(q,y) end)
        end,close,query,offset)
    end
    if npc then detail(npc,close) else people() end
end

local actionTitle="历练管理"
local function decorate(_,npc)
    if not npc or not npc.IsValid then return end
    removeAction(npc, actionTitle)
    if npc.AtG and disciple(npc) and npc.map==x().World.Instance.map then
        addAction(npc, actionTitle,"res/Sprs/ui/icon_hand","GameMain:GetMod('ACSExpeditionPlan'):Open(bind)",
            "管理这位弟子的派遣、驻扎和召回。",nil)
    end
end
local function register()
    local connector=GameMain:GetMod("Jai_HotkeyAdapter",true)
    if connector and connector.register then connector:register("地图工具","历练管理（地图探索）",function() mod:Open() end) end
end
function mod:OnInit() register() end
function mod:OnEnter()
    register()
    GameMain:GetMod("_Event"):RegisterEvent(x().g_emEvent.SelectNpc,decorate,self)
end
function mod:OnLeave()
    GameMain:GetMod("_Event"):UnRegisterEvent(x().g_emEvent.SelectNpc,self)
end
