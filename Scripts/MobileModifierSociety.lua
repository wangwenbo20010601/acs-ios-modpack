local society=GameMain:GetMod("ACSModifierSociety")
local function x() return CS.XiaWorld end
local function num(v) return type(v)=="number" and v or Lib.ToNumber(v) end
local function vector(list,fn)
    if list then for i=0,num(list.Count)-1 do fn(list[i],i) end end
end
local function dictionary(items,fn)
    if not items then return end
    local it=items:GetEnumerator()
    while it:MoveNext() do local v=it.Current; fn(v.Key,v.Value) end
end
local function sorted(rows)
    table.sort(rows,function(a,b)
        if a.label==b.label then return tostring(a.id)<tostring(b.id) end
        return a.label<b.label
    end)
    return rows
end
local function integer(raw,low,high)
    local v=tonumber(raw)
    assert(v and v==math.floor(v) and v>=low and v<=high,"请输入 "..low.." 至 "..high.." 的整数")
    return v
end
local function jhm() return x().JianghuMgr.Instance end
local function schools() return x().SchoolGlobleMgr.Instance end
local function school() return x().SchoolMgr.Instance end
local function core() return GameMain:GetMod("ACSModifierData",true) end
local function tang(ref)
    local t=school():GetTang(ref.Id)
    assert(t and t==ref,"此堂口已经变更")
    return t
end
local function known(seed)
    local j,s=jhm(),schools()
    assert(s.JianghuNpcs:ContainsKey(seed) or j.KnowNpcData:ContainsKey(seed),"此人已离开江湖名册")
    return j:GetKnowNpcData(seed)
end
local function know(seed)
    if not known(seed) then jhm():AddKnowNpcData(seed,x().g_emJHNpcDataType.None,0,nil) end
    return assert(jhm():GetKnowNpcData(seed),"结识失败")
end
function society:People(onlyKnown)
    local rows,seen={},{}
    local j,s=jhm(),schools()
    local function add(k)
        local id=num(k)
        if seen[id] then return end
        seen[id]=true
        local def=j:GetJHNpcDataByRandomSeed(id)
        local name=def and ((def.LastName or "")..(def.FristName or "")) or ""
        local condition=s:IsJianghuNpcDie(id) and "已故" or (s:IsJianghuNpcLeave(id) and "已离开" or "在世")
        rows[#rows+1]={id=id,label=(name~="" and name or "江湖人物").." · "..condition.." · "..id}
    end
    if not onlyKnown then dictionary(s.JianghuNpcs,add) end
    dictionary(j.KnowNpcData,add)
    return sorted(rows)
end
function society:Visit(seed,action)
    known(seed)
    local s,j=schools(),jhm()
    if action=="know" then know(seed);j:KnowNpcAllData(seed,false)
    elseif action=="depart" then
        assert(not s:IsJianghuNpcDie(seed),"此人已故")
        s:AddJianghuNpcLeave(seed); assert(s:IsJianghuNpcLeave(seed),"离开状态未更新")
    elseif action=="back" then
        s:AddJianghuNpcBack(seed); assert(not s:IsJianghuNpcLeave(seed),"返回状态未更新")
    elseif action=="invite" then
        assert(not s:IsJianghuNpcDie(seed) and not s:IsJianghuNpcLeave(seed),"请先让人物返回江湖")
        local map=x().World.Instance.map
        local inMap
        vector(x().ThingMgr.Instance:GetThingList(x().g_emThingType.Npc),function(n)
            if n and n.IsValid and n.AtG and n.map==map and not n.IsDeath and num(n.JiangHuSeed)==seed then inMap=n end
        end)
        return inMap or assert(map:AddWalker(seed,"",1,0,nil),"游戏未能邀请此人来访")
    elseif action=="die" then
        s:SaveJianghuNpcDie(seed,true); assert(s:IsJianghuNpcDie(seed),"死亡记录未更新")
    elseif action=="revive" then
        s:RemoveJianghuNpcDie(seed); assert(not s:IsJianghuNpcDie(seed),"死亡记录未解除")
    end
end
function society:Member(map,ref,npc,action)
    local t=tang(ref)
    assert(core():Current(map,npc) and npc.IsSmartRace and npc.IsPlayerThing,"请选择当前地图的本门成员")
    local id,tid=num(npc.ID),num(t.Id)
    local master=num(t.Master)
    if action=="remove" then
        assert(t.Npcs and t.Npcs:Contains(id) and master~=id,"请先更换堂主，或重新选择堂众")
        school():TangRemoveNpc(tid,npc)
        assert(not t.Npcs:Contains(id),"成员仍在堂内")
    else
        local joined=num(npc.TangJoined)
        assert(joined==0 or joined==tid,"请先将此人从原堂口移出")
        if action=="master" then
            assert(npc.IsDisciple,"堂主须为内门弟子")
            school():ChangeTangMaster(tid,npc)
            assert(num(t.Master)==id,"未能更换堂主")
        else
            assert(master~=id and (not t.Npcs or not t.Npcs:Contains(id)),"此人已在堂内")
            local ids
            if t.Npcs then ids=t.Npcs:GetRange(0,num(t.Npcs.Count))
            else
                local listType=t:GetType():GetField("Npcs").FieldType
                ids=CS.System.Activator.CreateInstance(listType)
            end
            ids:Add(id)
            school():SetTangNpcs(tid,ids)
            assert(t.Npcs and t.Npcs:Contains(id) and num(npc.TangJoined)==tid,"成员未能加入堂口")
        end
    end
end
local function editMember(ui,t,action,back)
    local rows={}
    for _,r in ipairs(core():People(ui.map)) do
        local n=r.object
        local member=t.Npcs and t.Npcs:Contains(r.id)
        if n.IsPlayerThing and ((action=="remove" and member and num(t.Master)~=r.id)
            or (action~="remove" and (num(n.TangJoined)==0 or num(n.TangJoined)==num(t.Id))
            and num(t.Master)~=r.id and (action=="master" and n.IsDisciple or action=="add" and not member))) then
            rows[#rows+1]=r
        end
    end
    ui.browse("选择本门人物",rows,function(r) society:Member(ui.map,t,r.object,action);back() end,back)
end
local function chooseTang(ui,home,query,page)
    local rows={}
    vector(school().Tangs,function(t) rows[#rows+1]={id=num(t.Id),label=t.Name,object=t} end)
    local function listAgain() chooseTang(ui,home,query,page) end
    local function edit(ref,note)
        local t=tang(ref)
        local function back() edit(t) end
        local function members(op) editMember(ui,t,op,back) end
        ui.pick(t.Name..(note and "\n"..note or ""),{
            {"修改堂名",function()
                ui.input("新堂名",t.Name,function(name)
                    assert(name~="","堂名不能为空")
                    school():ChangeTangName(tang(ref).Id,name);back()
                end)
            end},
            {"堂口专精",function()
                local options={}
                vector(schools():GetTangMasteryName(),function(k)
                    local def=schools():GetTangMasteryDef(k)
                    if def then options[#options+1]={id=k,label=def.DisplayName or k} end
                end)
                ui.browse("选择专精",sorted(options),function(r) school():ChangeTangMastery(tang(ref).Id,r.id);back() end,back)
            end},
            {"更换堂主",function() members("master") end},{"添加堂众",function() members("add") end},
            {"移出堂众",function() members("remove") end},
            {"绑定分堂区域",function()
                local areas=x().AreaMgr.Instance
                local options={{id=0,label="解除现有绑定"}}
                local function inUse(id)
                    local used=false
                    vector(school().Tangs,function(other)
                        if other~=t and num(other.Area)==id then used=true end
                    end)
                    return used
                end
                vector(areas:GetAreas("Tang"),function(a)
                    local id=num(a.ID)
                    if not inUse(id) then options[#options+1]={id=id,label=a.Name.." · "..id,area=a} end
                end)
                ui.browse("选择分堂区域",options,function(r)
                    local cur=tang(ref)
                    if r.area then
                        assert(areas:FindAreaByID(r.id)==r.area and not inUse(r.id),"区域已变更")
                    end
                    school():BingTangArea(cur.Id,r.area)
                    assert((r.id==0 and num(cur.Area)<=0) or num(cur.Area)==r.id,"区域未更新")
                    back()
                end,back)
            end},
            {t.close and "开放堂口" or "关闭堂口",function()
                local cur=tang(ref)
                cur.close=not cur.close;school():UpdateTangPower(cur,cur.close);back()
            end},{"返回上级",listAgain}
        })
    end
    ui.browse("门派堂口",sorted(rows),function(r,q,p) query,page=q,p; edit(r.object) end,home,query,page)
end
local function preferences(seed)
    local def=assert(jhm():GetJHNpcDataByRandomSeed(seed),"此人没有可用江湖资料")
    local function items(raw)
        local names={}
        vector(raw,function(id)
            local item=x().ThingMgr.Instance:GetDef(x().g_emThingType.Item,id)
            names[#names+1]=item and item.ThingName or id
        end)
        return #names>0 and table.concat(names,"、") or "无"
    end
    return "称号："..(def.Title or "").."\n声望："..num(def.Fame).."\n喜爱："..items(def.LikeItems).."\n厌恶："..items(def.HateItems)
end
local function jianghu(ui,onlyKnown,home,query,page)
    local rows=society:People(onlyKnown)
    local function listAgain() jianghu(ui,onlyKnown,home,query,page) end
    local function edit(seed,label,note)
        local k=known(seed)
        local function refresh(n) edit(seed,label,n) end
        local dead=schools():IsJianghuNpcDie(seed)
        local dest=schools():IsJianghuNpcLeave(seed)
        local entries={{"查看人物喜恶与声望",function() refresh(preferences(seed)) end},
            {"结识并了解全部资料",function() society:Visit(seed,"know");refresh("已了解此人") end}}
        for _,field in ipairs({{"favour","好感",0,100},{"Vigilance","警觉",0,1},{"hlock","好感锁",0,1}}) do
            local f=field
            entries[#entries+1]={f[2]..(k and " · "..num(k[f[1]]) or ""),function()
                ui.input(f[2].." · "..f[3].." 至 "..f[4],k and num(k[f[1]]) or 0,function(raw)
                    local value=integer(raw,f[3],f[4])
                    know(seed)[f[1]]=value;refresh()
                end)
            end}
        end
        if not dead then
            if not dest then
                entries[#entries+1]={"邀请来访并查看人物",function()
                    local n=society:Visit(seed,"invite")
                    ui.openPerson(n,refresh)
                end}
            end
            entries[#entries+1]={dest and "返回江湖" or "离开江湖",function()
                society:Visit(seed,dest and "back" or "depart");refresh()
            end}
        end
        local act=dead and "解除江湖死亡记录" or "标记为已故"
        entries[#entries+1]={act,function()
            ui.pick(act.."？",{{"确定",function() society:Visit(seed,dead and "revive" or "die");listAgain() end},
                {"返回上级",function() refresh() end}})
        end}
        entries[#entries+1]={"返回上级",listAgain}
        ui.pick((label:match("^(.-) ·") or label)..(note and "\n"..note or ""),entries)
    end
    ui.browse(onlyKnown and "已结识人物" or "江湖人物名册",rows,function(r,q,p)
        query,page=q,p; edit(r.id,r.label)
    end,home,query,page)
end
local tradeFields={{"ComeInterval","来访间隔"},{"KillTrader","已击杀行商数"},{"FirstComeDay","首次来访日",true},
    {"NextComeDay_Min","下次来访最短天数",true},{"NextComeDay_Max","下次来访最长天数",true},{"WalkTradeStaySec","停留秒数",true}}
local function trader(ui,home)
    local entries={}
    local function again() trader(ui,home) end
    local function object(f) return f[3] and x().WalkTraderData or assert(x().TradeMgr.Instance.WalkTrader,"行商数据尚未创建") end
    for _,field in ipairs(tradeFields) do
        local f=field
        entries[#entries+1]={f[2].." · "..num(object(f)[f[1]]),function()
            ui.input(f[2],num(object(f)[f[1]]),function(raw)
                local target=object(f)
                local v=integer(raw,0,2147483647)
                if f[1]=="NextComeDay_Min" then assert(v<=num(target.NextComeDay_Max),"最短时间不能超过最长时间") end
                if f[1]=="NextComeDay_Max" then assert(v>=num(target.NextComeDay_Min),"最长时间不能小于最短时间") end
                target[f[1]]=v;again()
            end)
        end}
    end
    entries[#entries+1]={"召来行商",function()
        ui.input("行商姓名","",function(name)
            assert(name~="","请输入行商姓名")
            assert(x().TradeMgr.Instance.WalkTrader:AddTraderNpc(name,nil),"游戏未能生成行商")
            again()
        end)
    end}
    entries[#entries+1]={"返回上级",home}
    ui.pick("行商设置",entries)
end
function society:Unlock(kind,id)
    local j=jhm()
    if kind=="clue" then
        assert(j:GetClueData(id),"线索编号不存在")
        if not j:IsClueUnLocked(id) then j:UnLockClue(id,false) end
        return j:IsClueUnLocked(id)
    end
    assert(j:GetSecretData(id),"秘闻编号不存在")
    if not j:IsSecretUnLocked(id) then j:UnlockSecrect(id,false) end
    return j:IsSecretUnLocked(id)
end
local function clues(ui,home,kind,note)
    local label=kind=="clue" and "线索" or "秘闻"
    local function apply(id) assert(society:Unlock(kind,id),"游戏未接受解锁操作") end
    local function byId() ui.input("输入"..label.."编号","",function(raw)
        apply(integer(raw,0,2147483647));clues(ui,home,kind,"已解锁 "..raw)
    end) end
    local entries={{"按编号解锁",byId}}
    local ok,registry=pcall(core().DefinitionMap,core(),x().JianghuMgr,kind=="clue" and "sClues" or "sSecrets")
    if ok and registry then
        entries[#entries+1]={"解锁全部"..label,function()
            local count=0
            dictionary(registry,function(k)
                local id=num(k)
                local exists=kind=="clue" and jhm():IsClueUnLocked(id) or kind=="secret" and jhm():IsSecretUnLocked(id)
                if not exists then apply(id);count=count+1 end
            end)
            clues(ui,home,kind,"本次新增 "..count.." 条")
        end}
    end
    entries[#entries+1]={"返回上级",home}
    ui.pick(label..(note and "\n"..note or ""),entries)
end
function society:Open(anchor)
    local ui=GameMain:GetMod("ACSModifierTouch",true):Session(anchor)
    local function home()
        ui.pick("江湖与堂口",{
            {"全部江湖人物",function() jianghu(ui,false,home) end},{"已结识人物",function() jianghu(ui,true,home) end},
            {"调查线索",function() clues(ui,home,"clue") end},{"江湖秘闻",function() clues(ui,home,"secret") end},
            {"行商设置",function() trader(ui,home) end},{"门派堂口",function() chooseTang(ui,home) end},
            {"返回上级",ui.back}
        })
    end
    home()
end
