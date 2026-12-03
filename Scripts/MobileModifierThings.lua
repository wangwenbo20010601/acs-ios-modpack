local editor = GameMain:GetMod("ACSModifierThings")
local session
local categories = {Item="地面物品",Building="建筑",Plant="植物"}
local function mod(name) return GameMain:GetMod(name,true) end
local function number(v) return type(v)=="number" and v or Lib.ToNumber(v) end
local function current()
    local w=CS.XiaWorld.World.Instance
    return w and w.map
end
local function kindOf(t)
    if not t or not t.IsValid then return end
    local enums=CS.XiaWorld.g_emThingType
    for k in pairs(categories) do if t.ThingType==enums[k] then return k end end
end
function editor:Current(map,t,kind)
    if not map or map~=current() or not kind or kindOf(t)~=kind or not t.AtG or t.map~=map then return false end
    if kind=="Item" then
        return number(t.InWhoseBag)<=0 and number(t.InWhoseHand)<=0 and number(t.EquipByWho)<=0
    end
    return true
end
local function near(t)
    local p=GridMgr:Key2P(number(t.Key))
    return number(p[0])..","..number(p[1])
end
function editor:List(map,kind,query)
    assert(map==current() and categories[kind],"当前地图或物件类别已经变化。")
    local result={}
    local q=(query or ""):lower()
    local function add(t)
        if not self:Current(map,t,kind) then return end
        local id,where,name=number(t.ID),near(t),t:GetName()
        if q=="" or name:lower():find(q,1,true) or tostring(id)==q or t.def.Name:lower():find(q,1,true) or where==q then
            result[#result+1]={id=id,key=number(t.Key),name=name,t=t,label=name.."  ·  "..where.."  #"..id}
        end
    end
    if kind=="Plant" then
        local list=CS.XiaWorld.ThingMgr.Instance:GetThingList(CS.XiaWorld.g_emThingType.Plant)
        for i=0,number(list.Count)-1 do add(list[i]) end
    else
        local placed=assert(mod("ACSLayoutBuildings"),"地图物件索引尚未就绪。")
        placed:VisitPlaced(map,kind=="Building" and add or nil,kind=="Item" and add or nil)
    end
    table.sort(result,function(a,b)
        if a.name~=b.name then return a.name<b.name end
        if a.key~=b.key then return a.key<b.key end
        return a.id<b.id
    end)
    return result
end

-- Never consume units reserved by carried jobs, or occupy space reserved by
-- other incoming stacks on the same tile. Both item and tile capacity apply.
local function countRange(t)
    if not t.CanStack or t.IsFaBao or t.IsArt then return end
    local cap=number(t.def.MaxStack)
    if cap<=1 then return end
    local count=number(t.Count)
    local floor=math.max(1,count-number(t.FreeCount))
    if t.CMDLock then floor=math.max(floor,number(t.CMDLock.LockCount)) end
    local space=t.SpaceThing
    if space then
        if space.CurThing~=t or not space.Lock then return end
        local lock=space.Lock
        local other=math.max(0,number(lock.LockCount)-number(lock:GetOwerCout(number(t.ID))))
        cap=math.min(cap,number(lock.ToltalCount)-other)
    end
    if floor<=cap then return floor,cap end
end
local labels={name="名称",desc="自定义说明",hp="耐久",quality="品质",count="堆叠数量",
    rate="品阶",ling="灵气",grow="生长进度",harvest="成熟进度",beauty="美观"}
local function field(t,k,id)
    if id=="name" then return t.m_szName or "","",""
    elseif id=="desc" then return t.m_sDesc or "","",""
    elseif id=="hp" then return number(t.Hp),1,number(t.MaxHp)
    elseif id=="rate" then return number(t.Rate),1,12,true
    elseif id=="beauty" then return number(t.Beauty),-100,100,true
    elseif id=="ling" then return number(t.LingV),number(t.def.LingMin),number(t.MaxLing)
    elseif id=="quality" and k=="Item" and number(t:GetQuality())>=0 then return number(t:GetQuality()),0,100
    elseif id=="count" and k=="Item" then
        local a,b=countRange(t)
        if a then return number(t.Count),a,b,true end
    elseif k=="Plant" then
        if id=="grow" then return number(t.GrowProgress),0,100 end
        if id=="harvest" and t.def.Harvest then return number(t.HarvestProgress),0,100 end
    end
end
function editor:SetValue(map,t,k,id,raw)
    assert(self:Current(map,t,k),"物件已离开当前地图，请重新选择。")
    local value,lo,hi,integer=field(t,k,id)
    assert(value~=nil,"此物件当前不支持这项修改。")
    if id=="name" or id=="desc" then
        assert(type(raw)=="string" and not raw:find("[%z\1-\8\11\12\14-\31]"),"请输入有效的文字。")
        if id=="name" then t:SetName(raw) else t:SetDesc(raw) end
    else
        local n=tonumber(raw)
        assert(n and n>=lo and n<=hi and (not integer or n==math.floor(n)),
            "请输入 "..lo.." 至 "..hi..(integer and " 的整数。" or " 之间的数值。"))
        if id=="hp" then t:AddHealth(n-value,CS.XiaWorld.g_emDamageSource.None)
        elseif id=="ling" then t:AddLing(n-value,0)
        elseif id=="rate" then t.Rate=n
        elseif id=="beauty" then
            -- Zero clears the custom value; the engine then returns the definition's beauty.
            if n==0 and number(t.def.Beauty)~=0 then error("游戏将 0 解释为默认值，请输入物件的默认美观 "..number(t.def.Beauty).." 或其他非零值。") end
            t:ChangeBeauty(n)
        elseif id=="count" then t:ChangeCount(n,false)
        elseif id=="quality" then t:SetQuality(n)
        elseif id=="grow" or id=="harvest" then
            if id=="grow" then t.GrowProgress=n else t.HarvestProgress=n end
            t:CheckGrowAndHarvest()
            t:UpdateSize(true)
            t:UpdateTex(true)
        end
    end
    local actual=field(t,k,id)
    return labels[id].."已更新："..tostring(actual)
end
local function live(s) return s==session and current()==s.map end
local function guard(s,callback)
    s.version=s.version+1
    local version=s.version
    return function(...)
        if not live(s) or s.version~=version then return end
        s.version=s.version+1
        local ok,why=pcall(callback,...)
        if not ok then world:ShowMsgBox(tostring(why):gsub("^.-:%d+:%s*",""),"地图物件") end
    end
end
local function showList(s,spec)
    local lists=mod("ACSMobileScrollMenu")
    local invoke=guard(s,function(fn,...) lists:Close(s);fn(...) end)
    local version=s.version
    local choose,back=spec.choose,spec.back
    spec.active=function() return live(s) and s.version==version end
    spec.choose=function(...) invoke(choose,...) end
    spec.back=function(...) invoke(back,...) end
    for _,action in ipairs(spec.actions or {}) do
        local fn=action.run
        action.run=function(...) invoke(fn,...) end
    end
    local ok,why=lists:Show(s,spec)
    if not ok then world:ShowMsgBox(why or "无法打开地图物件列表。","地图物件") end
end
local function pick(s,title,rows)
    local entries={}
    local back
    for _,row in ipairs(rows) do
        if row[1]=="返回上级" then back=row[2]
        else entries[#entries+1]={label=row[1],run=row[2]} end
    end
    showList(s,{title=title,rows=entries,back=back,choose=function(row) row.run() end})
end
local function input(s,title,initial,run,cancel)
    local finish=guard(s,function(txt)
        s.prompt=nil
        if txt==nil then cancel() else run(tostring(txt):match("^%s*(.-)%s*$")) end
    end)
    local version=s.version
    local w=CS.Wnd_Message.Show(tostring(initial),2,finish,true,title,1,0,"")
    if w and live(s) and s.version==version then
        s.prompt={window=w,version=version,finish=finish}
    end
end
local home,browse,details
details=function(s,k,t,note)
    assert(editor:Current(s.map,t,k),"物件已离开当前地图，请重新选择。")
    local rows={}
    for _,id in ipairs({"name","desc","hp","quality","count","grow","harvest","rate","ling","beauty"}) do
        local val,lo,hi=field(t,k,id)
        if val~=nil and (type(lo)~="number" or hi>=lo) then
            local key=id
            local button=labels[key]
            if key~="name" and key~="desc" then button=button.."  ·  "..tostring(val) end
            rows[#rows+1]={button,function()
                assert(editor:Current(s.map,t,k),"原物件已离开地图。")
                local now,low,high=field(t,k,key)
                assert(now~=nil,"该字段已不可修改。")
                local hint=type(low)=="number" and ("（"..low.." 至 "..high.."）") or "（留空恢复默认）"
                input(s,labels[key]..hint,now,function(raw)
                    local ok,msg=pcall(editor.SetValue,editor,s.map,t,k,key,raw)
                    if editor:Current(s.map,t,k) then details(s,k,t,tostring(msg):gsub("^.-:%d+:%s*",""))
                    elseif not ok then error(msg) end
                end,function()
                    if editor:Current(s.map,t,k) then details(s,k,t) else s.detailBack() end
                end)
            end}
        end
    end
    local awaken=mod("ACSModifierAwaken")
    if awaken and awaken.Choices then
        local ok,choices=pcall(awaken.Choices,awaken,t,k)
        if ok then for _,option in ipairs(choices) do
            rows[#rows+1]={option[1],function()
                pick(s,option[1].." · "..t:GetName(),{
                    {"确认"..option[1],function()
                        local msg=awaken:Apply(t,k,option[2])
                        if option[2]=="transform" then return end
                        if editor:Current(s.map,t,k) then details(s,k,t,msg) else s.detailBack() end
                    end},
                    {"返回上级",function() if editor:Current(s.map,t,k) then details(s,k,t) else s.detailBack() end end}
                })
            end}
        end end
    end
    rows[#rows+1]={"返回上级",s.detailBack}
    pick(s,t:GetName().."  ·  "..near(t)..(note and "\n"..note or ""),rows)
end
browse=function(s,k,query,offset)
    local entries=editor:List(s.map,k)
    for _,row in ipairs(entries) do
        row.search=row.label.." "..tostring(row.t.def.Name)
    end
    local function refresh(q,y) browse(s,k,q,y) end
    showList(s,{title=categories[k].."  ·  "..#entries.." 个",rows=entries,
        searchable=true,query=query or "",offset=offset or 0,
        actions={{label="刷新名单",run=refresh}},back=function() home(s) end,
        choose=function(row,q,y)
            s.detailBack=function() refresh(q,y) end
            details(s,k,row.t)
        end})
end
local function tools(s)
    local rows={}
    for _,spec in ipairs({
        {"快速画符 · 超级符师","ACSGreatPainter","Open"},
        {"沿土壤规划农田","ACSFieldPlanMenu","Open","Plant"},
        {"沿土壤规划药田","ACSFieldPlanMenu","Open","DisciplePlant"},
        {"规划田地围墙","ACSFieldWallMenu","Open"},
        {"圈选房间温控","ACSMapEnvironment","BatchRoomPicker"}
    }) do
        local target,method,arg=mod(spec[2]),spec[3],spec[4]
        if target and target[method] then rows[#rows+1]={spec[1],function()
            session=nil
            if arg then target[method](target,arg) else target[method](target) end
        end} end
    end
    rows[#rows+1]={"返回上级",function() home(s) end}
    pick(s,"画符与区域工具",rows)
end
home=function(s)
    local rows={}
    local sel=CS.XiaWorld.UILogicMode_Select
    local thing=sel and sel.Instance and sel.Instance.CurSelectThing
    local k=kindOf(thing)
    if editor:Current(s.map,thing,k) then
        rows[1]={"修改选中的"..thing:GetName(),function()
            s.detailBack=function() home(s) end
            details(s,k,thing)
        end}
    end
    for _,key in ipairs({"Item","Building","Plant"}) do
        local kind=key
        rows[#rows+1]={categories[kind],function() browse(s,kind,"",0) end}
    end
    rows[#rows+1]={"画符与区域工具",function() tools(s) end}
    rows[#rows+1]={"返回上级",function() session=nil;mod("ACSCheatMenu"):Resume(s.anchor) end}
    pick(s,"地图物件管理",rows)
end
function editor:Open(anchor)
    local map=current()
    if not map then world:ShowMsgBox("请先进入门派地图。","地图物件");return end
    self:OnLeave()
    session={map=map,anchor=anchor,version=0}
    home(session)
end
function editor:OnRender()
    local s=session
    local prompt=s and s.prompt
    if not prompt or not live(s) then return end
    if s.version~=prompt.version then s.prompt=nil;return end
    if prompt.window.isDisposed or not prompt.window.isShowing then prompt.finish(nil) end
end
function editor:OnLeave()
    if session then mod("ACSMobileScrollMenu"):Close(session) end
    session=nil
end
function editor:OnLoad() self:OnLeave() end
