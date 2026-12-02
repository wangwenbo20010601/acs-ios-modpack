local function addAction(thing, ...)
    return (GameMain.ACSAddAction or thing.AddBtnData)(thing, ...)
end

local function removeAction(thing, ...)
    return (GameMain.ACSRemoveAction or thing.RemoveBtnData)(thing, ...)
end

local mod = GameMain:GetMod("ACSQuenchPlan")
local function fresh() return {version = 1, people = {}, rerolls = 3} end
local state, unreadable, elapsed, lastTick = fresh(), nil, 0, nil

local function clone(value)
    if type(value) ~= "table" then return value end
    local copy = {}
    for k,v in pairs(value) do copy[k] = clone(v) end
    return copy
end

local function integer(n, low, high)
    return type(n) == "number" and n >= low and n <= high and n == math.floor(n)
end

local function isArray(t)
    if type(t) ~= "table" then return false end
    local n,count=#t,0
    for i in pairs(t) do
        if not integer(i,1,n) then return false end
        count=count+1
    end
    return count==n
end

local function validSave(data)
    if type(data) ~= "table" or data.version ~= 1 or type(data.people) ~= "table"
        or not integer(data.rerolls,0,3) then return false end
    for id,parts in pairs(data.people) do
        if type(id) ~= "string" or not id:match("^%d+$") or type(parts) ~= "table" then return false end
        for key,plan in pairs(parts) do
            if type(key) ~= "string" or type(plan) ~= "table" or type(plan.enabled) ~= "boolean"
                or not isArray(plan.targets) or #plan.targets == 0 then return false end
            local seen,groups = {},{}
            for i,t in pairs(plan.targets) do
                if not integer(i,1,#plan.targets) or type(t) ~= "table" or type(t.id) ~= "string" or t.id == ""
                    or seen[t.id] or not integer(t.level,1,2147483647) then return false end
                seen[t.id] = true
                local catalog=GameMain:GetMod("ACSQuenchCatalog",true)
                local info=catalog and catalog.Get and catalog:Get(t.id)
                if info then
                    if t.level>info.max then return false end
                    if info.group and info.group~="" then
                        if groups[info.group] then return false end
                        groups[info.group]=true
                    end
                end
            end
        end
    end
    return true
end

local function service(name) return GameMain:GetMod(name, true) end
local function eligible(n)
    return n and n.IsValid and not n.IsDeath and n.Camp == g_emFightCamp.Player and tonumber(n.ID) ~= nil
end
local function partsFor(n)
    local engine = service("ACSQuenchGame")
    if not engine or not engine.Parts then return nil, "手机淬体接口尚未就绪。" end
    local ok,parts,why = pcall(engine.Parts,engine,n)
    if ok and type(parts) == "table" and #parts > 0 then return parts end
    return nil, (ok and why) or "无法读取这名弟子的体修部位。"
end
local function say(text)
    pcall(function() world:ShowMsgBox(text,"淬体计划") end)
end

function mod:GetPlan(npcId,partId)
    local parts = state.people[tostring(npcId)]
    return clone(parts and parts[partId])
end
function mod:Rerolls() return state.rerolls end
function mod:Configure(npc,partId,targets,rerolls)
    if unreadable ~= nil then return false,"计划存档无法识别，已保留原数据。" end
    if not eligible(npc) or not isArray(targets) or not integer(rerolls,0,3) then
        return false,"弟子、目标或重抽次数无效。"
    end
    local parts,reason = partsFor(npc)
    if not parts then return false,reason end
    local part
    for _,v in ipairs(parts) do if v.id == partId then part=v; break end end
    if not part then return false,"部位已经变化，请重新选择。" end
    local catalog = service("ACSQuenchCatalog")
    local allowed,seen,groups = {},{},{}
    for _,item in ipairs(catalog:List(part.partName or part.id,part.kind,part.baseCache)) do
        allowed[item.id]=item
    end
    for i,t in pairs(targets) do
        if not integer(i,1,#targets) or type(t) ~= "table" or not allowed[t.id] or seen[t.id]
            or not integer(t.level,1,allowed[t.id].max) then return false,"目标重复、超出层数或不适用于该部位。" end
        seen[t.id]=true
        local item=allowed[t.id]
        if item.group and item.group~="" then
            if groups[item.group] then
                return false,groups[item.group].." 与 "..item.name.." 在同一部位互斥。"
            end
            groups[item.group]=item.name
        end
    end
    local id=tostring(npc.ID)
    local saved=state.people[id] or {}
    if #targets == 0 then
        saved[partId]=nil
    else
        saved[partId]={targets=clone(targets), enabled=true, status="ready"}
    end
    state.people[id]=next(saved) and saved or nil
    state.rerolls=rerolls
    return true
end

function mod:SetEnabled(npc,partId,enabled)
    if unreadable ~= nil or not eligible(npc) or type(enabled) ~= "boolean" then return false end
    local parts=state.people[tostring(npc.ID)]
    local plan=parts and parts[partId]
    if not plan then return false end
    if enabled then return self:Configure(npc,partId,plan.targets,state.rerolls) end
    plan.enabled,plan.status,plan.message=false,"disabled",nil
    return true
end

function mod:Open(npc)
    if not eligible(npc) then return false end
    if unreadable ~= nil then say("计划存档无法识别，已保留原数据。"); return false end
    local parts,reason=partsFor(npc)
    if not parts then say(reason); return false end
    local editor=service("ACSQuenchEditor")
    local ok,opened=pcall(function() return editor:ShowFor(npc,parts) end)
    if not ok or not opened then say("此版本暂时无法打开淬体计划触屏窗口。"); return false end
    return true
end

local function decorate(_,npc)
    if not eligible(npc) then return end
    removeAction(npc, "淬体计划")
    local body=npc.PropertyMgr and npc.PropertyMgr.Practice and npc.PropertyMgr.Practice.BodyPracticeData
    if not body then return end
    addAction(npc, "淬体计划","res/Sprs/ui/icon_hand","GameMain:GetMod('ACSQuenchPlan'):Open(bind)",
        "按部位安排词条、优先级和目标层数。",nil)
end

function mod:OnEnter()
    service("_Event"):RegisterEvent(g_emEvent.SelectNpc,decorate,self)
end

local function npcById(id)
    local person=CS.XiaWorld.ThingMgr.Instance:FindThingByID(tonumber(id))
    if eligible(person) and tostring(person.ID)==id then return person end
end

local function stepPart(engine,npc,partId,plan)
    local ok,result,why=pcall(engine.Step,engine,npc,partId,plan.targets,{rerolls=state.rerolls})
    local status=ok and type(result)=="table" and result.status
    if status=="done" then
        plan.enabled,plan.status,plan.message=false,"done",nil
        return true
    end
    if not status or status=="blocked" or status=="unsupported" then
        plan.enabled,plan.status=false,"blocked"
        plan.message=(type(result)=="table" and result.message) or (ok and why) or "无法读取或处理原生淬体任务。"
        say(tostring(npc.Name or npc.ID).." 的 "..partId.." 已暂停自动选择。\n"..tostring(plan.message))
    else
        plan.status,plan.message=status,result.message
    end
    return false
end

local function advance()
    local engine=service("ACSQuenchGame")
    if not engine or not engine.Step then return end
    for id,parts in pairs(state.people) do
        local any=false
        for _,plan in pairs(parts) do if plan.enabled then any=true;break end end
        if any then
            local ok,npc=pcall(npcById,id)
            if ok and npc then
                local finished=false
                for partId,plan in pairs(parts) do
                    if plan.enabled and stepPart(engine,npc,partId,plan) then finished=true end
                end
                if finished then
                    for _,plan in pairs(parts) do
                        if plan.enabled or plan.status=="blocked" then finished=false; break end
                    end
                end
                if finished then
                    pcall(function() CS.XiaWorld.MainManager.Instance:Pause(false) end)
                    say(tostring(npc.Name or npc.ID).." 的淬体计划已达标。")
                end
            end
        end
    end
end

local function poll(dt)
    if not next(state.people) then return end
    -- The native roll window can pause the simulation. Render and Step share
    -- one real-time gate so the same native choice is never dispatched twice.
    local ok,now=pcall(function() return CS.UnityEngine.Time.realtimeSinceStartup end)
    if ok and type(now)=="number" then
        if lastTick and now>=lastTick and now-lastTick<0.5 then return end
        lastTick=now
    else
        if type(dt)~="number" or dt<=0 then return end
        elapsed=elapsed+dt
        if elapsed<0.5 then return end
        elapsed=0
    end
    advance()
end
function mod:OnStep(dt) poll(dt) end
function mod:OnRender() poll(nil) end

local function resetTransient()
    elapsed,lastTick=0,nil
    local editor=service("ACSQuenchEditor")
    if editor and editor.Close then pcall(editor.Close,editor) end
    local engine=service("ACSQuenchGame")
    if engine and engine.Reset then pcall(engine.Reset,engine) end
end
function mod:OnSave()
    if unreadable ~= nil then return clone(unreadable) end
    return clone(state)
end
function mod:OnLoad(data)
    resetTransient()
    state,unreadable=fresh(),nil
    if data~=nil then
        if validSave(data) then state=clone(data) else unreadable=clone(data) end
    end
end
function mod:NeedSyncData() return true end
function mod:OnSyncSave() return self:OnSave() end
function mod:OnSyncLoad(data) self:OnLoad(data) end
function mod:OnLeave()
    local events=service("_Event")
    if events then events:UnRegisterEvent(g_emEvent.SelectNpc,self) end
    self:OnLoad(nil)
end
