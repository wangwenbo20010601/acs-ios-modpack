-- Use the native, already-open result window and leave settlement to the game.
local game = GameMain:GetMod("ACSQuenchGame")
local rounds, badSave, windowType = {}, nil, nil

local function result(status, message) return {status=status, message=message} end
local function body(npc)
    if not npc or npc.IsPlayerThing ~= true then return end
    local properties = npc.PropertyMgr
    if not properties or not properties.Practice then return end
    return properties.Practice.BodyPracticeData, properties.BodyData
end

local function partInfo(p)
    local d=p and p.def
    if not d or type(d.Name)~="string" or d.Name=="" or d.CantPractice~=0 then return end
    local kind=tostring(d.Kind)
    if kind=="Virtual" or kind=="Meridian" then return end
    return {id=d.Name,partName=d.Name,name=d.DisplayName or d.Name,kind=kind,baseCache=d.BPQLabelBaseCache}
end

local function parts(npc)
    local bp, anatomy=body(npc)
    if not bp or not anatomy or not anatomy.BodyRoot then return nil,"请选中本门体修弟子。" end
    local found,seen={},{}
    local function visit(p)
        if not p or seen[p] then return end
        seen[p]=true
        local data=partInfo(p)
        if data then found[#found+1]=data end
        local children=p.Child
        if children then for i=0,children.Count-1 do visit(children[i]) end end
    end
    visit(anatomy.BodyRoot)
    return found
end

local function levels(bp,id)
    local values={}
    local data=bp:GetQuenchingData(id)
    local labels=data and data.ls
    if labels then
        for i=0,labels.Count-1 do
            local key=labels[i].n
            values[key]=bp:GetPartLabelLevel(id,key)
        end
    end
    return values
end
function game:Parts(npc)
    local ok,value,why=pcall(parts,npc)
    if ok then return value,why end
    return nil,"手机未提供部位列表。"
end
function game:Levels(npc,id)
    local ok,value=pcall(function()
        local bp,anatomy=body(npc)
        return bp and anatomy:GetPart(id) and levels(bp,id)
    end)
    if ok and value then return value end
    return nil,"无法读取该部位的实际层数。"
end

local function stopLoop(q)
    if q and q.loop then q.loop=false end
end

local function planError(catalog,bp,part,targets,values,possible,basic)
    if not basic or not possible then return "当前方法或部位的词条池未获确认。" end
    local slots,groups={},{}
    local function add(id)
        if slots[id] then return true end
        local d=catalog:Get(id)
        if not d then
            d=CS.XiaWorld.PracticeMgr.Instance:GetBodyQuenchingLabelDef(id)
            if not d then return false end
            d={group=d.Group}
        end
        local group=d.group
        if group and group~="" then
            if groups[group] and groups[group]~=id then return false end
            groups[group]=id
        end
        slots[id]=true
        return true
    end
    for id in pairs(values) do
        if not add(id) then return "已有词条的互斥组无法确认。" end
    end
    if not add(basic) then return "百炼词条与现有词条冲突。" end
    for _,t in ipairs(targets) do
        local d=catalog:Get(t.id)
        if not d or type(t.level)~="number" or t.level<1 or t.level>d.max then
            return "目标层数超出词条上限。"
        end
        if (values[t.id] or 0)<t.level and not possible[t.id] then
            return "当前部位、方法与精华不能获得目标词条："..d.name
        end
        if not add(t.id) then return "词条互斥："..d.name end
    end
    local needed=0
    for _ in pairs(slots) do needed=needed+1 end
    if needed>bp:GetPartMaxLabelCount(part.id) then return "该部位的词条槽位不足。" end
end

local function complete(targets,values,card,basic)
    for _,t in ipairs(targets) do
        local count=values[t.id] or 0
        if card and card.Label==t.id then count=count+card.Lv end
        if basic and basic.Label==t.id then count=count+basic.Lv end
        if count<t.level then return false end
    end
    return true
end

local function choose(targets,values,cards,bp,id)
    local manual=false
    for _,t in ipairs(targets) do
        if (values[t.id] or 0)<t.level then
            local best
            for i=0,cards.Count-1 do
                local c=cards[i]
                if c.Label==t.id and c.Lv>0 and (not best or c.Lv>best.Lv) then best=c end
            end
            if best then
                if bp:CheckAddLabel(id,best.Label)==0 then return best end
                manual=true
            end
        end
    end
    return nil,manual
end

local function getWindow()
    local cls=CS.Wnd_BodyRollLabel
    if not cls then return nil end
    if windowType~=cls then
        if xlua and xlua.private_accessible then pcall(xlua.private_accessible,cls) end
        windowType=cls
    end
    return cls.Instance
end

-- The game may settle a filtered draw inside ShowData without displaying it.
-- Do not let that synchronous path charge another batch while Lua cannot
-- inspect intermediate levels. Restore the player's loop only on the same
-- still-pending task if this call returned control before the batch closed.
local function resumePendingLoop(bp,id,q,wasLoop,targets)
    if wasLoop and bp:GetDoingQuenching(id)==q and q.seeds and q.seeds.Count>0
       and not complete(targets,levels(bp,id)) then
        q.loop=true
    end
end

local function step(npc,id,targets,settings)
    if badSave~=nil then return result("unsupported","本存档的选卡记录无法读取，请手动选卡。") end
    local bp,anatomy=body(npc)
    local part=bp and partInfo(anatomy:GetPart(id))
    if not part or part.id~=id or type(targets)~="table" or #targets==0 then
        return result("blocked","该弟子、部位或计划已变化。")
    end
    local q=bp:GetDoingQuenching(id)
    local values=levels(bp,id)
    local key=tostring(npc.ID)..":"..id
    if q then
        if q.part~=id then return result("blocked","任务部位不符。") end
        local method=CS.XiaWorld.PracticeMgr.Instance:GetBodyQuenchingMethodDef(q.method)
        if not method or q.yishan or method.CantLoop~=0 or method.SpecialFlag=="REBUILD" or method.SpecialFlag=="RESET" or method.SpecialFlag=="YISHAN" then
            return result("blocked","特殊淬炼请按原版操作。")
        end
    end
    if complete(targets,values) then
        stopLoop(q)
        return result("done","目标已达标，该部位不再续开下一轮。")
    end
    if not q then return result("waiting","请用原版界面开始此部位的普通淬炼。") end
    local catalog=GameMain:GetMod("ACSQuenchCatalog",true)
    local basic=catalog:BaseId(id,part.kind,part.baseCache)
    local possible=catalog:Reachable(id,part.kind,part.baseCache,q.method,q.item)
    local why=planError(catalog,bp,part,targets,values,possible,basic)
    if why then
        stopLoop(q)
        return result("blocked",why.." 已停止续炼，请更换计划或精华。")
    end
    local window=getWindow()
    if not window and windowType then
        return result("waiting","请打开原生淬体选卡窗口。")
    end
    if not window or type(window.isShowing)~="boolean" then
        stopLoop(q)
        return result("unsupported","此版本未开放原生选卡窗口，请手动选择。")
    end
    if not window.isShowing then return result("waiting","等待游戏打开选卡窗口。") end
    if window.npc~=npc or window.QData~=q or window.justData~=false then
        return result("waiting","等待该弟子当前部位的原生选卡窗口。")
    end
    if window.isTop==false then return result("waiting","请先处理上方窗口。") end
    if window.isTop~=true and CS.FairyGUI.GRoot.inst:GetTopWindow()~=window then
        return result("waiting","等待选卡窗口位于最上层。")
    end
    local seeds,cards=q.seeds,window.Labels
    if not seeds or seeds.Count<1 or not cards or cards.Count<2 or type(window.OnOK)~="function" then
        stopLoop(q)
        return result("blocked","无法核对本轮选卡，请手动选择。")
    end
    local original=cards[0]
    if original.Label~=basic or type(original.Lv)~="number" or original.Lv<1 then
        stopLoop(q)
        return result("blocked","本轮首张卡与部位百炼不符，请手动选择。")
    end
    local head=seeds[0]
    if type(head)~="number" then
        stopLoop(q)
        return result("blocked","无法确认当前已付费轮次。")
    end
    local record=rounds[key]
    if not record or record.seed~=head or record.count~=seeds.Count or record.method~=q.method or record.item~=(q.item or "") then
        record={seed=head,count=seeds.Count,method=q.method,item=q.item or "",used=0}
        rounds[key]=record
    end
    if record.locked then return result("blocked","本轮已交由游戏处理，请在原生窗口确认。") end
    local choice,manual=choose(targets,values,cards,bp,id)
    if manual and not choice then
        stopLoop(q)
        return result("blocked","本轮的目标需要游戏确认，已停止续炼，请手动选卡。")
    end
    local weakBasic=choice and #targets==1 and targets[1].id==basic and choice.Lv<8
    local allowed=math.max(0,math.min(3,math.floor(settings.rerolls or 0)))
    if (not choice or weakBasic) and record.used<allowed and type(window.ShowData)=="function" then
        -- Rebuild the same paid round. Never add/remove seeds or grant labels.
        -- A fixed next seed means reloading cannot obtain an extra set of candidates.
        local nextSeed=(head+1000000000+104729)%1999999999-1000000000
        record.used=record.used+1
        record.locked=true
        local wasLoop=q.loop
        stopLoop(q)
        local ok=pcall(function()
            seeds[0]=nextSeed
            assert(seeds[0]==nextSeed)
            record.seed=nextSeed
            window:ShowData()
        end)
        if not ok then
            stopLoop(q)
            return result("blocked","原生刷新未能确认，已停止续炼。请手动处理本轮。")
        end
        if q.seeds==seeds and seeds.Count==record.count and seeds[0]==nextSeed and window.isShowing and window.QData==q and window.Labels==cards then
            stopLoop(q)
            return result("blocked","原生窗口未更新候选，已停止续炼。请手动处理本轮。")
        end
        resumePendingLoop(bp,id,q,wasLoop,targets)
        record.locked=false
        return result("rerolled","原版已处理第 "..record.used.." 次刷新。")
    end
    choice=choice or original
    -- OnOK validates the chosen card only. A capped *bonus* base card does
    -- not make a different, otherwise eligible target require confirmation.
    if bp:CheckAddLabel(id,choice.Label)~=0 then
        stopLoop(q)
        return result("blocked","该选择需要游戏确认，已停止续炼，请手动处理本轮。")
    end
    -- OnOK consumes one seed and also awards card zero. Prevent the native
    -- end-of-batch repeat from charging another round when this pick finishes.
    local finishing=complete(targets,values,choice,original)
    local guard=q.loop and (finishing or seeds.Count>1)
    if guard then stopLoop(q) end
    record.locked=true
    local ok=pcall(window.OnOK,window,choice,nil)
    if not ok then
        stopLoop(q)
        return result("blocked","选卡结果未能确认，已停止续炼；不会重试该次结算。")
    end
    if complete(targets,levels(bp,id)) then
        stopLoop(bp:GetDoingQuenching(id))
        return result("done","实际词条层数已达标，该部位不再续炼。")
    end
    if window.isShowing and window.QData==q and seeds.Count==record.count and seeds[0]==head then
        stopLoop(q)
        return result("blocked","原生窗口尚未消费本轮，请手动确认。")
    end
    resumePendingLoop(bp,id,q,guard and not finishing,targets)
    return result("picked","已交由游戏结算本轮选卡。")
end

function game:Step(npc,id,targets,settings)
    local ok,value=pcall(step,npc,id,targets,settings)
    if ok then return value end
    return result("unsupported","此版本未提供所需的淬体接口，请改用原版选卡。")
end

function game:Reset() windowType=nil end
function game:OnSave()
    if badSave~=nil then return badSave end
    local data={}
    for key,r in pairs(rounds) do
        data[key]={seed=r.seed,count=r.count,method=r.method,item=r.item,used=r.used,locked=r.locked}
    end
    return {version=1,rounds=data}
end
function game:OnLoad(data)
    self:Reset()
    rounds,badSave={},nil
    if data==nil then return end
    if type(data)=="table" and data.version==1 and type(data.rounds)=="table" then
        for key,r in pairs(data.rounds) do
            if type(key)~="string" or type(r)~="table" or type(r.seed)~="number" or type(r.count)~="number" or type(r.method)~="string" or type(r.item)~="string" or type(r.used)~="number" or r.used<0 or r.used>3 or r.used~=math.floor(r.used) or (r.locked~=nil and type(r.locked)~="boolean") then
                rounds,badSave={},data
                return
            end
            rounds[key]={seed=r.seed,count=r.count,method=r.method,item=r.item,used=r.used,locked=r.locked}
        end
    else
        badSave=data
    end
end
function game:OnLeave() self:OnLoad(nil) end
function game:NeedSyncData() return true end
function game:OnSyncSave() return self:OnSave() end
function game:OnSyncLoad(data) self:OnLoad(data) end
