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
    local previous=prefs.GetString(pendingKey,"")
    local function write(data)
        if data=="" then prefs.DeleteKey(pendingKey) else prefs.SetString(pendingKey,data) end
        prefs.Save()
        assert(prefs.GetString(pendingKey,"")==data,"无法保存地图预约")
    end
    local ok,why=pcall(write,value)
    if not ok then
        if not pcall(write,previous) then error("无法写入地图预约，请检查游戏可用空间") end
        error(why)
    end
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
local function clonePack(source)
    -- The iOS bridge exposes the instance, but not the nested type's Lua constructor.
    local typ=source:GetType()
    local made,copy=pcall(function() return CS.System.Activator.CreateInstance(typ) end)
    if made and copy then
        source:CopyTo(copy)
        return copy
    end
    local json=CS.Newtonsoft.Json.JsonConvert
    return assert(json.DeserializeObject(json.SerializeObject(source,CS.GameWatch.JsonSetting),typ,CS.GameWatch.JsonSetting),
        "无法复制当前开局设置")
end

local function share(record)
    local pack=CS.XiaWorld.GameEventMgr.Instance:GetDifPack()
    assert(pack and record.level and pack.LabelSelect,"此存档没有完整的开局配置")
    local copy=clonePack(pack)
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

local function transfer()
    local layout=GameMain:GetMod("ACSLayoutTransfer",true)
    assert(layout and type(layout.Restore)=="function","请确认门派工具主包已完整更新")
    return layout
end

-- Keep the short launch header in the preference so script enumeration order
-- at startup cannot prevent choosing the right dimensions before map generation.
local function reservation(raw)
    if raw:sub(1,4)~="L27:" then return raw end
    local n,start=raw:match("^L27:(%d+)()")
    n=tonumber(n)
    assert(n and raw:sub(start,start)==":" and #raw>start+n,"地图预约格式不完整")
    return raw:sub(start+1,start+n),raw:sub(start+n+1)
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
    local header,marker=reservation(raw)
    local r=decode(header)
    local original=w.DifPack
    local pack,patch,oldPackSeed,oldPackLevel
    if marker then
        local sizes=e.GameDefine.MAPSIZES
        assert(r.level<numeric(sizes.Length),"本版本无法生成原图尺寸")
        pack=original
        oldPackSeed,oldPackLevel=pack.Seed,numeric(pack:GetLabelSelect("MapSize"))
    else
        pack=clonePack(original)
        local changed=replaceEnvironment(pack,r)
        patch=changed and runtimePatch(e,original,pack)
    end
    local oldSeed,oldSize,oldHash=w.Seed,w.SizeLevel,game.Seed
    local ok,err=pcall(function()
        if marker then
            pack:SetLabelSelect("MapSize",r.level)
            pack.Seed=r.seed
            assert(pack.Seed==r.seed and numeric(pack:GetLabelSelect("MapSize"))==r.level,"开局未接受原图尺寸或种子")
        else
            w.DifPack=pack
        end
        w.Seed=r.seed
        w.SizeLevel=r.level
        local hashed,hash=pcall(function() return numeric(CS.System.StringComparer.Ordinal:GetHashCode(r.seed)) end)
        game.Seed=hashed and hash or r.hash
        if patch then patch(true) end
        if not marker then store("") end
    end)
    if not ok then
        w.DifPack=original
        if marker then
            pack.Seed=oldPackSeed
            pack:SetLabelSelect("MapSize",oldPackLevel)
        end
        w.Seed=oldSeed
        w.SizeLevel=oldSize
        game.Seed=oldHash
        if patch then patch(false) end
        if prefs.GetString(pendingKey,"")=="" then pcall(store,raw) end
        error(err)
    end
    if marker then
        replay.pendingLayout={raw=raw,marker=marker,header=header,record=r,watch=w,game=game}
    else
        replay.pendingResult=r
    end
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
    local options={"下次新游戏复用当前布局和物资","只复制原生开局分享码","下次只按原种子重新生成"}
    local has,pending=pcall(function() return prefs.GetString(pendingKey,"") end)
    if has and pending~="" then options[#options+1]="取消已预约的同图新开" end
    local function choose(index)
        if index==3 then
            local cleared=pcall(store,"")
            world:ShowMsgBox(cleared and "已取消下次同图新开。" or "此版本未能取消地图预约。",title)
        elseif index==1 then
            world:ShowMsgBox(details.."\n\n"..shareHint(r),title)
        elseif index==0 or index==2 then
            local armed,why=pcall(function()
                local header=encode(r)
                local nextValue,detail=header,nil
                if index==0 then
                    local _,previous=reservation(has and pending or "")
                    local map=CS.XiaWorld.World.Instance.map
                    local layout=transfer()
                    local marker
                    marker,detail=layout:Save(map,header,previous)
                    assert(layout:IsLayout(marker),"布局快照未能保存")
                    nextValue="L27:"..#header..":"..header..marker
                end
                store(nextValue)
                return detail
            end)
            local mode=index==0 and "新开局会复用此刻的地形、建筑、物资和作物。" or "新开局将按原种子和环境生成初始地图。"
            world:ShowMsgBox(armed and ("已预约。"..mode..(why and ("\n已从原图读取："..why.."\n") or "").."回主菜单点「新游戏」，按平常方式选人。进入地图后另存新档。")
                or ("地图预约未成功："..tostring(why)),title)
        end
    end
    local shown=pcall(function()
        world:ShowSelectBox(title.." · "..details,options,1,1,function(indices)
            if indices and numeric(indices.Count)>0 then choose(numeric(indices[0])) end
        end)
    end)
    if not shown then world:ShowMsgBox("无法打开地图预约选项，请重新打开连接器。",title) end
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
        world:ShowMsgBox("开局地图参数未能应用，预约已保留。"..self.prepareError,title)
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

-- Use a system pause so a manually paused game stays paused on exit.
-- No native dialogue is opened while another mod or the game is loading.
local function release(job)
    if job.pane then pcall(function() job.pane:Dispose() end) end
    if job.clock then pcall(function() job.clock:Play(0,true) end) end
end
local function openProgress(job)
    local gui=CS.FairyGUI
    local root=gui.GRoot.inst
    local pane=gui.GComponent()
    job.pane=pane
    pane.name,pane.opaque,pane.sortingOrder="ACSLayoutProgress",true,10000
    pane:SetSize(root.width,root.height)
    local label=gui.GTextField()
    pane:AddChild(label)
    label.autoSize,label.singleLine=gui.AutoSizeType.Shrink,true
    label.align,label.verticalAlign=gui.AlignType.Center,gui.VertAlignType.Middle
    label:SetSize(root.width*0.9,54)
    label:SetXY(root.width*0.05,root.height*0.12)
    local format=label.textFormat
    format.size,format.bold,format.color=26,true,CS.UnityEngine.Color.white
    label.textFormat=format
    label.stroke,label.strokeColor=2,CS.UnityEngine.Color.black
    job.label=label
    root:AddChild(pane)
    local clock=CS.XiaWorld.MainManager.Instance
    clock:Pause(true)
    job.clock=clock
end
local function finish(self,ok,detail)
    local job=self.layoutJob
    self.layoutJob=nil
    release(job)
    if not ok then
        world:ShowMsgBox("同图新开未完成，已保留预约。"..tostring(detail),title)
        return
    end
    local cleared=pcall(store,"")
    world:ShowMsgBox("已还原并核对："..detail.."\n地形、区域和作物已按原图还原。门派与弟子沿用本次新开局，请另存为新档。"
        ..(cleared and "" or " 预约标记未能清除，请在地图工具中手动取消。"),title)
end
local function cancelJob(self)
    local job=self.layoutJob
    if not job then return end
    self.layoutJob=nil
    -- Resume a suspended read-only phase just to unwind the busy guard.
    if job.thread then coroutine.resume(job.thread,false) end
    release(job)
end
local function advance(self)
    local job=self.layoutJob
    local ok,detail=coroutine.resume(job.thread,true)
    if self.layoutJob==job and (not ok or coroutine.status(job.thread)=="dead") then finish(self,ok,detail) end
end

local function sameLaunch(job,w,game)
    return w==job.watch and game==job.game and not (w.LoadFile and w.LoadFile~="")
        and not (w.ReplayFile and w.ReplayFile~="") and not (game.ReplayFile and game.ReplayFile~="")
        and not w.ChangePack and not w.NewbeeMode and not (w.LoadTeachKey and w.LoadTeachKey~="")
end

-- The character picker may already have called OnEnter. Rebuild the layout
-- once the new main map and its chosen starting party are actually present.
local function restoreWhenReady(self)
    local nextGame=self.pendingLayout
    if not nextGame then return end
    local e,w,game=CS.XiaWorld,CS.GameWatch.Instance,CS.GameMain.Instance
    if not sameLaunch(nextGame,w,game) then
        self.pendingLayout=nil
        return
    end
    local current=e.World.Instance
    local map=current and current.map
    if not map or not map.Things or w.TrueQuit or GameMain:IsLoading() then return end
    local party=map.Things:GetPlayerActiveNpcs(e.g_emNpcRaceType.Wisdom)
    if not party or numeric(party.Count)<1 then return end
    self.pendingLayout=nil
    local job={map=map,watch=w,game=game}
    self.layoutJob=job
    local function validate()
        assert(CS.UnityEngine.PlayerPrefs.GetString(pendingKey,"")==nextGame.raw,"地图预约已经改变")
        local r=nextGame.record
        assert(map.Seed==r.seed and mapLevel(numeric(map.Size))==r.level,"新图的种子或尺寸与预约不符")
    end
    local function progress(text)
        job.label.text=title.."  "..text
        assert(coroutine.yield(),"已取消地图还原")
        validate()
    end
    local function restore()
        validate()
        local layout=transfer()
        local restored,counts=layout:Restore(map,nextGame.marker,nextGame.header,job.thread and progress)
        assert(restored and counts,"地图建筑和物资的还原结果未核实")
        return counts
    end
    if coroutine and coroutine.create and _VERSION~="Lua 5.1" and pcall(openProgress,job) then
        job.thread=coroutine.create(restore)
        advance(self)
    else
        -- Older clients without the UI bridge still run the same checks.
        finish(self,pcall(restore))
    end
end

function replay:OnStep() if self.pendingLayout then restoreWhenReady(self) end end
function replay:OnRender()
    local job=self.layoutJob
    if job then
        local current=CS.XiaWorld.World.Instance
        local w=CS.GameWatch.Instance
        if not sameLaunch(job,w,CS.GameMain.Instance) or not current or current.map~=job.map
            or w.TrueQuit or GameMain:IsLoading() then
            cancelJob(self)
        else advance(self) end
    elseif self.pendingLayout then restoreWhenReady(self) end
end

function replay:OnLeave()
    self.pendingLayout=nil
    cancelJob(self)
    GameMain:GetMod("_Event"):UnRegisterEvent(g_emEvent.SelectNpc, self)
end
