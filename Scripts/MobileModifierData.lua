local data=GameMain:GetMod("ACSModifierData")
local function e() return CS.XiaWorld end
local function num(v) return type(v)=="number" and v or Lib.ToNumber(v) end
local function list(coll,visit)
    if coll then for i=0,num(coll.Count)-1 do visit(coll[i]) end end
end
local function dict(coll,visit)
    local iter=assert(coll,"未能读取游戏定义表"):GetEnumerator()
    while iter:MoveNext() do local pair=iter.Current; visit(pair.Key,pair.Value) end
end
local function statics(t,key)
    local got,v=pcall(function() return t[key] end)
    if got and v then return v end
    if xlua and xlua.access then
        got,v=pcall(xlua.access,t,key)
        if got and v then return v end
    end
    return typeof(t):GetField(key,CS.System.Reflection.BindingFlags.__CastFrom(56)):GetValue(nil)
end
local function sorted(rows)
    table.sort(rows,function(a,b)
        if a.label==b.label then return tostring(a.id)<tostring(b.id) end
        return a.label<b.label
    end)
    return rows
end
function data:DefinitionMap(typeInfo,key) return statics(typeInfo,key) end
local function entry(def)
    local name=def.Name
    return {id=name,label=(def.DisplayName and def.DisplayName~="" and def.DisplayName or name)}
end

local weatherIds=[[SunnyDay Overcast LightRain HeavyRain LightSnow HeavySnow DenseFog Melancholy
SpringAir HarvestAir Ambiguous Impetuous MouldRains Drought Rainstorm Fohn DustStorm LingRarefiedWave
LingUpWave PermanentNight Miasma LightningStorm LightningStormNoLong FohnNoFeng Rainstorm_Long LuShu_SunnyDay
Fei_HeavyRain Fei_Overcast MuYu_LightRain SpringFestival ZuShiBiHu LingUpWave_Sp FireRain Rainstorm_Teach
Rainstorm_Teach2 LightningStorm_Hack Rainstorm_AllSeason Fohn_AllSeason DustStorm_AllSeason Miasma_AllSeason
LightningStorm_AllSeason JinLingMiMan MuLingMiMan ShuiLingMiMan HuoLingMiMan TuLingMiMan LingUpWave_Big
LingRarefiedWave_Big Weather_Boss_Drought Weather_Boss_HighTemp DimCave ForestRain SunSet DustPlace EverSnow
Weather_Magic_ZhenShuiJieJie Weather_Magic_BeiDouJianJie Weather_Magic_ZhenHuoJieJie
jiaolong_baoyu xiongfeng_lieyang xiongfeng_suneye zhulong_day zhulong_night zhulong_day_begin zhulong_night_begin
LingRarefiedWave_Longer LingUpWave_Shorter LingUpWave_Little HeatWave ColdWave HeatWaveInWinter ColdWaveInSummer
PolarNight YinChaos Hotpot_Heat ColdHole_Cold Lightning_DragonHole DustStorm_Dimu LightSnow_Fov System_Qiankunjie
LingUpWave_Mutation Yang_Mutation Yin_Mutation MouldRains_Mutation Drought_Mutation Rainstorm_Mutation
DustStorm_Mutation Miasma_Mutation LightningStormNoLong_Mutation FohnNoFeng_Mutation
Elixir_Wu Elixir_Jin Elixir_Mu Elixir_Shui Elixir_Huo Elixir_Tu Elixir_JinMu Elixir_JinShui Elixir_JinHuo
Elixir_JinTu Elixir_MuShui Elixir_MuHuo Elixir_MuTu Elixir_ShuiHuo Elixir_ShuiTu Elixir_HuoTu Elixir_JinMuShui
Elixir_JinMuHuo Elixir_JinMuTu Elixir_JinShuiHuo Elixir_JinShuiTu Elixir_JinHuoTu Elixir_MuShuiHuo
Elixir_MuShuiTu Elixir_MuHuoTu Elixir_ShuiHuoTu Elixir_NoJin Elixir_NoMu Elixir_NoShui Elixir_NoHuo Elixir_NoTu]]
function data:WeatherList()
    local rows={}
    local ok=pcall(function() dict(statics(e().GameEventMgr,"m_mapWeathers"),function(_,v)
        if v and v.Name and v.Name~="_Base" then rows[#rows+1]=entry(v) end
    end) end)
    if not ok or #rows==0 then
        rows={}
        for id in weatherIds:gmatch("%S+") do
            local def=e().GameEventMgr.Instance:GeWeatherDef(id)
            if def and def.Name==id then rows[#rows+1]=entry(def) end
        end
    end
    return sorted(rows)
end
function data:Weather(map,id)
    local world=e().World.Instance
    assert(map and world.map==map,"地图已切换")
    local weather=world.Weather
    if not id then
        weather:ClearAllWeather(false)
        return "已安排结束当前天气，游戏时间推进后生效。"
    end
    local def=e().GameEventMgr.Instance:GeWeatherDef(id)
    assert(def and def.Name==id,"天气定义已失效")
    assert(weather:BeginWeather(id,true,0,true,nil,0) or weather:CheckWeatherExist(id),"游戏未接受该天气")
    return "当前天气："..entry(def).label
end
function data:People(map,animals)
    local rows={}
    list(e().ThingMgr.Instance:GetThingList(e().g_emThingType.Npc),function(n)
        if n and n.IsValid and n.AtG and n.map==map and n.IsSmartRace~=(animals==true) and not n.IsDeath then
            rows[#rows+1]={id=num(n.ID),object=n,label=n:GetName()..(n.IsPlayerThing and " · 本门" or " · 外来")}
        end
    end)
    return sorted(rows)
end
function data:Current(map,npc)
    local objectType=type(npc)
    return (objectType=="table" or objectType=="userdata") and npc.ThingType==e().g_emThingType.Npc
        and npc.IsValid and npc.map==map and npc.AtG and not npc.IsDeath
        and e().World.Instance.map==map and e().ThingMgr.Instance:FindThingByID(num(npc.ID))==npc
end

local baseKeys={Perception="神识",Physique="根骨",Charisma="魅力",Intelligence="悟性",Luck="机缘",Pain="痛觉",
    Consciousness="意识",Meridian="经脉",Movement="移动",Operation="操作",Feeling="感知"}
local skillKeys={Fight="战斗",Qi="气感",SocialContact="处世",Medicine="岐黄",Cooking="烹饪",Building="版筑",
    Farming="农耕",Mining="金石",Art="雅艺",Manual="巧匠",DouFa="斗法",DanQi="丹器",Fabao="御物",
    FightSkill="术法",Barrier="护体",Zhen="阵法"}
local needs={Food="饱食",Water="饮水",Rest="休息",Fun="娱乐",Practice="修行",GodPower="神力",MindState="心境",Demons="心魔"}
local skillFields={skill="BaseLevel",skillLove="Love",skillAdd="Addv",skillAdd2="Addv2"}
local channels={addv=1,addp=2,basev=3,basep=4}
local practiceFields={Age="年龄",MaxAge="寿元上限",DaoHang="道行",TreeExp="参悟值",
    ZhuJiValue="筑基值",StageValue="当前阶段修为",GoldLing="金丹灵气",GoldLingYin="阴金丹灵气",
    AccumulativeLing="累计灵气",GodSoulCount="分神数",GodPenalty="天谴",XuanDaoHang="玄门奥义",
    OtherDaoHang="旁门心得",ZhenQi="体修真气",Faith="神修信仰",Population="神国人口"}
local function practiceTarget(n,id)
    if id=="Age" then return n.PropertyMgr end
    if id=="MaxAge" then return n end
    local pr=n.PropertyMgr.Practice
    if not pr then return end
    if id=="ZhenQi" then return pr.BodyPracticeData and n end
    if id=="Faith" or id=="Population" then return pr.GodPracticeData end
    if id=="StageValue" and not pr.CurStage then return end
    return pr
end

local function skill(n,id)
    local enum=e().g_emNpcSkillType[id]
    return n.PropertyMgr.SkillData:GetSkill(enum),enum
end
local function vital(n,id)
    return n.Needs:GetNeed(e().g_emNeedType[id])
end
local function prop(n,id,channel)
    local field=n.PropertyMgr:GetGetPropertyData(id)
    return field and num(field[channel]) or 0
end
local function base(n,id)
    return n.PropertyMgr.BaseData:GetValue(e().g_emNpcBasePropertyType[id])
end
function data:Attributes(n,kind)
    local rows={}
    if kind=="practice" then
        for id,label in pairs(practiceFields) do
            if practiceTarget(n,id) then rows[#rows+1]={id=id,label=label} end
        end
        return sorted(rows)
    end
    if channels[kind] then
        dict(e().PropertyMgr.Instance.m_mapProperties,function(_,def)
            if def and def.Name then rows[#rows+1]=entry(def) end
        end)
        return sorted(rows)
    end
    local labels=kind=="base" and baseKeys or skillFields[kind] and skillKeys or needs
    for id,label in pairs(labels) do
        if labels~=needs or vital(n,id) then rows[#rows+1]={id=id,label=label} end
    end
    return sorted(rows)
end
function data:Value(n,kind,id)
    if kind=="practice" then return num(assert(practiceTarget(n,id),"该人物当前无法修改这项修行数据")[id]) end
    if kind=="base" then return num(base(n,id)) end
    if channels[kind] then return prop(n,id,kind) end
    if kind=="need" then return num(vital(n,id).Value) end
    if kind=="ling" then return num(n.LingV) end
    local unit=skill(n,id)
    if not unit then return 0 end
    if kind=="skillLove" and unit.Ban then return -1 end
    return num(unit[skillFields[kind]])
end
function data:SetValue(n,kind,id,value)
    assert(type(value)=="number" and value==value and math.abs(value)<=3.4028234e38,"请输入有效的有限数值")
    local p=n.PropertyMgr
    if kind=="practice" then
        assert(practiceFields[id] and value>=0,"请输入非负数值")
        if id=="GodSoulCount" or id=="XuanDaoHang" or id=="OtherDaoHang" then
            assert(value==math.floor(value) and value<=2147483647,"请输入非负整数")
        end
        local target=assert(practiceTarget(n,id),"该人物的修行状态已变化")
        local delta=value-num(target[id])
        if id=="MaxAge" then n:AddMaxAge(delta)
        elseif id=="TreeExp" then target:AddTreeExp(delta,true)
        elseif id=="StageValue" then target:AddPractice(delta,true)
        elseif id=="ZhuJiValue" then target:AddZhuJi(delta)
        elseif id=="DaoHang" then
            assert(value==math.floor(value) and value<=2147483647,"道行须为整数")
            target:AddDaoHang(delta,false,false,0)
        elseif id=="ZhenQi" then p.Practice.BodyPracticeData:AddZhenQi(delta)
        elseif id=="Population" then
            assert(value==math.floor(value) and value<=2147483647,"人口须为整数")
            target:AddPopulation(delta)
        elseif id=="Faith" then target:AddFaith(delta)
        else target[id]=value end
    elseif kind=="base" then
        assert(baseKeys[id],"未知基础属性")
        p.BaseData:SetBaseValue(e().g_emNpcBasePropertyType[id],value)
        return "基础值已设置，当前含加成值 "..num(base(n,id))
    elseif skillFields[kind] then
        assert(skillKeys[id] and value==math.floor(value) and value>=-2147483648 and value<=2147483647,"技能须输入整数")
        if kind=="skillLove" then assert(value>=-1 and value<=2,"喜好填 -1 至 2；-1 表示禁用") end
        if kind=="skill" then assert(value>=0,"等级须为非负整数") end
        local unit,k=skill(n,id)
        if not unit then p.SkillData:CreateSkillUnitIfNotExist(k); unit=assert(p.SkillData:GetSkill(k)) end
        if kind=="skillLove" then
            unit.Ban=value<0
            if value>=0 then unit.Love=value end
        else unit[skillFields[kind]]=value end
    elseif kind=="need" then
        local need=assert(vital(n,id),"该人物当前没有这项需求")
        assert(value>=num(need.MinValue) and value<=num(need.MaxValue),"数值范围 "..num(need.MinValue).." 至 "..num(need.MaxValue))
        need:ChangeValue(value,0)
    elseif kind=="ling" then
        assert(value>=0 and value<=num(n.MaxLing),"灵气范围 0 至 "..num(n.MaxLing))
        n:AddLing(value-num(n.LingV),0)
    else
        local channel=assert(channels[kind],"未知属性类型")
        local delta={0,0,0,0}
        delta[channel]=value-prop(n,id,kind)
        p:ModifierProperty(id,delta[1],delta[2],delta[3],delta[4])
    end
    return "当前值 "..self:Value(n,kind,id)
end

local function statusDefs(kind)
    local x=e()
    if kind=="feature" then return x.NpcMgr.Instance.FeatureMgr:GetMapFeatureDefs() end
    if kind=="exp" then return x.NpcMgr.Instance.ExperienceMgr.m_mapcExperienceDefs end
    if kind=="mood" then return statics(x.NpcMgr,"m_mapMoodDefs") end
    return x.ModifierMgr.m_mapModifierDefs
end
function data:StatusList(n,kind,remove)
    local rows={}
    if not remove then
        dict(statusDefs(kind),function(_,def)
            if def and def.Name and def.Name~="_Base" then rows[#rows+1]=entry(def) end
        end)
    elseif kind=="mood" then
        dict(n.PropertyMgr.MoodData.m_mapId2Mood,function(id,v)
            local r=entry(v.def);r.slot=num(id);rows[#rows+1]=r
        end)
    elseif kind=="buff" then
        list(n.PropertyMgr.m_lisModifiers,function(v)
            local r=entry(v.def);r.slot=num(v.ID);rows[#rows+1]=r
        end)
    else
        list(kind=="feature" and n.PropertyMgr.FeatureList or n.PropertyMgr.ExperienceList,function(def) rows[#rows+1]=entry(def) end)
    end
    return sorted(rows)
end
function data:Status(n,kind,remove,row)
    local p,id=n.PropertyMgr,row.id
    if remove then
        local found=false
        for _,r in ipairs(self:StatusList(n,kind,true)) do if r.id==id and r.slot==row.slot then found=true;break end end
        assert(found,"选定的状态已经结束")
    end
    if kind=="mood" then
        if remove then p.MoodData:RemoveMood(row.slot) else p.MoodData:AddMood(id,"") end
    elseif kind=="buff" then
        if remove then p:RemoveModifier(row.slot,false) else n:AddModifier(id,1,false,1,0,false,-1) end
    elseif kind=="feature" then
        if remove then p:RemoveFeature(id) else p:AddFeature(id) end
    elseif kind=="exp" then
        if remove then p:RemoveExperience(id) else p:AddExperience(id,"") end
    end
    local present=false
    for _,r in ipairs(self:StatusList(n,kind,true)) do
        if r.id==id and (not remove or r.slot==row.slot) then present=true;break end
    end
    assert(present~=remove,"该人物未接受这项状态变更")
    return row.label..(remove and "已移除" or "已添加")
end

local function practice(n)
    return assert(n.PropertyMgr.Practice,"此人物没有修行数据")
end
local disciplines={
    method={registry="s_maBPQuenchingMethodDefs",owned="QuenchingMethod",add="AddQuenchingMethod",drop="RemoveQuenchingMethod"},
    stance={registry="sMapBPAttitudeDefs",owned="Attitudes",add="UnLockAttitude",drop="RemoveAttitude"}
}
function data:TrainingList(n,kind,remove)
    local pr,x=practice(n),e()
    local rows,seen={},{}
    local function add(def,id)
        if not def then return end
        id=id or def.Name
        if not id or seen[id] or id=="_Base" or id=="Gong_LOST" or id=="Esoterica_SYS_LOST" then return end
        seen[id]=true
        local row=entry(def)
        row.id=id
        rows[#rows+1]=row
    end
    if kind=="gong" then
        local mgr=x.PracticeMgr.Instance
        list(mgr:GetAllGongName(),function(k) add(mgr:GetGongDef(k),k) end)
        local schools=x.SchoolGlobleMgr and x.SchoolGlobleMgr.Instance
        if mgr.RGongMgr and schools then
            list(schools.SettingSchoolIds,function(s)
                list(mgr.RGongMgr:GetSchoolGongs(s),function(k) add(mgr.RGongMgr:GetGongDef(k),k) end)
            end)
        end
    elseif kind=="book" then
        if remove then
            list(pr.LearnedEsotericaList,function(k) add(x.EsotericaMgr.Instance:GetEsotericaDef(k,false),k) end)
        else
            dict(x.EsotericaMgr.m_mapSysEsoterica,function(k,v)
                if not pr:IsLearnedEsoterica(k) then add(v,k) end
            end)
        end
    elseif kind=="essence" then
        local body=assert(pr.BodyPracticeData,"请选择体修")
        local group=x.ThingMgr.Instance.m_mapThingDefs[2]
        dict(group,function(k,def)
            if def.Parent=="Item_BodyPracticeBase" or (body.QuenchingMaterial and body.QuenchingMaterial:ContainsKey(k)) then
                rows[#rows+1]={id=k,label=def.ThingName or k}
            end
        end)
    elseif kind=="superpart" then
        local body=assert(pr.BodyPracticeData,"请选择体修")
        dict(statics(x.PracticeMgr,"s_mapBPSuperPartDefs"),function(k,v)
            if not body.SuperParts or not body.SuperParts:ContainsKey(k) then
                local label=(v.Prefix or "")..(v.Suffix or "")
                rows[#rows+1]={id=k,label=label~="" and label or k}
            end
        end)
    elseif kind=="godbuilding" then
        local god=assert(pr.GodPracticeData,"请选择神修")
        dict(statics(x.PracticeMgr,"s_mapGodCityBuildingDefs"),function(k,v)
            if not god:IsBuildingUnLock(k) then add(v,k) end
        end)
    elseif kind=="godguard" then
        assert(pr.GodPracticeData,"请选择神修")
        dict(statics(x.PracticeMgr,"sMapGodGuardDefs"),function(k,v)
            if k~="GodGuard_SYSLOST" then add(v,k) end
        end)
    else
        local spec=assert(disciplines[kind],"未知修炼类型")
        local body=assert(pr.BodyPracticeData,"请选择体修")
        local db=statics(x.PracticeMgr,spec.registry)
        dict(db,function(k,v)
            local present=body[spec.owned] and body[spec.owned]:Contains(k) or false
            if present==(remove==true) then add(v,k) end
        end)
    end
    return sorted(rows)
end
function data:Train(n,kind,row,remove,level)
    local pr,x,id=practice(n),e(),row.id
    if kind=="gong" then
        local def=x.PracticeMgr.Instance:GetGongDef(id)
        assert(def and def.Name==id and def.Stages,"此功法已失效")
        local max=math.max(0,num(def.Stages.Count)-1)
        assert(level and level==math.floor(level) and level>=0 and level<=max,"功法阶段请输入 0 至 "..max)
        pr:Up2Disciple(id,level)
        assert(pr.Gong and pr.Gong.Name==id,"游戏没有切换人物功法")
    elseif kind=="book" then
        assert(x.EsotericaMgr.Instance:GetEsotericaDef(id,false),"该秘籍已失效")
        if pr:IsLearnedEsoterica(id)~=remove then return "人物的秘籍已发生变化" end
        if remove then pr:UnLearnedEsoterical(id) else pr:LearnEsotericaEx(id,0,false,true) end
        assert(pr:IsLearnedEsoterica(id)~=remove,"人物未接受这本秘籍")
    elseif kind=="essence" then
        local body=assert(pr.BodyPracticeData,"请选择体修")
        assert(level and level==math.floor(level) and level>=0 and level<=2147483647,"精华数量须为非负整数")
        local items=body.QuenchingMaterial
        local old=(items and items:ContainsKey(id)) and num(items[id]) or 0
        if level>old then body:AddQuenchingItem(id,level-old)
        elseif level<old then
            if level==0 then items:Remove(id) else items[id]=level end
        end
        items=body.QuenchingMaterial
        assert(((items and items:ContainsKey(id)) and num(items[id]) or 0)==level,"精华数量未更新")
    elseif kind=="superpart" then
        local body=assert(pr.BodyPracticeData,"请选择体修")
        local why=body:UnLockSuperPart(id,false)
        assert(body.SuperParts and body.SuperParts:ContainsKey(id),why or "尚未满足此秘体部位的解锁条件")
    elseif kind=="godbuilding" then
        local god=assert(pr.GodPracticeData,"请选择神修")
        god:UnLockBuilding(id,false)
        assert(god:IsBuildingUnLock(id),"此建筑未能解锁")
    elseif kind=="godguard" then
        local god=assert(pr.GodPracticeData,"请选择神修")
        local old=god.GodGuards and num(god.GodGuards.Count) or 0
        god:UnLockGodGuard(id,false,row.label.." "..(old+1),false)
        assert(god.GodGuards and num(god.GodGuards.Count)>old,"护法未能加入")
    else
        local spec=assert(disciplines[kind],"未知修炼类型")
        local body=assert(pr.BodyPracticeData,"请选择体修")
        if remove then body[spec.drop](body,id) else body[spec.add](body,id,false) end
        assert((body[spec.owned] and body[spec.owned]:Contains(id) or false)~=remove,"未能更新体修法门")
    end
    return row.label.."已更新"
end
-- Vanilla drug modifiers remain identifiable after resistance was cleared by
-- the old button or by an in-game event. Dispatch by exact definition ID.
local elixirEffects={}
for id in ([[
Dan_BasePracticeDrug Dan_CalmDown Dan_Defense Dan_Fail1 Dan_Fail3 Dan_Fail4 Dan_Fail5
Dan_FiveBase1 Dan_FiveBase2 Dan_FiveBase3 Dan_FiveBase4 Dan_FiveBase5 Dan_FiveBaseFromLife
Dan_Happiness Dan_HundredRefine Dan_IncreaseLife1 Dan_IncreaseLife2 Dan_IncreaseLife3
Dan_IncreaseLife4 Dan_IncreaseLife5 Dan_IncreaseLife6 Dan_IncreaseLife7 Dan_IncreaseLife8
Dan_IncreaseNeckCountdown1 Dan_IncreaseNeckCountdown2 Dan_Ling1 Dan_Ling2 Dan_Ling3
Dan_LingCrystal Dan_LingStone Dan_LingYuanZhong Dan_LostSoul Dan_LunHui1 Dan_NoHunger
Dan_NoHunger1 Dan_NoHunger2 Dan_NoHunger3 Dan_PracticeRate Dan_PracticeSpeed Dan_Soul1
Dan_Soul2 Dan_Soul3 Dan_Soul4 Dan_Soul4_D Dan_WuHuangDan Dan_XianBone Dan_XianBoneBall
Modifier_Dan_JingYuan Modifier_Dan_JingYuan2 Modifier_Dan_JingYuan3 Modifier_Dan_LieShenDan
Modifier_Dan_TiShen Modifier_Item_Anodyne Modifier_Item_BossZhuLong_Meat Modifier_Item_Boss_Meat
Modifier_Item_Dan_FabaoNumAdd Modifier_Item_EarthEssence Modifier_Item_EarthEssence1
Modifier_Item_EarthEssence1_1 Modifier_Item_EarthEssence_1 Modifier_Item_Ginseng Modifier_Item_Laxative
Modifier_Item_Laxative1 Modifier_Item_LingWater Modifier_Item_LongXianGuo Modifier_Item_Mint
Modifier_Item_QieDaoGuo Modifier_Item_RedGinseng Modifier_Item_RedGinseng1 Modifier_Item_SanHuaHuangJing
Modifier_Item_XieHunLu Modifier_Item_XieHunLu1 Modifier_Item_YanDaoGuo Modifier_Item_YuanHunLu
Modifier_Item_ZaoHuaYuLu Modifier_Item_ZaoHuaYuLu1 Modifier_JinFish Modifier_Sys_SummerHerb Modifier_Sys_WinterWarm
]]):gmatch("%S+") do elixirEffects[id]=true end

local function removeMedicineModifier(p,modifier)
    local def=modifier.def
    local followUp=def.EndModifier
    local id=num(modifier.ID)
    if not followUp or followUp=="" then
        p:RemoveModifier(id,true)
        return
    end
    -- A reset reverses the active modifier without applying its normal expiry
    -- penalty. Restore the shared definition synchronously, even on failure.
    def.EndModifier=""
    local ok,why=pcall(p.RemoveModifier,p,id,true)
    def.EndModifier=followUp
    if not ok then error(why,0) end
end

function data:ResetMedicine(n)
    assert(n and self:Current(n.map,n) and n.IsPlayerThing,"请重新选中一名在场的本门弟子")
    local resistance=assert(n.ElixirFesistance,"当前版本没有开放此人的丹药耐药记录")
    local recorded,numDrugs={},num(resistance.Count)
    local x=e()
    dict(resistance,function(itemId)
        local ok,name=pcall(function()
            local native=x.ThingMgr.Instance:GetDef(x.g_emThingType.Item,itemId,false)
            if native and native.Name==itemId and native.Item and native.Item.Elixir then return native.Item.Elixir.Modifier end
        end)
        if ok and name and name~="" then recorded[name]=true end
    end)
    local p,affected,shared=n.PropertyMgr,{},false
    list(p.m_lisModifiers,function(v)
        local name=v.def and v.def.Name
        if name=="Dan_Fail2" then
            -- The stock sword formation can apply the very same modifier.
            shared=true
        elseif name and (elixirEffects[name] or recorded[name]) and not v.IsAdditional then
            affected[num(v.ID)]=v
        end
    end)
    local removed=0
    for _,v in pairs(affected) do
        local ok,why=pcall(removeMedicineModifier,p,v)
        if not ok then error("已移除 "..removed.." 项药效。本次未清零耐药性。"..tostring(why),0) end
        removed=removed+1
    end
    local remaining=0
    list(p.m_lisModifiers,function(v)
        if affected[num(v.ID)]==v then remaining=remaining+1 end
    end)
    assert(remaining==0,"仍有 "..remaining.." 项药效未能移除，耐药性尚未清零")
    resistance:Clear()
    assert(num(resistance.Count)==0,"药效已移除，耐药性未能清零")
    local report=string.format("已移除 %d 项药效，清零 %d 种丹药的耐药性。",removed,numDrugs)
    return report..(shared and "有一类毁丹效果也可由阵法施加，来源无法区分。" or "")
end

function data:QuickActions(n)
    local pr=n.PropertyMgr.Practice
    local rows={}
    local function add(id,label,fn) rows[#rows+1]={id=id,label=label,run=fn} end
    local job=n.JobEngine and n.JobEngine.CurJob
    if job and job.jobdef and job.jobdef.Name=="JobGoFishing" then
        local toil=job:GetCurToil()
        if toil and toil:GetToilKey()=="fishing" then
            local function access(value)
                local readable,direct=pcall(function() return toil.DEBUG_pickup end)
                if readable and type(direct)=="boolean" then
                    if value~=nil then toil.DEBUG_pickup=value end
                    return toil.DEBUG_pickup
                end
                local field=assert(toil:GetType():GetField("DEBUG_pickup",CS.System.Reflection.BindingFlags.__CastFrom(52)),
                    "当前手机版没有开放钓鱼的自动收竿开关")
                if value~=nil then field:SetValue(toil,value) end
                return field:GetValue(toil)
            end
            local ok,current=pcall(access)
            add("autoFishing",ok and current and "关闭本次钓鱼自动收竿" or "开启本次钓鱼自动收竿",function()
                assert(n.JobEngine.CurJob==job and job:GetCurToil()==toil,"人物已结束这次钓鱼")
                local wanted=not access()
                assert(access(wanted)==wanted,"无法切换自动收竿")
            end)
        end
    end
    add("rename","修改姓名",function(value)
        assert(value and value~="","请输入姓名")
        n:SetName(value)
        return n:GetName()
    end)
    add("motion",n.LockMove and "解除定身" or "定身",function() n.LockMove=not n.LockMove end)
    if n.ElixirFesistance then add("resistance","清除丹药耐药性",function() n.ElixirFesistance:Clear() end) end
    if n.Needs and n.Needs.m_mapNeeds then
        add("full","补满日常需求和灵气",function()
            for _,id in ipairs({"Food","Water","Rest","Fun","Practice","GodPower","MindState"}) do
                local v=vital(n,id)
                if v then v:ChangeValue(num(v.MaxValue),0) end
            end
            n:AddLing(num(n.MaxLing)-num(n.LingV),0)
        end)
    end
    local body=n.PropertyMgr.BodyData
    if body and body.RemovedParts and num(body.RemovedParts.Count)>0 then
        add("regrow","再生缺失肢体",function()
            local parts={}
            list(body.RemovedParts,function(v) parts[#parts+1]=v end)
            for _,part in ipairs(parts) do
                if body.RemovedParts:Contains(part) then body:RevivePart(part) end
            end
            return "剩余缺失部位 "..num(body.RemovedParts.Count)
        end)
    end
    if body then add("death","使当前人物死亡",function() n:DoDeath(false) end) end
    if n.PropertyMgr.BaseData and n.IsSmartRace then
        add("five","五维基础值全设为 200",function()
            for _,id in ipairs({"Physique","Charisma","Perception","Intelligence","Luck"}) do
                n.PropertyMgr.BaseData:SetBaseValue(e().g_emNpcBasePropertyType[id],200)
            end
        end)
    end
    if pr and pr.Gong then
        add("stage","提升一个境界",function() pr:UpgradeStage(false,false) end)
        if pr.CurNeck then add("neck","突破当前瓶颈",function() assert(pr:BrokenNeck(false),"突破失败") end) end
        add("obsession","清除执念",function() pr:ClearObsessionMind() end)
        if pr:HaveCloud() then add("cloud","消除当前劫云",function() pr:KillCloud() end) end
    end
    if not n.IsSmartRace then
        if not n.A2H then add("wisdom","为此动物启智",function() n:QiZhi(nil);assert(n.A2H,"该动物无法启智") end)
        else
            add("think","加快此动物启智进度",function() n.A2H.QiZhiPassTime=math.max(1000,num(n.A2H.QiZhiPassTime)) end)
            add("finishThink","完成当前思考",function() n.A2H:FinishThink(n) end)
            add("clearThink","清除思绪碎片",function() n.A2H:ClearThink() end)
            if n.A2H.thinkAggregates and num(n.A2H.thinkAggregates.Count)>0 then
                add("clearAggregates","移除已形成的思绪",function()
                    local all={}
                    list(n.A2H.thinkAggregates,function(v) all[#all+1]=v end)
                    for _,v in ipairs(all) do n.A2H:RemoveThinkAgg(v) end
                end)
            end
        end
        if n.Race and n.Race.JYRace and n.Race.JYRace~="" then
            add("elite","转为精英妖兽",function() n:MakeEliteEnemyFromSelf() end)
        end
    end
    if n.AnimalHumanFrom and num(n.AnimalHumanFrom.state)~=2 then
        add("human","化为人形",function() n.AnimalHumanFrom.state=2 end)
    end
    return rows
end
function data:Fragments()
    local rows={}
    dict(e().HumanoidEvolutionMgr.Instance.Fragments.ForEachKey,function(k,v)
        if v and v.DisplayName then rows[#rows+1]={id=k,label=v.DisplayName} end
    end)
    return sorted(rows)
end
function data:AddFragment(n,id)
    assert(n.A2H,"请先为此动物启智")
    local mgr=e().HumanoidEvolutionMgr.Instance
    assert(mgr.Fragments:GetDef(id),"碎片已不存在")
    assert(mgr:AddThink(n,id,false),"该动物当前无法获得此思绪碎片")
end
