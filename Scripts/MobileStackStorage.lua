local storage=GameMain:GetMod("ACSStackStorage")
local name="StorageSpace"
local ordinaryLimit=9999
local modified

local function num(v)
    return type(v)=="number" and v or Lib.ToNumber(v)
end

local function visit(list,fn)
    if list then for i=0,num(list.Count)-1 do fn(list[i]) end end
end

local function ordinary(space)
    return space and space.IsValid and space.def and space.def.Name==name
end

-- An occupied tile reserves its contents under the item's own ID. Other
-- owners can already have incoming carry jobs. Count each reservation once.
local function reserved(space)
    local lock=space.Lock
    local item=space.CurThing
    local total=lock and num(lock.LockCount) or 0
    if item then
        local count=num(item.Count)
        local own=lock and num(lock:GetOwerCout(num(item.ID))) or 0
        return math.max(total,count+total-own),item.def.Name
    end
    return total,space.LockThingDefName
end

function storage:ReservedLimits()
    local e=CS.XiaWorld
    local mgr=e.ThingMgr.Instance
    local floors={}
    if mgr then visit(mgr:GetThingList(e.g_emThingType.Space),function(s)
        if ordinary(s) then
            local need,id=reserved(s)
            if id and id~="" and need>0 then floors[id]=math.max(floors[id] or 0,need) end
        end
    end) end
    return floors
end

function storage:CheckLimit(def,target)
    if target>=num(def.MaxStack) then return true end
    local e=CS.XiaWorld
    local list=e.ThingMgr.Instance:GetThingList(e.g_emThingType.Space)
    local largest=0
    visit(list,function(s)
        if ordinary(s) then
            local need,id=reserved(s)
            if id==def.Name or not id or id=="" then largest=math.max(largest,need) end
        end
    end)
    if largest>target then
        return false,"普通仓格已存和已预约搬入的物品合计最多 "..largest.." 个。请等搬运结束或拆堆后再降低上限。"
    end
    return true
end

function storage:Release()
    if modified and num(modified.def.MaxStack)==modified.value then
        modified.def.MaxStack=modified.base
    end
    modified=nil
end

function storage:Refresh()
    local e=CS.XiaWorld
    local mgr=e.ThingMgr.Instance
    if not mgr then return end
    local kinds=e.g_emThingType
    local def=mgr:GetDef(kinds.Space,name,true)
    if not def or def.Name~=name then return end
    if modified and modified.def~=def then self:Release() end
    local current=num(def.MaxStack)
    local base=modified and modified.value==current and modified.base or current
    local cap=math.max(ordinaryLimit,base)
    local slots,cells={},{}
    local world=e.WorldMgr.Instance
    local loading=not world or world.IsLoading
    visit(mgr:GetThingList(kinds.Space),function(s)
        if ordinary(s) and s.def==def then
            slots[#slots+1]=s
            cap=math.max(cap,(reserved(s)))
            if s.map then
                cells[s.map]=cells[s.map] or {}
                cells[s.map][num(s.Key)]=true
            end
        end
    end)
    -- Before ThingMgr.AfterLoad, a loaded ground item and a storage tile may
    -- share the same key before their CurThing / SpaceThing links are rebuilt.
    visit(mgr:GetThingList(kinds.Item),function(t)
        if t and t.IsValid and t.AtG and cells[t.map] and cells[t.map][num(t.Key)] then
            cap=math.max(cap,num(t.Count))
        end
    end)
    local updates={}
    for _,s in ipairs(slots) do
        local lock=s.Lock
        if lock then
            local want=cap
            local itemDef=s.CurThing and s.CurThing.def or s.LockThingDef
            if itemDef then want=math.min(cap,num(itemDef.MaxStack)) end
            -- The loader reconnects items and carry jobs in separate steps.
            -- Never shrink a live reservation while those links are incomplete.
            want=math.max(want,(reserved(s)))
            local total=num(lock.ToltalCount)
            if total~=want then
                local locked=num(lock.LockCount)
                local changed=(want>locked)~=(total>locked)
                updates[#updates+1]={space=s,lock=lock,old=total,want=want,
                    area=changed and not loading and s.ParentArea,available=want>locked}
            end
        end
    end
    local touched,changedIndex=0,false
    local function index(u,available)
        if u.area then
            changedIndex=true
            if available then u.area:SpaceFree(u.space) else u.area:SpaceFull(u.space) end
        end
    end
    local ok,why=pcall(function()
        if current~=cap then
            def.MaxStack=cap
            assert(num(def.MaxStack)==cap,"普通仓库未接受新的容量")
        end
        -- A direct capacity update preserves the item lock and in-flight job
        -- owners. SpaceThing.UpdateLock would release and re-acquire the item.
        for i,u in ipairs(updates) do
            touched=i
            u.lock:ChangeTotalCount(u.want,true)
            assert(num(u.lock.ToltalCount)==u.want,"仓格容量更新失败")
            -- FindStorageSpace consults AreaBase's free-space index before
            -- inspecting the lock. The loader builds that index independently.
            index(u,u.available)
        end
        if changedIndex then e.AreaMgr.ClearStorageItemCharCache() end
    end)
    if not ok then
        for i=touched,1,-1 do
            local u=updates[i]
            local rollback=math.max(u.old,num(u.lock.LockCount))
            if num(u.lock.ToltalCount)~=rollback then u.lock:ChangeTotalCount(rollback,true) end
            index(u,not u.available)
        end
        if changedIndex then e.AreaMgr.ClearStorageItemCharCache() end
        if num(def.MaxStack)==cap and current~=cap then def.MaxStack=current end
        error(why)
    end
    modified=cap~=base and {def=def,base=base,value=cap} or nil
    return true
end
