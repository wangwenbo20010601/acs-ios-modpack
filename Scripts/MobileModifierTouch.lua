local editor=GameMain:GetMod("ACSModifierTouch")
local state
local function api() return GameMain:GetMod("ACSModifierData",true) end
local function number(v) return type(v)=="number" and v or Lib.ToNumber(v) end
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
    s.icons=nil
    s.gen=s.gen+1
    return s.gen
end
local function consume(s,g)
    if not live(s) or s.gen~=g then return false end
    token(s)
    return true
end
local function rowIcon(cell)
    local icon=cell:GetChild("icon")
    -- On phones the selectable cell contains a second button named "icon".
    -- Its loader has the same name. The desktop skin uses a direct loader.
    if icon and icon.asCom then icon=icon.asCom:GetChild("icon") end
    return icon and icon.asLoader
end
local function itemTexture(def)
    local ok,path=pcall(function() return def:GetTexPath(0) end)
    if ok and type(path)=="string" and path~="" then return path end
    local raw=def.TexPath
    if type(raw)=="string" then
        local first=raw:match("^%s*([^;]+)")
        if first then return first:gsub("\\","/"):match("^%s*(.-)%s*$") end
    end
end
local function paintSelectionIcons(page)
    local root=CS.FairyGUI.GRoot.inst
    local window=root:GetTopWindow()
    local pane=window and window.isShowing and window.contentPane
    local frame=pane and pane:GetChild("frame")
    local list=pane and pane:GetChild("n25")
    if not frame or not list or list.numChildren~=#page.rows then return false end
    local field=frame:GetChild("title")
    if (not field or field.text~=page.title) and frame.title~=page.title then return false end
    for i,row in ipairs(page.rows) do
        local def=row.iconDef
        if def then
            pcall(function()
                local path=page.paths[def]
                if path==nil then
                    path=itemTexture(def) or false
                    page.paths[def]=path
                end
                if not path or path=="" then return end
                local loader=rowIcon(list:GetChildAt(i-1))
                if not loader then return end
                if loader.url~=path then loader.url=path end
                if def.Color then loader.color=def.Color end
            end)
        end
    end
    return true
end
local function finishIcons(s)
    local page=s.icons
    if not page then return end
    local ok,done=pcall(paintSelectionIcons,page)
    page.tries=page.tries+1
    -- A popup opened inside the previous confirmation can be laid out after
    -- the call returns. Check one more frame for recycled cells, reusing paths.
    if not ok or (done and page.ready) or page.tries>=30 then s.icons=nil end
    page.ready=done
end
local function pick(s,title,rows)
    local g=token(s)
    local labels,illustrated={},false
    for i,r in ipairs(rows) do
        labels[i]=r[1]
        if r.iconDef then illustrated=true end
    end
    s.repaint=function() pick(s,title,rows) end
    world:ShowSelectBox(title,labels,1,1,function(indices)
        if not consume(s,g) or not indices or number(indices.Count)<1 then return end
        local row=rows[number(indices[0])+1]
        if row then
            local ok,err=pcall(row[2])
            if not ok then say(err) end
        end
    end)
    if illustrated and live(s) and s.gen==g then
        s.icons={title=title,rows=rows,tries=0,paths={}}
        finishIcons(s)
    end
end
local function input(s,title,initial,submit)
    local g=token(s)
    local parent=s.repaint
    s.repaint=function() s.repaint=parent; input(s,title,initial,submit) end
    local w=CS.Wnd_Message.Show(tostring(initial),2,function(text)
        if not consume(s,g) then return end
        s.prompt=nil
        if text==nil then if parent then parent() end; return end
        local ok,err=pcall(submit,tostring(text):match("^%s*(.-)%s*$"))
        if not ok then say(err) end
    end,true,title,1,0,"")
    if w and s.gen==g then s.prompt={window=w,gen=g,parent=parent} end
end
local function browse(s,title,entries,onPick,back,query,page,notice)
    query=query or ""
    local filtered={}
    for _,row in ipairs(entries) do
        if query=="" or row.label:find(query,1,true) or tostring(row.id):lower():find(query:lower(),1,true) then
            filtered[#filtered+1]=row
        end
    end
    local pages=math.max(1,math.ceil(#filtered/9))
    page=math.max(1,math.min(pages,page or 1))
    local function show(q,p) browse(s,title,entries,onPick,back,q,p) end
    local rows={}
    for i=(page-1)*9+1,math.min(page*9,#filtered) do
        local r=filtered[i]
        rows[#rows+1]={r.label,function() onPick(r,query,page,function() show(query,page) end) end,iconDef=r.iconDef}
    end
    if page>1 then rows[#rows+1]={"上一页",function() show(query,page-1) end} end
    if page<pages then rows[#rows+1]={"下一页",function() show(query,page+1) end} end
    if #entries>9 or query~="" then
        rows[#rows+1]={"搜索名称或编号",function() input(s,"搜索（清空可显示全部）",query,function(q) show(q,1) end) end}
    end
    rows[#rows+1]={"返回上级",back}
    pick(s,title.."　"..page.."/"..pages..(query~="" and "　"..query or "")..(notice and "\n"..notice or ""),rows)
end
local function backHome(s)
    state=nil
    if s.returnTo then s.returnTo() else GameMain:GetMod("ACSCheatMenu"):Resume(s.anchor) end
end
local function weather(s,note)
    local function back() weather(s) end
    pick(s,"天气"..(note and "\n"..note or ""),{
        {"选择天气",function()
            browse(s,"选择天气",api():WeatherList(),function(r) weather(s,api():Weather(s.map,r.id)) end,back)
        end},
        {"结束当前天气",function() weather(s,api():Weather(s.map,nil)) end},
        {"返回上级",function() backHome(s) end}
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
    local function back() npcHome(s) end
    local title=who:GetName().." · "..statusNames[kind]
    if remove==nil then
        pick(s,title,{{"添加",function() status(s,kind,false) end},
            {"移除已有",function() status(s,kind,true) end},{"返回上级",back}})
        return
    end
    local entries=api():StatusList(who,kind,remove)
    browse(s,title.." · "..(remove and "移除" or "添加"),entries,function(row,query,page)
        local msg=api():Status(target(s),kind,remove,row)
        status(s,kind,remove,query,page,msg)
    end,function() status(s,kind) end,q,p,note)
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
    local s={gen=0,map=world.map,anchor=anchor,returnTo=returnTo}
    state=s
    if kind=="weather" then weather(s)
    elseif api():Current(s.map,anchor) then s.npc=anchor;npcHome(s)
    else people(s) end
end
function editor:OnRender()
    local s=state
    if s and s.icons and live(s) then finishIcons(s) end
    local prompt=s and s.prompt
    if not prompt or not live(s) then return end
    if prompt.gen~=s.gen then s.prompt=nil;return end
    if prompt.window.isDisposed or not prompt.window.isShowing then
        s.prompt=nil
        if consume(s,prompt.gen) and prompt.parent then prompt.parent() end
    end
end
function editor:CloseSession() state=nil end
function editor:OnLeave() state=nil end
function editor:Session(anchor)
    local map=CS.XiaWorld.World.Instance.map
    assert(map,"请先载入门派地图")
    local s={gen=0,map=map,anchor=anchor}
    state=s
    return {
        map=map,
        active=function() return live(s) end,
        pick=function(title,rows) pick(s,title,rows) end,
        input=function(title,initial,submit) input(s,title,initial,submit) end,
        browse=function(title,rows,choose,back,query,page) browse(s,title,rows,choose,back,query,page) end,
        openPerson=function(n,parent)
            editor:Open("npc",n,function() state=s; parent() end)
        end,
        back=function() backHome(s) end
    }
end
