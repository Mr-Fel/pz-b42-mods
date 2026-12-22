--[[
  Pantry Watch. Never moves items; the only thing it changes is
  the category label on rotten food (optional, see "rotten category").
  Ageing maths mirrors Food.updateAge in 42.23: age grows by FoodRotSpeed per
  day at room temperature, times FridgeFactor in a powered fridge/freezer,
  and not at all once frozen.
]]
require "ISUI/ISCollapsableWindow"
require "ISUI/ISScrollingListBox"
require "ISUI/ISTickBox"

PantryWatch = PantryWatch or {}
local PW = PantryWatch
PW.windows = PW.windows or {}

local NEVER = 1000000000
local INF = math.huge

---------------------------------------------------------------- options
local options = PZAPI.ModOptions:create("PantryWatch", "Pantry Watch")
PW.optKey = options:addKeyBind("openKey", "Open Pantry Watch", 0,
    "Opens or closes the Pantry Watch window. You can also right-click any food or a fridge.")
PW.optFridgeDays = options:addSlider("fridgeOkDays", "Fridge is fine past (days)", 7, 90, 1, 30,
    "Food that would last longer than this in a running fridge is marked Fridge OK instead of Freeze, to save freezer space.")
PW.optRotten = options:addTickBox("rottenCategory", "Rotten food gets its own category", true,
    "Rotten food shows under Food - Rotten instead of its usual category, so it groups on its own and Manage Containers can sort it into a bin or compost.")

---------------------------------------------------------------- maths
local ROT = { 1.7, 1.4, 1.0, 0.7, 0.4 }           -- SandboxVars.FoodRotSpeed 1..5
local FRIDGE = { 0.4, 0.3, 0.2, 0.1, 0.03, 0 }    -- SandboxVars.FridgeFactor 1..6

local function rotSpeed()
    local v = SandboxVars and tonumber(SandboxVars.FoodRotSpeed) or 3
    return ROT[v] or 1.0
end

local function fridgeFactor()
    local v = SandboxVars and tonumber(SandboxVars.FridgeFactor) or 3
    local f = FRIDGE[v]
    if f == nil then f = 0.2 end
    return f
end

local function storageOf(item)
    local outer = item:getOutermostContainer()
    if outer and outer:isPowered() then
        if outer:isFreezer() then return "freezer" end
        if outer:isFridge() then return "fridge" end
    end
    return "room"
end

-- returns a table describing the item, or nil if it doesn't spoil
function PW.classify(item, fridgeOkDays)
    local offAge, offMax = item:getOffAge(), item:getOffAgeMax()
    if offAge >= NEVER and offMax >= NEVER then return nil end
    local age = item:getAge()
    local rot, ff = rotSpeed(), fridgeFactor()
    local store = storageOf(item)
    local frozen = item:isFrozen()

    local rate
    if frozen then rate = 0
    elseif store ~= "room" then rate = rot * ff
    else rate = rot end

    local function left(limit)
        if limit >= NEVER then return INF end
        local d = limit - age
        if d <= 0 then return 0 end
        if rate <= 0 then return INF end
        return d / rate
    end
    local staleIn, rotIn = left(offAge), left(offMax)

    local fridgeLife = INF
    if offMax < NEVER and ff > 0 then fridgeLife = math.max(0, offMax - age) / (rot * ff) end

    local isStale = offAge < NEVER and age >= offAge
    local adv, prio, col
    if item:isRotten() or (offMax < NEVER and age >= offMax) then
        adv, prio, col = "Toss", 1, { 0.95, 0.30, 0.30 }
    elseif frozen then
        adv, prio, col = "Frozen", 8, { 0.45, 0.70, 1.00 }
    elseif store == "freezer" then
        adv, prio, col = string.format("Freezing %d%%", math.floor(item:getFreezingTime())), 7, { 0.60, 0.80, 1.00 }
    elseif isStale then
        adv, prio, col = "Stale: eat/freeze", 2, { 1.00, 0.60, 0.20 }
    elseif rotIn < 1 then
        adv, prio, col = "Eat now", 2, { 1.00, 0.60, 0.20 }
    elseif item:isThawing() then
        adv, prio, col = "Thawing: refreeze", 3, { 1.00, 0.85, 0.30 }
    elseif not item:canBeFrozen() then
        adv, prio, col = "Fridge (can't freeze)", 5, { 0.85, 0.85, 0.85 }
    elseif fridgeLife <= fridgeOkDays then
        adv, prio, col = "Freeze", 4, { 0.40, 0.95, 0.50 }
    else
        adv, prio, col = "Fridge OK", 6, { 0.70, 0.70, 0.70 }
    end
    return { staleIn = staleIn, rotIn = rotIn, fridgeLife = fridgeLife, advice = adv, prio = prio, color = col, store = store }
end

---------------------------------------------------------------- where
local function containerLabel(c)
    if not c then return "?" end
    local part = c:getVehiclePart()
    if part then
        local id = part:getId()
        return "Vehicle " .. (getTextOrNull("IGUI_VehiclePart" .. id) or id)
    end
    local t = c:getType() or "?"
    local label = getTextOrNull("IGUI_ContainerTitle_" .. t) or t
    if (c:isFridge() or c:isFreezer()) and not c:isPowered() then label = label .. " (no power)" end
    return label
end

local function whereLabel(item, playerInv)
    local c = item:getContainer()
    if not c then return "?" end
    if c == playerInv then return "Carried" end
    local bag = c:getContainingItem()
    local outer = item:getOutermostContainer()
    if bag then
        if outer == playerInv then return bag:getName() end
        return bag:getName() .. " in " .. containerLabel(outer)
    end
    return containerLabel(c)
end

---------------------------------------------------------------- collect
function PW.collect(playerNum, onlyCarried)
    local playerObj = getSpecificPlayer(playerNum)
    if not playerObj then return {}, 0 end
    local playerInv = playerObj:getInventory()
    local fridgeOk = tonumber(PW.optFridgeDays:getValue()) or 30
    local seenC, seenI, groups, order = {}, {}, {}, {}
    local count = 0

    local function consider(item)
        local ok, info = pcall(PW.classify, item, fridgeOk)
        if not ok or not info then return end
        count = count + 1
        local where = whereLabel(item, playerInv)
        -- one row per food type, place and advice; the row shows the soonest-spoiling one
        local key = item:getFullType() .. "|" .. where .. "|" .. info.advice
        local g = groups[key]
        if not g then
            g = { name = item:getDisplayName(), where = where, n = 0, info = info }
            groups[key] = g
            table.insert(order, g)
        end
        g.n = g.n + 1
        if info.rotIn < g.info.rotIn then g.info = info end
    end

    local function scan(container)
        if not container or seenC[container] then return end
        seenC[container] = true
        if container:getType() == "proxInv" then return end -- Proximity Inventory's virtual list
        local items = container:getItems()
        for i = 0, items:size() - 1 do
            local it = items:get(i)
            if it then
                if instanceof(it, "InventoryContainer") then scan(it:getInventory()) end
                if instanceof(it, "Food") then
                    local id = it:getID()
                    if not seenI[id] then seenI[id] = true; consider(it) end
                end
            end
        end
    end

    scan(playerInv)
    if not onlyCarried then
        local loot = getPlayerLoot(playerNum)
        if loot and loot.backpacks then
            for _, b in ipairs(loot.backpacks) do
                if b.inventory then scan(b.inventory) end
            end
        end
    end

    table.sort(order, function(a, b)
        if a.info.prio ~= b.info.prio then return a.info.prio < b.info.prio end
        local ka = (a.info.prio == 4 or a.info.prio == 5 or a.info.prio == 6) and a.info.fridgeLife or a.info.rotIn
        local kb = (b.info.prio == 4 or b.info.prio == 5 or b.info.prio == 6) and b.info.fridgeLife or b.info.rotIn
        if ka ~= kb then return ka < kb end
        return a.name < b.name
    end)
    return order, count
end

function PW.fmtDays(d, zeroText)
    if d == INF then return "-" end
    if d <= 0 then return zeroText end
    if d < 1 then return string.format("%dh", math.max(1, math.floor(d * 24))) end
    if d < 10 then return string.format("%.1fd", d) end
    return string.format("%dd", math.floor(d))
end

---------------------------------------------------------------- window
PantryWatchWindow = ISCollapsableWindow:derive("PantryWatchWindow")

-- Column layout follows the UI font size: the three short columns get the
-- width their longest text needs, Item and Where share what is left.
local ADVICE_SAMPLES = { "Do", "Toss", "Eat now", "Stale: eat/freeze", "Thawing: refreeze",
    "Fridge (can't freeze)", "Fridge OK", "Freezing 100%", "Frozen", "Freeze" }
local layoutCache = {}

local function measure(text)
    return getTextManager():MeasureStringX(UIFont.Small, text)
end

local function fixedWidths()
    local fh = getTextManager():getFontHeight(UIFont.Small)
    if layoutCache.fh ~= fh then
        local wDo = 0
        for _, s in ipairs(ADVICE_SAMPLES) do wDo = math.max(wDo, measure(s)) end
        layoutCache = {
            fh = fh,
            stale = math.max(measure("Stale in"), measure("stale"), measure("99.9d")) + 14,
            rots = math.max(measure("Rots in"), measure("rotten"), measure("99.9d")) + 14,
            act = wDo + 10,
        }
    end
    return layoutCache
end

-- x positions of the five columns for a list this wide
local function columns(width)
    local f = fixedWidths()
    local rest = math.max(160, width - 6 - f.stale - f.rots - f.act)
    local x1 = 6
    local x2 = x1 + math.floor(rest * 0.58)
    local x3 = x1 + rest
    local x4 = x3 + f.stale
    local x5 = x4 + f.rots
    return { x1, x2, x3, x4, x5 }
end

-- window size and place, kept between opens and game sessions
local RECT_FILE = "PantryWatch_window.txt"

local function loadRect()
    if PW.lastRect then return PW.lastRect end
    local ok, rect = pcall(function()
        local r = getFileReader(RECT_FILE, false)
        if not r then return nil end
        local line = r:readLine()
        r:close()
        if not line then return nil end
        local x, y, w, h = line:match("^(%-?%d+) (%-?%d+) (%d+) (%d+)")
        if not x then return nil end
        return { x = tonumber(x), y = tonumber(y), w = tonumber(w), h = tonumber(h) }
    end)
    if ok and rect then PW.lastRect = rect end
    return PW.lastRect
end

local function saveRect(rect)
    PW.lastRect = rect
    pcall(function()
        local wr = getFileWriter(RECT_FILE, true, false)
        if wr then
            wr:write(string.format("%d %d %d %d\n", rect.x, rect.y, rect.w, rect.h))
            wr:close()
        end
    end)
end

local function defaultSize()
    local f = fixedWidths()
    local fh = f.fh
    local w = 6 + measure("Punnet of Blackberries  x12") + 20 + measure("Military Backpack in Fridge") + 20
        + f.stale + f.rots + f.act + 24
    local h = (fh + 4) * 18 + fh * 4 + 30
    return math.floor(w), math.floor(h)
end

function PantryWatchWindow:new(x, y, w, h, playerNum)
    local o = ISCollapsableWindow.new(self, x, y, w, h)
    o.playerNum = playerNum
    o.title = "Pantry Watch"
    o.resizable = true
    local f = fixedWidths()
    o.minimumWidth = math.floor(6 + 240 + f.stale + f.rots + f.act + 24)
    o.minimumHeight = math.floor(f.fh * 10)
    o.lastRefresh = 0
    o.onlyCarried = false
    o.summary = ""
    return o
end

function PantryWatchWindow:createChildren()
    ISCollapsableWindow.createChildren(self)
    local th = self:titleBarHeight()
    local fh = getTextManager():getFontHeight(UIFont.Small)
    self.fh = fh

    self.tick = ISTickBox:new(10, th + 4, 220, fh + 4, "", self, PantryWatchWindow.onTick)
    self.tick:initialise()
    self.tick:instantiate()
    self.tick:addOption("Only what I'm carrying")
    self:addChild(self.tick)

    self.headerY = th + fh + 12
    local listY = self.headerY + fh + 4
    local bottom = fh + 10 + self:resizeWidgetHeight()
    self.list = ISScrollingListBox:new(0, listY, self.width, self.height - listY - bottom)
    self.list:initialise()
    self.list:instantiate()
    self.list.font = UIFont.Small
    self.list.fontHgt = fh
    self.list.itemheight = fh + 4
    self.list.drawBorder = true
    self.list:setAnchorLeft(true)
    self.list:setAnchorRight(true)
    self.list:setAnchorTop(true)
    self.list:setAnchorBottom(true)
    self.list.doDrawItem = PantryWatchWindow.drawRow
    self.list.pwWindow = self
    self:addChild(self.list)

    self:refresh()
end

function PantryWatchWindow:onTick(index, selected)
    self.onlyCarried = selected and true or false
    self:refresh()
end

function PantryWatchWindow:refresh()
    self.lastRefresh = getTimestampMs()
    local rows, count = PW.collect(self.playerNum, self.onlyCarried)
    local keepScroll = self.list:getYScroll()
    self.list:clear()
    self.list:setScrollHeight(0)
    local nFreeze, nEat, nToss = 0, 0, 0
    for _, g in ipairs(rows) do
        self.list:addItem(g.name, g)
        if g.info.prio == 4 or g.info.prio == 3 then nFreeze = nFreeze + g.n end
        if g.info.prio == 2 then nEat = nEat + g.n end
        if g.info.prio == 1 then nToss = nToss + g.n end
    end
    local lowest = math.min(0, self.list.height - self.list:getScrollHeight())
    self.list:setYScroll(math.max(math.min(keepScroll, 0), lowest))
    if count == 0 then
        self.summary = "No perishable food here."
    else
        self.summary = string.format("%d perishable: %d to freeze, %d to eat soon, %d to toss", count, nFreeze, nEat, nToss)
    end
end

local function truncate(text, width)
    local tm = getTextManager()
    if tm:MeasureStringX(UIFont.Small, text) <= width then return text end
    while #text > 1 and tm:MeasureStringX(UIFont.Small, text .. "...") > width do
        text = string.sub(text, 1, #text - 1)
    end
    return text .. "..."
end

function PantryWatchWindow.drawRow(list, y, item, alt)
    if (y + list:getYScroll() + list.itemheight < 0) or (y + list:getYScroll() >= list.height) then
        return y + item.height
    end
    local g = item.item
    if alt then list:drawRect(0, y, list:getWidth(), item.height, 0.15, 0.3, 0.3, 0.3) end
    local ty = y + 2
    local x = columns(list:getWidth() - 14)
    local name = g.name
    if g.n > 1 then name = name .. "  x" .. g.n end
    list:drawText(truncate(name, x[2] - x[1] - 8), x[1], ty, 0.95, 0.95, 0.95, 1, UIFont.Small)
    list:drawText(truncate(g.where, x[3] - x[2] - 8), x[2], ty, 0.75, 0.75, 0.75, 1, UIFont.Small)
    list:drawText(PW.fmtDays(g.info.staleIn, "stale"), x[3], ty, 0.85, 0.85, 0.85, 1, UIFont.Small)
    list:drawText(PW.fmtDays(g.info.rotIn, "rotten"), x[4], ty, 0.85, 0.85, 0.85, 1, UIFont.Small)
    local c = g.info.color
    list:drawText(truncate(g.info.advice, list:getWidth() - 14 - x[5]), x[5], ty, c[1], c[2], c[3], 1, UIFont.Small)
    return y + item.height
end

function PantryWatchWindow:prerender()
    ISCollapsableWindow.prerender(self)
    if self.isCollapsed then return end
    if getTimestampMs() - self.lastRefresh > 1000 then self:refresh() end
end

function PantryWatchWindow:render()
    ISCollapsableWindow.render(self)
    if self.isCollapsed then return end
    local x = columns(self.list:getWidth() - 14)
    local labels = { "Item", "Where", "Stale in", "Rots in", "Do" }
    for i, label in ipairs(labels) do
        self:drawText(label, x[i], self.headerY, 1, 1, 1, 0.8, UIFont.Small)
    end
    self:drawText(self.summary, 10, self.height - self.fh - 6 - self:resizeWidgetHeight() + 2, 0.85, 0.85, 0.85, 1, UIFont.Small)
end

function PantryWatchWindow:close()
    saveRect({ x = self:getX(), y = self:getY(), w = self:getWidth(), h = self:getHeight() })
    ISCollapsableWindow.close(self)
    self:removeFromUIManager()
    PW.windows[self.playerNum] = nil
end

---------------------------------------------------------------- open / close
function PW.open(playerNum)
    playerNum = playerNum or 0
    local win = PW.windows[playerNum]
    if win then
        win:setVisible(true)
        win:bringToTop()
        win:refresh()
        return
    end
    local sw, sh = getCore():getScreenWidth(), getCore():getScreenHeight()
    local w, h = defaultSize()
    local x, y
    local r = loadRect()
    if r then w, h, x, y = r.w, r.h, r.x, r.y end
    w = math.min(w, sw - 20)
    h = math.min(h, sh - 20)
    x = x or math.floor((sw - w) / 2)
    y = y or math.floor((sh - h) / 2)
    x = math.max(0, math.min(x, sw - w))
    y = math.max(0, math.min(y, sh - h))
    win = PantryWatchWindow:new(x, y, w, h, playerNum)
    win:initialise()
    win:addToUIManager()
    PW.windows[playerNum] = win
end

function PW.toggle(playerNum)
    playerNum = playerNum or 0
    local win = PW.windows[playerNum]
    if win then win:close() else PW.open(playerNum) end
end

---------------------------------------------------------------- rotten category
--[[
  Category is normally fixed per item type, but every item instance has its
  own display-category field that the game never saves or resets. Rotten food
  is re-labelled "FoodRotten" right before a window lists a container and
  right before Manage Containers sorts. With the option off, labels go back
  to the item type's own category.
]]
PW.ROTTEN_CAT = "FoodRotten"
local RCAT = PW.ROTTEN_CAT

local function rottenEnabled()
    return PW.optRotten:getValue() and true or false
end

function PW.labelItem(it)
    if not it or not instanceof(it, "Food") then return end
    local cur = it:getDisplayCategory()
    if rottenEnabled() and it:isRotten() then
        if cur ~= RCAT then it:setDisplayCategory(RCAT) end
    elseif cur == RCAT then
        local script = it:getScriptItem()
        it:setDisplayCategory(script and script:getDisplayCategory() or "Food")
    end
end

function PW.labelContainer(container)
    if not container then return end
    local items = container:getItems()
    for i = 0, items:size() - 1 do PW.labelItem(items:get(i)) end
end

function PW.labelList(items)
    if type(items) ~= "table" then return end
    for _, v in ipairs(items) do
        if type(v) == "table" and type(v.items) == "table" then
            for _, it in ipairs(v.items) do PW.labelItem(it) end
        else
            PW.labelItem(v)
        end
    end
end

function PW.installRotten()
    if PW.rottenInstalled then return end
    PW.rottenInstalled = true

    -- inventory and loot panes (vanilla or CleanUI's replacement)
    if ISInventoryPane and ISInventoryPane.refreshContainer then
        local orig = ISInventoryPane.refreshContainer
        ISInventoryPane.refreshContainer = function(self, ...)
            pcall(PW.labelContainer, self.inventory)
            return orig(self, ...)
        end
    end

    -- Manage Containers sorting (optional mod)
    if ISInventoryPaneContextMenu and ISInventoryPaneContextMenu.TransferItems then
        local orig = ISInventoryPaneContextMenu.TransferItems
        ISInventoryPaneContextMenu.TransferItems = function(items, ...)
            pcall(PW.labelList, items)
            return orig(items, ...)
        end
    end

    -- Manage Containers category picker: add Food - Rotten to the full list only
    local W = ISConfigureContainerWindow
    if W and W.fetchCategories and W.createChildren then
        local origFetch, origCreate = W.fetchCategories, W.createChildren
        local building = false
        W.fetchCategories = function(self, items)
            local cats = origFetch(self, items)
            if building and rottenEnabled() and cats and not cats:contains(RCAT) then cats:add(RCAT) end
            return cats
        end
        W.createChildren = function(self, ...)
            building = true
            local ok, err = pcall(origCreate, self, ...)
            building = false
            if not ok then error(err) end
        end
    end
end

Events.OnGameStart.Add(PW.installRotten)

---------------------------------------------------------------- hooks
local function anyFood(items)
    for _, v in ipairs(items) do
        local it = v
        if type(v) == "table" and v.items then it = v.items[1] end
        if it and instanceof(it, "Food") then return true end
    end
    return false
end

Events.OnFillInventoryObjectContextMenu.Add(function(playerNum, context, items)
    if anyFood(items) then
        context:addOption("Pantry Watch", playerNum, PW.open)
    end
end)

Events.OnFillWorldObjectContextMenu.Add(function(playerNum, context, worldobjects, test)
    if test then return end
    for _, obj in ipairs(worldobjects) do
        local ok, cold = pcall(function()
            for i = 0, obj:getContainerCount() - 1 do
                local c = obj:getContainerByIndex(i)
                if c and (c:isFridge() or c:isFreezer()) then return true end
            end
            return false
        end)
        if ok and cold then
            context:addOption("Pantry Watch", playerNum, PW.open)
            return
        end
    end
end)

Events.OnKeyPressed.Add(function(key)
    local bound = PW.optKey:getValue()
    if key and bound and bound ~= 0 and key == bound and getSpecificPlayer(0) then
        PW.toggle(0)
    end
end)

Events.OnPlayerDeath.Add(function(playerObj)
    local n = playerObj and playerObj:getPlayerNum()
    if n and PW.windows[n] then PW.windows[n]:close() end
end)
