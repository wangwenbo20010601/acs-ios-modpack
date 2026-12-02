local zones=GameMain:GetMod("ACSLayoutZones")
local kinds={Storage=true,Plant=true,DisciplePlant=true}
local function n(v) return type(v)=="number" and v or Lib.ToNumber(v) end
local function manager(map)
    assert(map and CS.XiaWorld.World.Instance.map==map,"区域必须属于当前地图")
    return CS.XiaWorld.AreaMgr.Instance
end
local function managed(a)
    return a.def and kinds[a.def.Name] and a.Camp==CS.XiaWorld.Fight.g_emFightCamp.Player
end
local function each(list,visit)
    for i=0,n(list.Count)-1 do visit(list[i]) end
end
local function escape(value)
    return (value or ""):gsub("[%%\t\r\n]",function(c)return string.format("%%%02X",c:byte())end)
end
local function unescape(s)
    local value=s:gsub("%%(%x%x)",function(h)return string.char(tonumber(h,16))end)
    assert(escape(value)==s,"区域文本编码损坏")
    return value
end
local function bit(v) return v and "1" or "0" end
local function flags(array)
    local bits={}
    for i=0,n(array.Length)-1 do bits[#bits+1]=bit(array[i]) end
    return table.concat(bits)
end
local function setFlags(array,bits)
    assert(n(array.Length)==#bits,"仓库筛选项数量与当前版本不同")
    for i=1,#bits do array[i-1]=bits:sub(i,i)=="1" end
end
local function excluded(set)
    local values={}
    local it=set:GetEnumerator()
    for i=1,n(set.Count) do
        assert(it:MoveNext(),"不能读取仓库排除标签")
        values[i]=n(it.Current)
    end
    table.sort(values)
    return table.concat(values,",")
end
local function cells(a)
    local list={}
    each(a.m_lisGrids,function(key)list[#list+1]=n(key)end)
    table.sort(list)
    return table.concat(list,",")
end
local function snapshot(a,keys)
    local f={a.def.Name,keys,escape(a.Name)}
    if f[1]=="Storage" then
        local r=a.IncludeItemRate
        f[4],f[5],f[6]=tostring(n(a.Priority)),string.format("%.9g",n(r.x)),string.format("%.9g",n(r.y))
        f[7],f[8]=flags(a.IncludeElement),flags(a.IncludeItemQ)
        f[9]=bit(a.onlyFSItem)..bit(a.CanSale)..bit(a.onlyBigFish)
        f[10]=excluded(a.ExcludeItemLable)
    else
        f[4]=escape(a.PlantName)
    end
    return table.concat(f,"\t")
end
function zones:Capture(map)
    local lines={}
    each(manager(map).m_lisAreas,function(a)
        if managed(a) and n(a.m_lisGrids.Count)>0 then lines[#lines+1]=snapshot(a,cells(a)) end
    end)
    table.sort(lines)
    table.insert(lines,1,"ACSZ1\t"..n(map.Size).."\t"..#lines)
    return table.concat(lines,"\n")
end
local function integers(s,signed)
    local result,prev={},nil
    if s=="" then return result end
    for v in (s..","):gmatch("([^,]*),") do
        local i=v:match(signed and "^%-?%d+$" or "^%d+$") and tonumber(v)
        assert(i and i>=-2147483648 and i<=2147483647 and (prev==nil or i>prev),"区域整数列表损坏")
        result[#result+1],prev=i,i
    end
    return result
end
local function finite(s)
    local v=tonumber(s)
    assert(v and v>-math.huge and v<math.huge,"仓库范围损坏")
    return v
end
function zones:Plan(map,payload)
    local mgr=manager(map)
    assert(type(payload)=="string","缺少区域快照")
    local size,count,offset=payload:match("^ACSZ1\t(%d+)\t(%d+)()")
    count=tonumber(count)
    assert(size and tonumber(size)==n(map.Size) and (offset>#payload or payload:sub(offset,offset)=="\n"),"区域地图尺寸或版本不符")
    local plan={map=map,rows={},occupied={},payload=payload}
    for line in payload:sub(offset):gmatch("\n([^\n]*)") do
        local f={}
        for v in (line.."\t"):gmatch("([^\t]*)\t") do f[#f+1]=v end
        assert(kinds[f[1]] and ((f[1]=="Storage" and #f==10) or (f[1]~="Storage" and #f==4)),"区域记录损坏")
        local def=mgr:GetDef(f[1])
        assert(def and def.Name==f[1],"缺少区域定义："..f[1])
        local row={kind=f[1],keys=integers(f[2],false),keyText=f[2],name=unescape(f[3]),line=line}
        assert(#row.keys>0 and table.concat(row.keys,",")==row.keyText,"区域格点损坏")
        for _,key in ipairs(row.keys) do
            assert(map:KeyVaild(key) and not plan.occupied[key],"区域越界或重叠")
            plan.occupied[key]=true
        end
        if row.kind=="Storage" then
            row.priority=tonumber(f[4])
            assert(f[4]:match("^%-?%d+$") and row.priority>=-2147483648 and row.priority<=2147483647,"仓库优先级损坏")
            row.low,row.high=finite(f[5]),finite(f[6])
            row.elements,row.qualities,row.options=f[7],f[8],f[9]
            assert(row.elements:match("^[01]+$") and row.qualities:match("^[01]+$")
                and row.options:match("^[01][01][01]$"),"仓库筛选选项损坏")
            row.labels=integers(f[10],true)
        else
            row.plant=unescape(f[4])
            if row.plant~="" then
                local plant=CS.XiaWorld.ThingMgr.Instance:GetDef(CS.XiaWorld.g_emThingType.Plant,row.plant,true)
                assert(plant and plant.Name==row.plant and plant.Plant,"缺少种植作物："..row.plant)
            end
        end
        plan.rows[#plan.rows+1]=row
    end
    assert(#plan.rows==count,"区域快照数量不符")
    -- Preserve other native zones, including trade areas and non-player stores.
    each(mgr.m_lisAreas,function(a)
        if not managed(a) and a.def and a.def.AreaType=="Building" then
            each(a.m_lisGrids,function(k)assert(not plan.occupied[n(k)],"目标格已有其他专属区域")end)
        end
    end)
    return plan
end
local function configure(a,row)
    if a.Name~=row.name then a:ChangeName(row.name) end
    if row.kind~="Storage" then a.PlantName=row.plant; return end
    a.Priority=row.priority
    a.IncludeItemRate=CS.UnityEngine.Vector2(row.low,row.high)
    setFlags(a.IncludeElement,row.elements)
    setFlags(a.IncludeItemQ,row.qualities)
    a.onlyFSItem=row.options:sub(1,1)=="1"
    a.CanSale=row.options:sub(2,2)=="1"
    a.onlyBigFish=row.options:sub(3,3)=="1"
    a.ExcludeItemLable:Clear()
    for _,id in ipairs(row.labels) do a.ExcludeItemLable:Add(id) end
    a:UpdateStorageCharValue()
end
local function removeArea(mgr,area)
    -- Storage already detaches its items and schedules carrying them in
    -- OnRemoveGird. Keep that native behavior when replacing a stockpile.
    if area.def.Name=="Storage" then mgr:RemoveArea(area);return end
    -- A removed PlantSpace can stay registered until the native destruction
    -- queue runs. PickOutThing needs its parent area for lock notifications.
    -- Release the occupant while the area is live, without moving the thing.
    each(area.m_lisSpace,function(space)
        local occupant=space.CurThing
        if occupant and occupant.IsValid then
            assert(space.ParentArea==area and occupant.SpaceThing==space,
                "区域「"..area.Name.."」的格子 "..n(space.Key).." 与占用物关联不符")
            local reserved=n(space.Lock:GetOwerCout(n(occupant.ID)))
            space:PickOutThing(reserved)
            assert(not space.CurThing and not occupant.SpaceThing,
                "未能释放区域「"..area.Name.."」的格子 "..n(space.Key))
        end
    end)
    mgr:RemoveArea(area)
end

function zones:Clear(map)
    local mgr=manager(map)
    local remove={}
    each(mgr.m_lisAreas,function(a) if managed(a) then remove[#remove+1]=a end end)
    for _,a in ipairs(remove) do removeArea(mgr,a) end
    return true
end
function zones:Apply(map,plan)
    local mgr=manager(map)
    assert(plan.map==map,"区域回放地图已切换")
    local desired,existing,remove={},{},{}
    for _,row in ipairs(plan.rows) do desired[row.kind.."\t"..row.keyText]=true end
    each(mgr.m_lisAreas,function(a)
        if managed(a) then
            local key=a.def.Name.."\t"..cells(a)
            if desired[key] and not existing[key] then existing[key]=a else remove[#remove+1]=a end
        end
    end)
    for _,a in ipairs(remove) do removeArea(mgr,a) end
    for _,row in ipairs(plan.rows) do
        local a=existing[row.kind.."\t"..row.keyText]
        if not a then
            local def=mgr:GetDef(row.kind)
            for _,key in ipairs(row.keys) do assert(not mgr:CheckType(key,def.AreaType),"格点已有其他区域："..key) end
            a=assert(mgr:MustCreateArea(row.kind),"不能创建区域："..row.kind)
            local ok,err=pcall(function()
                configure(a,row)
                for _,key in ipairs(row.keys) do a:AddGrid(key); assert(a:GridInArea(key),"不能添加区域格点："..key) end
            end)
            if not ok then removeArea(mgr,a);error(err) end
        elseif snapshot(a,row.keyText)~=row.line then
            configure(a,row)
        end
    end
    return true
end
function zones:Verify(map,plan)
    return plan.map==map and self:Capture(map)==plan.payload
end
