local library=GameMain:GetMod("ACSMobileLibrary")
local title="藏经阁录入"

local function n(v) return type(v)=="number" and v or Lib.ToNumber(v) end
local function each(list,fn)
    if list then for i=0,n(list.Count)-1 do fn(list[i]) end end
end

local function home()
    local worldObj=CS.XiaWorld.World.Instance
    return worldObj and worldObj.map
end
function library:IsShelf(t)
    local e=CS.XiaWorld
    return t and t.IsValid and t.AtG and t.map==home() and t.IsPlayerThing
        and t.def.Name=="Building_BookShelf_CangJing" and t.BuildingState==e.g_emBuildingState.Working
end
local function member(t,map)
    return t and t.IsValid and t.AtG and t.map==map and not t.IsDeath
        and t.IsPlayerThing and t.IsDisciple and t.PropertyMgr and t.PropertyMgr.Practice
end
local function disciples(map)
    local result={}
    each(map.Things:GetPlayerActiveNpcs(CS.XiaWorld.g_emNpcRaceType.Wisdom),function(t)
        if member(t,map) then result[#result+1]=t end
    end)
    table.sort(result,function(a,b) return n(a.ID)<n(b.ID) end)
    return result
end

-- The manager counts stock already reserved for native transcription jobs.
function library:Record(shelf,mode,person)
    assert(self:IsShelf(shelf),"请选中本门已完工的藏经阁书架。")
    local e,lib,map=CS.XiaWorld,CS.CangJingGeMgr.Instance,shelf.map
    local before=n(lib.allesolist.Count)
    local full,done=0,0
    if mode=="gong" then
        local ids={}
        each(e.SchoolMgr.Instance.GongList,function(id) ids[#ids+1]=id end)
        for _,id in ipairs(ids) do
            local def=e.PracticeMgr.Instance:GetGongDef(id)
            if def and n(def.Hide)~=3 and def.GongKind~=e.g_emGongKind.Body and def.GongKind~=e.g_emGongKind.God and not lib:CheckGongHas(id) then
                local cost=n(lib:GetGongEsoInfos(id,nil,false))
                if cost>n(lib.GetFreeMemorySize) then full=full+1
                elseif lib:AddGong(id,nil) then done=done+1 end
            end
        end
    elseif mode=="books" then
        if person then assert(member(person,map),"录入弟子已离开当前地图。") end
        local found={}
        -- Enumerate actual placed things, including maps with a partial global registry.
        GameMain:GetMod("ACSLayoutBuildings",true):VisitPlaced(map,nil,function(t)
            if t.IsEsoterica and n(t.FreeCount)>0 then found[#found+1]=t end
        end)
        table.sort(found,function(a,b) return n(a.ID)<n(b.ID) end)
        for _,t in ipairs(found) do
            if t.IsValid and t.AtG and t.map==map and n(t.FreeCount)>0 and n(t.InWhoseBag)<=0
                and n(t.InWhoseHand)<=0 and n(t.EquipByWho)<=0 and not lib:CheckEso(t.EsotericaID) then
                local book=e.EsotericaMgr.Instance:GetSysEsoterica(t.EsotericaID,false)
                local def=book and e.EsotericaMgr.Instance:GetEsotericaTemplate(book.TID)
                if def and def.Name==book.TID and n(def.Hide)==0 then
                    if n(book.Difficulty)>n(lib.GetFreeMemorySize) then full=full+1
                    elseif lib:AddEsoterica(t.EsotericaID,person) then
                        if n(t.Count)>1 then t:ChangeCount(n(t.Count)-1,false)
                        else e.ThingMgr.Instance:RemoveThing(t,true,false) end
                        done=done+1
                    end
                end
            end
        end
    elseif mode=="disciples" then
        if person then assert(member(person,map),"弟子已离开当前地图。") end
        for _,t in ipairs(person and {person} or disciples(map)) do
            local cost=n(lib:GetNpcLearnEso(t))
            if cost>n(lib.GetFreeMemorySize) then full=full+1
            else
                local count=n(lib.allesolist.Count)
                if lib:AddNpcGong(t) and n(lib.allesolist.Count)>count then done=done+1 end
            end
        end
    else error("未知录入方式") end
    local unit=mode=="gong" and "部功法" or mode=="books" and "本秘籍" or "位弟子的所学"
    return ("已录入 %d %s，新增馆藏秘籍 %d 本。剩余容量 %d。"):format(done,unit,n(lib.allesolist.Count)-before,n(lib.GetFreeMemorySize))
        ..(full>0 and ("\n有 %d 项超过剩余容量，扩建书架后可再次录入。"):format(full) or "")
end
local function pick(prompt,choices,cb)
    world:ShowSelectBox(prompt,choices,1,1,function(indices)
        if indices and n(indices.Count)>0 then cb(n(indices[0])+1) end
    end)
end
local function run(shelf,kind,person)
    local ok,result=pcall(library.Record,library,shelf,kind,person)
    world:ShowMsgBox(ok and result or ("录入中断："..tostring(result)),title)
end
function library:Open(shelf)
    if not self:IsShelf(shelf) then world:ShowMsgBox("请选中本门已完工的藏经阁书架。",title);return end
    pick(title.." · 剩余容量 "..n(CS.CangJingGeMgr.Instance.GetFreeMemorySize),
        {"录入门派已解锁功法","录入地面秘籍（每种收取一本）","录入弟子自身功法"},function(i)
        if i==1 then run(shelf,"gong");return end
        if not library:IsShelf(shelf) then return end
        local people=disciples(shelf.map)
        if i==2 then
            if #people==0 then run(shelf,"books");return end
            local labels={"直接录入（不分配参悟）"}
            for _,t in ipairs(people) do labels[#labels+1]=t:GetName().."  #"..n(t.ID) end
            pick("选择获得录入参悟的弟子",labels,function(j)
                if j==1 or people[j-1] then run(shelf,"books",people[j-1]) end
            end)
            return
        end
        if #people==0 then world:ShowMsgBox("当前地图没有可录入自身功法的本门内门弟子。",title);return end
        local labels={"全部在场内门弟子"}
        for _,t in ipairs(people) do labels[#labels+1]=t:GetName() end
        pick("选择要录入所学的弟子",labels,function(j)
            if j==1 or people[j-1] then run(shelf,"disciples",people[j-1]) end
        end)
    end)
end
local function selectShelf(_,t)
    if not library:IsShelf(t) then return end
    GameMain.ACSAddAction(t,"一键录入","res/Sprs/ui/icon_luru01","GameMain:GetMod('ACSMobileLibrary'):Open(bind)",
        "将门派功法、地面秘籍或弟子所学录入藏经阁。")
end
function library:OnEnter()
    GameMain:GetMod("_Event"):RegisterEvent(g_emEvent.SelectBuilding,selectShelf,self)
end
function library:OnLeave()
    GameMain:GetMod("_Event"):UnRegisterEvent(g_emEvent.SelectBuilding,self)
end

-- Use the live template and modifier, including definitions supplied by mods.
local function increasesQi(value)
    return value~=nil and (n(value) or 0)>0
end

local function positive(modifier)
    if not modifier or modifier=="" then return false end
    local def=CS.XiaWorld.ModifierMgr.Instance:GetDef(modifier)
    if not def or def.Name~=modifier then return false end
    local hit=false
    each(def.Properties,function(p)
        if p.Name=="NpcLingMaxValue" and (increasesQi(p.AddV) or increasesQi(p.AddP)
            or increasesQi(p.BAddV) or increasesQi(p.BAddP)) then hit=true end
    end)
    return hit
end
function library:MaxLingBooks()
    local e,ids=CS.XiaWorld,{}
    local set=CS.CangJingGeMgr.Instance.allesolist
    local it=set:GetEnumerator()
    for i=1,n(set.Count) do
        assert(it:MoveNext(),"馆藏列表已经变化，请再试一次。")
        local id=it.Current
        local data=e.EsotericaMgr.Instance:GetSysEsoterica(id,false)
        local def=data and e.EsotericaMgr.Instance:GetEsotericaTemplate(data.TID)
        if def and ((not def.IsSysEsoterica and def.Kind==e.g_emEsotericaUnitKind.Property and def.PName=="NpcLingMaxValue" and increasesQi(data.Value))
            or positive(def.Modifier)) then ids[#ids+1]=id end
    end
    table.sort(ids)
    return ids
end
