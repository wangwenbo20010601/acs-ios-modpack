local hunt=GameMain:GetMod("ACSWildHunt")
local title="一键击杀小动物"
local jobs, reserved, lastHunter, elapsed = {}, {}, nil, 0
-- Ordinary wildlife only; special beasts and awakened variants have other race IDs.
local wild={Rabbit=true,Chicken=true,Wolf=true,Snake=true,Boar=true,Bear=true,Turtle=true,
    Frog=true,Cat=true,Cattle=true,Tiger=true,Panda=true}
local function validHunter(n)
    return n and n.IsValid and n.ThingType==g_emThingType.Npc and n.IsAlive and not n.IsDeath and not n.IsPuppet
        and n.Camp==g_emFightCamp.Player and n.IsSmartRace and n.map==CS.XiaWorld.World.Instance.map
end
local function animal(n, map)
    return n and n.IsValid and n.ThingType==g_emThingType.Npc and n.IsAlive and not n.IsDeath
        and n.Camp==g_emFightCamp.None and wild[n.RaceDefName] and not n.IsLingShou
        and not n.BrAnimalData and not n.IsPuppet and n.map==map
end
local function find(id) return id and CS.XiaWorld.ThingMgr.Instance:FindThingByID(id) end
local function resetJob(id)
    local job=jobs[id]
    if job then
        for target in pairs(job.targets) do reserved[target]=nil end
        jobs[id]=nil
    end
end
local function tick(id)
    local job,n=jobs[id],find(id)
    if not validHunter(n) or n.map~=job.map then resetJob(id); return end
    if job.active and animal(find(job.active),job.map) then return end
    local nearest,best
    for key in pairs(job.targets) do
        local target=find(key)
        if animal(target,job.map) then
            local a,b=n.Pos,target.Pos
            local distance=(a.x-b.x)^2+(a.z-b.z)^2+(a.y-b.y)^2
            if not best or distance<best then nearest,best=target,distance end
        else
            job.targets[key],reserved[key]=nil,nil
        end
    end
    if nearest then
        job.active=nearest.ID
        n:FightWithOnly(nearest,true,false)
    else
        resetJob(id)
    end
end
local function notify(s) world:ShowMsgBox(s,title) end
local function tickSafely(id)
    if jobs[id] and not pcall(tick,id) then
        resetJob(id)
        notify("本轮狩猎已停止，无法下达原版战斗指令。")
        return false
    end
    return true
end
local function start(n,list)
    if not validHunter(n) then notify("请先点选一名本门弟子。"); return end
    local id=n.ID
    local job=jobs[id] or {targets={},map=n.map}
    local added=0
    if list then
        for i=0,list.Count-1 do
            local t=list[i]
            if animal(t,n.map) and not reserved[t.ID] then
                job.targets[t.ID],reserved[t.ID]=true,id
                added=added+1
            end
        end
    end
    if added==0 then notify("没有可加入的野生小动物。"); return end
    jobs[id]=job
    if tickSafely(id) then notify("已给"..n.Name.."安排 "..added.." 只野生动物，弟子会依次前往狩猎。") end
end
function hunt:All(n)
    if not validHunter(n) then notify("请先点选一名本门弟子。"); return end
    if jobs[n.ID] then
        resetJob(n.ID)
        notify("已取消后续狩猎。已经开始的战斗可用游戏原有指令取消。")
        return
    end
    start(n,CS.XiaWorld.ThingMgr.Instance:GetThingList(g_emThingType.Npc))
end
function hunt:One(n)
    if not n then return end
    start(find(lastHunter),{Count=1,[0]=n})
end
function hunt:Selected()
    local selected=CS.XiaWorld.UILogicMode_Select.Instance.SelectThings
    if selected and selected.Count==1 and validHunter(selected[0]) then self:All(selected[0]); return end
    start(find(lastHunter),selected)
end
local function decorate(_,n)
    if validHunter(n) then
        lastHunter=n.ID
        n:RemoveBtnData(title)
        n:AddBtnData(title,"res/Sprs/ui/icon_hunt","GameMain:GetMod('ACSWildHunt'):All(bind)",
            "让该弟子狩猎本图野生小动物。再次点击可取消后续狩猎。",nil)
    elseif n and animal(n,CS.XiaWorld.World.Instance.map) and validHunter(find(lastHunter)) then
        n:RemoveBtnData("猎杀此动物")
        n:AddBtnData("猎杀此动物","res/Sprs/ui/icon_hunt","GameMain:GetMod('ACSWildHunt'):One(bind)",
            "交给刚选过的本门弟子狩猎。",nil)
    end
end
function hunt:OnEnter()
    GameMain:GetMod("_Event"):RegisterEvent(g_emEvent.SelectNpc,decorate,self)
    local menu=GameMain:GetMod("Jai_HotkeyAdapter",true)
    if menu and menu.register then menu:register("地图工具",title,function() self:Selected() end) end
end
function hunt:OnStep(dt)
    if not next(jobs) then return end
    elapsed=elapsed+(dt or 0)
    if elapsed<0.3 then return end
    elapsed=0
    for id in pairs(jobs) do tickSafely(id) end
end
function hunt:OnLeave()
    GameMain:GetMod("_Event"):UnRegisterEvent(g_emEvent.SelectNpc,self)
    jobs,reserved,lastHunter,elapsed={},{},nil,0
end
