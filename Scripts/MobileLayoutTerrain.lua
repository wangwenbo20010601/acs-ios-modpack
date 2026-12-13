local layout = GameMain:GetMod("ACSLayoutTerrain")
local dirs = {"None", "Up", "Right", "Down", "Left"}

local function num(n)
    return type(n) == "number" and n or Lib.ToNumber(n)
end

local function direction(value)
    local e = CS.XiaWorld.g_emThingDir
    for i, name in ipairs(dirs) do
        if value == e[name] then return i end
    end
    error("无法识别地板方向")
end

local function state(unit)
    if not unit or not unit.Top then return "", "", "", 1 end
    return unit.Top.Name, unit.Under and unit.Under.Name or "", unit.Stuff or "", direction(unit.dir)
end

local function dimensions(map)
    local n = num(map.Size)
    assert(n > 0 and n == math.floor(n) and map.Terrain, "无法取得主地图地形")
    return n
end

local function fertilityDict(map)
    local ok,d=pcall(function() return map.FertilityAddtion end)
    if ok and d then return d end
    if xlua and xlua.access then
        ok,d=pcall(xlua.access,map,"FertilityAddtion")
        if ok and d then return d end
    end
    local flags=CS.System.Reflection.BindingFlags.__CastFrom(36) -- Instance|NonPublic
    local field=assert(typeof(CS.XiaWorld.Map):GetField("FertilityAddtion",flags),"当前版本未开放地图施肥数据")
    return assert(field:GetValue(map),"无法取得土地肥力数据")
end

local function fertility(map)
    local dict,values,keys=fertilityDict(map),{},{}
    local it=dict:GetEnumerator()
    for i=1,num(dict.Count) do
        assert(it:MoveNext(),"土地肥力记录不完整")
        local entry=it.Current
        local key,v=num(entry.Key),num(entry.Value)
        assert(key>=0 and key<num(map.Size)^2 and math.abs(v)<math.huge,"土地肥力记录无效")
        keys[#keys+1]=key
        values[key]=v
    end
    table.sort(keys)
    local parts={}
    for _,key in ipairs(keys) do parts[#parts+1]=("%d=%.9g"):format(key,values[key]) end
    return table.concat(parts,","),values,dict
end

-- The palette identifies the exact native SL_TerrainData fields. Run lengths
-- address row-major keys, including the unused origin when it has no terrain.
function layout:Capture(map,view)
    local n = dimensions(map)
    local boundary=view and {}
    local palette, ids, runs = {}, {}, {}
    local previous, count
    for key = 0, n*n-1 do
        local top, under, stuff, dir = state(map.Terrain:GetTerrainDataUnit(key))
        if boundary then boundary[key+1]=top~="" end
        assert(not (top..under..stuff):find("[\t\r\n]"), "地形定义名含有控制字符")
        local row = table.concat({top, under, stuff, dir}, "\t")
        local id = ids[row]
        if not id then
            id = #palette + 1
            palette[id], ids[row] = row, id
        end
        if previous == id then count = count + 1
        else
            if previous then runs[#runs+1] = count.."*"..previous end
            previous, count = id, 1
        end
    end
    runs[#runs+1] = count.."*"..previous
    local soil=fertility(map)
    if view then view.boundary=boundary end
    return table.concat({"T2", n, #palette, table.concat(palette,"\n"), table.concat(runs,","),soil}, "\n")
end

local function terrainDef(name)
    if name == "" then return nil end
    local def = CS.XiaWorld.TerrainMgr.Instance:GetTerraniDef(name)
    assert(def and def.Name == name, "缺少地形定义 "..name)
    return def
end

function layout:Plan(map, payload, view)
    local n = dimensions(map)
    assert(type(payload) == "string", "地形快照已损坏")
    local size, total, pos = payload:match("^T2\n(%d+)\n(%d+)\n()")
    total = tonumber(total)
    assert(tonumber(size) == n and total and total > 0 and total <= n*n, "地形快照尺寸或种类不匹配")
    local palette, cells = {}, {}
    for i = 1, total do
        local stop = assert(payload:find("\n", pos, true), "地形快照缺少地块")
        local top, under, stuff, dir = payload:sub(pos,stop-1):match("^([^\t\r\n]*)\t([^\t\r\n]*)\t([^\t\r\n]*)\t([1-5])$")
        assert(top and (top ~= "" or (under == "" and stuff == "" and dir == "1")), "地形快照的地块无效")
        local a, b = terrainDef(top), terrainDef(under)
        if stuff ~= "" then
            local item = CS.XiaWorld.ThingMgr.Instance:GetDef(CS.XiaWorld.g_emThingType.Item, stuff, false)
            assert(item and item.Name == stuff, "缺少铺地材料 "..stuff)
        end
        assert(not b or (num(b.OverLayer) <= 0 and num(a.OverLayer) > 0), "地表与下层地形不兼容")
        palette[i] = {top=top, under=under, stuff=stuff, dir=tonumber(dir), surface=a, base=b}
        pos = stop + 1
    end
    local last=assert(payload:find("\n",pos,true),"缺少土地肥力数据")
    local tail = payload:sub(pos,last-1)
    assert(tail ~= "" and not tail:find("[^%d*,]"), "地形编码已损坏")
    local water = 0
    for token in (tail..","):gmatch("(.-),") do
        local count, id = token:match("^(%d+)%*(%d+)$")
        local row = palette[tonumber(id)]
        count = tonumber(count)
        assert(row and count and count > 0 and count <= n*n - #cells, "地形快照格数无效")
        if row.surface and row.surface.IsWater then water = water + count end
        if row.base and row.base.IsWater then water = water + count end
        for j = 1, count do cells[#cells+1] = row end
    end
    assert(#cells == n*n, "地形快照不完整")
    for i, row in ipairs(cells) do
        local valid
        if view and view.map==map and view.boundary then valid=view.boundary[i]
        else
            local unit=map.Terrain:GetTerrainDataUnit(i-1)
            valid=unit~=nil and unit.Top~=nil
        end
        assert((row.surface ~= nil) == valid, "新旧地图的有效边界不同")
    end
    local soil={}
    local extra=payload:sub(last+1)
    if extra~="" then
        for entry in (extra..","):gmatch("(.-),") do
            local id,v=entry:match("^(%d+)=([^,]+)$")
            id,v=tonumber(id),tonumber(v)
            assert(id and id<n*n and v and math.abs(v)<math.huge and soil[id]==nil,"土地肥力数据损坏")
            soil[id]=v
        end
    end
    return {map=map, size=n, cells=cells, soil=soil, water=water, payload=payload}
end

function layout:Blocks(plan, key)
    local row = plan.cells[key+1]
    return not row or not row.surface or row.surface.IsWater or num(row.surface.PathCost) >= 100
end

local function place(terrain, key, row, oldUnder)
    local dir = CS.XiaWorld.g_emThingDir[dirs[row.dir]]
    local stuff = row.stuff ~= "" and row.stuff or nil
    if row.base and oldUnder ~= row.under then
        terrain:SetTerrain(key, row.base, true, nil, dir, -1, false)
    end
    terrain:SetTerrain(key, row.surface, true, stuff, dir, -1, false)
    -- Placing a floor directly above impassable water substitutes sand in the
    -- native setter. Its keepfloor overload can then restore the actual base.
    if row.base and terrain:GetTerrainDataUnit(key).Under.Name ~= row.under then
        terrain:SetTerrain(key, row.base, true, nil, dir, -1, true)
    end
end

local function restoreSoil(map,plan)
    local _,old,dict=fertility(map)
    local kind=CS.XiaWorld.g_emMapEffectKind.Fertility
    local function runtimeValue(key)
        local d=map.Effect:GetEffectData(key,kind)
        return d and num(d.addv) or 0
    end
    local function close(a,b)
        return math.abs(a-b)<=math.max(1e-7,math.max(math.abs(a),math.abs(b))*2e-7)
    end
    local function set(key,want)
        local had=old[key]
        if had==want or (had and want and ("%.9g"):format(had)==("%.9g"):format(want)) then return end
        local delta=(want or 0)-(had or 0)
        -- These are exactly the independent persistent entry and runtime
        -- Fertility effect rebuilt in Map.AfterLoad. AddFertilityAddtion is
        -- for a farming action and drops changes in fog or at the player's cap.
        local before=runtimeValue(key)
        local ok,err=pcall(function()
            if delta~=0 then
                local applied,why=pcall(map.Effect.AddEffect,map.Effect,key,kind,delta,0,false,0)
                assert(close(runtimeValue(key),before+delta),applied and "肥力效果未生效" or why)
            end
            if had~=nil then dict:Remove(key) end
            if want~=nil then dict:Add(key,want) end
        end)
        if not ok then
            local actual=runtimeValue(key)
            if not close(actual,before) then map.Effect:AddEffect(key,kind,before-actual,0,false,0) end
            dict:Remove(key)
            if had~=nil then dict:Add(key,had) end
            error(err,0)
        end
    end
    for key in pairs(old) do if plan.soil[key]==nil then set(key,nil) end end
    for key,v in pairs(plan.soil) do set(key,v) end
end

function layout:Apply(map, plan)
    assert(plan.map == map and plan.size == dimensions(map), "地形计划属于其他地图")
    local terrain = map.Terrain
    for i, row in ipairs(plan.cells) do
        local top, under, stuff, dir = state(terrain:GetTerrainDataUnit(i-1))
        if top ~= row.top or under ~= row.under or stuff ~= row.stuff or dir ~= row.dir then
            assert(row.surface and top ~= "", "新旧地图的有效边界不同")
            place(terrain, i-1, row, under)
        end
    end
    -- WaterCount counts both saved layers. The native setter can overcount
    -- water when removing an old floor over a water tile on a live map.
    if num(terrain.WaterCount) ~= plan.water then
        if xlua and xlua.access then xlua.access(terrain, "WaterCount", plan.water)
        else terrain.WaterCount = plan.water end
        assert(num(terrain.WaterCount) == plan.water, "未能校准地形水面数量")
    end
    restoreSoil(map,plan)
end

function layout:Verify(map, plan)
    return plan.map == map and num(map.Terrain.WaterCount) == plan.water and self:Capture(map) == plan.payload
end
