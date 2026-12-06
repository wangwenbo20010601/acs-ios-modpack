local mod=GameMain:GetMod("ACSMobileBatchActions")
local title="批量操作"
local orders,paintOrders,elapsed={},{},0

local function num(v) if v~=nil then return type(v)=="number" and v or Lib.ToNumber(v) end end
local function currentMap()
    local engine=CS.XiaWorld
    local w=engine.World.Instance
    local modes=engine.g_emGameMode
    if w and (w.GameMode==modes.Normal or w.GameMode==modes.HardCore) then return w.map end
end
local function selection()
    local select=CS.XiaWorld.UILogicMode_Select.Instance
    return select and select.SelectThings
end
local function msg(text) world:ShowMsgBox(text,title) end
local function manager() return CS.XiaWorld.ThingMgr.Instance end
local function grounds(t,map)
    return t and t.IsValid and t.AtG and t.map==map
end
local function disciple(n,map)
    return grounds(n,map) and n.IsAlive and not n.IsDeath and not n.IsLingering
        and n.IsSmartRace and not n.IsPuppet and not n.IsVistor and not n.IsRent
        and n.CanDoAction~=false and n.Camp==g_emFightCamp.Player
end
local function sourceAllowed(t,map)
    if not t or not t.IsValid or t.map~=map or t.ThingType~=g_emThingType.Item or not t.def
        or t.ActDisable or t.ActLogicDisable or t.Actable==false or t.LockSelf or t.InDark
        or t.IsHide or t.IsEnemyThing or (num(t.StoryCMD) or 0)~=0
        or (num(t.EquipByWho) or 0)>0 or (num(t.Bind2Npc) or 0)>0
        or (num(t.LingPower) or 0)>0 or (num(t.FSItemState) or 0)>0 or (num(t.NoStackFlag) or 0)~=0
        or t.HelianValue or t.pAnimal or t.IsFaBao or t.IsMiBao then return false end
    local item=t.def.Item
    local labels=CS.XiaWorld.g_emItemLable
    if item and labels and (item.Lable==labels.Esoterica or item.Lable==labels.FightFabao
        or item.Lable==labels.TreasureFabao or item.Fengshui) then return false end
    local mgr=CS.XiaWorld.TongLingMgr
    return not (mgr and mgr.Instance and mgr.Instance:GetTongLingData(num(t.ID)))
end
local function availableItem(t,map)
    return grounds(t,map) and sourceAllowed(t,map) and not t.IsInRemote
        and (num(t.InWhoseBag) or 0)<=0 and (num(t.InWhoseHand) or 0)<=0
end
local function typeOf(t) return num(t.Rate or t.def.Rate) end
local function materialOf(t) return t.StuffDef and t.StuffDef.Name end
local function same(t,spec)
    return t.def.Name==spec.name and typeOf(t)==spec.rate
        and (not spec.matchMaterial or materialOf(t)==spec.material)
end
local function inventory(map)
    local ring=map.SpaceRing
    return ring and ring.CanUse and ring or nil
end
local function storedItem(map,name)
    local ring=inventory(map)
    if ring and type(ring.FindItem)=="function" and (num(ring:GetItemCount(name)) or 0)>0 then
        local item=ring:FindItem(name,nil,0,9999,nil)
        if sourceAllowed(item,map) and item.IsInRemote and item.def.Name==name then return item,ring end
    end
end
local function reference(map,item)
    return availableItem(item,map) or (item and item.def and storedItem(map,item.def.Name)==item)
end
local function supply(map,spec,dest,usable,apply)
    local list=manager():GetThingList(g_emThingType.Item,spec.name)
    local waiting=false
    for i=0,list and num(list.Count)-1 or -1 do
        local item=list[i]
        if availableItem(item,map) and same(item,spec) and usable(item) then
            if (num(item.FreeCount) or 0)>0 then
                if apply(item) then return true end
            else waiting=true end
        end
    end
    local item,ring=storedItem(map,spec.name)
    if item and same(item,spec) and usable(item) then
        if (num(item.FreeCount) or 0)>0 then
            -- Only take the exact single eligible unit requested by this
            -- order. The native overload drops it at the recipient.
            local withdrawn=ring:TakeOut(spec.name,1,num(dest.Key),dest.Pos)
            local unit=withdrawn and num(withdrawn.Count)==1 and withdrawn[0]
            if availableItem(unit,map) and same(unit,spec) and usable(unit) then return apply(unit) end
        else waiting=true end
    end
    return false,waiting
end
local function body(n)
    local kinds=CS.XiaWorld.g_emGongKind
    return kinds and n.GongKind==kinds.Body
end
local function canEat(n,item,devour)
    if body(n) then
        local rate=typeOf(item)
        return type(n.GetProperty)=="function" and rate
            and rate<=(num(n:GetProperty("BodyPractice_EatItemMaxRate")) or 0)
            and (devour or item:EatAble())
    end
    return not devour and item:EatAble() and item:CheckCanUse(n)
end

local function interruptLeisure(n)
    local discipleBatch=GameMain:GetMod("ACSMobileBatchDisciple",true)
    if discipleBatch and discipleBatch.InterruptLeisure then
        pcall(discipleBatch.InterruptLeisure,discipleBatch,n)
    end
end

function mod:QueueFood(map,item,npcs,count,devour)
    assert(currentMap()==map and reference(map,item),"请选择可供批量食用的物品。")
    assert(type(count)=="number" and count%1==0 and count>=1 and count<=10,"每人须安排 1 至 10 次。")
    local added,existing=0,{}
    for _,entry in ipairs(orders) do existing[entry.npc]=true end
    for _,n in ipairs(npcs) do
        if disciple(n,map) and not existing[num(n.ID)] and canEat(n,item,devour) then
            orders[#orders+1]={npc=num(n.ID),name=item.def.Name,rate=typeOf(item),left=count,devour=devour==true}
            existing[num(n.ID)]=true
            added=added+1
        end
    end
    return added
end

local function stepFood(map,mgr)
    local kept,unfilled={},0
    for _,entry in ipairs(orders) do
        local ok,keep=pcall(function()
            local n=mgr:FindThingByID(entry.npc)
            if not disciple(n,map) then return false end
            local cmd=n:CheckCommandSingle("EatItem",false)
            if cmd then return true end
            if entry.left==0 then return false end
            local applied,waiting=supply(map,entry,n,function(t) return canEat(n,t,entry.devour) end,function(t)
                return n:AddCommandIfNotExist("EatItem",t)
            end)
            if applied then
                interruptLeisure(n)
                entry.left=entry.left-1
                return true
            end
            if waiting then return true end
            unfilled=unfilled+entry.left
            return false
        end)
        if ok and keep then kept[#kept+1]=entry
        elseif not ok then
            unfilled=unfilled+entry.left
            print("[ACSMobileBatchActions] "..tostring(keep))
        end
    end
    orders=kept
    if unfilled>0 then msg("物品不足或弟子当前无法食用，有 "..unfilled.." 次未能排入。") end
end

function mod:OnStep(dt)
    if #orders==0 and #paintOrders==0 then return end
    elapsed=elapsed+(dt or 0)
    if elapsed<0.6 then return end
    elapsed=0
    local map=currentMap()
    if not map then return end
    if #orders>0 then stepFood(map,manager()) end
    if #paintOrders>0 then self:StepPaint(map,manager()) end
end

function mod:Eat(item,devour,back)
    local map=currentMap()
    if not map or not reference(map,item) then msg("请先点选可供批量食用的物品。");return end
    local list=map.Things:GetPlayerActiveNpcs(CS.XiaWorld.g_emNpcRaceType.Wisdom)
    local people,selected={},{}
    for i=0,num(list.Count)-1 do
        local n=list[i]
        if disciple(n,map) and canEat(n,item,devour) then people[#people+1]=n end
    end
    local verb=devour and "吞噬" or "食用"
    if #people==0 then msg("当前没有能"..verb.."该物品的本门弟子。");return end
    local scroll=GameMain:GetMod("ACSMobileScrollMenu")
    local connector=GameMain:GetMod("ACSMobileShortcutMenu",true)
    back=back or (connector and connector:CaptureReturn() or nil)
    local times=1
    local function show(query,offset)
        local rows,count={},0
        for _,n in ipairs(people) do
            local id=num(n.ID)
            if selected[id] then count=count+1 end
            rows[#rows+1]={label=(selected[id] and "✓  " or "    ")..n:GetName(),id=id,selected=selected[id]==true}
        end
        local function submit()
            if currentMap()~=map then return end
            local picked={}
            for _,n in ipairs(people) do if selected[num(n.ID)] then picked[#picked+1]=n end end
            local ok,result=pcall(mod.QueueFood,mod,map,item,picked,times,devour)
            if ok then
                if result==0 then msg("请至少选择一名尚未安排批量"..verb.."的可用弟子。")
                else scroll:Close(mod);msg("已为 "..result.." 名弟子排入"..verb.."，每人 "..times.." 次。") end
            else msg(tostring(result):gsub("^.-:%d+:%s*","")) end
        end
        local ok,why=scroll:Show(mod,{title="批量"..verb.." · "..item:GetName(),rows=rows,
            notice="已选 "..count.." 人 · 每人 "..times.." 次",
            query=query,offset=offset,searchable=true,active=function() return currentMap()==map end,
            back=back,choose=function(row,q,y) selected[row.id]=not selected[row.id];show(q,y) end,
            actions={
                {label=count==#people and "取消全选" or "全选",run=function(q,y)
                    local mark=count~=#people
                    for _,n in ipairs(people) do selected[num(n.ID)]=mark end
                    show(q,y)
                end},
                {label="次数 "..times,run=function(q,y)
                    times=({[1]=3,[3]=5,[5]=10,[10]=1})[times];show(q,y)
                end},
                {label="确认"..verb,run=submit},
            }})
        if not ok then msg(tostring(why)) end
    end
    local windows=GameMain:GetMod("Windows",true)
    local w=windows and windows:GetWindow("ModListWindow")
    if w and w.window and w.window.isShowing then w:Hide() end
    show()
end

local function selectRows(caption,rows,single,valid,submit,back)
    local scroll=GameMain:GetMod("ACSMobileScrollMenu")
    local selected={}
    local function show(query,offset)
        local display,count={},0
        for _,row in ipairs(rows) do
            local picked=selected[row.id]
            if picked then count=count+1 end
            display[#display+1]={label=(picked and "✓  " or "    ")..row.label,id=row.id,selected=picked==true}
        end
        local actions={{label="确定",run=function()
            if not valid() then return end
            if count==0 then msg("请先选择。");return end
            local result={}
            for _,row in ipairs(rows) do if selected[row.id] then result[#result+1]=row.id end end
            scroll:Close(mod)
            local ok,why=pcall(submit,result)
            if not ok then
                print("[ACSMobileBatchActions] "..tostring(why))
                msg("批量命令未能全部提交，请核对已排入的任务。")
            end
        end}}
        if not single then
            actions[#actions+1]={label=count==#rows and "取消全选" or "全选",run=function(q,y)
                for _,row in ipairs(rows) do selected[row.id]=count~=#rows end
                show(q,y)
            end}
        end
        local ok,why=scroll:Show(mod,{title=caption,rows=display,notice="已选 "..count.." 项",
            query=query,offset=offset,searchable=true,active=valid,back=back,actions=actions,
            choose=function(row,q,y)
                local picked=not selected[row.id]
                if single then selected={} end
                selected[row.id]=picked
                show(q,y)
            end})
        if not ok then msg(tostring(why)) end
    end
    if #rows==0 then msg("没有符合条件的目标。");return end
    show()
end

local function peopleRows(map,accept)
    local rows={}
    local list=map.Things:GetPlayerActiveNpcs(CS.XiaWorld.g_emNpcRaceType.Wisdom)
    for i=0,num(list.Count)-1 do
        local n=list[i]
        if disciple(n,map) and accept(n) then rows[#rows+1]={id=num(n.ID),label=n:GetName()} end
    end
    return rows
end

local function specOf(item,material)
    return {name=item.def.Name,rate=typeOf(item),matchMaterial=material or nil,material=material and materialOf(item) or nil}
end

local function canEquip(n,item)
    if not item.def.Item or not item.def.Item.Equip or type(n.CheckEquipCell)~="function"
        or n:CheckCommandSingle("EquipItem",false) then return false end
    local slot=n:CheckEquipCell(item,false)
    return slot~=nil and slot~=CS.XiaWorld.g_emEquipType.None
end

function mod:EquipItems(map,item,ids)
    assert(currentMap()==map and reference(map,item),"所选装备已改变。")
    local spec=specOf(item,true)
    local count,seen=0,{}
    for _,id in ipairs(ids) do
        local n=manager():FindThingByID(id)
        if not seen[id] and disciple(n,map) and canEquip(n,item) then
            if supply(map,spec,n,function(candidate) return canEquip(n,candidate) end,function(candidate)
                return n:AddCommandIfNotExist("EquipItem",candidate)
            end) then
                count=count+1
                interruptLeisure(n)
            end
            seen[id]=true
        end
    end
    return count
end

local function shelfReady(shelf,map)
    if not (grounds(shelf,map) and shelf.ThingType==g_emThingType.Building and shelf.IsPlayerThing
        and shelf.BuildingState==CS.XiaWorld.g_emBuildingState.Working and shelf.TagData
        and shelf.TagData:CheckTagString("ItemShelf") and shelf.Bag) then return false end
    local bag=shelf.Bag
    return num(bag.m_lisItems.Count)==0 and num(bag.m_lisGetingList.Count)==0
        and (not shelf.WaittingItem or shelf.WaittingItem=="")
        and not shelf:CheckCommandSingle("BagCarryItem",false) and not shelf:CheckCommandSingle("BagBegItem",false)
end

function mod:PlaceItems(map,item,ids)
    assert(currentMap()==map and reference(map,item),"所选物品已改变。")
    local spec=specOf(item,false)
    local count,seen=0,{}
    for _,id in ipairs(ids) do
        local shelf=manager():FindThingByID(id)
        if not seen[id] and shelfReady(shelf,map) then
            local bag=shelf.Bag
            if supply(map,spec,shelf,function() return shelfReady(shelf,map) end,function(candidate)
                bag:AddBegItem(candidate,1,"PutCarry")
                return shelf:CheckCommandSingle("BagCarryItem",false)
            end) then count=count+1 end
            seen[id]=true
        end
    end
    return count
end

local function canPaint(n)
    local x=CS.XiaWorld
    return n.GongKind==x.g_emGongKind.Dao and n.IsDisciple and n.CanDoDiscipleWork
        and n:CanDoMagic() and num(n:CheckSpecialFlag(x.g_emNpcSpecailFlag.LostHand))<2
        and n.Bag and not n:CheckCommandSingle("PaintCharm",false)
end

local function paper(item)
    local labels=CS.XiaWorld.g_emItemLable
    return labels and item and item.def.Item and item.def.Item.Lable==labels.SpellPaper
end

local function canDraw(n,spell)
    if not spell or spell.Name=="Spell_SYSLOST" then return false end
    if (num(spell.UnLock) or 0)<=0 then return true end
    local practice=n.PropertyMgr and n.PropertyMgr.Practice
    return practice and practice.Spells and practice.Spells:Contains(spell.Name)
end

function mod:QueuePaint(map,item,n,ids)
    assert(currentMap()==map and reference(map,item) and paper(item) and disciple(n,map) and canPaint(n),
        "画符弟子或符纸已改变。")
    local id=num(n.ID)
    for _,entry in ipairs(paintOrders) do if entry.npc==id then return 0 end end
    local spec,seen=specOf(item,false),{}
    spec.npc,spec.spells=id,{}
    local practice=CS.XiaWorld.PracticeMgr.Instance
    for _,spellId in ipairs(ids) do
        local spell=practice:GetSpellDef(spellId)
        if not seen[spellId] and spell and spell.Name==spellId and canDraw(n,spell) then
            spec.spells[#spec.spells+1]=spellId
            seen[spellId]=true
        end
    end
    if #spec.spells>0 then paintOrders[#paintOrders+1]=spec end
    return #spec.spells
end

local function orderPaint(n,item,spell)
    local x=CS.XiaWorld
    local cast=CS.XLua and CS.XLua.Cast and CS.XLua.Cast.Int32
    if not cast then return false end
    local score=num(x.GlobleDataMgr.Instance:GetFuValue(spell))
    local quality=score and score>0 and score*0.95 or 1
    -- Native drawing creates a pending talisman in the disciple's bag. The
    -- PaintCharm job, which reserves this paper, completes it at the table.
    local talisman=x.PracticeMgr.Instance:RandomSpellItem(item.def.Name,spell,quality,-1,-1,false,typeOf(item))
    if not talisman then return false end
    local ok,cmd=pcall(function()
        if n.Bag:AddItem(talisman,nil) then
            talisman.Author=n:GetName()
            return n:AddCommandIfNotExist("PaintCharm",item,cast(num(talisman.ID)))
        end
    end)
    if ok and cmd then return true end
    local active=n:CheckCommandSingle("PaintCharm",false)
    if active and num(active.CharmItemId)==num(talisman.ID) then return true end
    if talisman.IsValid then manager():RemoveThing(talisman,false,false) end
    return false
end

function mod:StepPaint(map,mgr)
    local kept,unfilled={},0
    for _,entry in ipairs(paintOrders) do
        local ok,keep=pcall(function()
            local n=mgr:FindThingByID(entry.npc)
            if not disciple(n,map) then return false end
            if n:CheckCommandSingle("PaintCharm",false) then return true end
            if not canPaint(n) then return false end
            local spell=entry.spells[1]
            local def=CS.XiaWorld.PracticeMgr.Instance:GetSpellDef(spell)
            if not def or def.Name~=spell or not canDraw(n,def) then return false end
            local drawn,waiting=supply(map,entry,n,paper,function(t) return orderPaint(n,t,spell) end)
            if drawn then
                table.remove(entry.spells,1)
                interruptLeisure(n)
            end
            return (drawn and #entry.spells>0) or waiting
        end)
        if ok and keep then kept[#kept+1]=entry
        else
            unfilled=unfilled+#entry.spells
            if not ok then print("[ACSMobileBatchActions] "..tostring(keep)) end
        end
    end
    paintOrders=kept
    if unfilled>0 then msg("符纸不足或弟子暂时无法画符，有 "..unfilled.." 张未能排入。") end
end

function mod:OpenItem(item)
    local map=currentMap()
    if not map or not reference(map,item) then msg("请先点选可供批量操作的物品。");return end
    local valid=function() return currentMap()==map and reference(map,item) end
    local scroll=GameMain:GetMod("ACSMobileScrollMenu")
    local connector=GameMain:GetMod("ACSMobileShortcutMenu",true)
    local back=connector and connector:CaptureReturn() or nil
    local menu
    local function titled(label) return label.." · "..item:GetName() end
    local function equipment()
        selectRows(titled("多人装备"),peopleRows(map,function(n) return canEquip(n,item) end),
            false,valid,function(ids)
                local count=self:EquipItems(map,item,ids)
                msg("已向 "..count.." 名弟子安排装备。")
            end,menu)
    end
    local function placement()
        local rows={}
        local found=map.Things:FindBuildingForTag("ItemShelf")
        if found then
            for _,shelf in pairs(found) do
                if shelfReady(shelf,map) then
                    rows[#rows+1]={id=num(shelf.ID),label=shelf:GetName().." · "..num(shelf.Key)}
                end
            end
        end
        selectRows(titled("批量放置"),rows,false,valid,function(ids)
            local count=self:PlaceItems(map,item,ids)
            msg("已向 "..count.." 座置物台安排放置。")
        end,menu)
    end
    local function paint()
        local function choosePainter()
            selectRows(titled("选择画符弟子"),peopleRows(map,canPaint),true,valid,function(ids)
                local id=ids[1]
                local painter=manager():FindThingByID(id)
                if not disciple(painter,map) or not canPaint(painter) then return end
                local rows={}
                local practice=CS.XiaWorld.PracticeMgr.Instance
                for _,row in ipairs(GameMain:GetMod("ACSGreatPainter"):Spells()) do
                    if canDraw(painter,practice:GetSpellDef(row.id)) then rows[#rows+1]={id=row.id,label=row.name} end
                end
                selectRows("选择批量绘制的符箓",rows,false,valid,function(spells)
                    local n=manager():FindThingByID(id)
                    msg("已为弟子安排 "..self:QueuePaint(map,item,n,spells).." 张符箓。")
                end,choosePainter)
            end,menu)
        end
        choosePainter()
    end
    menu=function()
        if not valid() then return end
        local rows={{label="批量吞噬",run=function() self:Eat(item,true,menu) end},{label="批量放置",run=placement}}
        if item:EatAble() then rows[#rows+1]={label="多人食用",run=function() self:Eat(item,false,menu) end} end
        if item.def.Item and item.def.Item.Equip then rows[#rows+1]={label="多人装备",run=equipment} end
        if paper(item) then rows[#rows+1]={label="批量画符",run=paint} end
        local ok,why=scroll:Show(self,{title=titled(title),rows=rows,active=valid,back=back,
            choose=function(row) row.run() end})
        if not ok then msg(tostring(why)) end
    end
    local windows=GameMain:GetMod("Windows",true)
    local window=windows and windows:GetWindow("ModListWindow")
    if window and window.window and window.window.isShowing then window:Hide() end
    menu()
end

function mod:OpenRemote(name)
    local map=currentMap()
    local item=map and storedItem(map,name)
    if item then self:OpenItem(item) else msg("这项小乾坤界物品当前不可用于批量操作。") end
end

local function currentItem()
    local list=selection()
    return list and num(list.Count)==1 and list[0] or nil
end

function mod:OpenSelectedItem(item)
    if currentItem()==item then self:OpenItem(item) end
end

local function selectItem(_,item)
    local map=currentMap()
    if not map or not availableItem(item,map) or not GameMain.ACSAddAction then return end
    GameMain.ACSAddAction(item,title,"res/Sprs/ui/icon_sousuo01",
        "GameMain:GetMod('ACSMobileBatchActions'):OpenSelectedItem(bind)",
        "查看这个物品可用的批量操作。")
end

function mod:Slaughter(selectionList)
    local map=currentMap()
    local entries,seen={},{}
    if not selectionList then return end
    for i=0,num(selectionList.Count)-1 do
        local t=selectionList[i]
        if grounds(t,map) and t.ThingType==g_emThingType.Npc and t.IsCorpse and t.IsDeath
            and not t.IsSmartRace and not t.InTomb and not t.IsPuppet and not t.IsLingShou
            and t.CanBeSlaughter and not (t.CMDLock and t.CMDLock.IsLocked)
            and not t:CheckCommandSingle("Slaughter",false) then
            local id=num(t.ID)
            if not seen[id] then entries[#entries+1]=t;seen[id]=true end
        end
    end
    local count=0
    for _,t in ipairs(entries) do
        if t:AddCommandIfNotExist("Slaughter") then count=count+1 end
    end
    msg("已标记 "..count.." 具动物尸体，弟子会按原生工作安排屠宰。")
end

function mod:OnSave() return {orders=orders,paint=paintOrders} end
function mod:OnLoad(data)
    orders=type(data)=="table" and type(data.orders)=="table" and data.orders or {}
    paintOrders=type(data)=="table" and type(data.paint)=="table" and data.paint or {}
    elapsed=0
end
function mod:OnEnter()
    local adapter=GameMain:GetMod("Jai_HotkeyAdapter",true)
    if adapter and adapter.register then
        adapter:register("批量操作","批量食用",function()
            mod:Eat(currentItem())
        end)
        adapter:register("批量操作","选中物品的批量操作",function() mod:OpenItem(currentItem()) end)
        adapter:register("批量操作","批量屠宰选中动物尸体",function() mod:Slaughter(selection()) end)
        adapter:register("批量操作","取消后续批量食用",function()
            orders={};msg("已取消后续批量食用。已交给游戏的食用指令会继续执行。")
        end)
        adapter:register("批量操作","取消后续批量画符",function()
            paintOrders={};msg("已取消后续批量画符。已提交的画符指令会继续执行。")
        end)
    end
    local events=GameMain:GetMod("_Event",true)
    if events and g_emEvent and g_emEvent.SelectItem then
        events:RegisterEvent(g_emEvent.SelectItem,selectItem,self)
    end
end
function mod:OnLeave()
    local events=GameMain:GetMod("_Event",true)
    if events and g_emEvent and g_emEvent.SelectItem then events:UnRegisterEvent(g_emEvent.SelectItem,self) end
    GameMain:GetMod("ACSMobileScrollMenu"):Close(self)
    self:OnLoad(nil)
end
