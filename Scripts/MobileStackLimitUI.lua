local ui=GameMain:GetMod("ACSStackLimitUI")
local title="设置堆叠上限"
local active,request,pending,registered
local multiple={}

local function n(value) return type(value)=="number" and value or Lib.ToNumber(value) end
local function currentMap()
    local worldType=CS.XiaWorld.World
    local w=worldType and worldType.Instance
    if w and not (GameMain.IsLoading and GameMain:IsLoading()) then return w.map end
end
local function selection()
    local picker=CS.XiaWorld.UILogicMode_Select
    local mode=picker and picker.Instance
    local list=mode and mode.SelectThings
    if list then
        local count=n(list.Count)
        if count>1 then return multiple end
        if count==1 then return list[0] end
        return nil
    end
    return mode and mode.CurSelectThing
end
local function ground(t,map)
    local kind=CS.XiaWorld.g_emThingType.Item
    return t and t~=multiple and t.IsValid and t.AtG and t.map==map and t.ThingType==kind
        and map.Things:GetThingAtGrid(n(t.Key),kind)==t
end
local function message(s) world:ShowMsgBox(s,title) end
local function finish(r,msg)
    if request~=r then return end
    request,pending=nil,nil
    if msg then message(msg) end
end
local function ready(r)
    if not active or request~=r then return false end
    if currentMap()~=r.map then finish(r); return false end
    local now=selection()
    -- Opening a connector or an input window can clear the map selection.
    -- A new, explicit selection still supersedes the one behind this dialog.
    if now and now~=r.anchor then
        finish(r,pending and "地图上的选择已变更，请重新打开设置。" or nil)
        return false
    end
    return true
end
local function later(r,action)
    if request==r then pending={r=r,action=action} end
end
local function choose(r,caption,labels,action)
    local used=false
    world:ShowSelectBox(caption,labels,1,1,function(rows)
        if used or request~=r then return end
        used=true
        if not rows or n(rows.Count)~=1 then finish(r);return end
        local i=n(rows[0])+1
        if labels[i] then later(r,function()action(i)end) end
    end)
end
local function label(item) return item.def.ThingName or item.def.Name end
local edit,listTypes

listTypes=function(r)
    local mgr=CS.XiaWorld.ThingMgr.Instance
    local items=mgr:GetThingList(CS.XiaWorld.g_emThingType.Item)
    local types,seen={},{}
    -- Wheat is a normal game definition and can be configured before the first harvest.
    if r.core:GetLimit("Item_Wheat") then
        types[1]={name="Item_Wheat",label="小麦"}
        seen.Item_Wheat=true
    end
    for i=0,n(items.Count)-1 do
        local item=items[i]
        if ground(item,r.map) then
            local name=item.def.Name
            if not seen[name] and r.core:GetLimit(item) then
                seen[name]=true
                types[#types+1]={name=name,label=label(item)}
            end
        end
    end
    if #types==0 then finish(r,"当前地图没有可设置堆叠上限的物品。");return end
    table.sort(types,function(a,b)
        if a.name==b.name then return false end
        if a.name=="Item_Wheat" or b.name=="Item_Wheat" then return a.name=="Item_Wheat" end
        if a.label==b.label then return a.name<b.name end
        return a.label<b.label
    end)
    local labels,labelCounts={},{}
    for _,row in ipairs(types) do labelCounts[row.label]=(labelCounts[row.label] or 0)+1 end
    for i,row in ipairs(types) do
        labels[i]=labelCounts[row.label]>1 and (row.label.."（"..row.name.."）") or row.label
    end
    choose(r,"选择要调整的物品种类",labels,function(i)edit(r,types[i].name,labels[i])end)
end

edit=function(r,target,name)
    local function validTarget()
        if type(target)~="string" and not ground(target,r.map) then
            finish(r,"原物品已被搬走或移除，请重新选择。")
            return false
        end
        return true
    end
    if not validTarget() then return end
    local cap=r.core:GetLimit(target)
    if not cap then finish(r,"这种物品不能设置堆叠上限。");return end
    local function apply(value)
        if not validTarget() then return end
        local ok,reason=r.core:SetLimit(target,value)
        finish(r,reason or (ok and "堆叠上限已更新。" or "堆叠上限未能更新。"))
    end
    local function custom()
        local used=false
        CS.Wnd_Message.Show(name.."的堆叠上限（1 至 9999）",2,function(value)
            if used or request~=r then return end
            used=true
            if value==nil then finish(r);return end
            local text=tostring(value):match("^%s*(.-)%s*$")
            local limit=text:match("^%d+$") and tonumber(text)
            later(r,function()
                if not limit or limit<1 or limit>9999 then
                    finish(r,"请输入 1 至 9999 的整数。")
                else apply(limit) end
            end)
        end,true,title,1,0,tostring(cap))
    end
    local options={"输入自定义上限","设为 9999","恢复默认上限","选择其他物品"}
    choose(r,name.." · 当前上限 "..tostring(cap).."（同类物品共用）",options,function(i)
        if i==1 then custom()
        elseif i==2 then apply(9999)
        elseif i==3 then apply(nil)
        else listTypes(r) end
    end)
end

function ui:Open()
    if not active then return end
    local map=currentMap()
    if not map then message("请先进入游戏地图。"); return end
    local core=GameMain:GetMod("ACSStackLimits",true)
    if not core or type(core.GetLimit)~="function" then message("堆叠设置尚未就绪，请重新打开模组。");return end
    local r={map=map,anchor=selection(),core=core}
    request,pending=r,nil
    local windows=GameMain:GetMod("Windows",true)
    local picker=windows and windows:GetWindow("ModListWindow")
    if picker and picker.window and picker.window.isShowing then picker:Hide() end
    later(r,function()
        if ground(r.anchor,map) and core:GetLimit(r.anchor) then edit(r,r.anchor,label(r.anchor))
        else listTypes(r) end
    end)
end
local function register()
    local menu=GameMain:GetMod("Jai_HotkeyAdapter",true)
    if menu and type(menu.register)=="function" and registered~=menu then
        menu:register("物品工具",title,function() ui:Open() end)
        registered=menu
    end
end
function ui:OnInit() register() end
function ui:OnEnter() active=true;request,pending=nil,nil;register() end
function ui:OnLoad() request,pending=nil,nil end
function ui:OnSyncLoad() request,pending=nil,nil end
function ui:OnLeave() active,request,pending=false,nil,nil end
function ui:OnRender()
    if not active or not request then return end
    local r=request
    local ok,err=pcall(function()
        if not ready(r) then return end
        local task=pending
        if task and task.r==r then
            pending=nil
            task.action()
        end
    end)
    if not ok then
        print("[ACSStackLimitUI] "..tostring(err))
        finish(r,"当前版本未能打开或应用堆叠设置。")
    end
end
