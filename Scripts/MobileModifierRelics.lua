local edit=GameMain:GetMod("ACSModifierRelics")
local function mod(id) return GameMain:GetMod(id,true) end
local function n(v) return type(v)=="number" and v or Lib.ToNumber(v) end
local function engine() return CS.XiaWorld end
local function current(s,t)
    assert(mod("ACSModifierThings"):Current(s.map,t,"Item"),"原物品已离开地面，请重新选择。")
end
local function inputNumber(raw,lo,hi,integer)
    local v=tonumber(raw)
    assert(v and v>=lo and v<=hi and (not integer or v==math.floor(v)),
        "请输入 "..lo.." 至 "..hi..(integer and " 的整数。" or " 之间的数值。"))
    return v
end
local function closeEnough(a,b)
    return math.abs(a-b)<=0.000002*math.max(1,math.abs(b))
end
local stats={
    {"LingRecover","回灵速度",0,1e8},{"MaxLing","灵气容量",1,1e9},
    {"FlySpeed","飞行速度",0.01,100000},{"RotSpeed","转弯速度",0.01,100000},
    {"KnockBackAddition","击退强度",0,1e6},{"KnockBackResistance","击退抗性",0,1e6},
    {"Scale","法宝大小",0.01,100},{"TailLenght","拖尾长度",0,1000},
    {"AttackRate","攻击间隔",0.01,10000},{"AttackPower","基础威力",0,1e9},
    {"GodCount","天劫洗炼次数",0,36,true}
}
local function statValue(t,id)
    local data=assert(t.Fabao,"这件物品尚未炼成法宝。")
    if id=="GodCount" then return n(data.GodCount) end
    local enum=assert(engine().Fight.g_emFaBaoP[id])
    local v=n(data:GetProperty(enum))
    if id=="AttackPower" then v=v/n(data:GetGodAddtion()) end
    return v
end
function edit:SetStat(s,t,id,raw)
    current(s,t)
    for _,r in ipairs(stats) do
        if r[1]==id then
            local v=inputNumber(raw,r[3],r[4],r[5])
            if id=="GodCount" then
                local before=statValue(t,id)
                if before==36 and v<before then
                    -- Native AddGodCount returns immediately once it reaches 36.
                    assert(xlua and xlua.access,"此版本不支持回调已洗满的次数。")
                    xlua.access(t.Fabao,"<GodCount>k__BackingField",v)
                else t.Fabao:AddGodCount(v-before) end
            else t.Fabao:SetProperty(engine().Fight.g_emFaBaoP[id],v) end
            assert(closeEnough(statValue(t,id),v),"游戏未采用新数值。")
            return
        end
    end
    error("不存在的法宝属性")
end
local fsEnums={
    ElementKind={"g_emElementKind",{"None","无"},{"Jin","金"},{"Mu","木"},{"Shui","水"},{"Huo","火"},{"Tu","土"},{"Chaos","混元"}},
    RoomKind={"g_emRoomKind",{"None","不限"},{"BedRoom","卧室"},{"AncestorRoom","祖师堂"},{"WorkRoom","工坊"},
        {"BaoRoom","炼器房"},{"DanRoom","丹房"},{"Kitchen","厨房"},{"StorageRoom","仓库"}},
    RoomFengshui={"g_emFengshuiRank",{"None","不限"},{"Best","大吉"},{"VeryGood","吉"},{"Good","小吉"},
        {"Bad","小凶"},{"VeryBad","凶"},{"Worst","大凶"}},
    Localtion={"g_emFengshuiItemLocal",{"None","不限"},{"Corner","墙角"},{"CornerThree","三面靠墙"},
        {"StickingWall","靠墙"},{"DontStickingWall","不靠墙"},{"BesideDoor","靠门"}}
}
for _,entry in ipairs({{"BedRoom","卧室"},{"AncestorRoom","祖师堂"},{"WorkRoom","工坊"},{"BaoRoom","炼器房"},{"DanRoom","丹房"},{"Kitchen","厨房"}}) do
    local choices=fsEnums.Localtion
    choices[#choices+1]={"Beside"..entry[1],"毗邻"..entry[2]}
    choices[#choices+1]={"DnotBeside"..entry[1],"远离"..entry[2]}
end
local fields={{"AddV","风水附加值",-1e6,1e6},{"RoomLevel","所需房间等级",-1,100,true},
    {"ElementPower","所需五行强度",-1,1e6},{"ElementKind","所需五行"},{"Localtion","摆放位置"},
    {"RoomFengshui","所需风水"},{"RoomKind","所需房间"}}
local function itemFS(t)
    return t.def.Item.Fengshui or n(t.FSItemState)>0
end
local function fsData(t)
    assert(itemFS(t),"这件物品没有镇物属性。")
    return assert(t.FengshuiItem,"游戏尚未生成镇物属性。")
end
local function forkFS(t)
    local old=fsData(t)
    -- Both built-in ItemData.Fengshui and the native item copy operation
    -- can share the same object. Fork even a generated talisman before edits.
    local copy=engine().FengshuiItemData()
    for _,r in ipairs(fields) do copy[r[1]]=old[r[1]] end
    for _,field in ipairs({"Specials","Modifiers","ModifierScale"}) do
        local list=old[field]
        if list then copy[field]=list:GetRange(0,n(list.Count)) end
    end
    assert(xlua and xlua.access,"手机版未开放单件镇物副本。")
    xlua.access(t,"m_cFengShuiItem",copy)
    assert(t.FengshuiItem==copy,"游戏未登记单件镇物副本。")
    return copy
end
local function choice(id,value)
    local options=fsEnums[id]
    for i=2,#options do
        local opt=options[i]
        local v=engine()[options[1]][opt[1]]
        if (opt[1]==value or v==value) and v~=nil then return v,opt[2] end
    end
end
function edit:SetFengshui(s,t,id,raw)
    current(s,t)
    for _,r in ipairs(fields) do
        if r[1]==id then
            local value
            if fsEnums[id] then value=assert(choice(id,raw),"当前版本没有这个选项。")
            else value=inputNumber(raw,r[3],r[4],r[5]) end
            local d=forkFS(t)
            d[id]=value
            if fsEnums[id] then assert(d[id]==value,"游戏未采用镇物条件。")
            else assert(closeEnough(n(d[id]),value),"游戏未采用镇物属性。") end
            if t.AtRoom then t.AtRoom:UpdateData(1) end
            return
        end
    end
    error("不存在的镇物属性")
end

local function syncAbility(a)
    local e=engine().Fight.g_emFabaoSpecialAbility
    return a.Kind==e.Sync_AddFlag or a.Kind==e.Sync_AddEquptData or a.Kind==e.Sync_AddEquptDataModifier
end
function edit:Templates()
    local result={}
    local e=engine()
    local ok,defs=e.ThingMgr.Instance.m_mapThingDefs:TryGetValue(2)
    assert(ok and defs,"无法读取本机物品定义。")
    for id,d in pairs(defs) do
        local f=d.Item and d.Item.Fabao
        local list=f and f.SpecialAbility
        if list then
            for i=0,n(list.Count)-1 do
                local a=list[i]
                if a and not syncAbility(a) then
                    result[#result+1]={id=id.."#"..i,label=(d.ThingName or id).." · "..(a.Desc or tostring(a.Kind)),source=a}
                end
            end
        end
    end
    table.sort(result,function(a,b)return a.id<b.id end)
    return result
end
local function cloneAbility(a)
    local copy=engine().FabaoSpecialAbility(a)
    -- The native copy constructor on PC omits Flag.
    copy.Flag=a.Flag
    return copy
end
function edit:AddAbility(s,t,src)
    current(s,t)
    assert(src and not syncAbility(src),"该词条会同步改写装备数据。")
    local f=assert(t.Fabao)
    local list=assert(f.AbilityDatas)
    local count=n(list.Count)
    local copy=cloneAbility(src)
    t:AddFabaoAbilityData(copy)
    assert(n(list.Count)==count+1 and list[count]==copy,"游戏未添加秘宝特效。")
    return copy
end
local function slot(t,index,expected)
    local f=assert(t.Fabao)
    local list=assert(f.AbilityDatas)
    assert(index>=0 and index<n(list.Count) and list[index]==expected,"秘宝词条已变化，请重新选择。")
    assert(not syncAbility(expected),"该词条同时关联装备属性，请保留原生记录。")
    return list,f
end
function edit:RemoveAbility(s,t,index,expected)
    current(s,t)
    local list,f=slot(t,index,expected)
    assert(index>=n(f.FabaoWithAbilityCount),"这条特效属于法宝的固有词条。")
    local old=n(list.Count)
    list:RemoveAt(index)
    assert(n(list.Count)==old-1,"游戏未删除词条。")
end
local parameters={
    FlyDamageAddP={{"fParam1","每秒威力增幅",0,1000}},
    HitAddRecovery={{"fParam1","伤害转为灵气的比例",0,1000}},
    HitCountAddMirror={{"nParam1","触发所需攻击次数",1,100000,true},{"nParam2","分形数量",1,100,true},{"fParam1","分形持续秒数",0.01,10000}},
    HitCountAddSubColdDown={{"nParam1","触发所需攻击次数",1,100000,true},{"fParam1","减少冷却秒数",0,10000}},
    MultiKillAddPowerUp={{"nParam1","最大叠加层数",1,100000,true},{"fParam1","每层威力增幅",0,1000}},
    DanCountAddPowerUp={{"fParam1","每种丹药威力增幅",0,1000}},
    AgeAddPowerUp={{"fParam1","威力增幅",0,1000},{"fParam2","起效寿元比例",0,1}},
    FristHitPowerUp={{"fParam1","首击威力增幅",0,1000}},
    LastLingCostPowerUp={{"nParam1","每层消耗灵气",1,1000000,true},{"fParam1","每层威力增幅",0,1000},{"fParam2","最大威力增幅",0,1000}},
    HitCountAddDamage={{"nParam1","触发所需攻击次数",1,100000,true}},
    HitCountCostSkill={{"nParam1","触发所需攻击次数",1,100000,true}},
    HitSameFabaoAndEffect={{"nParam1","触发所需攻击次数",1,100000,true}}
}
local function params(a)
    for id,rows in pairs(parameters) do
        if engine().Fight.g_emFabaoSpecialAbility[id]==a.Kind then return rows end
    end
    return {}
end
function edit:SetAbility(s,t,index,expected,id,raw)
    current(s,t)
    local list=slot(t,index,expected)
    for _,r in ipairs(params(expected)) do
        if r[1]==id then
            local value=inputNumber(raw,r[3],r[4],r[5])
            local copy=cloneAbility(expected)
            copy[id]=value
            local parts={}
            for _,p in ipairs(params(copy)) do parts[#parts+1]=p[2].." "..string.format("%.5g",n(copy[p[1]])) end
            local text=expected.Desc or ""
            local base=text:match("\n【原始说明】(.*)$") or text
            copy.Desc="【自定义数值】"..table.concat(parts,"，").."\n【原始说明】"..base
            list[index]=copy
            assert(list[index]==copy and closeEnough(n(copy[id]),value),"游戏未登记特效数值。")
            return copy
        end
    end
    error("这条秘宝特效没有该参数。")
end

local details,abilities,home
local function numeric(s,t,title,initial,r,submit)
    s.input(title.."（"..r[3].." 至 "..r[4].."）",initial,function(raw)
        current(s,t)
        submit(raw)
    end)
end
abilities=function(s,t,query,page)
    current(s,t)
    local rows={}
    local list=t.Fabao.AbilityDatas
    local function refresh() abilities(s,t,query,page) end
    for i=0,n(list.Count)-1 do
        local a,index=list[i],i
        local label=(a.Desc and a.Desc~="" and a.Desc) or tostring(a.Kind)
        rows[#rows+1]={id=index+1,label=label,show=function()
            current(s,t)
            assert(list[index]==a,"秘宝词条已变化。")
            local options={}
            if not syncAbility(a) then
                for _,p in ipairs(params(a)) do
                    local r=p
                    options[#options+1]={r[2].." · "..n(a[r[1]]),function()
                        numeric(s,t,r[2],n(a[r[1]]),r,function(v)
                            edit:SetAbility(s,t,index,a,r[1],v);refresh()
                        end)
                    end}
                end
                if index>=n(t.Fabao.FabaoWithAbilityCount) then
                    options[#options+1]={"移除这条特效",function() edit:RemoveAbility(s,t,index,a);refresh() end}
                end
            end
            options[#options+1]={"返回上级",refresh}
            s.pick(label,options)
        end}
    end
    table.insert(rows,1,{id="add",label="添加秘宝战斗特效",show=function()
        s.browse("从游戏内的秘宝选择特效",edit:Templates(),function(r)
            edit:AddAbility(s,t,r.source);refresh()
        end,refresh)
    end})
    s.browse(t:GetName().." · 秘宝特效",rows,function(r,q,p)
        query,page=q,p; r.show()
    end,function() details(s,t) end,query,page)
end
details=function(s,t)
    current(s,t)
    local rows={}
    if t.IsFaBao and t.Fabao then
        rows[#rows+1]={"法宝属性",function()
            local opts={}
            for _,attr in ipairs(stats) do
                local r=attr
                local v=statValue(t,r[1])
                opts[#opts+1]={id=r[1],label=r[2].." · "..string.format("%.6g",v),show=function()
                    numeric(s,t,r[2],statValue(t,r[1]),r,function(raw)
                        edit:SetStat(s,t,r[1],raw);details(s,t)
                    end)
                end}
            end
            s.browse("法宝属性",opts,function(r) r.show() end,function() details(s,t) end)
        end}
        if t.Fabao.AbilityDatas then rows[#rows+1]={"秘宝战斗特效",function() abilities(s,t) end} end
    end
    if itemFS(t) then
        local function fengshuiMenu()
            current(s,t)
            local fs=fsData(t)
            local opts={}
            for _,entry in ipairs(fields) do
                local r=entry
                local v=fs[r[1]]
                local enums=fsEnums[r[1]]
                local _,valueName
                if enums then _,valueName=choice(r[1],v) end
                opts[#opts+1]={r[2].." · "..(valueName or tostring(v)),function()
                    local function apply(input) edit:SetFengshui(s,t,r[1],input);details(s,t) end
                    if enums then
                        local options={}
                        for i=2,#enums do
                            local c=enums[i]
                            options[#options+1]={id=c[1],label=c[2]}
                        end
                        s.browse(r[2],options,function(c) apply(c.id) end,fengshuiMenu)
                    else numeric(s,t,r[2],v,r,apply) end
                end}
            end
            opts[#opts+1]={"返回上级",function() details(s,t) end}
            s.pick(t:GetName().." · 镇物",opts)
        end
        rows[#rows+1]={"镇物属性与生效条件",fengshuiMenu}
    end
    rows[#rows+1]={"重新选择物品",function()
        local origin=s.listBack
        home(s,function() s.listBack=origin; details(s,t) end)
    end}
    rows[#rows+1]={"返回上级",s.listBack or s.back}
    s.pick(t:GetName(),rows)
end
home=function(s,back)
    local all=mod("ACSModifierThings"):List(s.map,"Item","")
    local rows={}
    for _,r in ipairs(all) do
        if r.t.IsFaBao or itemFS(r.t) then rows[#rows+1]=r end
    end
    s.browse(#rows>0 and "选择地面法宝、秘宝或镇物" or "地面上没有法宝或镇物，可先从人物身上卸下",rows,
        function(row,q,p,list) s.listBack=list; details(s,row.t) end,back or s.back)
end
function edit:Open(anchor)
    local s=mod("ACSModifierTouch"):Session(anchor)
    local selected=engine().UILogicMode_Select.Instance.CurSelectThing
    if mod("ACSModifierThings"):Current(s.map,selected,"Item") and (selected.IsFaBao or itemFS(selected)) then
        details(s,selected)
    else home(s) end
end
