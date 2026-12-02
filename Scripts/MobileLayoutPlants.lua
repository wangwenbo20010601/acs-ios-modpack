local layout = GameMain:GetMod("ACSLayoutPlants")
local stats = {"Age","GrowAddP","GrowAddKeep","LingShaValue","YunYangLingShaSpeed","GrowSpeedDownByYunYang","LingV","Hp"}
local prepared = false
local hooks = {}
local scratch

local function number(v)
    return type(v) == "number" and v or Lib.ToNumber(v)
end
local function dec(v) return string.format("%.9g",number(v)) end
local function fields(text, delimiter)
    local result = {}
    for value in (text..delimiter):gmatch("(.-)"..delimiter) do result[#result+1]=value end
    return result
end
local function finite(v)
    local n = tonumber(v)
    assert(n and n==n and math.abs(n)<=3.402824e38,"植物数值无效")
    return n
end
local function enableNative()
    if not prepared and xlua and xlua.private_accessible then
        pcall(xlua.private_accessible,CS.XiaWorld.Thing)
        pcall(xlua.private_accessible,CS.XiaWorld.PlantThing)
        prepared=true
    end
end
local function hook(t,name,save,owner)
    local call=hooks[name]
    if not call then
        local ok,method=pcall(function() return t[name] end)
        if ok and type(method)=="function" then call=method
        else
            local system=CS.System
            local flags=system.Reflection.BindingFlags.__CastFrom(52) -- Instance|Public|NonPublic
            local original=assert(typeof(owner or CS.XiaWorld.PlantThing):GetMethod(name,flags),"当前版本没有植物接口 "..name)
            local args=system.Array.CreateInstance(typeof(system.Object),save and 1 or 0)
            call=function(instance,data)
                if data then args[0]=data end
                original:Invoke(instance,args)
            end
        end
        hooks[name]=call
    end
    if save then call(t,save) else call(t) end
end
local function numericList(list)
    local result={}
    if list then for i=0,number(list.Count)-1 do result[#result+1]=number(list[i]) end end
    table.sort(result)
    return table.concat(result,",")
end
local function onMap(map)
    local current={}
    local engine=CS.XiaWorld
    local list=assert(engine.ThingMgr.Instance:GetThingList(engine.g_emThingType.Plant),"无法取得地图植物")
    for i=0,number(list.Count)-1 do
        local t=list[i]
        if t and t.IsValid and t.AtG and t.map==map then
            local k=number(t.Key)
            assert(not current[k],"同格多株植物无法区分，格号 "..k)
            current[k]=t
        end
    end
    return current
end
local function nativeData(t)
    -- Calling just the plant save hook avoids serializing locks, tasks, old
    -- character IDs or arbitrary Thing Lua callbacks on every crop.
    -- Each call replaces the native Plant subrecord. Reuse the empty owner
    -- across several thousand plants instead of allocating one per read.
    scratch=scratch or CS.XiaWorld.SaveLoad.SL_Thing()
    hook(t,"OnGetSaveData",scratch)
    return scratch
end
local function nested(o)
    if not o then return "" end
    local s=CS.Newtonsoft.Json.JsonConvert.SerializeObject(o)
    assert(type(s)=="string" and not s:find("[\r\n\t]"),"植物附加数据无法编码")
    return s
end
local function line(map,t,now)
    local save=nativeData(t)
    local a=save.Plant.P
    local state,extra={},{}
    for i=0,number(a.Length)-1 do state[i+1]=dec(a[i]) end
    for i,k in ipairs(stats) do extra[i]=dec(t[k]) end
    local area=t.bLingPlant and t.areaLingPlant
    local stopTime=number(t.YunYangLingShaSpeedStopTime)
    local stop=""
    if stopTime>0 and (t.InYunYang or stopTime+number(t.def.Plant.YunYangInterval)>now) then
        stop=dec(stopTime-now)
    end
    local name=t.def.Name
    assert(type(name)=="string" and name~="" and not name:find("[\t\r\n]"),"植物名称无法编码")
    local blocked=""
    local c,kind=CS.XiaWorld.g_emColliderKind,t.def.ColliderKind
    -- SetupObstacle gives a populated footprint 100 walk cost except for
    -- Slow, Across and ThrowOver (4, 16 and 32 respectively).
    if kind~=c.Slow and kind~=c.Across and kind~=c.ThrowOver then blocked=numericList(t:GetObstacleKeys()) end
    local roof, roofStuff=t.RoofDef or "",t.RoofStuff or ""
    assert(not (roof..roofStuff):find("[\t\r\n]"),"植物上屋顶名称无法编码")
    return table.concat({number(t.Key),name,table.concat(state,","),table.concat(extra,","),
        (t.GlowPlant and "1" or "0")..(t.bLingPlant and "1" or "0")..(t.InYunYang and "1" or "0"),
        stop,nested(t.YunYangTargetInfo),nested(t.StoryFlag),area and numericList(area.m_lisGrids) or "",blocked,roof,roofStuff}, "\t"),save
end

function layout:Capture(map)
    enableNative()
    local all=onMap(map)
    local rows={}
    local now=number(map.World.TolSecond)
    for _,t in pairs(all) do rows[#rows+1]=line(map,t,now) end
    table.sort(rows)
    table.insert(rows,1,"P1\t"..number(map.Size).."\t"..#rows)
    return table.concat(rows,"\n")
end

local function gridList(s,max)
    local a,seen={},{}
    if s~="" then
        for _,k in ipairs(fields(s,",")) do
            local n=tonumber(k)
            assert(k:match("^%d+$") and n>0 and n<max and not seen[n],"植物占地无效")
            a[#a+1],seen[n]=n,true
        end
    end
    return a
end
local function reviveJson(text,field)
    if text=="" then return nil end
    local typ=typeof(CS.XiaWorld.PlantThing):GetField(field).FieldType
    return assert(CS.Newtonsoft.Json.JsonConvert.DeserializeObject(text,typ), "植物附加数据已损坏")
end
function layout:Plan(map,payload)
    enableNative()
    assert(type(payload)=="string","缺少植物快照")
    local lines=fields(payload,"\n")
    local size,count=lines[1]:match("^P1\t(%d+)\t(%d+)$")
    size,count=tonumber(size),tonumber(count)
    assert(size==number(map.Size) and count==#lines-1 and count<=size*size,"植物快照的数量或地图尺寸无效")
    local engine=CS.XiaWorld
    local plan={map=map,rows={},byKey={},blocked={},size=size}
    local defs={}
    for i=2,#lines do
        local f=fields(lines[i],"\t")
        assert(#f==12 and f[1]:match("^%d+$") and f[5]:match("^[01][01][01]$"),"植物条目已损坏")
        local k=tonumber(f[1])
        assert(k>0 and k<size*size and not plan.byKey[k],"植物地址已损坏")
        local def=defs[f[2]]
        if not def then
            def=engine.ThingMgr.Instance:GetDef(engine.g_emThingType.Plant,f[2],false)
            assert(def and def.Name==f[2] and def.Plant,"缺少植物定义 "..f[2])
            defs[f[2]]=def
        end
        local r={key=k,name=f[2],state=fields(f[3],","),stats=fields(f[4],","),flags=f[5],
            area=gridList(f[9],size*size),outline=gridList(f[10],size*size),roof=f[11],roofStuff=f[12],source=lines[i]}
        if r.roof~="" then
            local roof=engine.ThingMgr.Instance:GetDef(engine.g_emThingType.Building,r.roof,false)
            assert(roof and roof.Name==r.roof,"缺少植物屋顶定义 "..r.roof)
        end
        if r.roofStuff~="" then
            local stuff=engine.ThingMgr.Instance:GetDef(engine.g_emThingType.Item,r.roofStuff,false)
            assert(stuff and stuff.Name==r.roofStuff,"缺少植物屋顶材质 "..r.roofStuff)
        end
        assert(#r.state>=8 and #r.state<=32 and #r.stats==#stats,"植物存档字段数量不符")
        for j,v in ipairs(r.state) do r.state[j]=finite(v) end
        for j,v in ipairs(r.stats) do r.stats[j]=finite(v) end
        assert(r.state[6]>=0 and r.state[6]<=6 and math.floor(r.state[6])==r.state[6],"植物生长阶段不受支持")
        assert(r.flags:sub(2,2)=="1" or #r.area==0,"普通植物不能具有灵植区域")
        if f[6]~="" then r.remaining=finite(f[6]) end
        r.target,r.story=reviveJson(f[7],"YunYangTargetInfo"),reviveJson(f[8],"StoryFlag")
        for _,key in ipairs(r.outline) do plan.blocked[key]=true end
        plan.rows[#plan.rows+1],plan.byKey[k]=r,r
    end
    return plan
end

function layout:Blocks(plan,key) return plan.blocked[key] or false end

local function setArea(t,r,map)
    local engine=CS.XiaWorld
    local want=r.flags:sub(2,2)=="1"
    local area=t.areaLingPlant
    if area and (not want or #r.area==0 or numericList(area.m_lisGrids)~=table.concat(r.area,",")) then
        hook(t,"RemoveLingPlantArea")
        t.areaLingPlant=nil
        area=nil
    end
    if t.bLingPlant and not want then engine.ThingMgr.Instance:RemoveLingPlant(t) end
    local newlyMarked=want and not t.bLingPlant
    t.bLingPlant=want
    if want and #r.area>0 and not area then
        -- Use the same native area type as ChangeToLingPlant with fresh IDs.
        -- Calling ChangeToLingPlant would grant a new discovery and 1000 ling.
        hook(t,"ClearRoomAtObstacle",nil,CS.XiaWorld.Thing)
        area=assert(engine.AreaMgr.Instance:CreateArea("LingPlant",r.key,map),"未能重建灵植区域")
        t.areaLingPlant=area
        t.LingPlantAreaID=area.ID
        area.plant=t
        area.PlantID=t.ID
        for _,key in ipairs(r.area) do area:AddGrid(key) end
    end
    if newlyMarked then engine.ThingMgr.Instance:RecordLingPlant(t) end
end

local function applyState(map,t,r,now,save)
    local a=save.Plant.P
    assert(number(a.Length)==#r.state,"植物存档版本不一致："..r.name)
    local old=number(a[5])
    local stage=r.state[6]
    if stage~=old and stage==5 then
        assert(t.def.Plant.HarvestedTexPath and t.def.Plant.HarvestedTexPath~="", "树桩缺少采后形态 "..r.name)
        t.GrowProgress=100
        t:CutRemove()
        assert(t.IsValid,"原生接口未能保留树桩")
    elseif stage~=old and stage==6 then
        t:FireRemove()
    end
    for i,n in ipairs(r.state) do a[i-1]=n end
    hook(t,"OnLoadSaveData",save)
    setArea(t,r,map)
    local oldSha=number(t.LingShaValue)
    for i,k in ipairs(stats) do
        local want=r.stats[i]
        if k=="LingV" or k=="Hp" then
            -- Vanilla Thing.LoadSaveData sets these floats directly. Replaying
            -- a float32 delta can miss by one ULP or hit AddLing's game cap.
            if dec(t[k])~=dec(want) then
                if xlua and xlua.access then xlua.access(t,k,want) else t[k]=want end
                assert(dec(t[k])==dec(want),"未能还原植物数值 "..k)
            end
        else t[k]=want end
    end
    t.GlowPlant=r.flags:sub(1,1)=="1"
    t.InYunYang=r.flags:sub(3,3)=="1"
    t.YunYangTargetInfo=r.target
    t.StoryFlag=r.story
    t.YunYangLingShaSpeedStopTime=r.remaining and math.max(0.001,now+r.remaining) or 0
    if (oldSha>=0)~=(number(t.LingShaValue)>=0) then t:ResetMapEffectAura_LingSha() end
    if (t.RoofDef or "")~=r.roof or (t.RoofStuff or "")~=r.roofStuff then
        t.RoofDef=r.roof~="" and r.roof or nil
        t.RoofStuff=r.roofStuff~="" and r.roofStuff or nil
        t:ShowRoof()
    end
    t:UpdateTex(true)
    t:UpdateSize(true)
end
function layout:Apply(map,plan)
    assert(plan.map==map and plan.size==number(map.Size),"植物计划属于其他地图")
    local current=onMap(map)
    local mgr=CS.XiaWorld.ThingMgr.Instance
    local now=number(map.World.TolSecond)
    for key,t in pairs(current) do
        -- An area can already be gone while its destroyed PlantSpace is
        -- still resolvable by ID. Native PickUp would notify that null area.
        -- Clear just the obsolete backlink, including for crops reused below.
        local slot=t.SpaceThing
        if slot and not slot.IsValid and not slot.ParentArea then t.SpaceThing=nil end
        local r=plan.byKey[key]
        local dead=t.PlantState==CS.XiaWorld.g_emPlantState.HarvestedDie or t.PlantState==CS.XiaWorld.g_emPlantState.FireDie
        if not r or t.def.Name~=r.name or (dead and number(nativeData(t).Plant.P[5])~=r.state[6]) then
            mgr:RemoveThing(t,true,false)
            assert(not t.IsValid or not t.AtG,"无法移除新地图的植物 "..key)
            current[key]=nil
        end
    end
    for _,r in ipairs(plan.rows) do
        local t=current[r.key]
        if not t then
            t=mgr:AddPlantThing(r.key,r.name,map)
            assert(t and t.IsValid and t.AtG and t.map==map and number(t.Key)==r.key,"无法在原格重建 "..r.name.." "..r.key)
        end
        local actual,save=line(map,t,now)
        if actual~=r.source then applyState(map,t,r,now,save) end
    end
end

function layout:Verify(map,plan)
    if plan.map~=map then return false end
    local current=onMap(map)
    local now=number(map.World.TolSecond)
    for _,r in ipairs(plan.rows) do
        local t=current[r.key]
        if not t then return false end
        local actual=line(map,t,now)
        if actual~=r.source then
            -- Rebasing an in-progress cooldown to day one can hit the native
            -- positive timestamp sentinel. Compare that single float at its
            -- native precision and still require all other fields to match.
            local aa,bb=fields(actual,"\t"),fields(r.source,"\t")
            if not r.remaining or aa[6]=="" then return false end
            local expected=math.max(0.001,now+r.remaining)-now
            if math.abs(tonumber(aa[6])-expected)>math.max(0.001,math.abs(now+expected)*0.0000002) then return false end
            aa[6]=bb[6]
            if table.concat(aa,"\t")~=r.source then return false end
        end
        current[r.key]=nil
    end
    return not next(current)
end
