local layout = GameMain:GetMod("ACSLayoutBuildings")
local dirNames = {"None","Up","Right","Down","Left"}
local campNames = {"None","Player","Friend","Enemy"}

local function n(value)
    return type(value)=="number" and value or Lib.ToNumber(value)
end

local function each(list, visit)
    if list then for i=0,n(list.Count)-1 do visit(list[i]) end end
end

local function onMap(thing,map)
    return thing and thing.IsValid and thing.AtG and thing.map==map
end

local function buildingState(thing)
    local s=CS.XiaWorld.g_emBuildingState
    local state=thing.BuildingState
    if state==s.Destroied then return "ruin" end
    if state==s.Stoped then return "stop" end
    if state==s.Working or state==s.WaitMove or state==s.WaitChangeMats or state==s.ChangeMats then return "built" end
    if state==s.WaitMoveHere or state==s.WaitMats or state==s.WaitingMats or state==s.WaitBuild or state==s.Building then return nil end
    error("无法识别建筑状态："..thing.def.Name)
end

local function escape(value)
    return (value or ""):gsub("[%%\t\r\n]",function(c) return string.format("%%%02X",c:byte()) end)
end

local function unescape(s)
    local text=s:gsub("%%(%x%x)",function(h) return string.char(tonumber(h,16)) end)
    assert(escape(text)==s,"建筑名称编码损坏")
    return text
end

local function integer(s)
    return type(s)=="string" and s:match("^%d+$") and tonumber(s)
end

local function makeLine(row)
    return table.concat({tostring(row.key),escape(row.name),escape(row.stuff),row.dir,row.state,
        escape(row.roof),escape(row.roofStuff),table.concat(row.cells,","),row.camp},"\t")
end

local function readBuilding(map,thing)
    local state=buildingState(thing)
    if not state then return nil end
    local key=n(thing.Key)
    local set,cells={[key]=true},{key}
    each(thing:GetObstacleKeys(),function(k)
        k=n(k)
        assert(map:KeyVaild(k),"建筑占地无效")
        if not set[k] then set[k]=true; cells[#cells+1]=k end
    end)
    table.sort(cells)
    local dir
    for _,v in ipairs(dirNames) do if CS.XiaWorld.g_emThingDir[v]==thing.Dir then dir=v; break end end
    assert(dir,"无法识别建筑朝向："..thing.def.Name)
    local camp
    for _,v in ipairs(campNames) do if CS.XiaWorld.Fight.g_emFightCamp[v]==thing.Camp then camp=v; break end end
    assert(camp,"无法识别建筑所属阵营："..thing.def.Name)
    local row={key=key,name=thing.def.Name,stuff=thing.StuffDef and thing.StuffDef.Name or "",camp=camp,
        dir=dir,state=state,roof=thing.RoofDef or "",roofStuff=thing.RoofStuff or "",cells=cells}
    row.line=makeLine(row)
    return row
end

local function buildings(map,visit)
    local engine=CS.XiaWorld
    each(engine.ThingMgr.Instance:GetThingList(engine.g_emThingType.Building),function(t)
        if onMap(t,map) then visit(t) end
    end)
end

local function snapshot(map)
    local lines,incomplete={},0
    buildings(map,function(t)
        local row=readBuilding(map,t)
        if row then lines[#lines+1]=row.line else incomplete=incomplete+1 end
    end)
    table.sort(lines)
    table.insert(lines,1,"ACSB1\t"..n(map.Size).."\t"..#lines)
    return table.concat(lines,"\n"),incomplete
end

function layout:Capture(map)
    local payload=snapshot(map)
    return payload
end

function layout:Plan(map,payload)
    assert(type(payload)=="string","缺少建筑快照")
    local size,count,offset=payload:match("^ACSB1\t(%d+)\t(%d+)()")
    size,count=tonumber(size),tonumber(count)
    assert(size==n(map.Size) and count and (offset>#payload or payload:sub(offset,offset)=="\n"),"建筑快照尺寸或版本不符")
    local engine=CS.XiaWorld
    local types=engine.g_emThingType
    local defs={}
    local function getDef(kind,name)
        local cacheKey=tostring(kind).."\t"..name
        if not defs[cacheKey] then
            local def=engine.ThingMgr.Instance:GetDef(kind,name,true)
            assert(def and def.Name==name,"缺少定义："..name)
            defs[cacheKey]=def
        end
        return defs[cacheKey]
    end
    local plan={map=map,rows={},blocked={},moves={},payload=payload}
    for line in payload:sub(offset):gmatch("\n([^\n]*)") do
        local key,name,stuff,dir,state,roof,roofStuff,foot,camp=line:match("^(%d+)\t([^\t]*)\t([^\t]*)\t(%a+)\t(%a+)\t([^\t]*)\t([^\t]*)\t([%d,]+)\t(%a+)$")
        key=integer(key)
        assert(key and map:KeyVaild(key) and (state=="ruin" or state=="built" or state=="stop"),"建筑记录损坏")
        local dirValid=false
        for _,valid in ipairs(dirNames) do if valid==dir then dirValid=true end end
        assert(dirValid,"建筑朝向损坏")
        assert(camp=="None" or camp=="Player" or camp=="Friend" or camp=="Enemy","建筑所属阵营损坏")
        name,stuff,roof,roofStuff=unescape(name),unescape(stuff),unescape(roof),unescape(roofStuff)
        assert(name~="","建筑定义为空")
        local def=getDef(types.Building,name)
        assert(def.Building,"定义不是建筑："..name)
        if stuff~="" then getDef(types.Item,stuff) end
        if roof~="" then getDef(types.Building,roof) end
        if roofStuff~="" then getDef(types.Item,roofStuff) end
        local cells,contains={},false
        for value in (foot..","):gmatch("([^,]*),") do
            local k=integer(value)
            assert(k and map:KeyVaild(k) and (#cells==0 or k>cells[#cells]),"建筑占地损坏")
            cells[#cells+1]=k
            plan.blocked[k]=true
            if k==key then contains=true end
        end
        assert(contains,"缺少建筑原点")
        local row={key=key,name=name,stuff=stuff,dir=dir,state=state,roof=roof,roofStuff=roofStuff,
            cells=cells,line=line,virtual=n(def.Building.IsVirtualBuilding)>0,camp=camp}
        assert(makeLine(row)==line,"建筑坐标格式损坏")
        plan.rows[#plan.rows+1]=row
    end
    assert(#plan.rows==count,"建筑快照记录不全")
    -- Native wall fixtures are virtual buildings. Restore the supporting wall first.
    table.sort(plan.rows,function(a,b)
        if a.virtual~=b.virtual then return not a.virtual end
        return a.line<b.line
    end)
    return plan
end

local function dry(map,key)
    local terrain=map.Terrain:GetTerrain(key)
    return terrain and not terrain.IsWater and map:CheckGridWalkAble(key,false)
end

local function nearby(map,key,admit)
    local size=n(map.Size)
    local x,y=key%size,math.floor(key/size)
    local function try(a,b)
        if a>=0 and b>=0 and a<size and b<size then
            local k=b*size+a
            if admit(k) then return k end
        end
    end
    for r=1,size-1 do
        for dx=-r,r do
            local k=try(x+dx,y-r) or try(x+dx,y+r)
            if k then return k end
        end
        for dy=1-r,r-1 do
            local k=try(x-r,y+dy) or try(x+r,y+dy)
            if k then return k end
        end
    end
end

local function shelter(map,plan,extraBlocked)
    local engine=CS.XiaWorld
    local reserved,moves={},{}
    local function unsafe(k)
        return plan.blocked[k] or (extraBlocked and extraBlocked(k)) or not dry(map,k)
    end
    each(engine.ThingMgr.Instance:GetThingList(engine.g_emThingType.Npc),function(npc)
        if onMap(npc,map) and not npc.IsCorpse then
            local k=n(npc.Key)
            if unsafe(k) then moves[#moves+1]={npc=npc,from=k} else reserved[k]=true end
        end
    end)
    for _,move in ipairs(moves) do
        move.to=nearby(map,move.from,function(k) return not reserved[k] and not unsafe(k) end)
        assert(move.to,"没有可供新局人物安全落脚的陆地")
        reserved[move.to]=true
    end
    for _,move in ipairs(moves) do
        plan.moves[#plan.moves+1]=move
        move.npc:SetPostion(move.to)
        assert(n(move.npc.Key)==move.to,"新局人物未移至安全位置")
    end
end

function layout:RestoreMoves(map,plan)
    for i=#plan.moves,1,-1 do
        local move=plan.moves[i]
        if onMap(move.npc,map) then
            move.npc:SetPostion(move.from)
            assert(n(move.npc.Key)==move.from,"未能还原开局人物位置")
        end
    end
    plan.moves={}
end

local function optional(s)
    if s~="" then return s end
end

function layout:Apply(map,plan,extraBlocked)
    assert(plan.map==map,"建筑方案对应另一张地图")
    local engine=CS.XiaWorld
    local mgr=engine.ThingMgr.Instance
    local desired,remove={},{}
    for _,row in ipairs(plan.rows) do desired[row.line]=(desired[row.line] or 0)+1 end
    buildings(map,function(t)
        local r=readBuilding(map,t)
        if r and (desired[r.line] or 0)>0 then
            desired[r.line]=desired[r.line]-1
        else remove[#remove+1]=t end
    end)
    shelter(map,plan,extraBlocked)
    for _,t in ipairs(remove) do
        if onMap(t,map) then mgr:RemoveThing(t,true,false) end
    end
    -- Removing a wall also removes its native virtual fixtures. Reconcile live state again.
    local present={}
    buildings(map,function(t)
        local r=readBuilding(map,t)
        if r then present[r.line]=(present[r.line] or 0)+1 end
    end)
    local states=engine.g_emBuildingState
    for _,row in ipairs(plan.rows) do
        if (present[row.line] or 0)>0 then present[row.line]=present[row.line]-1
        else
            local t=mgr:AddBuildingThing(row.key,row.name,map,optional(row.stuff),engine.g_emThingDir[row.dir],
                engine.Fight.g_emFightCamp[row.camp],nil,row.state=="ruin")
            assert(t and t.IsValid,"创建建筑失败："..row.name)
            if row.state~="ruin" and t.BuildingState~=states.Working and t.BuildingState~=states.Stoped then
                t:BuildFinish(false,false)
            end
            if row.state=="stop" then t:ChangeState(states.Stoped) end
            if (t.RoofDef or "")~=row.roof or (t.RoofStuff or "")~=row.roofStuff then
                t.RoofDef=optional(row.roof)
                t.RoofStuff=optional(row.roofStuff)
                t:ShowRoof()
            end
        end
    end
    return true
end

function layout:Verify(map,plan)
    if plan.map~=map then return false end
    local actual,incomplete=snapshot(map)
    return actual==plan.payload and incomplete==0
end
