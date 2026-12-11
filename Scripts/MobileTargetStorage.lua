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
        return panel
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
        searchable=true,query=query,offset=offset,searchPrompt="搜索界内药品和材料",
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
    local panel,ring = targetPane(),activeRing()
    local anchor = panel and panel.m_n177
    if not anchor or not ring then remove();return end
    if not button or button.isDisposed or panel~=pane then
        remove()
        local gui = CS.FairyGUI
        local widget = gui.UIPackage.CreateObject("InGame","WndBnt3").asButton
        widget.name,widget.title = "ACSTargetStorage","界内库存"
        widget.tooltips = "用当前关键词查找乾坤界的药品、材料和已收录物品。"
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
    remove()
end
