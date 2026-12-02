local function addAction(thing, ...)
    return (GameMain.ACSAddAction or thing.AddBtnData)(thing, ...)
end

local function removeAction(thing, ...)
    return (GameMain.ACSRemoveAction or thing.RemoveBtnData)(thing, ...)
end

-- Touch controls for the public Elysium 1.1 runtime. Elysium owns cultivation,
-- medicine lists, shelf plans and the scheduled healing / artifact work.
local mod = GameMain:GetMod("MobileElysiumTouch")
local main, shelves, window, session, picking, mindSetting, revision
local medicine = {
    {"清心丹","qingxin","Dan_CalmDown","Item_Dan_CalmDown"},
    {"极乐丹","jile","Dan_Happiness","Item_Dan_Happiness"},
    {"灵石","lingshi","Dan_LingStone","Item_LingStone"},
    {"灵晶","lingjing","Dan_LingCrystal","Item_LingCrystal"},
    {"黄芽丹","huangya","Dan_PracticeSpeed","Item_Dan_PracticeSpeed"}
}
local function svc(name) return GameMain:GetMod(name,true) end
local function tell(message) world:ShowMsgBox(message,"极乐世界") end
local function esc(text)
    return tostring(text):gsub("&","&amp;"):gsub("<","&lt;"):gsub(">","&gt;")
end
local function flag(v) return v and "开" or "关" end
local function releaseMenu()
    local list=svc("Windows"):GetWindow("ModListWindow")
    if list and list.window and list.window.isShowing then list:Hide() end
end
local function current()
    local select=CS.XiaWorld.UILogicMode_Select.Instance
    return select and select.CurSelectThing
end
local function validNpc(n)
    return n and n.ThingType==g_emThingType.Npc and n.IsPlayerThing and n.IsValid and not n.IsDeath
end
local function eligible(n)
    return validNpc(n) and main:IsValidNpc(n)
end
local function setMind(on)
    main:SetEnableMindFromFu(on)
    mindSetting=main:GetEnableMindFromFu()
    return flag(mindSetting)
end
local function invertFu(n)
    if not validNpc(n) or not n.Equip then return "请先点选一名装备了符的本门弟子。" end
    local eq=n.Equip
    local pending, changed, total={},{},0
    for i=1,6 do
        local slot=CS.XiaWorld.g_emEquipType["Fu"..i]
        local item=eq:GetEquip(slot)
        if item then
            total=total+1
            local before=eq:CheackFuThingActive(100+i)
            pending[#pending+1]={slot=slot,index=100+i,item=item,before=before}
        end
    end
    if total==0 then return n:GetName().." 没有已装备的符。" end
    for _,r in ipairs(pending) do
        if r.before then eq:CloseItemthing(r.item,r.slot) end
    end
    for _,r in ipairs(pending) do
        if not r.before then eq:ActiveItemThing(r.item,r.slot) end
        if eq:CheackFuThingActive(r.index)~=r.before then changed[#changed+1]=r end
    end
    return n:GetName().." 换符完成，"..#changed.." / "..total.." 个符位改变了启用状态。"
end
local function findItem(name)
    return Map.Things:FindItem(nil,9999,name,0,false,nil,0,9999,nil,false)
end
local function feed(npc,key)
    local spec
    for _,m in ipairs(medicine) do if m[2]==key then spec=m;break end end
    if not spec or npc.PropertyMgr:FindModifier(spec[3]) then return end
    local queue=npc:CheckCommand("EatItem",true)
    if queue then
        for _,cmd in pairs(queue) do
            local item=cmd.item
            if item and item.def.Name==spec[4] then return end
        end
    end
    local item=findItem(spec[4])
    if not item then
        local store=Map.SpaceRing
        if store and store.CanUse then
            local withdrawn=store:TakeOut(spec[4],1,npc.Key,npc.Pos)
            if withdrawn and withdrawn.Count>0 then item=withdrawn[0] end
        end
    end
    if item then npc:AddCommandIfNotExist("EatItem",item) end
end
local function updateNpc(n, key)
    if not eligible(n) then return end
    local eat=main:GetEatList()
    local entry=eat[n.ID] or {moshi=0}
    if key=="moshi" then entry.moshi=((entry.moshi or 0)+1)%3 else entry[key]=not entry[key] end
    local active=false
    for k,v in pairs(entry) do if (k=="moshi" and v>0) or (k~="moshi" and v==true) then active=true end end
    eat[n.ID]=active and entry or nil
    local ids={}
    for id in pairs(eat) do ids[#ids+1]=id end
    main:SetEatList(eat)
    main:SetEatNpcList(ids)
end
local function shelfRun(plan,place)
    if not plan.shelftext or not plan.item then return "先指定置物台和摆放物。" end
    local count=0
    for _,shelf in pairs(Map.Things:FindBuildingForTag("ItemShelf") or {}) do
        if shelf:GetName()==plan.shelftext and shelf:CanWork() and shelf.Bag then
            local bag=shelf.Bag
            if place then
                if bag.m_lisItems.Count==0 and (not shelf.WaittingItem or shelf.WaittingItem=="")
                    and bag.m_lisGetingList.Count==0 and not shelf:CheckCommandSingle("BagCarryItem",false) then
                    local item=findItem(plan.item)
                    if item and item.FreeCount>0 and item.CanStack then
                        bag:AddBegItem(item,1,"PutCarry")
                        count=count+1
                    end
                end
            else
                for i=bag.m_lisItems.Count-1,0,-1 do
                    local item=bag.m_lisItems[i]
                    if item.def.Name==plan.item then
                        bag:DropItem(item)
                        if shelf.View then shelf.View:SendViewMessage("RemoveItem",nil) end
                        count=count+1
                    end
                end
            end
        end
    end
    return place and ("已向 "..count.." 座空台提交摆放指令。") or ("已从台上取下 "..count.." 份指定物品。")
end
local function getPlan(i)
    local list=shelves:GetPlan()
    list[i]=list[i] or {}
    return list[i]
end
local render
local function startPick(kind)
    local target=session.slot
    session=nil
    window:Hide()
    picking={kind=kind,slot=target}
    tell(kind=="shelf" and "关闭此提示后，点地图上要用于本方案的置物台。" or "关闭此提示后，点地图上的可堆叠摆放物。")
end
local function changePage(s,name) s.page=name; s.note=nil end
render=function()
    local s=session
    if not s or not window then return end
    revision=(revision or 0)+1
    s.actions={}
    local lines={}
    local function action(label,fn)
        local list=s.actions
        list[#list+1]=fn
        return "<a href='"..revision.."_"..#list.."'><font color='#176071'>"..esc(label).."</font></a>"
    end
    local function row(text) lines[#lines+1]=text end
    local function nav(label,page) return action(label,function() changePage(s,page) end) end
    if s.page=="main" then
        row(nav("弟子修炼 / 服药","people").."　　 "..nav("五套置物方案","shelf"))
        row(action("自动治疗灵伤："..flag(main:GetAutoTreatLing()),function() main:SetAutoTreatLing(not main:GetAutoTreatLing()) end))
        row(action("自动管理心境符："..flag(main:GetEnableMindFromFu()),function() setMind(not main:GetEnableMindFromFu()) end))
        local on=main:GetGuiZhen()
        row(action("法宝自动归阵："..flag(on),function()
            local enabled,r,p=main:GetGuiZhen(); main:SetGuiZhen(not enabled,r,p)
        end).."　　 "..nav("归阵及心境阈值","limits"))
        row(action("为选中的弟子换符",function() s.note=invertFu(s.npc or current()) end))
    elseif s.page=="limits" then
        local lo,hi=main:GetMindValue()
        local enabled,r,p=main:GetGuiZhen()
        local function adjust(title,value,step,limit,set)
            row(esc(title).." "..value.."　"..action("－"..step,function() set(math.max(limit,value-step)) end).."　"..action("＋"..step,function() set(value+step) end))
        end
        adjust("调心下限",lo,1,10,function(v) main:SetMindValue(math.min(v,hi-1),hi) end)
        adjust("修炼上限",hi,1,lo+1,function(v) main:SetMindValue(lo,math.min(v,500)) end)
        adjust("归阵品阶上限",r,1,0,function(v) main:SetGuiZhen(enabled,v,p) end)
        adjust("归阵威力上限",p,5,0,function(v) main:SetGuiZhen(enabled,r,v) end)
    elseif s.page=="people" then
        local people={}
        for _,n in pairs(Map.Things:GetPlayerActiveNpcs(g_emNpcRaceType.Wisdom) or {}) do
            if eligible(n) then people[#people+1]=n end
        end
        table.sort(people,function(a,b) return a.ID<b.ID end)
        local last=math.max(1,math.ceil(#people/4))
        s.listPage=math.min(last,s.listPage)
        if #people==0 then row("当前没有符合极乐世界修炼条件的内门弟子。") end
        for i=(s.listPage-1)*4+1,math.min(s.listPage*4,#people) do
            local n=people[i]
            row(action(n:GetName(),function() s.npc=n; changePage(s,"npc") end))
        end
        if last>1 then row(action("上一页",function() s.listPage=math.max(1,s.listPage-1) end).."　"..s.listPage.."/"..last.."　"..action("下一页",function() s.listPage=math.min(last,s.listPage+1) end)) end
    elseif s.page=="npc" then
        local n=s.npc
        if not eligible(n) then row("这名弟子已离开或不符合修炼条件。")
        else
            local v=main:GetEatList()[n.ID] or {}
            row(esc(n:GetName()).."　"..action("一键换符",function() s.note=invertFu(n) end))
            local buttons={}
            for i,m in ipairs(medicine) do
                if i<3 or n.Rank==g_emNpcRank.Disciple then
                    buttons[#buttons+1]=action(m[1].."："..flag(v[m[2]]),function() updateNpc(n,m[2]) end)
                end
            end
            for i=1,#buttons,2 do row(buttons[i].."　"..(buttons[i+1] or "")) end
            if n.Rank==g_emNpcRank.Disciple then
                row(action("仅修行时服用："..flag(v.xiulian),function() updateNpc(n,"xiulian") end))
                row(action("模式："..({"默认","修行调心","练功调心"})[(v.moshi or 0)+1],function() updateNpc(n,"moshi") end))
            end
        end
    elseif s.page=="shelf" then
        local plan=getPlan(s.slot)
        row(action("上一套",function() s.slot=(s.slot+3)%5+1 end).."　"..esc(plan.title or ("方案 "..s.slot)).."　"..action("下一套",function() s.slot=s.slot%5+1 end))
        row(action("点地图指定置物台",function() startPick("shelf") end).."　"..esc(plan.shelftext or "未设置"))
        row(action("点地图指定摆放物",function() startPick("item") end).."　"..esc(plan.itemtext or "未设置"))
        row(action("全部放置",function() s.note=shelfRun(plan,true) end).."　　 "..action("全部取下",function() s.note=shelfRun(plan,false) end))
        row("作用于全图同名材质的置物台。")
    end
    if s.page~="main" then row(nav("返回首页","main")) end
    if s.note then row(esc(s.note)) end
    window:SetTitle("极乐世界 · 触屏设置")
    window:SetHtml("<font size='19'>"..table.concat(lines,"<br>").."</font>")
end
local function size(w)
    local root=CS.FairyGUI.GRoot.inst
    local width,height=math.min(645,root.width-16),math.min(415,root.height-16)
    w:SetSize(width,height)
    local pane=w.window.contentPane
    if pane then
        pane:SetSize(width,height,true)
        if pane.m_frame then pane.m_frame:SetSize(width,height) end
        if pane.m_html then pane.m_html:SetSize(width-34,height-54); pane.m_html:SetXY(16,47) end
    end
    w.window:SetXY((root.width-width)/2,(root.height-height)/2)
end
local function show(page,npc,slot)
    releaseMenu()
    if not window then
        local simple=svc("SimpleWindow")
        local key="ACS_ElysiumTouch"
        local existing=simple:GetWindow(key)
        if existing and (not existing.window or existing.window.isDisposed) then
            if simple.tbWindow then simple.tbWindow[key]=nil end
            if simple.tbWindowClass then simple.tbWindowClass[key]=nil end
            existing=nil
        end
        window=existing or simple:CreateWindow(key)
        function window:OnShown() size(self); render() end
        function window:OnObjectEvent(kind,_,ctx)
            if kind~="onClickLink" or not session then return end
            local v,i=tostring(ctx.data):match("^(%d+)_(%d+)$")
            if tonumber(v)~=revision then return end
            local fn=session.actions[tonumber(i)]
            if not fn then return end
            local ok,err=pcall(fn)
            if not ok then tell("操作未能完成："..tostring(err)) end
            render()
        end
    end
    picking=nil
    session={page=page,npc=npc,slot=slot or 1,listPage=1}
    window:Show()
    render()
end
local function open(page,n,slot)
    local ok,err=pcall(show,page,n,slot)
    if not ok then tell("触屏设置未能打开："..tostring(err)) end
end
function mod:OpenFor(n) open(eligible(n) and "npc" or "main",n) end
local function selection(_,thing)
    if not picking then return end
    local p=picking
    if not thing or not thing.def then return end
    if p.kind=="shelf" and thing.def.Name~="Building_ItemShelf" then return end
    if p.kind=="item" and (thing.ThingType~=g_emThingType.Item or not thing.CanStack) then return end
    local plan=getPlan(p.slot)
    if p.kind=="shelf" then plan.shelftext=thing:GetName()
    else plan.item=thing.def.Name;plan.itemtext=thing:GetName() end
    picking=nil
    open("shelf",nil,p.slot)
end
local function npcSelected(_,n)
    if not main or not validNpc(n) then return end
    removeAction(n, "极乐设置")
    addAction(n, "极乐设置","res/Sprs/ui/icon_hand","GameMain:GetMod('MobileElysiumTouch'):OpenFor(bind)","修炼、服药、换符和门派设置。",nil)
end
local function attach()
    local windows=svc("Windows")
    if not windows or type(windows.GetWindow)~="function" then return false end
    local m=windows:GetWindow("MakeMeHappy_Window")
    local sh=windows and windows:GetWindow("MakeMeHappy_PutItemWindow")
    if not m or not sh or not m.GetEatList or not sh.GetPlan then return false end
    main,shelves=m,sh
    if m._acsTouchInstalled then return true end
    -- The original toggle redraws a hover-only label, even before its UI has
    -- been initialized. State belongs to Elysium and is visible in our panel.
    local explain=m.UpdateExplainText
    m.UpdateExplainText=function(self)
        if self:GetChild("explain") then explain(self) end
    end
    m.Show=function() open("main",current()) end
    sh.Show=function() open("shelf") end
    m.ChangeFu=function()
        local npc=current()
        releaseMenu()
        tell(invertFu(npc))
    end
    m.ToggleMindFromFu=function() releaseMenu(); tell("自动管理心境符："..setMind(not m:GetEnableMindFromFu())) end
    m.AddEatCommand=function(_,n,key) feed(n,key) end
    local valid=m.IsValidNpc
    m.IsValidNpc=function(self,n) return n~=nil and valid(self,n) end
    local collect=m.PutFaBaoToZhen
    m.PutFaBaoToZhen=function(self)
        if not self:GetGuiZhen() then return end
        local z=Map.Things:FindBuilding(nil,9999,"Zhen",0,false,false,0,9999,nil,nil,true)
        if z and z.Bag then collect(self) end
    end
    m._acsTouchInstalled=true
    return true
end
function mod:OnEnter()
    if attach() and mindSetting~=nil then setMind(mindSetting) end
    local ev=svc("_Event")
    ev:RegisterEvent(g_emEvent.SelectNpc,npcSelected,self)
    ev:RegisterEvent(g_emEvent.SelectBuilding,selection,self)
    ev:RegisterEvent(g_emEvent.SelectItem,selection,self)
end
function mod:OnRender()
    if not main and attach() and mindSetting~=nil then setMind(mindSetting) end
end
function mod:OnLeave()
    local ev=svc("_Event")
    for _,e in ipairs({g_emEvent.SelectNpc,g_emEvent.SelectBuilding,g_emEvent.SelectItem}) do ev:UnRegisterEvent(e,self) end
    window,session,picking,main,shelves,mindSetting=nil,nil,nil,nil,nil,nil
end
function mod:OnSave()
    if main then mindSetting=main:GetEnableMindFromFu() end
    return {mind=mindSetting}
end
function mod:OnLoad(data)
    mindSetting=not data or data.mind~=false
    if main then setMind(mindSetting) end
end
function mod:NeedSyncData() return true end
function mod:OnSyncSave() return self:OnSave() end
function mod:OnSyncLoad(v) self:OnLoad(v) end
