local painter = GameMain:GetMod("ACSGreatPainter")
local prefix = "ACS.GreatPainter."
local active, map, epoch, nextPoll = false, nil, 0, nil
local initialized, autoOpen
local locks, originalRates = {}, {}
local rates = {YouCui="SOULCRYSTALYOU_BASE", LingCui="SOULCRYSTALLING_BASE"}
local title = "超级符师"

local function prefs() return CS.UnityEngine.PlayerPrefs end

local function tell(text) world:ShowMsgBox(text,title) end

local function guard(callback)
    local token = epoch
    return function(...)
        if not active or token ~= epoch or not map or CS.XiaWorld.World.Instance.map ~= map then return end
        local ok, err = pcall(callback,...)
        if not ok then tell("操作未完成。\n"..tostring(err)) end
    end
end

local function choose(caption, labels, accept)
    world:ShowSelectBox(caption,labels,1,1,guard(function(indices)
        if indices and Lib.ToNumber(indices.Count)==1 then
            local index=Lib.ToNumber(indices[0])+1
            if labels[index] then accept(index) end
        end
    end))
end

function painter:Spells()
    local defs = CS.XiaWorld.PracticeMgr.Instance.m_mapSpellDefs
    local result = {}
    for id,def in pairs(defs) do
        if def and id ~= "Spell_SYSLOST" then
            result[#result+1] = {id=id,name=def.DisplayName or id}
        end
    end
    table.sort(result,function(a,b)
        if a.name == b.name then return a.id < b.id end
        return a.name < b.name
    end)
    return result
end

local propertyOffsets={{"AddV",false,false},{"AddP",false,true},
    {"BAddV",true,false},{"BAddP",true,true}}
local five={"神识","根骨","魅力","悟性","机缘"}
local skillNames={Barrier="护体",Fabao="御器",FightSkill="术法"}

local function valueText(value)
    return (string.format("%+.4f",value):gsub("0+$",""):gsub("%.$",""))
end

local function listCount(list)
    return list and Lib.ToNumber(list.Count) or 0
end

function painter:DescribeSpell(id,scale)
    if not id or id=="" or id=="Spell_SYSLOST" then return end
    local engine=CS.XiaWorld
    local def=engine.PracticeMgr.Instance:GetSpellDef(id)
    if not def or def.Name~=id then return end
    local details={name=def.DisplayName or id,description=def.Desc or "",effects={}}
    local properties=engine.PropertyMgr and engine.PropertyMgr.Instance
    local effects=details.effects
    local function add(label,value,suffix,percent)
        if value==nil then return end
        local amount=Lib.ToNumber(value)*scale
        if amount==0 or amount~=amount or math.abs(amount)==math.huge then return end
        effects[#effects+1]={label=label,value=valueText(percent and amount*100 or amount)..suffix}
    end
    for i=0,listCount(def.Effects)-1 do
        local effect=def.Effects[i]
        local key=effect.Name
        local property=properties and properties:GetDef(key)
        local label=property and property.DisplayName or key
        local format=property and property.DisplayValue or ""
        local isPercent=format:find("{0:[pP]")~=nil
        local unit=format:find("[temperature]",1,true) and " °C"
            or (format:match("^{0[^}]*}(.*)$") or "")
        for _,offset in ipairs(propertyOffsets) do
            local suffix=offset[3] and "%" or (isPercent and " 个百分点" or unit)
            add(label..(offset[2] and "（基础）" or ""),effect[offset[1]],
                suffix,offset[3] or isPercent)
        end
    end
    for i=0,listCount(def.SkillEffects)-1 do
        local effect=def.SkillEffects[i]
        local value=effect.Name
        local label=skillNames[tostring(value)]
        if not label and engine.GameDefine and engine.g_emGongKind then
            local ok,name=pcall(engine.GameDefine.GetSkillName,value,false,engine.g_emGongKind.Dao)
            if ok then label=name end
        end
        label=label or tostring(value)
        add(label.."等级",effect.Level," 级")
        add(label.."额外等级",effect.LevelOver," 级")
    end
    local index=0
    for part in ((def.BaseFive or "")..","):gmatch("([^,]*),") do
        index=index+1
        if five[index] then add(five[index],tonumber(part),"") end
    end
    return details
end

-- QuickP submits 95% of the saved score. -1 represents no native record.
local function readScore(data,id)
    if not data.FuSaves or not data.FuSaves:ContainsKey(id) then return -1 end
    return Lib.ToNumber(data:GetFuValue(id))
end

local function writeScore(data,id,value)
    if value < 0 then
        if data.FuSaves then data.FuSaves:Remove(id) end
    elseif data.FuSaves and data.FuSaves:ContainsKey(id) then
        -- SaveFuValue keeps only personal bests. The indexer also permits lowering a score.
        data.FuSaves[id]=value
    else
        data:SaveFuValue(id,value)
    end
    assert(math.abs(readScore(data,id)-value) < 0.00001, "游戏未采用符文设置 "..id)
    data.modifier=true
end

local function enforce(data,id)
    local value=locks[id]
    if value==nil then return end
    local desired=value/95
    local current=readScore(data,id)
    if math.abs(current-desired)>0.00001 then writeScore(data,id,desired) end
end

local function configure(spells,value)
    local settings=prefs()
    local data=CS.XiaWorld.GlobleDataMgr.Instance
    local changed=0
    for _,spell in ipairs(spells) do
        local id=spell.id
        local key,backup=prefix.."Quality."..id,prefix.."Previous."..id
        if value ~= nil then
            if not settings.HasKey(backup) then settings.SetFloat(backup,readScore(data,id)) end
            settings.SetFloat(key,value)
            locks[id]=value
            enforce(data,id)
            changed=changed+1
        elseif settings.HasKey(key) then
            writeScore(data,id,settings.GetFloat(backup,-1))
            locks[id]=nil
            settings.DeleteKey(key)
            settings.DeleteKey(backup)
            changed=changed+1
        end
    end
    settings.Save()
    if value==nil then
        tell("已解除 "..changed.." 种符文的锁定，恢复锁定前的记录。")
    else
        tell("已将 "..changed.." 种符文的快速画符品质锁定为 "..value.."。")
    end
end

local function edit(spells,initial)
    local label=#spells==1 and spells[1].name or "全部符文"
    CS.Wnd_Message.Show(tostring(initial or 100),2,guard(function(text)
        if text==nil then return end
        text=tostring(text):match("^%s*(.-)%s*$")
        if text=="解除" then configure(spells,nil); return end
        local value=tonumber(text)
        if not value or not (value>=0 and value<=999) then tell("请输入 0–999 的品质，或输入「解除」。"); return end
        configure(spells,value)
    end),true,label.." · 快速画符品质（0–999），输入「解除」恢复",1,0,"")
end

local function one(spells)
    local labels, defaults = {}, {}
    local data=CS.XiaWorld.GlobleDataMgr.Instance
    for i,spell in ipairs(spells) do
        local raw=readScore(data,spell.id)
        local locked=locks[spell.id]
        defaults[i]=locked or (raw>=0 and math.floor(raw*95+0.5) or 100)
        local score=raw<0 and "暂无" or tostring(defaults[i])
        labels[i]=spell.name.."　"..(locked and "锁定 "..locked or score)
    end
    choose("选择符文及品质",labels,function(i) edit({spells[i]},defaults[i]) end)
end

local function applyRate(key,enabled)
    local field=rates[key]
    local defs=CS.XiaWorld.GameDefine
    if enabled then
        if originalRates[key]==nil then originalRates[key]=Lib.ToNumber(defs[field]) end
        defs[field]=1
        assert(Lib.ToNumber(defs[field])==1,"当前版本未开放淬炼基础成功率")
    elseif originalRates[key]~=nil then
        if Lib.ToNumber(defs[field])==1 then defs[field]=originalRates[key] end
        originalRates[key]=nil
    end
end

local function setRate(key,label)
    local settings=prefs()
    local enabled=settings.GetInt(prefix..key,0)==0
    applyRate(key,enabled)
    settings.SetInt(prefix..key,enabled and 1 or 0)
    settings.Save()
    tell(label..(enabled and "基础成功率已设为 100%。难度与其他附加修正仍会参与游戏判定。" or "基础成功率已恢复。"))
end

function painter:Open()
    if not active or not map then tell("请进入门派后打开超级符师。"); return end
    local settings=prefs()
    local function status(k) return settings.GetInt(prefix..k,0)==1 and "开" or "关" end
    local labels={"全部符文品质","单个符文品质","幽淬基础成功率 100%　"..status("YouCui"),
        "灵淬基础成功率 100%　"..status("LingCui"),"进入门派时显示设置　"..status("AutoStart")}
    choose(title,labels,function(i)
        if i<=2 then
            local spells=self:Spells()
            if #spells==0 then tell("当前没有可用符文。"); return end
            if i==1 then edit(spells,100) else one(spells) end
        elseif i==3 then setRate("YouCui","幽淬")
        elseif i==4 then setRate("LingCui","灵淬")
        else
            local enabled=settings.GetInt(prefix.."AutoStart",0)==0
            settings.SetInt(prefix.."AutoStart",enabled and 1 or 0)
            settings.Save()
            tell(enabled and "下次进入门派时会打开设置。" or "已关闭自动打开设置。")
        end
    end)
end

local function initMap(self)
    local settings=prefs()
    local data=CS.XiaWorld.GlobleDataMgr.Instance
    for _,spell in ipairs(self:Spells()) do
        local value=settings.GetFloat(prefix.."Quality."..spell.id,-1)
        if value>=0 and value<=999 then
            locks[spell.id]=value
            enforce(data,spell.id)
        end
    end
    for key in pairs(rates) do
        if settings.GetInt(prefix..key,0)==1 then applyRate(key,true) end
    end
    initialized=true
    if autoOpen and settings.GetInt(prefix.."AutoStart",0)==1 then self:Open() end
    autoOpen=false
end

function painter:OnRender()
    if not active then return end
    local now=CS.UnityEngine.Time.realtimeSinceStartup
    if type(now)=="number" then
        if nextPoll and now<nextPoll and now>=nextPoll-0.25 then return end
        nextPoll=now+0.25
    end
    local state=CS.XiaWorld.World.Instance
    if not state or not state.map or GameMain:IsLoading() then return end
    if map~=state.map then map=state.map; epoch=epoch+1 end
    local ok,err=pcall(function()
        if not initialized then initMap(self) end
        if next(locks) then
            local window=CS.Wnd_FuPatinter.Instance
            if window and window.isShowing and window.SelectName then
                enforce(CS.XiaWorld.GlobleDataMgr.Instance,window.SelectName)
            end
        end
    end)
    if not ok and self.lastError~=tostring(err) then
        self.lastError=tostring(err)
        print("[ACSGreatPainter] "..self.lastError)
    end
end

local function openFromMenu()
    local windows=GameMain:GetMod("Windows",true)
    local menu=windows and windows:GetWindow("ModListWindow")
    if menu and menu.window and menu.window.isShowing then menu:Hide() end
    painter:Open()
end

local function isCalligraphyTable(thing)
    local game=CS.XiaWorld.World.Instance
    return active and game and game.map and thing and thing.IsValid and thing.AtG
        and thing.IsPlayerThing and thing.map==game.map and thing.def
        and thing.def.Name=="CalligraphyTable"
        and thing.BuildingState==CS.XiaWorld.g_emBuildingState.Working
end

local function selectCalligraphyTable(_,thing)
    if isCalligraphyTable(thing) then
        GameMain.ACSAddAction(thing,title,nil,"GameMain:GetMod('ACSGreatPainter'):OpenFromTable(bind)",
            "打开超级符师设置。")
    end
end

function painter:OpenFromTable(thing)
    if not isCalligraphyTable(thing) then return end
    self:Open()
end

function painter:OnEnter()
    active, initialized, autoOpen, nextPoll=true,false,true,nil
    map=CS.XiaWorld.World.Instance and CS.XiaWorld.World.Instance.map
    epoch=epoch+1
    if xlua and xlua.private_accessible then pcall(xlua.private_accessible,CS.Wnd_FuPatinter) end
    local adapter=GameMain:GetMod("Jai_HotkeyAdapter",true)
    if adapter and adapter.register then adapter:register(title,"设置与绘符",openFromMenu) end
    GameMain:GetMod("_Event"):RegisterEvent(g_emEvent.SelectBuilding,selectCalligraphyTable,self)
end
function painter:OnSetHotKey()
    return {{ID="ACSGreatPainterSettings",Name=title,Type="Mod",InitialKey1="F8",InitialKey2="",IgnoreCombinationkeys=""}}
end
function painter:OnHotKey(id,state)
    if id=="ACSGreatPainterSettings" and state=="down" then self:Open() end
end
function painter:OnLeave()
    active, map, initialized=false,nil,false
    GameMain:GetMod("_Event"):UnRegisterEvent(g_emEvent.SelectBuilding,self)
    epoch=epoch+1
    locks={}
    for key in pairs(rates) do applyRate(key,false) end
end
