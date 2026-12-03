local menu = GameMain:GetMod("ACSMobileScrollMenu")
local current
local rowHeight, gap = 46, 4

local function make(name)
    return CS.FairyGUI.UIPackage.CreateObject("InGame", name)
end

local function place(obj,x,y,w,h)
    obj:SetXY(x,y)
    obj:SetSize(w,h)
end

local function active(v)
    return current == v and (not v.page.active or v.page.active())
end

local function close(v)
    if current == v then current = nil end
    if v.clock then
        local clock = v.clock
        v.clock = nil
        -- The previous Unity manager can already be gone on scene exit.
        pcall(function() clock:Play(0,true) end)
    end
    if v.win and not v.win.isDisposed then
        if v.win.isShowing then v.win:Hide() end
        v.win:Dispose()
    end
end

function menu:Close(owner)
    if current and current.owner == owner then close(current) end
end

function menu:Position(owner)
    if current and current.owner == owner then
        return current.query, current.scroller.posY
    end
    return "",0
end

local function invoke(v, fn, ...)
    local ok,err = pcall(fn,...)
    if not ok then world:ShowMsgBox(tostring(err),v.page.title) end
end

local function canTap(v)
    return active(v) and v.win.isShowing and CS.FairyGUI.GRoot.inst:GetTopWindow()==v.win
end

local function tap(v,button,action)
    local pressedPage
    button.onTouchBegin:Add(function() pressedPage=v.page end)
    button.onClick:Add(function()
        local page=pressedPage
        pressedPage=nil
        if canTap(v) and (not page or v.page==page) then action() end
    end)
end

local function requestClose(v)
    if not active(v) then return end
    local page = v.page
    local fn = page.close or page.back
    if fn then invoke(v,fn,v.query,v.scroller.posY) end
    if current == v and v.page == page then close(v) end
end

local function style(field)
    local gui=CS.FairyGUI
    field.autoSize,field.singleLine = gui.AutoSizeType.Shrink,true
    field.verticalAlign = gui.VertAlignType.Middle
end

local function texture(def)
    local ok,path = pcall(function() return def:GetTexPath(0) end)
    if ok and type(path)=="string" and path~="" then return path end
    if type(def.TexPath)=="string" then
        local first=def.TexPath:match("^%s*([^;]+)")
        if first then return first:gsub("\\","/"):match("^%s*(.-)%s*$") end
    end
end

local function iconFor(v, slot, row)
    local def=row.iconDef
    if not def and v.page.iconDef then def=v.page.iconDef(row) end
    if not def then return false end
    local path=v.paths[def]
    if path==nil then
        path=texture(def) or false
        v.paths[def]=path
    end
    if not path then return false end
    if not slot.icon then
        local gui=CS.FairyGUI
        local loader=gui.UIObjectFactory.NewObject(gui.ObjectType.Loader).asLoader
        slot.icon=loader
        loader.name,loader.touchable,loader.visible="ACSScrollIcon",false,false
        loader.fill=gui.FillType.Scale
        place(loader,6,4,rowHeight-8,rowHeight-8)
        slot.btn:AddChild(loader)
    end
    slot.icon.url=path
    slot.icon.color=def.Color or CS.UnityEngine.Color.white
    slot.icon.visible=true
    return true
end

local function newSlot(v)
    local button=make("ItemTextOnly_help").asButton
    local slot={btn=button,field=button:GetTextField()}
    v.content:AddChild(button)
    style(slot.field)
    slot.field.align=CS.FairyGUI.AlignType.Left
    button.onTouchBegin:Add(function()
        if active(v) then
            v.gesture={slot=slot,row=slot.row,generation=v.generation,y=v.scroller.scrollingPosY}
        end
    end)
    button.onClick:Add(function()
        local press=v.gesture
        v.gesture=nil
        if not canTap(v) or not slot.row or not button.visible then return end
        if press and (press.slot~=slot or press.row~=slot.row or press.generation~=v.generation or press.moved) then return end
        invoke(v,v.page.choose,slot.row,v.query,v.scroller.posY)
    end)
    return slot
end

local function bind(v,slot,row,x,y)
    local button,width=slot.btn,v.cellWidth
    if slot.x~=x or slot.y~=y or slot.width~=width then
        place(button,x,y,width,rowHeight)
        slot.x,slot.y=x,y
    end
    button.visible=true
    if slot.row==row and slot.width==width and slot.generation==v.generation then return end
    slot.row,slot.width,slot.generation=row,width,v.generation
    button.title=row.label
    if slot.icon then slot.icon.visible=false end
    local ok,painted=pcall(iconFor,v,slot,row)
    local left=ok and painted and rowHeight+3 or 10
    if slot.icon and not (ok and painted) then
        slot.icon.visible=false
        pcall(function() slot.icon.url=nil end)
    end
    place(slot.field,left,0,math.max(1,width-left-7),rowHeight)
end

-- Keep only the viewport and its two overscan lines alive. The tiny extent
-- object gives the native ScrollPane its complete, touch-scrollable height.
local function visibleRows(v, y)
    if v.updating or current~=v or not v.matches then return end
    local scroll=v.scroller
    local gesture=v.gesture
    if gesture and math.abs(y-gesture.y)>6 then gesture.moved=true end
    local inner=math.max(1,math.floor(scroll.viewWidth))
    local cols=v.page.grid and math.max(1,math.min(5,math.floor((inner+gap)/174))) or 1
    v.viewportWidth=inner
    v.cellWidth=math.max(1,math.floor((inner-(cols-1)*gap)/cols))
    local pitch=rowHeight+gap
    local lines=math.ceil(#v.matches/cols)
    local height=math.max(1,lines*pitch-gap)

    -- Invisible FairyGUI children may still contribute to native bounds.
    local first=math.max(0,math.floor(math.min(y,math.max(0,height-scroll.viewHeight))/pitch)-1)
    local last=math.min(lines-1,first+math.ceil(scroll.viewHeight/pitch)+2)
    if first==v.first and last==v.last and cols==v.cols and v.cellWidth==v.renderWidth and v.drawn==v.generation then return end
    v.first,v.last,v.cols,v.renderWidth,v.drawn=first,last,cols,v.cellWidth,v.generation
    v.updating=true
    v.extent:SetXY(0,height-1)
    local used=0
    for index=first*cols+1, math.min(#v.matches,(last+1)*cols) do
        used=used+1
        local slot=v.slots[used]
        if not slot then slot=newSlot(v);v.slots[used]=slot end
        bind(v,slot,v.matches[index],((index-1)%cols)*(v.cellWidth+gap),math.floor((index-1)/cols)*pitch)
    end
    for i=used+1,#v.slots do
        local slot=v.slots[i]
        if slot.btn.visible then
            slot.row=nil
            slot.btn.visible=false
            slot.btn:SetXY(0,0)
            slot.x,slot.y=nil,nil
        end
    end
    v.content:EnsureBoundsCorrect()
    v.updating=false
end

local function filter(v,offset)
    local q=(v.page.searchable and v.search.text or "") or ""
    v.query=q
    local needle=q:lower()
    local matches={}
    for _,row in ipairs(v.page.rows) do
        local found=needle==""
        if not found then
            if row.search~=nil then found=tostring(row.search):lower():find(needle,1,true)
            else found=row.label:lower():find(needle,1,true) or tostring(row.id or ""):lower():find(needle,1,true) end
        end
        if found then matches[#matches+1]=row end
    end
    v.matches=matches
    v.generation=v.generation+1
    v.empty.visible=#matches==0
    v.clear.grayed=q==""
    visibleRows(v,offset or 0)
    v.scroller:SetPosY(offset or 0,false)
end

local function bounds()
    local root=CS.FairyGUI.GRoot.inst
    local screen=CS.UnityEngine.Screen
    if screen and screen.width>0 and screen.height>0 then
        local a=screen.safeArea
        if a and a.width>0 and a.height>0 then
            return math.floor(a.x*root.width/screen.width),math.floor((screen.height-a.y-a.height)*root.height/screen.height),
                math.floor(a.width*root.width/screen.width),math.floor(a.height*root.height/screen.height)
        end
    end
    return 0,0,math.floor(root.width),math.floor(root.height)
end

local function layout(v,x,y,w,h)
    local page=v.page
    v.x,v.y,v.w,v.h=x,y,w,h
    local width=math.min(page.grid and w or 760,math.max(1,w-20))
    local height=math.min(page.grid and h or 595,math.max(1,h-22))
    v.win:SetSize(width,height)
    v.pane:SetSize(width,height)
    place(v.frame,0,0,width,height)
    place(v.title,64,18,math.max(1,width-128),33)
    if v.xButton then place(v.xButton,width-54,4,45,40) end
    v.win:SetXY(x+math.floor((w-width)/2),y+math.floor((h-height)/2))
    local left,top=16,math.min(59, math.floor(height/6))
    local controls=page.actions or {}
    local hasCommands=#controls>0
    local toolbarH=math.max(26,math.min(38, math.floor(height/8)))
    -- Return/search occupy the first row. Extra actions use their own strip.
    local backW=math.min(96,math.floor(width/4))
    place(v.back,left,top,backW,toolbarH)
    v.back.visible=page.back~=nil
    local start=page.back and left+backW+6 or left
    v.searchBar.visible,v.clear.visible=page.searchable==true,page.searchable==true
    if page.searchable then
        local cw=math.min(70,math.floor(width/5))
        local bw=math.max(1,width-start-left-cw-6)
        place(v.searchBar,start,top,bw,toolbarH)
        place(v.search,8,0,math.max(1,bw-16),toolbarH)
        place(v.clear,start+bw+6,top,cw,toolbarH)
    end
    if page.back or page.searchable then top=top+toolbarH+5 end
    if hasCommands then
        local cw=math.max(1,math.floor((width-2*left-(#controls-1)*gap)/#controls))
        for i,action in ipairs(controls) do
            local btn=v.commands[i]
            if not btn then
                btn=make("WndBnt3").asButton
                v.pane:AddChild(btn)
                local index=i
                tap(v,btn,function()
                    if v.page.actions and v.page.actions[index] then
                        invoke(v,v.page.actions[index].run,v.query,v.scroller.posY)
                    end
                end)
                v.commands[i]=btn
            end
            btn.title,btn.visible=action.label,true
            place(btn,left+(i-1)*(cw+gap),top,cw,toolbarH)
        end
        top=top+toolbarH+5
    end
    for i=#controls+1,#v.commands do v.commands[i].visible=false end
    v.note.visible=page.notice~=nil and page.notice~=""
    if v.note.visible then
        v.note.text=page.notice
        place(v.note,left,top,width-2*left,toolbarH)
        top=top+toolbarH+3
    end
    local bottom=math.max(1,height-top-15)
    place(v.background,left-4,top-2,width-2*left+8,bottom+4)
    place(v.content,left,top,math.max(1,width-2*left),bottom)
    place(v.empty,left,top,math.max(1,width-2*left),math.min(bottom,46))
end

local function build(v)
    local gui=CS.FairyGUI
    v.win=gui.Window()
    local pane=make("WindowSelectCommon").asCom
    v.pane,v.win.contentPane=pane,pane
    v.win.modal=true
    for i=0,pane.numChildren-1 do
        local c=pane:GetChildAt(i)
        -- These three stock controls belong to the authored n40 GGroup.
        -- Detach them before hiding the stock layout and its controller rows.
        if c.name=="frame" or c.name=="n30" or c.name=="n34" then c.group=nil end
        c.visible=c.name=="frame" or c.name=="n30"
    end
    v.frame=pane:GetChild("frame").asCom
    v.title=v.frame:GetChild("title")
    style(v.title)
    v.title.align=gui.AlignType.Center
    v.background=pane:GetChild("n30")
    v.xButton=v.frame:GetChild("n5") or v.frame:GetChild("closeButton")
    if v.xButton then v.xButton.onClick:Add(function() requestClose(v) end) end
    v.content=make("RichTextHelp").asCom
    v.content.name,v.content.opaque="ACSScrollContent",true
    pane:AddChild(v.content)
    v.content:GetChild("title").visible=false
    v.scroller=assert(v.content.scrollPane,"未找到游戏滚动区域")
    v.scroller.touchEffect=true
    v.extent=gui.GComponent()
    v.extent.name,v.extent.touchable="ACSScrollExtent",false
    v.extent:SetSize(1,1)
    v.content:AddChild(v.extent)
    v.searchBar=make("InputTextField").asCom
    v.searchBar.name="ACSScrollSearch"
    pane:AddChild(v.searchBar)
    local dice=v.searchBar:GetChild("n2")
    if dice then dice.visible=false end
    v.search=v.searchBar:GetChild("title").asTextInput
    v.search.promptText="搜索"
    v.search.onChanged:Add(function() if active(v) and not v.changing then filter(v,0) end end)
    v.back=make("WndBnt3").asButton
    v.back.name,v.back.title="ACSScrollBack","返回上级"
    pane:AddChild(v.back)
    tap(v,v.back,function()
        if v.page.back then invoke(v,v.page.back,v.query,v.scroller.posY) end
    end)
    v.clear=make("WndBnt3").asButton
    v.clear.name,v.clear.title="ACSScrollClear","清空"
    pane:AddChild(v.clear)
    tap(v,v.clear,function()
        if v.query~="" then
            v.changing=true
            v.search.text=""
            v.changing=false
            filter(v,0)
        end
    end)
    v.note=pane:GetChild("n34").asTextField
    style(v.note)
    v.empty=gui.GTextField()
    v.empty.name,v.empty.text,v.empty.touchable="ACSScrollEmpty","没有匹配的条目",false
    v.empty.align,v.empty.verticalAlign=gui.AlignType.Center,gui.VertAlignType.Middle
    local format=v.empty.textFormat
    format.color,format.size=CS.UnityEngine.Color.black,18
    v.empty.textFormat=format
    pane:AddChild(v.empty)
    v.scroller.onScroll:Add(function()
        if current==v then visibleRows(v,v.scroller.scrollingPosY) end
    end)
end

function menu:Show(owner,page)
    assert(owner and page and page.rows and page.choose,"缺少滚动菜单内容")
    local v=current
    if v and (v.owner~=owner or v.win.isDisposed or not v.win.isShowing) then close(v);v=nil end
    local ok,err=pcall(function()
        if not v then
            v={owner=owner,slots={},commands={},paths={},generation=0}
            current=v
            v.page=page
            build(v)
        end
        v.page,v.matches=page,nil
        v.changing=true
        v.search.text=page.query or ""
        v.changing=false
        v.title.text=page.title
        layout(v,bounds())
        if not v.win.isShowing then v.win:Show() end
        filter(v,page.offset or 0)
        if page.pause==false and v.clock then
            local clock=v.clock
            v.clock=nil
            clock:Play(0,true)
        elseif page.pause~=false and not v.clock then
            local manager=CS.XiaWorld.MainManager
            local clock=manager and manager.Instance
            if clock then
                clock:Pause(true)
                v.clock=clock
            end
        end
    end)
    if not ok then close(v);return false,tostring(err) end
    return true
end

function menu:OnRender()
    local v=current
    if not v then return end
    if not active(v) or v.win.isDisposed then close(v);return end
    if not v.win.isShowing then requestClose(v);return end
    local x,y,w,h=bounds()
    if x~=v.x or y~=v.y or w~=v.w or h~=v.h then
        local offset=v.scroller.posY
        layout(v,x,y,w,h)
        visibleRows(v,offset)
        v.scroller:SetPosY(offset,false)
    elseif v.viewportWidth~=math.max(1,math.floor(v.scroller.viewWidth)) then
        -- A stock scrollbar can change the usable width after deferred layout.
        visibleRows(v,v.scroller.scrollingPosY)
    end
end

function menu:OnLeave() if current then close(current) end end
