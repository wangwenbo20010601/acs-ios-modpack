local mod=GameMain:GetMod("ACSModifierWorld")

local function number(value)
    if type(value)=="number" then return value end
    return Lib.ToNumber(value)
end

local function entry(list,name,get,set,low,high,kind)
    list[#list+1]={name=name,get=get,set=set,low=low,high=high,kind=kind or "integer"}
end

function mod:Sections()
    return {"时间与季节","门派经营","游戏规则","地图区域","天下地点","地图事件","天下秘闻","来客与妖兽","世界标志"}
end

local function zoneOptions(map,area)
    local function change(value,heat)
        assert(CS.XiaWorld.World.Instance.map==map and area.map==map,"区域已经切换")
        local cells=area.m_lisGrids
        local keys,old={},{}
        local effect=CS.XiaWorld.g_emMapEffectKind.Tempture
        local function read(k)
            if heat then return number(map.Effect:GetEffectBase(k,effect)) end
            return number(map.Ling:GetLing(k))
        end
        local function apply(k,delta)
            if heat then map.Effect:AddEffectBase(k,effect,delta) else map.Ling:AddLing(k,delta) end
        end
        for i=0,number(cells.Count)-1 do
            local k=number(cells[i])
            assert(map:KeyVaild(k),"区域边界已变化")
            keys[#keys+1]=k;old[#keys]=read(k)
        end
        assert(#keys>0,"该区域已被移除")
        local attempt=0
        local ok,err=pcall(function()
            for i,k in ipairs(keys) do attempt=i;apply(k,value-old[i]) end
        end)
        if not ok then
            local restored=true
            for i=attempt,1,-1 do
                if not pcall(function() apply(keys[i],old[i]-read(keys[i])) end) then restored=false end
            end
            error(restored and tostring(err) or "修改中断，部分格子无法恢复，请检查区域。")
        end
    end
    local entries={}
    entry(entries,"设置区域每格灵气",nil,function(v) change(v,false) end,0,10000000)
    entry(entries,"设置区域温度基础值",nil,function(v) change(v,true) end,-273,10000)
    return entries
end

function mod:Entries(section,map,anchor)
    local x=CS.XiaWorld
    local w=x.World.Instance
    assert(map and w.map==map,"当前地图已切换")
    local rows={}
    if section=="时间与季节" then
        entry(rows,"开局天数",function() return number(w.DayCount) end,
            function(n) w:SetDay(n,number(w.DayHour),n) end,1,100000)
        entry(rows,"当日时辰",function() return number(w.DayHour) end,
            function(n) w:SetDay(number(w.YearDayCount),n,number(w.DayCount)) end,0,23)
        for i,name in ipairs({"春季初","夏季初","秋季初","冬季初"}) do
            entry(rows,name,nil,function()
                w:SetDay(math.floor((i-1)*number(w.Weather.YearLength)/4),number(w.DayHour),-1)
            end,nil,nil,"action")
        end
    elseif section=="门派经营" then
        local school=x.SchoolMgr.Instance
        for _,spec in ipairs({{"声望","BaseScore"},{"正道名声","GoodScore"},{"邪道名声","BadScore"}}) do
            local field=spec[2]
            entry(rows,spec[1],function() return number(school[field]) end,function(n) school[field]=n end,0,10000000)
        end
        entry(rows,"门派解锁积分",function() return number(school.UnLockScore) end,
            function(n) school:AddUnLockScore(n-number(school.UnLockScore)) end,0,10000000)
        entry(rows,"门派名前缀",function() return school.Prefix end,function(s) school:ChangeSchoolName(s,school.Suffix) end,1,24,"text")
        entry(rows,"门派名后缀",function() return school.Suffix end,function(s) school:ChangeSchoolName(school.Prefix,s) end,1,24,"text")
        entry(rows,"解锁建筑（输入定义名）",nil,function(id)
            assert(x.ThingMgr.Instance:GetDef(x.g_emThingType.Building,id),"没有找到该建筑")
            school:UnLockBuilding(id)
        end,1,100,"text")
    elseif section=="游戏规则" then
        local engine=CS.GameMain.Instance
        for _,spec in ipairs({{"快速建造","QuickBuild"},{"快速工作","QuickWork"},{"关闭随机事件","NoEvent"},
                {"免除人物需求","NoNeed"},{"固定昼夜","NoDayNight"},{"禁止燃烧","NoBurning"},{"关闭自动存档","CloseAutoSave"}}) do
            local field=spec[2]
            entry(rows,spec[1],function() return engine[field] end,function(v) engine[field]=v end,nil,nil,"toggle")
        end
    elseif section=="地图区域" then
        local size=number(map.Size)
        for _,spec in ipairs({{"Room","房间"},{"Storage","仓库"},{"Plant","农田"},{"DisciplePlant","药田"}}) do
            local areas=x.AreaMgr.Instance:GetAreas(spec[1])
            if areas then
                for i=0,number(areas.Count)-1 do
                    local area=areas[i]
                    if area and area.map==map and number(area.m_lisGrids.Count)>0 then
                        local k=number(area.m_lisGrids[0])
                        local name=area.Name
                        local label=(name and name~="" and (spec[2].." · "..name) or spec[2])..
                            ("　(%d,%d)　%d 格"):format(k%size,math.floor(k/size),number(area.m_lisGrids.Count))
                        rows[#rows+1]={name=label,kind="group",choices=function() return zoneOptions(map,area) end}
                    end
                end
            end
        end
    elseif section=="天下地点" then
        local mgr=x.PlacesMgr.Instance
        for id in pairs(mgr.Places) do
            local def=mgr:GetPlaceDef(id)
            if def and mgr:IsLocked(id) then
                entry(rows,tostring(def.DisplayName or id).." · "..id,nil,function()
                    if mgr:IsLocked(id) then mgr:UnLockPlace(id) end
                    assert(not mgr:IsLocked(id),"游戏未解锁该地点")
                end,nil,nil,"action")
            end
        end
        table.sort(rows,function(a,b) return a.name<b.name end)
    elseif section=="地图事件" then
        local mgr=x.GameEventMgr.Instance
        local function event(id)
            local found,info=pcall(mgr.GetEventData,mgr,id)
            assert(found and info,"游戏中没有该事件编号")
            assert(mgr:TriggerEvent(id,anchor),"当前条件下无法触发该事件")
        end
        entry(rows,"按事件编号触发",nil,event,1,2147483647)
        local ids={}
        local ok=pcall(function()
            for id in pairs(x.GameEventMgr.m_mapEvents) do ids[#ids+1]=number(id) end
            table.sort(ids)
        end)
        if not ok or #ids==0 then
            local stock=GameMain:GetMod("ACSWorldEventCatalog",true)
            ids=stock and stock.ids or {}
        end
        for _,id in ipairs(ids) do
            local found,info=pcall(mgr.GetEventData,mgr,id)
            if found and info then entry(rows,tostring(info.Name).." · "..id,nil,function() event(id) end,nil,nil,"action") end
        end
    elseif section=="天下秘闻" then
        local mgr=x.MapStoryMgr.Instance
        local function trigger(id)
            assert(mgr:AddSecret(id,true),"游戏当前未接受此秘闻")
        end
        entry(rows,"按秘闻编号触发",nil,trigger,1,2147483647)
        local list=mgr.lisSecrets
        if list then
            for i=0,number(list.Count)-1 do
                local data=list[i]
                local id=number(data.ID)
                entry(rows,tostring(data.Desc or data.Place or "").." · "..id,nil,function() trigger(id) end,nil,nil,"action")
            end
        end
    elseif section=="世界标志" then
        entry(rows,"选择标志编号",nil,function() end,0,2147483647,"flag")
    elseif section=="来客与妖兽" then
        for _,spec in ipairs({{"来投凡人","Human"},{"来投兔妖","JYRabbit"},{"来投狼妖","JYWolf"}}) do
            entry(rows,spec[1],nil,function() map:AddJoiner(spec[2],1,0,0) end,nil,nil,"action")
        end
        for _,spec in ipairs({{"召来蛟龙","Boss_Long"},{"召来凶凤","Boss_Feng"},{"召来烛龙","Boss_Zhulong"}}) do
            entry(rows,spec[1],nil,function() map:CallBoss(spec[2],map:RandomBronGrid()) end,nil,nil,"action")
        end
    end
    return rows
end

function mod:Flag(id)
    local w=CS.XiaWorld.World.Instance
    return {name="世界标志 #"..id,get=function() return number(w:GetFlag(id)) end,set=function(n) w:SetFlag(id,n) end,
        low=-2147483648,high=2147483647,kind="integer"}
end
function mod:Validate(row,text)
    if row.kind=="text" then
        if text=="" or #text>row.high*4 or text:find("[%c]") then return nil,"请输入有效名称" end
        return text
    end
    local n=tonumber(text)
    if not n or n~=math.floor(n) or n<row.low or n>row.high then
        return nil,("请输入 %s 到 %s 之间的整数"):format(row.low,row.high)
    end
    return n
end
