local function addAction(thing, ...)
    return (GameMain.ACSAddAction or thing.AddBtnData)(thing, ...)
end

local function removeAction(thing, ...)
    return (GameMain.ACSRemoveAction or thing.RemoveBtnData)(thing, ...)
end

local mod=GameMain:GetMod("ACSExpeditionPlan")
local view
local function x() return CS.XiaWorld end
local function mgr() return x().PlacesMgr.Instance end
local function num(v) return type(v)=="number" and v or Lib.ToNumber(v) end
local function duration(value,elapsed)
    return x().GameDefine.Time2String(math.max(0,value),elapsed or false)
end
local function disciple(n)
    return n and n.IsPlayerThing and n.IsDisciple and n.IsAlive
        and not n.IsDeath and not n.IsVistor and not n.IsRent
end
local function atHome(map,n)
    return n.IsValid and n.AtG and not n.IsInRemote and n.map==map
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
    local rows,names={},{}
    local it=mgr().Places:GetEnumerator()
    while it:MoveNext() do
        local id=it.Current.Key
        local def=destination(id)
        if def and def.DisplayName and def.DisplayName~="" then
            local name=def.DisplayName
            names[name]=(names[name] or 0)+1
            rows[#rows+1]={id=id,label=name,search=name.." "..id}
        end
    end
    for _,row in ipairs(rows) do
        if names[row.label]>1 then row.label=row.label.." · "..row.id end
    end
    return sort(rows)
end
function mod:People(map)
    local seen,rows,names={},{},{}
    local function add(n,t)
        if not disciple(n) then return end
        local id=num(n.ID)
        if seen[id] then
            if t then seen[id].trip=t end
            return
        end
        local name=n:GetName()
        local row={id=id,npc=n,label=name,trip=t}
        names[name]=(names[name] or 0)+1
        seen[id]=row
        rows[#rows+1]=row
    end
    local npcs=map.Things:GetPlayerActiveNpcs(x().g_emNpcRaceType.Wisdom)
    for i=0,num(npcs.Count)-1 do add(npcs[i]) end
    local tm=x().ThingMgr.Instance
    local all=mgr().MapExplors
    for i=0,num(all.Count)-1 do
        local t=all[i]
        add(tm:FindThingByID(t.NpcID),t)
    end
    local ok,roster=pcall(function() return tm.NpcList end)
    if ok and roster then
        for i=0,num(roster.Count)-1 do
            local n=roster[i]
            if n and n.IsValid and n.IsPlayerThing and n.Race
                and n.Race.RaceType==x().g_emNpcRaceType.Wisdom then add(n) end
        end
    end
    for _,row in ipairs(rows) do
        if names[row.label]>1 then row.label=row.label.." · #"..row.id end
    end
    return sort(rows)
end
function mod:Dispatch(map,n,id,mode)
    identity(map,n)
    assert(mode=="once" or mode=="stay" or mode=="loop","未知的外出方式")
    assert(destination(id),"目的地尚未解锁")
    assert(x().SchoolMgr.Instance.Created,"建立门派后才能派遣弟子")
    assert(atHome(map,n) and not trip(n) and not queued(n),"弟子不在门派或已有外出安排")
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
    assert(cmd and not trip(n) and atHome(map,n) and queued(n)==cmd,"原派遣已改变，请刷新后操作")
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
local modes={{id="once",label="单次历练"},{id="loop",label="循环历练"},{id="stay",label="驻扎"}}

function mod:Open(npc)
    local worldState=x().World.Instance
    local map=worldState and worldState.map
    if not map or (npc and (not atHome(map,npc) or not disciple(npc)
        or x().ThingMgr.Instance:FindThingByID(npc.ID)~=npc)) then return end

    local menu=GameMain:GetMod("ACSMobileScrollMenu",true)
    if not menu then return end
    local connector=GameMain:GetMod("ACSMobileShortcutMenu",true)
    local returnTo=not npc and connector and connector:CaptureReturn()
    local w=GameMain:GetMod("Windows"):GetWindow("ModListWindow")
    if w and w.window and w.window.isShowing then w:Hide() end
    if view then menu:Close(view) end

    local s={choices={},focusId=npc and num(npc.ID)}
    view=s
    local function active()
        local state=x().World.Instance
        return view==s and state and state.map==map
    end
    local function close()
        if view~=s then return end
        view=nil
        menu:Close(s)
        if returnTo and x().World.Instance and x().World.Instance.map==map then returnTo() end
    end
    local function show(query,offset,note,focusId)
        if not active() then return end
        local rows=mod:People(map)

        local function openPicker(row,choice,field,q,y)
            s.picking={row=row,choice=choice,field=field}
            show(q,y)
        end
        local function apply(fn,q,y,message)
            if not active() then return end
            local ok,err=pcall(fn)
            s.picking=nil
            show(q,y,ok and message or tostring(err):gsub("^.-:%d+:%s*",""))
        end
        local found
        for _,row in ipairs(rows) do
            local n,t=row.npc,row.trip
            local cmd=queued(n)
            local home=atHome(map,n)
            row.search=row.label.." "..row.id
            row.selected=(s.picking and s.picking.row.npc==n) or (not s.picking and s.focusId==row.id)
            row.detail=mod:Status(n,t,cmd)
            row.actions={}
            if t then
                if canRecall(n,t,cmd) then
                    local label=num(t.Stage)==2 and "停止循环" or "召回"
                    row.actions[1]={label=label,run=function(q,y)
                        apply(function() mod:Recall(map,n,t) end,q,y,row.label.." · "..label.."已提交")
                    end}
                end
            elseif cmd then
                if home then row.actions[1]={label="取消派遣",run=function(q,y)
                    apply(function() mod:Cancel(map,n,cmd) end,q,y,row.label.." · 已取消派遣")
                end} end
            elseif home then
                local choice=s.choices[row.id] or {mode=modes[1]}
                s.choices[row.id]=choice
                if choice.place then
                    local def=destination(choice.place)
                    if def then
                        local ok,estimate=pcall(function() return duration(num(mgr():GetCost(n,choice.place))) end)
                        if ok then row.detail="在门派 · 单程约 "..estimate end
                    else
                        choice.place,choice.placeLabel=nil,nil
                    end
                end
                row.actions={
                    {label=choice.placeLabel or "选择地点",run=function(q,y) openPicker(row,choice,"place",q,y) end},
                    {label=choice.mode.label,run=function(q,y) openPicker(row,choice,"mode",q,y) end},
                    {label="派遣",enabled=choice.place~=nil,run=function(q,y)
                        apply(function() mod:Dispatch(map,n,choice.place,choice.mode.id) end,q,y,row.label.." · 已安排"..choice.mode.label)
                    end},
                }
                if s.picking and s.picking.row.npc==n then found=true end
            else
                row.detail="外出中 · 暂无历练行程"
            end
        end

        local picker
        local picking=found and s.picking
        if picking then
            local place=picking.field=="place"
            local function finish()
                if not active() or s.picking~=picking then return end
                s.picking=nil
                show(menu:Position(s))
            end
            picker={
                title=picking.row.label..(place and " · 历练地点" or " · 历练方式"),
                rows=place and mod:Places() or modes,
                searchable=place,
                close=finish,
                choose=function(row)
                    if not active() or s.picking~=picking then return end
                    if place then
                        picking.choice.place,picking.choice.placeLabel=row.id,row.label
                    else
                        picking.choice.mode=row
                    end
                    finish()
                end,
            }
        else
            s.picking=nil
        end
        local ok,err=menu:Show(s,{
            title="历练管理 · 内门弟子 ("..#rows..")",
            rows=rows,
            searchable=true,searchPrompt="搜索弟子",
            query=query,offset=offset,focusId=focusId,
            notice=note,
            large=true,rowActions=true,picker=picker,
            back=close,close=close,active=active,
        })
        if not ok then
            close()
            world:ShowMsgBox("无法打开历练管理。"..tostring(err or ""),"历练管理")
        end
    end
    show(nil,nil,nil,s.focusId)
end

local actionTitle="历练管理"
local function decorate(_,npc)
    if not npc or not npc.IsValid then return end
    removeAction(npc, actionTitle)
    if disciple(npc) and atHome(x().World.Instance.map,npc) then
        addAction(npc, actionTitle,"res/Sprs/ui/icon_hand","GameMain:GetMod('ACSExpeditionPlan'):Open(bind)",
            "查看内门弟子总表，定位这位弟子的行程。",nil)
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
    local menu=GameMain:GetMod("ACSMobileScrollMenu",true)
    if view and menu then menu:Close(view) end
    view=nil
    GameMain:GetMod("_Event"):UnRegisterEvent(x().g_emEvent.SelectNpc,self)
end
