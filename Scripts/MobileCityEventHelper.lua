local advisor=GameMain:GetMod("ACSMobileCityEvents")
local auto=true
local connector, privateStory
local group="代理事件"
local title="城市事件助手"
local ways={"Social","Fight","Charm","Intelligence","Food","LingStone","Wood","Rock","Member"}
local labels={"处世","武力","魅力","悟性","食物","灵石","原木","石料","弟子"}
local effects={
    AddInfluence={"影响力增加",2},
    IncreaseAllPop={"各城人口增加",4}, SlightlyIncreaseAllPop={"各城人口略增",2},
    IncreasePop={"信众增加",4}, SlightlyIncreasePop={"信众略增",2},
    DecreaseAllPop={"各城人口下降",-4}, SlightlyDecreaseAllPop={"各城人口略降",-2},
    DecreasePop={"信众减少",-4}, SlightlyDecreasePop={"信众略减",-2},
    HugeIncreaseStab={"稳定度大幅提高",6}, IncreaseStab={"稳定度提高",4}, SlightlyIncreaseStab={"稳定度略升",2},
    HugeDecreaseStab={"稳定度大幅下降",-6}, DecreaseStab={"稳定度下降",-4}, SlightlyDecreaseStab={"稳定度略降",-2},
    GreatlyIncreaseAttra={"吸引力大幅提高",6}, IncreaseAttra={"吸引力提高",4}, SlightlyIncreaseAttra={"吸引力略升",2},
    DecreaseAttra={"吸引力下降",-4}, SlightlyDecreaseAttra={"吸引力略降",-2},
    DecreaseOtherAttra={"其他势力吸引力下降",3}, SlightlyDecreaseOtherAttra={"其他势力吸引力略降",1},
    IncreaseOtherAttra={"其他势力吸引力提高",-3}, SlightlyIncreaseOtherAttra={"其他势力吸引力略升",-1},
    DecreaseOtherPop={"其他势力信众减少",3}, SlightlyDecreaseOtherPop={"其他势力信众略减",1},
    IncreaseOtherPop={"其他势力信众增加",-3}, SlightlyIncreaseOtherPop={"其他势力信众略增",-1},
    DirectlyGrabOtherPop={"吸收其他势力信众",4}, DirectlyGrabOtherPopSlightly={"吸收少量其他势力信众",2},
    DisasterAffectAllPop={"灾害影响人口",-3}, DisasterDecreaseAllPop={"灾害造成人口减少",-4},
    SlightlyAidDisaster={"少量提高赈灾贡献",2}, AidDisaster={"提高赈灾贡献",4}, AidHugeDisaster={"大幅提高赈灾贡献",6},
    AddGodPopulation={"增加神修信众",4},
}
-- Exact game thresholds and production divisors. Calling the stock threshold
-- helpers directly also writes a global scratch table, so preview uses copies.
local mainThreshold={7,11,15}
local sideThreshold={14,21,28}
local memberThreshold={18,24,30}
local function number(v)
    if type(v)=="number" then return v end
    if v~=nil then return Lib.ToNumber(v) end
end
local function manager()
    return CS.XiaWorld.OutspreadMgr.Instance
end
local function nativeWays()
    return CS.XiaWorld.OutspreadMgr.Region.SolveWay
end

function advisor:RegionEvent(region)
    local policy=region and region.RegionPolicy
    if not policy or not policy.PolicyStory or policy.PolicyStory=="" then return end
    local def=manager():GetPolicyStoryDef(policy.PolicyStory)
    local key=def and def.Story
    if type(key)~="string" or not (key:match("^OutSpread_") or key=="Place_Drought"
        or key=="Place_Flood" or key=="Place_Siberia" or key=="Place_EarthQuake") then return end
    local storyMgr=MapStoryMgr or CS.XiaWorld.MapStoryMgr.Instance
    if storyMgr and not privateStory and xlua and xlua.private_accessible then
        privateStory=pcall(xlua.private_accessible,CS.XiaWorld.MapStoryMgr)
    end
    local story=storyMgr and storyMgr:GetStoryDef(key)
    local row=story and story.Selections and story.Selections[0]
    if row and type(row.OKResult)=="string" and #row.OKResult<=30000 then
        return {name=key,title=story.DisplayName or key,story=story,policy=policy,code=row.OKResult}
    end
end

local function rival(region)
    -- The stock GetNotSelfRegionSchool advances the game's RNG. The story
    -- only tests whether a rival exists, so read its collection instead.
    local religions=region.SchoolReligion
    if not religions then return 0 end
    local e=religions:GetEnumerator()
    while e:MoveNext() do
        local id=number(e.Current.Key)
        if id and id>0 then return id end
    end
    return 0
end

local function outcome(region,event,id)
    local details, positive, negative, cost, affordable, random={},0,0,0,true,false
    local function record(name)
        local effect=assert(effects[name],"无法预览的势力事件效果")
        if effect[2]>0 then positive=positive+effect[2] else negative=negative-effect[2] end
        details[#details+1]=effect[1]
    end
    local function effectMethod(_,name)
        assert(effects[name],"无法预览的势力事件效果")
        return function() record(name) end
    end
    local helper=setmetatable({
        MPL=function(_,i) return mainThreshold[i] or 0.5 end,
        SPL=function(_,i) return sideThreshold[i] or 0.5 end,
        SML=function(_,i) return memberThreshold[i] or 0 end,
        MPP=function(_,v) return v/7 end,
        SPP=function(_,v) return v/14 end,
        SMP=function(_,v) return v/16 end,
        PrintSolution=function() end, DefuseSubmiss=function() end, NoEvent=function() end,
    },{__index=effectMethod})
    local stats=region.UnionData
    local snapshot={GetPMName=function() return "" end}
    for _,field in ipairs({"Social","Fight","Charm","Intelligence","Farming","Mining"}) do
        snapshot[field]=number(stats[field])
    end
    local members=stats.members
    if members then snapshot.members={Count=number(members.Count)} end
    local rivalSchool
    local virtualRegion={
        UnionData=snapshot, RegionPolicy={Way=id},
        GetNotSelfRegionSchool=function()
            if rivalSchool==nil then rivalSchool=rival(region) end
            return rivalSchool
        end,
        GetReligion=function(_,i)
            local religion=region:GetReligion(i)
            return religion and {Population=number(religion.Population)}
        end,
    }
    if region.FaithNpc then virtualRegion.FaithNpc={LuaHelper=helper} end
    local virtualWays={None=0}
    for i,key in ipairs(ways) do virtualWays[key]=i end
    local function itemLabel(item)
        return ({Item_LingStone="灵石",Item_Wheat="小麦",Item_Wood="原木",Item_BrownRock="石料",Item_Dan_TreeEXP="天道神丹"})[item] or item
    end
    local proxy={
        CanCostItem=function(_,item,count)
            local enough=manager():CanCostItem(item,count)
            if not enough then
                details[#details+1]=itemLabel(item).."不足，需 "..count
                affordable=false
            end
            return enough
        end,
        CostItem=function(_,_,item,count)
            cost=cost+number(count)
            details[#details+1]="消耗"..itemLabel(item).." ×"..count
        end,
        AddItem2Map4Lua=function(_,item,count)
            positive=positive+4
            details[#details+1]="获得"..itemLabel(item).." ×"..count
        end,
    }
    local virtualSchools=setmetatable({}, {__index=function(_,index)
        local schools=event.policy.Schools
        return schools and number(schools[index])
    end})
    local env={
        story={target={region=virtualRegion,schools=virtualSchools}},
        GameMain={GetMod=function(_,name) assert(name=="MapStoryHelper");return helper end},
        WorldLua={AddMsg=function() end,RandomInt=function(_,low)
            random=true
            return math.floor(low)
        end},
        CS={XiaWorld={OutspreadMgr={Region={SolveWay=virtualWays},Instance=proxy}}},
        XT=function(text) return text end,
        Lib={ToNumber=tonumber},
        math={ceil=math.ceil,floor=math.floor,max=math.max,min=math.min,abs=math.abs},
        pairs=pairs,ipairs=ipairs,next=next,type=type,tonumber=tonumber,tostring=tostring,
    }
    local fn=assert(load(event.code,"@ACSCityPreview","t",env))
    local run=coroutine.create(fn)
    if debug and debug.sethook then
        debug.sethook(run,function() error("势力事件计算超出预览范围") end,"",20000)
    end
    local ok,err=coroutine.resume(run)
    assert(ok,err)
    assert(coroutine.status(run)=="dead")
    local sign=positive>0 and (negative>0 and "~" or "+") or (negative>0 and "-" or "=")
    if random then
        details[#details+1]="含随机结算"
        sign="?"
    end
    return {id=id,label=labels[id],status=sign,detail=#details>0 and table.concat(details,"，") or "没有可见变化",
        score=positive-negative,eligible=affordable and sign=="+",cost=cost}
end

function advisor:Choices(region)
    local ok,event=pcall(self.RegionEvent,self,region)
    if not ok or not event then return {} end
    local choices={}
    for id,label in ipairs(labels) do
        local success,row=pcall(outcome,region,event,id)
        choices[id]=success and row or {id=id,label=label,status="?",detail="无法预览此选项",score=0,eligible=false}
    end
    return choices
end
function advisor:Best(choices)
    local best
    for _,row in ipairs(choices) do
        if row.eligible then
            local free=row.cost==0
            local freeBest=best and best.cost==0
            if not best or (free and not freeBest)
                or (free==freeBest and (row.score>best.score or (row.score==best.score and row.cost<best.cost))) then
                best=row
            end
        end
    end
    return best
end

-- The XML fallback calls this during native settlement, only when Way=None.
-- Returning a choice changes the resolving Lua variable, not the saved policy.
function advisor:AutoWay(region)
    if not auto then return end
    local ok,result=pcall(function()
        local enum=nativeWays()
        local p=region and region.RegionPolicy
        if not p or (p.Way~=nil and p.Way~=enum.None) then return end
        local best=self:Best(self:Choices(region))
        return best and enum[ways[best.id]]
    end)
    if ok then return result end
end

function advisor:IsEnabled() return auto end
function advisor:Toggle() auto=not auto end
function advisor:OnSave() return {auto=auto} end
function advisor:OnLoad(data) auto=type(data)~="table" or data.auto~=false end
function advisor:OnSyncSave() return self:OnSave() end
function advisor:OnSyncLoad(data) self:OnLoad(data) end

local owner={}
local function menu() return GameMain:GetMod("ACSMobileScrollMenu",true) end
local function close()
    local scroll=menu()
    if scroll then scroll:Close(owner) end
end
local function notify(message) world:ShowMsgBox(message,title) end
local function show(spec)
    local scroll=menu()
    if scroll then
        local ok=scroll:Show(owner,spec)
        if not ok then notify("当前无法打开势力事件列表。") end
    else notify("当前无法打开势力事件列表。") end
end

function advisor:Areas()
    local rows, out={},manager()
    local ids=out:GetAllRegionName()
    for index=0,number(ids.Count)-1 do
        local id=ids[index]
        local region=out:GetRegion(id)
        local ok,event=pcall(self.RegionEvent,self,region)
        if ok and event then
            local name=(region.def and region.def.DisplayName) or region.RegionName or id
            rows[#rows+1]={id=id,label=name.." · "..event.title,region=region,event=event.name}
        end
    end
    table.sort(rows,function(a,b) return a.label<b.label end)
    return rows
end
function advisor:Open()
    local windows=GameMain:GetMod("Windows",true)
    local popup=windows and windows:GetWindow("ModListWindow")
    if popup and popup.window and popup.window.isShowing then popup:Hide() end
    local function list(query,offset)
        local ok,rows=pcall(self.Areas,self)
        local worldState=CS.XiaWorld.World.Instance
        local map=worldState and worldState.map
        if not map or not ok then notify("当前无法读取势力事件。");return end
        local function current()
            local state=CS.XiaWorld.World.Instance
            return state and state.map==map
        end
        show({title=title,rows=rows,searchable=true,query=query,offset=offset,
            notice=#rows==0 and "当前没有可预览的势力事件。" or nil,active=current,close=close,back=close,
            choose=function(row,q,y)
                if not current() then return end
                local latest=self:RegionEvent(row.region)
                if not latest or latest.name~=row.event then list(q,y);return end
                local choices=self:Choices(row.region)
                local best=self:Best(choices)
                local preview={}
                for _,option in ipairs(choices) do
                    preview[#preview+1]={label=option.label.." ["..option.status.."] "..option.detail,detail=option.detail}
                end
                local back=function() list(q,y) end
                show({title=row.label,rows=preview,active=current,close=back,back=back,
                    notice=best and ("推荐 "..best.label.."。可在游戏势力页面手动选择。") or "当前没有明确有利的选项。",
                    choose=function(option) notify(option.label) end})
            end})
    end
    list()
end
function advisor:Settings()
    local windows=GameMain:GetMod("Windows",true)
    local popup=windows and windows:GetWindow("ModListWindow")
    if popup and popup.window and popup.window.isShowing then popup:Hide() end
    local rows={{label="优先选择有利选项 · "..(auto and "开" or "关")}}
    show({title="智能代理人",rows=rows,close=close,back=close,
        notice="未手选的势力事件到期时优先用明确有利的选项。关闭后沿用固定的默认方案。",
        choose=function() self:Toggle();self:Settings() end})
end
local function register()
    local a=GameMain:GetMod("Jai_HotkeyAdapter",true)
    if a and a~=connector and type(a.register)=="function" then
        a:register(group,"查看城市事件",function() advisor:Open() end)
        a:register(group,"智能代理人设置",function() advisor:Settings() end)
        connector=a
    end
end
function advisor:OnInit() register() end
function advisor:OnEnter() register() end
function advisor:OnLeave() close() end
