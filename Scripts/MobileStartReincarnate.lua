local mod = GameMain:GetMod("ACSStartReincarnate")
local view, session, nextPoll = nil, nil, 0
local personal = {[59946167]=1, [412573597]=2, [1996597556]=3}
local pageSize = 18
-- Exact contiguous ID ranges in the mobile Settings/Npc/Reincarnate baseline.
-- They only identify provenance. Available characters always come from NpcMgr.
local baseRanges={{1,20},{1000,1030},{1032,1075},{2001,2008},{3001,3001},
    {5001,5006},{10000,10004},{11000,11005}}

local function number(v)
    return type(v)=="number" and v or Lib.ToNumber(v)
end

local function message(text)
    world:ShowMsgBox(tostring(text):gsub("^.-:%d+:%s*", ""), "轮回者")
end

local function live(s)
    if not s or session~=s or view~=s.view or not s.window.isShowing or s.window.isDisposed
        or s.window.contentPane~=s.view.pane or s.window.Mechine~=s.machine then return false end
    local slots=s.machine.npcs
    return slots and number(s.view.tabs.selectedIndex)==s.index and s.index<number(slots.Length)
        and slots[s.index]==s.previous
end

local function sourceOf(id,d)
    local tag=(d.FromMod or ""):match("^%s*(.-)%s*$")
    if personal[id] then return "模组", tag=="" and "个人轮回者" or ("个人轮回者 · "..tag) end
    if tag~="" then return "模组",tag end
    for _,pair in ipairs(baseRanges) do
        if id>=pair[1] and id<=pair[2] then return "游戏本体","游戏本体" end
    end
    return "来源未知","来源未知"
end

local function sexOf(value)
    local kind=CS.XiaWorld.g_emNpcSex
    if value==1 or (kind and value==kind.Male) then return "男" end
    if value==2 or (kind and value==kind.Female) then return "女" end
    return "未标明"
end

local function rows()
    local mgr=CS.XiaWorld.NpcMgr.Instance
    local ids=mgr:GetReincarnateIDs(false)
    local seen, result={},{}
    for i=0,number(ids.Count)-1 do
        local id=number(ids[i])
        local d=mgr:GetReincarnateDataByID(id)
        if d and id>0 and not seen[id] and number(d.IsHide)<2 then
            seen[id]=true
            local group,source=sourceOf(id,d)
            result[#result+1]={id=id,name=(d.LastName or "")..(d.FristName or ""),desc=d.Desc or "",
                source=source,group=group,sex=sexOf(d.Sex),art={["立绘"]=(d.FixedLooks or "")~="",["模型"]=(d.Mod or "")~=""}}
        end
    end
    table.sort(result,function(a,b)
        local pa,pb=personal[a.id] or 4,personal[b.id] or 4
        if pa~=pb then return pa<pb end
        if a.name~=b.name then return a.name<b.name end
        return a.id<b.id
    end)
    return result
end

-- A leader's generated experiences normally request immediate roster resizing.
-- Buffer those notifications as the stock generator does, but keep the chosen
-- starting slots (including companions added by other opening experiences).
local function slotField(w,key)
    local ok,val=pcall(function() return w[key] end)
    if ok and val~=nil then return val,function(x) w[key]=x end end
    if xlua and xlua.access then
        ok,val=pcall(xlua.access,w,key)
        if ok and val~=nil then return val,function(x) xlua.access(w,key,x) end end
    end
    error("当前游戏未开放开局栏位状态，未替换人物")
end

local function removePreview(slots,npc)
    for i=0,number(slots.Length)-1 do
        local other=slots[i]
        if other and other~=npc then
            local relations=other.PropertyMgr.RelationData
            relations:RemoveNpcRelationShip(npc)
            relations:RemoveNpcFavour(npc)
        end
    end
    CS.XiaWorld.ThingMgr.Instance:RemoveThing(npc,true,false)
end

local function choose(s,id)
    assert(live(s),"开局人物栏已改变，请重新点「轮回者」")
    local w, machine, index=s.window,s.machine,s.index
    local slots=machine.npcs
    local mgr=CS.XiaWorld.NpcMgr.Instance
    local def=assert(mgr:GetReincarnateDataByID(id),"该轮回者已从名单移除")
    local race=def.Race
    if not race or race=="" then race="Human" end
    assert(number(def.IsHide)<2 and mgr:GetRaceDef(race),"该轮回者当前无法用于开局")
    local last,first=def.LastName or "",def.FristName or ""
    local exact=mgr:GetReincarnateDataByName(last..first,def.Sex,race)
    assert(exact and number(exact.ID)==id,"游戏无法按姓名、性别和种族唯一区分这张角色卡")
    for i=0,number(slots.Length)-1 do
        local npc=assert(slots[i],"开局人物栏尚未准备好")
        if number(npc.Reaincarnate)==id then
            if i==index then return end
            error("这位轮回者已在第 "..(i+1).." 栏")
        end
    end
    local flag,setFlag=slotField(w,"randoming")
    local pending,setPending=slotField(w,"newslot")
    assert(flag==false and number(pending)==0,"游戏正在更新开局人物，请稍后再试")
    local tab=s.view.tabs:GetChildAt(index)
    assert(tab and s.view.tabs.onClickItem and CS.XiaWorld.ThingMgr.Instance,"当前人物栏未就绪")
    local old=slots[index]
    setFlag(true)
    local ok,npc=pcall(function()
        -- Native RandomNpc destroys a nonempty target before construction. Keep
        -- the old preview alive until the replacement's exact ID is verified.
        slots[index]=nil
        local created=machine:RandomNpc(index,true,def.Sex,number(def.Seed),index==0,last,first,true,false,race)
        assert(created and slots[index]==created and number(created.Reaincarnate)==id,"生成的开局人物没有匹配所选轮回者")
        created.IsLead=index==0
        return created
    end)
    local cleanupOK,cleanupError=true,nil
    if not ok then
        local failed=slots[index]
        slots[index]=old
        if failed and failed~=old then cleanupOK,cleanupError=pcall(removePreview,slots,failed) end
    else
        cleanupOK,cleanupError=pcall(removePreview,slots,old)
    end
    setPending(pending)
    setFlag(flag)
    if not ok then error(npc) end
    if not cleanupOK then error("人物已替换，但旧预览清理未完成："..tostring(cleanupError)) end
    -- Refresh the selected tab and property card, without calling InitData:
    -- InitData can regenerate tutorial characters and always selects slot zero.
    local okSkills=pcall(function() w:UpdateNpcsMaxSkillScore() end)
    if not okSkills and xlua and xlua.private_accessible then
        pcall(function() xlua.private_accessible(CS.Wnd_NpcGentrate);w:UpdateNpcsMaxSkillScore() end)
    end
    s.view.tabs.selectedIndex=index
    s.view.tabs.onClickItem:Call(tab)
end

local function dialog(s,title,labels,actions)
    s.serial=s.serial+1
    local generation=s.serial
    world:ShowSelectBox(title,labels,1,1,function(indices)
        if not live(s) or generation~=s.serial or not indices or number(indices.Count)~=1 then return end
        s.serial=s.serial+1
        local action=actions[number(indices[0])+1]
        if action then
            local ok,err=pcall(action)
            if not ok then message(err) end
        end
    end)
end

local dimensions={
    {key="group",title="来源",values={"游戏本体","模组","来源未知"}},
    {key="sex",title="性别",values={"男","女"}},
    {key="art",title="外观",values={"立绘","模型"}},
    {key="scope",title="搜索范围",values={"姓名","编号","来源"}}
}

local function show(s,query,page)
    if not live(s) then return end
    local filtered={}
    local opts=s.filters
    local needle=query:lower()
    local function hit(field,value)
        return (not opts.scope or opts.scope==field) and value:lower():find(needle,1,true)
    end
    for _,r in ipairs(s.rows) do
        if (not opts.group or opts.group==r.group) and (not opts.sex or opts.sex==r.sex)
            and (not opts.art or r.art[opts.art]) and
            (query=="" or hit("姓名",r.name) or hit("编号",tostring(r.id)) or hit("来源",r.source)
                or (not opts.scope and r.desc:lower():find(needle,1,true))) then
            filtered[#filtered+1]=r
        end
    end
    local pages=math.max(1,math.ceil(#filtered/pageSize))
    page=math.max(1,math.min(page,pages))
    local labels,actions={},{}
    local function add(text,fn) labels[#labels+1]=text;actions[#labels]=fn end
    add("搜索"..(opts.scope or "姓名、编号或来源"),function()
        local ticket=s.serial
        CS.Wnd_Message.Show(query,2,function(raw)
            if ticket==s.serial and live(s) then show(s,raw and tostring(raw):match("^%s*(.-)%s*$") or query,1) end
        end,true,"搜索"..(opts.scope or "姓名、编号或来源"),1,0,"")
    end)
    if query~="" or next(opts) then add("清除搜索与筛选",function() s.filters={};show(s,"",1) end) end
    add("筛选 · "..(opts.group or "全部来源").." / "..(opts.sex or "全部性别").." / "..(opts.art or "全部外观"),function()
        local names,taps={},{}
        for _,group in ipairs(dimensions) do
            names[#names+1]=group.title.." · "..(opts[group.key] or "全部")
            taps[#names]=function()
                local entries,fns={},{}
                local function option(value)
                    entries[#entries+1]=(value or "全部")..(opts[group.key]==value and " ✓" or "")
                    fns[#entries]=function() opts[group.key]=value;show(s,query,1) end
                end
                option(nil)
                for _,value in ipairs(group.values) do option(value) end
                entries[#entries+1]="返回名录";fns[#entries]=function() show(s,query,page) end
                dialog(s,group.title,entries,fns)
            end
        end
        names[#names+1]="返回名录";taps[#names]=function() show(s,query,page) end
        dialog(s,"轮回者筛选",names,taps)
    end)
    if page>1 then add("上一页",function() show(s,query,page-1) end) end
    for i=(page-1)*pageSize+1,math.min(page*pageSize,#filtered) do
        local r=filtered[i]
        add(r.name.." · "..r.sex.." · "..r.source.." · "..r.id,function()
            choose(s,r.id)
            session=nil
        end)
    end
    if page<pages then add("下一页",function() show(s,query,page+1) end) end
    add("返回选人",function() session=nil end)
    dialog(s,"第 "..(s.index+1).." 栏 · 轮回者 "..page.."/"..pages.." · "..#filtered.." 位",labels,actions)
end

local function open(v)
    if view~=v or v.window.isDisposed or not v.window.isShowing then return end
    local machine=v.window.Mechine
    local index=number(v.tabs.selectedIndex)
    local slots=machine and machine.npcs
    assert(slots and index>=0 and index<number(slots.Length) and slots[index],"请先点选一个开局人物栏")
    session={view=v,window=v.window,machine=machine,index=index,previous=slots[index],rows=rows(),filters={},serial=0}
    show(session,"",1)
end

local function detach()
    session=nil
    local v=view
    view=nil
    if v and v.button and not v.button.isDisposed then v.button:Dispose() end
end

local function sync()
    if view and (view.window.isDisposed or not view.window.isShowing or view.window.contentPane~=view.pane or view.button.isDisposed) then detach() end
    if not view then
        local root=CS.FairyGUI and CS.FairyGUI.GRoot and CS.FairyGUI.GRoot.inst
        local w=root and root:GetTopWindow()
        local pane=w and w.isShowing and w.contentPane
        if not pane then return end
        local tabs,back=pane:GetChild("n67"),pane:GetChild("back")
        if not tabs or not back or not pane:GetChild("PropertyPanel") or not pane:GetChild("entergame") then return end
        local cls=CS.Wnd_NpcGentrate
        if cls then
            local typed=cls.Instance
            if typed and typed.contentPane==pane then w=typed end
            if xlua and xlua.private_accessible then pcall(xlua.private_accessible,cls) end
        end
        if not w.Mechine then return end
        local button=CS.FairyGUI.UIPackage.CreateObjectFromURL("ui://ncbwb41mv6076").asButton
        local v={window=w,pane=pane,tabs=tabs,anchor=back,button=button}
        view=v
        local label=button:GetTextField()
        button:RemoveRelation(label,CS.FairyGUI.RelationType.Width)
        button.title="轮回者"
        button.name="ACSStartRosterButton"
        button:SetSize(104,40)
        label:SetXY(3,0);label:SetSize(98,40)
        label.autoSize=CS.FairyGUI.AutoSizeType.Shrink
        label.align=CS.FairyGUI.AlignType.Center
        label.verticalAlign=CS.FairyGUI.VertAlignType.Middle
        local fmt=label.textFormat;fmt.size=20;label.textFormat=fmt
        pane:AddChild(button)
        button.onClick:Add(function()
            local ok,err=pcall(open,v)
            if not ok then message(err) end
        end)
    end
    local v=view
    local x=math.max(4,math.min(v.anchor.x,v.pane.width-v.button.width-4))
    local y=math.max(4,v.anchor.y-v.button.height-4)
    if x~=v.button.x or y~=v.button.y then v.button:SetXY(x,y) end
end

function mod:OnRender()
    local clock=CS and CS.UnityEngine and CS.UnityEngine.Time
    local now=clock and clock.realtimeSinceStartup
    if type(now)~="number" or (now<nextPoll and now>nextPoll-1) then return end
    nextPoll=now+0.25
    local ok,err=pcall(sync)
    if not ok then
        detach()
        if self.lastError~=tostring(err) then self.lastError=tostring(err);print("[开局轮回者] "..self.lastError) end
    end
end
function mod:OnLeave() detach();nextPoll=0 end
