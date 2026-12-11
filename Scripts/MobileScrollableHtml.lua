-- Keep Wnd_Simple's original rich text and its native link dispatcher.
local scroll = GameMain:GetMod("ACSScrollableHtml")

function scroll:Layout(window,x,y,width,height)
    if GameMain.ACSTrackWindow then
        GameMain.ACSTrackWindow(window.window,function() window:Hide() end)
    end
    local pane = window.window.contentPane
    local viewport = pane.GetChild and pane:GetChild("ACSScrollableHtml")
    local field = pane.m_html or (viewport and viewport:GetChild("html")) or (pane.GetChild and pane:GetChild("html"))
    if not field then return end
    if not viewport then
        viewport = CS.FairyGUI.UIPackage.CreateObject("InGame","RichTextHelp").asCom
        viewport.name,viewport.opaque = "ACSScrollableHtml",true
        viewport.scrollPane.touchEffect = true
        pane:AddChild(viewport)
        field.relations:ClearAll()
        viewport:AddChild(field)
        field:SetXY(0,0)
        field.singleLine = false
        field.autoSize = CS.FairyGUI.AutoSizeType.Height
    end
    viewport:SetXY(x,y)
    viewport:SetSize(width,height)
    field.width = viewport.scrollPane.viewWidth
    viewport:EnsureBoundsCorrect()
end

function scroll:Render(window,html,state,key)
    local pane = window.window.contentPane
    local viewport = pane.GetChild and pane:GetChild("ACSScrollableHtml")
    if not viewport then window:SetHtml(html); return end
    state.positions = state.positions or {}
    if state.visibleSection then state.positions[state.visibleSection] = viewport.scrollPane.posY end
    window:SetHtml(html)
    local field = pane.m_html or viewport:GetChild("html")
    local height = field.textHeight
    if height > field.height then field.height = math.ceil(height) end
    viewport:EnsureBoundsCorrect()
    viewport.scrollPane:SetPosY(state.positions[key] or 0,false)
    state.visibleSection = key
end
