local mod=GameMain:GetMod("ACSAlchemyWorkshop")
local title="天工录"
local stars,history={},{}
local function x() return CS.XiaWorld end
local function num(v) return type(v)=="number" and v or Lib.ToNumber(v) end
local function each(list,fn)
    if list then for i=0,num(list.Count)-1 do fn(list[i]) end end
end
local function current(t,map)
    return t and t.IsValid and t.AtG and t.map==map
end
local function things(kind,fn)
    each(x().ThingMgr.Instance:GetThingList(x().g_emThingType[kind]),fn)
end
local function itemDef(id)
    return x().ThingMgr.Instance:GetDef(x().g_emThingType.Item,id,true)
end
local function readable(id)
    local def=itemDef(id)
    return def and def.ThingName or id
end
local function initials(name)
    local py=GameMain:GetMod("ACSMaterialPinyin",true)
    return py and py:Initials(name) or ""
end
local function sorted(rows)
    table.sort(rows,function(a,b)
        if (a.starred==true)~=(b.starred==true) then return a.starred==true end
        if a.label==b.label then return tostring(a.id)<tostring(b.id) end
        return a.label<b.label
    end)
    return rows
end
local function areaLabel(map,key)
    return string.format("(%d, %d)",key%num(map.Size),math.floor(key/num(map.Size)))
end
local function stove(b,map)
    return map and current(b,map) and b.Camp==x().Fight.g_emFightCamp.Player and b.BuildingState==x().g_emBuildingState.Working
        and b.def and b.def.Building and b.def.Building.ProduceKind==x().g_emProduceKind.RefiningDan and b.ProduceMachine
end
local function practitioner(n,map)
    return current(n,map) and n.IsPlayerThing and n.IsAlive and n.IsDisciple and n.PropertyMgr.Practice
end
local function eligible(n,map,f,def)
    local p=practitioner(n,map)
    if not p then return false end
    if num(f.Normal)<=0 and not (p.DanFormulas and p.DanFormulas:Contains(f.Name)) then return false end
    return num(n.PropertyMgr.SkillData:GetSkillLevel(x().g_emNpcSkillType.Medicine))>=num(f.Level)
       and num(n.LingV)>=200*math.max(1,num(def.Rate)-5)^3
end
function mod:Catalog()
    local result={}
    local iter=x().PracticeMgr.Instance.DanFormulaDefs:GetEnumerator()
    while iter:MoveNext() do
        local f=iter.Current.Value
        local def=itemDef(f.ItemName)
        if def and def.Item and def.Item.BeMade then
            local label=def.ThingName
            result[#result+1]={formula=f,def=def,iconDef=def,name=f.Name,id=f.Name.." "..f.ItemName.." "..initials(label),
                starred=stars[f.Name]==true,label=(stars[f.Name] and "★ " or "")..label.." · "..num(def.Rate).."品"}
        end
    end
    return sorted(result)
end
function mod:Costs(def)
    local made=def.Item.BeMade
    local amounts={}
    local plain=num(made.RealCostStuffCount)==0
    each(made.CostItems,function(c)
        if not c.name or c.name=="" or c.tag and c.tag~="" or num(c.quenching)>0
            or num(c.minlevel)>0 or num(c.maxlevel)<9999 then plain=false end
        if c.name and c.name~="" then amounts[c.name]=(amounts[c.name] or 0)+num(c.rcount) end
    end)
    return amounts,plain
end
local function available(id)
    local stock=x().World.Instance.Warehouse
    local data=stock:GetItemData(id)
    return math.max(0,num(stock:GetItemCount(id))-(data and math.max(0,num(data[1])) or 0))
end
function mod:Capacity(costs,requested)
    local count=requested
    for id,need in pairs(costs) do
        if need>0 then count=math.min(count,math.floor(available(id)/need)) end
    end
    return count
end
function mod:Queue(map,recipe,n,b,requested)
    assert(type(requested)=="number" and requested==math.floor(requested) and requested>=1 and requested<=999,"请输入 1 至 999 炉。")
    assert(x().World.Instance.map==map and stove(b,map),"丹炉已失效。")
    local f=x().PracticeMgr.Instance:GetDanFormulaDef(recipe)
    local def=f and itemDef(f.ItemName)
    assert(def and eligible(n,map,f,def),"弟子不在场，或丹方、岐黄等级、当前灵气未满足要求。")
    local costs,plain=self:Costs(def)
    assert(plain,"这张丹方有特殊选材条件，请用原版炼丹入口选择材料。")
    local limit=self:Capacity(costs,requested)
    local machine=b.ProduceMachine
    for i=1,limit do
        local before=num(machine:GetTaskCount())
        local data=x().BuildingProduce.BuildingProduceData()
        data.thingDef,data.name,data.Count,data.Maker,data.Param=def,def.ThingName,f.Count,n.ID,f.Name
        local ok,err=pcall(function() machine:AddProduce(data,-1) end)
        local appended=num(machine:GetTaskCount())==before+1 and machine:GetTask(before)==data
        if not ok or not appended then
            return i-1+(appended and 1 or 0),"队列更新中断，请检查丹炉生产队列。"..(ok and "" or tostring(err))
        end
    end
    return limit,limit<requested and ("材料不足，已跳过 "..(requested-limit).." 炉。") or ""
end
function mod:Locations(map,id)
    local areaNames,rows,totals={},{},{}
    each(x().AreaMgr.Instance:GetAreas("Storage"),function(area)
        if area.map==map then
            local name=area.Name
            each(area.m_lisGrids,function(g) areaNames[num(g)]=name end)
        end
    end)
    local function add(place,count)
        if count>0 then totals[place]=(totals[place] or 0)+count end
    end
    things("Item",function(t)
        if current(t,map) and t.def.Name==id and num(t.InWhoseBag)<=0 and num(t.EquipByWho)<=0 and num(t.InWhoseHand)<=0 then
            local key=num(t.Key)
            add((areaNames[key] or "地面").." "..areaLabel(map,key),num(t.Count))
        end
    end)
    things("Building",function(b)
        if current(b,map) and b.Bag then
            each(b.Bag.m_lisItems,function(t)
                if t.IsValid and t.def.Name==id and num(t.InWhoseBag)==num(b.ID) then
                    add(b:GetName().." "..areaLabel(map,num(b.Key)),num(t.Count))
                end
            end)
        end
    end)
    add("小乾坤界",num(map:GetSpaceRingItemCount(id)))
    local def=itemDef(id)
    for k,v in pairs(totals) do rows[#rows+1]={id=k,label=k.." ×"..v,iconDef=def} end
    return sorted(rows)
end
local function freshDay(day)
    for k in pairs(history) do if tonumber(k)<day-6 or tonumber(k)>day then history[k]=nil end end
end
function mod:Finished(maker,args)
    if not args or args[0]~=x().g_emProduceKind.RefiningDan then return end
    local day=num(x().World.Instance.DayCount)
    freshDay(day)
    local key=tostring(day)
    local row=history[key] or {runs=0,success=0,products={},time=0,samples=0}
    history[key]=row
    row.runs=row.runs+1
    if num(args[2])==1 then row.success=row.success+1 end
    each(args[1],function(t)
        if t and t.def then
            local id=t.def.Name
            row.products[id]=(row.products[id] or 0)+num(t.Count)
        end
    end)
    -- The native make-item event runs inside the active toil. Read its elapsed
    -- step time when exposed; keep unmeasured trials out of the time average.
    local ok,elapsed=pcall(function()
        local job=maker and maker.JobEngine and maker.JobEngine.CurJob
        local toil=job and job:GetCurToil()
        if not toil or not xlua or not xlua.access then return end
        return num(xlua.access(toil,"state").CurState.keeptime)
    end)
    if ok and elapsed and elapsed>0 then row.time=row.time+elapsed; row.samples=row.samples+1 end
end

local function pickObjects(ui,title,kind,valid,choose,back)
    local rows={}
    things(kind,function(t)
        if valid(t) then
            rows[#rows+1]={id=num(t.ID),label=t:GetName().." "..areaLabel(ui.map,num(t.Key)),object=t}
        end
    end)
    ui.browse(#rows==0 and (title.." · 暂无符合条件的对象") or title,sorted(rows),choose,back)
end
local function locations(ui,id,back)
    local rows=mod:Locations(ui.map,id)
    local function show()
        ui.browse(readable(id).." · 可用 "..available(id),rows,function(r,q,p,again)
            ui.pick(r.label,{{"返回库位",again or show}})
        end,back)
    end
    show()
end
local function recipe(ui,r,back,notice)
    local costs,plain=mod:Costs(r.def)
    local items={}
    for id,need in pairs(costs) do
        local label=readable(id)
        items[#items+1]={id=id,label=label.."　每炉 "..need.." / 可用 "..available(id)}
    end
    sorted(items)
    local function here() recipe(ui,r,back) end
    local rows={{"成品 · "..r.def.ThingName.." · 查看库位",
        function() locations(ui,r.formula.ItemName,here) end,iconDef=r.def}}
    if plain then
        rows[#rows+1]={"批量炼制 · 按库存最多 "..mod:Capacity(costs,999).." 炉",function()
            pickObjects(ui,"选择懂此丹方且当前灵气足够的弟子","Npc",
                function(n) return eligible(n,ui.map,r.formula,r.def) end,function(m,q1,p1,whoList)
                pickObjects(ui,"选择丹炉","Building",function(b) return stove(b,ui.map) end,function(place)
                    ui.input("输入炼制炉数（1～999，缺料自动跳过）",1,function(raw)
                        local done,msg=mod:Queue(ui.map,r.name,m.object,place.object,tonumber(raw))
                        recipe(ui,r,back,"已排 "..done.." 炉。"..msg)
                    end)
                end,whoList or here)
            end,here)
        end}
    end
    rows[#rows+1]={stars[r.name] and "移出收藏" or "收藏此丹方",function()
        stars[r.name]=not stars[r.name] or nil
        here()
    end}
    for _,it in ipairs(items) do
        local id=it.id
        rows[#rows+1]={it.label,function() locations(ui,id,here) end,iconDef=itemDef(id)}
    end
    rows[#rows+1]={"返回丹方清单",back}
    ui.pick(r.def.ThingName.." · "..num(r.def.Rate).."品"..(plain and "" or " · 特殊选材请用原版")
        ..(notice and ("\n"..notice) or ""),rows)
end
local function catalog(ui,home)
    local function filter(predicate,parent)
        local function show(query,page)
            local rows={}
            for _,r in ipairs(mod:Catalog()) do if predicate(r) then rows[#rows+1]=r end end
            ui.browse("丹方 · "..#rows.." 张",rows,function(r,q,p) recipe(ui,r,function() show(q,p) end) end,
                parent or function() catalog(ui,home) end,query,page)
        end
        show()
    end
    local function all() filter(function() return true end) end
    local function byRate()
        local rates={}
        for _,r in ipairs(mod:Catalog()) do rates[num(r.def.Rate)]=true end
        local keys,rows={},{}
        for k in pairs(rates) do keys[#keys+1]=k end
        table.sort(keys)
        for _,k in ipairs(keys) do
            local rate=k
            rows[#rows+1]={rate.."品",function() filter(function(r) return num(r.def.Rate)==rate end,byRate) end}
        end
        rows[#rows+1]={"返回丹方分类",function() catalog(ui,home) end}
        ui.pick("按成品品阶筛选",rows)
    end
    ui.pick("丹方清单",{{"全部丹方",all},{"收藏丹方",function() filter(function(r) return stars[r.name] end) end},
        {"按品阶筛选",byRate},{"通用丹方",function() filter(function(r) return num(r.formula.Normal)>0 end) end},
        {"需学习的丹方",function() filter(function(r) return num(r.formula.Normal)<=0 end) end},{"返回天工录",home}})
end
local function statistics(ui,home)
    freshDay(num(x().World.Instance.DayCount))
    local runs,good,time,samples=0,0,0,0
    local products={}
    for _,s in pairs(history) do
        runs,good,time,samples=runs+s.runs,good+s.success,time+s.time,samples+s.samples
        for id,count in pairs(s.products) do products[id]=(products[id] or 0)+count end
    end
    local rows={}
    for id,count in pairs(products) do
        rows[#rows+1]={id=id,label=readable(id).." ×"..count,iconDef=itemDef(id)}
    end
    local title="近七个游戏日 · "..runs.." 炉"
    if runs>0 then title=title..string.format(" · 成功 %.1f%%",good*100/runs) end
    if runs==0 then title=title.." · 暂无已完成的炼丹记录" end
    title=title..(samples>0 and string.format("\n平均炼制工时 %.1f 游戏秒（%d 炉有记录）",time/samples,samples) or "\n暂无工时样本")
    ui.browse(title,sorted(rows),function(r,q,p,list)
        locations(ui,r.id,list or function() statistics(ui,home) end)
    end,home)
end
function mod:Open()
    local connector=GameMain:GetMod("ACSMobileShortcutMenu",true)
    local returnToMenu=connector and connector.CaptureReturn and connector:CaptureReturn()
    local editor=GameMain:GetMod("ACSModifierTouch")
    local base=editor:Session(nil)
    local list=GameMain:GetMod("ACSAlchemyList",true)
    local function back()
        if list then list:Close() end
        editor:CloseSession()
        if returnToMenu then returnToMenu() end
    end
    local ui=list and list:Session(base,back) or base
    local function home()
        local function materials()
            local unique,rows={},{}
            for _,r in ipairs(self:Catalog()) do
                for id in pairs(self:Costs(r.def)) do
                    if not unique[id] then
                        unique[id]=true
                        local label=readable(id)
                        rows[#rows+1]={id=id.." "..initials(label),label=label,material=id,iconDef=itemDef(id)}
                    end
                end
            end
            ui.browse("丹方材料 · 可搜索名称、拼音首字母或编号",sorted(rows),function(r,q,p,list)
                locations(ui,r.material,list or materials)
            end,home)
        end
        ui.pick(title,{{"丹方与批量炼制",function() catalog(ui,home) end},{"材料速查",materials},
            {"近七日产出",function() statistics(ui,home) end},{"返回上级",back}})
    end
    home()
end
function mod:OpenAtStove(building)
    if stove(building,x().World.Instance.map) then self:Open() end
end
local function selectStove(_,building)
    if stove(building,x().World.Instance.map) then
        GameMain.ACSAddAction(building,title,"res/Sprs/ui/icon_hand",
            "GameMain:GetMod('ACSAlchemyWorkshop'):OpenAtStove(bind)",
            "查看丹方、材料库位和炼丹产出，安排批量炼制。")
    elseif building and building.IsValid then
        GameMain.ACSRemoveAction(building,title)
    end
end
function mod:OnEnter()
    local adapter=GameMain:GetMod("Jai_HotkeyAdapter",true)
    if adapter and adapter.register then adapter:register(title,"炼制与材料",function() self:Open() end) end
    local events=GameMain:GetMod("_Event",true)
    if events and g_emEvent then
        events:RegisterEvent(g_emEvent.MakeItemFinish,self.Finished,self)
        events:RegisterEvent(g_emEvent.SelectBuilding,selectStove,self)
    end
end
function mod:OnLeave()
    local events=GameMain:GetMod("_Event",true)
    if events and g_emEvent then
        events:UnRegisterEvent(g_emEvent.SelectBuilding,self)
        events:UnRegisterEvent(g_emEvent.MakeItemFinish,self)
    end
    stars,history={},{}
end
function mod:OnSave() return {favorites=stars,days=history} end
function mod:OnLoad(save)
    stars=type(save)=="table" and save.favorites or {}
    history=type(save)=="table" and save.days or {}
end
