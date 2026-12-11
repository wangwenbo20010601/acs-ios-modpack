local grass = GameMain:GetMod("ACSJingYuanGrass")
local itemName = "Item_JingYuancao"
local recipeCount = 5

local function num(value)
    return type(value) == "number" and value or Lib.ToNumber(value)
end

local function definitions()
    local engine = CS.XiaWorld
    local manager = engine.ThingMgr.Instance
    local types = engine.g_emThingType
    local item = manager and manager:GetDef(types.Item, itemName, false)
    local tableDef = manager and manager:GetDef(types.Building, "MedicineTable", false)
    if item and item.Name == itemName and tableDef and tableDef.Name == "MedicineTable" then
        return item, tableDef
    end
end

local function ensureRecipe()
    local item, tableDef = definitions()
    local recipes = tableDef and tableDef.Building and tableDef.Building.Produces
    if not recipes then return end
    local count = num(recipes.Count)
    for i = 0, count - 1 do
        if recipes[i].ThingDef == itemName then return item, num(recipes[i].Count) end
    end
    local recipe = CS.XiaWorld.BuildingProduceMenuData()
    recipe.ThingDef, recipe.Display, recipe.Count = itemName, item.ThingName, recipeCount
    recipes:Add(recipe)
    return item, recipeCount
end

local function ensureOnTable(_, building)
    if not building or not building.IsValid or not building.IsPlayerThing
        or not building.def or building.def.Name ~= "MedicineTable" then return end
    local item, count = ensureRecipe()
    local machine = building.ProduceMachine
    local menu = item and machine and machine.m_lisProduceMenu
    if not menu then return end
    local size, id = num(menu.Count), 0
    for i = 0, size - 1 do
        local row = menu[i]
        if row.thingDef and row.thingDef.Name == itemName then return end
        id = math.max(id, num(row.ID) + 1)
    end
    -- The machine copies the definition's menu when the building is created.
    -- Add the same native menu entry for tables already restored from old saves.
    local row = CS.XiaWorld.BuildingProduce.BuildingProduceData()
    row.thingDef, row.name, row.Count, row.ID = item, item.ThingName, count, id
    menu:Add(row)
end

local function safeRegister()
    pcall(ensureRecipe)
end

function grass:OnInit() safeRegister() end
function grass:OnAfterLoad() safeRegister() end
function grass:OnEnter()
    safeRegister()
    GameMain:GetMod("_Event"):RegisterEvent(g_emEvent.SelectBuilding,function(...)
        local ok, err = pcall(ensureOnTable,...)
        if not ok and grass.lastError ~= tostring(err) then
            grass.lastError = tostring(err)
            print("[精元草] " .. grass.lastError)
        end
    end,self)
end
function grass:OnLeave()
    GameMain:GetMod("_Event"):UnRegisterEvent(g_emEvent.SelectBuilding,self)
end
