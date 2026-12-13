local layout=GameMain:GetMod("ACSLayoutItems")
local function num(v) return type(v)=="number" and v or Lib.ToNumber(v) end
local function each(list,f)
    if list then for i=0,num(list.Count)-1 do f(list[i],i) end end
end

-- Keep JSON scalar spelling (in particular single-precision floats and escaped
-- Unicode) exactly as the game's converter wrote it. This reader never runs Lua.
local function elements(raw,object)
    local open,close=object and "{" or "[",object and "}" or "]"
    assert(type(raw)=="string" and raw:sub(1,1)==open and raw:sub(-1)==close,"物品 JSON 不完整")
    local values,order,pos={},{},2
    local function space() pos=raw:find("%S",pos) or #raw+1 end
    space()
    while pos<#raw do
        local key
        if object then
            local s,e,k=raw:find('"([^"\\]*)"%s*:%s*',pos)
            assert(s==pos and values[k]==nil,"物品字段名无效")
            key=k;order[#order+1]=k;pos=e+1
        end
        local start,depth,quoted=pos,0,false
        while pos<=#raw do
            local c=raw:sub(pos,pos)
            if quoted then
                if c=="\\" then pos=pos+1 elseif c=='"' then quoted=false end
            elseif c=='"' then quoted=true
            elseif c=="{" or c=="[" then depth=depth+1
            elseif c=="}" or c=="]" then if depth==0 then break end;depth=depth-1
            elseif c=="," and depth==0 then break end
            pos=pos+1
        end
        local value=raw:sub(start,pos-1):match("^%s*(.-)%s*$")
        assert(value~="" and not quoted and depth==0,"物品字段内容损坏")
        values[key or #values+1]=value
        if pos==#raw then break end
        assert(raw:sub(pos,pos)==",","物品字段分隔符损坏")
        pos=pos+1;space()
        assert(pos<#raw,"物品字段不全")
    end
    return values,order
end

local function jsonObject(fields)
    local values={}
    for k,v in pairs(fields) do values[#values+1]='"'..k..'":'..v end
    table.sort(values)
    return "{"..table.concat(values,",").."}"
end

local allowed={}
for key in ("def|P StuffDef|P StuffCount|P Rate|P BurningPoint|P Priority|P AccommodateAddv|P "..
    "m_mElementKind|P m_sDesc|F m_sMod|F m_sEqMod|F FromMod|F NoStackFlag|F m_spell|F "..
    "RotStartDay|P AttackSpeed|P LingShield|P TempMaxAdd|P TempMinAdd|P Fabao|P GongName|P "..
    "EsotericaID|P SArt|P NeedClick|P EquptData|F YouPower|F DaoPower|F LingPower|F "..
    "FabaoAcriveData|P HelianValue|P FishScale|F m_cFengShuiItem|F EquipVision|F "..
    "SuperPart|F HorseData|F CapeData|F DontFire|F lstExtraMapEffectData|F "..
    "BeFound|P ActDisable|P ActLogicDisable|P Hide|P"):gmatch("%S+") do allowed[key]=true end

local function isData(value)
    assert(not value:find('"[%$]type"%s*:') and not value:find('"_tn"%s*:') and not value:find('"_dn"%s*:'),
        "物品包含无法移植的动态类型")
    return value
end

local function integerToken(s)
    return type(s)=="string" and s:match("^%d+$") and tonumber(s)
end

local function itemJson(raw,customBook,fsState)
    local src,order=elements(raw,true)
    assert(src._tn=='"XiaWorld.ItemThing"' and src._dn=='"SL_Thing"',"物品存档类型不符")
    assert(not src["PackBuilding|P"] or src["PackBuilding|P"]=="0","请先在旧档放下已打包的建筑")
    assert(not src["pAnimal|F"] or src["pAnimal|F"]=="null","请先在旧档放出驮兽再保存布局")
    local out={}
    for key in pairs(allowed) do if src[key] then out[key]=isData(src[key]) end end
    assert(out["def|P"],"缺少物品定义")
    -- These are the indices in SL_Thing.GetSaveData / LoadSaveData, not IDs
    -- inferred from their values. The native loader receives an unplaced new item.
    local hd=elements(src._hd,true)
    assert(not hd.lua or hd.lua=="null" or hd.lua=='""' or hd.lua=='"{}"',
        "该物品含专用模组存档，无法确认其与旧人物的关联")
    local ints=elements(hd.Ns,false)
    local count=integerToken(ints[2])
    assert(#ints==10 and count and count>0 and count<=2147483647 and ints[4]=="2","物品存档字段版本不符")
    assert(integerToken(ints[7]) and tonumber(ints[7])<=4 and tonumber(ints[9]),"物品朝向或美观值无效")
    ints[1],ints[3],ints[5],ints[6],ints[8],ints[10]="0","0","1","0","0","0"
    local floats,strings=elements(hd.Fs,false),elements(hd.Ss,false)
    assert(#floats==5 and #strings==2,"物品属性数量不符")
    for _,v in ipairs(floats) do assert(tonumber(v),"物品数值损坏") end
    local save=jsonObject({Ns="["..table.concat(ints,",").."]",Fs=hd.Fs,Ss=hd.Ss,Rate=hd.Rate})
    if out["HelianValue|P"] and out["HelianValue|P"]~="null" then
        local hv=elements(out["HelianValue|P"],true)
        hv.npcid=nil;hv.npcname=nil
        out["HelianValue|P"]=jsonObject(hv)
    end
    if out["Fabao|P"] and out["Fabao|P"]~="null" then
        local fabao=elements(out["Fabao|P"],true)
        -- These are transient fight objects looked up in FightMgr by Calibrate().
        if fabao.FightIDs then fabao.FightIDs="[]" end
        out["Fabao|P"]=jsonObject(fabao)
    end
    if customBook then out["EsotericaID|P"]=nil end
    -- ClassHelperConverter streams properties into the live object. It creates
    -- the object on _tn, looks up the save-data class on _dn, then reads _hd.
    local fields={'"_tn":'..src._tn}
    for _,key in ipairs(order) do
        if out[key] then fields[#fields+1]='"'..key..'":'..out[key] end
    end
    assert(type(fsState)=="number" and fsState%1==0 and fsState>=-2147483648 and fsState<=2147483647,
        "无法读取物品风水状态")
    fields[#fields+1]='"FSItemState|P":'..string.format("%.0f",fsState)
    fields[#fields+1]='"_dn":'..src._dn
    fields[#fields+1]='"_hd":'..save
    return "{"..table.concat(fields,",").."}"
end

local function bookJson(raw,skill)
    if not raw or raw=="" then return "" end
    local fields=elements(isData(raw),true)
    fields.NpcExp=nil;fields.Learned=nil;fields.Name=nil
    if skill then fields.SValue=nil end
    return jsonObject(fields)
end

local function systemBook(id)
    local def=CS.XiaWorld.EsotericaMgr.Instance:GetEsotericaDef(id,false)
    assert(def and def.Name==id,"找不到秘籍定义 "..id.."，请检查原档模组是否启用")
end

local function grantsSkill(book)
    local e=CS.XiaWorld
    assert(book.TID and book.TID~="","自创秘籍缺少模板编号")
    local template=e.EsotericaMgr.Instance:GetEsotericaTemplate(book.TID)
    -- Unknown templates return the native LOST placeholder. Compare the key
    -- to avoid accepting a different, unusable manual.
    assert(template and template.Name==book.TID,"找不到秘籍模板 "..book.TID)
    return not template.IsSysEsoterica and template.Kind==e.g_emEsotericaUnitKind.FightSkill
end

local function skillTemplates()
    return CS.XiaWorld.Fight.FightMgr.Instance.SkillTemplate
end

local function encodeItem(item)
    local json=CS.Newtonsoft.Json.JsonConvert
    local book,skill="",""
    if item.IsEsoterica then
        local id=assert(item.EsotericaID,"秘籍缺少编号")
        local data=CS.XiaWorld.EsotericaMgr.Instance:GetEsoterica(id)
        if not data or data.IsSys then
            systemBook(id)
        else
            if grantsSkill(data) then
                local key=data.SValue
                assert(key and key~="","秘籍缺少关联术法："..id)
                local templates=skillTemplates()
                local def=templates:GetDef(key)
                assert(def and def.Name==key,"找不到秘籍关联的术法 "..key)
                if not templates:IsSysDef(key) then
                    skill=bookJson(json.SerializeObject(def,CS.GameWatch.JsonSetting),false)
                end
            end
            book=bookJson(json.SerializeObject(data,CS.GameWatch.JsonSetting),skill~="")
        end
    end
    local raw=json.SerializeObject(item,CS.GameWatch.JsonSetting)
    return itemJson(raw,book~="",num(item.FSItemState)),book,skill
end

-- Match FightMapMgr.MakeItem's public operations without constructing its
-- nested ItemPack (stripped from the iOS reflection bridge). Plan can run
-- these checks before any part of the new map is cleared.
local function readBook(raw,skill)
    local e,json=CS.XiaWorld,CS.Newtonsoft.Json.JsonConvert
    local book=assert(json.DeserializeObject(raw,typeof(e.EsotericaData)),"无法读取秘籍内容")
    assert(not book.IsSys,"固定秘籍不能覆盖为自创秘籍")
    local combat=grantsSkill(book)
    if skill~="" then
        assert(combat and book.Type==e.g_emEsotericaType.Skill,"秘籍与自创术法的类型不符")
        local def=assert(json.DeserializeObject(skill,typeof(e.Fight.FightSkillDef),CS.GameWatch.JsonSetting),"无法读取自创术法")
        assert(def.Parent and def.Parent~="" and skillTemplates():IsSysDef(def.Parent),
            "找不到自创术法的原型："..tostring(def.Parent))
        return book,def
    end
    if combat then
        assert(book.SValue and book.SValue~="" and skillTemplates():IsSysDef(book.SValue),
            "秘籍缺少关联术法："..tostring(book.SValue))
    end
    return book
end

local function onMap(thing,map) return thing and thing.IsValid and thing.AtG and thing.map==map end
local function heldByNpc(item)
    return num(item.InWhoseHand)>0 or num(item.EquipByWho)>0
end

local function survey(map,view)
    local rows,owners,seen={},{},{}
    local geometry=assert(GameMain:GetMod("ACSLayoutBuildings",true),"缺少地图物件索引模块")
    geometry:VisitPlaced(map,function(t)
        local bag=t.Bag
        if not bag then return end
        local key,def=num(t.Key),t.def.Name
        owners[key]=owners[key] or {}
        -- Two same-def fixtures can legally share a cell. An occupied ambiguous
        -- bag cannot be rebound by stable identity in a new game.
        if not (view and view.sites and view.sites[t]) then
            if owners[key][def] then owners[key][def]=false
            elseif owners[key][def]==nil then owners[key][def]=t end
        end
        each(bag.m_lisItems,function(item,i)
            if item.IsValid and not heldByNpc(item) then
                assert(num(item.InWhoseBag)==num(t.ID),"建筑容器与物品所属不一致："..def)
                local id=num(item.ID)
                assert(not seen[id],"一个物品出现在多个建筑容器内")
                seen[id]=true
                rows[#rows+1]={item=item,holder=t,key=key,owner=def,slot=i}
            end
        end)
    end,function(item)
        if onMap(item,map) and num(item.InWhoseBag)<=0 and not heldByNpc(item) and not seen[num(item.ID)] then
            rows[#rows+1]={item=item,key=num(item.Key),owner="",slot=0}
            seen[num(item.ID)]=true
        end
    end,view)
    return rows,owners
end

local function field(v) v=tostring(v);return #v..":"..v end
local function record(key,owner,slot,name,data,book,skill)
    return field(key)..field(owner)..field(slot)..field(name)..field(data)..field(book)..field(skill)
end

function layout:Capture(map,view)
    local objects,owners=survey(map,view)
    local rows,occupied={},{}
    for _,r in ipairs(objects) do
        if r.owner=="" then occupied[r.key]=true end
    end
    for _,r in ipairs(objects) do
        if r.holder and view and view.sites and view.sites[r.holder] then
            local geometry=GameMain:GetMod("ACSLayoutBuildings",true)
            r.key=geometry:MaterialDrop(map,r.key,view.plans,occupied)
            r.owner,r.slot="",0
        end
        assert(r.owner=="" or owners[r.key][r.owner],"同格有多个同名且装有物品的容器："..r.owner)
        local ok,data,book,skill=pcall(encodeItem,r.item)
        assert(ok,"无法保存物品 "..r.item.def.Name.."（格子 "..r.key.."）："..tostring(data))
        rows[#rows+1]=record(r.key,r.owner,r.slot,r.item.def.Name,data,book,skill)
    end
    table.sort(rows)
    return "ACSI2\n"..field(num(map.Size))..field(#rows)..table.concat(rows)
end

local function parseFields(text,start)
    local pos=start
    return function()
        local colon=assert(text:find(":",pos,true),"物品快照不完整")
        local len=integerToken(text:sub(pos,colon-1))
        assert(len and len<=#text-colon,"物品快照长度无效")
        pos=colon+len+1
        return text:sub(colon+1,pos-1),pos
    end
end

function layout:Plan(map,text)
    assert(type(text)=="string" and (text:sub(1,6)=="ACSI2\n" or text:sub(1,6)=="ACSI1\n"),"物品快照版本不符")
    local nextField=parseFields(text,7)
    local size=nextField()
    local count,pos=nextField()
    count=integerToken(count)
    assert(integerToken(size)==num(map.Size) and count and count<=#text,"物品快照尺寸或数量无效")
    local plan={map=map,rows={},payload=text}
    local e,cache,slots=CS.XiaWorld,{},{}
    local function need(kind,name)
        local k=tostring(kind)..":"..name
        if not cache[k] then
            local def=e.ThingMgr.Instance:GetDef(kind,name,true)
            assert(def and def.Name==name,"缺少物品或其容器定义："..name)
            cache[k]=true
        end
    end
    for i=1,count do
        local key,owner,slot,name,data,book=nextField(),nextField(),nextField(),nextField(),nextField(),nextField()
        local skill;skill,pos=nextField()
        key,slot=integerToken(key),integerToken(slot)
        assert(key and map:KeyVaild(key) and slot and name~="","物品位置或数量无效")
        local attrs=elements(data,true)
        if not attrs["FSItemState|P"] and text:sub(1,6)=="ACSI1\n" then
            error("旧版预约缺少物品的风水状态，请更新主包后回原存档重新预约同图新开。",0)
        end
        local fsState=tonumber(attrs["FSItemState|P"])
        assert(itemJson(data,book~="",fsState)==data and bookJson(book,skill~="")==book and bookJson(skill,false)==skill,
            "物品数据校验失败："..name)
        assert(skill=="" or book~="","秘籍缺少本体")
        local json=CS.Newtonsoft.Json.JsonConvert
        local sys
        if book~="" then readBook(book,skill)
        elseif attrs["EsotericaID|P"] and attrs["EsotericaID|P"]~="null" then
            sys=json.DeserializeObject(attrs["EsotericaID|P"],typeof(CS.System.String))
            if sys and sys~="" then systemBook(sys) end
        end
        local def=elements(attrs["def|P"],true)
        assert(def.N==json.SerializeObject(name) and def.T=="2","物品定义与记录不一致")
        need(e.g_emThingType.Item,name)
        if attrs["StuffDef|P"] then
            local stuff=elements(attrs["StuffDef|P"],true)
            local material=json.DeserializeObject(stuff.N,typeof(CS.System.String))
            assert(type(material)=="string" and stuff.T=="2","物品原材料定义损坏")
            need(e.g_emThingType.Item,material)
        end
        if owner~="" then
            need(e.g_emThingType.Building,owner)
            local k=field(key)..field(owner)..field(slot)
            assert(not slots[k],"容器槽位重复");slots[k]=true
        end
        -- The converter omits zero-valued properties, including a fully aged stack.
        local rot=attrs["RotStartDay|P"]
        assert(not rot or tonumber(rot),"物品腐朽时间无效："..name)
        plan.rows[i]={key=key,owner=owner,slot=slot,name=name,data=data,book=book,skill=skill,
            systemBook=sys,rotStart=tonumber(rot) or 0,hasRot=rot~=nil,fsState=fsState}
    end
    assert(pos==#text+1,"物品快照多出数据")
    table.sort(plan.rows,function(a,b)
        if a.key~=b.key then return a.key<b.key end
        if a.owner~=b.owner then return a.owner<b.owner end
        return a.slot<b.slot
    end)
    return plan
end

function layout:Clear(map,objects)
    local mgr=CS.XiaWorld.ThingMgr.Instance
    local dangling=self.pending
    if dangling and dangling.map==map then
        local item=dangling.item
        if item.IsValid and num(item.ID)>0 and mgr:FindThingByID(num(item.ID))==item then
            if dangling.host and num(item.InWhoseBag)==num(dangling.host.ID) then dangling.host.Bag:RemoveItem(item) end
            mgr:RemoveThing(item,true,false)
        end
        self.pending=nil
        objects=nil
    end
    objects=objects or survey(map)
    for _,r in ipairs(objects) do
        if r.holder then r.holder.Bag:RemoveItem(r.item) end
        mgr:RemoveThing(r.item,true,false)
    end
    local registered=self.newBooks
    if registered and registered.map==map then
        local needed={}
        each(mgr:GetThingList(CS.XiaWorld.g_emThingType.Item),function(t)
            if t.IsValid and t.IsEsoterica and t.EsotericaID then needed[t.EsotericaID]=true end
        end)
        -- A transferred book may now belong to a new disciple. A partial
        -- global registry must not orphan a surviving book or its skill.
        for t in pairs(registered.copies or {}) do
            if t.IsValid and t.IsEsoterica and t.EsotericaID then needed[t.EsotericaID]=true end
        end
        local books=CS.XiaWorld.EsotericaMgr.Instance
        for _,entry in ipairs(registered.entries) do
            local id=entry.id or (entry.book and entry.book.Name)
            local def=id and books:GetEsoterica(id)
            if not (id and needed[id]) and not (def and def.Learned) then
                if def and (entry.id or def==entry.book) then
                    -- Some versions remove the DB row, then try to cast its
                    -- system template as a procedural template. Check the row
                    -- after the call before accepting that partial success.
                    local ok,why=pcall(books.RemoveEsoterica,books,id)
                    assert(not books:GetEsoterica(id),"清理已登记秘籍失败："..tostring(why or ok))
                end
                if entry.skill and entry.skill.Name and entry.skill.Name~="" then
                    local templates=skillTemplates()
                    if templates:GetDef(entry.skill.Name)==entry.skill then templates:RemoveDef(entry.skill.Name) end
                end
            end
        end
    end
    self.newBooks=nil
end

local expiryProperty,expirySetter,singleArg,boxedArg
local function expiryInfo()
    if not expiryProperty then
        local flags=CS.System.Reflection.BindingFlags.__CastFrom(52) -- Instance|Public|NonPublic
        expiryProperty=assert(typeof(CS.XiaWorld.ItemThing):GetProperty("RotStartDay",flags))
    end
    return expiryProperty
end

local function restoreExpiry(item,row)
    local function read()
        local ok,value=pcall(function() return item.RotStartDay end)
        if ok and value~=nil then return num(value) end
        if not row.hasRot and not (item.def.Item and item.def.Item.Rot) then return end
        return num(assert(expiryInfo():GetValue(item,nil),"无法读取原生腐朽时间"))
    end
    local function matches(value)
        if value==nil then return false end
        if value==row.rotStart then return true end
        if string.pack then return string.pack("f",value)==string.pack("f",row.rotStart) end
        local a=CS.System.Array.CreateInstance(typeof(CS.System.Single),2)
        a[0],a[1]=value,row.rotStart
        return a[0]==a[1]
    end
    local value=read()
    if value==nil or matches(value) then return end
    if xlua and xlua.access then
        local ok=pcall(xlua.access,item,"RotStartDay",row.rotStart)
        if ok and matches(read()) then return end
    end
    local ok=pcall(function() item.RotStartDay=row.rotStart end)
    if ok and matches(read()) then return end
    -- Array.Copy boxes the Single inside the CLR; moving it through Lua as
    -- a number here would box a Double for MethodInfo.Invoke instead.
    expirySetter=expirySetter or assert(expiryInfo():GetSetMethod(true))
    singleArg=singleArg or CS.System.Array.CreateInstance(typeof(CS.System.Single),1)
    boxedArg=boxedArg or CS.System.Array.CreateInstance(typeof(CS.System.Object),1)
    singleArg[0]=row.rotStart
    CS.System.Array.Copy(singleArg,boxedArg,1)
    expirySetter:Invoke(item,boxedArg)
    assert(matches(read()),"读取的剩余时间与原档不符")
end

function layout:Apply(map,plan)
    assert(plan.map==map,"物品方案对应另一张地图")
    local e=CS.XiaWorld
    local mgr=e.ThingMgr.Instance
    local objects,owners=survey(map)
    for _,r in ipairs(plan.rows) do
        if r.owner~="" then assert(owners[r.key] and owners[r.key][r.owner],"找不到物品的原建筑："..r.owner.."，格子 "..r.key) end
    end
    -- Ground items may have dropped during native building placement / plant replacement.
    self:Clear(map,objects)
    local json=CS.Newtonsoft.Json.JsonConvert
    for _,r in ipairs(plan.rows) do
        local item=assert(json.DeserializeObject(r.data,typeof(e.ItemThing),CS.GameWatch.JsonSetting),"读取物品失败："..r.name)
        if r.book~="" then
            local books=e.EsotericaMgr.Instance
            local book,skill=readBook(r.book,r.skill)
            self.newBooks=self.newBooks or {map=map,entries={}}
            local entry={book=book,skill=skill}
            table.insert(self.newBooks.entries,entry)
            if skill then
                local templates=skillTemplates()
                skill.Name=templates:GetNewDefName(skill.Parent)
                local existing=templates:GetDef(skill.Name)
                assert(not existing or existing.Name~=skill.Name,"新术法编号已被占用："..skill.Name)
                templates:AddSkillDef(skill)
                assert(templates:GetDef(skill.Name)==skill,"新局未登记自创术法")
                book.SValue=skill.Name
            end
            local registered=books:AddEsotericaData(book,true)
            assert(registered==book and book.Name and book.Name~="" and books:GetEsoterica(book.Name)==book,
                "新局未登记自创秘籍")
            item:InitEsoterica(book,true)
            assert(item.EsotericaID==book.Name,"自创秘籍未关联到新的编号")
        elseif r.systemBook and r.systemBook~="" then
            local books=e.EsotericaMgr.Instance
            local id=r.systemBook
            if not books:GetEsoterica(id) then
                self.newBooks=self.newBooks or {map=map,entries={}}
                table.insert(self.newBooks.entries,{id=id})
            end
            local known=books:GetSysEsoterica(id,false)
            assert(known and known.IsSys and known.Name==id and item.EsotericaID==id,"新局未能关联固定秘籍："..id)
        end
        assert(not item.AtG and item.def.Name==r.name,"物品没有按新局方式载入")
        item.ID=0
        self.pending={item=item,map=map,host=owners[r.key] and owners[r.key][r.owner]}
        mgr:AddThing(item,nil)
        item:AfterLoad()
        if num(item.FSItemState)~=r.fsState then item.FSItemState=r.fsState end
        -- ItemThing.OnInit resets RotStartDay to DaysToRotStart * 600 even on
        -- load. Restore the original Single once all native load hooks have run.
        local restored,why=pcall(restoreExpiry,item,r)
        assert(restored,"无法写回物品腐朽时间："..r.name.."，格子 "..r.key.."："..tostring(why))
        if r.owner=="" then
            -- A native first drop at state zero rolls feng shui and may split
            -- a unit from the stack. This is an existing stack, so suppress
            -- just that roll; keep the original state for future gameplay.
            if r.fsState==0 then item.FSItemState=-1 end
            item:SetPostion(r.key,num(item.Key)==r.key,true,true,true)
            if r.fsState==0 then item.FSItemState=0 end
            local found=false
            each(map.Things:GetThingsAtGrid(r.key),function(t) if t==item then found=true end end)
            assert(found and onMap(item,map) and num(item.Key)==r.key,"物品未放回原格："..r.name)
        else
            local host=owners[r.key][r.owner]
            local placed=host.Bag:AddItem(item,nil)
            local found=false
            each(host.Bag.m_lisItems,function(t) if t==placed then found=true end end)
            assert(found and placed and num(placed.InWhoseBag)==num(host.ID),"物品未放入原建筑："..r.name)
            item=placed
        end
        if self.newBooks and item.IsEsoterica then
            self.newBooks.copies=self.newBooks.copies or {}
            self.newBooks.copies[item]=true
        end
        self.pending=nil
    end
    return true
end

-- Ignore object-member order and equivalent spellings of a JSON number.
-- Arrays (including the game's save-field arrays) always compare in order.
local function difference(a,b,path)
    if a==b then return end
    if a and b then
        local first=a:sub(1,1)
        if (first=="{" or first=="[") and b:sub(1,1)==first then
            local obj=first=="{"
            local oka,aa,order=pcall(elements,a,obj)
            local okb,bb=pcall(elements,b,obj)
            if oka and okb then
                if obj then
                    for _,key in ipairs(order) do
                        local d=difference(aa[key],bb[key],path.."."..key)
                        if d then return d end
                    end
                    for key in pairs(bb) do if not aa[key] then return path.."."..key end end
                else
                    for i=1,math.max(#aa,#bb) do
                        local d=difference(aa[i],bb[i],path.."["..i.."]")
                        if d then return d end
                    end
                end
                return
            end
        elseif tonumber(a) and tonumber(a)==tonumber(b) and math.abs(tonumber(a))<9007199254740992 then
            return
        end
    end
    local label=({["物品._hd.Ns[2]"]="数量",["物品.RotStartDay|P"]="腐朽时间",["物品.FSItemState|P"]="风水状态",
        ["物品._hd.Fs[1]"]="耐久",["物品._hd.Fs[2]"]="灵气",["物品._hd.Fs[3]"]="品质"})[path] or path
    if (not a or tonumber(a)) and (not b or tonumber(b)) then
        return label.."（原档 "..(a or "无").."，新局 "..(b or "无").."）"
    end
    return label
end

local function location(row)
    return row.owner=="" and ("地面格 "..row.key) or (row.owner.."（格 "..row.key.."，槽 "..(row.slot+1).."）")
end

local function itemName(def,name)
    local display=def and def.DisplayName
    if type(display)=="string" and display~="" and display~=name then return display.."（"..name.."）" end
    return name
end

function layout:Verify(map,plan,view)
    if plan.map~=map then return false,"物资清单对应另一张地图" end
    local actual,owners=survey(map,view)
    local groups={}
    local function groupKey(row,name)
        return field(row.key)..field(row.owner)..field(row.slot)..field(name)
    end
    for _,r in ipairs(plan.rows) do
        local key=groupKey(r,r.name)
        local group=groups[key] or {}
        groups[key]=group
        group[#group+1]=r
    end
    for _,r in ipairs(actual) do
        local name=r.item.def.Name
        local label=itemName(r.item.def,name)
        assert(r.owner=="" or owners[r.key][r.owner],"同格有多个同名且装有物品的容器："..r.owner)
        local group=groups[groupKey(r,name)]
        if not group or #group==0 then return false,location(r).." 多出 "..label end
        local stored,data,book,skill=pcall(encodeItem,r.item)
        assert(stored,location(r).." 无法复核 "..label.."："..tostring(data))
        local match,firstDifference
        for i,expected in ipairs(group) do
            local d=difference(expected.data,data,"物品") or difference(expected.book,book,"秘籍")
                or difference(expected.skill,skill,"术法")
            if not d then match=i;break end
            firstDifference=firstDifference or d
        end
        if not match then return false,location(r).." "..label.." 的"..firstDifference.."不一致" end
        group[match]=group[#group]
        group[#group]=nil
    end
    for _,group in pairs(groups) do
        local missing=group[1]
        if missing then
            local e=CS.XiaWorld
            local def=e.ThingMgr.Instance:GetDef(e.g_emThingType.Item,missing.name,true)
            return false,location(missing).." 缺少 "..itemName(def,missing.name)
        end
    end
    return true
end
