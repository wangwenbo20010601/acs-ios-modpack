local create=GameMain:GetMod("ACSModifierCreate")
local form,render
local function menu() return GameMain:GetMod("ACSMobileScrollMenu") end
local function x() return CS.XiaWorld end
local function num(v)
    if v~=nil then return type(v)=="number" and v or Lib.ToNumber(v) end
end
local categories={{"gong","功法书"},{"book","指定秘籍"},{"spell","成品符箓"},{"artifact","炼成法宝"},{"relic","已激活的秘宝"}}
local shell={gong="Item_Sys_Gong",book="Item_Esoterica",spell="Item_Spell",artifact="FightFaBao",relic="FightFaBao"}
local skip={_Base=true,Gong_LOST=true,Esoterica_SYS_LOST=true,Spell_SYSLOST=true}
local function relicTemplate(def)
    local f=def and def.Item and def.Item.Fabao
    return f and f.SpecialAbility and num(f.SpecialAbility.Count)>0
end
local function weaponTemplate(def)
    return def and (def.Parent=="WeaponBase" or (def.Parent or ""):match("^Item_Weapon")) and def.Item and def.Item.Equip
end
function create:List(kind)
    local engine=x()
    local rows,seen={},{}
    local function add(id,def)
        if not def or not id or skip[id] or seen[id] then return end
        local name
        if kind=="artifact" or kind=="relic" then name=def.ThingName else name=def.DisplayName end
        if not name or name=="" then return end
        seen[id]=true
        rows[#rows+1]={id=id,label=name}
    end
    if kind=="gong" then
        local mgr=engine.PracticeMgr.Instance
        local names=mgr:GetAllGongName()
        for i=0,num(names.Count)-1 do add(names[i],mgr:GetGongDef(names[i])) end
    elseif kind=="book" then
        for id,def in pairs(engine.EsotericaMgr.m_mapSysEsoterica) do add(id,def) end
    elseif kind=="spell" then
        for id,def in pairs(engine.PracticeMgr.Instance.m_mapSpellDefs) do add(id,def) end
    elseif kind=="artifact" or kind=="relic" then
        local ok,defs=engine.ThingMgr.Instance.m_mapThingDefs:TryGetValue(2)
        assert(ok and defs,"无法读取当前游戏的物品定义。")
        for id,def in pairs(defs) do
            if (kind=="relic" and relicTemplate(def)) or (kind=="artifact" and weaponTemplate(def) and not relicTemplate(def)) then
                add(id,def)
            end
        end
    end
    table.sort(rows,function(a,b)
        if a.label==b.label then return a.id<b.id end
        return a.label<b.label
    end)
    return rows
end
local function clearTile(map,key)
    local current=x().World.Instance
    return map and current and current.map==map and key and key>0 and key%1==0 and map:KeyVaild(key)
        and not map:IsInDark(key,true) and not map.Things:GetItemAtGrid(key) and map:GirdCanDrop(key,1,nil,false,nil)
end
local function readOptions(kind,value)
    local high,default=12,9
    if kind=="spell" then high,default=100,100 end
    value=tonumber(value or default)
    assert(value and value==math.floor(value) and value>=1 and value<=high,"请输入 1 至 "..high.." 的整数。")
    return value
end
local function source(kind,id)
    assert(shell[kind] and type(id)=="string" and id~="" and not skip[id],"请选择有效的物品来源。")
    local engine=x()
    local d
    if kind=="gong" then d=engine.PracticeMgr.Instance:GetGongDef(id)
    elseif kind=="book" then d=engine.EsotericaMgr.Instance:GetEsotericaDef(id,false)
    elseif kind=="spell" then d=engine.PracticeMgr.Instance:GetSpellDef(id)
    else
        d=engine.ThingMgr.Instance:GetDef(engine.g_emThingType.Item,id,false)
        assert(kind=="relic" and relicTemplate(d) or kind=="artifact" and weaponTemplate(d) and not relicTemplate(d),"该来源不能制作所选类型。")
    end
    assert(d and d.Name==id,"当前版本没有这项定义。")
    return d
end
local function verify(t,kind,d,v)
    if kind=="gong" then return t.GongName==d.Name end
    if kind=="book" then return t.EsotericaID==d.Name end
    if kind=="spell" then
        local properties=d.Effects and num(d.Effects.Count) or 0
        local skills=d.SkillEffects and num(d.SkillEffects.Count) or 0
        local expected=properties+skills+(d.BaseFive and d.BaseFive~="" and 1 or 0)
        local actual=t.EquptData and num(t.EquptData.Count) or 0
        if t.m_spell~=d.Name or math.abs(num(t.Quality)-v/100)>=0.0001 or actual<expected then return false end
        for i=0,properties-1 do
            if t.EquptData[actual-expected+i].name~=d.Effects[i].Name then return false end
        end
        return true
    end
    local f=t.Fabao
    if not f or f.Oitem~=d.Name or t.IsFabaoEmbryo or num(t.Rate)~=v then return false end
    if kind=="artifact" then return true end
    local actual,expect=f.AbilityDatas,d.Item.Fabao.SpecialAbility
    if not t.IsMiBao or not actual or num(actual.Count)<num(expect.Count) then return false end
    local start=num(actual.Count)-num(expect.Count)
    for i=0,num(expect.Count)-1 do
        if actual[start+i]~=expect[i] then return false end
    end
    return true
end
function create:Place(map,key,kind,id,value)
    key=num(key)
    assert(clearTile(map,key),"请选择当前地图上一格可见、可放物品的空地。")
    local d=source(kind,id)
    local v=readOptions(kind,value)
    local engine=x()
    local mgr=engine.ThingMgr.Instance
    local target=shell[kind]
    local base=mgr:GetDef(engine.g_emThingType.Item,target,false)
    assert(base and base.Name==target,"当前版本没有成品模板。")
    -- Native AddThing hands out mid before incrementing it. The checkpoint also
    -- identifies a staged object if an engine factory throws before returning.
    local first=num(mgr.mid)
    assert(first and first>0 and not mgr:FindThingByID(first),"游戏物品编号尚未就绪。")
    local t
    local good,reason=pcall(function()
        if kind=="spell" then
            t=engine.PracticeMgr.Instance:RandomSpellItem("Item_SpellPaper",id,v/100,-1,0,false,0)
        elseif kind=="book" then
            t=mgr:AddSysEsotericaItem(0,id,map)
        else
            -- Zero is the engine's unplaced object sentinel.
            t=mgr:AddItemThing(0,target,map,1,false)
        end
        assert(t and t.map==map and t.def==base and num(t.ID)==first,"未取得游戏新生成的物品。")
        if kind=="gong" then t:InitGong(id)
        elseif kind=="artifact" or kind=="relic" then
            -- Mirrors ActiveFabaoEmbryo's already-awakened result. true imports the
            -- template abilities into FightFaBao, without spawning a second object.
            t:InitFabao(v,d,nil,d.ThingName,engine.g_emItemLable.FightFabao,1,nil,d.ElementKind,kind=="relic",false,-1)
            t:SetCamp(engine.Fight.g_emFightCamp.Player)
            t.Fabao.OName=d.ThingName
            t:SetName(kind=="artifact" and (d.ThingName.."法宝") or d.ThingName)
            if d.Desc then t:SetDesc(d.Desc) end
            if d.ModPath and d.ModPath~="" then t:SetMod(d.ModPath) end
        end
        assert(verify(t,kind,d,v),"游戏返回的物品内容与所选条目不符。")
        assert(clearTile(map,key),"落点已被占用，请另选一格。")
        t:SetPostion(key,false,true,true,true)
        assert(t.IsValid and t.AtG and t.map==map and num(t.Key)==key and num(t.Count)==1
            and map.Things:GetItemAtGrid(key)==t,"未能确认成品已落在所选格。")
    end)
    if not good then
        local candidate=mgr:FindThingByID(first)
        if candidate and candidate.map==map and candidate.def==base and (candidate==t or (not t and not candidate.AtG)) then
            local removed=pcall(mgr.RemoveThing,mgr,candidate,true,false)
            assert(removed and not candidate.IsValid,"生成中断，游戏未确认已撤销该物品，请检查落点。")
        end
        error(reason,0)
    end
    return t
end
local function active(s)
    local current=x().World.Instance
    return current and current.map==s.map and s.active()
end
local function ownsPicker(task)
    return task.native and task.logic.pLogicMode==task.native and task.mode.tbInfo==task.request
end
local function clearPending()
    local task=create.pending
    create.pending=nil
    if task and ownsPicker(task) then
        pcall(function()
            local engine=x()
            engine.UILogicMgr.Instance:ChangeMode(engine.g_emUILogicMode.Select,nil,false)
        end)
    end
end
local function startPicker(task)
    local logic=GameMain:GetMod("_LogicMode",true)
    local mode=logic and logic:GetMode("TableCtrl")
    if not mode or logic.pLogicMode then return false end
    task.logic,task.mode=logic,mode
    local function available(map,key)
        return create.pending==task and ownsPicker(task) and not task.key and active(task.session)
            and menu():IsOpen(task.session) and map==task.session.map and clearTile(map,key)
    end
    task.request={Self=task,KC="Walkable|InLight",HeadMsg="点一格可见空地放置「"..task.label.."」，点返回取消",
        Check=function(_,map,k) return available(map,num(k)) end,
        Apply=function(_,map,k)
            local key=num(k)
            if available(map,key) then task.key=key end
        end}
    local ok,why=pcall(world.EnterUILuaMode,world,"TableCtrl",task.request)
    task.native=logic.pLogicMode
    if not ok then print("[ACSModifierCreate] "..tostring(why)) end
    return ok and ownsPicker(task)
end
local function remember(s,q,y)
    if q==nil then q,y=menu():Position(s) end
    if q~=nil then s.positions[s.kind]={query=q,offset=y or 0} end
end

local function closeForm(s,returnToModifier)
    if form~=s then return end
    form=nil
    clearPending()
    menu():Close(s)
    if returnToModifier then s.back() else s.close() end
end

local function arm(s,row,q,y)
    remember(s,q,y)
    clearPending()
    s.selected,s.note=row,nil
    create.pending={session=s,kind=s.kind,id=row.id,label=row.label,value=s.values[s.kind]}
    render(s)
end

local function setQuality(s,value,q,y)
    remember(s,q,y)
    s.values[s.kind]=value
    local task=create.pending
    if task and task.session==s then task.value=value end
    s.note=nil
    render(s)
end

render=function(s)
    if form~=s or not active(s) then return end
    local view={}
    s.view=view
    local function current() return form==s and s.view==view and active(s) end
    local function ready()
        return current() and not (create.pending and create.pending.key)
    end
    local kind=s.kind
    if not s.catalog[kind] then
        local ok,rows=pcall(create.List,create,kind)
        if ok then s.catalog[kind]=rows else s.note=tostring(rows):gsub("^.-:%d+:%s*","") end
    end
    local cursor=s.positions[kind] or {}
    local quality=s.values[kind]
    local controls={}
    local selected=s.selected
    local task=create.pending
    if task and task.session==s then
        controls[1]={label="取消放置",run=function(q,y)
            if not ready() then return end
            remember(s,q,y)
            clearPending()
            s.note="已取消放置"
            render(s)
        end}
    elseif selected then
        controls[1]={label="再次放置",run=function(q,y) if ready() then arm(s,selected,q,y) end end}
    end
    local detail
    local steps
    if quality then
        local isSpell=kind=="spell"
        local limit=isSpell and 100 or 12
        detail=isSpell and ("符箓品质 "..quality.."%") or ("成品品阶 "..quality)
        controls[#controls+1]={label=isSpell and "输入品质" or "输入品阶",run=function(q,y)
            if not ready() then return end
            local title=isSpell and "符箓品质（1～100%）" or "成品品阶（1～12）"
            CS.Wnd_Message.Show(tostring(quality),2,function(text)
                if not ready() or text==nil then return end
                local ok,value=pcall(readOptions,kind,text)
                if ok then setQuality(s,value,q,y)
                else
                    remember(s,q,y)
                    s.note=tostring(value):gsub("^.-:%d+:%s*","")
                    render(s)
                end
            end,true,title,1,0,"")
        end}
        local amounts=isSpell and {-10,-1,1,10} or {-1,1}
        steps={}
        for i,step in ipairs(amounts) do
            steps[i]={label=string.format("%+d",step),
                enabled=step<0 and quality>1 or step>0 and quality<limit,
                run=function(q,y)
                    if ready() then setQuality(s,math.max(1,math.min(limit,quality+step)),q,y) end
                end}
        end
    end
    local groups=#controls>0 and {controls} or {}
    if steps then groups[#groups+1]=steps end
    if task and task.session==s then
        detail="点地图空地放置"..(detail and " · "..detail or "")
    end
    local picker
    if s.categoriesOpen then
        local rows={}
        for i,cat in ipairs(categories) do rows[i]={id=cat[1],label=cat[2],selected=cat[1]==kind} end
        picker={title="特殊物品分类",rows=rows,searchable=false,
            choose=function(row)
                if not ready() or not s.categoriesOpen then return end
                remember(s)
                s.categoriesOpen=false
                if kind~=row.id then
                    clearPending()
                    s.kind,s.selected,s.note=row.id,nil,nil
                end
                render(s)
            end,
            close=function()
                if not current() then return end
                remember(s)
                s.categoriesOpen=false
                render(s)
            end}
    end
    local title
    for _,cat in ipairs(categories) do if cat[1]==kind then title=cat[2];break end end
    local shown,why=menu():Show(s,{title="制作特殊物品",dock=true,pause=false,searchable=true,rows=s.catalog[kind] or {},
        query=cursor.query,offset=cursor.offset,searchPrompt="搜索名称或编号",picker=picker,
        actions={{label="分类 · "..title,run=function(q,y)
            if not ready() then return end
            remember(s,q,y)
            if not s.categoriesOpen and create.pending then clearPending() end
            s.categoriesOpen=not s.categoriesOpen
            render(s)
        end}},
        notice=s.note,
        footer={title=selected and selected.label or "点选条目，再点地图空地",detail=detail,groups=groups},
        active=current,
        choose=function(row,q,y) if ready() and not s.categoriesOpen then arm(s,row,q,y) end end,
        back=function() if current() then closeForm(s,true) end end,
        close=function() if current() then closeForm(s,false) end end})
    if not shown then
        closeForm(s,false)
        world:ShowMsgBox(why or "无法打开制作特殊物品", "修改器")
    end
end

function create:OnRender()
    if form and (not active(form) or not menu():IsOpen(form)) then closeForm(form,false);return end
    local task=self.pending
    if not task then return end
    local s=task.session
    if not task.native then
        -- Let modal layers and popups finish closing before the map takes input.
        local root=CS.FairyGUI.GRoot.inst
        if root.hasModalWindow or root.hasAnyPopup then return end
        if startPicker(task) then return end
        clearPending()
        s.note="未能打开地图选格，请结束其他选点操作后重试。"
    else
        if ownsPicker(task) then return end
        self.pending=nil
        -- The native mode clears its live handle after Apply returns.
        if not task.logic.pLogicMode and task.key then
            local ok,result=pcall(self.Place,self,s.map,task.key,task.kind,task.id,task.value)
            s.note=ok and "已放置「"..task.label.."」" or tostring(result):gsub("^.-:%d+:%s*","")
        else
            s.note="已取消放置"
        end
    end
    remember(s)
    render(s)
end

function create:OnLeave()
    if form then closeForm(form,false) end
end

function create:Open(anchor)
    if form then closeForm(form,false) end
    local s=GameMain:GetMod("ACSModifierTouch"):Session(anchor)
    s.kind,s.positions,s.catalog=categories[1][1],{},{}
    s.values={spell=100,artifact=9,relic=9}
    form=s
    render(s)
end
