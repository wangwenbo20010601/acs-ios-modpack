local walls = GameMain:GetMod("ACSFieldWalls")
local defaultMaterial = "Item_BrownRockBlock"

local function number(value)
    return type(value)=="number" and value or Lib.ToNumber(value)
end

local function current(map)
    local world=CS.XiaWorld.World.Instance
    return map and world and world.map==map
end

function walls:Materials(map)
    if not current(map) then return {} end
    local list=CS.XiaWorld.ThingMgr.Instance:GetBuildingAllStuff("Wall")
    local materials,seen={},{}
    for i=0,number(list.Count)-1 do
        local def=list[i]
        if def and not seen[def.Name] then
            materials[#materials+1]={name=def.Name,label=def.ThingName or def.Name}
            seen[def.Name]=true
        end
    end
    table.sort(materials,function(a,b)
        if (a.name==defaultMaterial)~=(b.name==defaultMaterial) then return a.name==defaultMaterial end
        if a.label~=b.label then return a.label<b.label end
        return a.name<b.name
    end)
    return materials
end

-- Two padding cells on every side let the exterior flood pass around the
-- map edges. Only convert back to a native key after checking both axes.
local function outline(map,area)
    local e=CS.XiaWorld
    if not current(map) or not area or area.map~=map or not area.def or
        (area.def.Name~="Plant" and area.def.Name~="DisciplePlant") or area.Camp~=e.Fight.g_emFightCamp.Player then
        return nil,"请选择当前门派的农田或药田。"
    end
    if e.AreaMgr.Instance:FindAreaByID(number(area.ID))~=area then return nil,"原田地已被删除，请重新选择。" end
    local size=number(map.Size)
    local stride=size+4
    local cross={-stride,-1,1,stride}
    local inside,keys,original={},{},{}
    local minX,minY,maxX,maxY=size,size,0,0
    local grids=area.m_lisGrids
    for i=0,number(grids.Count)-1 do
        local key=number(grids[i])
        local space=map.Things:GetThingAtGrid(key,e.g_emThingType.Space)
        if not space or space.ParentArea~=area or not map:KeyVaild(key) then return nil,"田地已经改变，请重新选择。" end
        local x,y=key%size,math.floor(key/size)
        local v=(y+2)*stride+x+2
        if not inside[v] then
            inside[v]=true;keys[#keys+1]=v;original[#original+1]=key
            minX,minY=math.min(minX,x),math.min(minY,y)
            maxX,maxY=math.max(maxX,x),math.max(maxY,y)
        end
    end
    if #keys==0 then return nil,"这片区域已经没有田格。" end
    table.sort(original)
    local function cell(v)
        local x,y=v%stride-2,math.floor(v/stride)-2
        if x>=0 and y>=0 and x<size and y<size then
            local k=y*size+x
            if map:KeyVaild(k) then return k end
        end
    end
    local first=(minY+1)*stride+minX+1
    local outside,queue={[first]=true},{first}
    local head=1
    while head<=#queue do
        local v=queue[head];head=head+1
        for _,d in ipairs(cross) do
            local w=v+d
            local x,y=w%stride-2,math.floor(w/stride)-2
            if x>=minX-1 and x<=maxX+1 and y>=minY-1 and y<=maxY+1 and not outside[w] and not inside[w] then
                outside[w]=true;queue[#queue+1]=w
            end
        end
    end
    local component,groups={},0
    local rim={}
    for _,start in ipairs(keys) do
        if not component[start] then
            groups=groups+1;component[start]=groups
            queue={start};head=1
            while head<=#queue do
                local v=queue[head];head=head+1
                for _,d in ipairs(cross) do
                    local w=v+d
                    if inside[w] and not component[w] then component[w]=groups;queue[#queue+1]=w end
                end
                for dy=-1,1 do for dx=-1,1 do
                    local w=v+dy*stride+dx
                    if outside[w] then rim[w]=true end
                end end
            end
        end
    end
    return {inside=inside,cell=cell,cross=cross,component=component,groups=groups,rim=rim,
        minX=minX,minY=minY,maxX=maxX,maxY=maxY,size=size,signature=table.concat(original,",")}
end

local function buildingState(b)
    local data=b.def.Building
    if data and number(data.IsDoor)>0 then return "door" end
    if data and number(data.IsWall)>0 then return "existing" end
    return "blocked"
end

local function site(map,key,def,material,collider,dir)
    if not key then return "blocked" end
    local types=CS.XiaWorld.g_emThingType
    local things=map.Things
    local b=things:GetThingAtGrid(key,types.Building)
    if b then return buildingState(b) end
    local virtual=things:GetVirtualBuildings(key)
    if virtual and number(virtual.Count)>0 then
        local hasWall=false
        for i=0,number(virtual.Count)-1 do
            local status=buildingState(virtual[i])
            if status=="blocked" then return "blocked" end
            if status=="existing" then hasWall=true end
        end
        return hasWall and "existing" or "door"
    end
    if things:GetThingAtGrid(key,types.Space) or things:GetThingAtGrid(key,types.Plant)
        or things:GetThingAtGrid(key,types.Item) or things:GetThingAtGrid(key,types.Npc)
        or things:GetThingAtGrid(key,types.CMD) then return "blocked" end
    local terrain=map.Terrain:GetTerrain(key)
    if not terrain or terrain.IsWater or map:IsInDark(key,true) or not map:CheckGridWalkAble(key,false) then return "blocked" end
    -- Same validity check as a single native building placement, including
    -- collider, terrain affordance, foundation and construction limits.
    local valid=CS.XiaWorld.UILogicMode_Build.CheckThing(def,key,map,collider,material,dir,false,false,nil,nil)
    return number(valid)==1 and "buildable" or "blocked"
end

local function passable(map,key)
    if not key or map:IsInDark(key,true) then return false end
    local terrain=map.Terrain:GetTerrain(key)
    if not terrain or terrain.IsWater or not map:CheckGridWalkAble(key,false) then return false end
    local building=map.Things:GetThingAtGrid(key,CS.XiaWorld.g_emThingType.Building)
    if building and buildingState(building)=="existing" then return false end
    local virtual=map.Things:GetVirtualBuildings(key)
    if virtual then
        for i=0,number(virtual.Count)-1 do
            local data=virtual[i].def.Building
            if not data or (number(data.IsDoor)==0 and number(data.IsRoof or 0)==0 and number(data.IsFloor or 0)==0) then
                return false
            end
        end
    end
    return true
end

-- Prove a four-way path to open ground beyond the proposed ring, without
-- treating the other new wall sites as walkable. Cache connected pockets.
local function exitSearch(map,shape)
    local known,canWalk={},{}
    local function clear(v)
        if canWalk[v]==nil then
            canWalk[v]=not shape.inside[v] and not shape.rim[v] and passable(map,shape.cell(v))
        end
        return canWalk[v]
    end
    return function(start)
        if known[start]~=nil then return known[start] end
        if not clear(start) then return false end
        local q,seen,found={start},{[start]=true},false
        local head=1
        while head<=#q and not found do
            local v=q[head];head=head+1
            local key=shape.cell(v)
            local x,y=key%shape.size,math.floor(key/shape.size)
            local outside=x<shape.minX-2 or x>shape.maxX+2 or y<shape.minY-2 or y>shape.maxY+2
            if known[v] or outside then found=true
            else
                for _,d in ipairs(shape.cross) do
                    local n=v+d
                    if not seen[n] and known[n]~=false and clear(n) then seen[n]=true;q[#q+1]=n end
                end
            end
        end
        for v in pairs(seen) do known[v]=found end
        return found
    end
end

local function preview(self,map,area,material)
    local shape,why=outline(map,area)
    if not shape then return nil,why end
    local e=CS.XiaWorld
    local mats=self:Materials(map)
    material=material or (mats[1] and mats[1].name)
    local valid=false
    for _,m in ipairs(mats) do if m.name==material then valid=true;break end end
    if not valid then return nil,"所选材料不能用于建墙，请重新选择。" end
    local def=e.ThingMgr.Instance:GetDef(e.g_emThingType.Building,"Wall",false)
    local stuff=e.ThingMgr.Instance:GetDef(e.g_emThingType.Item,material,false)
    if not def or def.Name~="Wall" or not stuff or stuff.Name~=material then return nil,"当前版本缺少墙或材料定义。" end
    local dir=e.g_emThingDir.Down
    local collider=e.CollierData()
    collider:Init(def.Collider:GetGridsData(dir,def),def.Collider:GetOffset(dir,def))
    local p={map=map,area=area,signature=shape.signature,material=material,wall=def,stuff=stuff,collider=collider,dir=dir,total=0,buildable=0,blocked=0,
        existing=0,gates=0,rows={},entry={}}
    local best={}
    local exits=exitSearch(map,shape)
    for v in pairs(shape.rim) do
        local key=shape.cell(v)
        local status=site(map,key,def,stuff,collider,dir)
        local row={v=v,key=key,status=status}
        p.rows[#p.rows+1]=row
        if (status=="buildable" or status=="door") and passable(map,key) then
            for _,d in ipairs(shape.cross) do
                local group=shape.component[v+d]
                local out=v-d
                if group and passable(map,shape.cell(v+d)) and exits(out) then
                    local old=best[group]
                    if not old or (status=="door" and old.status~="door")
                        or (status==old.status and key<old.key) then best[group]=row end
                end
            end
        end
    end
    local reserved={}
    for g=1,shape.groups do
        local row=best[g]
        if row then reserved[row.v]=true else p.noEntry=true end
    end
    table.sort(p.rows,function(a,b)return a.v<b.v end)
    for _,row in ipairs(p.rows) do
        local status=row.status
        if reserved[row.v] then status="gates";p.entry[#p.entry+1]=row.key
        elseif status=="door" then status="existing"
        elseif p.noEntry and status=="buildable" then status="blocked" end
        row.status=status
        p[status]=p[status]+1;p.total=p.total+1
    end
    return p
end

function walls:Preview(map,area,material)
    local ok,plan,why=pcall(preview,self,map,area,material)
    if ok then return plan,why end
    print("[ACSFieldWalls] "..tostring(plan))
    return nil,"无法读取围墙规划，请重新选择田地。"
end

local function order(map,row,p)
    local e=CS.XiaWorld
    local status=site(map,row.key,p.wall,p.stuff,p.collider,p.dir)
    if status~="buildable" then return status=="door" and "existing" or status end
    local ok,wall=pcall(function()
        return e.ThingMgr.Instance:AddBuildingThing(row.key,"Wall",map,p.material,
            p.dir,e.Fight.g_emFightCamp.Player,nil,false)
    end)
    if ok and wall and wall.IsValid and wall.map==map and number(wall.Key)==row.key and wall.def.Name=="Wall" then
        return "created"
    end
    -- A bridge error can arrive after native placement. Check what actually
    -- exists before reporting failure. A second confirmation never duplicates it.
    local b=map.Things:GetThingAtGrid(row.key,e.g_emThingType.Building)
    if b and b.def.Name=="Wall" then return "created" end
    local virtual=map.Things:GetVirtualBuildings(row.key)
    if virtual then
        for i=0,number(virtual.Count)-1 do if virtual[i].def.Name=="Wall" then return "created" end end
    end
    return "failed"
end

function walls:Apply(map,area,plan)
    if not plan or plan.map~=map or plan.area~=area then return nil,"请选择刚才预览的田地。" end
    local fresh,why=self:Preview(map,area,plan.material)
    if not fresh then return nil,why end
    if fresh.signature~=plan.signature or table.concat(fresh.entry,",")~=table.concat(plan.entry,",") then
        return nil,"田地或出入口已经变化，请重新预览。"
    end
    if fresh.noEntry then return nil,"没有可保留的对外通道，请先腾出入口。" end
    local r={created=0,blocked=0,existing=0,gates=0,failed=0}
    for i,row in ipairs(fresh.rows) do
        local status=row.status
        if status=="buildable" then
            if plan.rows[i].status=="buildable" then
                local ok,result=pcall(order,map,row,fresh)
                status=ok and result or "failed"
            else status="blocked"
            end
        end
        r[status]=r[status]+1
    end
    return r
end
