local editor=GameMain:GetMod("ACSModifierTouch")
local state
local function api() return GameMain:GetMod("ACSModifierData",true) end
local function number(v) return type(v)=="number" and v or Lib.ToNumber(v) end
local function scroll() return GameMain:GetMod("ACSMobileScrollMenu") end
local function live(s)
    local w=CS.XiaWorld.World.Instance
    return s==state and w and w.map==s.map
end
local function target(s)
    assert(api():Current(s.map,s.npc),"人物已离开地图或不可编辑，请重新选择")
    return s.npc
end
local function say(msg) world:ShowMsgBox(tostring(msg):gsub("^.-:%d+:%s*",""),"修改器") end
local function token(s)
    s.gen=s.gen+1
    return s.gen
end
local function consume(s,g)
    if not live(s) or s.gen~=g then return false end
    token(s)
    return true
end

-- Remember the filtered list and its pixel offset in this editing session.
-- Switching menus reuses the window. Native prompts close it explicitly;
-- map actions and other terminal commands release it within the same tap.
local function display(s,title,rows,activate,back,query,offset,notice,searchable,commands)
    local heading,detail=title:match("^([^\n]*)\n(.*)$")
    heading=heading or title
    local saved=s.locations[heading] or {}
    query=query or saved.query or ""
    offset=offset or (query==saved.query and saved.offset) or 0
    local g=token(s)
    local function select(run,row,q,y)
        if not consume(s,g) then return end
        s.locations[heading]={query=q,offset=y}
        s.repaint=function() display(s,title,rows,activate,back,q,y,notice,searchable,commands) end
        if not run then scroll():Close(s);return end
        local ok,err=pcall(run,row,q,y,s.repaint)
        if s.gen==g+1 then
            if not ok and live(s) then s.repaint() else scroll():Close(s) end
        end
        if not ok then say(err) end
    end
    local function leave(q,y)
        select(back and function() back() end,nil,q,y)
    end
    s.repaint=function() display(s,title,rows,activate,back,query,offset,notice,searchable,commands) end
    local actions={}
    for i,command in ipairs(commands or {}) do
        actions[i]={label=command.label,run=function(q,y) select(command.run,nil,q,y) end}
    end
    local shown,why=scroll():Show(s,{title=heading,notice=notice or detail,rows=rows,
        query=query,offset=offset,searchable=searchable,actions=actions,active=function() return live(s) and s.gen==g end,
        choose=function(row,q,y) select(activate,row,q,y) end,back=back and leave,close=leave})
    if not shown then say(why or "无法打开修改器菜单") end
end

local function pick(s,title,actions)
    local rows,back={},nil
    for i,action in ipairs(actions) do
        if i==#actions and action[1]:match("^返回") then back=action[2]
        else rows[#rows+1]={label=action[1],run=action[2],iconDef=action.iconDef} end
    end
    display(s,title,rows,function(row) row.run() end,back,nil,nil,nil,#rows>9)
end
local function input(s,title,initial,submit)
    scroll():Close(s)
    local g=token(s)
    local parent=s.repaint
    s.repaint=function() s.repaint=parent; input(s,title,initial,submit) end
    local w=CS.Wnd_Message.Show(tostring(initial),2,function(text)
        if not consume(s,g) then return end
        s.prompt=nil
        if text==nil then if parent then parent() end; return end
        local ok,err=pcall(submit,tostring(text):match("^%s*(.-)%s*$"))
        if not ok then
            if parent and live(s) and s.gen==g+1 then parent() end
            say(err)
        end
    end,true,title,1,0,"")
    if w and s.gen==g then s.prompt={window=w,gen=g,parent=parent} end
end
local function browse(s,title,entries,onPick,back,query,offset,notice)
    display(s,title,entries,onPick,back,query,offset,notice,true)
end
local function backHome(s)
    scroll():Close(s)
    state=nil
    if s.returnTo then s.returnTo() else GameMain:GetMod("ACSCheatMenu"):Resume(s.anchor) end
end
local function weather(s,note,query,offset)
    local function change(id,q,y)
        weather(s,api():Weather(s.map,id),q,y)
    end
    display(s,"天气",api():WeatherList(),function(row,q,y) change(row.id,q,y) end,
        function() backHome(s) end,query,offset,note,true,{
            {label="结束当前天气",run=function(_,q,y) change(nil,q,y) end}
        })
end
local npcHome,people
local kinds={base="五维与身体机能",practice="寿元与修行",skill="技能等级",skillLove="技能喜好",skillAdd="技能加值一",skillAdd2="技能加值二",
    need="需求",addv="附加数值",addp="附加比例",basev="基础数值",basep="基础比例"}
local function attrs(s,k,back,query,page,notice)
    local n=target(s)
    local defs=api():Attributes(n,k)
    browse(s,n:GetName().." · "..kinds[k],defs,function(r,q,p)
        local who=target(s)
        local now=api():Value(who,k,r.id)
        local label=r.label
        if k=="base" then label=label.." · 设置基础值（当前含加成 "..now.."）"
        elseif k=="skillLove" then label=label.." · -1 禁用，0～2 喜好"
        elseif k=="need" then
            local need=who.Needs:GetNeed(CS.XiaWorld.g_emNeedType[r.id])
            label=label.." · "..number(need.MinValue).." 至 "..number(need.MaxValue)
        end
        input(s,label,k=="base" and "" or now,function(raw)
            local msg=api():SetValue(target(s),k,r.id,tonumber(raw))
            attrs(s,k,back,q,p,msg)
        end)
    end,back,query,page,notice)
end
local function attrGroup(s,title,keys)
    local rows={}
    local function back() attrGroup(s,title,keys) end
    for _,key in ipairs(keys) do
        local k=key
        rows[#rows+1]={kinds[k],function() attrs(s,k,back) end}
    end
    rows[#rows+1]={"返回上级",function() npcHome(s) end}
    pick(s,target(s):GetName().." · "..title,rows)
end
local statusNames={mood="心情",feature="特性",exp="经历",buff="状态效果"}
local function status(s,kind,remove,q,p,note)
    local who=target(s)
    remove=remove==true
    local title=who:GetName().." · "..statusNames[kind]
    local function toggle(label,mode)
        return {label=(remove==mode and "✓ " or "")..label,run=function()
            if remove~=mode then status(s,kind,mode) else s.repaint() end
        end}
    end
    local entries=api():StatusList(who,kind,remove)
    display(s,title.." · "..(remove and "移除" or "添加"),entries,function(row,query,offset)
        local msg=api():Status(target(s),kind,remove,row)
        status(s,kind,remove,query,offset,msg)
    end,function() npcHome(s) end,q,p,note,true,{toggle("添加",false),toggle("移除已有",true)})
end
local function quick(s,notice)
    local who=target(s)
    browse(s,who:GetName().." · 快捷调整",api():QuickActions(who),function(row,q,p,list)
        local function run(value)
            for _,action in ipairs(api():QuickActions(target(s))) do
                if action.id==row.id then
                    local result=action.run(value)
                    if api():Current(s.map,who) then quick(s,result or row.label.."已完成") else people(s) end
                    return
                end
            end
            error("人物状态已经改变")
        end
        if row.id=="rename" then input(s,"输入新姓名",who:GetName(),run)
        else pick(s,"对"..who:GetName().."执行「"..row.label.."」？",{{"确定",run},{"返回上级",list}}) end
    end,function() npcHome(s) end,nil,nil,notice)
end
local function training(s,note)
    local who=target(s)
    local pr=assert(who.PropertyMgr.Practice,"此人物没有修行数据")
    local rows={}
    local function group(kind,label,remove)
        rows[#rows+1]={label,function()
            local function refresh(q,p,msg)
                local person=target(s)
                browse(s,person:GetName().." · "..label,api():TrainingList(person,kind,remove),function(row,query,page)
                    local function run(v)
                        local result=api():Train(target(s),kind,row,remove,tonumber(v))
                        refresh(query,page,result)
                    end
                    if kind=="gong" then
                        local def=CS.XiaWorld.PracticeMgr.Instance:GetGongDef(row.id)
                        input(s,"改修「"..row.label.."」· 输入阶段 0 至 "..math.max(0,number(def.Stages.Count)-1),0,run)
                    elseif kind=="essence" then
                        local items=target(s).PropertyMgr.Practice.BodyPracticeData.QuenchingMaterial
                        local cur=items and items:ContainsKey(row.id) and number(items[row.id]) or 0
                        input(s,row.label.." · 目标数量",cur,run)
                    else run() end
                end,function() training(s) end,q,p,msg)
            end
            refresh()
        end}
    end
    group("gong","更换功法并指定阶段",false)
    group("book","学习秘籍（不增加道行）",false)
    group("book","遗忘已学秘籍",true)
    if pr.BodyPracticeData then
        group("essence","体修精华数量",false)
        group("superpart","解锁秘体部位",false)
        group("method","学会淬体法门",false)
        group("method","移除淬体法门",true)
        group("stance","解锁战斗姿态",false)
        group("stance","移除战斗姿态",true)
    end
    if pr.GodPracticeData then
        group("godbuilding","解锁神国建筑",false)
        group("godguard","添加神国护法",false)
    end
    rows[#rows+1]={"返回上级",function() npcHome(s) end}
    pick(s,who:GetName().." · 功法与修炼"..(note and "\n"..note or ""),rows)
end
npcHome=function(s,note)
    local n=target(s)
    local function back() npcHome(s) end
    local rows={
        {kinds.base,function() attrs(s,"base",back) end},
        {"外门和内门技能",function() attrGroup(s,"技能",{"skill","skillLove","skillAdd","skillAdd2"}) end},
        {"全部属性修正",function() attrGroup(s,"全部属性",{"addv","addp","basev","basep"}) end},
        {kinds.need,function() attrs(s,"need",back) end},
        {kinds.practice,function() attrs(s,"practice",back) end},
        {"治疗伤势",function()
            local who=target(s)
            assert(who.PropertyMgr.BodyData,"当前人物没有身体数据")
            who.PropertyMgr.BodyData:RemoveAllDamange()
            who:RestHp()
            npcHome(s,"已处理身上伤势")
        end},
        {"当前灵气",function()
            local who=target(s)
            input(s,"当前灵气（上限 "..number(who.MaxLing).."）",number(who.LingV),function(raw)
                npcHome(s,api():SetValue(target(s),"ling","",tonumber(raw)))
            end)
        end}
    }
    for _,key in ipairs({"buff","mood","feature","exp"}) do
        local k=key
        rows[#rows+1]={statusNames[k],function() status(s,k) end}
    end
    if n.IsSmartRace and n.PropertyMgr.Practice then rows[#rows+1]={"功法秘籍与修炼",function() training(s) end} end
    if n.A2H then
        rows[#rows+1]={"添加思绪碎片",function()
            browse(s,n:GetName().." · 思绪碎片",api():Fragments(),function(r)
                api():AddFragment(target(s),r.id);npcHome(s,"已添加 "..r.label)
            end,back)
        end}
    end
    if n.IsPlayerThing and n.ElixirFesistance then
        rows[#rows+1]={"重置服药效果",function()
            pick(s,"重置服药效果 · "..n:GetName().."\n移除可识别的服药状态，清零丹药耐药性。已经发生的疗伤、筑基和解锁无法回溯。",{
                {"确认重置",function() npcHome(s,api():ResetMedicine(target(s))) end},
                {"返回上级",back}
            })
        end}
    end
    rows[#rows+1]={"快捷调整",function() quick(s) end}
    local origin=s.npcParent
    local function backToNpc() s.npc,s.npcParent=n,origin; npcHome(s) end
    rows[#rows+1]={"选择动物",function() people(s,true,backToNpc) end}
    rows[#rows+1]={"更换人物",function() people(s,false,backToNpc) end}
    rows[#rows+1]={"返回上级",origin or function() backHome(s) end}
    pick(s,n:GetName()..(note and "\n"..note or ""),rows)
end
people=function(s,animals,parent,query,page)
    s.npc=nil
    local entries=api():People(s.map,animals)
    local switch={id="switch",label=animals and "切换到人物" or "切换到动物"}
    table.insert(entries,1,switch)
    browse(s,animals and "选择本图动物" or "选择本图人物",entries,function(row,q,p)
        if row==switch then people(s,not animals,parent);return end
        s.npcParent=function() people(s,animals,parent,q,p) end
        s.npc=row.object
        npcHome(s)
    end,parent or function() backHome(s) end,query,page)
end
function editor:Open(kind,anchor,returnTo)
    local world=CS.XiaWorld.World.Instance
    if not world or not world.map then say("请先载入门派地图");return end
    self:CloseSession()
    local s={gen=0,map=world.map,anchor=anchor,returnTo=returnTo,locations={}}
    state=s
    if kind=="weather" then weather(s)
    elseif api():Current(s.map,anchor) then s.npc=anchor;npcHome(s)
    else people(s) end
end
function editor:OnRender()
    local s=state
    if s and not live(s) then self:CloseSession();return end
    local prompt=s and s.prompt
    if not prompt or not live(s) then return end
    if prompt.gen~=s.gen then s.prompt=nil;return end
    if prompt.window.isDisposed or not prompt.window.isShowing then
        s.prompt=nil
        if consume(s,prompt.gen) and prompt.parent then prompt.parent() end
    end
end
function editor:CloseSession()
    if state then scroll():Close(state);state=nil end
end
function editor:OnLeave() self:CloseSession() end
function editor:Session(anchor)
    local map=CS.XiaWorld.World.Instance.map
    assert(map,"请先载入门派地图")
    self:CloseSession()
    local s={gen=0,map=map,anchor=anchor,locations={}}
    state=s
    return {
        map=map,
        active=function() return live(s) end,
        close=function() if state==s then editor:CloseSession() end end,
        pick=function(title,rows) pick(s,title,rows) end,
        input=function(title,initial,submit) input(s,title,initial,submit) end,
        browse=function(title,rows,choose,back,query,offset) browse(s,title,rows,choose,back,query,offset) end,
        openPerson=function(n,parent)
            editor:Open("npc",n,function() state=s; parent() end)
        end,
        back=function() backHome(s) end
    }
end
