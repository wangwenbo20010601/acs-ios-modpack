local limits=GameMain:GetMod("ACSStackLimits")
local defaults={Item_Wheat=9999,Item_Shit=9999}
local choices,changed={},{}
local maximum=9999
local function storage()
    return GameMain:GetMod("ACSStackStorage",true)
end

local function num(value)
    return type(value)=="number" and value or Lib.ToNumber(value)
end

local function remote(item)
    if item.IsInRemote then return true end
    local tags=item.TagData
    return tags and tags.CheckTag and (num(tags:CheckTag("_Remote")) or 0)>0
end

local function native()
    local e=CS.XiaWorld
    return e.ThingMgr and e.ThingMgr.Instance,e.g_emThingType and e.g_emThingType.Item
end

local function definition(which)
    local mgr,kind=native()
    if not mgr or not kind then return end
    if type(which)=="string" then
        local def=mgr:GetDef(kind,which,false)
        if def and def.Name==which then return def end
    elseif which and which.IsValid and which.ThingType==kind and which.AtG
        and not remote(which) and which.map==CS.XiaWorld.World.Instance.map and not which.IsFaBao and not which.IsArt then
        return which.def
    end
end

local function baseline(def)
    local entry=changed[def.Name]
    if entry and entry.def==def then return entry.base end
    return num(def.MaxStack)
end
local function normal(def)
    return defaults[def.Name] or baseline(def)
end

-- Every map and holder uses one native ThingDef for this item name.
local function write(def,value)
    local key=def.Name
    local before=num(def.MaxStack)
    if before==value then return end
    local old=changed[key]
    if not old or old.def~=def then old={def=def,base=before} end
    def.MaxStack=value
    assert(num(def.MaxStack)==value,"游戏没有接受新的堆叠上限")
    old.value=value
    changed[key]=old
end
local function release()
    for _,entry in pairs(changed) do
        -- Another mod may have since replaced or edited this native definition.
        pcall(function()
            if num(entry.def.MaxStack)==entry.value then entry.def.MaxStack=entry.base end
        end)
    end
    changed={}
end
local function valid(n)
    return type(n)=="number" and n>=1 and n<=maximum and n==math.floor(n)
end

function limits:GetLimit(which)
    local def=definition(which)
    if def and (normal(def)>1 or choices[def.Name]) then return num(def.MaxStack) end
end

-- Used by TouchStackMove's standalone default for ordinary dung.
function limits:DungLimit() return choices.Item_Shit or defaults.Item_Shit end

function limits:SetLimit(which,value)
    local ok,result,message=pcall(function()
        local def=definition(which)
        if not def or (normal(def)<=1 and not choices[def.Name]) then return false,"请选择可堆叠的普通物品。" end
        if value~=nil and not valid(value) then return false,"请输入 1 至 9999 的整数。" end
        local target=value or normal(def)
        local mgr,kind=native()
        local all=mgr:GetThingList(kind)
        assert(all,"无法核对已有物品数量")
        local largest=0
        for i=0,num(all.Count)-1 do
            local item=all[i]
            if item and item.IsValid and item.def and not remote(item) and item.def.Name==def.Name then
                largest=math.max(largest,num(item.Count))
            end
        end
        if largest>target then
            return false,"已有一堆含 "..largest.." 个。请先拆到每堆不超过 "..target.." 个，再调整上限。"
        end
        local warehouse=storage()
        if warehouse then
            local safe,why=warehouse:CheckLimit(def,target)
            if not safe then return false,why end
        end
        local old=num(def.MaxStack)
        write(def,target)
        if warehouse then
            local refreshed,why=pcall(warehouse.Refresh,warehouse)
            if not refreshed or why==false then
                write(def,old)
                pcall(warehouse.Refresh,warehouse)
                error(refreshed and "仓位上限未能更新" or why)
            end
        end
        choices[def.Name]=value
        return true,(def.ThingName or def.Name).."每堆上限已设为 "..target.."，随本局存档保存。"
    end)
    if not ok then return false,"无法设置堆叠上限："..tostring(result) end
    return result,message
end

local function apply(preserveStacks)
    local mgr,kind=native()
    if not mgr or not kind or type(mgr.GetDef)~="function" then return end
    local targets={}
    for id,cap in pairs(defaults) do targets[id]=cap end
    for id,cap in pairs(choices) do targets[id]=cap end
    if preserveStacks and type(mgr.GetThingList)=="function" then
        -- ThingMgr.AfterLoad truncates oversized stacks. LuaMgr.AfterLoad runs
        -- first and can protect the quantities that actually exist in older saves.
        local all=mgr:GetThingList(kind)
        if all then for i=0,num(all.Count)-1 do
            local item=all[i]
            if item and item.IsValid and item.def and not remote(item) then
                local def=item.def
                local qty=num(item.Count)
                local want=targets[def.Name] or num(def.MaxStack)
                if qty>want then targets[def.Name]=qty end
            end
        end end
        local warehouse=storage()
        if warehouse and type(warehouse.ReservedLimits)=="function" then
            for id,quantity in pairs(warehouse:ReservedLimits()) do
                local def=mgr:GetDef(kind,id,false)
                if def and def.Name==id and quantity>(targets[id] or num(def.MaxStack)) then
                    targets[id]=quantity
                end
            end
        end
    end
    for id,cap in pairs(targets) do
        local def=mgr:GetDef(kind,id,false)
        if def and def.Name==id then write(def,cap) end
    end
end

local function refreshLoaded()
    local mgr,kind=native()
    if not mgr or not kind or type(mgr.GetDef)~="function" then return end
    apply(true)
    local warehouse=storage()
    if warehouse and type(warehouse.Refresh)=="function" then warehouse:Refresh() end
end

local function readChoices(data)
    local loaded={}
    if type(data)=="table" and type(data.limits)=="table" then
        for k,v in pairs(data.limits) do
            if type(k)=="string" and valid(v) then loaded[k]=v end
        end
    end
    return loaded
end
function limits:OnBeforeInit() release();choices={};apply(false) end
function limits:OnLoad(data) release();choices=readChoices(data);apply(false) end
function limits:OnAfterLoad() refreshLoaded() end
function limits:OnEnter() refreshLoaded() end
function limits:OnLeave()
    local warehouse=storage()
    if warehouse and type(warehouse.Release)=="function" then warehouse:Release() end
    release();choices={}
end
function limits:OnSave()
    local copy={}
    for k,v in pairs(choices) do copy[k]=v end
    return {limits=copy}
end
function limits:NeedSyncData() return true end
function limits:OnSyncLoad(data) self:OnLoad(data);refreshLoaded() end
function limits:OnSyncSave() return self:OnSave() end
