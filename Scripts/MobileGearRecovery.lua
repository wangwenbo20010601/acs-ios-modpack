local mod=GameMain:GetMod("ACSGearRecovery")
local equipCommand="EquipItem"
local enabled=true
local pending={}
local elapsed=0
local lastError

local function number(value)
    if type(value)=="number" then return value end
    if value~=nil then return Lib.ToNumber(value) end
end

local function currentMap()
    local x=CS.XiaWorld
    local w=x.World.Instance
    if w and not GameMain:IsLoading()
        and (w.GameMode==x.g_emGameMode.Normal or w.GameMode==x.g_emGameMode.HardCore) then
        return w.map
    end
end

local function resident(n,map)
    return n and n.IsValid and n.map==map and n.ThingType==g_emThingType.Npc
        and n.IsPlayerThing and n.IsSmartRace and not n.IsVistor and not n.IsRent
        and not n.IsPuppet and not n.IsZombie
end

local function incapacitated(n)
    if n.IsDeath or n.IsCorpse or n.IsLingering then return true end
    local state=CS.XiaWorld.g_emNpcHealthState
    return n:CheckHealthState(state.Downed) or n:CheckHealthState(state.Coma) or n:CheckHealthState(state.Dying)
end

local function report(err)
    local message=tostring(err)
    if message==lastError then return end
    lastError=message
    print("[ACSGearRecovery] "..message)
end

local function isWeapon(n,item)
    return item and item.IsValid and item.ThingType==g_emThingType.Item
        and n:CheckEquipCell(item,false)==CS.XiaWorld.g_emEquipType.Weapon
end

local function weaponRecovery(n,owner)
    local mgr=CS.XiaWorld.ThingMgr.Instance
    for _,record in pairs(pending) do
        if record.owner==owner and not record.superseded then
            -- Saves from older versions stored the exact ID without the slot.
            if record.weapon==nil then record.weapon=isWeapon(n,mgr:FindThingByID(record.item)) or false end
            if record.weapon then return record end
        end
    end
end

local function playerOrder(cmd)
    local ok,selected=pcall(function() return cmd.SelectAddCommand end)
    return ok and selected==true
end

local function activeCommand(n,record,mgr)
    local commands=n:CheckCommand(equipCommand,true)
    local own,count,manual=nil,0,false
    if commands then
        for i=0,number(commands.Count)-1 do
            local cmd=commands[i]
            if cmd and cmd.m_bValid~=false then
                count=count+1
                local target=number(cmd.ItemId)
                if record.command and target==record.item and record.command==number(cmd.ID) then
                    own=cmd
                elseif mgr and target and target>0 and target~=record.item and playerOrder(cmd) then
                    manual=manual or isWeapon(n,mgr:FindThingByID(target))
                end
            end
        end
    end
    return own,count,manual
end

local function manualEquip(n,id)
    local orders=n:CheckCommand(equipCommand,true)
    if orders then
        for i=0,number(orders.Count)-1 do
            local order=orders[i]
            if order and order.m_bValid~=false and number(order.ItemId)==id then
                return playerOrder(order)
            end
        end
    end
    -- The native gear selection can equip directly from the bag.
    if not n.IsSelectByPlayer then return false end
    local x=CS.XiaWorld
    local ok,manual=pcall(function()
        local mode=x.UILogicMgr.Instance:GetCurMode()
        return mode and mode.Mode==x.g_emUILogicMode.IndividualCommand
    end)
    return ok and manual
end

local function onEquip(_,n,objects)
    if not enabled then return end
    local ok,err=pcall(function()
        local map=currentMap()
        if not map or not resident(n,map) or not objects then return end
        if objects.Length and number(objects.Length)<2 then return end
        local action=number(objects[1])
        if action~=1 and action~=3 then return end
        local item=objects[0]
        if not item or not item.IsValid or item.ThingType~=g_emThingType.Item or item.map~=map then return end
        local id,owner=number(item.ID),number(n.ID)
        if not id or id<=0 or not owner or owner<=0 then return end
        if action==1 then
            local equip=n.Equip
            if next(pending)==nil or not equip or item==equip.NormalWeapon or incapacitated(n) or not isWeapon(n,item) then return end
            local record=weaponRecovery(n,owner)
            if record and id~=record.item and manualEquip(n,id) then record.superseded=true end
            return
        end
        -- Unequip is raised after the stock bag drops the real item.
        if not incapacitated(n) or not item.AtG or number(item.EquipByWho)~=0 then return end
        local record=pending[id]
        if record and record.owner==owner and not record.superseded then return end
        local weapon=isWeapon(n,item) or false
        -- A second collapse can drop the temporary weapon while recovery is pending.
        if weapon and weaponRecovery(n,owner) then return end
        pending[id]={owner=owner,item=id,def=item.def.Name,weapon=weapon}
    end)
    if not ok then report(err) end
end

local function cancel(n,record,cmd,count)
    if not cmd then return false end
    local engine=n.JobEngine
    local job=engine and engine.CurJob
    if job and job.CMD==cmd then
        pcall(engine.InterruptJob,engine,"GearRecovery",false,false)
        if engine.CurJob==job then pcall(engine.InterruptJob,engine,"GearRecovery") end
        cmd,count=activeCommand(n,record)
    end
    if cmd then
        -- The common mobile signature cancels by name. Use that only while
        -- our exact command is the sole active order with that name.
        if count==1 then pcall(n.RemoveCommand,n,equipCommand)
        else pcall(cmd.FinishCommand,cmd,true,false,true) end
    end
    local remains=activeCommand(n,record)
    return remains~=nil
end

local function resolve(mgr,map,record)
    local n=mgr:FindThingByID(record.owner)
    local item=mgr:FindThingByID(record.item)
    if not n or not n.IsValid then return false end
    if n.map~=map then return true end
    if not resident(n,map) then return false end
    local cmd,count=activeCommand(n,record)
    if not item or not item.IsValid or item.ThingType~=g_emThingType.Item or item.def.Name~=record.def then
        return cancel(n,record,cmd,count)
    end
    if item.map~=map then return cancel(n,record,cmd,count) end
    -- Losing the same piece again must wait for the new recovery, even
    -- when the stock engine has not removed the interrupted command yet.
    if not enabled or record.superseded then return cancel(n,record,cmd,count) end
    if incapacitated(n) or not n.CanDoAction then return true end
    local equipped=number(item.EquipByWho)
    if equipped and equipped>0 then
        if equipped~=record.owner then return cancel(n,record,cmd,count) end
        return false
    end
    local owner=number(item.Bind2Npc)
    if owner and owner>0 and owner~=record.owner then return cancel(n,record,cmd,count) end
    local equip=n.Equip
    if not equip then return true end
    local slot=n:CheckEquipCell(item,false)
    local types=CS.XiaWorld.g_emEquipType
    if not slot or slot==types.None then return cancel(n,record,cmd,count) end
    record.weapon=slot==types.Weapon
    if record.weapon then
        -- Native combat can equip a temporary weapon first. Let native orders
        -- finish and then recover the original, unless the player chose another.
        if count>(cmd and 1 or 0) then
            local _,_,manual=activeCommand(n,record,mgr)
            if manual then return cancel(n,record,cmd,count) end
        end
    else
        local existing
        if equip.GetEquipReal then existing=equip:GetEquipReal(slot)
        else existing=equip:GetEquip(slot) end
        if existing and existing~=equip.NormalWeapon then return cancel(n,record,cmd,count) end
    end
    if cmd then
        if count>1 or item.ActDisable or item.ActLogicDisable then
            local remains=cancel(n,record,cmd,count)
            return record.weapon or remains
        end
        return true
    end
    record.command=nil
    if count>0 or (n.FightBody and n.FightBody.IsFighting) or item.ActDisable or item.ActLogicDisable then
        return true
    end
    if n.Bag and n.Bag:ItemInBag(item) then
        return not n:EquipItem(item,slot)
    end
    local held=number(item.InWhoseHand)
    if not item.AtG or item.IsInRemote or (held and held>0) or (number(item.FreeCount) or 0)<1 then return true end
    local path=CS.XiaWorld.g_emPathEndMode.Touch
    if number(map:CheckPath(n,number(item.Key),path,false,true,true))<=0 then return true end
    -- Native JobEquipItem reserves this item, takes the disciple to its grid,
    -- then runs the game's pickup and equipment actions.
    local order=n:AddCommand(equipCommand,item)
    if order then record.command=number(order.ID) end
    return true
end

function mod:AutomationStatus()
    local count=0
    for _ in pairs(pending) do count=count+1 end
    return "待办 "..count.." 件"..(lastError and " · 本局有过拾取异常" or " · 按原物品编号找回")
end

function mod:IsEnabled() return enabled end

function mod:Toggle()
    enabled=not enabled
    elapsed=1
    return enabled
end

function mod:OnStep(dt)
    if next(pending)==nil then return end
    elapsed=elapsed+(dt or 0)
    if elapsed<1 then return end
    elapsed=0
    local map=currentMap()
    if not map then return end
    local mgr=CS.XiaWorld.ThingMgr.Instance
    for id,record in pairs(pending) do
        local ok,keep=pcall(resolve,mgr,map,record)
        if ok then
            if not keep then pending[id]=nil end
        else
            report(keep)
        end
    end
end

function mod:OnEnter()
    GameMain:GetMod("_Event"):RegisterEvent(g_emEvent.EquipUpdate,onEquip,self)
end

function mod:OnSave()
    local records={}
    for _,r in pairs(pending) do
        records[#records+1]={owner=r.owner,item=r.item,def=r.def,command=r.command,
            weapon=r.weapon,superseded=r.superseded}
    end
    return {enabled=enabled,records=records}
end

function mod:OnLoad(data)
    enabled=type(data)~="table" or data.enabled~=false
    pending,elapsed,lastError={},0,nil
    if type(data)~="table" or type(data.records)~="table" then return end
    for _,r in ipairs(data.records) do
        if type(r)=="table" and type(r.owner)=="number" and r.owner>0
            and type(r.item)=="number" and r.item>0 and type(r.def)=="string" then
            pending[r.item]={owner=r.owner,item=r.item,def=r.def,command=tonumber(r.command),
                weapon=r.weapon,superseded=r.superseded==true}
        end
    end
end

function mod:NeedSyncData() return true end
function mod:OnSyncSave() return self:OnSave() end
function mod:OnSyncLoad(data) self:OnLoad(data) end

function mod:OnLeave()
    GameMain:GetMod("_Event"):UnRegisterEvent(g_emEvent.EquipUpdate,self)
    self:OnLoad(nil)
end
