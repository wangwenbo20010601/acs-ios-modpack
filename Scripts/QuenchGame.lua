local game = GameMain:GetMod("ACSQuenchGame")
local rounds, badSave, windowType = {}, nil, nil
local pending, busy = {}, {}
local attemptedFlash,attemptedFlashNotice,storyClass

local function result(status, message) return {status=status, message=message} end
local function number(value)
    if type(value)=="number" then return value end
    if value==nil then return nil end
    return tonumber(value) or (Lib and Lib.ToNumber and Lib.ToNumber(value))
end
local function partKey(npcId,id)
    return tostring(math.tointeger(number(npcId) or 0))..":"..id
end
local function copy(t)
    if type(t)~="table" then return t end
    local out={}
    for k,v in pairs(t) do out[k]=copy(v) end
    return out
end
local function body(npc)
    if not npc or npc.IsPlayerThing ~= true then return end
    local properties = npc.PropertyMgr
    if not properties or not properties.Practice then return end
    return properties.Practice.BodyPracticeData, properties.BodyData
end

local function partInfo(p)
    local d=p and p.def
    if not d or type(d.Name)~="string" or d.Name=="" then return end
    local cantPractice=number(d.CantPractice)
    if not cantPractice or cantPractice>0 then return end
    local catalog=GameMain:GetMod("ACSQuenchCatalog",true)
    local kind=catalog and catalog:PartKind(d.Name,d.Kind)
    if not kind then return end
    local name=d.DisplayName
    if type(name)~="string" or name=="" then name=d.Name end
    -- The native resolver treats an unset live cache as the standard BaseCache.
    return {id=d.Name,partName=d.Name,name=name,kind=kind,baseCache=d.BPQLabelBaseCache or ""}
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
        if children then for i=0,number(children.Count)-1 do visit(children[i]) end end
    end
    visit(anatomy.BodyRoot)
    return found
end

local function levels(bp,id)
    local values={}
    local data=bp:GetQuenchingData(id)
    local labels=data and data.ls
    if labels then
        for i=0,number(labels.Count)-1 do
            local key=labels[i].n
            values[key]=number(bp:GetPartLabelLevel(id,key)) or 0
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

local function requiredLevel(label,stage)
    local ok,values=pcall(function() return label:GetLevelValue() end)
    if ok and values then
        if stage<=number(values.Length) then return math.tointeger(number(values[stage-1])) end
        return
    end
    -- Some mobile wrappers expose the XML field but not GetLevelValue.
    local text=label.Levels
    if type(text)~="string" then return end
    local index=0
    for value in (text..","):gmatch("(.-),") do
        index=index+1
        if index==stage then return math.tointeger(tonumber(value)) end
    end
end

function game:SecretProfile(npc,id,requestedStage)
    if type(id)~="string" or id=="" or id=="_SYS_CORE_" then return end
    local ok,profile=pcall(function()
        local bp=body(npc)
        local secret=bp and bp:GetSuperPartData(id)
        local def=secret and CS.XiaWorld.PracticeMgr.Instance:GetBPSuperPartDef(id)
        if not def or not def.Levels or not def.Parts then return end
        local count=math.tointeger(number(def.Levels.Count))
        local current=math.tointeger(number(secret.Level))
        if not count or count<1 or not current or current<0 then return end
        local stage=math.tointeger(number(requestedStage))
        if not stage or stage<1 or stage>count then stage=math.min(current+1,count) end
        local name=secret.DisName
        if type(name)~="string" or name=="" then return end
        local profile={name=name,stage=stage,parts={}}
        for i=0,number(def.Parts.Count)-1 do
            local part=def.Parts[i]
            local needs={}
            local labels=part.Labels
            for j=0,(labels and number(labels.Count) or 0)-1 do
                local label=labels[j]
                local needed=requiredLevel(label,stage)
                if needed and needed>0 then needs[label.Name]=needed end
            end
            profile.parts[part.Name]=needs
        end
        return profile
    end)
    if ok then return profile end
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
    if needed>number(bp:GetPartMaxLabelCount(part.id)) then return "该部位的词条槽位不足。" end
end

local function complete(targets,values,card,basic)
    for _,t in ipairs(targets) do
        local count=values[t.id] or 0
        if card and card.Label==t.id then count=count+number(card.Lv) end
        if basic and basic.Label==t.id then count=count+number(basic.Lv) end
        if count<t.level then return false end
    end
    return true
end

local function bestCard(cards,id)
    local best,bestLevel
    for i=0,number(cards.Count)-1 do
        local card=cards[i]
        local level=number(card.Lv)
        if card.Label==id and level and level>0 and (not bestLevel or level>bestLevel) then
            best,bestLevel=card,level
        end
    end
    return best
end

local function choose(targets,values,cards,bp,id)
    local manual=false
    for _,t in ipairs(targets) do
        if (values[t.id] or 0)<t.level then
            local best=bestCard(cards,t.id)
            if best then
                if number(bp:CheckAddLabel(id,best.Label))==0 then return best end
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
    if cls.HasInstance~=false then return cls.Instance end
end

local function instantPicker(window,callback)
    local read,previous=pcall(function() return window.im end)
    local changed=read and previous==false and pcall(function() window.im=true end)
    local ok=pcall(callback)
    if changed then pcall(function() window.im=previous end) end
    return ok
end

local function topWindow(window)
    if window.isTop~=nil then return window.isTop==true end
    return CS.FairyGUI.GRoot.inst:GetTopWindow()==window
end

local function translated(text)
    local ok,value=pcall(function() return CS.TFMgr.LuaGet(text) end)
    return ok and type(value)=="string" and value or text
end

local function confirmFlashNotice(npc,part,live)
    if not live or live.part~=part.id or live.yishan~=true then return end
    local cls=CS.Wnd_StorySelect
    local w=cls and cls.Newest
    if not w or w==attemptedFlashNotice or not w.isShowing or not topWindow(w) then return end
    if storyClass~=cls then
        if xlua and xlua.private_accessible then pcall(xlua.private_accessible,cls) end
        storyClass=cls
    end
    if w.fromnpc~=npc or w.clicked or w.title~=translated("淬体") then return end
    local name=npc:GetName()
    local message=translated("{0}在淬炼{1}时，突然感悟到体内远古的血脉被唤醒了。")
        :gsub("{([01])}",function(i) return i=="0" and name or part.name end)
    if w.desc~=message then return end
    local options=w.selectlist
    if not options or number(options.Count)~=1 or options[0]~=translated("知道了") then return end
    local ui=w.UIInfo
    local selection=ui and ui.m_selection
    if selection then
        if selection.enabled==false or number(selection.numChildren)~=1 then return end
        local row=selection:GetChildAt(0)
        if not row or row.visible==false or row.enabled==false or number(row.data)~=0 then return end
        local onClick=selection.onClickItem
        if onClick and type(onClick.Call)=="function" then
            attemptedFlashNotice=w
            onClick:Call(row)
            return true
        end
    end
    if type(w.ClickIndex)~="function" then return end
    attemptedFlashNotice=w
    w:ClickIndex(0)
    return true
end

local function chooseFlash(window,flash,bp,part,live,targets,values)
    local seeds,cards=flash.seeds,window.Labels
    if not topWindow(window) then
        return result("waiting","等待选卡窗口位于最上层。")
    end
    if not seeds or number(seeds.Count)~=1 or attemptedFlash==flash
        or not cards or number(cards.Count)<1 or type(window.OnOK)~="function" then
        return result("waiting","等待原版结算当前选卡。")
    end
    local id=part.id
    local catalog=GameMain:GetMod("ACSQuenchCatalog",true)
    local basic=catalog:BaseId(id,part.kind,part.baseCache)
    if not basic or cards[0].Label~=basic then
        return result("waiting","等待原版确认当前选卡。")
    end
    local choice=choose(targets,values,cards,bp,id) or bestCard(cards,basic)
    if not choice or number(bp:CheckAddLabel(id,choice.Label))~=0 then
        return result("waiting","当前词条需要原版确认。")
    end
    -- The bonus window owns its seed. OnOK pays the native rewards once.
    attemptedFlash=flash
    local ok=instantPicker(window,function() window:OnOK(choice,nil) end)
    if not ok or number(seeds.Count)~=0 then
        return result("waiting","等待原版结算当前选卡。")
    end
    if live and live.part==id and complete(targets,levels(bp,id)) then stopLoop(live) end
    return result("picked","已选择并结算灵光一闪。")
end

local function regular(method)
    local flag=method and method.SpecialFlag
    return method and number(method.CantLoop)==0
        and (not flag or flag=="" or flag:sub(1,10)=="NEEDCACHE_")
end
local function nextSeed(seed)
    return (seed+1000000000+104729)%1999999999-1000000000
end

local function needsReroll(choice,targets,basic)
    return not choice or (#targets==1 and targets[1].id==basic and number(choice.Lv)<8)
end

local function previewRerolls(npc,bp,q,targets,values,basic,seed,count,budget)
    local mgr=CS.XiaWorld.PracticeMgr.Instance
    local method=mgr:GetBodyQuenchingMethodDef(q.method)
    local width=method and number(method.LabelMoreCount)
    if not width or width<0 then return end
    local must=count==1 and q.mustcache or nil
    for used=1,budget do
        seed=nextSeed(seed)
        local cards=mgr:GetRandomQuenchingLabelList(npc,seed,q.part,q.item,q.method,1+width,must)
        local size=cards and number(cards.Count)
        if not size or size<1 or cards[0].Label~=basic or (number(cards[0].Lv) or 0)<1 then return end
        local choice,manual=choose(targets,values,cards,bp,q.part)
        -- A native single-card completion or confirmation has its own settlement path.
        if size==1 or (manual and not choice) then return {seed=seed,used=used} end
        if not needsReroll(choice,targets,basic) or used==budget then
            if not choice and number(bp:CheckAddLabel(q.part,basic))~=0 then
                return {seed=seed,used=used}
            end
            return {seed=seed,used=used,cards=cards,choice=choice}
        end
    end
end

local function stageCards(window,seeds,newSeed,newCards)
    local previousCards,previousSeed=window.Labels,number(seeds[0])
    local ok=pcall(function()
        window.Labels=newCards
        seeds[0]=newSeed
        assert(window.Labels==newCards and number(seeds[0])==newSeed)
    end)
    if ok then return true end
    pcall(function() if window.Labels~=previousCards then window.Labels=previousCards end end)
    pcall(function() if number(seeds[0])~=previousSeed then seeds[0]=previousSeed end end)
    return false,window.Labels==previousCards and number(seeds[0])==previousSeed
end
local function resultPopupShowing()
    local cls=CS.Wnd_BodyRollShow
    local window=cls and cls.HasInstance~=false and cls.Instance
    return window and window.isShowing
end
local function historyEntry(bp,id)
    local map=bp.DidQueching
    if not map or not map:ContainsKey(id) then return end
    local rows=map[id]
    if rows and number(rows.Count)>0 then return rows,map end
end
local function historySeeds(original,count)
    local state=assert(math.tointeger(original),"待结算批次没有原版种子")
    local seeds={}
    for i=1,count do
        if original~=0 then
            -- GRandom's seed update and rotate, isolated from the game's global streams.
            state=(state*1103515245+12345)&0xffffffff
            state=((state<<16)|(state>>16))&0xffffffff
            seeds[i]=math.min(999999998,math.floor(state/4294967295*1999999998)-999999999)
        else seeds[i]=math.random(-999999999,999999998) end
    end
    return seeds
end
local function prepareReceipt(mgr,npc,bp,id,targets,basic,batch,method,settings)
    local seed=batch.seeds[batch.index]
    local values=levels(bp,id)
    local finished=complete(targets,values)
    local retries=finished and 0 or math.max(0,math.min(3,math.floor(settings.rerolls or 0)))
    local desiredBasic=#targets==1 and targets[1].id==basic and not finished
    local flag=method.SpecialFlag or ""
    local must=batch.index==#batch.seeds and flag:sub(1,10)=="NEEDCACHE_" and flag:sub(11) or nil
    local card,first,count
    for attempt=0,retries do
        local cards=mgr:GetRandomQuenchingLabelList(npc,seed,id,batch.item,batch.method,1+number(method.LabelMoreCount),must)
        count=cards and number(cards.Count) or 0
        assert(count>0,"游戏未生成已付费批次的候选")
        first=cards[0]
        assert(first.Label==basic and number(first.Lv)>0,"基础卡与原版部位不一致")
        card=choose(targets,values,cards,bp,id)
        if count==1 and not desiredBasic then break end
        if card and (not desiredBasic or number(card.Lv)>=8) then break end
        seed=nextSeed(seed)
    end
    card=card or first
    assert(number(bp:CheckAddLabel(id,card.Label))==0,"候选词条需要原版手动确认")
    local bonus={id=first.Label,level=number(first.Lv)}
    if count==1 then bonus.level=bonus.level+1;return {rewards={bonus}} end
    return {rewards={{id=card.Label,level=number(card.Lv)},bonus}}
end
local function applyReceipt(npc,bp,id,receipt)
    for _,reward in ipairs(receipt.rewards) do
        if not reward.done then
            local level=assert(number(bp:GetPartLabelLevel(id,reward.id)),"无法读取原版词条实际层数")
            if reward.before==nil then reward.before=level end
            if level==reward.before then bp:AddLabel(id,reward.id,reward.level,false) end
            reward.done=true
        end
    end
    if receipt.practiceDone then return end
    local practice=npc.PropertyMgr.Practice
    local stage,neck=assert(number(practice.StageValue),"无法读取原版修为"),practice.TouchNeck
    if not receipt.practiceStarted then
        receipt.practiceStarted,receipt.stage,receipt.neck=true,stage,neck
    end
    if stage==receipt.stage and neck==receipt.neck then
        local count=number(bp:GetPartQuenchingCount(id))
        practice:AddPractice(10+count*count,true)
    end
    receipt.practiceDone=true
end
local function settleHistory(npc,bp,part,targets,settings,key,q)
    local id=part.id
    local batch=pending[key]
    local rows,map
    if not batch then
        rows,map=historyEntry(bp,id)
        if not rows then return end
    end
    local window=getWindow()
    if resultPopupShowing() or (window and window.isShowing) then return end
    local catalog=GameMain:GetMod("ACSQuenchCatalog",true)
    local basic=catalog:BaseId(id,part.kind,part.baseCache)
    local mgr=CS.XiaWorld.PracticeMgr.Instance
    local ok,why=pcall(function()
        if not batch then
            local first=rows[0]
            local method=mgr:GetBodyQuenchingMethodDef(first.m)
            local count=regular(method) and number(method.RollCount) or nil
            assert(count and count>=1 and count<=32 and (first.i==nil or type(first.i)=="string"),"有特殊或未知的原版待选批次")
            local possible=catalog:Reachable(id,part.kind,part.baseCache,first.m,first.i)
            local invalid=planError(catalog,bp,part,targets,levels(bp,id),possible,basic)
            assert(not invalid,invalid)
            -- Paid draws own their choice policy even if the player later
            -- edits, disables or deletes the plan before this batch ends.
            batch={method=first.m,item=first.i,seeds=historySeeds(number(first.s),count),index=1,attempts=0,
                targets=copy(targets),rerolls=settings.rerolls or 0}
            batch.receipt=prepareReceipt(mgr,npc,bp,id,targets,basic,batch,method,settings)
            -- Generate the first receipt before transferring the paid entry.
            -- No game API which can award a label runs while both copies exist.
            rows:RemoveAt(0)
            pending[key]=batch
            if number(rows.Count)==0 then map:Remove(id) end
        end
        local method=mgr:GetBodyQuenchingMethodDef(batch.method)
        assert(regular(method),"本轮原版淬体方法变更")
        if not batch.receipt then
            batch.receipt=prepareReceipt(mgr,npc,bp,id,batch.targets or targets,basic,batch,method,batch.targets and batch or settings)
        end
        applyReceipt(npc,bp,id,batch.receipt)
        batch.index,batch.receipt,batch.attempts=batch.index+1,nil,0
        if batch.index>#batch.seeds then pending[key]=nil end
    end)
    if not ok then
        stopLoop(q)
        local saved=pending[key]
        if saved then
            saved.attempts=saved.attempts+1
            if saved.attempts<3 then return result("recovering","保留已付费结果，正在恢复结算。") end
        end
        print("[淬体计划] "..tostring(why))
        return result("blocked","后台淬体已暂停。已付费结果仍保留，可重新启用本部位继续处理。")
    end
    if complete(targets,levels(bp,id)) then stopLoop(q) end
    local left=#batch.seeds-batch.index+1
    return result("picked",left>0 and ("本批还剩 "..left.." 张待结算。") or "本批已结算。")
end

-- The game may settle a filtered draw inside ShowData without displaying it.
-- Do not let that synchronous path charge another batch while Lua cannot
-- inspect intermediate levels. Restore the player's loop only on the same
-- still-pending task if this call returned control before the batch closed.
local function resumePendingLoop(bp,id,q,wasLoop,targets)
    if wasLoop and bp:GetDoingQuenching(id)==q and q.seeds and number(q.seeds.Count)>0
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
    local window=getWindow()
    if window and window.isShowing and window.npc==npc and window.justData==true then
        local flash=window.QData
        if flash and flash~=q and flash.part==id and flash.method=="SYS_yishan" and flash.loop==false then
            return chooseFlash(window,flash,bp,part,q,targets,values)
        end
    end
    local noticeOk,confirmed=pcall(confirmFlashNotice,npc,part,q)
    if noticeOk and confirmed then return result("waiting","等待灵光一闪选卡。") end
    local key=partKey(npc.ID,id)
    local background=settleHistory(npc,bp,part,targets,settings,key,q)
    if background then return background end
    local archived=historyEntry(bp,id)
    -- A second native batch can appear while the first has paid receipts.
    -- Only let the exact live picker through the ordinary checks below.
    local livePicker=window and window.isShowing and window.npc==npc and window.justData==false
        and q and window.QData==q and q.seeds and (number(q.seeds.Count) or 0)>0
    if (pending[key] or archived) and not livePicker then
        return result("waiting","等待当前原版淬体窗口退出。")
    end
    if q then
        if q.part~=id then return result("blocked","任务部位不符。") end
        local method=CS.XiaWorld.PracticeMgr.Instance:GetBodyQuenchingMethodDef(q.method)
        if not method then return result("blocked","无法读取当前淬炼方法，请手动处理本轮。") end
        -- Ordinary tasks set yishan once their chance check has run. A real
        -- flash uses a separate SYS_yishan method and native roll window.
        if not regular(method) then
            return result("waiting","当前为特殊淬炼，等待原版结算。")
        end
    end
    if complete(targets,values) then
        stopLoop(q)
        if not q or (q.seeds and number(q.seeds.Count)==0) then
            return result("done","目标已达标，该部位不再续开下一轮。")
        end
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
    local count=seeds and number(seeds.Count)
    if not count or count<1 or not cards or number(cards.Count)<2 or type(window.OnOK)~="function" then
        stopLoop(q)
        return result("blocked","无法核对本轮选卡，请手动选择。")
    end
    local original=cards[0]
    if original.Label~=basic or not number(original.Lv) or number(original.Lv)<1 then
        stopLoop(q)
        return result("blocked","本轮首张卡与部位百炼不符，请手动选择。")
    end
    local head=number(seeds[0])
    if type(head)~="number" then
        stopLoop(q)
        return result("blocked","无法确认当前已付费轮次。")
    end
    local record=rounds[key]
    if not record or record.seed~=head or record.count~=count or record.method~=q.method or record.item~=(q.item or "") then
        record={seed=head,count=count,method=q.method,item=q.item or "",used=0}
        rounds[key]=record
    end
    if record.locked then return result("blocked","本轮已交由游戏处理，请在原生窗口确认。") end
    local choice,manual=choose(targets,values,cards,bp,id)
    if manual and not choice then
        stopLoop(q)
        return result("blocked","本轮的目标需要游戏确认，已停止续炼，请手动选卡。")
    end
    local allowed=complete(targets,values) and 0 or math.max(0,math.min(3,math.floor(settings.rerolls or 0)))
    if needsReroll(choice,targets,basic) and record.used<allowed then
        local ok,preview=pcall(previewRerolls,npc,bp,q,targets,values,basic,head,count,allowed-record.used)
        if not ok then preview=nil end
        local staged=false
        if preview and preview.cards then
            local restored
            staged,restored=stageCards(window,seeds,preview.seed,preview.cards)
            if not staged and (not restored or type(window.ShowData)~="function") then
                stopLoop(q)
                return result("blocked","无法加载最终候选，请在原版窗口手动选择。")
            end
        end
        if staged then
            head,original,choice=preview.seed,preview.cards[0],preview.choice
            record.seed,record.used=head,record.used+preview.used
        elseif type(window.ShowData)=="function" then
            -- Stock handles single-card rewards, confirmations and read-only card fields.
            local seed=(preview and preview.seed) or nextSeed(head)
            record.used=record.used+((preview and preview.used) or 1)
            record.locked=true
            local wasLoop=q.loop
            stopLoop(q)
            local refreshed=instantPicker(window,function()
                seeds[0]=seed
                assert(number(seeds[0])==seed)
                record.seed=seed
                window:ShowData()
            end)
            if not refreshed then
                stopLoop(q)
                return result("blocked","原生刷新未能确认，已停止续炼。请手动处理本轮。")
            end
            if q.seeds==seeds and number(seeds.Count)==record.count and number(seeds[0])==seed and window.isShowing and window.QData==q and window.Labels==cards then
                stopLoop(q)
                return result("blocked","原生窗口未更新候选，已停止续炼。请手动处理本轮。")
            end
            resumePendingLoop(bp,id,q,wasLoop,targets)
            record.locked=false
            local outcome=result("rerolled","原版已处理第 "..record.used.." 次刷新。")
            outcome.moreCards=window.isShowing and window.QData==q and q.seeds==seeds and number(seeds.Count)>0
            return outcome
        end
    end
    choice=choice or original
    -- OnOK validates the chosen card only. A capped *bonus* base card does
    -- not make a different, otherwise eligible target require confirmation.
    if number(bp:CheckAddLabel(id,choice.Label))~=0 then
        stopLoop(q)
        return result("blocked","该选择需要游戏确认，已停止续炼，请手动处理本轮。")
    end
    -- OnOK consumes one seed and also awards card zero. Prevent the native
    -- end-of-batch repeat from charging another round when this pick finishes.
    local finishing=complete(targets,values,choice,original)
    local guard=q.loop and (finishing or count>1 or pending[key]~=nil or archived~=nil)
    if guard then stopLoop(q) end
    record.locked=true
    local ok=instantPicker(window,function() window:OnOK(choice,nil) end)
    if not ok then
        stopLoop(q)
        if window.isShowing and window.QData==q and q.seeds==seeds and number(seeds.Count)==count
            and number(seeds[0])==head and window.Labels~=cards then
            instantPicker(window,function() window:OnShowUpdate() end)
        end
        return result("blocked","选卡结果未能确认，已停止续炼；不会重试该次结算。")
    end
    if complete(targets,levels(bp,id)) then
        stopLoop(bp:GetDoingQuenching(id))
        if number(seeds.Count)==0 and not archived and not pending[key] then return result("done","实际词条层数已达标，该部位不再续炼。") end
    end
    if window.isShowing and window.QData==q and number(seeds.Count)==record.count and number(seeds[0])==head then
        stopLoop(q)
        return result("blocked","原生窗口尚未消费本轮，请手动确认。")
    end
    resumePendingLoop(bp,id,q,guard and not finishing,targets)
    local outcome=result("picked","已交由游戏结算本轮选卡。")
    outcome.moreCards=window.isShowing and window.QData==q and q.seeds==seeds
        and number(seeds.Count)>0 and number(seeds.Count)<count
    return outcome
end

function game:VisibleRoll()
    local window=getWindow()
    if not window or not window.isShowing or not topWindow(window) then return end
    local q=window.QData
    local owner=window.npc
    if q and owner and (window.justData==false or q.method=="SYS_yishan")
        and q.seeds and (number(q.seeds.Count) or 0)>0 then
        return owner,q.part,window
    end
end

function game:Step(npc,id,targets,settings)
    local key=partKey(npc and npc.ID,id)
    if busy[key] then return result("waiting","结算仍在进行。") end
    busy[key]=true
    local ok,value=pcall(step,npc,id,targets,settings)
    busy[key]=nil
    if ok then return value end
    return result("unsupported","此版本未提供所需的淬体接口，请改用原版选卡。")
end

function game:HasPending(runnableOnly)
    if badSave~=nil or next(pending)==nil then return false end
    if not runnableOnly then return true end
    for _,batch in pairs(pending) do if batch.attempts<3 then return true end end
    return false
end
function game:Remaining(npcId,id)
    local batch=pending[partKey(npcId,id)]
    return batch and (#batch.seeds-batch.index+1) or 0
end
function game:PendingParts()
    local jobs={}
    for key,batch in pairs(pending) do
        local person,id=key:match("^(%d+):(.+)$")
        if person then
            jobs[#jobs+1]={person=person,id=id,remaining=#batch.seeds-batch.index+1,blocked=batch.attempts>=3}
        end
    end
    return jobs
end

-- This path cannot claim another history entry, pick a new live card, or
-- start another batch. Older saves without a plan fall back to 百炼.
function game:FinishPending(npc,id,plan,rerolls)
    local key=partKey(npc.ID,id)
    local batch=pending[key]
    if badSave or busy[key] or not batch or batch.attempts>=3 then return end
    busy[key]=true
    local ok,outcome=pcall(function()
        local bp,anatomy=body(npc)
        local part=bp and anatomy and partInfo(anatomy:GetPart(id))
        if not part or part.id~=id then return end
        local q=plan and plan.enabled and bp:GetDoingQuenching(id) or nil
        if q and (q.part~=id or not regular(CS.XiaWorld.PracticeMgr.Instance:GetBodyQuenchingMethodDef(q.method))) then q=nil end
        return settleHistory(npc,bp,part,plan and plan.targets or {},{rerolls=rerolls},key,q)
    end)
    busy[key]=nil
    if ok then return outcome end
    if pending[key]==batch then batch.attempts=batch.attempts+1 end
    if batch.attempts>=3 then
        print("[淬体计划] "..tostring(outcome))
        return result("blocked","未能读取淬体部位，已保留待结算结果。")
    end
    return result("recovering","正在恢复已消耗精华的结算。")
end

function game:Reset()
    windowType,attemptedFlash,attemptedFlashNotice,storyClass=nil,nil,nil,nil
end
function game:Retry(npc,id)
    local batch=pending[partKey(npc.ID,id)]
    if batch then batch.attempts=0 end
end
function game:StopPaidLoop(npc,id)
    local batch=pending[partKey(npc.ID,id)]
    if not batch then return end
    local bp=body(npc)
    local q=bp and bp:GetDoingQuenching(id)
    if q and q.part==id and q.method==batch.method and (q.item or "")==(batch.item or "") then stopLoop(q) end
end
function game:OnSave()
    if badSave~=nil then return badSave end
    local data={}
    for key,r in pairs(rounds) do
        data[key]={seed=r.seed,count=r.count,method=r.method,item=r.item,used=r.used,locked=r.locked}
    end
    return {version=1,rounds=data,pending=copy(pending)}
end
function game:OnLoad(data)
    self:Reset()
    rounds,badSave,pending,busy={},nil,{},{}
    if data==nil then return end
    if type(data)=="table" and data.version==1 and type(data.rounds)=="table" then
        for key,r in pairs(data.rounds) do
            if type(key)~="string" or type(r)~="table" or type(r.seed)~="number" or type(r.count)~="number" or type(r.method)~="string" or type(r.item)~="string" or type(r.used)~="number" or r.used<0 or r.used>3 or r.used~=math.floor(r.used) or (r.locked~=nil and type(r.locked)~="boolean") then
                rounds,badSave={},data
                return
            end
            rounds[key]={seed=r.seed,count=r.count,method=r.method,item=r.item,used=r.used,locked=r.locked}
        end
        if data.pending~=nil and type(data.pending)~="table" then rounds,badSave={},data;return end
        for key,batch in pairs(data.pending or {}) do
            -- Some old XLua builds serialized an integral ID as e.g. 42.0.
            if type(key)=="string" then key=key:gsub("^(%d+)%.0+:","%1:") end
            if type(key)~="string" or not key:match("^%d+:.+$") or pending[key] or type(batch)~="table" or type(batch.method)~="string"
                or type(batch.seeds)~="table" or #batch.seeds<1 or #batch.seeds>32
                or type(batch.index)~="number" or batch.index%1~=0 or batch.index<1 or batch.index>#batch.seeds
                or (batch.item~=nil and type(batch.item)~="string") then
                rounds,pending,badSave={},{},data;return
            end
            if batch.targets~=nil then
                if type(batch.targets)~="table" or #batch.targets==0 or type(batch.rerolls)~="number"
                    or batch.rerolls%1~=0 or batch.rerolls<0 or batch.rerolls>3 then
                    rounds,pending,badSave={},{},data;return
                end
                for _,target in ipairs(batch.targets) do
                    if type(target)~="table" or type(target.id)~="string" or target.id==""
                        or type(target.level)~="number" or target.level%1~=0 or target.level<1 then
                        rounds,pending,badSave={},{},data;return
                    end
                end
            end
            for _,seed in ipairs(batch.seeds) do
                if type(seed)~="number" or seed%1~=0 or seed< -999999999 or seed>999999998 then
                    rounds,pending,badSave={},{},data;return
                end
            end
            local receipt=batch.receipt
            if receipt and (type(receipt)~="table" or type(receipt.rewards)~="table" or #receipt.rewards<1 or #receipt.rewards>2) then
                rounds,pending,badSave={},{},data;return
            end
            for _,reward in ipairs(receipt and receipt.rewards or {}) do
                if type(reward)~="table" or type(reward.id)~="string" or type(reward.level)~="number"
                    or reward.level%1~=0 or reward.level<1 then
                    rounds,pending,badSave={},{},data;return
                end
            end
            pending[key]=copy(batch)
            pending[key].attempts=0
        end
    else
        badSave=data
    end
end
function game:OnLeave() self:OnLoad(nil) end
function game:NeedSyncData() return true end
function game:OnSyncSave() return self:OnSave() end
function game:OnSyncLoad(data) self:OnLoad(data) end
