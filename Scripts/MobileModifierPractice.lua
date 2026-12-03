local mod=GameMain:GetMod("ACSModifierPractice")
local wanted,originals=nil,{}
local rollClass,panel,button,active,nextCheck=nil,nil,nil,false,0
local function x() return CS.XiaWorld end
local function num(v) return type(v)=="number" and v or Lib.ToNumber(v) end
local function data() return GameMain:GetMod("ACSModifierData",true) end
local function mapNow() return x().World.Instance.map end
local function session(anchor) return GameMain:GetMod("ACSModifierTouch",true):Session(anchor) end
local function message(msg) world:ShowMsgBox(tostring(msg),"修改器") end
local function dic(db,fn)
    local it=assert(db,"游戏没有提供数据表"):GetEnumerator()
    while it:MoveNext() do local p=it.Current;fn(p.Key,p.Value) end
end
local function items(list,fn)
    if list then for i=0,num(list.Count)-1 do fn(list[i],i) end end
end
local function sorted(rows)
    table.sort(rows,function(a,b) if a.label==b.label then return tostring(a.id)<tostring(b.id) end;return a.label<b.label end)
    return rows
end
local function integer(raw,lo,hi)
    local n=tonumber(raw)
    assert(n and n==math.floor(n) and n>=lo and n<=hi,"请输入 "..lo.." 至 "..hi.." 的整数")
    return n
end
local function body(n)
    return n and n.PropertyMgr and n.PropertyMgr.Practice and n.PropertyMgr.Practice.BodyPracticeData
end
local function matchPart(map,n,id)
    assert(data():Current(map,n) and body(n),"当前体修已离开地图")
    local list=GameMain:GetMod("ACSQuenchGame",true):Parts(n)
    for _,p in ipairs(list or {}) do if p.id==id then return p end end
    error("该部位无法淬炼")
end
function mod:SetLabel(map,n,part,id,value)
    matchPart(map,n,part)
    local bp=body(n)
    local def=x().PracticeMgr.Instance:GetBodyQuenchingLabelDef(id)
    assert(def and def.Name==id,"词条定义已失效")
    value=integer(value,0,math.max(0,num(def.MaxLevel)))
    local current=num(bp:GetPartLabelLevel(part,id,2147483647))
    if value==current then return end
    if value==0 then bp:RemoveLabel(part,id)
    else bp:AddLabel(part,id,value-current,false) end
    assert(num(bp:GetPartLabelLevel(part,id,2147483647))==value,"游戏未将该部位词条调整到目标层数")
end
local function selectPart(ui,n,home)
    local list,why=GameMain:GetMod("ACSQuenchGame",true):Parts(n)
    assert(list,why)
    local choices={}
    for _,p in ipairs(list) do choices[#choices+1]={id=p.id,label=p.name or p.id} end
    ui.browse(n:GetName().." · 淬体部位",sorted(choices),function(p,query,page,partList)
        local function edit()
            matchPart(ui.map,n,p.id)
            local bp=body(n)
            local rows={}
            local db=x().PracticeMgr.s_mapBodyQuenchingLabelDefs
            dic(db,function(id,def)
                if num(def.MaxLevel)>0 then
                    local level=num(bp:GetPartLabelLevel(p.id,id,2147483647))
                    rows[#rows+1]={id=id,label=(level>0 and ("【"..level.."层】") or "")..(def.DisplayName or id),max=num(def.MaxLevel),level=level}
                end
            end)
            ui.browse(p.label.." · 词条层数",sorted(rows),function(r)
                ui.input(r.label.." · 0 移除，上限 "..r.max,r.level,function(raw)
                    mod:SetLabel(ui.map,n,p.id,r.id,raw);edit()
                end)
            end,partList)
        end
        edit()
    end,home)
end
local function restore()
    for def,count in pairs(originals) do def.LabelMoreCount=count end
    originals={}
end
function mod:SetCount(count)
    if count==nil then restore();wanted=nil;return end
    count=integer(count,2,32)
    local methods=data():DefinitionMap(x().PracticeMgr,"s_maBPQuenchingMethodDefs")
    local changes={}
    dic(methods,function(_,def) changes[#changes+1]={def=def,old=num(def.LabelMoreCount)} end)
    assert(#changes>0,"尚未载入淬炼方法")
    local touched=0
    local ok,err=pcall(function()
        for i,r in ipairs(changes) do
            touched=i
            if originals[r.def]==nil then originals[r.def]=r.old end
            r.def.LabelMoreCount=count-1
            assert(num(r.def.LabelMoreCount)==count-1,"淬炼方法没有接受候选数量")
        end
    end)
    if not ok then for i=touched,1,-1 do changes[i].def.LabelMoreCount=changes[i].old end;error(err) end
    wanted=count
end
local function window()
    local cls=CS and CS.Wnd_BodyRollLabel
    if not cls or cls.HasInstance==false then return end
    if cls~=rollClass then
        if xlua and xlua.private_accessible then pcall(xlua.private_accessible,cls) end
        rollClass=cls
    end
    return cls.Instance
end
function mod:Round()
    local w=window()
    assert(w and w.isShowing and w.justData==false and w.im~=true,"请先打开手动结算的淬体选卡窗口")
    local n,q=w.npc,w.QData
    assert(data():Current(mapNow(),n) and q and body(n):GetDoingQuenching(q.part)==q,"没有找到当前人物的淬体轮次")
    assert(q.seeds and num(q.seeds.Count)>0 and w.Labels and num(w.Labels.Count)>0,"手机没有提供本轮候选数据")
    return {w=w,q=q,n=n,cards=w.Labels,seed=num(q.seeds[0]),count=num(q.seeds.Count)}
end
local function sameRound(r)
    local v=mod:Round()
    assert(v.w==r.w and v.q==r.q and v.seed==r.seed and v.count==r.count and v.cards==r.cards,"本轮已更新，请重新打开")
end
function mod:Refresh(r)
    sameRound(r)
    assert(type(r.w.ShowData)=="function","此版本没有开放原生选卡刷新")
    local nextSeed=(r.seed+1000000000+104729)%1999999999-1000000000
    r.q.seeds[0]=nextSeed
    local ok,err=pcall(function()
        r.w:ShowData()
        assert(r.w.QData==r.q and r.w.Labels~=r.cards and num(r.q.seeds.Count)==r.count and num(r.q.seeds[0])==nextSeed,"游戏没有重建本轮候选")
    end)
    if not ok then
        if r.w.QData==r.q and num(r.q.seeds.Count)==r.count and num(r.q.seeds[0])==nextSeed then
            r.q.seeds[0]=r.seed;pcall(r.w.ShowData,r.w)
        end
        error(err)
    end
end
function mod:Choose(r,index)
    sameRound(r)
    index=integer(index,0,num(r.cards.Count)-1)
    local card=assert(r.cards[index])
    assert(type(r.w.OnOK)=="function","此版本未开放原生结算，请直接点卡片")
    local list=r.w.contentPane and r.w.contentPane.m_n71
    local slot=list and index<list.numChildren and list:GetChildAt(index) or nil
    if not slot or slot.data~=card then
        assert(body(r.n):CheckAddLabel(r.q.part,card.Label)==0,"该词条需要确认替换，请直接点原版卡片")
        slot=nil
    end
    r.w:OnOK(card,slot)
end
local function roundUI(parentSession,parent)
    local r=mod:Round()
    local ui=parentSession or session(r.n)
    local function reopen() roundUI(parentSession,parent) end
    local options={}
    items(r.cards,function(c,i)
        local d=x().PracticeMgr.Instance:GetBodyQuenchingLabelDef(c.Label)
        options[#options+1]={id=i,label=(i==0 and "基础 · " or "")..(d and d.DisplayName or c.Label).." +"..num(c.Lv)}
    end)
    ui.pick("当前淬体候选 · "..#options.." 张",{
        {"刷新本轮候选",function() mod:Refresh(r);reopen() end},
        {"选择词条",function()
            ui.browse("选择本轮词条",options,function(row) mod:Choose(r,row.id) end,reopen)
        end},{"返回上级",parent or function() end}
    })
end
local function detach()
    if button then pcall(function() button:RemoveFromParent();button:Dispose() end) end
    button,panel=nil,nil
end
local function attach()
    local w=window()
    if not w or not w.isShowing then if button then detach() end;return end
    local pane=w.contentPane
    if not pane or (panel==pane and button and button.parent==pane) then return end
    detach()
    local b=CS.FairyGUI.UIPackage.CreateObjectFromURL("ui://ncbwb41mv6076").asButton
    b.text="淬体选项"
    b.name="ACSModifierLabelTools"
    b:SetSize(116,40);b:SetXY(12,pane.height-48)
    b.onClick:Add(function() local ok,err=pcall(roundUI);if not ok then message(err) end end)
    pane:AddChild(b)
    button,panel=b,pane
end
function mod:OnRender()
    if not active or not (CS and CS.FairyGUI and CS.FairyGUI.UIPackage) then return end
    local clock=CS.UnityEngine and CS.UnityEngine.Time
    local now=clock and clock.realtimeSinceStartup
    if type(now)=="number" then
        if now<nextCheck and now>=nextCheck-0.5 then return end
        nextCheck=now+0.5
    end
    pcall(attach)
end
function mod:OnSave() return {candidateCount=wanted} end
function mod:OnLoad(save)
    restore();detach()
    wanted=type(save)=="table" and tonumber(save.candidateCount) or nil
    if wanted and (wanted~=math.floor(wanted) or wanted<2 or wanted>32) then wanted=nil end
end
function mod:OnEnter()
    active=true;nextCheck=0
    if wanted then local ok,err=pcall(self.SetCount,self,wanted);if not ok then message(err) end end
end
function mod:OnLeave() active=false;restore();detach();wanted=nil end
local function care(ui,anchor,home)
    local rows={}
    for _,r in ipairs(data():People(ui.map)) do
        if body(r.object) and r.object.IsPlayerThing then rows[#rows+1]=r end
    end
    if data():Current(ui.map,anchor) and body(anchor) and anchor.IsPlayerThing then selectPart(ui,anchor,home)
    else ui.browse("选择本门体修",rows,function(r,q,p,list) selectPart(ui,r.object,list) end,home) end
end
function mod:Open(anchor)
    local ui=session(anchor)
    local function home()
        ui.pick("淬体与招募",{
            {"修改身体部位词条",function() care(ui,anchor,home) end},
            {"设置每轮候选数量 · "..(wanted or "原版"),function()
                ui.input("候选总数（含基础卡，填 0 恢复原版）",wanted or 0,function(raw)
                    local n=integer(raw,0,32);if n==0 then mod:SetCount(nil) else mod:SetCount(n) end;home()
                end)
            end},{"当前淬体候选",function() roundUI(ui,home) end},
            {"招募、来访与轮回者",function() mod:RecruitUI(ui,home) end},{"返回上级",ui.back}
        })
    end
    home()
end
function mod:RecruitList(mode)
    local rows={}
    local mgr=x().NpcMgr.Instance
    if mode=="reincarnate" then
        items(mgr:GetReincarnateIDs(false),function(key)
            local id=num(key)
            local def=mgr:GetReincarnateDataByID(id)
            if def then rows[#rows+1]={id=id,label=(def.LastName or "")..(def.FristName or "").." · "..id} end
        end)
    else
        dic(x().NpcMgr.m_mapRaceDefs,function(k,r)
            if k~="_Base" and r.DisplayName and r.DisplayName~="" then
                local kind=r.RaceType
                local available=mode=="pet" and r.LsTreeName and r.LsTreeName~=""
                    or mode=="join" and (kind==x().g_emNpcRaceType.Wisdom or kind==x().g_emNpcRaceType.Animal)
                    or mode=="visit" and kind==x().g_emNpcRaceType.Wisdom
                    or mode=="enemy" and (kind==x().g_emNpcRaceType.Wisdom or kind==x().g_emNpcRaceType.Monster)
                if available then rows[#rows+1]={id=k,label=r.DisplayName.." · "..k} end
            end
        end)
    end
    return sorted(rows)
end
function mod:Recruit(map,mode,row,count,level)
    assert(map==mapNow(),"地图已变更")
    local mgr=x().NpcMgr.Instance
    local camp=x().Fight.g_emFightCamp.Player
    if mode=="reincarnate" then
        local def=assert(mgr:GetReincarnateDataByID(row.id),"轮回者已从游戏移除")
        local race=def.Race
        if not race or race=="" then race="Human" end
        assert(mgr:GetRaceDef(race),"轮回者的种族已不可用")
        local cell=map:RandomBronGrid()
        assert(map:KeyVaild(cell),"地图没有可用的出生格")
        -- MakeReincarnateNpc hardcodes Human; RandomNpc preserves a custom demon race.
        local npc=assert(x().NpcRandomMechine.RandomNpc(race,def.Sex,0,CS.UnityEngine.Vector2(0,0),
            def.LastName,def.FristName,true,0,def,0),"未能生成此轮回者")
        local placed=assert(mgr:AddNpc(npc,cell,map,camp),"游戏没有放置该轮回者")
        placed:ChangeRank(x().g_emNpcRank.Worker,true,false,true)
        assert(placed.IsValid and placed.AtG and placed.map==map and placed.IsPlayerThing,"人物尚未加入当前地图")
        return placed:GetName().."已加入门派"
    end
    local def=mgr:GetRaceDef(row.id)
    assert(def and def.Name==row.id,"种族定义已失效")
    if mode=="pet" then
        local cell=map:RandomBronGrid()
        assert(map:KeyVaild(cell),"地图没有可用的出生格")
        assert(x().ThingMgr.Instance:AddLingChong(row.id,cell,map,camp),"游戏未能生成这只灵宠")
        return "已添加灵宠 "..row.label
    end
    count=integer(count,1,100)
    level=integer(level,0,12)
    if mode=="join" then map:AddJoiner(row.id,count,level,0,nil)
    elseif mode=="visit" then map:AddWalker(row.id,count,"来访",1,0,nil,level,0)
    elseif mode=="enemy" then map:AddDelayEnemy(row.id,count,level,0,x().g_emNpcRichLable.Normal,100,0)
    else error("未知招募方式") end
    return "已向游戏提交 "..count.." 名「"..row.label.."」的到场请求"
end
function mod:RecruitUI(ui,back,note)
    local rows={}
    local function home(msg) mod:RecruitUI(ui,back,msg) end
    for _,pair in ipairs({{"join","招募"}, {"visit","路人来访"}, {"enemy","敌人来袭"}, {"pet","添加灵宠"}, {"reincarnate","指定轮回者加入"}}) do
        local mode,label=pair[1],pair[2]
        rows[#rows+1]={label,function()
            ui.browse(label,mod:RecruitList(mode),function(r,q,p,list)
                if mode=="reincarnate" or mode=="pet" then
                    ui.pick("添加「"..r.label.."」？",{{"确定",function() home(mod:Recruit(ui.map,mode,r)) end},{"返回上级",list}})
                else
                    ui.input(r.label.." · 到场数量（1～100）",1,function(raw)
                        local count=integer(raw,1,100)
                        ui.input(label.." · 等级（0～12）",0,function(value) home(mod:Recruit(ui.map,mode,r,count,value)) end)
                    end)
                end
            end,home)
        end}
    end
    rows[#rows+1]={"返回上级",back}
    ui.pick("招募与来访"..(note and "\n"..note or ""),rows)
end
