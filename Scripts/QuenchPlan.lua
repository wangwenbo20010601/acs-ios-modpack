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
local lastFrame,hasActive,resumePaid

local function activePlans()
    if hasActive~=nil then return hasActive end
    for _,parts in pairs(state.people) do
        for _,plan in pairs(parts) do
            if plan.enabled then hasActive=true;return true end
        end
    end
    hasActive=false
    return false
end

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
local function numberId(value)
    local id=tonumber(value)
    if not id and value~=nil and Lib and Lib.ToNumber then
        local ok,number=pcall(Lib.ToNumber,value)
        if ok then id=number end
    end
    if type(id)=="number" and id>0 and id%1==0 then return math.floor(id) end
end
local function field(object,key)
    if object==nil then return end
    local ok,value=pcall(function() return object[key] end)
    if ok then return value end
end
local function personId(n) return numberId(field(n,"ID")) end
local function eligible(n)
    -- Match the base game's and the original mod's ownership check.
    return field(n,"IsPlayerThing")==true and field(n,"IsValid")==true
        and field(n,"IsDeath")~=true and personId(n)~=nil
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
function mod:SetRerolls(value)
    if unreadable~=nil or not integer(value,0,3) then return false end
    state.rerolls=value
    return true
end
function mod:AutomationStatus()
    if unreadable~=nil then return "计划存档无法识别，原数据已保留" end
    local active,blocked,remaining=0,0,0
    for _,parts in pairs(state.people) do
        for _,plan in pairs(parts) do
            if plan.enabled then active=active+1 elseif plan.status=="blocked" then blocked=blocked+1 end
        end
    end
    local engine=service("ACSQuenchGame")
    for _,job in ipairs(engine and engine.PendingParts and engine:PendingParts() or {}) do
        remaining=remaining+job.remaining
        local parts=state.people[job.person]
        local plan=parts and parts[job.id]
        if job.blocked and not (plan and plan.status=="blocked") then blocked=blocked+1 end
    end
    local text=active==0 and "未启用计划" or ("已启用 "..active.." 个部位")
    if remaining>0 then text=text.." · 已消耗精华，剩余 "..remaining.." 张待结算" end
    if blocked>0 then text=text.." · "..blocked.." 个部位需检查" end
    return text
end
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
    hasActive=nil
    state.notices[id]=nil
    state.rerolls=rerolls
    local engine=service("ACSQuenchGame")
    if #targets==0 and engine and engine.StopPaidLoop then pcall(engine.StopPaidLoop,engine,npc,partId) end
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
    local engine=service("ACSQuenchGame")
    if engine and engine.StopPaidLoop then pcall(engine.StopPaidLoop,engine,npc,partId) end
    hasActive=nil
    return true
end

function mod:Open(npc,partId,secretId,secretStage)
    if not eligible(npc) then say("请先选择本门体修弟子。"); return false end
    if unreadable ~= nil then say("计划存档无法识别，已保留原数据。"); return false end
    local parts,reason=partsFor(npc)
    if not parts then say(reason); return false end
    local engine=service("ACSQuenchGame")
    local profile=secretId and engine.SecretProfile and engine:SecretProfile(npc,secretId,secretStage)
    local editor=service("ACSQuenchEditor")
    local ok,opened=pcall(function() return editor and editor:ShowFor(npc,parts,partId,profile) end)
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
        hasActive=nil
        plan.enabled,plan.status,plan.message=false,"done",nil
        return true
    end
    if not status or status=="blocked" or status=="unsupported" then
        hasActive=nil
        plan.enabled,plan.status=false,"blocked"
        plan.message=(type(result)=="table" and result.message) or (ok and why) or "无法读取或处理原生淬体任务。"
        say(tostring(npc.Name or npc.ID).." 的 "..partId.." 已暂停自动选择。\n"..tostring(plan.message))
    else
        plan.status,plan.message=status,result.message
        if status=="picked" and engine.Remaining and engine:Remaining(npc.ID,partId)>0 then
            resumePaid=true
        end
    end
    return false,(status=="picked" or status=="rerolled") and result.moreCards==true
end

local function updateNotice(id,npc,parts,finished)
    if not finished and not state.notices[id] then return end
    for _,plan in pairs(parts) do
        if plan.enabled or plan.status=="blocked" then
            state.notices[id]=nil
            return
        end
    end
    local body=npc.PropertyMgr and npc.PropertyMgr.Practice and npc.PropertyMgr.Practice.BodyPracticeData
    if body and body.DoQuenchingMap then
        local count=body.DoQuenchingMap.Count
        if (type(count)=="number" and count or Lib.ToNumber(count))~=0 then
            state.notices[id]=true
            return
        end
    end
    state.notices[id]=nil
    pcall(function() CS.XiaWorld.MainManager.Instance:Pause(false) end)
    say(tostring(npc.Name or npc.ID).." 的淬体计划已达标。")
end

local function readVisibleRoll(engine)
    if not engine.VisibleRoll then return end
    local ok,npc,id,window=pcall(engine.VisibleRoll,engine)
    if ok then return npc,id,window end
end

local function advanceVisible(engine)
    local npc,partId,window=readVisibleRoll(engine)
    if not npc or type(partId)~="string" then return end
    local id=tostring(personId(npc))
    local parts=state.people[id]
    local plan=parts and parts[partId]
    if not plan or not plan.enabled then return end
    local ok,current=pcall(npcById,id)
    if not ok or current~=npc then return end
    for i=1,32 do
        local finished,moreCards=stepPart(engine,npc,partId,plan)
        if finished then
            updateNotice(id,npc,parts,true)
            break
        end
        if not moreCards then break end
        local nextNpc,nextPart,nextWindow=readVisibleRoll(engine)
        if nextNpc~=npc or nextPart~=partId or nextWindow~=window then break end
    end
    return plan
end

local function advance(engine,skip)
    local function runnable(id,partId,plan)
        return plan~=skip and plan.enabled and (not engine.Remaining or engine:Remaining(id,partId)==0)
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
                        if stepPart(engine,npc,partId,plan) then finished=true end
                    end
                end
                updateNotice(id,npc,parts,finished)
            end
        end
    end
end

local function realtime() return CS.UnityEngine.Time.realtimeSinceStartup end

-- Use one shared frame budget, even with many disciples. Only revisit a
-- waiting window, missing character or interrupted receipt on a slow tick.
local function finishPaid(engine,now)
    local budget=16
    for _,job in ipairs(engine:PendingParts()) do
        if not job.blocked then
            local ok,npc=pcall(npcById,job.person)
            local parts=state.people[job.person]
            local plan=parts and parts[job.id]
            if ok and npc then
                for i=1,job.remaining do
                    if budget==0 then return true end
                    if now and budget<16 then
                        local timed,current=pcall(realtime)
                        if timed and type(current)=="number" and current-now>=0.003 then return true end
                    end
                    budget=budget-1
                    local outcome=engine:FinishPending(npc,job.id,plan,state.rerolls)
                    if not outcome then break end
                    if plan and plan.enabled then
                        plan.status,plan.message=outcome.status,outcome.message
                        if outcome.status=="blocked" then
                            plan.enabled=false
                            hasActive=nil
                        end
                    end
                    if outcome.status=="blocked" then
                        say(tostring(npc.Name or npc.ID).." · "..job.id.."\n"..outcome.message)
                    end
                    if outcome.status~="picked" then break end
                end
            end
        end
    end
    return false
end
local function poll(dt)
    local engine=service("ACSQuenchGame")
    if not engine or not engine.Step then return end
    local active=activePlans()
    local paid=engine.HasPending and engine:HasPending(true)
    if not active and not paid and not next(state.notices) then return end
    local ok,now=pcall(realtime)
    if not ok or type(now)~="number" then now=nil end
    local frameOk,frame=pcall(function() return CS.UnityEngine.Time.frameCount end)
    if not frameOk or type(frame)~="number" then frame=now end
    if frame~=nil and lastFrame==frame then return end
    lastFrame=frame
    -- A visible roll can pause simulation. Handle that plan immediately and
    -- keep the rest of the work on the existing background interval.
    local skip
    if active and (dt==nil or frame~=nil) then skip=advanceVisible(engine) end
    local due=false
    if now then
        due=not lastTick or now<lastTick or now-lastTick>=0.5
        if due then lastTick=now end
    elseif type(dt)=="number" and dt>0 then
        elapsed=elapsed+dt
        due=elapsed>=0.5
        if due then elapsed=0 end
    end
    if paid and (due or resumePaid or skip) then resumePaid=finishPaid(engine,now) end
    if due and (active or next(state.notices)) then
        advance(engine,skip)
    end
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
    local ok,child=pcall(function() return pane:GetChild(name) end)
    return (ok and child) or field(pane,"m_"..name)
end

local function rowPart(tree,index)
    local count=field(tree,"numChildren")
    if type(count)~="number" or not integer(index,0,count-1) then return end
    local ok,row=pcall(function() return tree:GetChildAt(index) end)
    if ok then return field(row,"data") end
end

local function viewedQuenching(w,pane)
    -- Wnd_BodyPractice uses NpcBodyPart values both in the tree nodes and in its rendered rows.
    local tree=nativeChild(pane,"n166")
    local mode=field(field(pane,"m_SelectPart"),"selectedIndex")
    local ok,node=pcall(function() return tree:GetSelectedNode() end)
    local part=(ok and field(node,"data")) or rowPart(tree,field(tree,"selectedIndex"))
    if mode==0 and not part then part=field(w,"SelectPart") end
    local owner=field(part,"Owner")
    local npc=field(w,"npc") or field(w,"Npc")
    if not personId(npc) then
        npc=owner
        if not npc then
            local root=field(tree,"rootNode")
            npc=field(rowPart(root,0),"Owner") or field(rowPart(tree,0),"Owner")
        end
    end
    -- A native row can still be present during a character switch. Never use its
    -- selected part with a different character's window.
    if owner and npc~=owner and personId(npc)~=personId(owner) then return npc end
    if mode==1 then part=nil end
    local id=field(field(part,"def"),"Name")
    local secrets=nativeChild(pane,"n211")
    local secretId=field(w,"SelectSuperPart") or rowPart(secrets,field(secrets,"selectedIndex"))
    if not secretId and xlua and xlua.private_accessible then
        pcall(xlua.private_accessible,CS.Wnd_BodyPractice)
        secretId=field(w,"SelectSuperPart")
    end
    if type(secretId)~="string" or secretId=="_SYS_CORE_" then secretId=nil end
    local levels=secretId and nativeChild(pane,"n264")
    local index=field(levels,"selectedIndex")
    local count=field(levels,"numChildren")
    local stage=type(count)=="number" and integer(index,0,count-1) and index+1 or nil
    return npc,type(id)=="string" and id or nil,secretId,stage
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
            local npc,partId,secretId,secretStage=viewedQuenching(w,pane)
            if not npc then
                say("暂时读不到当前淬体页的弟子。可以点一下部位，或从弟子右侧打开「自动淬体」。")
                return
            end
            mod:Open(npc,partId,secretId,secretStage)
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
        x=math.max(0,math.min(start.x+(start.width-button.width)/2,maxX))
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
    lastFrame,hasActive,resumePaid=nil,nil,nil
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
    if data==nil then return end
    if not validSave(data) then
        unreadable=clone(data)
        return
    end
    state=clone(data)
    state.notices=state.notices or {}
    for _,parts in pairs(state.people) do
        for _,plan in pairs(parts) do
            if plan.status=="blocked" and plan.message=="特殊淬炼请按原版操作。" then
                -- The old check disabled ordinary plans before selection.
                -- The runtime still leaves actual special batches to the game.
                plan.enabled,plan.status,plan.message=true,"ready",nil
            end
        end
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
