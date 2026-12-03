local pack=GameMain:GetMod("ACSModifierPack")
-- Preserve scalar spelling and object order. The game's converter needs _tn
-- before data and _dn before _hd. Only inspect known levels of native JSON.
local function read(raw,object)
    local open,close=object and "{" or "[",object and "}" or "]"
    assert(type(raw)=="string" and raw:sub(1,1)==open and raw:sub(-1)==close,"人物模板结构不兼容。")
    local fields,order,pos={}, {},2
    local function space() pos=raw:find("%S",pos) or #raw+1 end
    space()
    while pos<#raw do
        local key
        if object then
            local i,j,k=raw:find('"([^"\\]*)"%s*:%s*',pos)
            assert(i==pos and fields[k]==nil,"人物模板字段不完整。")
            key=k;order[#order+1]=key;pos=j+1
        else key=#fields+1 end
        local start,depth,quoted=pos,0,false
        while pos<=#raw do
            local c=raw:sub(pos,pos)
            if quoted then
                if c=="\\" then pos=pos+1 elseif c=='"' then quoted=false end
            elseif c=='"' then quoted=true
            elseif c=="{" or c=="[" then depth=depth+1
            elseif c=="}" or c=="]" then if depth==0 then break end;depth=depth-1
            elseif c=="," and depth==0 then break end
            pos=pos+1
        end
        local v=raw:sub(start,pos-1):match("^%s*(.-)%s*$")
        assert(v~="" and not quoted and depth==0,"人物模板的数值不完整。")
        fields[key]=v
        if pos==#raw then break end
        assert(raw:sub(pos,pos)==",","人物模板格式错误。");pos=pos+1;space()
    end
    return fields,order
end
local function edit(raw,fn)
    local f,order=read(raw,true)
    fn(f)
    local out={}
    for _,k in ipairs(order) do if f[k] then out[#out+1]='"'..k..'":'..f[k] end end
    return "{"..table.concat(out,",").."}"
end
local function child(f,k,fn)
    if f[k] and f[k]~="null" then f[k]=edit(f[k],fn) end
end
local function drop(f,keys) for k in keys:gmatch("%S+") do f[k]=nil end end
local function keep(f,keys)
    local allowed={}
    for k in keys:gmatch("%S+") do allowed[k]=true end
    for k in pairs(f) do if not allowed[k] then f[k]=nil end end
end
local function stripPlacement(h,isNpc)
    local ns=read(h.Ns,false)
    assert(#ns==10 and ns[4]==(isNpc and "1" or "2"),"人物或装备存档类型不兼容。")
    ns[3],ns[6],ns[8],ns[10]="0","0","0","0"
    h.Ns="["..table.concat(ns,",").."]"
    drop(h,"AtRoomID lua slTree")
end
local function sanitizeItem(raw,ids)
    return edit(raw,function(it)
        assert(it._tn=='"XiaWorld.ItemThing"' and it._dn=='"SL_Thing"',"装备模板类型不兼容。")
        assert(not it["pAnimal|F"] or it["pAnimal|F"]=="null","请卸下装有动物的物品再复制人物。")
        assert(not it["PackBuilding|P"] or it["PackBuilding|P"]=="0","请放下已打包的建筑再复制人物。")
        drop(it,"Lock|P CMDLock|P InWhoseHand|P InWhoseBag|P EquipByWho|P RentFrom|F TaskFlag|F StoryCMD|F")
        child(it,"Fabao|P",function(f) if f.FightIDs then f.FightIDs="[]" end end)
        it._hd=edit(it._hd,function(h)
            local ns=read(h.Ns,false)
            assert(ns[1] and ns[1]:match("^%d+$") and ns[1]~="0" and not ids[ns[1]],"装备编号缺失或重复。")
            ids[ns[1]]=true
            stripPlacement(h,false)
        end)
    end)
end
local function clearBag(n)
    child(n,"Bag|P",function(b)
        if b["m_lisGetingList|F"] then b["m_lisGetingList|F"]="[]" end
        child(b,"_hd",function(h) if h.Items then h.Items="[]" end end)
    end)
end
function pack:Prepare(raw)
    local safe=edit(raw,function(root)
        local ids={}
        local items=read(root.Items or "[]",false)
        for i,item in ipairs(items) do items[i]=sanitizeItem(item,ids) end
        if root.Items then root.Items="["..table.concat(items,",").."]" end
        if root.Modifiers then
            local states=read(root.Modifiers,false)
            for i,state in ipairs(states) do states[i]=edit(state,function(m)
                if m["EnterNpcList|F"] then m["EnterNpcList|F"]="[]" end
                child(m,"_hd",function(h)
                    assert(not h.LuaSave or h.LuaSave=="null" or h.LuaSave=='""' or h.LuaSave=='"{}"',
                        "人物状态带有专用模组存档，无法核对其中的旧人物编号。")
                    -- MakeNpc allocates new modifier IDs and attaches them to
                    -- the clone's PropertyMgr; the source owner is obsolete.
                    h.OwnerID=nil
                end)
            end) end
            root.Modifiers="["..table.concat(states,",").."]"
        end
        assert(not root.jgThing or root.jgThing=="null","精怪本体需要原地图物件，暂不支持跨档复制。")
        root.npc=edit(root.npc,function(n)
            assert(n._tn=='"XiaWorld.Npc"' and n._dn=='"SL_Thing"',"仅支持游戏原生人物模板。")
            clearBag(n)
            drop(n,[[Lock|P CMDLock|P BornGrid|P FollowID|F ParentID|F SplitFromID|F SplitChildID|F BodyBuildingID|F
                SchoolID|F TangMaster|F TangMasterData|F MasterData|F GuardAreaId|F EnemyTarget|F KillNpc|F
                LastBeHit|F FightTarget|F SpecialFlag|F ComeNpc|F BodyPuppet|F BodyZombie|F
                m_nWorkSpaceIndex|F IsMoving|P LastMovedGridK|F MemeriesList|F BrAnimalData|F EliteEnemyData|F]])
            assert(not n["ThingToHuman|F"] or n["ThingToHuman|F"]=="null","精怪人物暂不支持跨档复制。")
            child(n,"JobEngine|F",function(j) keep(j,"BehaviouSetting BehaviouBan") end)
            child(n,"FightBody|P",function(b)
                drop(b,"FightStartKey|F LastHit|F")
                if b["FabaoIDs|F"] then b["FabaoIDs|F"]="[]" end
                child(b,"_hd",function(h) keep(h,"") end)
            end)
            n._hd=edit(n._hd,function(h)
                stripPlacement(h,true)
                h.Npc=edit(h.Npc,function(nh)
                    drop(nh,"ItemInHand NpcInHand Bed Practice InBuilding")
                    child(nh,"Equip",function(eq)
                        drop(eq,"Normal FishStick FuActiveList HelianEsoterica EquptDatas")
                        child(eq,"Equips",function(e) for slot,id in pairs(e) do if not ids[id] then e[slot]=nil end end end)
                    end)
                end)
            end)
            child(n,"PropertyMgr|P",function(prop)
                child(prop,"Practice|P",function(pr)
                    -- God cities and body cultivation can refer to map entities
                    -- outside the RPG pack, e.g. captured artifacts and disciples.
                    for _,k in ipairs({"GodPracticeData","BodyPracticeData"}) do
                        assert(not pr[k] or pr[k]=="null","体修或神修的专属存档尚不能完整迁移。")
                    end
                    drop(pr,"MasterID MasterRank MasterFlag ShieldID JieCloudID")
                end)
                child(prop,"_hd",function(h)
                    if h.RelationData then h.RelationData="{}" end
                    if h.MoodData then h.MoodData=edit(h.MoodData,function(m) drop(m,"Moods MID") end) end
                end)
            end)
        end)
    end)
    return safe
end
