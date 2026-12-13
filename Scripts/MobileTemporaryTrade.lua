local shop=GameMain:GetMod("ACSTemporaryTrade")
local title="临时交易处"
local currency="Item_LingStone"
local active,host,button,shown,nextCheck
-- Exchange rates describe one purchase lot. Common low-priced goods are
-- sold in larger lots so payment still uses whole spirit stones.
local offers={
    Item_Wheat = {10,2},
    Item_Cloth = {5,5},
    Item_IronBlock = {5,10},
    Item_LingCrystal = {1,110},
    Item_Wood = {10,1},
    Item_HardWood = {1,5},
    Item_LingWood = {1,50},
    Item_ParasolWood = {1,1500},
    Item_Marble = {5,1},
    Item_Jade = {3,1},
    Item_JadeEssence = {1,50},
    Item_StoneEssence = {1,25},
    Item_SkyStone = {1,1500},
    Item_ExtremeJade = {1,4000},
    Item_Cinnabar = {1,1},
    Item_CopperRock = {1,25},
    Item_SilverRock = {1,25},
    Item_DarksteelRock = {1,15},
    Item_StarEssence = {1,1500},
    Item_Cotton = {5,1},
    Item_FeiLeather = {1,25},
    Item_LuShuLeather = {1,25},
    Item_YaoLeather = {1,25},
    Item_YaoLeather1 = {1,60},
    Item_ChickenEgg = {2,1},
    Item_ChickenMeat = {5,1},
    Fish_SkySnake = {1,10},
    Item_Ginkgo = {10,1},
    Item_WuDang_HuangJing = {2,1},
    Item_Ginseng = {1,1},
    Item_RedGinseng = {1,12},
    Item_GanodermaLucidum = {1,1},
    Item_PurpleGanodermaLucidum = {1,12},
    Item_Mint = {1,1},
    Item_MagicHerb = {1,1},
    Item_StoneEssenceDrug = {1,1},
    Item_MonsterBlood = {1,249},
    Item_SoulCrystalNing = {1,25},
    Item_SoulCrystalLing = {1,25},
    Item_SoulCrystalYou = {1,60},
    Item_Yao_CatSoul = {1,1500},
    Item_SoulCrystalYuanLing = {1,6500},
    Item_JinEssence = {1,4000},
    Item_MuEssence = {1,4000},
    Item_ShuiEssence = {1,4000},
    Item_HuoEssence = {1,4000},
    Item_TuEssence = {1,4000},
    Item_LingMuXueJie = {1,249},
    Item_SoulPearl = {1,1250},
    Item_EarthEssence = {1,1250},
    Item_EarthEssence1 = {1,1250},
    Item_LifeStream = {1,1250},
    Item_EarthEssence_1 = {1,1500},
    Item_EarthEssence1_1 = {1,1500},
    Item_ZaoHuaYuLu = {1,7500},
    Item_ThunderAir = {1,7500},
    Item_XianBone = {1,7500},
    Item_XianBoneBall = {1,7500},
    Item_ZaoHuaYuZi = {1,7500},
    Item_BenYuan_None = {1,4000},
    Item_BenYuan_Jin = {1,4000},
    Item_BenYuan_Mu = {1,4000},
    Item_BenYuan_Shui = {1,4000},
    Item_BenYuan_Huo = {1,4000},
    Item_BenYuan_Tu = {1,4000},
    Item_YuanHunLu = {1,4000},
    Item_XieHunLu = {1,4000},
    Item_XianDaoShenNian = {1,4000},
    Item_XianDaoXieNian = {1,4000},
    Item_YanDaoGuo = {1,8000},
    Item_QieDaoGuo = {1,8000},
    Item_Dan_WuQiNoHunger2 = {1,35},
    Item_Dan_SanHuaHuangJing = {1,175},
    Item_Dan_CureFiveElementDamage = {1,300},
    Item_Dan_LingYuanSha = {1,1750},
    Item_Dan_ExtremeLofty = {1,5000},
    Item_Dan_TreeEXP = {1,5000},
    Item_Dan_LingYuanZhong = {1,10000},
    Item_BossFeng_Meat = {1,249},
    Item_BossFeng_HuoYu = {1,2000},
    Item_BossFeng_GangYu = {1,3000},
    Item_BossFeng_Gu = {1,3000},
    Item_BossFeng_TouYu = {1,4000},
    Item_BossFeng_WeiYu = {1,4000},
    Item_BossFeng_HongYu = {1,8000},
    Item_BossLong_Meat = {1,249},
    Item_DragonScale = {1,2000},
    Item_BossLong_Zhua = {1,3000},
    Item_BossLong_Lin = {1,3000},
    Item_BossLong_Jiao = {1,4000},
    Item_BossLong_Jing = {1,4000},
    Item_BossLong_NiLin = {1,8000},
    Item_BossZhuLong_Meat = {1,249},
    Item_BossZhuLong_BaiLin = {1,3000},
    Item_BossZhuLong_HeiLin = {1,3000},
    Item_BossZhuLong_Eye = {1,4000},
    Item_BossZhuLong_TianLin = {1,4000},
    Item_BossZhuLong_LongYu = {1,8000},
    Item_LongEgg = {1,100000},
    Item_FengEgg = {1,100000},
    Item_DragonShit = {1,250},
    Item_Shit = {1,5},
}

local function x() return CS.XiaWorld end
local function num(v) return type(v)=="number" and v or Lib.ToNumber(v) end
local function mgr() return x().ThingMgr.Instance end
local function service(name) return GameMain:GetMod(name,true) end

local function ringFunds(map)
    local storage=service("TouchRemoteCollection")
    if storage and storage.Count and storage.Reserve then
        return storage:Count(map,currency),storage
    end
    return 0,nil
end

local function home()
    local engine=x()
    local state=engine.World.Instance
    if state and not GameMain:IsLoading()
        and (state.GameMode==engine.g_emGameMode.Normal or state.GameMode==engine.g_emGameMode.HardCore) then
        return state.map
    end
end

local function selectedTradeArea()
    local map=home()
    if not map then return end
    local engine=x()
    local selector=engine.UILogicMode_Select and engine.UILogicMode_Select.Instance
    local kinds=engine.g_emSelectThingSort
    if not selector or not kinds or kinds.TradeSpace==nil or selector.CurSelectType~=kinds.TradeSpace then return end
    local logic=engine.UILogicMgr and engine.UILogicMgr.Instance
    if not logic or logic:GetCurMode()~=selector then return end
    local area=selector.CurSelectArea
    if area and area.map==map and area.def and area.def.Name=="Trade" then return area end
end

local function definition(id)
    local d=mgr():GetDef(x().g_emThingType.Item,id,false)
    if d and d.Name==id and d.Item and num(d.MaxStack)>=1 and d.ThingName and d.ThingName~="" then return d end
end

local allGoods, otherGoods="全部商品","其他商品"
local dlcGoods, coreGoods="DLC 商品","结丹专用"
local cachedGroups,cachedCheatGroups,cachedItems,index,order,golden

local function products()
    local catalog=service("ACSTemporaryTradeCatalog")
    local cheat=service("ACSCheatCatalog")
    local groups=catalog and catalog.groups
    local cheatGroups=cheat and cheat.groups
    local items=service("ACSCheatItems")
    if index and cachedGroups==groups and cachedCheatGroups==cheatGroups and cachedItems==items then
        return index,order,golden
    end

    index,order,golden={},{},{}
    cachedGroups,cachedCheatGroups,cachedItems=groups,cheatGroups,items
    local present,cheatIndex={},{}
    local function addGroup(name)
        if not present[name] then
            order[#order+1]=name
            present[name]=true
        end
    end
    for _,group in ipairs(cheatGroups or {}) do
        addGroup(group.name)
        for _,row in ipairs(group.items) do
            cheatIndex[row[1]]={group=group.name,dlc=row[3]}
        end
    end
    for _,group in ipairs(groups or {}) do
        addGroup(group.name)
        for _,record in ipairs(group.items) do
            index[record[1]]={group=group.name,rate=record,dlc=record[5]}
        end
    end
    for id in pairs(offers) do
        index[id]=index[id] or cheatIndex[id] or {group=otherGoods}
    end
    if items and items.List and items.GoldenSections then
        for _,section in ipairs(items:GoldenSections()) do
            for _,row in ipairs(items:List(section)) do golden[row.id]=true end
        end
    end
    addGroup(otherGoods)
    return index,order,golden
end

local function quote(kind,id)
    if id==currency then return end
    local records=products()
    local row=records[id]
    if not row then return end
    if row.dlc then
        local ok,installed=pcall(function() return world:IsDlcInstalled(row.dlc) end)
        if not ok or not installed then return end
    end
    local offer=offers[id]
    if offer then
        local quantity,price=offer[1],offer[2]
        if kind=="sell" then
            if price>=2 then price=math.floor(price/2) else quantity=quantity*2 end
        end
        return quantity,price
    end
    local rate=row.rate
    local price=rate and rate[kind=="sell" and 4 or 3]
    if price and price>0 then return rate[2],price end
end

local function limit(id)
    return (id=="Item_LongEgg" or id=="Item_FengEgg") and 1 or 100
end

local function available(map,item,id)
    if not item or not item.AtG or not item.IsValid or item.map~=map or item.def.Name~=id or item.IsInRemote
        or item.IsEnemyThing or item.LockSelf or item.IsArt or item.IsFaBao or num(item.InWhoseBag)>0
        or num(item.InWhoseHand)>0 or num(item.EquipByWho)>0 or num(item.TaskFlag)~=0
        or num(item.Bind2Npc)~=0 or item.ActDisable or item.ActLogicDisable or item.Actable==false
        or item.IsHide or item.IsMiBao or item.pAnimal or item.HelianValue
        or num(item.NoStackFlag or 0)~=0 or num(item.StoryCMD or 0)~=0 or num(item.FSItemState or 0)~=0 then return 0 end
    local tags=item.TagData
    if tags and tags.CheckTag and (num(tags:CheckTag("_Remote")) or 0)>0 then return 0 end
    local spirits=x().TongLingMgr
    if spirits and spirits.Instance and spirits.Instance:GetTongLingData(num(item.ID)) then return 0 end
    local key=num(item.Key)
    if key<=0 or not map:KeyVaild(key) or map:IsInDark(key,true) or map.Things:GetItemAtGrid(key)~=item then return 0 end
    local space=item.SpaceThing
    if space and (not space.ParentArea or not space.ParentArea.def or num(space.ParentArea.def.IsStorage)<=0
        or space.CurThing~=item) then return 0 end
    local lock=item.CMDLock
    if not lock or lock.IsLocked or item:CheckCommandSingle("Carry",false) or item:CheckCommandSingle("PutCarry",false) then
        return 0
    end
    local free,count=num(item.FreeCount),num(item.Count)
    if free==count and free>0 then return free end
    -- Native reservations share the same stack. Leave the whole stack alone
    -- if even one of its units is already promised to a job.
    return 0
end

local function supply(map,id,needed)
    local total,plan,seen=0,{},{}
    local list=map.Things:GetNameItemList(id)
    for i=0,(list and num(list.Count) or 0)-1 do
        local uid=num(list[i])
        if not seen[uid] then
            seen[uid]=true
            local item=mgr():FindThingByID(uid)
            local count=available(map,item,id)
            if count>0 then
                if needed then
                    local take=math.min(needed-total,count)
                    plan[#plan+1]={item=item,count=count,take=take,key=num(item.Key),space=item.SpaceThing}
                    total=total+take
                    if total==needed then break end
                else
                    total=total+count
                end
            end
        end
    end
    return total,plan
end

local function placement(map)
    local destination=world:GetSelectThing()
    local key=destination and destination.IsValid and destination.IsPlayerThing and destination.AtG
        and destination.map==map and destination.Key or map.BornCenter
    key=num(key)
    assert(key and key>0 and map:KeyVaild(key) and not map:IsInDark(key,true),
        "找不到可见的交货地点，请先选择本门弟子或建筑。")
    return key
end

local function remove(item)
    if not item or not item.IsValid then return true end
    pcall(mgr().RemoveThing,mgr(),item,true,false)
    return not item.IsValid or mgr():FindThingByID(num(item.ID))~=item
end

local function putBack(map,row)
    local item=row.item
    if not item.IsValid then return false end
    if row.take<row.count then
        if num(item.Count)~=row.count then pcall(item.ChangeCount,item,row.count,false) end
        return num(item.Count)==row.count and item.AtG and num(item.Key)==row.key
    end
    if item.AtG and num(item.Key)==row.key and item.SpaceThing==row.space then return true end
    if item.AtG then return false end
    if row.space then pcall(row.space.PutInThing,row.space,item,false)
    else pcall(map.DropItem,map,item,row.key,false,false,false,false,0,false,false,nil) end
    return item.AtG and num(item.Key)==row.key and item.SpaceThing==row.space
end

local function stage(map,def,count,key,drops)
    local limit=num(def.MaxStack)
    assert(math.ceil(count/limit)<=128,"这笔交易需要太多落物格，请减少份数。")
    local manager=mgr()
    while count>0 do
        local size=math.min(limit,count)
        local uid=num(manager.mid)
        assert(uid>0 and not manager:FindThingByID(uid),"暂时无法取得交货物品编号。")
        local ok,item=pcall(manager.AddItemThing,manager,0,def.Name,map,size,false)
        -- The native factory can assign the ID before its final callback.
        local created=manager:FindThingByID(uid)
        if created and created.def==def and created.map==map then drops[#drops+1]=created end
        assert(ok and item and item==created and num(item.Count)==size,"游戏未能生成这批交货物品。")
        local landed=pcall(map.DropItem,map,item,key,true,false,false,false,0,true,false,nil)
        assert(landed and item.IsValid and item.AtG and item.map==map and num(item.Count)==size
            and map.Things:GetItemAtGrid(num(item.Key))==item,"交货点附近没有足够空地。")
        count=count-size
    end
end

function shop:Exchange(map,kind,id,lots)
    assert(map and map==home(),"当前门派地图已经改变。")
    assert(kind=="buy" or kind=="sell","未知的交易类型。")
    local quantity,price=quote(kind,id)
    assert(quantity and definition(id),"当前版本没有此项交易物品。")
    local maxLots=limit(id)
    assert(type(lots)=="number" and lots>=1 and lots<=maxLots and lots==math.floor(lots),
        "请输入 1 至 "..maxLots.." 的整数份数。")
    local goods,payment=quantity*lots,price*lots
    local input,charge,output,amount=currency,payment,id,goods
    if kind=="sell" then input,charge,output,amount=id,goods,currency,payment end
    local stock,plan=supply(map,input,charge)
    local ringCharge=kind=="buy" and charge-stock or 0
    local storage
    if ringCharge>0 then
        local funds
        funds,storage=ringFunds(map)
        assert(funds>=ringCharge,"地面和小乾坤界的可用灵石不足。")
    else
        assert(stock==charge,"地面可出售的物资不足。")
    end
    local def=assert(definition(output),"无法读取交货物品。")
    local key=placement(map)
    local staged,touched={},{}
    local refund
    local success,reason=pcall(function()
        stage(map,def,amount,key,staged)
        if ringCharge>0 then
            refund=assert(storage:Reserve(map,currency,ringCharge),"小乾坤界的灵石已变化，请重新核对。")
        end
        for _,row in ipairs(plan) do
            local item=row.item
            assert(available(map,item,input)==row.count,"地面库存变化，请重新核对。")
            touched[#touched+1]=row
            if row.take==row.count then
                if item.IsSelected then item:Selected(false) end
                item:PickUp()
                assert(item.IsValid and not item.AtG and not item.SpaceThing,"无法交付原堆物资。")
            else
                item:ChangeCount(row.count-row.take,false)
                assert(num(item.Count)==row.count-row.take,"无法扣除正确数量。")
            end
        end
    end)
    if not success then
        local restored=true
        for i=#staged,1,-1 do if not remove(staged[i]) then restored=false end end
        for i=#touched,1,-1 do
            local ok,back=pcall(putBack,map,touched[i])
            if not ok or not back then restored=false end
        end
        if refund then
            local ok,back=pcall(refund)
            if not ok or back~=true then restored=false end
        end
        assert(restored,"交易中止，部分物品或灵石未能恢复，请核对地图、仓位和小乾坤界。")
        error(tostring(reason):gsub("^.-:%d+:%s*",""),0)
    end
    local pending=0
    for _,row in ipairs(touched) do
        if row.take==row.count and not remove(row.item) then pending=pending+1 end
    end
    local name=definition(id).ThingName
    local result=kind=="buy" and ("已购买 %s ×%d，支付 %d 灵石。"):format(name,goods,payment)
        or ("已售出 %s ×%d，得到 %d 灵石。"):format(name,goods,payment)
    if ringCharge>0 then result=result..("其中 %d 灵石由小乾坤界支付。"):format(ringCharge) end
    return result..(pending>0 and "有部分已交付物件未能注销。" or "所得物品已放在交货点附近。")
end

local function catalogue(map,kind,group)
    local rows={}
    local records,_,core=products()
    for id,entry in pairs(records) do
        local matches=not group or group==allGoods or entry.group==group
            or (group==dlcGoods and entry.dlc) or (group==coreGoods and core[id])
        if matches then
            local quantity,price=quote(kind,id)
            local d=quantity and definition(id)
            local stock=d and kind=="sell" and supply(map,id) or nil
            if d and (not stock or stock>=quantity) then
                local name=d.ThingName
                rows[#rows+1]={id=id,name=name,iconDef=d,group=entry.group,dlc=entry.dlc,core=core[id],
                    search=name.." "..id.." "..entry.group,
                    label=("%s · 每份 %d 件 / %d 灵石%s"):format(name,quantity,price,
                        stock and " · 可售 "..stock or "")}
            end
        end
    end
    table.sort(rows,function(a,b) return a.name<b.name or (a.name==b.name and a.id<b.id) end)
    return rows
end

local function sections(map,kind)
    local rows=catalogue(map,kind)
    local counts={}
    for _,row in ipairs(rows) do
        counts[row.group]=(counts[row.group] or 0)+1
        if row.dlc then counts[dlcGoods]=(counts[dlcGoods] or 0)+1 end
        if row.core then counts[coreGoods]=(counts[coreGoods] or 0)+1 end
    end
    local result={{id=allGoods,label=allGoods.." · "..#rows.." 项"}}
    local function append(name)
        if counts[name] then result[#result+1]={id=name,label=name.." · "..counts[name].." 项"} end
    end
    local _,order=products()
    append(coreGoods)
    for _,name in ipairs(order) do append(name) end
    append(dlcGoods)
    return result
end

function shop:Open()
    local map=home()
    if not map then world:ShowMsgBox("请先载入本门地图。",title);return end
    local connector=service("ACSMobileShortcutMenu")
    local back=connector and connector:CaptureReturn()
    local windows=service("Windows")
    local shortcut=windows and windows:GetWindow("ModListWindow")
    if shortcut and shortcut.window and shortcut.window.isShowing then shortcut:Hide() end
    local s=GameMain:GetMod("ACSModifierTouch"):Session()
    local menu,categories
    local actionNames={buy="买入",sell="售出"}
    local function list(kind,group,back,query,offset,note)
        local action=actionNames[kind]
        local rows=catalogue(map,kind,group)
        s.browse(action.." · "..group,rows,function(row,q,p)
            local unit,price=quote(kind,row.id)
            local maxLots=limit(row.id)
            local detail
            local function currentLimit()
                if kind=="sell" then
                    return math.min(maxLots,math.floor((supply(map,row.id))/unit))
                end
                local ground,ring=supply(map,currency),ringFunds(map)
                return math.min(maxLots,math.floor((ground+ring)/price))
            end
            local function confirm(lots)
                local breakdown=""
                if kind=="buy" then
                    local ground=math.min(price*lots,(supply(map,currency)))
                    local ring=ringFunds(map)
                    breakdown=("\n地面可付 %d，小乾坤界可付 %d。"):format(ground,math.min(ring,price*lots-ground))
                end
                s.pick(action.." "..row.name..(" ×%d\n%s %d 灵石。"):format(unit*lots,kind=="buy" and "支付" or "获得",price*lots)..breakdown,{
                    {"确认"..action,function()
                        local _,message=pcall(shop.Exchange,shop,map,kind,row.id,lots)
                        list(kind,group,back,q,p,tostring(message):gsub("^.-:%d+:%s*",""))
                    end},
                    {"返回上级",function() detail(lots) end}
                })
            end
            detail=function(lots)
                local cap=currentLimit()
                lots=math.min(cap,math.max(1,lots or 1))
                local options={}
                if cap>1 then
                    for _,delta in ipairs({-100,-10,10,100}) do
                        options[#options+1]={(delta>0 and "+" or "")..delta,function() detail(lots+delta) end}
                    end
                    options[#options+1]={"自定义份数",function()
                        s.input("份数 1–"..cap,lots,function(raw)
                            local n=tonumber(raw)
                            assert(n and n>=1 and n<=cap and n==math.floor(n),"请输入 1 至 "..cap.." 之间的整数。")
                            detail(n)
                        end)
                    end}
                end
                if lots>0 then options[#options+1]={"核对"..action,function() confirm(lots) end} end
                options[#options+1]={"返回上级",function() list(kind,group,back,q,p) end}
                local total=("当前 %d 份（%d 件、%d 灵石），可%s %d 份。"):format(lots,lots*unit,lots*price,action,cap)
                s.pick(row.name..(" · 每份 %d 件 / %d 灵石\n"):format(unit,price)..total,options)
            end
            detail(1)
        end,back,query,offset,note or (#rows==0 and "此分类暂无可交易的商品。" or nil))
    end
    categories=function(kind,query,offset)
        s.browse(actionNames[kind].." · 商品分类",sections(map,kind),function(row,q,y)
            list(kind,row.id,function() categories(kind,q,y) end)
        end,menu,query,offset)
    end
    menu=function()
        local ground,ring=supply(map,currency),ringFunds(map)
        local funds=("可用灵石 %d（地面 %d，小乾坤界 %d）"):format(ground+ring,ground,ring)
        s.pick(title.."\n"..funds.."\n所得物品放在门派出生点或所选本门对象附近。",{
            {"买入物资",function() categories("buy") end},
            {"售出物资",function() categories("sell") end},
            {"返回上级",function() s.close();if back then back() end end}
        })
    end
    menu()
end

local function register()
    local connector=service("Jai_HotkeyAdapter")
    if connector and connector.register then connector:register("门派交易",title,function() shop:Open() end) end
end

local function clearAction()
    if button and not button.isDisposed then button:Dispose() end
    button,host,shown=nil,nil,nil
end

local function updateAction()
    local game=CS.Wnd_GameMain and CS.Wnd_GameMain.Instance
    local ui=game and game.UIInfo
    if button and (button.isDisposed or host~=ui) then clearAction() end
    shown=selectedTradeArea()
    if not shown or not ui or ui.isDisposed then
        if button then button.visible=false end
        return
    end
    if not button then
        local b=UIPackage.CreateObject("InGame","WndBnt3_Freesize").asButton
        button,host=b,ui
        b.name,b.title="ACSTemporaryTradeArea",title
        ui:AddChild(b)
        b.onClick:Add(function(ctx)
            if ctx then ctx:StopPropagation() end
            if active and button==b and not b.isDisposed and b.visible and shown and shown==selectedTradeArea() then
                shop:Open()
            end
        end)
    end
    button.visible=true
    GameMain.ACSRightButton(ui,button,41)
end

function shop:OnInit() register() end
function shop:OnEnter()
    active,nextCheck=true,nil
    register()
end
function shop:OnRender()
    if not active then return end
    local now=CS.UnityEngine.Time.realtimeSinceStartup
    if type(now)=="number" then
        if nextCheck and now<nextCheck and now>=nextCheck-0.2 then return end
        nextCheck=now+0.2
    end
    local ok,why=pcall(updateAction)
    if not ok and self.lastError~=tostring(why) then
        self.lastError=tostring(why)
        print("[ACSTemporaryTrade] "..self.lastError)
    end
end
function shop:OnLeave()
    active,nextCheck=false,nil
    clearAction()
end
