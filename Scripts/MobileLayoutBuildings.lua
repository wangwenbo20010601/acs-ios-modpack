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

-- ThingsData maintains two independent tile indexes. AddThing returns early
-- for a virtual building (wall lamps etc.); it never enters GetThingsAtGrid.
-- A collider can index the same object on several tiles. Read live placement
-- for every transaction step; never keep this index after a mutation.
function layout:VisitPlaced(map,visitBuilding,visitItem,view)
    -- The coordinator supplies one short-lived view per read-only phase.
    -- Never reuse it for clearing the map, placement, or rollback.
    if view then
        assert(view.map==map,"地图索引已过期")
        if not view.placed then
            local placed={buildings={},items={}}
            self:VisitPlaced(map,function(t) table.insert(placed.buildings,t) end,
                function(t) table.insert(placed.items,t) end)
            view.placed=placed
        end
        if visitBuilding then for _,t in ipairs(view.placed.buildings) do visitBuilding(t) end end
        if visitItem then for _,t in ipairs(view.placed.items) do visitItem(t) end end
        return
    end
    local data=assert(map.Things,"当前地图没有物件索引")
    local engine=CS.XiaWorld
    local types=engine.g_emThingType
    local size=n(map.Size)
    local seen,ordinaryKeys,virtualKeys={},{},{}
    local countedBuildings,countedItems=0,0
    local function receiver(t)
        if t and t.ThingType==types.Building then return visitBuilding end
        if t and t.ThingType==types.Item then return visitItem end
    end
    local function notGround(t)
        if t.ThingType~=types.Item then return false end
        if t.IsInRemote or n(t.InWhoseBag)>0 or n(t.InWhoseHand)>0 or n(t.EquipByWho)>0 then return true end
        -- RemoteStorage.Create also registers a placeholder ItemThing.
        local tags=t.TagData
        return tags and tags.CheckTag and n(tags:CheckTag("_Remote"))>0
    end
    local function record(t)
        local visit=receiver(t)
        if not visit or not t.IsValid then return end
        if notGround(t) then return end
        assert(t.map==map and t.AtG and map:KeyVaild(n(t.Key)),"地图物件位置尚未就绪，请返回地图后重试")
        local id=n(t.ID)
        assert(id>0,"地图物件编号无效")
        if seen[id] then
            assert(seen[id]==t,"不同地图物件使用同一编号")
            return
        end
        seen[id]=t
        if t.ThingType==types.Building then countedBuildings=countedBuildings+1 else countedItems=countedItems+1 end
        visit(t)
    end
    local function scan(k,virtual)
        local checked=virtual and virtualKeys or ordinaryKeys
        if k<0 or k>=size*size or checked[k] then return end
        checked[k]=true
        if virtual then each(data:GetVirtualBuildings(k),record)
        else each(data:GetThingsAtGrid(k),record) end
    end
    local function allTiles(virtual)
        for k=0,size*size-1 do scan(k,virtual) end
    end
    local function index(name)
        local exposed,value=pcall(function() return data[name] end)
        if exposed and value then return value end
        if xlua and xlua.access then return xlua.access(data,name) end
    end
    -- Only use keys from the exact container GetThingsAtGrid reads. The
    -- public m_Things is a different sparse grid containing one thing/type.
    local ok,keys=pcall(function() return index("m_ThingsAtGrid"):GetExistDataKeys() end)
    if ok and keys and n(keys.Count)>0 then
        each(keys,function(k) scan(n(k),false) end)
    else allTiles(false) end
    if visitBuilding then
        local found,virtual=pcall(function()
            local dict=index("m_VirtualBuildings")
            local result={}
            if n(dict.Count)==0 then return result end
            local it=dict:GetEnumerator()
            for i=1,n(dict.Count) do
                assert(it:MoveNext())
                result[i]=n(it.Current.Key)
            end
            return result
        end)
        if found then for _,k in ipairs(virtual) do scan(k,true) end
        else allTiles(true) end
    end
    local function crossCheck(t)
        if not onMap(t,map) or not receiver(t) then return end
        local id=n(t.ID)
        if seen[id] then assert(seen[id]==t,"不同地图物件使用同一编号");return end
        local k=n(t.Key)
        if notGround(t) then return end
        scan(k,false)
        if t.ThingType==types.Building and not seen[id] then
            scan(k,true)
            if not seen[id] then each(t:GetObstacleKeys(),function(cell) scan(n(cell),false) end) end
        end
        assert(seen[id]==t,"地图格中找不到已登记的"..t.def.Name.."，请重新载入原存档后预约")
    end
    local function checkIndex(kind)
        local indexed,localList=pcall(function()
            local dict=data.m_TypeThings
            if dict:ContainsKey(kind) then return dict[kind] end
        end)
        if indexed then each(localList,crossCheck) end
        each(engine.ThingMgr.Instance:GetThingList(kind),crossCheck)
    end
    if visitBuilding then checkIndex(types.Building) end
    if visitItem then checkIndex(types.Item) end
    -- An empty layer that agrees with an empty registry is inconclusive.
    -- Check even unlisted cells once before accepting a legitimate empty map.
    if (visitItem and countedItems==0) or (visitBuilding and countedBuildings==0) then allTiles(false) end
    if visitBuilding and countedBuildings==0 then allTiles(true) end
end

local function buildings(map,visit,view)
    layout:VisitPlaced(map,visit,nil,view)
end

-- BuildFinish changes the visible state but doesn't cancel construction jobs
-- created earlier by OnPutToGround. Production and fuel requests are valid.
local function unfinished(t,row)
    local states=CS.XiaWorld.g_emBuildingState
    if row.state=="ruin" then return end
    local issue
    if t.BuildingState~=(row.state=="stop" and states.Stoped or states.Working) then issue="仍有待办施工"
    elseif t:CheckCommandSingle("Build",false) then issue="仍有建造工单"
    else
        local requests=t.Bag and t.Bag.m_lisGetingList
        if requests then
            for i=0,n(requests.Count)-1 do
                local request=requests[i]
                if request.IsVaild then
                    local kind=request.begtype
                    if kind==1 or (type(kind)~="number" and kind:ToString()=="Build") then
                        issue="仍在请求建材";break
                    end
                end
            end
        end
    end
    if issue then return row.name.."（格 "..row.key.."）"..issue end
end

local function snapshot(map,verify,view)
    local lines,incomplete,problem={},0,nil
    if view then view.sites={} end
    buildings(map,function(t)
        local row=readBuilding(map,t)
        if row then
            lines[#lines+1]=row.line
            if verify and not problem then problem=unfinished(t,row) end
        else
            incomplete=incomplete+1
            if view then view.sites[t]=true end
        end
    end,view)
    table.sort(lines)
    table.insert(lines,1,"ACSB1\t"..n(map.Size).."\t"..#lines)
    return table.concat(lines,"\n"),incomplete,problem
end

function layout:Capture(map,view)
    local payload=snapshot(map,false,view)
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

-- A discarded blueprint is not a valid bag owner in the next game. Reserve
-- one dry, vacant tile per stack, without touching anything on the source map.
function layout:MaterialDrop(map,key,plans,occupied)
    local function available(k)
        if occupied[k] or not map:KeyVaild(k) or plans.Buildings.blocked[k]
            or plans.Plants.blocked[k] or plans.Plants.byKey[k] then return false end
        local row=plans.Terrain.cells[k+1]
        return row and row.surface and not row.surface.IsWater and
            (row.surface.PathCost==nil or n(row.surface.PathCost)<100)
    end
    local k=available(key) and key or nearby(map,key,available)
    assert(k,"工地（格 "..key.."）的建材没有可用空地，请腾出空地后重新预约")
    occupied[k]=true
    return k
end

local function shelter(map,plan,extraBlocked)
    local engine=CS.XiaWorld
    local reserved,moves={},{}
    local function unsafe(k)
        return plan.blocked[k] or (extraBlocked and extraBlocked(k)) or not dry(map,k)
    end
    local considered={}
    local function consider(npc)
        if onMap(npc,map) and not npc.IsCorpse and not considered[npc] then
            considered[npc]=true
            local k=n(npc.Key)
            if unsafe(k) then moves[#moves+1]={npc=npc,from=k} else reserved[k]=true end
        end
    end
    local things=map.Things
    each(things.m_lisNpcs,consider)
    if things.GetPlayerActiveNpcs then each(things:GetPlayerActiveNpcs(engine.g_emNpcRaceType.Wisdom),consider) end
    each(engine.ThingMgr.Instance:GetThingList(engine.g_emThingType.Npc),consider)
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
    local desired,remove,present={},{},{}
    for _,row in ipairs(plan.rows) do desired[row.line]=(desired[row.line] or 0)+1 end
    buildings(map,function(t)
        local r=readBuilding(map,t)
        if r and (desired[r.line] or 0)>0 and not unfinished(t,r) then
            desired[r.line]=desired[r.line]-1
            present[r.line]=(present[r.line] or 0)+1
        else remove[#remove+1]=t end
    end)
    shelter(map,plan,extraBlocked)
    for _,t in ipairs(remove) do
        if onMap(t,map) then mgr:RemoveThing(t,true,false) end
    end
    -- Removing a wall also removes its native virtual fixtures. A map with
    -- no removals needs no second reconciliation scan.
    if #remove>0 then
        present={}
        buildings(map,function(t)
            local r=readBuilding(map,t)
            if r then present[r.line]=(present[r.line] or 0)+1 end
        end)
    end
    local states=engine.g_emBuildingState
    for _,row in ipairs(plan.rows) do
        if (present[row.line] or 0)>0 then present[row.line]=present[row.line]-1
        else
            -- This flag is read synchronously inside AddBuildingThing. Using
            -- the game's completed-placement path prevents AddMatNeed from
            -- queuing work or consuming existing warehouse materials.
            local game=CS.GameMain.Instance
            local instant=game.QuickBuild
            assert(type(instant)=="boolean","当前版本无法读取原生即时建造设置")
            local change=not instant and row.state~="ruin"
            if change then game.QuickBuild=true end
            local ok,t=pcall(mgr.AddBuildingThing,mgr,row.key,row.name,map,optional(row.stuff),
                engine.g_emThingDir[row.dir],engine.Fight.g_emFightCamp[row.camp],nil,row.state=="ruin")
            if change then game.QuickBuild=instant end
            if not ok then error(t,0) end
            assert(t and t.IsValid,"创建建筑失败："..row.name)
            if row.state=="stop" and t.BuildingState~=states.Stoped then
                assert(t.BuildingState==states.Working,"建筑未竣工，不能恢复停工设置："..row.name)
                t:ChangeState(states.Stoped)
            end
            local issue=unfinished(t,row)
            assert(not issue,issue)
            if (t.RoofDef or "")~=row.roof or (t.RoofStuff or "")~=row.roofStuff then
                t.RoofDef=optional(row.roof)
                t.RoofStuff=optional(row.roofStuff)
                t:ShowRoof()
            end
        end
    end
    return true
end

function layout:Verify(map,plan,view)
    if plan.map~=map then return false end
    local actual,incomplete,problem=snapshot(map,true,view)
    if problem then return false,problem end
    return actual==plan.payload and incomplete==0
end
