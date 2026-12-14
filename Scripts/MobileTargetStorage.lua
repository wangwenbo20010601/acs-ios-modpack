local target = GameMain:GetMod("ACSMobileTargetStorage")
local x = CS.XiaWorld
local button,pane,nextCheck

local function number(value)
    if type(value)=="userdata" then return Lib.ToNumber(value) end
    return tonumber(value)
end

local function activeRing()
    local state = x.World.Instance
    local map = state and state.map
    local ring = map and map.SpaceRing
    if ring and ring.CanUse then return ring end
end

local function targetPane()
    local cls = CS.Wnd_GameMain
    local hud = cls and cls.HasInstance~=false and cls.Instance
    local search = hud and hud.SearchMainPanel
    local panel = search and search.UIInfo
    if search and search.isShowing and panel and not panel.isDisposed and panel.visible then
        return panel,search
    end
end

local function inventory(ring)
    local stock = {}
    local function add(id,count)
        count = number(count)
        if type(id)=="string" and count and count>0 then stock[id]=count end
    end
    if not pcall(function() ring:ForeachItemInStorage(add) end) then
        stock = {}
        local definitions = x.ThingMgr.RemoteItemType:GetEnumerator()
        while definitions:MoveNext() do
            local id = definitions.Current.Key
            add(id,ring:GetItemCount(id))
        end
    end
    return stock
end

-- The native food counter sums ground quantities for these exact labels.
-- FoodCount is nutrition, not a number of items. Never add remote stock to
-- GetItemLableCount / GetItemCountByLable: both already include it.
local foodLabels={"Food","Ingredient","Meat"}
local view

local function groundCount(warehouse,tag)
    local data=warehouse:GetItemLableData(tag)
    if data==nil then return 0 end
    return number(data[0])
end

local function countOf(fn,owner,key)
    if fn and owner and key then
        local ok,value=pcall(fn,owner,key)
        if ok then return number(value) end
    end
end

local function foodCounts(ring)
    local warehouse=x.World.Instance.Warehouse
    local helper=world or WorldLua
    local stored,meals,total=0,0,0
    for _,name in ipairs(foodLabels) do
        local tag=x.g_emItemLable and x.g_emItemLable[name]
        local here=warehouse and warehouse.GetItemLableData and countOf(groundCount,warehouse,tag)
        local remote=countOf(ring.GetLabelCount,ring,tag)
        local combined=here and remote and here+remote
            or countOf(warehouse and warehouse.GetItemLableCount,warehouse,tag)
            or countOf(helper and helper.GetItemCountByLable,helper,name)
        if not combined then return end
        total=total+combined
        if not remote and here then remote=combined-here end
        if stored and remote and remote>=0 and remote<=combined then
            stored=stored+remote
            if name=="Food" then meals=remote end
        else
            stored=nil
        end
    end
    local detail="食物合计 "..total
    if stored then
        detail=detail.."\n地面 "..(total-stored).."    小乾坤界 "..stored
            .."\n界内成品 "..meals.."    界内食材（含肉类） "..(stored-meals)
    end
    return total,detail,stored
end

local function detach()
    local old=view
    view=nil
    if not old or not old.node or old.node.isDisposed then return end
    local node=old.node
    if old.tap then node.onClick:Remove(old.tap) end
    if old.enableTap then node.touchable=false end
    if node.tooltips==old.detail then node.tooltips=old.tip end
    if node.title==old.shown then node.title=old.base end
end

local function showFood(v)
    local node=v.node
    if not node or node.isDisposed then return end
    local total,detail,stored=foodCounts(v.ring)
    if not total then return end
    if stored then v.base=tostring(total-stored) end
    v.shown,v.detail=tostring(total),detail
    if node.title~=v.shown then node.title=v.shown end
    if node.tooltips~=detail then node.tooltips=detail end
    if not v.tap and node.onClick then
        v.tap=function()
            if view~=v or targetPane()~=v.panel or activeRing()~=v.ring then return end
            local ok,_,text=pcall(foodCounts,v.ring)
            local game=world or WorldLua
            if ok and text and game then game:ShowMsgBox(text,"食物储量") end
        end
        node.onClick:Add(v.tap)
        if node.touchable==false then node.touchable=true;v.enableTap=true end
    end
    return stored
end

local function field(obj,key)
    local ok,value=pcall(function() return obj[key] end)
    if ok and value~=nil then return value end
    if xlua and xlua.access then
        ok,value=pcall(xlua.access,obj,key)
        if ok then return value end
    end
end

-- The main search list recycles its cells. data is the zero-based logical
-- index, not a thing ID. The separate selected-quantity list is untouched.
local function iconId(url)
    if type(url)=="string" then return tonumber(url:match("^thingid://(%d+)$")) end
end

local function syncRow(v,row,source,flat)
    if not row or row.isDisposed or row.visible==false then return end
    local location=row.m_PlaceState
    if not location or number(location.selectedIndex)~=1 then return end
    local button=row.m_n172
    local label=button and button.m_n176
    if not label then return end
    local id=iconId(button.icon) or iconId(button.m_icon and button.m_icon.url)
    local index=number(row.data)
    local item
    if source and index and index>=0 and index<(number(source.Count) or 0) then
        local entry=source[index]
        if flat then
            item=entry
        elseif entry and entry.inremotestorage and entry.Things and number(entry.Things.Count)>0 then
            item=entry.Things[0]
        end
    end
    -- Some mobile builds only expose the bound icon, including flat searches.
    if id and (not item or number(item.ID)~=id) then
        item=x.ThingMgr.Instance:FindThingByID(id)
        if not item or not item.IsInRemote then return end
    end
    if not item or item.IsInRemote==false or not item.def then return end
    local count=number(v.ring:GetItemCount(item.def.Name))
    if not count or count<0 then return end
    local text=item:GetName().."("..count..")"
    if label.text~=text then label.text=text end
end

local function stockKindsChanged(v,stored)
    local previous=v.stock
    if previous and v.stored==stored and not v.dirty then return false end
    local ok,stock=pcall(inventory,v.ring)
    v.dirty,v.stored=false,stored
    if not ok then return false end
    v.stock=stock
    if not previous then return false end
    for id in pairs(previous) do if not stock[id] then return true end end
    for id in pairs(stock) do if not previous[id] then return true end end
    return false
end

local function syncList(v,search,stored)
    local list=v.panel.m_n163
    if not list or list.isDisposed or list.visible==false then return end
    local kind=field(search,"type")
    -- Rebuild only if result membership can have changed. Do not disturb a
    -- drag, a pending command, the search input or the selected-quantity list.
    if kind=="Food" and number(field(search,"Select"))==0 and search.UpdateList then
        local scroll=list.scrollPane
        if not (scroll and scroll.isDragged) and stockKindsChanged(v,stored) then
            local offset=scroll and scroll.posY
            search:UpdateList()
            if offset and scroll.posY~=offset then scroll:SetPosY(offset,false) end
        end
    else
        v.stock=nil
    end
    local flat=kind=="None"
    local source=field(search,flat and "things" or "groups")
    for i=0,number(list.numChildren)-1 do
        local row=list:GetChildAt(i)
        pcall(syncRow,v,row,source,flat)
    end
end

local function syncNative(panel,search,ring)
    if view and (view.panel~=panel or view.ring~=ring or view.node~=panel.m_n180) then
        if panel and view.panel==panel and not ring and view.node and not view.node.isDisposed then
            -- A portal may stop working during the same tick as a withdrawal.
            local ground=0
            for _,name in ipairs(foodLabels) do
                local n=countOf(groundCount,x.World.Instance.Warehouse,x.g_emItemLable and x.g_emItemLable[name])
                if not n then ground=nil;break end
                ground=ground+n
            end
            if ground then view.base=tostring(ground) end
        end
        detach()
    end
    if not panel or not ring then return end
    if not view then
        local node=panel.m_n180
        view={panel=panel,ring=ring,node=node,base=node and node.title,tip=node and node.tooltips,dirty=true}
    end
    local ok,stored=pcall(showFood,view)
    syncList(view,search,ok and stored or nil)
end

local function foodLabel(id)
    local def=x.ThingMgr.Instance:GetDef(x.g_emThingType.Item,id,false)
    local label=def and def.Item and def.Item.Lable
    if not label or not x.g_emItemLable then return true end
    for _,name in ipairs(foodLabels) do
        if label==x.g_emItemLable[name] then return true end
    end
    return false
end

local function stockChanged(_,_,args)
    if not view or not view.stock or view.dirty then return end
    -- Warehouse events also fire for ordinary ground stacks.
    local id=args and args[0]
    if type(id)=="string" then
        local count=countOf(view.ring.GetItemCount,view.ring,id)
        if count then
            if (count>0)==(view.stock[id]~=nil) then return end
            local ok,food=pcall(foodLabel,id)
            if ok and not food then
                view.stock[id]=count>0 and count or nil
                return
            end
        end
    end
    view.dirty=true
end

function target:OnEnter()
    local event=x.g_emEvent and x.g_emEvent.WarehouseItemChange
    if event then GameMain:GetMod("_Event"):RegisterEvent(event,stockChanged,self) end
end

local function title(id)
    local def = x.ThingMgr.Instance:GetDef(x.g_emThingType.Item,id,false)
    local name = def and def.ThingName
    return type(name)=="string" and name~="" and name or id
end

function target:Open(panel,ring,query,offset)
    if targetPane()~=panel or activeRing()~=ring then return end
    local menu = GameMain:GetMod("ACSMobileScrollMenu",true)
    if not menu then return end
    local rows = {}
    for id,count in pairs(inventory(ring)) do
        local name = title(id)
        rows[#rows+1] = {id=id,name=name,label=name.."  ×"..count,search=name.." "..id}
    end
    table.sort(rows,function(a,b) return a.name==b.name and a.id<b.id or a.name<b.name end)
    local function valid() return activeRing()==ring and targetPane()==panel end
    local function viewNative()
        if not valid() then return end
        local portal = ring:GetFirstWorkThing()
        local cls = CS.Wnd_RemoteStorage
        if portal and cls then
            menu:Close(self)
            cls.Instance:ShowStorage(portal)
        end
    end
    menu:Show(self,{
        title="目标 · 乾坤界库存",rows=rows,active=valid,pause=false,
        searchable=true,query=query,offset=offset,searchPrompt="搜索界内食物、药品和材料",
        actions={{label="刷新",run=function(q,y) self:Open(panel,ring,q,y) end},
                 {label="打开乾坤界",run=viewNative}},
        choose=function(row,q,y)
            if not valid() then return end
            local count = math.max(0,number(ring:GetItemCount(row.id)) or 0)
            menu:Show(self,{title=row.name,active=valid,pause=false,rows={
                {id=row.id,label="乾坤界现有  ×"..count},
                {id="view",label="打开乾坤界"},
            },choose=function(detail) if detail.id=="view" then viewNative() end end,
            back=function() self:Open(panel,ring,q,y) end})
        end
    })
end

local function remove()
    if button and not button.isDisposed then button:Dispose() end
    button,pane = nil,nil
end

local function update()
    local panel,search = targetPane()
    local ring = activeRing()
    syncNative(panel,search,ring)
    local anchor = panel and panel.m_n177
    if not anchor or not ring then remove();return end
    if not button or button.isDisposed or panel~=pane then
        remove()
        local gui = CS.FairyGUI
        local widget = gui.UIPackage.CreateObject("InGame","WndBnt3").asButton
        widget.name,widget.title = "ACSTargetStorage","界内库存"
        widget.tooltips = "用当前关键词查找乾坤界的食物、药品和材料。"
        widget.onClick:Add(function()
            local current = activeRing()
            if current and targetPane()==panel then
                local input = panel.m_F
                target:Open(panel,current,input and input.title or "")
            end
        end)
        panel:AddChild(widget)
        button,pane = widget,panel
    end
    local width = math.min(105,math.max(70,anchor.width*1.15))
    local left = anchor.x+anchor.width+3
    if left+width>panel.width then left=math.max(0,anchor.x-width-3) end
    button:SetSize(width,32)
    button:SetXY(left,anchor.y+math.max(0,(anchor.height-32)/2))
end

function target:OnRender()
    local now = CS.UnityEngine.Time.realtimeSinceStartup
    if nextCheck and now<nextCheck and now>=nextCheck-0.25 then return end
    nextCheck = now+0.25
    local ok,err = pcall(update)
    if not ok and self.lastError~=tostring(err) then
        self.lastError=tostring(err)
        print("[目标 · 乾坤界库存] "..self.lastError)
    end
end

function target:OnLeave()
    nextCheck = nil
    local event=x.g_emEvent and x.g_emEvent.WarehouseItemChange
    if event then GameMain:GetMod("_Event"):UnRegisterEvent(event,self) end
    detach()
    remove()
end
