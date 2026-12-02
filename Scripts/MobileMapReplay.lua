local replay = GameMain:GetMod("ACSMapReplay")
local title = "同图新开"
local shortcut = "ACSMapReplayShow"

-- IDs from the mobile game's Settings/World/Immortal/Constraint/Env.xml.
-- Prefer the live selector so a mod adding a terrain can supply its own name.
local groups = {
    {key="DEnv", label="地图类型", options={{"NoDEnv","平原"},{"Valley","峡谷"},{"Forest","森林"},{"Wet","湿地"},{"Battle","古代战场"},{"Desert","沙漠"},{"HighLand","高原"}}},
    {key="DMemento", label="地图奇观", options={{"NoDMemonto","无"},{"HotPot","地肺之口"},{"ColdHole","玄冰丹炉"},{"OuterWorld","异界裂缝"},{"LingShu","蕴灵树"},{"YinYang","阴阳奇石"},{"DiMu","地母石碑"}}},
    {key="DAnimal", label="初始灵兽", options={{"NoDAnimal","无"},{"Fei","蜚"},{"Lushu","鹿蜀"}}}
}

local function numeric(value)
    if type(value) == "number" then return value end
    if value ~= nil then return Lib.ToNumber(value) end
end

local pendingKey = "ACSCommunityIOS.MapReplay.next.1"

local function mapLevel(size)
    local sizes = CS.XiaWorld.GameDefine.MAPSIZES
    for i=0,numeric(sizes.Length)-1 do
        if numeric(sizes[i])==size then return i end
    end
end

local function choices(group)
    local definitions = CS.XiaWorld.DifficultyMgr.IConstraints
    local selector = definitions and definitions:GetDef(group.key)
    if selector and selector.Selector and numeric(selector.Selector.Count)>0 then
        local result = {}
        for i=0,numeric(selector.Selector.Count)-1 do
            local id=selector.Selector[i]
            local option=definitions:GetDef(id)
            result[#result+1]={id,option and option.DisplayName or id}
        end
        return result
    end
    return group.options
end

local function selection(group)
    for _,option in ipairs(choices(group)) do
        if CS.XiaWorld.DifficultyMgr.IsConstraintActive(option[1]) then return option[1],option[2] end
    end
    -- Older vanilla saves can have no constraint in a selector.
    return "",group.options[1][2].."（默认）"
end

local function readMap()
    local engine = CS.XiaWorld
    local current = engine.World.Instance
    local map = current and current.map
    if not map then return nil,"请先载入要复用的存档，回到门派地图。" end
    local mode = current.GameMode
    if mode~=engine.g_emGameMode.Normal and mode~=engine.g_emGameMode.HardCore then
        if mode==engine.g_emGameMode.RPG or mode==engine.g_emGameMode.EditorRPG then
            local ok,name=pcall(function() return CS.GameWatch.Instance.RPGPack.Map end)
            if not ok or not name or name=="" then
                ok,name=pcall(function() return engine.RPGMapMgr.Instance.MapName end)
            end
            return nil,ok and name and name~="" and "请在新游戏中重新选择原场景模板「"..name.."」。" or "请在新游戏中重新选择原模板。"
        end
        return nil,"请回到常规开局的门派主地图。"
    end
    if current.NewBee then return nil,"这是新手教学地图。请在主菜单重开同一教学关卡。" end
    local seed,size=map.Seed,numeric(map.Size)
    if type(seed)~="string" or seed=="" or not size or size<=0 then return nil,"这张地图没有记录可复用的种子或尺寸。" end
    -- MakeMap and World.AfterLoad both assign GlobleSeed = map.Seed.GetHashCode().
    -- Prefer the runtime's actual ordinal string hash even when a mod changed GlobleSeed.
    local hashed,hash=pcall(function() return numeric(CS.System.StringComparer.Ordinal:GetHashCode(seed)) end)
    local record={seed=seed,size=size,level=mapLevel(size),hash=hashed and hash or numeric(current.GlobleSeed),ids={}}
    local lines={"主地图种子　"..seed,"地图尺寸　"..size.." × "..size}
    for i,group in ipairs(groups) do
        local id,name=selection(group)
        record.ids[i]=id
        lines[#lines+1]=group.label.."　"..name
    end
    return record,table.concat(lines,"\n")
end

-- One preference for the entire reservation. The last field is the original,
-- unrestricted Unicode seed (it may itself contain newlines).
local function encode(r)
    assert(r.level and r.hash,"无法读取原地图尺寸档位或随机数种子")
    for _,id in ipairs(r.ids) do assert(not id:find("[\r\n]"),"地图环境标识含换行") end
    return table.concat({r.level,r.hash,r.ids[1],r.ids[2],r.ids[3],r.seed},"\n")
end

local function decode(s)
    local level,hash,a,b,c,seed=s:match("^(%d+)\n(%-?%d+)\n([^\n]*)\n([^\n]*)\n([^\n]*)\n(.+)$")
    assert(seed and seed~="","待使用的地图设置已损坏")
    return {level=tonumber(level),hash=tonumber(hash),ids={a,b,c},seed=seed}
end

local function store(value)
    local prefs=CS.UnityEngine.PlayerPrefs
    if value=="" then prefs.DeleteKey(pendingKey) else prefs.SetString(pendingKey,value) end
    prefs.Save()
    assert(prefs.GetString(pendingKey,"")==value,"无法保存地图预约")
end

local function replaceEnvironment(pack,r)
    local sizes=CS.XiaWorld.GameDefine.MAPSIZES
    assert(r.level>=0 and r.level<numeric(sizes.Length),"本版本不支持原地图尺寸")
    local changed=false
    for i,group in ipairs(groups) do
        local found=r.ids[i]==""
        for _,option in ipairs(choices(group)) do
            local id=option[1]
            local want=id==r.ids[i]
            if want then found=true end
            if want~=pack:CheckConstraint(id) then
                if want then pack:AddConstraint(id) else pack:RemoveConstraint(id) end
                changed=true
            end
        end
        assert(found,"当前模组缺少原地图环境 "..r.ids[i])
    end
    pack:SetLabelSelect("MapSize",r.level)
    pack.Seed=r.seed
    return changed
end

-- Same copy, serializer and codec used by Wnd_GameDIY's native 分享码.
-- A DifficultyPack contains map/difficulty settings only, never a world save.
local function share(record)
    local pack=CS.XiaWorld.GameEventMgr.Instance:GetDifPack()
    assert(pack and record.level and pack.LabelSelect,"此存档没有完整的开局配置")
    local copy=CS.XiaWorld.DifficultyMgr.DifficultyPack()
    pack:CopyTo(copy)
    replaceEnvironment(copy,record)
    local json=CS.Newtonsoft.Json.JsonConvert.SerializeObject(copy,CS.GameWatch.JsonSetting)
    local aes=CS.Assets.USecurity.AES
    local code=aes.Encrypt(json,"bh89757")
    assert(type(code)=="string" and code~="" and aes.Decrypt2Str(code,"bh89757")==json,"无法生成原生开局分享码")
    local gui=CS.UnityEngine.GUIUtility
    gui.systemCopyBuffer=code
    assert(gui.systemCopyBuffer==code,"剪贴板未写入")
end

local function shareHint(record)
    local ok=pcall(share,record)
    if ok then
        return "原生开局分享码已复制。手动使用时，回主菜单点「新游戏」，选择与原档相同的经典或天道异变模式，在难度设置的「分享码」入口粘贴并确认。"
    end
    local copied=pcall(function()
        local gui=CS.UnityEngine.GUIUtility
        gui.systemCopyBuffer=record.seed
        assert(gui.systemCopyBuffer==record.seed)
    end)
    return "此版本无法复制完整分享码。"..(copied and "已复制地图种子。" or "请记下地图种子。").."手动时请在新游戏的「地图环境」填入种子，并选择上列尺寸和环境。"
end

-- Keep RuntimeVar and any existing collections alive. Mod scripts may already
-- hold these objects. The native constraint builder is used only to calculate
-- two reference snapshots; its public overload restores the live object.
local function runtimePatch(e,before,after)
    local manager=e.DifficultyMgr.Instance
    local live=e.RuntimeVar.Var
    local cs=CS.System
    local privateInstance=cs.Reflection.BindingFlags.__CastFrom(38) -- DeclaredOnly|Instance|NonPublic
    local publicInstance=cs.Reflection.BindingFlags.__CastFrom(20)
    local typ=manager:GetType()
    local build=assert(typ:GetMethod("SetRuntimeVar",privateInstance),"无法读取原生环境构建方法")
    local parse=assert(typ:GetMethod("ParseDriverImmortalConstraints",privateInstance),"无法读取原生环境选择方法")
    local args=cs.Array.CreateInstance(typeof(cs.Object),1)
    local function invoke(method,set)
        args[0]=set
        method:Invoke(manager,args)
    end
    -- Check the public restoring overload before invoking either private builder.
    manager:SetRuntimeVar(live)
    assert(e.RuntimeVar.Var==live,"无法保留当前地图环境")
    local ok,base,target=pcall(function()
        invoke(build,before.Constraints)
        local baseline=e.RuntimeVar.Var
        invoke(build,after.Constraints)
        return baseline,e.RuntimeVar.Var
    end)
    manager:SetRuntimeVar(live)
    assert(ok,base)
    local function same(a,b)
        if a==b then return true end
        if a==nil or b==nil then return false end
        local json=CS.Newtonsoft.Json.JsonConvert
        return json.SerializeObject(a,CS.GameWatch.JsonSetting)==json.SerializeObject(b,CS.GameWatch.JsonSetting)
    end
    local function entries(value,kind)
        local items={}
        local count=numeric(value.Count)
        if kind=="List`1" then
            for i=0,count-1 do items[#items+1]=value[i] end
        else
            local it=value:GetEnumerator()
            for i=1,count do
                assert(it:MoveNext(),"无法枚举地图环境集合")
                local entry=it.Current
                items[i]=kind=="Dictionary`2" and {entry.Key,entry.Value} or entry
            end
            assert(not it:MoveNext(),"环境集合发生变化")
        end
        return items
    end
    local fields=live:GetType():GetFields(publicInstance)
    local changes={}
    for i=0,numeric(fields.Length)-1 do
        local f=fields[i]
        local name=f.Name
        local old,new=base[name],target[name]
        if not same(old,new) then
            assert(same(live[name],old),"其他模组已调整地图环境字段 "..name)
            local kind=f.FieldType.Name
            local change={name=name,kind=kind,old=live[name],new=new}
            if old~=nil and new~=nil and not f.FieldType.IsValueType and kind~="String" then
                assert(kind=="List`1" or kind=="Dictionary`2" or kind=="HashSet`1","无法保留地图环境对象 "..name)
                change.oldEntries=entries(change.old,kind)
                change.newEntries=entries(new,kind)
            end
            changes[#changes+1]=change
        end
    end
    local function write(c,forward)
        if not c.oldEntries then
            if forward then live[c.name]=c.new else live[c.name]=c.old end
        else
            local dest=live[c.name]
            dest:Clear()
            for _,entry in ipairs(forward and c.newEntries or c.oldEntries) do
                if c.kind=="Dictionary`2" then dest:Add(entry[1],entry[2]) else dest:Add(entry) end
            end
        end
    end
    return function(forward)
        for _,c in ipairs(changes) do
            write(c,forward)
        end
        invoke(parse,forward and after.Constraints or before.Constraints)
    end
end

local function applyPending()
    local prefs=CS.UnityEngine.PlayerPrefs
    local raw=prefs.GetString(pendingKey,"")
    if raw=="" then return end
    local e,w,game=CS.XiaWorld,CS.GameWatch.Instance,CS.GameMain.Instance
    -- All of these come from the ordinary main-menu NewGame entry. Existing
    -- saves, editor/teaching, replays, map changes and live script reloads skip it.
    if not game or not w or not w.NormalBegin or w.NewbeeMode or not w.DifPack
        or w.DriverName~="Template" or (w.Mode~=e.g_emGameMode.Normal and w.Mode~=e.g_emGameMode.HardCore)
        or (w.LoadFile and w.LoadFile~="") or (w.ReplayFile and w.ReplayFile~="")
        or (game.ReplayFile and game.ReplayFile~="") or (w.LoadTeachKey and w.LoadTeachKey~="")
        or w.ChangePack or (e.World.Instance and e.World.Instance.map) then return end
    local r=decode(raw)
    local original=w.DifPack
    local pack=e.DifficultyMgr.DifficultyPack()
    original:CopyTo(pack)
    local changed=replaceEnvironment(pack,r)
    local patch=changed and runtimePatch(e,original,pack)
    local oldSeed,oldSize,oldHash=w.Seed,w.SizeLevel,game.Seed
    local ok,err=pcall(function()
        w.DifPack=pack
        w.Seed=r.seed
        w.SizeLevel=r.level
        local hashed,hash=pcall(function() return numeric(CS.System.StringComparer.Ordinal:GetHashCode(r.seed)) end)
        game.Seed=hashed and hash or r.hash
        if patch then patch(true) end
        store("")
    end)
    if not ok then
        w.DifPack=original
        w.Seed=oldSeed
        w.SizeLevel=oldSize
        game.Seed=oldHash
        if patch then patch(false) end
        if prefs.GetString(pendingKey,"")=="" then pcall(store,raw) end
        error(err)
    end
    replay.pendingResult=r
end

-- At file load; OnBeforeInit happens after all game managers have initialized.
local applied,applyError=pcall(function()
    local prefs=CS.UnityEngine.PlayerPrefs
    if prefs and prefs.HasKey(pendingKey) then applyPending() end
end)
if not applied then replay.prepareError=tostring(applyError) end

function replay:Show()
    local ok,r,details=pcall(readMap)
    if not ok or not r then
        world:ShowMsgBox(ok and details or "此版本无法读取主地图参数："..tostring(r),title)
        return
    end
    local prefs=CS.UnityEngine.PlayerPrefs
    local options={"下次新游戏复用这张地图","只复制原生开局分享码"}
    local has,pending=pcall(function() return prefs.GetString(pendingKey,"") end)
    if has and pending~="" then options[#options+1]="取消已预约的同图新开" end
    local function choose(index)
        if index==2 then
            local cleared=pcall(store,"")
            world:ShowMsgBox(cleared and "已取消下次同图新开。" or "此版本未能取消地图预约。",title)
        elseif index==0 or index==1 then
            local hint=shareHint(r)
            if index==0 then
                local armed,why=pcall(function() store(encode(r)) end)
                if armed then
                    hint="已预约。保存当前进度后回主菜单，点「新游戏」并正常选人。下一次常规新开局会自动使用这张地图。进入后另存新档。\n\n"..hint
                else
                    hint="自动预约未成功："..tostring(why).."\n"..hint
                end
            end
            world:ShowMsgBox(details.."\n\n"..hint,title)
        end
    end
    local shown=pcall(function()
        world:ShowSelectBox(title.." · "..details,options,1,1,function(indices)
            if indices and numeric(indices.Count)>0 then choose(numeric(indices[0])) end
        end)
    end)
    if not shown then choose(0) end
end

-- Older releases attached this action to characters. Remove it when an old
-- character is selected, including characters restored from a previous save.
local function clearLegacyButton(_, npc)
    if npc and npc.IsValid then npc:RemoveBtnData(title) end
end

function replay:OnSetHotKey()
    return {{ID=shortcut, Name=title, Type="Mod", InitialKey1="", InitialKey2="", IgnoreCombinationkeys=""}}
end

function replay:OnHotKey(id, state)
    if id == shortcut and state == "down" then self:Show() end
end

function replay:OnEnter()
    if self.prepareError then
        world:ShowMsgBox("自动复用失败："..self.prepareError.."。可从原档复制开局分享码，在新游戏的分享码入口载入。",title)
        self.prepareError=nil
    elseif self.pendingResult then
        local expected=self.pendingResult
        self.pendingResult=nil
        local verified,record=pcall(readMap)
        local match=verified and record and record.seed==expected.seed and record.level==expected.level
        for i=1,#groups do
            if match and record.ids[i]~=expected.ids[i] then match=false end
        end
        world:ShowMsgBox(match and "已按原种子、尺寸和环境生成新地图。请使用新的存档名保存。"
            or "已提交地图参数，但新地图未通过核对。请从原档复制开局分享码，再从新游戏载入。",title)
    end
    GameMain:GetMod("_Event"):RegisterEvent(g_emEvent.SelectNpc, clearLegacyButton, self)
    local menu = GameMain:GetMod("Jai_HotkeyAdapter", true)
    if menu and type(menu.register) == "function" then
        menu:register("地图工具", title, function()
            local windows = GameMain:GetMod("Windows", true)
            local picker = windows and windows:GetWindow("ModListWindow")
            if picker and picker.window and picker.window.isShowing then picker:Hide() end
            self:Show()
        end)
    end
end

function replay:OnLeave()
    GameMain:GetMod("_Event"):UnRegisterEvent(g_emEvent.SelectNpc, self)
end
