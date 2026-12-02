local sorter = GameMain:GetMod("MobileStorageSort")
local active, pending, host, button, shown, nextCheck
local title = "整理仓库"
local function num(v) return Lib.ToNumber(v) end
local function mapNow() return CS.XiaWorld.World.Instance.map end
local function storage(area, map)
    return map and area and area.map == map and area.def and num(area.def.IsStorage) > 0 and area
end
local function selected(map)
    local selectMode = CS.XiaWorld.UILogicMode_Select.Instance
    if not selectMode then return end
    local area = storage(selectMode.CurSelectArea, map)
    if area then return area end
    local list = selectMode.SelectThings
    if list and num(list.Count) > 1 then return end
    local thing = selectMode.CurSelectThing
    if thing and thing.IsValid and thing.map == map then
        local space = thing.ThingType == CS.XiaWorld.g_emThingType.Space and thing or thing.SpaceThing
        return space and storage(space.ParentArea, map)
    end
end
local function ground(map, s)
    return map.Things:GetThingAtGrid(num(s.Key), CS.XiaWorld.g_emThingType.Item)
end
local function free(map, s)
    local item = s.CurThing
    if ground(map,s) ~= item or map.Things:GetThingAtGrid(num(s.Key),CS.XiaWorld.g_emThingType.Building) then return false end
    local reserved = num(s.Lock.LockCount)
    if not item then return reserved == 0 and not s.LockThingDef end
    -- A stored object itself owns a space reservation. Only other owners represent pending work.
    return item.ThingType == CS.XiaWorld.g_emThingType.Item and item.IsValid and item.AtG and item.SpaceThing == s and not item.IsInRemote
       and not item.LockSelf and not item.CMDLock.IsLocked and num(item.FreeCount) == num(item.Count)
       and reserved == num(item.Count) and reserved == num(s.Lock:GetOwerCout(num(item.ID)))
end
local function placed(map,s,item)
    return item and item.IsValid and item.AtG and item.SpaceThing == s and s.CurThing == item
        and ground(map,s) == item and num(s.Lock:GetOwerCout(num(item.ID))) == num(item.Count)
end
local function lift(map, s, item)
    if not item then return end
    assert(s.CurThing == item and ground(map,s) == item, "仓库格已变动")
    local ok, why = pcall(item.PickUp,item)
    assert(not item.AtG and not s.CurThing and not ground(map,s), ok and "未能取出原堆" or why)
end
local function place(map, s, item)
    if not item then return end
    assert(item.IsValid and not item.AtG and not s.CurThing and free(map,s), "目标格已占用")
    local ok, why = pcall(s.PutInThing,s,item,false)
    assert(placed(map,s,item), ok and "未能放回仓库格" or why)
end
local function releasePartial(map, s, item)
    if s.CurThing ~= item and ground(map,s) ~= item then return end
    if item.AtG then pcall(item.PickUp, item) end
    -- PutInThing writes both pointers before setting AtG and reserving the tile.
    -- PickUp returns immediately for that partial state. PickOutThing clears it.
    if s.CurThing == item and not item.AtG then s:PickOutThing(num(item.Count)) end
    assert(not item.AtG and s.CurThing ~= item and ground(map,s) ~= item, "仓库格未能释放")
end
local function restore(map, s, item)
    if not item or placed(map,s,item) then return end
    pcall(place,map,s,item)
    if placed(map,s,item) then return end
    releasePartial(map,s,item)
    assert(not item.AtG and not s.CurThing and free(map,s), "原仓位已被占用")
    -- Restoring through the stock ground callback also calls PutInThing(fromdrop=true).
    item:SetPostion(num(s.Key), false, true, true, true)
    assert(placed(map,s,item), "无法在原仓位恢复物品 "..num(item.ID))
end
local function swap(map, a, b)
    local first, second = a.CurThing, b.CurThing
    assert(free(map,a) and free(map,b), "格子已被搬运任务占用")
    local ok, why = pcall(function()
        lift(map,a,first); lift(map,b,second)
        place(map,a,second); place(map,b,first)
    end)
    if ok then return end
    -- Restore the actual objects, including their quality, qi and inventory reservations.
    local failures={}
    for _,pair in ipairs({{a,first},{b,second}}) do
        local cur = pair[1].CurThing or ground(map,pair[1])
        if cur and (cur == first or cur == second) and not (cur == pair[2] and placed(map,pair[1],cur)) then
            local undone, err = pcall(releasePartial,map,pair[1],cur)
            if not undone then failures[#failures+1]=tostring(err) end
        end
    end
    for _,pair in ipairs({{a,first},{b,second}}) do
        local restored, err = pcall(restore,map,pair[1],pair[2])
        if not restored then failures[#failures+1]=tostring(err) end
    end
    if #failures>0 then error(tostring(why).."\n恢复仓位："..table.concat(failures," / "),0) end
    error(why,0)
end
local function sortArea(area)
    local map = mapNow()
    assert(storage(area,map), "请点当前地图内的仓库")
    local slots, rows, locations = {}, {}, {}
    local list = area.m_lisSpace
    local excluded = 0
    for i = 0, num(list.Count)-1 do
        local s = list[i]
        if s and s.ParentArea == area and free(map,s) then
            slots[#slots+1] = s
            local item = s.CurThing
            if item then
                locations[item] = s
                rows[#rows+1] = {item=item, num(item.def.Rate), item.def.Name, num(item.YouPower),
                                num(item.LingPower), -num(item.Count), num(s.Key)}
            end
        else excluded = excluded + 1 end
    end
    table.sort(slots,function(a,b) return num(a.Key)<num(b.Key) end)
    table.sort(rows,function(a,b)
        for k=1,6 do if a[k] ~= b[k] then return a[k]<b[k] end end
        return false
    end)
    local swaps=0
    for i,row in ipairs(rows) do
        local dest, src = slots[i], locations[row.item]
        if dest ~= src then
            local displaced = dest.CurThing
            assert(src.CurThing == row.item, "物品位置已变化")
            swap(map,dest,src)
            if displaced then locations[displaced]=src end
            locations[row.item], swaps = dest, swaps+1
        end
    end
    return string.format("已整理 %d 堆物品，调换 %d 次。跳过 %d 个占用格。", #rows, swaps, excluded)
end
local function run(area)
    local ok, message = pcall(sortArea,area)
    world:ShowMsgBox(ok and message or "整理已停止。\n"..tostring(message),title)
end
local function connector()
    local w = GameMain:GetMod("Windows"):GetWindow("ModListWindow")
    if w then w:Hide() end
    pending = mapNow()
end
local function pick(map)
    local area = selected(map)
    if area then run(area); return end
    local function at(m,k)
        if m ~= map or m ~= mapNow() then return end
        local s=m.Things:GetThingAtGrid(k,CS.XiaWorld.g_emThingType.Space)
        return s and storage(s.ParentArea,m)
    end
    world:EnterUILuaMode("TableCtrl",{KC="InLight", HeadMsg="点要整理的仓库里任意一格",Self=sorter,
        Check=function(_,m,k) return not not at(m,k),"请点仓库地格" end,
        Apply=function(_,m,k) local area=at(m,k); if area then run(area) end end})
end
local function register(self)
    local menu = GameMain:GetMod("Jai_HotkeyAdapter",true)
    if menu and type(menu.register)=="function" and menu ~= self.menu then
        menu:register("仓库",title,connector)
        self.menu=menu
    end
end
function sorter:OnInit() register(self) end
function sorter:OnEnter() active,nextCheck=true,nil; register(self) end
function sorter:OnLeave()
    active,pending,shown=false,nil,nil
    if button and not button.isDisposed then button:Dispose() end
    host,button=nil,nil
end
local function update()
    local map=mapNow()
    if pending then
        local requested=pending
        pending=nil
        if requested==map then pick(map) end
    end
    local selectMode=CS.XiaWorld.UILogicMode_Select.Instance
    local area=selected(map)
    local game=CS.Wnd_GameMain.Instance
    local ui=game and game.UIInfo
    local logic=CS.XiaWorld.UILogicMgr.Instance
    if area and logic and logic:GetCurMode() ~= selectMode then area=nil end
    shown=area
    if not area or not ui then
        if button and not button.isDisposed then button.visible=false end
        return
    end
    if host~=ui or not button or button.isDisposed then
        if button and not button.isDisposed then button:Dispose() end
        local ok,obj=pcall(UIPackage.CreateObjectFromURL,"ui://ncbwb41mv6076")
        button=ok and obj and obj.asButton or nil
        if not button then
            if ok and obj then obj:Dispose() end
            button=UIPackage.CreateObject("Jai_HotkeyAdapter","OpenButton")
            button:GetChild("background"):SetSize(140,48)
            button:GetChild("icon").visible=false
            local label=button:GetChild("title")
            label:SetXY(0,0)
            label:SetSize(140,48)
        end
        host=ui
        local b=button
        ui:AddChild(b)
        b.title=title
        b:SetSize(140,48)
        b.onClick:Add(function()
            if active and b==button and shown and shown==selected(mapNow()) then run(shown) end
        end)
    end
    -- Leave the middle of the action bar free for the selected stack's split button.
    button:SetXY(math.max(0,ui.width/2-button.width*1.6),math.max(0,ui.height-185))
    button.visible=true
end
function sorter:OnRender()
    if not active then return end
    local now=CS.UnityEngine.Time.realtimeSinceStartup
    if type(now)=="number" then
        if not pending and nextCheck and now<nextCheck and now>=nextCheck-0.25 then return end
        nextCheck=now+0.25
    end
    local ok,err=pcall(update)
    if not ok and self.lastError~=tostring(err) then
        self.lastError=tostring(err)
        print("[MobileStorageSort] "..self.lastError)
    end
end
