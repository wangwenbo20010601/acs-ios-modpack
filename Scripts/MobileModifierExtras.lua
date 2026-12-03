local extras=GameMain:GetMod("ACSModifierExtras")
local key="ACS.Modifier.NativeNpcPack.V1"
local active,pending,failedMap
local camps={"None","Player","Friend","Enemy"}
local function x() return CS.XiaWorld end
local function mapNow()
    local w=x().World.Instance
    return w and w.map
end
local function num(v) return type(v)=="number" and v or Lib.ToNumber(v) end
local function api() return GameMain:GetMod("ACSModifierData",true) end
local function clean(s) return (tostring(s):gsub("^.-:%d+:%s*","")) end
local function valid(map,t) return api():Current(map,t) and t.IsSmartRace end
local function ensureMap(map) assert(map and map==mapNow(),"当前地图已切换。") end

local function excluded(m)
    if not m or not m.IsVaild then return false end
    if m.FightModifier then return true end
    local d=m.def
    return d and num(d.Sync)==0 and (not d.FromExperience or d.FromExperience=="") and (not d.FromFeature or d.FromFeature=="")
end
local function nativePack(map,npc)
    assert(valid(map,npc),"请选择本图在场的存活人物。")
    local mgr=assert(x().RPGMapMgr.Instance,"当前版本未开放人物复制。")
    local properties=npc.PropertyMgr
    local pr=properties.Practice
    assert(not (pr and (pr.GodPracticeData or pr.BodyPracticeData)) and not npc.ThingToHuman,
        "体修、神修和精怪本体的专属数据目前不能完整迁移。")
    local advanced=npc.IsDisciple and pr and pr:GetGongStateLevel()==x().g_emGongStageLevel.God2
    local original=assert(properties.m_lisModifiers,"无法核对人物状态。")
    -- GetNpcPackString calls FightMapMgr.GetNpcPack, which REMOVES fight and
    -- non-sync modifiers from its input. Present a filtered native list for this
    -- synchronous call so those live effects and their timers stay on the source.
    local filtered
    for i=0,num(original.Count)-1 do
        if excluded(original[i]) then
            filtered=CS.System.Activator.CreateInstance(original:GetType())
            for j=0,num(original.Count)-1 do if not excluded(original[j]) then filtered:Add(original[j]) end end
            break
        end
    end
    local camp
    for _,name in ipairs(camps) do if npc.Camp==x().Fight.g_emFightCamp[name] then camp=name;break end end
    assert(camp,"此人物的阵营不受支持。")
    if filtered then properties.m_lisModifiers=filtered end
    local ok,body=pcall(function() return mgr:GetNpcPackString(npc) end)
    if filtered then properties.m_lisModifiers=original end
    assert(ok and type(body)=="string" and #body>0,"游戏未能导出人物："..(ok and "空模板" or clean(body)))
    local safe=GameMain:GetMod("ACSModifierPack"):Prepare(body)
    return {body=safe,name=npc:GetName():gsub("[%c]"," "),camp=camp,advanced=advanced}
end
local function hash(s)
    local a,b=1,0
    for i=1,#s do a=(a+s:byte(i))%65521;b=(b+a)%65521 end
    return string.format("%.0f",b*65536+a)
end
local function encode(p)
    local body=p.camp.."\n"..(p.advanced and "1" or "0").."\n"..p.name.."\n"..p.body
    return "NPC2\n"..#body.."\n"..hash(body).."\n"..body
end
local function read()
    local record=CS.UnityEngine.PlayerPrefs.GetString(key,"")
    if record=="" then return end
    local size,sum,body=record:match("^NPC2\n(%d+)\n(%d+)\n(.*)$")
    assert(body and #body==tonumber(size) and hash(body)==sum,"设备人物模板不完整，请从原档重新复制。")
    local camp,advanced,name,data=body:match("^([^\n]+)\n([01])\n([^\n]*)\n(.+)$")
    local allowed=false
    for _,k in ipairs(camps) do if k==camp then allowed=true end end
    assert(allowed and data,"设备人物模板格式错误。")
    return {name=name,camp=camp,body=data,advanced=advanced=="1"}
end
function extras:Store(map,npc)
    local packed=nativePack(map,npc)
    local prefs=CS.UnityEngine.PlayerPrefs
    local original=prefs.GetString(key,"")
    local record=encode(packed)
    local ok,err=pcall(function()
        prefs.SetString(key,record);prefs.Save()
        assert(prefs.GetString(key,"")==record,"本设备没有保存完整人物数据。")
    end)
    if not ok then
        if original=="" then prefs.DeleteKey(key) else prefs.SetString(key,original) end
        prefs.Save()
        error(err)
    end
    return packed.name
end
local function tile(map,k)
    if not (k and k>0 and k==math.floor(k) and map:KeyVaild(k) and not map:IsInDark(k,true) and map:CheckGridWalkAble(k,false)) then return false end
    local terrain=map.Terrain:GetTerrain(k)
    return terrain and not terrain.IsWater
end
local function nearby(map,k)
    if tile(map,k) then return k end
    local size=num(map.Size)
    if not k or k<0 or k>=size*size then return end
    local cx,cy=k%size,math.floor(k/size)
    for r=1,4 do
        for y=math.max(0,cy-r),math.min(size-1,cy+r) do
            for xx=math.max(0,cx-r),math.min(size-1,cx+r) do
                local target=y*size+xx
                if (math.abs(xx-cx)==r or math.abs(y-cy)==r) and tile(map,target) then return target end
            end
        end
    end
end
local function applyCamp(map,obj,camp)
    assert(obj and obj.IsValid and obj.AtG and obj.map==map,"游戏未返回在场的新人物。")
    local want=x().Fight.g_emFightCamp[camp]
    if obj.Camp~=want then obj:SetCamp(want,true) end
    assert(obj.Camp==want,"新人物已生成，但阵营尚未恢复。")
end
local function import(map,k,p)
    ensureMap(map)
    assert(failedMap~=map,"上次原生导入中断，请退出本局且不要保存，重新读档后再操作。")
    assert(tile(map,k),"请选择已探索、可通行的地格。")
    local mgr=assert(x().RPGMapMgr.Instance,"此版本没有人物导入接口。")
    local worldMgr=assert(x().WorldMgr.Instance,"无法检查地图加载状态。")
    local loading=worldMgr.IsLoading
    assert(loading==false,"请等待地图加载完毕。")
    local old=mgr.ForbidSerialize
    assert(type(old)=="boolean","无法保存原来的序列化状态。")
    local things=x().ThingMgr.Instance
    local existing={}
    local all=things:GetThingList(x().g_emThingType.Npc)
    for i=0,num(all.Count)-1 do local t=all[i];if t then existing[num(t.ID)]=true end end
    local olderRpg=x().RPGMapMgr.RPGNow
    local temporary=p.advanced and olderRpg==nil
    if temporary then
        -- MakeNpc adjusts ascension timing against RPGNow.TolSecond, which
        -- normally only exists inside an RPG scenario. Preserve the interval.
        local r=x().SL_RPG()
        r.TolSecond=x().World.Instance.TolSecondD
        x().RPGMapMgr.RPGNow=r
    end
    local ok,obj=pcall(function() return mgr:ImportNpc(k,p.body) end)
    if temporary then x().RPGMapMgr.RPGNow=olderRpg end
    worldMgr.IsLoading=loading
    mgr.ForbidSerialize=old
    if not ok or not obj or existing[num(obj.ID)] or not obj.IsValid or things:FindThingByID(num(obj.ID))~=obj then
        failedMap=map
        error("原生导入中断或未返回独立的新人物。请退出本局且不要保存，再从原档重新载入。"..(not ok and clean(obj) or ""))
    end
    local restored,reason=pcall(applyCamp,map,obj,p.camp)
    if not restored then
        pending={map=map,object=obj,camp=p.camp}
        error("已生成人物，请使用「恢复新人物阵营」继续："..clean(reason))
    end
    return obj
end
function extras:Clone(map,npc)
    assert(not pending or pending.map~=map,"请先处理上一位新人物的阵营。")
    assert(valid(map,npc),"原人物已离开地图。")
    local k=assert(nearby(map,num(npc.Key)),"人物附近没有可通行地格。")
    return import(map,k,nativePack(map,npc))
end
function extras:Paste(map,k)
    assert(not pending or pending.map~=map,"请先处理上一位新人物的阵营。")
    return import(map,k,assert(read(),"本设备尚无人物模板。"))
end
local function achievementMgr()
    local watch=CS.GameWatch.Instance
    return assert(watch and watch.Achievement,"当前版本未开放成就管理。")
end
function extras:Achievements(map)
    ensureMap(map)
    local mgr=achievementMgr()
    local it=mgr.Achievements:GetEnumerator()
    local rows={}
    while it:MoveNext() do
        local a=it.Current.Value
        if a and a.Name and a.Name~="" then
            local id=num(a.ID)
            rows[#rows+1]={id=id,name=a.Name,unlocked=mgr:IsUnLockAchievement(id)}
        end
    end
    table.sort(rows,function(a,b) return a.id<b.id end)
    return rows
end
function extras:Unlock(map,id)
    local mgr=achievementMgr()
    local done,unchanged=0,0
    for _,r in ipairs(self:Achievements(map)) do
        if not r.unlocked and (not id or r.id==id) then
            ensureMap(map)
            -- The game's handler enforces mode and manages any platform sync.
            local ok=pcall(function() mgr:UnLockAchievement(r.id) end)
            if ok and mgr:IsUnLockAchievement(r.id) then done=done+1 else unchanged=unchanged+1 end
        end
    end
    return ("新增 %d 项，游戏未解锁 %d 项。"):format(done,unchanged)
end

local function guard(s,run)
    s.generation=s.generation+1
    local token=s.generation
    return function(arg)
        if active~=s or token~=s.generation or s.map~=mapNow() then return end
        s.generation=s.generation+1
        local ok,why=pcall(run,arg)
        if not ok then world:ShowMsgBox(clean(why),"修改器") end
    end
end
local function choose(s,title,rows)
    local labels={}
    for i,r in ipairs(rows) do labels[i]=r[1] end
    world:ShowSelectBox(title,labels,1,1,guard(s,function(selected)
        if selected and num(selected.Count)==1 then
            local r=rows[num(selected[0])+1]
            if r then r[2]() end
        end
    end))
end
local function browse(s,title,entries,activate,back,q,page)
    q=q or "";page=page or 1
    local visible={}
    for _,r in ipairs(entries) do
        if q=="" or r.label:find(q,1,true) or tostring(r.id)==q then visible[#visible+1]=r end
    end
    local pages=math.max(1,math.ceil(#visible/8))
    local function samePage() browse(s,title,entries,activate,back,q,page) end
    local rows={{"搜索名称或编号",function()
        CS.Wnd_Message.Show(q,2,guard(s,function(value)
            if value==nil then samePage() else browse(s,title,entries,activate,back,tostring(value),1) end
        end),true,"搜索（留空显示全部）",1,0,"")
    end}}
    for i=(page-1)*8+1,math.min(#visible,page*8) do
        local r=visible[i];rows[#rows+1]={r.label,function() activate(r,samePage) end}
    end
    if page>1 then rows[#rows+1]={"上一页",function() browse(s,title,entries,activate,back,q,page-1) end} end
    if page<pages then rows[#rows+1]={"下一页",function() browse(s,title,entries,activate,back,q,page+1) end} end
    rows[#rows+1]={"返回上级",back}
    choose(s,title.."  "..page.."/"..pages,rows)
end
local home,transfers,awards
transfers=function(s)
    local ok,p=pcall(read)
    local text=ok and (p and p.name or "空") or "数据不完整"
    local rows={}
    local function selectNpc(copy)
        local entries=api():People(s.map,false)
        browse(s,"选择在场人物",entries,function(r,backToList)
            local n=r.object
            assert(valid(s.map,n),"人物已离开地图。")
            local info=copy and ("把「"..n:GetName().."」写入本设备人物槽"..(p and "并替换旧模板" or "").."？")
                or ("在「"..n:GetName().."」附近生成一位同阵营副本？")
            choose(s,info,{{"确定",function()
                local note
                if copy then note="已存入本设备："..extras:Store(s.map,n) else note="已在本图生成："..extras:Clone(s.map,n):GetName() end
                world:ShowMsgBox(note,"人物复制")
            end},{"返回上级",backToList}})
        end,function() transfers(s) end)
    end
    rows[#rows+1]={"复制人物到设备槽",function() selectNpc(true) end}
    rows[#rows+1]={"在当前地图克隆人物",function() selectNpc(false) end}
    if ok and p then
        rows[#rows+1]={"导入「"..p.name.."」到当前地图",function()
            local function paste(k)
                local obj=extras:Paste(s.map,k)
                world:ShowMsgBox("已生成："..obj:GetName(),"人物导入")
            end
            local choices={{"在出生点附近生成",function()
                paste(assert(nearby(s.map,num(s.map.BornCenter)),"出生点附近没有合适地格。"))
            end},{"在地图上点选落点",function()
                local fired=false
                local req={Self=extras,KC="Walkable|InLight",HeadMsg="点选新人物的落点，返回取消。"}
                req.Check=function(_,m,k) return active==s and m==s.map and m==mapNow() and tile(m,num(k)) end
                req.Apply=function(_,m,k)
                    if fired or not req.Check(nil,m,k) then return end
                    fired=true
                    local placed,why=pcall(paste,num(k))
                    if not placed then world:ShowMsgBox(clean(why),"人物导入") end
                end
                world:EnterUILuaMode("TableCtrl",req)
            end},{"返回上级",function() transfers(s) end}}
            choose(s,"选择「"..p.name.."」的落点（保留原阵营）",choices)
        end}
    end
    if pending and pending.map==s.map then rows[#rows+1]={"恢复新人物阵营",function()
        if not pending.object or not pending.object.IsValid then pending=nil;error("新人物已离开。") end
        applyCamp(s.map,pending.object,pending.camp);pending=nil;transfers(s)
    end} end
    rows[#rows+1]={"返回上级",function() home(s) end}
    choose(s,"人物复制与克隆  ·  设备槽："..text.."\n迁移普通人物和已打包的装备。背包散物、任务、师徒亲友及床位留在原档。",rows)
end
awards=function(s,note)
    local rows=extras:Achievements(s.map)
    local count=0
    for _,r in ipairs(rows) do if r.unlocked then count=count+1 end;r.label=(r.unlocked and "✓ " or "")..r.name.."  #"..r.id end
    local function ask(id,name,back)
        choose(s,"解锁"..name.."？游戏会保存成就，并可向已连接平台同步。",{{"确认解锁",function()
            awards(s,extras:Unlock(s.map,id))
        end},{"返回上级",back}})
    end
    choose(s,"成就 "..count.."/"..#rows..(note and "\n"..note or ""),{
        {"查看或解锁单项",function() browse(s,"成就列表",rows,function(r,backToList)
            if r.unlocked then awards(s,"「"..r.name.."」已解锁。") else ask(r.id,"「"..r.name.."」",backToList) end
        end,function() awards(s) end) end},
        {"解锁全部未完成成就",function() ask(nil,"全部未完成成就",function() awards(s) end) end},{"返回上级",function() home(s) end}
    })
end
home=function(s)
    choose(s,"人物模板与成就",{{"人物跨档复制与克隆",function() transfers(s) end},
        {"成就管理",function() awards(s) end},{"返回上级",function()
            active=nil;GameMain:GetMod("ACSCheatMenu"):Resume(s.anchor)
        end}})
end
function extras:Open(anchor)
    local map=mapNow()
    if not map then world:ShowMsgBox("请先载入游戏。","修改器");return end
    active={map=map,anchor=anchor,generation=0}
    home(active)
end
function extras:OnLoad() active,pending,failedMap=nil,nil,nil end
function extras:OnLeave() self:OnLoad() end
