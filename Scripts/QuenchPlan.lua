local function addAction(thing, ...)
    return (GameMain.ACSAddAction or thing.AddBtnData)(thing, ...)
end

local function removeAction(thing, ...)
    return (GameMain.ACSRemoveAction or thing.RemoveBtnData)(thing, ...)
end

local mod = GameMain:GetMod("ACSQuenchPlan")
local function fresh() return {version = 1, people = {}, rerolls = 3, notices = {}} end
local state, unreadable, elapsed, lastTick = fresh(), nil, 0, nil
local button,buttonPane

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
    if data.notices~=nil and type(data.notices)~="table" then return false end
    for id,value in pairs(data.notices or {}) do
        if type(id)~="string" or value~=true then return false end
    end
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
local function numberId(id)
    if id==nil then return end
    return tonumber(id) or (Lib and Lib.ToNumber and Lib.ToNumber(id))
end
local function personId(n) return numberId(n and n.ID) end
local function eligible(n)
    return n and n.IsValid and not n.IsDeath and n.Camp == g_emFightCamp.Player and personId(n)~=nil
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
    local parts = state.people[tostring(numberId(npcId))]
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
    local id=tostring(personId(npc))
    local saved=state.people[id] or {}
    if #targets == 0 then
        saved[partId]=nil
    else
        saved[partId]={targets=clone(targets), enabled=true, status="ready"}
    end
    state.people[id]=next(saved) and saved or nil
    state.notices[id]=nil
    state.rerolls=rerolls
    local engine=service("ACSQuenchGame")
    if engine and engine.Retry then engine:Retry(npc,partId) end
    return true
end

function mod:SetEnabled(npc,partId,enabled)
    if unreadable ~= nil or not eligible(npc) or type(enabled) ~= "boolean" then return false end
    local parts=state.people[tostring(personId(npc))]
    local plan=parts and parts[partId]
    if not plan then return false end
    if enabled then return self:Configure(npc,partId,plan.targets,state.rerolls) end
    plan.enabled,plan.status,plan.message=false,"disabled",nil
    return true
end

function mod:Open(npc,partId)
    if not eligible(npc) then say("请先选择本门体修弟子。"); return false end
    if unreadable ~= nil then say("计划存档无法识别，已保留原数据。"); return false end
    local parts,reason=partsFor(npc)
    if not parts then say(reason); return false end
    local editor=service("ACSQuenchEditor")
    local ok,opened=pcall(function() return editor and editor:ShowFor(npc,parts,partId) end)
    if not ok then print("[淬体计划] "..tostring(opened)) end
    if not ok or not opened then say("此版本暂时无法打开淬体计划触屏窗口。"); return false end
    return true
end

local function decorate(_,npc)
    if not eligible(npc) then return end
    removeAction(npc, "淬体计划")
    removeAction(npc, "自动淬体")
    local body=npc.PropertyMgr and npc.PropertyMgr.Practice and npc.PropertyMgr.Practice.BodyPracticeData
    if not body then return end
    if GameMain.ACSAddAction then
        GameMain.ACSAddAction(npc,"自动淬体","res/Sprs/ui/icon_hand","GameMain:GetMod('ACSQuenchPlan'):Open(bind)",
            "按部位保存目标、优先级与层数。")
    else
        addAction(npc, "自动淬体","res/Sprs/ui/icon_hand","GameMain:GetMod('ACSQuenchPlan'):Open(bind)",
            "按部位保存目标、优先级与层数。",nil)
    end
end

function mod:OnEnter()
    service("_Event"):RegisterEvent(g_emEvent.SelectNpc,decorate,self)
end

local function npcById(id)
    local person=CS.XiaWorld.ThingMgr.Instance:FindThingByID(tonumber(id))
    local world=CS.XiaWorld.World and CS.XiaWorld.World.Instance
    if eligible(person) and tostring(personId(person))==id
        and (not world or not world.map or (person.map==world.map and person.AtG)) then return person end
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
    local function runnable(id,partId,plan)
        return plan.enabled or (plan.status=="blocked" and engine.CanRecover and engine:CanRecover(id,partId))
    end
    for id,parts in pairs(state.people) do
        local any=false
        for partId,plan in pairs(parts) do if runnable(id,partId,plan) then any=true;break end end
        if any or state.notices[id] then
            local ok,npc=pcall(npcById,id)
            if ok and npc then
                local finished=false
                for partId,plan in pairs(parts) do
                    if runnable(id,partId,plan) then
                        plan.enabled=true
                        if stepPart(engine,npc,partId,plan) then finished=true end
                    end
                end
                if finished or state.notices[id] then
                    finished=true
                    for _,plan in pairs(parts) do
                        if plan.enabled or plan.status=="blocked" then finished=false; break end
                    end
                end
                if finished then
                    local idle=true
                    local body=npc.PropertyMgr and npc.PropertyMgr.Practice and npc.PropertyMgr.Practice.BodyPracticeData
                    if body and body.DoQuenchingMap then
                        local count=body.DoQuenchingMap.Count
                        idle=(type(count)=="number" and count or Lib.ToNumber(count))==0
                    end
                    state.notices[id]=not idle and true or nil
                    if idle then
                        pcall(function() CS.XiaWorld.MainManager.Instance:Pause(false) end)
                        say(tostring(npc.Name or npc.ID).." 的淬体计划已达标。")
                    end
                elseif state.notices[id] then
                    state.notices[id]=nil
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
local function removeButton()
    if button then pcall(function() button:RemoveFromParent();button:Dispose() end) end
    button,buttonPane=nil,nil
end
local function nativeWindow()
    local cls=CS.Wnd_BodyPractice
    if cls and cls.HasInstance~=false then return cls.Instance end
end

local function nativeChild(pane,name)
    local child=pane:GetChild(name)
    if child then return child end
    local ok,generated=pcall(function() return pane["m_"..name] end)
    if ok then return generated end
end

local function selectedPartId(pane)
    -- The native tree stores the same NpcBodyPart in each row's public data.
    local tree=nativeChild(pane,"n166")
    local index=tree and tree.selectedIndex
    if index==nil or not integer(index,0,tree.numChildren-1) then return end
    local row=tree:GetChildAt(index)
    local part=row and row.data
    return part and part.def and part.def.Name
end

local function drawSettingsButton()
    local w=nativeWindow()
    local pane=w and w.isShowing and not w.isDisposed and w.contentPane
    if button and (not pane or buttonPane~=pane or button.isDisposed or button.parent~=pane) then removeButton() end
    if not pane then return end
    if not button then
        local b=CS.FairyGUI.UIPackage.CreateObject("InGame","WndBnt3").asButton
        b.name,b.title="ACSBodyAutoPlan","自动淬体设置"
        b:SetSize(142,38)
        local function openSettings(context)
            if button~=b or not w.isShowing or w.contentPane~=pane or b.parent~=pane then return end
            if context then context:StopPropagation() end
            local ok,partId=pcall(selectedPartId,pane)
            mod:Open(w.npc,ok and partId or nil)
        end
        local ok,reason=pcall(function()
            b.onClick:Add(openSettings)
            pane:AddChild(b)
        end)
        if not ok then
            b:Dispose()
            error(reason,0)
        end
        button,buttonPane=b,pane
    end
    local start=nativeChild(pane,"n172")
    local maxX,maxY=math.max(0,pane.width-button.width-4),math.max(0,pane.height-button.height-4)
    local x,y=math.min(12,maxX),math.max(0,maxY-8)
    if start then
        x=math.max(0,math.min(start.x,maxX))
        y=start.y+start.height+4
        if y>maxY then y=math.max(0,math.min(start.y-button.height-4,maxY)) end
    end
    if button.x~=x or button.y~=y then button:SetXY(x,y) end
end
function mod:OnRender()
    local ok,reason=pcall(drawSettingsButton)
    if not ok and self.settingsButtonError~=tostring(reason) then
        self.settingsButtonError=tostring(reason)
        print("[自动淬体设置] "..self.settingsButtonError)
    end
    poll(nil)
end

local function resetTransient()
    elapsed,lastTick=0,nil
    removeButton()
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
        if validSave(data) then state=clone(data);state.notices=state.notices or {} else unreadable=clone(data) end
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
