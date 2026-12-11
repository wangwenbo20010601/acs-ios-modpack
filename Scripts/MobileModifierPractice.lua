local mod=GameMain:GetMod("ACSModifierPractice")
local wanted,originals=nil,{}
local rollClass,summaryClass,active,nextCheck=nil,nil,false,0
local control,summary,quickClose
local quickSettle,accelerated=true,nil
local resultSpeed,resultLimit=16,12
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
local function resultWindow()
    local cls=CS and CS.Wnd_BodyRollShow
    if cls and cls.HasInstance~=false then
        if summaryClass~=cls then
            if xlua and xlua.private_accessible then pcall(xlua.private_accessible,cls) end
            summaryClass=cls
        end
        return cls.Instance
    end
end
local function currentRound()
    local w=window()
    if not w or not w.isShowing then return end
    local n,q=w.npc,w.QData
    local practice=q and data():Current(mapNow(),n) and body(n)
    if not practice then return end
    if w.justData==false then
        if practice:GetDoingQuenching(q.part)~=q then return end
    elseif w.justData==true then
        local results=resultWindow()
        if not results or not results.isShowing or results.me~=n or results.part~=q.part then return end
    else return end
    local seeds,count=q.seeds,q.seeds and num(q.seeds.Count)
    if not count or count<1 or not w.Labels or num(w.Labels.Count)<1 then return end
    return {w=w,q=q,n=n,cards=w.Labels,seeds=seeds,seed=num(seeds[0]),count=count}
end
function mod:Round()
    return assert(currentRound(),"当前没有可刷新的淬体候选")
end
local function sameRound(r)
    local v=mod:Round()
    assert(v.w==r.w and v.q==r.q and v.seed==r.seed and v.count==r.count and v.cards==r.cards,"本轮已更新，请重新打开")
end
function mod:Refresh(r)
    sameRound(r)
    assert(type(r.w.ShowData)=="function","此版本没有开放原生选卡刷新")
    local nextSeed=(r.seed+1000000000+104729)%1999999999-1000000000
    r.seeds[0]=nextSeed
    local ok,err=pcall(function()
        r.w:ShowData()
        -- A one-card or filtered draw can settle synchronously in ShowData.
        if num(r.seeds.Count)<r.count then return end
        assert(r.w.QData==r.q and r.w.Labels~=r.cards and num(r.seeds.Count)==r.count and num(r.seeds[0])==nextSeed,"游戏没有重建本轮候选")
    end)
    if not ok then
        if r.w.QData==r.q and num(r.seeds.Count)==r.count and num(r.seeds[0])==nextSeed then
            r.seeds[0]=r.seed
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
local function dispose(b)
    if b then pcall(function() if b.parent then b:RemoveFromParent() end;b:Dispose() end) end
end
local function releaseResultSpeed()
    local saved=accelerated
    accelerated=nil
    if saved then pcall(function()
        if saved.clock.timeScale==resultSpeed then saved.clock.timeScale=1 end
    end) end
end
local function clearSummary()
    releaseResultSpeed()
    if not summary then return end
    local old=summary
    summary=nil
    pcall(function()
        if old.grip and old.window.dragArea==old.grip then old.window.dragArea=old.dragArea end
    end)
    dispose(old.grip);dispose(old.button)
end
local function detach()
    if control then dispose(control.button);control=nil end
    clearSummary()
end
local function child(pane,name)
    local found=pane:GetChild(name)
    if found then return found end
    local ok,value=pcall(function() return pane["m_"..name] end)
    if ok then return value end
end

local function nativeButton(name,label,tip)
    local gui=CS.FairyGUI
    local b=gui.UIPackage.CreateObject("InGame","WndBnt3").asButton
    b.name,b.title,b.tooltips=name,label,tip
    local field=b:GetTextField()
    if field then
        field.singleLine,field.autoSize=true,gui.AutoSizeType.Shrink
        field.align,field.verticalAlign=gui.AlignType.Center,gui.VertAlignType.Middle
        local format=field.textFormat
        format.size=16
        field.textFormat=format
    end
    return b
end

local function placeButton(pane,b,x0,y0,width,height)
    width,height=math.max(1,math.min(width,pane.width-8)),math.max(1,math.min(height,pane.height-8))
    x0,y0=math.max(4,math.min(x0,pane.width-width-4)),math.max(4,math.min(y0,pane.height-height-4))
    if b.width~=width or b.height~=height then b:SetSize(width,height) end
    if b.x~=x0 or b.y~=y0 then b:SetXY(x0,y0) end
end

local function attachRefresh()
    local r=currentRound()
    local pane=r and type(r.w.ShowData)=="function" and r.w.contentPane
    if control and (not pane or control.pane~=pane or control.window~=r.w or control.button.parent~=pane) then
        dispose(control.button);control=nil
    end
    if not pane then return end
    if not control then
        local b=nativeButton("ACSModifierLabelTools","刷新本轮","在当前页重抽候选词条")
        local current={pane=pane,window=r.w,button=b}
        b.onClick:Add(function()
            if control~=current or current.window.isTop==false then return end
            local ok,why=pcall(function()
                local latest=currentRound()
                if latest and latest.w==current.window and latest.w.contentPane==pane then mod:Refresh(latest) end
            end)
            if not ok then print("[淬体刷新] "..tostring(why)) end
            b.title=ok and "刷新本轮" or "刷新失败 · 重试"
        end)
        pane:AddChild(b)
        control=current
    end
    local height=36
    local cards=child(pane,"n71")
    local y=pane.height-height-8
    if cards and cards.y and cards.height then
        -- Use the free band above the native list if its lower edge reaches the footer.
        if cards.y+cards.height+5>y then y=cards.y-height-5 end
    end
    placeButton(pane,control.button,12,y,142,height)
end

local function closeRequested(v)
    if v.closeAfter~=nil then return v.closeAfter end
    return quickClose==true
end

local function summaryIdentity(w)
    local ok,npc,part=pcall(function() return w.me,w.part end)
    if ok then return npc,part end
end

local function resultClock(s)
    local ok,clock,now=pcall(function()
        local w=s.window
        if not (active and w.isShowing and w.isTop==true and w.pause==true and w.contentPane==s.pane) then return end
        if not s.npc or s.npc~=w.me or type(s.part)~="string" or s.part~=w.part then return end
        local finish=child(s.pane,"n86")
        if not finish or finish.enabled~=false or x().MainManager.Instance.Runing~=false then return end
        local time=CS.UnityEngine.Time
        if time and type(time.realtimeSinceStartup)=="number" then return time,time.realtimeSinceStartup end
    end)
    if ok then return clock,now end
end

local function paceResult(s)
    local clock,now=resultClock(s)
    local wantedSpeed=clock and not s.speedOverridden and (quickSettle or s.fast)
    if accelerated then
        if accelerated.owner==s and accelerated.clock==clock and clock.timeScale~=resultSpeed then
            s.speedOverridden=true
            wantedSpeed=false
        end
        if accelerated.owner==s and wantedSpeed and accelerated.clock==clock and now<s.fastUntil then return end
        releaseResultSpeed()
    end
    if not wantedSpeed or clock.timeScale~=1 then return end
    s.fastUntil=s.fastUntil or now+resultLimit
    if now>=s.fastUntil then return end
    -- The game's own paused result coroutine owns awards. Shorten only its
    -- scaled waits while this result is topmost; never terminate the coroutine.
    accelerated={owner=s,clock=clock}
    clock.timeScale=resultSpeed
end

local function updateResultSpeed(s)
    local ok=pcall(paceResult,s)
    if not ok then
        s.speedOverridden=true
        releaseResultSpeed()
    end
end

local function updateSummary()
    local w=resultWindow()
    local pane=w and w.isShowing and w.contentPane
    local npc,part
    if pane then npc,part=summaryIdentity(w) end
    if summary and (not pane or summary.pane~=pane or summary.window~=w
        or summary.npc~=npc or summary.part~=part or summary.button.parent~=pane) then clearSummary() end
    if not pane then return end
    local nativeClose=child(pane,"n86")
    local ready=nativeClose and nativeClose.enabled==true
    if not summary then
        local button=nativeButton("ACSQuenchCloseResult","结算后关闭","先完成原版淬体结算")
        local grip=nativeButton("ACSQuenchDragResult","拖动","按住拖动结算窗口")
        local current={window=w,pane=pane,button=button,grip=grip,dragArea=w.dragArea,npc=npc,part=part}
        button.onClick:Add(function()
            if summary~=current or not w.isShowing or w.isTop==false then return end
            local actor,bodyPart=summaryIdentity(w)
            if current.npc~=actor or current.part~=bodyPart then return end
            local finish=child(pane,"n86")
            if finish and finish.enabled==false and not quickSettle and not current.fast
                and not current.speedOverridden and not closeRequested(current) and resultClock(current) then
                current.fast=true
            else
                current.closeAfter=(finish and finish.enabled==true) or not closeRequested(current)
            end
            local ok,why=pcall(updateSummary)
            if not ok then releaseResultSpeed();print("[淬体结算] "..tostring(why)) end
        end)
        pane:AddChild(button)
        pane:AddChild(grip)
        summary=current
        w.dragArea=grip
    end
    local requested=closeRequested(summary)
    if ready then summary.fastUntil,summary.speedOverridden,summary.fast=nil,nil,nil end
    updateResultSpeed(summary)
    local canPrompt=not quickSettle and not summary.fast and not summary.speedOverridden and resultClock(summary)
    summary.button.title=ready and "快速关闭"
        or (requested and "等待结算 · 取消" or (canPrompt and "快速结算" or "结算后关闭"))
    local width,height=146,38
    local x0,y0=12,pane.height-height-8
    if nativeClose and nativeClose.x and nativeClose.y then
        y0=nativeClose.y
        if nativeClose.x>=width+14 then x0=nativeClose.x-width-8
        elseif nativeClose.x+nativeClose.width+width+14<=pane.width then x0=nativeClose.x+nativeClose.width+8
        else y0=nativeClose.y-height-6 end
    end
    placeButton(pane,summary.button,x0,y0,width,height)
    placeButton(pane,summary.grip,12,8,90,32)
    -- The stock coroutine can already have removed a paid batch from native
    -- history. Wait for its original close control and the topmost window.
    if requested and ready and w.isTop~=false then
        if type(w.HideImmediately)=="function" then w:HideImmediately() else w:Hide() end
        clearSummary()
    end
end
function mod:OnRender()
    if not active or not (CS and CS.FairyGUI and CS.FairyGUI.UIPackage) then
        releaseResultSpeed()
        return
    end
    if accelerated then updateResultSpeed(accelerated.owner) end
    local clock=CS.UnityEngine and CS.UnityEngine.Time
    local now=clock and clock.realtimeSinceStartup
    if type(now)=="number" then
        if now<nextCheck and now>=nextCheck-0.5 then return end
        nextCheck=now+0.5
    end
    pcall(attachRefresh)
    local ok=pcall(updateSummary)
    if not ok then releaseResultSpeed() end
end
function mod:OnSave() return {candidateCount=wanted,quickClose=quickClose==true,quickSettle=quickSettle} end
function mod:OnLoad(save)
    restore();detach()
    quickClose=type(save)=="table" and save.quickClose==true
    quickSettle=type(save)~="table" or save.quickSettle~=false
    wanted=type(save)=="table" and tonumber(save.candidateCount) or nil
    if wanted and (wanted~=math.floor(wanted) or wanted<2 or wanted>32) then wanted=nil end
end
function mod:OnEnter()
    active=true;nextCheck=0
    if wanted then local ok,err=pcall(self.SetCount,self,wanted);if not ok then message(err) end end
end
function mod:OnLeave() active=false;restore();detach();wanted,quickClose,quickSettle=nil,false,true end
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
            end},{"淬体快速结算 · "..(quickSettle and "已开" or "已关"),function()
                quickSettle=not quickSettle
                if not quickSettle then
                    if summary then summary.fast=false end
                    releaseResultSpeed()
                end
                home()
            end},{"结算后自动关闭 · "..(quickClose and "已开" or "已关"),function() quickClose=not quickClose;home() end},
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
