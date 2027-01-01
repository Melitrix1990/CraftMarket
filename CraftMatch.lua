-- CraftMatch 0.15.0: a crafting board. Crafters set prices, buyers search and send requests.
local ART = "Interface\\AddOns\\CraftMatch\\"
local LOGO, GLOW = ART .. "Icon", ART .. "Glow"
local window, me, filter, nearest = nil, nil, "", false
local CreateWindow, UpdateMinimap, FindCrafters
local NAME = "CraftMatch"
local function Say(text) print(NAME .. ": " .. text) end
local req = {} -- everything about craft requests; filled in further down
local view, selected, Refresh = "home", {}, nil

local function Money(c)
    if not c then return "|cff808080not offered|r" end
    local function coin(n, name) return n .. "|TInterface\\MoneyFrame\\UI-" .. name .. "Icon:0|t " end
    return coin(math.floor(c / 10000), "Gold") .. coin(math.floor(c / 100) % 100, "Silver") .. coin(c % 100, "Copper")
end

-- the only professions CraftMatch handles, by skill line so it also works in other languages: name and icon
local PROF_ICONS = { [164] = { "Blacksmithing", "Trade_BlackSmithing" }, [165] = { "Leatherworking", "Trade_LeatherWorking" },
    [171] = { "Alchemy", "Trade_Alchemy" }, [185] = { "Cooking", "INV_Misc_Food_15" }, [197] = { "Tailoring", "Trade_Tailoring" },
    [202] = { "Engineering", "Trade_Engineering" }, [333] = { "Enchanting", "Trade_Engraving" } }
local function IsCraft(name)
    for line, p in pairs(PROF_ICONS) do
        if name == p[1] then return true end
        local ok, info = pcall(C_TradeSkillUI.GetProfessionInfoBySkillLineID, line)
        if ok and info and info.professionName == name then return true end
    end
    return false
end

-- the profession a recipe really belongs to (fallback if the game can't say), or nil if it isn't one of ours.
-- don't trust the open window for this: after switching it can still list the last profession's recipes
local function ProfOf(id, fallback)
    local ok, info = pcall(C_TradeSkillUI.GetProfessionInfoByRecipeID, id)
    if ok and info then
        local line, name = info.parentProfessionID, info.parentProfessionName
        if not line or line == 0 or not name or name == "" then line, name = info.professionID, info.professionName end
        if name and name ~= "" then return (PROF_ICONS[line or 0] or IsCraft(name)) and name or nil end
    end
    if fallback and IsCraft(fallback) then return fallback end
end

local function Wanted(r)
    if CraftMatchDB.showAll then return true end
    if r.prof == "Enchanting" or r.name:find("^Transmute") then return true end
    if not r.item then return false end
    local _, _, quality, _, minLevel, _, _, _, _, _, _, classID, _, bind = C_Item.GetItemInfo(r.item)
    if not quality then C_Item.RequestLoadItemDataByID(r.item) return false end
    return (quality == 3 or quality == 4) and bind == 2 and (classID == 2 or classID == 4) and minLevel >= 55
end

local function ItemLook(id, fallbackName, fallbackIcon)
    if not id then return "|cff71d5ff" .. fallbackName .. "|r", fallbackIcon or 134400 end
    local name, _, q = C_Item.GetItemInfo(id)
    if not name then C_Item.RequestLoadItemDataByID(id) end
    local color = q and ITEM_QUALITY_COLORS[q].hex or "|cffffffff"
    return color .. (name or fallbackName or "Loading...") .. "|r", C_Item.GetItemIconByID(id) or fallbackIcon or 134400, q
end

-- the look: dark purple like the icon, with gold kept for prices and the main button
local WHITE = "Interface\\Buttons\\WHITE8X8"
local COLOR = {
    window = { 0.08, 0.07, 0.11, 0.98 }, panel = { 0.11, 0.095, 0.15, 1 }, field = { 0.045, 0.04, 0.065, 1 },
    button = { 0.15, 0.13, 0.2, 1 }, over = { 0.22, 0.19, 0.3, 1 }, on = { 0.3, 0.19, 0.42, 1 },
    line = { 0.29, 0.25, 0.37, 1 }, violet = { 0.66, 0.44, 0.9, 1 }, frame = { 0.54, 0.43, 0.18, 1 },
    gold = { 0.95, 0.79, 0.36, 1 }, bright = { 1, 0.88, 0.5, 1 }, ink = { 0.14, 0.1, 0.02, 1 },
    text = { 0.94, 0.92, 0.87, 1 }, dim = { 0.72, 0.69, 0.78, 1 }, none = { 0, 0, 0, 0 },
}

-- the same picture always means the same thing
local MARK = { home = "INV_Misc_Rune_01", find = "INV_Misc_Spyglass_03", shop = "INV_Misc_Coin_02", list = "INV_Misc_Note_01", options = "INV_Misc_Gear_01",
    map = "INV_Misc_Map_01", prof = "INV_Misc_Book_09", kind = "INV_Sword_04", guild = "INV_Shirt_GuildTabard_01", coins = "INV_Misc_Coin_01",
    time = "INV_Misc_PocketWatch_01", open = "INV_Misc_Key_03", letter = "INV_Letter_15", bag = "INV_Misc_Bag_10", crate = "INV_Crate_01",
    star = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_1", ask = "INV_Letter_01", bell = "INV_Misc_Bell_01",
    yes = "Interface\\RaidFrame\\ReadyCheck-Ready", no = "Interface\\RaidFrame\\ReadyCheck-NotReady" }

-- a small picture inside a line of text
local function Mark(icon, size)
    size = size or 14
    if not icon:find("\\") then icon = "Interface\\Icons\\" .. icon end
    if not icon:find("Icons\\") then return "|T" .. icon .. ":" .. size .. "|t " end
    return "|T" .. icon .. ":" .. size .. ":" .. size .. ":0:0:64:64:5:59:5:59|t "
end

local function Paint(f, fill, line)
    f:SetBackdropColor(unpack(fill))
    f:SetBackdropBorderColor(unpack(line))
end

local function Text(parent, x, y, str, font, width, color)
    local t = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlight")
    t:SetPoint("TOPLEFT", x, y)
    t:SetJustifyH("LEFT")
    t:SetTextColor(unpack(color or COLOR.text))
    if width then t:SetWidth(width) t:SetWordWrap(false) end
    t:SetText(str or "")
    return t
end

-- text that lines up on the right; x is the distance from the right edge
local function RightText(parent, x, y, font, width, color)
    local t = Text(parent, 0, 0, "", font, width, color)
    t:ClearAllPoints()
    t:SetPoint("TOPRIGHT", -x, y)
    t:SetJustifyH("RIGHT")
    return t
end

local function Tip(owner, item, spell, side)
    if not item and not spell then return end
    GameTooltip:SetOwner(owner, side or "ANCHOR_RIGHT")
    if item then GameTooltip:SetItemByID(item) else GameTooltip:SetSpellByID(spell) end
    GameTooltip:Show()
end

local function Panel(parent, x, y, w, h, kind)
    local p = CreateFrame(kind or "Frame", nil, parent, "BackdropTemplate")
    p:SetPoint("TOPLEFT", x, y)
    p:SetSize(w, h)
    p:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
    Paint(p, COLOR.panel, COLOR.line)
    return p
end

local function Icon(parent, x, y, size)
    local t = parent:CreateTexture(nil, "ARTWORK")
    t:SetPoint("TOPLEFT", x, y)
    t:SetSize(size, size)
    return t
end

-- an item icon with a border in the item's quality color
local function ItemIcon(parent, x, y, size)
    local edge = parent:CreateTexture(nil, "BORDER")
    edge:SetPoint("TOPLEFT", x - 1, y + 1)
    edge:SetSize(size + 2, size + 2)
    local t = Icon(parent, x, y, size)
    t:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    function t:Move(left, top)
        edge:ClearAllPoints()
        edge:SetPoint("TOPLEFT", left - 1, top + 1)
        self:ClearAllPoints()
        self:SetPoint("TOPLEFT", left, top)
    end
    function t:Look(icon, quality)
        self:SetTexture(icon)
        local q = quality and ITEM_QUALITY_COLORS[quality]
        if q and q.r then edge:SetColorTexture(q.r, q.g, q.b) else edge:SetColorTexture(unpack(COLOR.violet)) end
    end
    return t
end

-- kind: nil = quiet button, "main" = the one gold button on a page, "tab" = text with a line under it
-- mark: the picture in front of the label
local function Button(parent, label, x, y, w, onClick, kind, h, mark)
    local b = Panel(parent, x, y, w, h or 24, "Button")
    b.mark = mark
    local setText = b.SetText
    function b:SetText(s) setText(self, self.mark and s ~= "" and Mark(self.mark) .. s or s) end
    local t = b:CreateFontString(nil, "OVERLAY", kind == "main" and "GameFontHighlightMedium" or "GameFontHighlight")
    t:SetPoint("LEFT", 5, 0)
    t:SetPoint("RIGHT", -5, 0)
    t:SetWordWrap(false)
    b:SetFontString(t)
    b.words = t
    local under
    if kind == "main" then t:SetShadowOffset(0, 0) end
    if kind == "tab" then
        under = b:CreateTexture(nil, "ARTWORK")
        under:SetPoint("BOTTOMLEFT", 4, 0)
        under:SetSize(w - 8, 2)
        under:SetColorTexture(unpack(COLOR.gold))
    end
    local function look(over)
        if kind == "main" then
            Paint(b, over and COLOR.bright or COLOR.gold, COLOR.frame)
            t:SetTextColor(unpack(COLOR.ink))
        elseif kind == "tab" then
            Paint(b, COLOR.none, COLOR.none)
            t:SetTextColor(unpack((b.on or over) and COLOR.text or COLOR.dim))
            under:SetShown(b.on and true or false)
        else
            Paint(b, b.on and COLOR.on or over and COLOR.over or COLOR.button, (b.on or over) and COLOR.violet or COLOR.line)
            t:SetTextColor(unpack(COLOR.text))
        end
    end
    function b:SetOn(on) self.on = on look(false) end
    b:SetScript("OnEnter", function() look(true) end)
    b:SetScript("OnLeave", function() look(false) end)
    b:SetScript("OnClick", onClick)
    b:SetText(label)
    look(false)
    return b
end

-- a small arrow that shows a button opens a menu
local function Arrow(b)
    local t = b:CreateTexture(nil, "OVERLAY")
    t:SetPoint("RIGHT", -4, 0)
    t:SetSize(12, 12)
    t:SetTexture("Interface\\ChatFrame\\ChatFrameExpandArrow")
    t:SetRotation(-math.pi / 2)
    b.words:SetPoint("RIGHT", -16, 0)
    return b
end

-- a big panel you can click; off = greyed out and does nothing
local function Card(parent, x, y, w, h, onClick)
    local b = Panel(parent, x, y, w, h, "Button")
    local function look(over) Paint(b, over and COLOR.over or COLOR.panel, over and COLOR.violet or COLOR.line) end
    b:SetScript("OnEnter", function() look(not b.off) end)
    b:SetScript("OnLeave", function() look(false) end)
    b:SetScript("OnClick", function() if not b.off then onClick(b) end end)
    return b
end

local function Centered(parent, x, y, width, font, color, str)
    local t = Text(parent, x, y, str, font, width, color)
    t:SetJustifyH("CENTER")
    return t
end

-- a text field; hint is the grey text shown while it's empty
local function Box(parent, x, y, w, letters, hint, onChange, h, font)
    local b = Panel(parent, x, y, w, h or 22, "EditBox")
    Paint(b, COLOR.field, COLOR.line)
    b:SetFontObject(font or "GameFontHighlight")
    b:SetTextInsets(h and 12 or 5, 5, 0, 0)
    b:SetAutoFocus(false)
    b:SetMaxLetters(letters)
    local grey = b:CreateFontString(nil, "OVERLAY", font or "GameFontHighlight")
    grey:SetPoint("LEFT", h and 12 or 5, 0)
    grey:SetTextColor(0.55, 0.52, 0.62)
    grey:SetText(hint or "")
    b:SetScript("OnTextChanged", function(self, userInput)
        grey:SetShown(self:GetText() == "")
        if onChange then onChange(self, userInput) end
    end)
    b:SetScript("OnEnterPressed", b.ClearFocus)
    b:SetScript("OnEscapePressed", b.ClearFocus)
    b:SetScript("OnEditFocusGained", function()
        Paint(b, COLOR.field, COLOR.violet)
        b:HighlightText()
    end)
    b:SetScript("OnEditFocusLost", function()
        Paint(b, COLOR.field, COLOR.line)
        Refresh()
    end)
    return b
end

local function MoneyInput(parent, x, y, onChange)
    local m = CreateFrame("Frame", nil, parent)
    m:SetPoint("TOPLEFT", x, y)
    m:SetSize(152, 20)
    local boxes = {}
    local function changed(_, userInput)
        if not userInput then return end
        local g, s, c = boxes[1]:GetText(), boxes[2]:GetText(), boxes[3]:GetText()
        if g .. s .. c == "" then onChange(nil)
        else onChange((tonumber(g) or 0) * 10000 + (tonumber(s) or 0) * 100 + (tonumber(c) or 0)) end
    end
    for i, p in ipairs({ { 0, 48, 6, "Gold" }, { 66, 26, 2, "Silver" }, { 110, 26, 2, "Copper" } }) do
        local b = Box(m, p[1], 0, p[2], p[3], nil, changed)
        b:SetSize(p[2], 20)
        b:SetNumeric(true)
        b:SetScript("OnTabPressed", function() boxes[i % 3 + 1]:SetFocus() end)
        Icon(m, p[1] + p[2] + 2, -4, 12):SetTexture("Interface\\MoneyFrame\\UI-" .. p[4] .. "Icon")
        boxes[i] = b
    end
    function m:Set(v)
        local parts = v and { math.floor(v / 10000), math.floor(v / 100) % 100, v % 100 }
        for i, b in ipairs(boxes) do
            -- leave empty coins blank, so typing never adds to a leftover 0
            b:SetText(parts and (parts[i] > 0 or (v == 0 and i == 1)) and tostring(parts[i]) or "")
            b:SetCursorPosition(0)
        end
    end
    return m
end

-- price with the crafter's materials: one price, or each material plus markup
local function WithMats(r, f, markup)
    if f.mode ~= "item" then return f.incl end
    if not r.mats or #r.mats == 0 then return nil end
    local sum = 0
    for _, m in ipairs(r.mats) do
        local price = f.mats and f.mats[m.item]
        if not price then return nil end
        sum = sum + price
    end
    return math.floor(sum * (1 + markup / 100) + 0.5), sum
end

local PREFIX, CHANNEL = "CraftMatch", "CraftMatchNet"
local found, queue, asked, token = {}, {}, {}, tostring(math.random(100000, 999999))
req.urgent, req.news = {}, {} -- messages that go before search answers; pop-ups waiting their turn
local spots, lastAsk = {}, nil -- map spots crafters shared; the last search we sent
local profFilter, slotFilter, zoneFilter, maxPrice, whoFilter
local withMats = false -- which price to compare: false = buyer brings mats, true = mats included
local guildOnly = false
-- which side is showing its profession tiles, and the profession picked in your own shop.
-- picking.crafter starts empty: the first look at My shop decides, by whether anything is priced yet
local picking, shopProf = { buyer = true }, nil

-- how long a crafter usually takes; only the number is sent, so keep the order
local TURN = { "Right away", "Within 10 min", "Within 30 min", "Within an hour", "Later today" }

-- money without the empty coins, for the narrow result cards
local function Short(c)
    if not c then return "|cff808080not offered|r" end
    local out = ""
    for _, p in ipairs({ { math.floor(c / 10000), "Gold" }, { math.floor(c / 100) % 100, "Silver" }, { c % 100, "Copper" } }) do
        if p[1] > 0 then out = out .. p[1] .. "|TInterface\\MoneyFrame\\UI-" .. p[2] .. "Icon:0|t " end
    end
    return out ~= "" and out or "Free"
end

local function Priced(id)
    local r, f = me.recipes[id], me.fees[id]
    return r and f and (f.own or WithMats(r, f, me.markup or 0)) and true or false
end

-- your crafts, of one profession or all: the short list plus whatever you priced.
-- a profession with nothing on the short list shows everything, so a low-level crafter never sees an empty page
local function Recipes(prof)
    local list, all, short = {}, {}, false
    for id, r in pairs(me.recipes) do
        if not prof or r.prof == prof then
            local e, wanted = { id = id, name = r.name }, Wanted(r)
            short = short or wanted
            all[#all + 1] = e
            if wanted or Priced(id) then list[#list + 1] = e end
        end
    end
    if prof and not short then list = all end
    table.sort(list, function(a, b) return a.name < b.name end)
    return list
end

-- professions on your map pin: your choice, or the ones you have priced crafts in
local function OnMap(prof)
    local choice = me.mapProfs[prof]
    if choice ~= nil then return choice end
    for id in pairs(me.fees) do
        if Priced(id) and me.recipes[id].prof == prof then return true end
    end
    return false
end

local function MyProfs()
    local seen, list = {}, {}
    for _, r in pairs(me.recipes) do
        if not seen[r.prof] then seen[r.prof] = true list[#list + 1] = r.prof end
    end
    table.sort(list)
    return list
end

-- does a craft match what was typed? checks the recipe name and the item name
local function Matches(r, text)
    if text == "" or r.name:lower():find(text, 1, true) then return true end
    local item = r.item and C_Item.GetItemInfo(r.item)
    return item and item:lower():find(text, 1, true) and true or false
end

-- cheapest auction price for one item: Auctionator if installed, else what you last saw at the auction house
local function AHPrice(item)
    local api = Auctionator and Auctionator.API and Auctionator.API.v1
    if api then
        local ok, price = pcall(api.GetAuctionPriceByItemID, "CraftMatch", item)
        if ok and price then return price, "Auctionator" end
    end
    local seen = CraftMatchDB.ah[item]
    if seen then return seen.price, "seen " .. date("%d %b %H:%M", seen.time) end
end

-- one price a day, for the last 60 scan days, of what you craft and the materials you need for it
local function SaveHistory(item)
    local days, price, day = CraftMatchDB.history[item] or {}, CraftMatchDB.ah[item].price, date("%Y%m%d")
    CraftMatchDB.history[item] = days
    local last = days[#days]
    if last and last.day == day then last.price = price return end
    days[#days + 1] = { day = day, at = time(), price = price }
    if #days > 60 then table.remove(days, 1) end
end

local function Watched()
    local want = {}
    for id in pairs(me and me.fees or {}) do
        if Priced(id) then
            if me.recipes[id].item then want[me.recipes[id].item] = true end
            for _, m in ipairs(me.recipes[id].mats or {}) do want[m.item] = true end
        end
    end
    for _, s in ipairs(CraftMatchDB.sales) do
        if s.item then want[s.item] = true end
    end
    return want
end

local function SaveBrowse(results)
    local want = Watched()
    for _, r in ipairs(results or {}) do
        local item = r.itemKey and r.itemKey.itemID
        local old = item and CraftMatchDB.ah[item]
        if item and r.minPrice and r.minPrice > 0 and (r.totalQuantity or 0) > 0
            and not (old and time() - old.time < 600 and old.price < r.minPrice) then
            CraftMatchDB.ah[item] = { price = r.minPrice, time = time() }
            if want[item] then SaveHistory(item) end
        end
    end
end

local function Category(r)
    if r.name:find("^Transmute") then return "Transmute" end
    if r.prof == "Enchanting" then return r.name:match("^Enchant (.-) %-") or "Other" end
    if not r.item then return "Other" end
    local _, _, subType, loc, _, classID = C_Item.GetItemInfoInstant(r.item)
    if classID == 2 then return subType end
    return (loc and _G[loc]) or subType or "Other"
end

local pins, ahOpen, scanner = {}, false, nil

local mapFavs, favOnly, mapButton = false, false, nil

-- where a spot on one map lands on the map being viewed (zone, continent or world)
local function Project(from, x, y, to)
    if from == to then return x, y end
    local info = C_Map.GetMapInfo(from)
    while info and info.parentMapID ~= 0 and info.parentMapID ~= to do info = C_Map.GetMapInfo(info.parentMapID) end
    if not info or info.parentMapID ~= to then return end
    local left, right, top, bottom = C_Map.GetMapRectOnMap(from, to)
    if not left or right == left then return end
    return left + x * (right - left), top + y * (bottom - top)
end

local function Crafters()
    local people = {}
    local function add(who, prof, map, x, y, n)
        if not (map and x and y) or map == 0 then return end
        local c = people[who] or { who = who, profs = {}, map = map, x = x, y = y }
        c.profs[prof] = (c.profs[prof] or 0) + (n or 1)
        people[who] = c
    end
    for _, l in pairs(found) do add(l.who, l.r.prof, l.map, l.x, l.y) end
    for who, s in pairs(spots) do
        for _, prof in ipairs(s.profs) do add(who, prof, s.map, s.x, s.y) end
    end
    -- your own pin, so you can see what others would see
    if me and me.available ~= false and me.shareSpot ~= false then
        local map = C_Map.GetBestMapForUnit("player")
        local pos = map and C_Map.GetPlayerMapPosition(map, "player")
        if pos then
            local priced = {}
            for id in pairs(me.fees) do
                if Priced(id) then local prof = me.recipes[id].prof priced[prof] = (priced[prof] or 0) + 1 end
            end
            for _, prof in ipairs(MyProfs()) do
                if OnMap(prof) then add("You", prof, map, pos.x, pos.y, priced[prof]) end
            end
        end
    end
    return people
end

local function LineOf(prof)
    for line, p in pairs(PROF_ICONS) do
        local ok, info = pcall(C_TradeSkillUI.GetProfessionInfoBySkillLineID, line)
        if prof == p[1] or (ok and info and info.professionName == prof) then return line end
    end
end
local function ProfIcon(prof)
    local line = LineOf(prof)
    return line and "Interface\\Icons\\" .. PROF_ICONS[line][2] or LOGO
end

local PROF_ORDER = { 164, 333, 171, 197, 165, 202, 185 }
local PROF_ABOUT = { [164] = "Weapons and plate", [333] = "Boosts for your gear", [171] = "Potions and transmutes", [197] = "Cloth armor and bags",
    [165] = "Leather and mail armor", [202] = "Gadgets and explosives", [185] = "Food with bonuses" }
local function ProfName(line)
    local ok, info = pcall(C_TradeSkillUI.GetProfessionInfoBySkillLineID, line)
    return ok and info and info.professionName or PROF_ICONS[line][1]
end

-- the professions this character has learned: skill line -> level; nil if the game can't say
local function Learned()
    if not GetProfessions then return nil end
    local list = {}
    for _, index in pairs({ GetProfessions() }) do
        local _, _, rank, most, _, _, line = GetProfessionInfo(index)
        if line then list[line] = (rank or 0) .. " / " .. (most or 0) end
    end
    return list
end

-- the profession tiles, four above three; onPick gets the profession's name and skill line
local function Tiles(parent, y, onPick)
    local tiles = {}
    for i = 1, #PROF_ORDER do
        local b = Card(parent, (i > 4 and 116 or 16) + (i - 1) % 4 * 200, y - math.floor((i - 1) / 4) * 172, 188, 160, function(self) onPick(self.prof, self.line) end)
        b.icon = ItemIcon(b, 62, -20, 64)
        b.name = Centered(b, 8, -98, 172, "GameFontHighlightMedium")
        b.sub = Centered(b, 8, -122, 172, nil, COLOR.dim)
        function b:Look(line, sub, off)
            self.line, self.prof, self.off = line, ProfName(line), off
            self.icon:Look(ProfIcon(self.prof))
            self.icon:SetDesaturated(off and true or false)
            self:SetAlpha(off and 0.45 or 1)
            self.name:SetText(self.prof)
            self.sub:SetText(sub)
        end
        tiles[i] = b
    end
    return tiles
end

local UpdatePins, OpenCrafter, Changed

-- which kinds of crafters you want to see on the world map; saved for all your characters
local function MapShows(line) return not CraftMatchDB.mapHide[line] end
local function ToggleMap(line)
    CraftMatchDB.mapHide[line] = MapShows(line) or nil
    Changed()
end

local function MapMenu(owner)
    MenuUtil.CreateContextMenu(owner, function(_, root)
        for _, line in ipairs(PROF_ORDER) do
            root:CreateCheckbox(Mark(ProfIcon(ProfName(line)), 16) .. ProfName(line), function() return MapShows(line) end, function() ToggleMap(line) end)
        end
        root:CreateButton("Show all professions", function() wipe(CraftMatchDB.mapHide) Changed() end)
        root:CreateButton("Hide all professions", function()
            for _, line in ipairs(PROF_ORDER) do CraftMatchDB.mapHide[line] = true end
            Changed()
        end)
        root:CreateCheckbox("Favourites only", function() return mapFavs end, function() mapFavs = not mapFavs UpdatePins() end)
        root:CreateButton("Find crafters again", function() FindCrafters() end)
    end)
end

-- the row of profession icons at the bottom of the map: click one to hide or show those crafters
local function MapIcons(parent)
    local icons = {}
    for i, line in ipairs(PROF_ORDER) do
        local b = CreateFrame("Button", nil, parent)
        b:SetPoint("LEFT", parent, "RIGHT", 6 + (i - 1) * 28, 0)
        b:SetSize(24, 24)
        b.line = line
        b.icon = ItemIcon(b, 0, 0, 24)
        function b:Look()
            local on = MapShows(line)
            self.icon:Look(ProfIcon(ProfName(line)))
            self.icon:SetDesaturated(not on)
            self:SetAlpha(on and 1 or 0.5)
        end
        b:SetScript("OnClick", function() ToggleMap(line) end)
        b:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine(ProfName(line))
            GameTooltip:AddLine(MapShows(line) and "Click to hide these crafters" or "Click to show these crafters", 1, 1, 1)
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        icons[i] = b
    end
    return icons
end

-- crafters sit above the map's own shading but under all of its icons, so flight points and quests stay on top;
-- your own badge goes above everything, or your arrow would hide it
local function PinLevel(mine)
    local ok, level = pcall(function()
        return WorldMapFrame:GetPinFrameLevelsManager():GetValidFrameLevel(mine and "PIN_FRAME_LEVEL_GROUP_MEMBER" or "PIN_FRAME_LEVEL_MAP_HIGHLIGHT")
    end)
    return (ok and type(level) == "number" and level > 0 and level or mine and 2990 or 2008) + 1
end

-- a round profession badge with a light that circles it
local function CreatePin(canvas)
    local p = CreateFrame("Frame", nil, canvas)
    p:SetSize(26, 26)
    p:EnableMouse(true)
    p.halo = p:CreateTexture(nil, "BACKGROUND")
    p.halo:SetPoint("CENTER")
    p.halo:SetSize(50, 50)
    p.halo:SetTexture(GLOW)
    p.halo:SetBlendMode("ADD")
    p.halo:SetVertexColor(1, 0.85, 0.4, 0.7)
    p.icon = p:CreateTexture(nil, "ARTWORK")
    p.icon:SetPoint("CENTER")
    p.icon:SetSize(22, 22)
    p.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    local mask = p:CreateMaskTexture()
    mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    mask:SetPoint("CENTER")
    mask:SetSize(22, 22)
    p.icon:AddMaskTexture(mask)
    local ring = p:CreateTexture(nil, "OVERLAY", nil, 1)
    ring:SetPoint("CENTER")
    ring:SetSize(44, 44)
    ring:SetTexture(ART .. "Ring")
    p.glow = p:CreateTexture(nil, "OVERLAY", nil, 2)
    p.glow:SetPoint("CENTER")
    p.glow:SetSize(44, 44)
    p.glow:SetTexture(ART .. "Swoosh")
    p.glow:SetBlendMode("ADD")
    p.spin = p.glow:CreateAnimationGroup()
    p.spin:SetLooping("REPEAT")
    local turn = p.spin:CreateAnimation("Rotation")
    turn:SetDegrees(-360)
    turn:SetOrigin("CENTER", 0, 0)
    turn:SetDuration(2)
    turn:SetSmoothing("IN_OUT")
    p.count = p:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
    p.count:SetPoint("BOTTOMRIGHT", 5, -4)
    p:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(#self.lines > 1 and #self.lines .. " crafters" or "Crafter")
        for i = 1, math.min(#self.lines, 15) do GameTooltip:AddLine(self.lines[i], 1, 1, 1) end
        if #self.lines > 15 then GameTooltip:AddLine("and " .. (#self.lines - 15) .. " more") end
        GameTooltip:AddLine(self.people[1] == "You" and #self.people == 1 and "Click to open your shop" or "Click to see prices", 0.72, 0.69, 0.78)
        GameTooltip:Show()
    end)
    p:SetScript("OnLeave", function() GameTooltip:Hide() end)
    p:SetScript("OnMouseUp", function(self, button)
        if button ~= "LeftButton" then return end
        if #self.people == 1 then OpenCrafter(self.people[1]) return end
        local people = self.people
        MenuUtil.CreateContextMenu(self, function(_, root)
            for i, who in ipairs(people) do root:CreateButton(self.lines[i], function() OpenCrafter(who) end) end
        end)
    end)
    return p
end

local PIN_SIZE = 1.7 -- badges are drawn at 26, so 44 on screen
local pinScale -- the map zoom the pins were last drawn for
function UpdatePins()
    if not CraftMatchDB or not WorldMapFrame or not WorldMapFrame:IsShown() then return end
    local enabled = CraftMatchDB.mapPins ~= false
    if not mapButton then
        mapButton = Arrow(Button(WorldMapFrame.ScrollContainer, "", 0, 0, 170, MapMenu))
        mapButton:ClearAllPoints()
        mapButton:SetPoint("BOTTOMLEFT", 8, 8)
        mapButton:SetFrameLevel(3000)
        mapButton.icons = MapIcons(mapButton)
        -- pins sit on the map, so without this they would grow when you zoom in
        CreateFrame("Frame", nil, WorldMapFrame):SetScript("OnUpdate", function()
            if WorldMapFrame:GetCanvas():GetScale() ~= pinScale then UpdatePins() end
        end)
    end
    mapButton:SetShown(enabled)
    local kinds = 0
    for _, b in ipairs(mapButton.icons) do
        b:Look()
        if MapShows(b.line) then kinds = kinds + 1 end
    end
    mapButton:SetText((mapFavs and "Favourites: " or "Crafters: ") .. (kinds == #PROF_ORDER and "all" or kinds .. " of " .. #PROF_ORDER))
    local canvas, map = WorldMapFrame:GetCanvas(), WorldMapFrame:GetMapID()
    pinScale = canvas:GetScale()
    if pinScale <= 0 then return end
    local w, h, list, groups = canvas:GetWidth() * pinScale, canvas:GetHeight() * pinScale, {}, {}
    for who, c in pairs(enabled and Crafters() or {}) do
        for prof in pairs(c.profs) do
            local line = LineOf(prof)
            if line and not MapShows(line) then c.profs[prof] = nil end
        end
        if next(c.profs) and (not mapFavs or CraftMatchDB.favs[who]) then
            local x, y = Project(c.map, c.x, c.y, map)
            if x then c.px, c.py, c.fav = x * w, y * h, CraftMatchDB.favs[who] and true or false list[#list + 1] = c end
        end
    end
    -- you first, then favourites, then by name, so pins don't swap places while you zoom
    table.sort(list, function(a, b)
        if (a.who == "You") ~= (b.who == "You") then return a.who == "You" end
        if a.fav ~= b.fav then return a.fav end
        return a.who < b.who
    end)
    -- crafters whose badges would overlap share one; zoom in and they separate
    for _, c in ipairs(list) do
        local g
        for _, o in ipairs(groups) do
            if (o.px - c.px) ^ 2 + (o.py - c.py) ^ 2 < 38 ^ 2 then g = o break end
        end
        if not g then
            g = { px = c.px, py = c.py, fav = c.fav, lines = {}, people = {}, profs = {} }
            groups[#groups + 1] = g
        end
        g.fav = g.fav or c.fav
        local profs = {}
        for prof, n in pairs(c.profs) do
            profs[#profs + 1] = prof
            g.profs[prof] = (g.profs[prof] or 0) + n
        end
        table.sort(profs)
        g.lines[#g.lines + 1] = c.who .. " - " .. table.concat(profs, ", ")
        g.people[#g.people + 1] = c.who
    end
    for i, g in ipairs(groups) do
        local p = pins[i] or CreatePin(canvas)
        pins[i] = p
        -- the badge shows the profession with the most priced crafts
        local best
        for prof, n in pairs(g.profs) do
            if not best or n > g.profs[best] or (n == g.profs[best] and prof < best) then best = prof end
        end
        p.lines, p.people = g.lines, g.people
        p.icon:SetTexture(ProfIcon(best))
        p.count:SetText(#g.lines > 1 and #g.lines or "")
        local glow = CraftMatchDB.glow ~= false
        p.halo:SetShown(glow and g.fav)
        p.glow:SetShown(glow)
        if g.fav then p.glow:SetVertexColor(1, 1, 0.85) else p.glow:SetVertexColor(1, 0.82, 0.45) end
        -- same size on screen at every zoom; favourites are a little bigger
        local scale = PIN_SIZE * (g.fav and 1.2 or 1) / pinScale
        local mine = g.people[1] == "You"
        p:SetFrameLevel(PinLevel(mine))
        p:SetScale(scale)
        p:ClearAllPoints()
        p:SetPoint("CENTER", canvas, "TOPLEFT", g.px / pinScale / scale, (mine and 36 or 0) / pinScale / scale - g.py / pinScale / scale) -- yours floats above your arrow
        p:Show()
        if glow and not p.spin:IsPlaying() then p.spin:Play() end
    end
    for i = #groups + 1, #pins do pins[i]:Hide() end
end

local function Where()
    if me.shareSpot == false then return 0, 0, 0 end
    local map = C_Map.GetBestMapForUnit("player")
    local pos = map and C_Map.GetPlayerMapPosition(map, "player")
    if not pos then return 0, 0, 0 end
    return map, string.format("%.3f", pos.x), string.format("%.3f", pos.y)
end

-- the scan buttons double as a progress bar. The game never says how many items there are,
-- so the percentage compares with your last full scan; the first scan only counts items.
local scan = { count = 0, buttons = {} }

local function DrawScan()
    local total = CraftMatchDB.scanSize
    local part = scanner and total and total > 0 and math.min(scan.count / total, 0.99)
    for _, b in ipairs(scan.buttons) do
        b.fill:SetShown(scanner ~= nil)
        b.fill:SetWidth(math.max(b.room * (part or 1), 1))
        if scanner and not part then b.pulse:Play() else b.pulse:Stop() end
        if part then b:SetText("Scanning: " .. math.floor(part * 100) .. "%")
        elseif scanner then b:SetText("Scanning: " .. scan.count .. " items")
        else b:SetText(scan.note or "Scan auction house") end
    end
end

local function EndScan(note, message)
    scanner:Cancel()
    scanner = nil
    scan.note = note
    Say("" .. message)
    DrawScan()
    Refresh()
    C_Timer.After(5, function() scan.note = nil DrawScan() end)
end

local function ScanAH()
    if scanner then EndScan("Scan stopped", "scan stopped. The prices found so far are saved.") return end
    if not ahOpen then Say("open the auction house first.") return end
    scan.count, scan.note = 0, nil
    Say("scanning. Keep the auction house open.")
    local waited = 0
    scanner = C_Timer.NewTicker(1, function()
        waited = waited + 1
        if not ahOpen then EndScan("Scan stopped", "scan stopped because the auction house was closed.")
        elseif waited > 600 then EndScan("Scan stopped", "scan stopped, it was taking too long.")
        elseif waited > 2 and C_AuctionHouse.HasFullBrowseResults() then
            if scan.count > 0 then CraftMatchDB.scanSize = scan.count end
            EndScan("Scan finished", "scan finished, " .. scan.count .. " items checked.")
        elseif waited > 2 and C_AuctionHouse.IsThrottledMessageSystemReady() then
            C_AuctionHouse.RequestMoreBrowseResults()
        end
    end)
    DrawScan()
    -- ask last, so the first batch of items is counted too
    C_AuctionHouse.SendBrowseQuery({ searchString = "", sorts = {}, filters = {}, itemClassFilters = {} })
end

local function ScanButton(parent, x, y, w, h)
    local b = Button(parent, "", x, y, w, ScanAH, nil, h, MARK.coins)
    b.room = w - 2
    b.fill = b:CreateTexture(nil, "ARTWORK")
    b.fill:SetPoint("TOPLEFT", 1, -1)
    b.fill:SetSize(b.room, (h or 24) - 2)
    b.fill:SetColorTexture(0.46, 0.28, 0.66)
    b.pulse = b.fill:CreateAnimationGroup()
    b.pulse:SetLooping("BOUNCE")
    local fade = b.pulse:CreateAnimation("Alpha")
    fade:SetFromAlpha(1)
    fade:SetToAlpha(0.3)
    fade:SetDuration(0.8)
    b:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(scanner and "Click to stop the scan" or "Reads current prices while the auction house is open", 1, 1, 1)
        GameTooltip:Show()
    end)
    b:HookScript("OnLeave", function() GameTooltip:Hide() end)
    scan.buttons[#scan.buttons + 1] = b
    DrawScan()
    return b
end
local function Send(msg, kind, target) C_ChatInfo.SendAddonMessage(PREFIX, msg, kind, target) end

-- ask crafters for one craft, or for everything when text is empty
function FindCrafters(text)
    text = strtrim(((text or ""):gsub("[~|]", " "))):lower()
    local focus = GetCurrentKeyBoardFocus()
    if focus then focus:ClearFocus() end
    picking.buyer = false
    local since = lastAsk and GetTime() - lastAsk.time or 99
    if since < 2 or (since < 15 and lastAsk.text == text) then
        Say("already asking, give it a few seconds.")
        Refresh()
        return
    end
    lastAsk = { text = text, time = GetTime() }
    whoFilter = nil
    wipe(found)
    wipe(spots)
    UpdatePins()
    local msg = "Q~" .. token .. "~" .. text
    local id = GetChannelName(CHANNEL)
    if id and id > 0 then Send(msg, "CHANNEL", id) end
    if IsInGuild() then Send(msg, "GUILD") end
    Say(text == "" and "asking for available crafters..." or "asking who can craft \"" .. text .. "\"...")
    Refresh()
    -- redraw once the wait is over, so an empty list can say nobody answered
    C_Timer.After(15.5, function() if not GetCurrentKeyBoardFocus() then Refresh() end end)
end

local function Answer(to, from, text)
    if me.available == false then return end
    -- the same question arrives twice from guild members (channel and guild), so answer it once
    local last = asked[to]
    if last and last.from == from and last.text == text and GetTime() - last.time < 10 then return end
    asked[to] = { from = from, text = text, time = GetTime() }
    -- a new search replaces whatever we were still sending them
    for i = #queue, 1, -1 do
        if queue[i][1] == to then table.remove(queue, i) end
    end
    local zone, turn = GetZoneText(), TURN[me.turn or 0] and me.turn or 0
    local map, x, y = Where()
    local any = false
    for id, f in pairs(me.fees) do
        local r = me.recipes[id]
        if Priced(id) and Matches(r, text) then
            any = true
            local show = OnMap(r.prof)
            queue[#queue + 1] = { to, table.concat({ "L", id, r.name, r.prof, zone, r.item or 0, r.icon or 0,
                f.own or -1, f.incl or -1, f.mode == "item" and 1 or 0, me.markup or 0, GetGuildInfo("player") or "",
                show and map or 0, show and x or 0, show and y or 0, turn, 1 }, "~") } -- the last 1: this crafter can receive requests
            local mats = {}
            for _, m in ipairs(r.mats or {}) do
                mats[#mats + 1] = m.item .. ":" .. m.qty .. ":" .. (f.mats and f.mats[m.item] or -1)
            end
            queue[#queue + 1] = { to, "M~" .. id .. "~" .. table.concat(mats, ",") }
        end
    end
    -- your map pin, with only the professions you chose to show
    if map ~= 0 and (any or text == "") then
        local profs = {}
        for _, prof in ipairs(MyProfs()) do
            if OnMap(prof) then profs[#profs + 1] = prof end
        end
        if #profs > 0 then queue[#queue + 1] = { to, table.concat({ "P", map, x, y, table.concat(profs, ",") }, "~") } end
    end
end

local function Receive(msg, sender)
    local part = { strsplit("~", (msg:gsub("|", ""))) }
    if part[1] == "Q" then
        if part[2] ~= token then Answer(sender, part[2], part[3] or "") req.Vouch(sender) end
        return
    end
    if part[1] == "P" then
        local map, x, y = tonumber(part[2]), tonumber(part[3]), tonumber(part[4])
        if map and x and y then
            local profs = {}
            for _, prof in ipairs({ strsplit(",", part[5] or "") }) do
                if IsCraft(prof) then profs[#profs + 1] = prof end
            end
            spots[sender] = { map = map, x = x, y = y, profs = profs }
            UpdatePins()
        end
        return
    end
    if part[1] == "V" then
        req.Vouched(part, sender)
        if not GetCurrentKeyBoardFocus() then Refresh() end
        return
    end
    if req.Receive(part, sender) then return end
    local key = sender .. "#" .. (part[2] or "")
    local function money(v) v = tonumber(v) return v and v >= 0 and v or nil end
    if part[1] == "L" and #part >= 11 then
        local item = tonumber(part[6])
        -- players on 0.11.0 can still send the wrong profession
        local prof = ProfOf(tonumber(part[2]) or 0, part[4])
        if not prof then return end
        found[key] = { who = sender, guild = part[12], map = tonumber(part[13]), x = tonumber(part[14]), y = tonumber(part[15]), zone = part[5], markup = tonumber(part[11]) or 0, turn = tonumber(part[16]), asks = part[17] == "1",
            r = { name = part[3], prof = prof, item = item ~= 0 and item or nil, icon = tonumber(part[7]), mats = {} },
            f = { own = money(part[8]), incl = money(part[9]), mode = part[10] == "1" and "item" or nil, mats = {} } }
    elseif part[1] == "M" and found[key] then
        for item, qty, price in (part[3] or ""):gmatch("(%d+):(%d+):(%-?%d+)") do
            table.insert(found[key].r.mats, { item = tonumber(item), qty = tonumber(qty) })
            found[key].f.mats[tonumber(item)] = money(price)
        end
    end
    UpdatePins()
    if not GetCurrentKeyBoardFocus() then Refresh() end
end

-- the price being compared: with your own mats, or with mats included
local function PriceOf(l)
    if withMats then return (WithMats(l.r, l.f, l.markup)) end
    return l.f.own
end

local function Location(l)
    if not (l.map and l.x and l.y) or l.map == 0 then return l.zone end
    return string.format("%s (%d, %d)", l.zone, math.floor(l.x * 100 + 0.5), math.floor(l.y * 100 + 0.5))
end

local function Listings()
    local all, out, zone = {}, {}, GetZoneText()
    for id, f in pairs(me.fees) do
        local r = me.recipes[id]
        if r and (Wanted(r) or Priced(id)) then
            all[#all + 1] = { key = "me#" .. id, who = me.available ~= false and "You" or "You (shop closed)", zone = zone, r = r, f = f, markup = me.markup or 0, turn = me.turn }
        end
    end
    for key, l in pairs(found) do
        l.key = key
        all[#all + 1] = l
    end
    for _, l in ipairs(all) do
        local mine, price = GetGuildInfo("player"), PriceOf(l)
        if (not favOnly or CraftMatchDB.favs[l.who]) and (not guildOnly or (mine and l.guild == mine)) and (l.f.own or WithMats(l.r, l.f, l.markup)) and Matches(l.r, filter)
            and (not profFilter or l.r.prof == profFilter) and (not slotFilter or Category(l.r) == slotFilter)
            and (not zoneFilter or l.zone == zoneFilter) and (not whoFilter or l.who == whoFilter) and (not maxPrice or (price and price <= maxPrice)) then
            out[#out + 1] = l
        end
    end
    table.sort(out, function(a, b)
        if nearest and (a.zone == zone) ~= (b.zone == zone) then return a.zone == zone end
        local fa, fb = CraftMatchDB.favs[a.who], CraftMatchDB.favs[b.who]
        if fa ~= fb then return fa == true end
        local x, y = PriceOf(a) or math.huge, PriceOf(b) or math.huge
        if x ~= y then return x < y end
        return a.key < b.key
    end)
    return out, all
end

-- a scrolling list of cards
local function List(page, y, h, step)
    local scroll = CreateFrame("ScrollFrame", nil, page, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 16, y)
    scroll:SetSize(390, h)
    scroll.scrollBarHideable = true
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(390, 1)
    scroll:SetScrollChild(content)
    content.cards = {}
    content.step = step
    function content:Place(top, height)
        scroll:ClearAllPoints()
        scroll:SetPoint("TOPLEFT", 16, top)
        scroll:SetSize(390, height)
    end
    return content
end

local function Fill(content, list, key)
    local h = content.step - 6
    for i, e in ipairs(list) do
        local card = content.cards[i]
        if not card then
            card = Panel(content, 0, -(i - 1) * content.step, 390, h, "Button")
            card.icon = ItemIcon(card, 10, -(h - 34) / 2, 34)
            card.title = Text(card, 56, -8, "", nil, 188)
            card.sub = Text(card, 56, -25, "", nil, 188, COLOR.dim)
            card.turn = Text(card, 56, -41, "", nil, 188, COLOR.dim)
            card.price = RightText(card, 10, h > 50 and -13 or -7, "GameFontHighlightMedium", 132, COLOR.gold)
            card.alt = RightText(card, 10, h > 50 and -35 or -27, "GameFontHighlightSmall", 132, COLOR.dim)
            local function look(over)
                local on = card.key == selected[card.view]
                Paint(card, on and COLOR.on or over and COLOR.over or COLOR.panel, (on or over) and COLOR.violet or COLOR.line)
            end
            card.look = look
            card:SetScript("OnClick", function(self)
                local focus = GetCurrentKeyBoardFocus()
                if focus then focus:ClearFocus() end
                selected[view], content.picked = self.key, self.key
                Refresh()
            end)
            card:SetScript("OnEnter", function(self) look(true) Tip(self, self.item, self.spell, "ANCHOR_LEFT") end)
            card:SetScript("OnLeave", function() look(false) GameTooltip:Hide() end)
            content.cards[i] = card
        end
        card.key, card.item, card.spell, card.view = e.key, e.item, e.spell, key
        card.title:SetText(e.title)
        card.icon:Look(e.icon, e.quality)
        card.sub:SetText(e.sub)
        card.turn:SetText(e.turn or "")
        card.price:SetText(e.price or "")
        card.alt:SetText(e.alt or "")
        card.look(false)
        card:Show()
    end
    for i = #list + 1, #content.cards do content.cards[i]:Hide() end
    content:SetHeight(math.max(#list * content.step, 1))
end

-- the panel on the right; matsY is where its list of materials starts
local function Detail(page, y, h, matsY)
    local d = Panel(page, 440, y, 364, h)
    d.icon = ItemIcon(d, 14, -14, 40)
    d.title = Text(d, 66, -14, "", "GameFontHighlightMedium", 284)
    d.sub = Text(d, 66, -34, "", nil, 284, COLOR.dim)
    d.header = Text(d, 14, matsY, "", nil, 170)
    d.priceHead = RightText(d, 70, matsY, "GameFontHighlightSmall", 110, COLOR.dim)
    d.matsY = matsY - 18
    d.total = Text(d, 14, matsY - 188, "", nil, 336)
    d.ah = Text(d, 14, matsY - 204, "", "GameFontHighlightSmall", 336, COLOR.dim)
    d.rows = {}
    local hover = CreateFrame("Frame", nil, d)
    hover:SetPoint("TOPLEFT", 12, -12)
    hover:SetSize(340, 44)
    hover:EnableMouse(true)
    hover:SetScript("OnEnter", function(self) Tip(self, d.item, d.spell) end)
    hover:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return d
end

local function MatRow(d, i)
    local row = d.rows[i]
    if row then return row end
    row = CreateFrame("Frame", nil, d)
    row:SetSize(336, 20)
    row.icon = ItemIcon(row, 1, -1, 16)
    row.name = Text(row, 24, -4, "", nil, 150)
    row.price = RightText(row, 56, -4, nil, 104)
    row.have = RightText(row, 0, -4, nil, 52)
    row:EnableMouse(true)
    row:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        local price, source = AHPrice(self.item)
        GameTooltip:AddLine((C_Item.GetItemInfo(self.item)) or "Loading...")
        GameTooltip:AddLine("Auction price each: " .. (price and (Money(price) .. "(" .. source .. ")") or "unknown, search it at the auction house"), 1, 1, 1)
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    if d.save then row.input = MoneyInput(row, 184, 0, function(v) d.save(row.item, v) end) end
    d.rows[i] = row
    return row
end

-- how many you have of what you need: always with numbers, not only a color
local function Have(item, need)
    local have = C_Item.GetItemCount(item)
    return (have >= need and "|cff8fd18b" or "|cfff09a8c") .. math.min(have, need) .. " / " .. need .. "|r", have
end

local function DrawMats(d, r, f, editing, showPrices)
    local mats = r.mats or {}
    local step = math.min(21, math.floor(168 / math.max(#mats, 1)))
    local sum, known = 0, 0
    for i = 1, math.max(#mats, #d.rows) do
        local m = mats[i]
        if m then
            local row = MatRow(d, i)
            row.item = m.item
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", 14, d.matsY - (i - 1) * step)
            local name, icon, quality = ItemLook(m.item)
            row.icon:Look(icon, quality)
            row.name:SetText(m.qty .. " x " .. name)
            local price = f.mats and f.mats[m.item]
            local each = AHPrice(m.item)
            if each then sum, known = sum + each * m.qty, known + 1 end
            if editing then row.price:SetText("")
            elseif showPrices then row.price:SetText(Short(price))
            else row.price:SetText(each and Short(each * m.qty) or "|cff808080-|r") end
            row.have:SetText(d.save and "" or (Have(m.item, m.qty)))
            if row.input then
                row.input:SetShown(editing)
                row.input:Set(price)
            end
            row:Show()
        else
            d.rows[i]:Hide()
        end
    end
    d.ah:SetText(known > 0 and "Materials at auction prices: " .. Short(sum) .. (known < #mats and "(" .. known .. " of " .. #mats .. " known)" or "") or "")
    if #mats == 0 then d.header:SetText("|cffb8afc6Materials not known yet|r")
    else d.header:SetText(d.save and "Materials" or "You need") end
    d.priceHead:SetText(#mats == 0 and "" or editing and "Your price for all" or showPrices and "Crafter's price" or "Auction price")
end

local function TotalLine(r, f, markup)
    if f.mode ~= "item" then return "" end
    local total, sum = WithMats(r, f, markup)
    if not total then return "Price every material to offer this" end
    return "Materials " .. Short(sum) .. "+ " .. markup .. "% = |cfff3c95b" .. Short(total) .. "|r"
end

-- suggest just under the cheapest auction listing; your-mats fee is what's left after materials
local function Suggestion(r)
    if not r.item then return "" end
    local price = AHPrice(r.item)
    if not price then return "Tip: scan the auction house to get suggested prices." end
    local mine = math.floor(price * 0.95 / 100) * 100
    local mats = 0
    for _, m in ipairs(r.mats or {}) do
        local each = AHPrice(m.item)
        if not each then mats = nil break end
        mats = mats + each * m.qty
    end
    if not mats or #(r.mats or {}) == 0 then return "Suggested price with your mats: " .. Short(mine) end
    if mine <= mats then return "Sells for less than its materials, so no suggestion." end
    return "Suggested: fee " .. Short(mine - mats) .. "or with mats " .. Short(mine)
end

-- where the auction prices of these materials come from, with the date of the oldest one
local function ScanNote(mats)
    local oldest, other
    for _, m in ipairs(mats or {}) do
        local price, source = AHPrice(m.item)
        if source == "Auctionator" then other = true
        elseif price then oldest = math.min(oldest or math.huge, CraftMatchDB.ah[m.item].time) end
    end
    if oldest then return "your latest auction house scan (" .. date("%d %b %H:%M", oldest) .. ")" end
    return other and "Auctionator's latest auction house scan" or nil
end

local function PricedCount()
    local n = 0
    for id in pairs(me.fees) do if Priced(id) then n = n + 1 end end
    return n
end

-- "Select your profession": the ones you know come first, the rest are greyed out
local function DrawShopTiles(c)
    local known, total, priced = Learned(), {}, {}
    for id, r in pairs(me.recipes) do
        total[r.prof] = (total[r.prof] or 0) + 1
        if Priced(id) then priced[r.prof] = (priced[r.prof] or 0) + 1 end
    end
    local yours, others = {}, {}
    for _, line in ipairs(PROF_ORDER) do
        local list = (total[ProfName(line)] or not known or known[line]) and yours or others
        list[#list + 1] = line
    end
    for i, tile in ipairs(c.tiles) do
        local line = yours[i] or others[i - #yours]
        local prof = ProfName(line)
        local n = total[prof]
        tile:Look(line, n and n .. (n == 1 and " craft" or " crafts") .. (priced[prof] and ", " .. priced[prof] .. " priced" or "")
            or i > #yours and "Not learned" or known and "Skill " .. known[line] or "Click to open", i > #yours)
    end
    c.pickLine:SetText(#yours > 0 and "Pick one to set your prices. You can add your other professions later."
        or "You haven't learned a crafting profession yet. It lights up here once you do.")
    c.all:SetShown(next(me.recipes) ~= nil)
end

local function DrawCrafter()
    local c, cards = window.crafter, {}
    local n, open = PricedCount(), me.available ~= false
    if picking.crafter == nil then picking.crafter = n == 0 end
    c.picker:SetShown(picking.crafter)
    c.work:SetShown(not picking.crafter)
    if picking.crafter then DrawShopTiles(c) return end
    c.prof.mark = shopProf and ProfIcon(shopProf) or MARK.prof
    c.prof:SetText(shopProf or "All professions")
    -- new crafters see three steps; after that, whether the shop is open
    c.status:SetShown(n > 0)
    c.about:SetShown(n > 0)
    c.status:SetText(open and "|cff8fd18bYou're open for business|r" or "|cfff09a8cYour shop is closed|r")
    c.about:SetText(open and "Buyers can find your " .. n .. (n == 1 and " priced craft" or " priced crafts") .. " while you're online."
        or "Nobody can see your crafts or your map pin.")
    c.open:SetText(open and "Close shop" or "Open shop")
    local read = false -- have we seen this profession's recipes yet?
    for _, r in pairs(me.recipes) do read = read or not shopProf or r.prof == shopProf end
    local done = { read, n > 0, open }
    for i, step in ipairs(c.steps) do
        step:SetShown(n == 0)
        step:SetText((done[i] and "|TInterface\\RaidFrame\\ReadyCheck-Ready:14|t " or i .. ". ") .. step.label)
        step:SetTextColor(unpack(done[i] and COLOR.dim or COLOR.text))
    end
    local listed = false
    for _, e in ipairs(Recipes(shopProf)) do
        local r, f = me.recipes[e.id], me.fees[e.id]
        listed = listed or e.id == selected.crafter
        local title, icon, quality = ItemLook(r.item, r.name, r.icon)
        local priced = Priced(e.id)
        local incl = priced and WithMats(r, f, me.markup or 0)
        cards[#cards + 1] = { key = e.id, title = title, icon = icon, quality = quality, item = r.item, spell = e.id, sub = Mark(ProfIcon(r.prof), 12) .. r.prof,
            price = priced and Short(f.own or incl) or "|cff808080Not priced|r",
            alt = priced and (f.own and (incl and "Incl. mats: " .. Short(incl) or "fee only") or "mats included") or "" }
    end
    if not listed then selected.crafter = cards[1] and cards[1].key end
    Fill(c.list, cards, "crafter")
    c.empty:SetShown(#cards == 0)
    c.empty:SetText(read and "None of your recipes are on the short list.\nClick 'All recipes: off' above to see everything you can make."
        or "Open your " .. (shopProf or "profession") .. " window once.\nCraftMatch reads your recipes for you.")
    c.openProf:SetShown(#cards == 0 and not read and shopProf ~= nil)
    if shopProf then
        c.openProf.mark = ProfIcon(shopProf)
        c.openProf:SetText("Open " .. shopProf)
    end
    local d, id = c.detail, selected.crafter
    d:SetShown(id ~= nil)
    if not id then return end
    local r, f = me.recipes[id], me.fees[id] or {}
    local title, icon, quality = ItemLook(r.item, r.name, r.icon)
    d.title:SetText(title)
    d.icon:Look(icon, quality)
    d.sub:SetText(Mark(ProfIcon(r.prof), 12) .. r.prof)
    d.item, d.spell = r.item, id
    d.suggest:SetText(Suggestion(r))
    d.own:Set(f.own)
    local item = f.mode == "item"
    d.single:SetOn(not item)
    d.each:SetOn(item)
    d.one:SetShown(not item)
    d.one:Set(f.incl)
    d.markup:SetShown(item)
    d.fromAH:SetShown(item and #(r.mats or {}) > 0)
    local note = item and ScanNote(r.mats)
    d.scanNote:SetText(note and "Auction prices are from " .. note .. "." or "")
    d.markup:SetText(tostring(me.markup or 0))
    d.markup:SetCursorPosition(0)
    d.priceLabel:SetText(item and "Markup % (all your crafts)" or Mark(MARK.crate) .. "Price with mats")
    DrawMats(d, r, f, item, false)
    d.total:SetText(TotalLine(r, f, me.markup or 0))
end

local function Name(who) return Ambiguate and Ambiguate(who, "none") or who end

local function DrawEmpty(e)
    local narrowed = slotFilter or zoneFilter or maxPrice or favOnly or guildOnly or whoFilter
    local filtered = profFilter or narrowed
    local title, line, action
    if not lastAsk then
        title, line, action = "What do you need crafted?", "Type it above and press Enter, or look at everything crafters offer right now.", "Browse all crafts"
    elseif not filter:find(lastAsk.text, 1, true) then
        title, line = "Ready to search", "Press Enter to ask crafters about this."
    elseif GetTime() - lastAsk.time < 15 then
        title, line = "Asking crafters...", "Answers usually arrive within a few seconds."
    elseif profFilter and not narrowed and filter == "" then
        title, line, action = "No " .. profFilter .. " crafters found right now", "Try another profession, or come back a little later.", "Pick another profession"
    elseif filtered then
        title, line, action = "Nobody online matches this right now", "Your filters may be hiding some crafters.", "Clear filters"
    else
        title, line, action = "Nobody online matches this right now", "Try a shorter word, or come back a little later.", "Browse all crafts"
    end
    e.title:SetText(title)
    e.line:SetText(line)
    e.action:SetShown(action ~= nil)
    e.action.does = action
    e.action.mark = action == "Pick another profession" and MARK.prof or action == "Browse all crafts" and MARK.find or nil
    e.action:SetText(action or "")
end

-- the kinds of craft in the chosen profession, as small tiles above the results: all, the biggest, and a menu for the rest
local function DrawKinds(b, all)
    local counts, icons, kinds, total = {}, {}, {}, 0
    for _, l in ipairs(profFilter and all or {}) do
        if l.r.prof == profFilter and (l.f.own or WithMats(l.r, l.f, l.markup)) then
            local kind = Category(l.r)
            if not counts[kind] then
                counts[kind], kinds[#kinds + 1] = 0, kind
                icons[kind] = select(2, ItemLook(l.r.item, l.r.name, l.r.icon))
            end
            counts[kind], total = counts[kind] + 1, total + 1
        end
    end
    local show = #kinds > 1
    if show then b.list:Place(-222, 362) else b.list:Place(-166, 418) end
    table.sort(kinds, function(x, y)
        if counts[x] ~= counts[y] then return counts[x] > counts[y] end
        return x < y
    end)
    local slots = { { label = "All", icon = profFilter and ProfIcon(profFilter), n = total } }
    local more = #kinds > 4
    for i = 1, more and 3 or #kinds do slots[#slots + 1] = { label = kinds[i], value = kinds[i], icon = icons[kinds[i]], n = counts[kinds[i]] } end
    if more then
        -- a kind picked from the menu takes the last tile, so you always see what is chosen
        local seen = not slotFilter or not counts[slotFilter]
        for _, s in ipairs(slots) do seen = seen or s.value == slotFilter end
        if not seen then slots[4] = { label = slotFilter, value = slotFilter, icon = icons[slotFilter], n = counts[slotFilter] } end
        slots[5] = { label = "More...", icon = "Interface\\Icons\\" .. MARK.prof, menu = true }
    end
    local w = #slots > 4 and 74 or 94 -- fewer tiles leave room for longer names
    for i, tile in ipairs(b.kinds) do
        local s = show and slots[i]
        tile:SetShown(s and true or false)
        if s then
            tile.slot = s
            tile:ClearAllPoints()
            tile:SetPoint("TOPLEFT", 16 + (i - 1) * (w + (w == 74 and 5 or 4)), -166)
            tile:SetSize(w, 50)
            tile.icon:Move((w - 24) / 2, -5)
            tile.name:SetWidth(w - 6)
            tile.icon:Look(s.icon)
            tile.name:SetText(s.label)
            tile:SetOn(not s.menu and s.value == slotFilter)
        end
    end
end

local function DrawBuyer()
    local b = window.buyer
    b.picker:SetShown(picking.buyer)
    b.results:SetShown(not picking.buyer)
    local list, all = Listings()
    local cards, chosen = {}, nil
    if picking.buyer then
        local offers = {}
        for _, l in ipairs(lastAsk and all or {}) do
            if l.f.own or WithMats(l.r, l.f, l.markup) then offers[l.r.prof] = (offers[l.r.prof] or 0) + 1 end
        end
        for i, line in ipairs(PROF_ORDER) do
            local n = offers[ProfName(line)]
            b.tiles[i]:Look(line, n and n .. (n == 1 and " offer found" or " offers found") or PROF_ABOUT[line])
        end
        return
    end
    DrawKinds(b, all)
    for _, l in ipairs(list) do
        if l.key == b.list.picked then chosen = l end
    end
    chosen = chosen or list[1] -- until you click one, show the best match
    selected.buyer = chosen and chosen.key
    for _, l in ipairs(list) do
        local title, icon, quality = ItemLook(l.r.item, l.r.name, l.r.icon)
        local incl = WithMats(l.r, l.f, l.markup)
        cards[#cards + 1] = { key = l.key, title = title, icon = icon, quality = quality, item = l.r.item, spell = tonumber(l.key:match("#(%d+)$")),
            sub = (CraftMatchDB.favs[l.who] and "|TInterface\\TargetingFrame\\UI-RaidTargetingIcon_1:12|t " or "") .. Name(l.who) .. " - " .. l.zone,
            turn = Mark(MARK.time, 12) .. (TURN[l.turn or 0] or "Time not given"),
            price = Short(PriceOf(l)), alt = withMats and "My mats: " .. Short(l.f.own) or "Incl. mats: " .. Short(incl) }
    end
    Fill(b.list, cards, "buyer")
    b.empty:SetShown(#cards == 0)
    b.who:SetShown(whoFilter ~= nil)
    b.who:SetText(whoFilter and "Only " .. Name(whoFilter) .. " - show everyone" or "")
    b.back:SetShown(not whoFilter)
    b.count:SetShown(#cards > 0 and not whoFilter)
    b.sort:SetShown(#cards > 0)
    b.count:SetText(#cards .. (#cards == 1 and " result" or " results") .. (lastAsk and GetTime() - lastAsk.time < 6 and ", asking..." or ""))
    if #cards == 0 then DrawEmpty(b.empty) end
    local d = b.detail
    d:SetShown(chosen ~= nil)
    if not chosen then return end
    local r, f, mine = chosen.r, chosen.f, not found[chosen.key]
    d.listing, d.mats = chosen, r.mats
    d.item, d.spell = r.item, tonumber(chosen.key:match("#(%d+)$"))
    local title, icon, quality = ItemLook(r.item, r.name, r.icon)
    d.title:SetText(title)
    d.icon:Look(icon, quality)
    d.sub:SetText(Name(chosen.who) .. " - " .. Location(chosen))
    d.turn:SetText(Mark(MARK.time, 12) .. "Usually takes: " .. (TURN[chosen.turn or 0] or "not given"))
    d.known:SetText(mine and "" or req.Known(chosen.who))
    d.ownValue:SetText(Short(f.own))
    d.inclValue:SetText(Short((WithMats(r, f, chosen.markup))))
    DrawMats(d, r, f, false, f.mode == "item")
    d.total:SetText(WithMats(r, f, chosen.markup) and TotalLine(r, f, chosen.markup) or "")
    -- crafters on an older version can't receive requests, so there you whisper as before
    local pending = not mine and req.Pending(chosen.who, d.spell)
    local asks = not mine and (chosen.asks or pending)
    d.main.mark = mine and MARK.shop or asks and MARK.ask or MARK.letter
    d.main:SetText(mine and "Edit in My shop" or pending and "See your request" or asks and "Request this craft" or "Whisper " .. Name(chosen.who))
    d.main:SetWidth(asks and 220 or 336)
    d.whisper:SetShown(asks and true or false)
    d.fav:SetShown(not mine)
    d.fav:SetOn(CraftMatchDB.favs[chosen.who] and true or false)
    d.fav:SetText(CraftMatchDB.favs[chosen.who] and "Favourited" or "Favourite")
    d.map:SetShown(not mine and (chosen.map or 0) ~= 0)
end

local DrawShop

local function DrawHome()
    local h, offers, items = window.home, 0, 0
    for _ in pairs(found) do offers = offers + 1 end
    for _ in pairs(me.shop) do items = items + 1 end
    h.buy.status:SetText(offers > 0 and offers .. (offers == 1 and " offer" or " offers") .. " found so far" or "Find a crafter")
    local n = PricedCount()
    h.sell.status:SetText(n == 0 and "Set up my shop" or (me.available ~= false and "Shop open, " or "Shop closed, ") .. n .. (n == 1 and " craft priced" or " crafts priced"))
    h.ask.line:SetText(req.Summary())
    h.list.line:SetText(items == 0 and "Keeps track of the materials you still need." or items .. (items == 1 and " material" or " materials") .. " on your list")
end

function Refresh()
    if not window or not window:IsShown() then return end
    for key, tab in pairs(window.tabs) do
        window[key]:SetShown(view == key)
        tab:SetOn(view == key)
    end
    for _, sync in ipairs(window.sync) do sync() end
    if view == "crafter" then DrawCrafter() elseif view == "buyer" then DrawBuyer() elseif view == "home" then DrawHome() elseif view == "requests" then req.Draw() end
    local waiting = req.Attention()
    window.tabs.requests:SetText(waiting > 0 and "Requests (" .. waiting .. ")" or "Requests")
    DrawShop()
end

-- a setting changed: update the map, the window and the options page
local options
function Changed()
    UpdatePins()
    Refresh()
    if options then options.sync() end
end

local function TurnMenu(owner)
    MenuUtil.CreateContextMenu(owner, function(_, root)
        for i, label in ipairs(TURN) do
            root:CreateButton(label, function() me.turn = i Changed() end)
        end
        root:CreateButton("Don't say", function() me.turn = nil Changed() end)
    end)
end

local function ProfMenu(owner)
    MenuUtil.CreateContextMenu(owner, function(_, root)
        local list = MyProfs()
        if #list == 0 then root:CreateButton("Open a profession window first", function() end) end
        for _, prof in ipairs(list) do
            root:CreateCheckbox(Mark(ProfIcon(prof), 16) .. prof, function() return OnMap(prof) end, function()
                me.mapProfs[prof] = not OnMap(prof)
                Changed()
            end)
        end
    end)
end

local function Go(key)
    local focus = GetCurrentKeyBoardFocus()
    if focus then focus:ClearFocus() end
    local moved = view ~= key
    view = key
    Refresh()
    if moved and window then window[key].fade:Play() end
end

local function Fee()
    local f = me.fees[selected.crafter] or {}
    me.fees[selected.crafter] = f
    return f
end

local function UpdateTotal()
    local d = window.crafter.detail
    d.total:SetText(TotalLine(me.recipes[selected.crafter], Fee(), me.markup or 0))
end

local function SearchAH(item)
    if not ahOpen then Say("open the auction house, then click the item again.") return end
    if scanner then Say("wait for the scan to finish.") return end
    local name = C_Item.GetItemInfo(item)
    if not name then C_Item.RequestLoadItemDataByID(item) Say("still loading, click again.") return end
    C_AuctionHouse.SendBrowseQuery({ searchString = name, sorts = {}, filters = {}, itemClassFilters = {} })
end

-- the shopping list is shown on its own page and in a small window for the auction house
local shops, small = {}, nil

local function ShopList(parent, x, y, w, h)
    local s = { parent = parent, w = w, rows = {} }
    local scroll = CreateFrame("ScrollFrame", nil, parent, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", x, y)
    scroll:SetSize(w, h)
    scroll.scrollBarHideable = true
    s.content = CreateFrame("Frame", nil, scroll)
    s.content:SetSize(w, 1)
    scroll:SetScrollChild(s.content)
    s.empty = Text(parent, x, y - 8, "Nothing on your list yet.\nFind a craft and click 'Add mats to list'.", nil, nil, COLOR.dim)
    s.total = Text(parent, x, y - h - 8, "", nil, w)
    shops[#shops + 1] = s
    return s
end

local function ShopRow(s, i)
    local row = CreateFrame("Button", nil, s.content)
    row:SetSize(s.w, 28)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * 28)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    local shine = row:CreateTexture(nil, "HIGHLIGHT")
    shine:SetAllPoints()
    shine:SetColorTexture(1, 1, 1, 0.07)
    row.tick = Icon(row, 0, -6, 16)
    row.tick:SetTexture("Interface\\RaidFrame\\ReadyCheck-Ready")
    row.icon = ItemIcon(row, 24, -4, 20)
    row.count = Text(row, 52, -8, "", nil, 56)
    row.label = Text(row, 108, -8, "", nil, s.w > 400 and 330 or s.w - 136)
    row.price = RightText(row, 40, -8, nil, 180)
    local function remove() me.shop[row.item] = nil DrawShop() end
    Button(row, "x", s.w - 24, -4, 20, remove, nil, 20)
    row:SetScript("OnClick", function(self, button)
        if button == "RightButton" then remove() else SearchAH(self.item) end
    end)
    s.rows[i] = row
    return row
end

function DrawShop()
    if not me then return end
    local items = {}
    for item in pairs(me.shop) do items[#items + 1] = item end
    table.sort(items)
    if window then window.tabs.shopping:SetText(#items > 0 and "Shopping list (" .. #items .. ")" or "Shopping list") end
    for _, s in ipairs(shops) do
        if s.parent:IsShown() then
            local left, unknown = 0, 0
            for i, item in ipairs(items) do
                local row, need = s.rows[i] or ShopRow(s, i), me.shop[item]
                local count, have = Have(item, need)
                local name, icon, quality = ItemLook(item)
                local missing, each = math.max(need - have, 0), AHPrice(item)
                if missing > 0 and each then left = left + missing * each elseif missing > 0 then unknown = unknown + 1 end
                row.item = item
                row.icon:Look(icon, quality)
                row.tick:SetShown(missing == 0)
                row.count:SetText(count)
                row.label:SetText(name)
                row.price:SetText(s.w < 400 and "" or missing == 0 and "|cff8fd18bDone|r" or each and Short(missing * each) or "|cff808080Price unknown|r")
                row:Show()
            end
            for i = #items + 1, #s.rows do s.rows[i]:Hide() end
            s.content:SetHeight(math.max(#items * 28, 1))
            s.empty:SetShown(#items == 0)
            s.total:SetText(left > 0 and "Still to buy: about |cfff3c95b" .. Short(left) .. "|r" .. (unknown > 0 and "plus " .. unknown .. " unknown" or "") or "")
        end
    end
end

-- movable windows that remember where you put them
local function Movable(f, key)
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", function()
        f:StopMovingOrSizing()
        local point, _, to, x, y = f:GetPoint()
        CraftMatchDB[key] = { point, to, x, y }
    end)
    f:SetScale(CraftMatchDB.scale or 1)
    local p = CraftMatchDB[key]
    if p and p[1] then
        f:ClearAllPoints()
        f:SetPoint(p[1], UIParent, p[2], p[3], p[4])
    end
    Paint(f, COLOR.window, COLOR.frame)
    CreateFrame("Button", nil, f, "UIPanelCloseButton"):SetPoint("TOPRIGHT", -6, -6)
end

local function OpenShop()
    if not small then
        small = Panel(UIParent, 0, 0, 350, 400)
        small:ClearAllPoints()
        small:SetPoint("LEFT", 30, 0)
        small:SetFrameStrata("DIALOG")
        Movable(small, "smallPos")
        Text(small, 16, -14, Mark(MARK.list, 18) .. "Shopping list", "GameFontHighlightLarge")
        Text(small, 16, -38, "Click a material to search the auction house.", "GameFontHighlightSmall", nil, COLOR.dim)
        ShopList(small, 16, -58, 300, 276)
        Button(small, "Clear list", 16, -364, 100, function() wipe(me.shop) DrawShop() end)
        ScanButton(small, 122, -364, 160)
    end
    small:Show()
    DrawShop()
end

local function OpenOptions()
    if not options then return end
    if InCombatLockdown() then Say("you can open the options after combat.") return end
    Settings.OpenToCategory(options.category:GetID())
end

local function OptionsMenu(owner)
    MenuUtil.CreateContextMenu(owner, function(_, root)
        for _, o in ipairs({ { "Minimap button", "minimap" }, { "Crafters on the world map", "mapPins" }, { "Glowing map pins", "glow" } }) do
            root:CreateCheckbox(o[1], function() return CraftMatchDB[o[2]] ~= false end, function()
                CraftMatchDB[o[2]] = CraftMatchDB[o[2]] == false
                UpdateMinimap()
                Changed()
            end)
        end
        root:CreateButton(Mark(MARK.bell, 16) .. "Notifications...", function() req.Menu(owner) end)
        root:CreateButton(Mark(MARK.map, 16) .. "Crafters on the map...", function() MapMenu(owner) end)
        root:CreateButton("All options...", OpenOptions)
    end)
end

-- opens chat with a message ready to send; you still press Enter yourself
local function WhisperTo(who, message)
    local text = "/w " .. who .. " " .. message
    if ChatFrameUtil and ChatFrameUtil.OpenChat then ChatFrameUtil.OpenChat(text) else ChatFrame_OpenChat(text) end
end
local function Whisper(l)
    local bring = l.f.own and not (withMats and WithMats(l.r, l.f, l.markup))
    WhisperTo(l.who, "Hi! Can you craft " .. l.r.name .. " for me? " .. (bring and "I'll bring the mats." or "With mats included, please."))
end

-- REQUESTS
-- A request is saved on both sides (me.requests, dir "in" or "out"). Messages between the two addons:
--   R id recipe mats price   buyer asks. Sending it again is safe: the crafter just repeats the state
--   A id state               crafter answers: waiting (received), accepted, declined, closed, busy, done, dropped, expired
--   C id                     buyer cancels
--   S id                     buyer asks for the state again
-- The game can drop messages and players log out, so nothing here trusts a message to arrive.
local WAIT = 600 -- seconds a crafter has to answer
local ANSWERS = { waiting = true, accepted = true, declined = true, closed = true, busy = true, done = true, dropped = true, expired = true }
local urgent = req.urgent -- sent before search answers

function req.Post(who, ...) urgent[#urgent + 1] = { who, table.concat({ ... }, "~") } end

local function Open(r) return r.state == "waiting" or r.state == "accepted" end

function req.Find(dir, who, id)
    for _, r in ipairs(me.requests) do
        if r.dir == dir and r.who == who and r.id == id then return r end
    end
end

function req.Pending(who, spell)
    for _, r in ipairs(me.requests) do
        if r.dir == "out" and r.who == who and r.spell == spell and Open(r) then return r end
    end
end

-- how many requests need a look: ones waiting for your answer, and news you haven't seen
function req.Attention(dir)
    local n = 0
    for _, r in ipairs(me.requests) do
        if (not dir or r.dir == dir) and (r.unseen or (r.dir == "in" and r.state == "waiting")) then n = n + 1 end
    end
    return n
end

function req.Summary()
    local waiting, out = req.Attention("in"), 0
    for _, r in ipairs(me.requests) do
        if r.dir == "out" and Open(r) then out = out + 1 end
    end
    if waiting > 0 then return waiting .. (waiting == 1 and " request needs" or " requests need") .. " your attention" end
    if out > 0 then return out .. (out == 1 and " request" or " requests") .. " on the way" end
    return "Follow what you asked for and answer buyers."
end

function req.Update()
    UpdateMinimap()
    if not GetCurrentKeyBoardFocus() then Refresh() end
end

-- PEOPLE: your favourites and everyone you finished a craft with. Counts, stars and notes stay on
-- your computer. The one thing other players get is the list of people you chose to recommend
function req.Person(who)
    local p = CraftMatchDB.people[who] or {}
    CraftMatchDB.people[who] = p
    return p
end

function req.Count(r)
    local p, side = req.Person(r.who), r.dir == "out" and "bought" or "sold"
    p[side], p.last = (p[side] or 0) + 1, time()
    if side == "sold" then
        table.insert(CraftMatchDB.sales, { at = time(), who = r.who, spell = r.spell, name = r.name, item = r.item, icon = r.icon, mats = r.mats, price = r.price })
    end
end

-- RECOMMENDATIONS travel straight from the player who gives them, as an answer to a search:
--   V first names   first = 1 starts a new list, 0 adds to it
-- Players can only recommend someone they finished a craft with, and there is no way to send a bad review
local MAX_RECS = 30
req.shared = {} -- who got our list, and when

function req.Recommend(who)
    local p = req.Person(who)
    if not p.bought and not p.sold then Say("you can recommend " .. Name(who) .. " after you finish a craft together.") return end
    p.rec = not p.rec and UnitGUID("player") or nil
    me.vouched = true
    req.shared, req.tally = {}, nil
    Refresh()
end

function req.Vouch(to)
    if not me.vouched or GetTime() - (req.shared[to] or -999) < 600 then return end
    req.shared[to] = GetTime()
    local names, mine = {}, UnitGUID("player")
    for who, p in pairs(CraftMatchDB.people) do
        -- only the character that did the craft speaks for it, so your other characters don't count twice
        if p.rec == mine then names[#names + 1] = who end
    end
    table.sort(names, function(a, b)
        local x, y = CraftMatchDB.people[a].last or 0, CraftMatchDB.people[b].last or 0
        if x ~= y then return x > y end
        return a < b
    end)
    local first, line = 1, ""
    for i = 1, math.min(#names, MAX_RECS) do
        if #line + #names[i] > 220 then
            req.Post(to, "V", first, line)
            first, line = 0, ""
        end
        line = line .. (line ~= "" and "," or "") .. names[i]
    end
    req.Post(to, "V", first, line)
end

function req.Vouched(part, sender)
    local recs = CraftMatchDB.recs
    local from = recs[sender]
    if part[2] == "1" or not from then
        if not from then
            local n, oldest = 0, nil
            for who, r in pairs(recs) do
                n = n + 1
                if not oldest or r.at < recs[oldest].at then oldest = who end
            end
            if n >= 500 then recs[oldest] = nil end
        end
        from = { at = time(), names = {} }
        recs[sender] = from
    end
    local have = {}
    for _, who in ipairs(from.names) do have[who] = true end
    for _, who in ipairs({ strsplit(",", part[3] or "") }) do
        if who ~= "" and #who < 80 and who ~= sender and not have[who] and #from.names < MAX_RECS then
            have[who] = true
            from.names[#from.names + 1] = who
        end
    end
    if #from.names == 0 then recs[sender] = nil end
    req.tally = nil
end

function req.Recs(who)
    if not req.tally then
        req.tally = {}
        local function add(name) req.tally[name] = (req.tally[name] or 0) + 1 end
        for _, from in pairs(CraftMatchDB.recs) do
            for _, name in ipairs(from.names) do add(name) end
        end
        for name, p in pairs(CraftMatchDB.people) do
            if p.rec then add(name) end
        end
    end
    local n = req.tally[who]
    return n and "Recommended by " .. n .. (n == 1 and " player" or " players")
end

-- a few words about someone: what others say, and your own history with them
function req.Known(who)
    local p, words = CraftMatchDB.people[who] or {}, { req.Recs(who) }
    if p.bought then words[#words + 1] = "you bought " .. p.bought end
    if p.sold then words[#words + 1] = "you made " .. p.sold end
    if p.rating then words[#words + 1] = "rated " .. p.rating .. "/5" end
    return (table.concat(words, ", "):gsub("^%l", string.upper))
end

function req.Set(r, state, tell)
    if state == "done" and r.state ~= "done" then req.Count(r) end
    r.state, r.changed, r.unseen = state, time(), tell or nil
    if req.toast and req.toast.r == r then req.toast:Hide() end -- an old pop-up must not offer an answer any more
    if tell then req.Notify(r) end
    req.Update()
end

-- the buyer's side
function req.New(l, mats)
    local spell, open = tonumber(l.key:match("#(%d+)$")), 0
    if req.Pending(l.who, spell) then Say("you already asked " .. Name(l.who) .. " for this.") return end
    for _, r in ipairs(me.requests) do
        if r.dir == "out" and Open(r) then open = open + 1 end
    end
    if open >= 10 then Say("you have 10 open requests. Cancel one first.") return end
    req.made = (req.made or 0) + 1
    local r = { dir = "out", id = token .. "-" .. time() % 1000000 .. "-" .. req.made, who = l.who, zone = l.zone, spell = spell, name = l.r.name,
        item = l.r.item, icon = l.r.icon, mats = mats or false, price = mats and WithMats(l.r, l.f, l.markup) or not mats and l.f.own or 0, state = "waiting", at = time() }
    table.insert(me.requests, 1, r)
    req.Ask(r)
    Say("asked " .. Name(l.who) .. " to craft " .. l.r.name .. ".")
    req.Update()
    return r
end

function req.Ask(r) req.Post(r.who, "R", r.id, r.spell, r.mats and 1 or 0, r.price or 0) end

function req.Cancel(r)
    if not Open(r) then return end
    req.Post(r.who, "C", r.id)
    req.Set(r, "cancelled")
end

-- the crafter's side
function req.Answer(r, state)
    if not r.id then return end -- the example from 'Try it'
    if r.state ~= (((state == "accepted" or state == "declined") and "waiting") or "accepted") then return end
    req.Post(r.who, "A", r.id, state)
    req.Set(r, state)
end

local function Asked(id, part, sender)
    local spell, mats = tonumber(part[3]) or 0, part[4] == "1"
    local recipe, f = me.recipes[spell], me.fees[spell]
    local price = recipe and f and Priced(spell) and (mats and WithMats(recipe, f, me.markup or 0) or not mats and f.own)
    if me.available == false or not price then req.Post(sender, "A", id, "closed") return end
    local theirs, all = 0, 0
    for _, r in ipairs(me.requests) do
        if r.dir == "in" and r.state == "waiting" then
            all = all + 1
            if r.who == sender then theirs = theirs + 1 end
        end
    end
    -- nobody can flood your list or your screen
    if theirs >= 5 or all >= 30 then req.Post(sender, "A", id, "busy") return end
    local saw = tonumber((part[5] or ""):match("^%d+$"))
    local r = { dir = "in", id = id, who = sender, spell = spell, name = recipe.name, item = recipe.item, icon = recipe.icon, mats = mats, price = price,
        saw = saw and saw < 1e10 and saw ~= price and saw or nil, at = time() }
    table.insert(me.requests, 1, r)
    req.Post(sender, "A", id, "waiting")
    req.Set(r, "waiting", true)
end

function req.Receive(part, sender)
    local kind, id, state = part[1], part[2] or "", part[3]
    if kind ~= "R" and kind ~= "A" and kind ~= "C" and kind ~= "S" then return false end
    if id == "" or #id > 40 then return true end
    if kind == "A" then
        local r = req.Find("out", sender, id)
        if not ANSWERS[state or ""] then return true end
        if not r or r.state == "cancelled" then
            -- our cancel never arrived, so say it again
            if state == "waiting" or state == "accepted" then req.Post(sender, "C", id) end
            return true
        end
        r.acked = true
        if state == "waiting" then req.Update() return true end
        local late = r.state == "waiting" or r.state == "expired" -- an answer can arrive just after we gave up
        if state ~= r.state and (late or (r.state == "accepted" and (state == "done" or state == "dropped"))) then req.Set(r, state, true) end
        return true
    end
    local r = req.Find("in", sender, id)
    if kind == "C" then
        if r and Open(r) then req.Set(r, "cancelled", true) end
    elseif r then
        req.Post(sender, "A", id, r.state == "cancelled" and "dropped" or r.state)
    elseif kind == "R" then
        Asked(id, part, sender)
    end
    return true
end

-- every few seconds: repeat what may have been lost, and let old requests run out
function req.Tend()
    local now, changed = time(), false
    for i = #me.requests, 1, -1 do
        local r = me.requests[i]
        local age = now - r.at
        if r.state == "waiting" and r.dir == "in" then
            if age >= WAIT then req.Set(r, "expired") end
        elseif r.state == "waiting" then
            if not r.acked and not r.again and age >= 15 and age < WAIT then r.again = true req.Ask(r) end
            if age >= WAIT and not r.checked then r.checked = true req.Post(r.who, "S", r.id) end
            if age >= WAIT + 10 then req.Set(r, "expired", true) end
        elseif not Open(r) and now - (r.changed or r.at) > 7 * 86400 then
            table.remove(me.requests, i)
        end
        changed = changed or r.state == "waiting"
    end
    if changed and view == "requests" and not GetCurrentKeyBoardFocus() then Refresh() end
end

-- after logging in: find out what happened while you were away
function req.Resume()
    for _, r in ipairs(me.requests) do
        if r.dir == "out" then
            r.again, r.checked = nil, nil
            if r.state == "waiting" then r.acked = nil end
            if r.state == "accepted" and time() - r.at < 86400 then req.Post(r.who, "S", r.id) end
        end
    end
    req.Tend()
    UpdateMinimap()
end

-- NOTIFICATIONS: each way can be switched on or off
req.WAYS = { { "chat", "Message in the chat box", MARK.letter }, { "popup", "Pop-up on the screen", MARK.ask }, { "sound", "Sound", MARK.bell }, { "minimap", "Icon at the minimap", MARK.map } }
function req.On(way) return CraftMatchDB.notify[way] ~= false end
function req.Flip(way)
    CraftMatchDB.notify[way] = not req.On(way)
    UpdateMinimap()
    Changed()
end

-- title and line for each piece of news, and its sound
local function News(r)
    local who, what = Name(r.who), r.name
    if r.dir == "in" then
        if r.state == "waiting" then return "New craft request", who .. " would like " .. what, "IG_PLAYER_INVITE" end
        return "Request cancelled", who .. " no longer needs " .. what, "IG_PLAYER_INVITE_DECLINE"
    end
    if r.state == "accepted" then return "Request accepted", who .. " will craft " .. what, "IG_QUEST_LIST_COMPLETE" end
    if r.state == "done" then return "Your craft is ready", who .. " finished " .. what, "IG_QUEST_LIST_COMPLETE" end
    local no = "IG_PLAYER_INVITE_DECLINE"
    if r.state == "declined" then return "Request declined", who .. " can't craft " .. what .. " now", no end
    if r.state == "busy" then return "Request declined", who .. " has too many requests right now", no end
    if r.state == "closed" then return "Request declined", who .. " doesn't offer " .. what .. " right now", no end
    if r.state == "dropped" then return "Request cancelled", who .. " can't finish " .. what, no end
    return "Request timed out", "No answer from " .. who .. " about " .. what, no
end

function req.Notify(r)
    local title, line, sound = News(r)
    if req.On("chat") then Say(title .. ". " .. line .. "." .. (r.dir == "in" and r.state == "waiting" and " Type /cm requests to answer." or "")) end
    if req.On("sound") and SOUNDKIT then
        local id = SOUNDKIT[sound] or SOUNDKIT.TELL_MESSAGE
        if id then PlaySound(id, "Master") end
    end
    if req.On("popup") then
        req.news[#req.news + 1] = { r = r, state = r.state }
        req.Pop()
    end
end

local toast
local function Terms(r)
    if r.dir == "in" then return Mark(r.mats and MARK.crate or MARK.bag, 12) .. (r.mats and "You supply the mats" or "Buyer brings the mats") end
    return Mark(r.mats and MARK.crate or MARK.bag, 12) .. (r.mats and "Mats included" or "You bring the mats")
end

-- pop-ups come one at a time and wait until you're out of combat
function req.Pop()
    if toast and toast:IsShown() then return end
    if InCombatLockdown() then return end
    local n = table.remove(req.news, 1)
    while n and n.r.state ~= n.state do n = table.remove(req.news, 1) end
    if not n then return end
    if not toast then
        toast = Panel(UIParent, 0, 0, 380, 122)
        req.toast = toast
        toast:ClearAllPoints()
        toast:SetPoint("TOP", 0, -140)
        toast:SetFrameStrata("DIALOG")
        Movable(toast, "toastPos")
        toast.icon = ItemIcon(toast, 14, -16, 42)
        toast.title = Text(toast, 70, -14, "", "GameFontHighlightMedium", 260, COLOR.gold)
        toast.line = Text(toast, 70, -35, "", nil, 296)
        toast.terms = Text(toast, 70, -53, "", nil, 296, COLOR.dim)
        toast.yes = Button(toast, "Accept", 14, -82, 112, function() req.Answer(toast.r, "accepted") toast:Hide() end, "main", 28, MARK.yes)
        toast.no = Button(toast, "Decline", 132, -82, 100, function() req.Answer(toast.r, "declined") toast:Hide() end, nil, 28, MARK.no)
        toast.see = Button(toast, "See requests", 238, -82, 128, function() local dir = toast.r.dir toast:Hide() req.Show(dir) end, nil, 28, MARK.ask)
        toast:SetScript("OnHide", function() C_Timer.After(0.3, req.Pop) end)
    end
    toast.r = n.r
    local title, line = News(n.r)
    local _, icon, quality = ItemLook(n.r.item, n.r.name, n.r.icon)
    toast.icon:Look(icon, quality)
    toast.title:SetText(title)
    toast.line:SetText(line)
    toast.terms:SetText(Terms(n.r) .. ", " .. Short(n.r.price))
    local answer = n.r.dir == "in" and n.r.state == "waiting"
    toast.yes:SetShown(answer)
    toast.no:SetShown(answer)
    toast:Show()
    toast.news = n
    C_Timer.After(answer and 45 or 15, function() if toast.news == n then toast:Hide() end end)
end

function req.Test()
    req.Notify({ dir = "in", who = "Example", name = "Lionheart Helm", item = 12640, icon = 134400, mats = false, price = 400000, state = "waiting" })
end

function req.Menu(owner)
    MenuUtil.CreateContextMenu(owner, function(_, root)
        for _, w in ipairs(req.WAYS) do
            root:CreateCheckbox(Mark(w[3], 16) .. w[2], function() return req.On(w[1]) end, function() req.Flip(w[1]) end)
        end
        root:CreateButton("Try it", req.Test)
    end)
end

-- THE REQUESTS PAGE
function req.Show(dir)
    window = window or CreateWindow()
    window:Show()
    req.side = dir or (req.side == "in" or req.side == "out") and req.side or nil
    Go("requests")
end

local GOOD, BAD = "|cff8fd18b", "|cfff09a8c"
local function Status(r)
    local who, minutes = Name(r.who), math.ceil((WAIT - (time() - r.at)) / 60)
    local left = minutes > 1 and minutes .. " min left" or "less than a minute left"
    if r.dir == "in" then
        if r.state == "waiting" then return "|cfff3c95bWaiting for your answer, " .. left .. "|r" end
        if r.state == "accepted" then return GOOD .. "You accepted. Mark it as ready when it's made.|r" end
        if r.state == "done" then return GOOD .. "Finished|r" end
        return BAD .. (({ declined = "You declined", dropped = "You cancelled", cancelled = "The buyer cancelled" })[r.state] or "Ran out before you answered") .. "|r"
    end
    if r.state == "waiting" then
        if r.acked then return "|cfff3c95bWaiting for " .. who .. ", " .. left .. "|r" end
        return time() - r.at < 40 and "Sending..." or BAD .. "Not received yet. " .. who .. " may be offline.|r"
    end
    if r.state == "accepted" then return GOOD .. "Accepted. " .. who .. " is making it.|r" end
    if r.state == "done" then return GOOD .. "Ready. Go and collect it.|r" end
    return BAD .. (({ declined = "Declined", busy = "Declined: too many requests right now", closed = "Declined: not on offer right now", dropped = who .. " cancelled",
        cancelled = "You cancelled" })[r.state] or "Timed out, no answer") .. "|r"
end

local function Remove(r)
    for i, o in ipairs(me.requests) do
        if o == r then table.remove(me.requests, i) break end
    end
    req.Update()
end

local function Row(p, i)
    local row = Panel(p.content, 0, -(i - 1) * 72, 764, 66)
    row.icon = ItemIcon(row, 12, -13, 40)
    row.title = Text(row, 66, -9, "", nil, 250)
    row.who = Text(row, 66, -27, "", nil, 250, COLOR.dim)
    row.status = Text(row, 66, -45, "", nil, 420)
    row.price = Text(row, 330, -8, "", "GameFontHighlightMedium", 160, COLOR.gold)
    row.terms = Text(row, 330, -27, "", nil, 160, COLOR.dim)
    row.known = Text(row, 500, -51, "", "GameFontHighlightSmall", 258, COLOR.dim)
    row.main = Button(row, "", 500, -19, 88, function() req.Answer(row.r, row.r.state == "waiting" and "accepted" or "done") end, "main", 28, MARK.yes)
    row.no = Button(row, "", 594, -19, 80, function()
        local r = row.r
        if not Open(r) then Remove(r)
        elseif r.dir == "out" then req.Cancel(r)
        else req.Answer(r, r.state == "waiting" and "declined" or "dropped") end
    end, nil, 28, MARK.no)
    row.talk = Button(row, "Whisper", 680, -19, 78, function()
        local r = row.r
        WhisperTo(r.who, r.dir == "in" and "Hi! About your request for " .. r.name .. ": " or r.state == "accepted" and "Hi! Thanks for accepting " .. r.name .. ". Where can I find you?"
            or r.state == "done" and "Hi! I'm coming to collect " .. r.name .. ". Where are you?" or "Hi! I asked you for " .. r.name .. ". ")
    end, nil, 28)
    row.hover = CreateFrame("Frame", nil, row)
    row.hover:SetPoint("TOPLEFT", 10, -10)
    row.hover:SetSize(300, 46)
    row.hover:EnableMouse(true)
    row.hover:SetScript("OnEnter", function(self) Tip(self, row.r.item, row.r.spell) end)
    row.hover:SetScript("OnLeave", function() GameTooltip:Hide() end)
    p.rows[i] = row
    return row
end

-- THE LEDGER: every craft you marked as Ready, kept until you remove it
local function Column(parent, x, w)
    local scroll = CreateFrame("ScrollFrame", nil, parent, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", x, -184)
    scroll:SetSize(w, 374)
    scroll.scrollBarHideable = true
    local c = CreateFrame("Frame", nil, scroll)
    c:SetSize(w, 1)
    scroll:SetScrollChild(c)
    c.rows = {}
    return c
end

-- how the auction price moved in the last 30 days of your scans
function req.Trend(item)
    local days = item and CraftMatchDB.history[item]
    local last = days and days[#days]
    if not last then return end
    for _, d in ipairs(days) do
        if last.at - d.at <= 30 * 86400 then
            if d == last then return end
            local change = math.floor((last.price / d.price - 1) * 100 + 0.5)
            return (change == 0 and "same as" or (change > 0 and "up " or "down ") .. math.abs(change) .. "% since") .. " " .. date("%d %b", d.at)
        end
    end
end

local function Market(item)
    local price = item and AHPrice(item)
    if not price then return end
    local trend = req.Trend(item)
    return Short(price) .. (trend and "(" .. trend .. ")" or "")
end

local function CraftRow(p, i)
    local row = Panel(p.crafts, 0, -(i - 1) * 62, 312, 58)
    row.icon = ItemIcon(row, 9, -13, 32)
    row.title = Text(row, 50, -7, "", nil, 254)
    row.sold = Text(row, 50, -24, "", "GameFontHighlightSmall", 254, COLOR.gold)
    row.market = Text(row, 50, -40, "", "GameFontHighlightSmall", 254, COLOR.dim)
    row:EnableMouse(true)
    row:SetScript("OnEnter", function(self)
        local c = self.craft
        Tip(self, c.item, c.spell)
        local days = c.item and CraftMatchDB.history[c.item] or {}
        if #days > 0 then GameTooltip:AddLine("Auction house prices in your scans", 0.95, 0.79, 0.36) end
        for n = math.max(1, #days - 6), #days do GameTooltip:AddDoubleLine(date("%d %b", days[n].at), Short(days[n].price), 1, 1, 1, 1, 1, 1) end
        local mats = me.recipes[c.spell] and me.recipes[c.spell].mats or {}
        if #mats > 0 then GameTooltip:AddLine("Materials", 0.95, 0.79, 0.36) end
        for _, m in ipairs(mats) do GameTooltip:AddDoubleLine(m.qty .. "x " .. (C_Item.GetItemInfo(m.item) or "Loading..."), Market(m.item) or "No price yet", 1, 1, 1, 1, 1, 1) end
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    p.crafts.rows[i] = row
    return row
end

local function SaleRow(p, i)
    local row = Panel(p.sales, 0, -(i - 1) * 50, 440, 46)
    row.title = Text(row, 10, -8, "", nil, 226)
    row.sub = Text(row, 10, -26, "", "GameFontHighlightSmall", 240, COLOR.dim)
    row.price = RightText(row, 74, -15, "GameFontHighlightMedium", 116, COLOR.gold)
    row.drop = Button(row, "Remove", 372, -11, 60, function(self)
        if not self.sure then self.sure = true self:SetText("Sure?") return end
        local all, p2 = CraftMatchDB.sales, CraftMatchDB.people[row.sale.who]
        for n, s in ipairs(all) do
            if s == row.sale then table.remove(all, n) break end
        end
        if p2 and p2.sold then p2.sold = p2.sold > 1 and p2.sold - 1 or nil end
        Refresh()
    end)
    p.sales.rows[i] = row
    return row
end

function req.BuildLedger(p)
    local b = CreateFrame("Frame", nil, p)
    b:SetAllPoints()
    p.book, p.tiles = b, {}
    for i, label in ipairs({ "Crafts sold", "Gold earned", "Most popular", "Earned you the most" }) do
        local t = Panel(b, 16 + (i - 1) * 193, -98, 185, 54)
        Text(t, 10, -9, label, "GameFontHighlightSmall", 165, COLOR.dim)
        p.tiles[i] = Text(t, 10, -28, "", "GameFontHighlightMedium", 165, COLOR.gold)
    end
    Text(b, 16, -164, "Your crafts", "GameFontHighlightMedium")
    Text(b, 340, -164, "Sales", "GameFontHighlightMedium")
    p.more = RightText(b, 24, -166, "GameFontHighlightSmall", 240, COLOR.dim)
    p.crafts, p.sales = Column(b, 16, 312), Column(b, 340, 440)
    p.noCrafts = Text(b, 16, -192, "Price a craft in My shop to see it here.", nil, 300, COLOR.dim)
    p.noSales = Text(b, 340, -192, "Accept a request and mark it as Ready to log your first sale.", nil, 440, COLOR.dim)
    Text(b, 16, -566, "Gold is the agreed price, before material costs. Auction house prices come from your own scans.", "GameFontHighlightSmall", 764, COLOR.dim)
end

function req.DrawLedger(p)
    local sales, crafts, by, earned = CraftMatchDB.sales, {}, {}, 0
    local function craft(spell, name, item, icon)
        if not by[spell] then
            by[spell] = { spell = spell, name = name, item = item, icon = icon, sold = 0, earned = 0 }
            crafts[#crafts + 1] = by[spell]
        end
        return by[spell]
    end
    for _, s in ipairs(sales) do
        local c = craft(s.spell, s.name, s.item, s.icon)
        c.sold, c.earned, earned = c.sold + 1, c.earned + (s.price or 0), earned + (s.price or 0)
    end
    for id in pairs(me.fees) do
        if Priced(id) then craft(id, me.recipes[id].name, me.recipes[id].item, me.recipes[id].icon) end
    end
    table.sort(crafts, function(a, b)
        if a.sold ~= b.sold then return a.sold > b.sold end
        if a.earned ~= b.earned then return a.earned > b.earned end
        if a.name ~= b.name then return a.name < b.name end
        return a.spell < b.spell
    end)
    local best
    for _, c in ipairs(crafts) do
        if c.earned > (best and best.earned or 0) then best = c end
    end
    p.tiles[1]:SetText(#sales)
    p.tiles[2]:SetText(earned > 0 and Short(earned) or "0")
    p.tiles[3]:SetText(#sales > 0 and crafts[1].name or "-")
    p.tiles[4]:SetText(best and best.name or "-")
    for i, c in ipairs(crafts) do
        local row = p.crafts.rows[i] or CraftRow(p, i)
        local title, icon, quality = ItemLook(c.item, c.name, c.icon)
        row.craft = c
        row.icon:Look(icon, quality)
        row.title:SetText(title)
        row.sold:SetText(c.sold > 0 and "Sold " .. c.sold .. ", earned " .. Short(c.earned) or "None sold yet")
        local market = Market(c.item)
        row.market:SetText(market and "Auction house: " .. market or "No auction house price yet")
        row:Show()
    end
    for i = #crafts + 1, #p.crafts.rows do p.crafts.rows[i]:Hide() end
    p.crafts:SetHeight(math.max(#crafts * 62, 1))
    local shown = math.min(#sales, 100)
    for i = 1, shown do
        local s, row = sales[#sales + 1 - i], p.sales.rows[i] or SaleRow(p, i)
        row.sale = s
        row.title:SetText((ItemLook(s.item, s.name, s.icon)))
        row.sub:SetText(date("%d %b %Y", s.at) .. " - " .. Name(s.who) .. (s.mats and " - your mats" or " - their mats"))
        row.price:SetText(Short(s.price))
        row.drop.sure = nil
        row.drop:SetText("Remove")
        row:Show()
    end
    for i = shown + 1, #p.sales.rows do p.sales.rows[i]:Hide() end
    p.sales:SetHeight(math.max(shown * 50, 1))
    p.more:SetText(#sales > 100 and "Latest 100 of " .. #sales or "")
    p.noCrafts:SetShown(#crafts == 0)
    p.noSales:SetShown(#sales == 0)
    p.empty:Hide()
end

local function PersonRow(p, i)
    local row = Panel(p.crowd, 0, -(i - 1) * 72, 764, 66)
    row.name = Text(row, 14, -9, "", "GameFontHighlightMedium", 268)
    row.stats = Text(row, 14, -29, "", nil, 268)
    row.last = Text(row, 14, -46, "", "GameFontHighlightSmall", 268, COLOR.dim)
    row.stars = {}
    for n = 1, 5 do
        local b = CreateFrame("Button", nil, row)
        b:SetPoint("TOPLEFT", 290 + (n - 1) * 22, -7)
        b:SetSize(20, 20)
        b.face = Icon(b, 1, -1, 18)
        b.face:SetTexture(MARK.star)
        -- clicking the star you already gave takes the rating away
        b:SetScript("OnClick", function()
            local person = req.Person(row.who)
            person.rating = person.rating ~= n and n or nil
            Refresh()
        end)
        row.stars[n] = b
    end
    row.rated = Text(row, 404, -12, "", "GameFontHighlightSmall", 54, COLOR.dim)
    row.note = Box(row, 290, -35, 164, 60, "Private note", function(self, userInput)
        if userInput then req.Person(row.who).note = self:GetText() ~= "" and self:GetText() or nil end
    end)
    row.fav = Button(row, "", 462, -7, 96, function()
        CraftMatchDB.favs[row.who] = not CraftMatchDB.favs[row.who] or nil
        Changed()
    end, nil, 24, MARK.star)
    row.rec = Button(row, "", 562, -7, 96, function() req.Recommend(row.who) end)
    row.rec:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Other players see how many people recommend someone. Your stars and note stay private.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    row.rec:HookScript("OnLeave", function() GameTooltip:Hide() end)
    Button(row, "Whisper", 662, -7, 96, function() WhisperTo(row.who, "Hi! ") end)
    row.crafts = Button(row, "See crafts", 462, -35, 96, function()
        local who = row.who
        for _, l in pairs(found) do
            if l.who == who then OpenCrafter(who) return end
        end
        Say("no crafts from " .. Name(who) .. " in your last search. Search again to see if they're online.")
    end)
    row.drop = Button(row, "Remove", 662, -35, 96, function(self)
        -- this also deletes the counts, stars and note, so it takes a second click
        if not self.sure then self.sure = true self:SetText("Click again") return end
        CraftMatchDB.favs[row.who], CraftMatchDB.people[row.who] = nil, nil
        req.shared, req.tally = {}, nil
        Changed()
    end)
    p.faces[i] = row
    return row
end

function req.DrawPeople(p)
    local list, seen = {}, {}
    for _, from in ipairs({ CraftMatchDB.favs, CraftMatchDB.people }) do
        for who in pairs(from) do
            if not seen[who] then seen[who] = true list[#list + 1] = who end
        end
    end
    local favs, people = CraftMatchDB.favs, CraftMatchDB.people
    table.sort(list, function(a, b)
        if (favs[a] or false) ~= (favs[b] or false) then return favs[a] or false end
        local x, y = people[a] and people[a].last or 0, people[b] and people[b].last or 0
        if x ~= y then return x > y end
        return a < b
    end)
    for i, who in ipairs(list) do
        local row, t = p.faces[i] or PersonRow(p, i), people[who] or {}
        row.who = who
        row.name:SetText(Name(who))
        row.stats:SetText(t.bought and t.sold and "You bought " .. t.bought .. " and made them " .. t.sold
            or t.bought and "You bought " .. t.bought .. (t.bought == 1 and " craft" or " crafts")
            or t.sold and "You made them " .. t.sold .. (t.sold == 1 and " craft" or " crafts") or "No finished requests yet")
        local said = req.Recs(who)
        row.last:SetText((said or "") .. (said and t.last and ", last craft " or t.last and "Last craft " or "") .. (t.last and date("%d %b %Y", t.last) or ""))
        row.rec:SetOn(t.rec and true or false)
        row.rec:SetText(t.rec and "Recommended" or "Recommend")
        row.rec:SetAlpha((t.bought or t.sold) and 1 or 0.45)
        for n, b in ipairs(row.stars) do
            local lit = n <= (t.rating or 0)
            b.face:SetDesaturated(not lit)
            b.face:SetAlpha(lit and 1 or 0.35)
        end
        row.rated:SetText(t.rating and t.rating .. " out of 5" or "Not rated")
        if row.note:GetText() ~= (t.note or "") then row.note:SetText(t.note or "") end
        row.fav:SetOn(favs[who] and true or false)
        row.fav:SetText(favs[who] and "Favourited" or "Favourite")
        row.drop.sure = nil
        row.drop:SetText("Remove")
        row:Show()
    end
    for i = #list + 1, #p.faces do p.faces[i]:Hide() end
    p.crowd:SetHeight(math.max(#list * 72, 1))
    p.empty:SetShown(#list == 0)
    p.empty.title:SetText("Nobody here yet")
    p.empty.line:SetText("Favourite a crafter or finish a request with someone, and they'll show up here.")
    p.empty.go:SetText("Find a crafter")
end

function req.Draw()
    local p, list = window.requests, {}
    if not req.side then
        local out = false
        for _, r in ipairs(me.requests) do out = out or r.dir == "out" end
        req.side = (req.Attention("in") > 0 or (not out and PricedCount() > 0)) and "in" or "out"
    end
    local people, ledger = req.side == "people", req.side == "ledger"
    p.scroll:SetShown(not people and not ledger)
    p.book:SetShown(ledger)
    p.ledger:SetOn(ledger)
    p.folk:SetShown(people)
    p.people:SetOn(people)
    for _, r in ipairs(me.requests) do
        if r.dir == req.side then
            list[#list + 1] = r
            r.unseen = nil
        end
    end
    local rank = { waiting = 1, accepted = 1 }
    if req.side == "in" then rank.accepted = 2 end
    table.sort(list, function(a, b)
        local x, y = rank[a.state] or 3, rank[b.state] or 3
        if x ~= y then return x < y end
        if a.at ~= b.at then return a.at > b.at end
        return a.id < b.id
    end)
    for _, dir in ipairs({ "in", "out" }) do
        local n, label = req.Attention(dir), dir == "in" and "From buyers" or "My requests"
        p[dir]:SetOn(req.side == dir)
        p[dir]:SetText(n > 0 and label .. " (" .. n .. ")" or label)
    end
    if people or ledger then
        p.clear:Hide()
        if people then req.DrawPeople(p) else req.DrawLedger(p) end
        UpdateMinimap()
        return
    end
    local finished = false
    for i, r in ipairs(list) do
        local row = p.rows[i] or Row(p, i)
        local title, icon, quality = ItemLook(r.item, r.name, r.icon)
        row.r = r
        row.icon:Look(icon, quality)
        row.title:SetText(title)
        row.who:SetText(Name(r.who) .. (r.zone and " - " .. r.zone or ""))
        row.known:SetText(req.Known(r.who))
        row.status:SetText(Status(r))
        row.price:SetText(Short(r.price))
        row.terms:SetText(r.saw and Open(r) and BAD .. "They saw " .. Short(r.saw) .. "|r" or Terms(r))
        row.main:SetShown(r.dir == "in" and Open(r))
        row.main:SetText(r.state == "waiting" and "Accept" or "Ready")
        row.no:SetText(not Open(r) and "Remove" or r.dir == "in" and r.state == "waiting" and "Decline" or "Cancel")
        row:Show()
        finished = finished or not Open(r)
    end
    for i = #list + 1, #p.rows do p.rows[i]:Hide() end
    p.content:SetHeight(math.max(#list * 72, 1))
    p.clear:SetShown(finished)
    p.empty:SetShown(#list == 0)
    if req.side == "in" then
        p.empty.title:SetText("No requests from buyers yet")
        p.empty.line:SetText(PricedCount() == 0 and "Set a price on a craft first, then buyers can ask you for it."
            or me.available == false and "Your shop is closed. Open it so buyers can find you." or "When someone asks for one of your crafts, you can accept or decline it here.")
    else
        p.empty.title:SetText("You haven't requested anything yet")
        p.empty.line:SetText("Find a craft you like and click 'Request this craft'. You can follow it here.")
    end
    p.empty.go:SetText(req.side == "in" and "Go to My shop" or "Find a crafter")
    UpdateMinimap()
end

function req.Build(p)
    p.rows = {}
    p["in"] = Button(p, "", 16, -58, 150, function() req.side = "in" Refresh() end, nil, 28, MARK.shop)
    p.out = Button(p, "", 172, -58, 146, function() req.side = "out" Refresh() end, nil, 28, MARK.ask)
    p.people = Button(p, "People", 324, -58, 92, function() req.side = "people" Refresh() end, nil, 28, MARK.star)
    p.ledger = Button(p, "Ledger", 422, -58, 92, function() req.side = "ledger" Refresh() end, nil, 28, MARK.coins)
    p.clear = Button(p, "Clear finished", 522, -58, 116, function()
        for i = #me.requests, 1, -1 do
            local r = me.requests[i]
            if r.dir == req.side and not Open(r) then table.remove(me.requests, i) end
        end
        req.Update()
    end, nil, 28)
    Arrow(Button(p, "Notifications", 644, -58, 160, req.Menu, nil, 28, MARK.bell))
    local scroll = CreateFrame("ScrollFrame", nil, p, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 16, -100)
    scroll:SetSize(764, 482)
    scroll.scrollBarHideable = true
    p.content = CreateFrame("Frame", nil, scroll)
    p.content:SetSize(764, 1)
    scroll:SetScrollChild(p.content)
    p.scroll = scroll
    req.BuildLedger(p)
    p.faces = {}
    p.folk = CreateFrame("Frame", nil, p)
    p.folk:SetAllPoints()
    Text(p.folk, 16, -98, "Your stars and notes are private. Other players only see how many people recommend someone.", "GameFontHighlightSmall", 764, COLOR.dim)
    local crowd = CreateFrame("ScrollFrame", nil, p.folk, "UIPanelScrollFrameTemplate")
    crowd:SetPoint("TOPLEFT", 16, -118)
    crowd:SetSize(764, 464)
    crowd.scrollBarHideable = true
    p.crowd = CreateFrame("Frame", nil, crowd)
    p.crowd:SetSize(764, 1)
    crowd:SetScrollChild(p.crowd)
    local e = CreateFrame("Frame", nil, p)
    p.empty = e
    e:SetPoint("TOPLEFT", 16, -230)
    e:SetSize(788, 160)
    e.title = Centered(e, 0, 0, 788, "GameFontHighlightLarge")
    e.line = Centered(e, 0, -30, 788, nil, COLOR.dim)
    e.go = Button(e, "", 304, -62, 180, function() Go(req.side == "in" and "crafter" or "buyer") end, nil, 30)
end

-- before a request goes out, the buyer says who brings the materials
local sheet
function req.Confirm(l)
    if not sheet then
        local cover = CreateFrame("Frame", nil, window)
        cover:SetAllPoints()
        cover:SetFrameLevel((window:GetFrameLevel() or 0) + 60)
        cover:EnableMouse(true)
        local shade = cover:CreateTexture(nil, "BACKGROUND")
        shade:SetAllPoints()
        shade:SetColorTexture(0, 0, 0, 0.65)
        sheet = Panel(cover, 190, -130, 440, 322)
        Paint(sheet, COLOR.window, COLOR.frame)
        sheet.cover = cover
        sheet.icon = ItemIcon(sheet, 16, -16, 40)
        sheet.title = Text(sheet, 68, -17, "", "GameFontHighlightMedium", 350)
        sheet.sub = Text(sheet, 68, -38, "", nil, 350, COLOR.dim)
        Text(sheet, 16, -76, "Who brings the materials?", "GameFontHighlightMedium")
        sheet.picks = {}
        for i, o in ipairs({ { MARK.bag, "I'll bring them", false }, { MARK.crate, "The crafter supplies them", true } }) do
            local b = Button(sheet, "", i == 1 and 16 or 224, -102, 200, function(self)
                if self.off then return end
                sheet.mats = o[3]
                sheet.Look()
            end, nil, 120)
            b.icon = ItemIcon(b, 82, -14, 36)
            b.icon:Look("Interface\\Icons\\" .. o[1])
            Centered(b, 6, -60, 188, nil, nil, o[2])
            b.price = Centered(b, 6, -82, 188, "GameFontHighlightMedium", COLOR.gold)
            b.mats = o[3]
            sheet.picks[i] = b
        end
        sheet.note = Centered(sheet, 16, -236, 408, nil, COLOR.dim)
        sheet.send = Button(sheet, "Send request", 16, -266, 268, function()
            if sheet.mats == nil then return end
            sheet.cover:Hide()
            req.New(sheet.l, sheet.mats)
        end, "main", 36, MARK.ask)
        Button(sheet, "Cancel", 292, -266, 132, function() sheet.cover:Hide() end, nil, 36)
        function sheet.Look()
            for _, b in ipairs(sheet.picks) do b:SetOn(sheet.mats == b.mats) end
            sheet.send:SetAlpha(sheet.mats == nil and 0.45 or 1)
            local missing, mats = 0, sheet.l.r.mats or {}
            for _, m in ipairs(mats) do
                if C_Item.GetItemCount(m.item) < m.qty then missing = missing + 1 end
            end
            sheet.note:SetText(sheet.mats == nil and "Pick one to continue." or sheet.mats and "You only pay. The price includes the materials."
                or #mats == 0 and "Bring the materials when you meet." or missing == 0 and GOOD .. "You have all the materials with you.|r"
                or "You're still missing " .. missing .. " of " .. #mats .. " materials.")
        end
    end
    sheet.l = l
    local title, icon, quality = ItemLook(l.r.item, l.r.name, l.r.icon)
    sheet.icon:Look(icon, quality)
    sheet.title:SetText(title)
    sheet.sub:SetText(Name(l.who) .. " - " .. l.zone .. (TURN[l.turn or 0] and " - " .. TURN[l.turn] or ""))
    local prices = { l.f.own or false, (WithMats(l.r, l.f, l.markup)) or false }
    sheet.mats = nil
    for i, b in ipairs(sheet.picks) do
        b.off = not prices[i]
        b:SetAlpha(b.off and 0.45 or 1)
        b.price:SetText(prices[i] and Short(prices[i]) or "Not offered")
    end
    if not prices[1] then sheet.mats = true elseif not prices[2] then sheet.mats = false end
    sheet.Look()
    sheet.cover:Show()
end

local function ShowOnMap(l)
    if InCombatLockdown() then Say("you can open the map after combat.") return end
    local open = C_Map.OpenWorldMap or OpenWorldMap
    if open then open(l.map) else Say("" .. Name(l.who) .. " is in " .. Location(l) .. ".") end
end

-- the landing page: buy or sell
local function BuildHome(h, go)
    Centered(h, 16, -96, 788, "GameFontHighlightLarge", nil, "Welcome to " .. NAME)
    Centered(h, 16, -122, 788, nil, COLOR.dim, "What would you like to do?")
    local function Choice(x, icon, title, line, key)
        local b = Card(h, x, -160, 388, 270, function() go(key) end)
        b.icon = ItemIcon(b, 150, -36, 88)
        b.icon:Look("Interface\\Icons\\" .. icon)
        Centered(b, 14, -146, 360, "GameFontHighlightLarge", nil, title)
        Centered(b, 14, -174, 360, nil, COLOR.dim, line)
        b.status = Centered(b, 14, -216, 360, "GameFontHighlightMedium", COLOR.gold)
        return b
    end
    h.buy = Choice(16, MARK.find, "I need something crafted", "Pick a profession, compare prices and message a crafter.", "buyer")
    h.sell = Choice(416, MARK.shop, "I'm a crafter", "Set your prices once and let buyers come to you.", "crafter")
    local function Small(x, icon, title, key)
        local b = Card(h, x, -442, 388, 68, function() go(key) end)
        ItemIcon(b, 16, -15, 38):Look("Interface\\Icons\\" .. icon)
        Text(b, 70, -17, title, "GameFontHighlightMedium", 300)
        b.line = Text(b, 70, -38, "", nil, 306, COLOR.dim)
        return b
    end
    h.ask = Small(16, MARK.ask, "Requests", "requests")
    h.list = Small(416, MARK.list, "Shopping list", "shopping")
end

local function BuildBuyer(page)
    local b = page
    local function ask() FindCrafters(page.search:GetText()) end
    page.search = Box(page, 16, -58, 656, 40, "Which craft do you need? For example: Crusader", function(self, userInput)
        filter = strtrim(self:GetText()):lower()
        if userInput and filter ~= "" then picking.buyer = false end
        Refresh()
    end, 36, "GameFontHighlightMedium")
    page.search:SetScript("OnEnterPressed", ask)
    Button(page, "Search", 680, -58, 124, ask, "main", 36, MARK.find)

    -- step one: the profession tiles. Step two, the results, is everything below
    page.picker = CreateFrame("Frame", nil, page)
    page.picker:SetAllPoints()
    Centered(page.picker, 16, -112, 788, "GameFontHighlightLarge", nil, "What do you need crafted?")
    Centered(page.picker, 16, -136, 788, nil, COLOR.dim, "Pick a profession, or type a name above and press Enter.")
    page.tiles = Tiles(page.picker, -164, function(prof) page.pick(prof) end)
    Button(page.picker, "Browse all crafts", 310, -516, 200, function() page.pick(nil) end, nil, 30, MARK.find)

    page.results = CreateFrame("Frame", nil, page)
    page.results:SetAllPoints()
    local r = page.results

    -- one quiet row of filters; an active one turns purple
    local resets = {}
    local function Menu(x, w, all, mark, values, set, look)
        local button
        local function choose(label, value)
            set(value)
            button.mark = value and look and look(value) or mark
            button:SetText(label)
            button:SetOn(value ~= nil)
        end
        local function open()
            MenuUtil.CreateContextMenu(button, function(_, root)
                local function pick(label, value)
                    root:CreateButton((value and look and Mark(look(value), 16) or "") .. label, function() choose(label, value) Refresh() end)
                end
                pick(all, nil)
                local seen, names = {}, {}
                for _, l in ipairs(select(2, Listings())) do
                    local v = values(l)
                    if v and not seen[v] then seen[v] = true names[#names + 1] = v end
                end
                table.sort(names)
                for _, v in ipairs(names) do pick(v, v) end
            end)
        end
        button = Arrow(Button(r, all, x, -102, w, open, nil, nil, mark))
        local function reset() choose(all, nil) end
        resets[#resets + 1] = reset
        return reset, choose, open
    end
    Menu(16, 112, "Any zone", MARK.map, function(l) return l.zone end, function(v) zoneFilter = v end)
    local resetType, chooseType, openTypes
    local _, chooseProf = Menu(132, 138, "Any profession", MARK.prof, function(l) return l.r.prof end, function(v)
        profFilter = v
        if resetType then resetType() end
    end, ProfIcon)
    resetType, chooseType, openTypes = Menu(274, 96, "Any type", MARK.kind, function(l)
        if not profFilter or l.r.prof == profFilter then return Category(l.r) end
    end, function(v) slotFilter = v end)
    b.max = Box(r, 374, -102, 72, 6, "Max gold", function(self)
        local gold = tonumber(self:GetText())
        maxPrice = gold and gold * 10000 or nil
        Refresh()
    end)
    b.max:SetSize(72, 24)
    b.max:SetNumeric(true)
    resets[#resets + 1] = function() b.max:SetText("") end
    local fav = Button(r, "Favourites", 450, -102, 94, function(self)
        favOnly = not favOnly
        self:SetOn(favOnly)
        Refresh()
    end, nil, nil, MARK.star)
    local guild = Button(r, "My guild", 548, -102, 84, function(self)
        guildOnly = not guildOnly
        self:SetOn(guildOnly)
        Refresh()
    end, nil, nil, MARK.guild)
    resets[#resets + 1] = function()
        favOnly, guildOnly = false, false
        fav:SetOn(false)
        guild:SetOn(false)
    end
    Button(r, "Prices: I bring the mats", 636, -102, 168, function(self)
        withMats = not withMats
        self.mark = withMats and MARK.crate or MARK.bag
        self:SetText(withMats and "Prices: mats included" or "Prices: I bring the mats")
        Refresh()
    end, nil, nil, MARK.bag)

    -- picking a profession starts a fresh search; answers from the last minute are used again
    function b.pick(prof)
        local focus = GetCurrentKeyBoardFocus()
        if focus then focus:ClearFocus() end
        b.search:SetText("")
        b.reset()
        if prof then chooseProf(prof, prof) end
        picking.buyer, b.list.picked = false, nil
        if lastAsk and lastAsk.text == "" and GetTime() - lastAsk.time < 60 then Refresh() else FindCrafters("") end
    end
    b.back = Button(r, "Professions", 16, -136, 112, function()
        b.search:SetText("")
        b.reset()
        picking.buyer = true
        Refresh()
        b.fade:Play()
    end, nil, nil, MARK.prof)
    b.count = Text(r, 138, -142, "", nil, 144, COLOR.dim)
    b.kinds = {}
    for i = 1, 5 do
        local tile = Button(r, "", 16 + (i - 1) * 79, -166, 74, function(self)
            if self.slot.menu then openTypes() return end
            if self.slot.value then chooseType(self.slot.label, self.slot.value) else resetType() end
            Refresh()
        end, nil, 50)
        tile.icon = ItemIcon(tile, 25, -5, 24)
        tile.name = Centered(tile, 3, -34, 68, "GameFontHighlightSmall")
        tile:HookScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine(self.slot.menu and "All types" or self.slot.label .. ": " .. self.slot.n .. (self.slot.n == 1 and " offer" or " offers"), 1, 1, 1)
            GameTooltip:Show()
        end)
        tile:HookScript("OnLeave", function() GameTooltip:Hide() end)
        b.kinds[i] = tile
    end
    -- shown after clicking a crafter's pin on the map
    b.who = Button(r, "", 16, -136, 264, function() whoFilter = nil Refresh() end)
    b.who:SetOn(true)
    resets[#resets + 1] = function() whoFilter = nil end
    b.reset = function() for _, reset in ipairs(resets) do reset() end end
    b.sort = Button(r, "Cheapest first", 286, -136, 120, function(self)
        nearest = not nearest
        self.mark = nearest and MARK.map or MARK.coins
        self:SetText(nearest and "My zone first" or "Cheapest first")
        Refresh()
    end, nil, nil, MARK.coins)
    b.list = List(r, -166, 418, 66)

    local e = CreateFrame("Frame", nil, r)
    b.empty = e
    e:SetPoint("TOPLEFT", 16, -230)
    e:SetSize(788, 160)
    e.title = Text(e, 0, 0, "", "GameFontHighlightLarge", 788)
    e.line = Text(e, 0, -30, "", nil, 788, COLOR.dim)
    e.title:SetJustifyH("CENTER")
    e.line:SetJustifyH("CENTER")
    e.action = Button(e, "", 304, -62, 180, function(self)
        if self.does == "Clear filters" then
            b.reset()
            Refresh()
        elseif self.does == "Pick another profession" then
            b.reset()
            picking.buyer = true
            Refresh()
        else
            b.search:SetText("")
            FindCrafters("")
        end
    end, nil, 30)

    local d = Detail(r, -136, 448, -140)
    b.detail = d
    d.turn = Text(d, 66, -48, "", nil, 284, COLOR.dim)
    d.known = Text(d, 66, -62, "", "GameFontHighlightSmall", 284, COLOR.gold)
    for i, label in ipairs({ "I bring the mats", "Mats included" }) do
        local p = Panel(d, i == 1 and 14 or 186, -76, 164, 52)
        Paint(p, COLOR.field, COLOR.field)
        Text(p, 10, -9, Mark(i == 1 and MARK.bag or MARK.crate, 12) .. label, "GameFontHighlightSmall", 144, COLOR.dim)
        d[i == 1 and "ownValue" or "inclValue"] = Text(p, 10, -26, "", "GameFontHighlightMedium", 150, COLOR.gold)
    end
    RightText(d, 14, -140, "GameFontHighlightSmall", 52, COLOR.dim):SetText("Have")
    d.main = Button(d, "", 14, -364, 336, function()
        if found[d.listing.key] then
            if req.Pending(d.listing.who, d.spell) then req.Show("out")
            elseif d.listing.asks then req.Confirm(d.listing)
            else Whisper(d.listing) end
            return
        end
        selected.crafter = tonumber(d.listing.key:match("#(%d+)$"))
        picking.crafter, shopProf = false, nil
        Go("crafter")
    end, "main", 36)
    d.whisper = Button(d, "Whisper", 240, -364, 110, function() Whisper(d.listing) end, nil, 36, MARK.letter)
    Button(d, "Add mats to list", 14, -408, 124, function()
        if not d.mats or #d.mats == 0 then Say("no materials known for this craft.") return end
        for _, m in ipairs(d.mats) do me.shop[m.item] = (me.shop[m.item] or 0) + m.qty end
        Say("added to your shopping list.")
        DrawShop()
    end, nil, 26, MARK.list)
    d.map = Button(d, "Show on map", 143, -408, 108, function() ShowOnMap(d.listing) end, nil, 26, MARK.map)
    d.fav = Button(d, "", 256, -408, 94, function()
        local who = d.listing.who
        CraftMatchDB.favs[who] = not CraftMatchDB.favs[who] or nil
        Refresh()
        UpdatePins()
    end, nil, 26, MARK.star)
end

-- opening the profession lets us read its recipes; the game only allows this from a click
local function OpenProfession(line)
    if InCombatLockdown() then Say("you can open your profession after combat.") return end
    if C_TradeSkillUI.OpenTradeSkill then pcall(C_TradeSkillUI.OpenTradeSkill, line) end
end

local function BuildCrafter(page, sync)
    local c = page
    c.picker = CreateFrame("Frame", nil, page)
    c.picker:SetAllPoints()
    Centered(c.picker, 16, -66, 788, "GameFontHighlightLarge", nil, "Select your profession")
    c.pickLine = Centered(c.picker, 16, -92, 788, nil, COLOR.dim)
    local line -- skill line of the picked profession
    local function pick(prof, newLine)
        shopProf, line, picking.crafter, selected.crafter = prof, newLine, false, nil
        local read = not prof
        for _, r in pairs(me.recipes) do read = read or r.prof == prof end
        if not read then OpenProfession(newLine) end
        Refresh()
        c.fade:Play()
    end
    c.tiles = Tiles(c.picker, -124, pick)
    c.all = Button(c.picker, "Show all my crafts", 310, -482, 200, function() pick(nil) end, nil, 30, MARK.prof)

    local w = CreateFrame("Frame", nil, page)
    w:SetAllPoints()
    c.work = w
    local top = Panel(w, 16, -58, 788, 50)
    c.status = Text(top, 14, -9, "", "GameFontHighlightMedium", 600)
    c.about = Text(top, 14, -29, "", nil, 600, COLOR.dim)
    c.steps = {}
    for i, label in ipairs({ "Open your profession window", "Set a price on a craft", "Open your shop" }) do
        local step = Text(top, ({ 14, 236, 424 })[i], -19, "", nil, ({ 216, 182, 160 })[i])
        step.label = label
        c.steps[i] = step
    end
    c.open = Button(top, "", 654, -12, 120, function()
        me.available = me.available == false
        Changed()
    end, nil, 26, MARK.open)

    c.turn = Arrow(Button(w, "", 16, -116, 214, TurnMenu, nil, nil, MARK.time))
    Arrow(Button(w, "Professions on map", 236, -116, 164, ProfMenu, nil, nil, MARK.map))
    local spot = Button(w, "", 440, -116, 180, function()
        me.shareSpot = me.shareSpot == false
        Changed()
    end, nil, nil, MARK.map)
    ScanButton(w, 626, -116, 178)
    Text(w, 16, -156, "Your crafts", "GameFontHighlightMedium")
    c.prof = Button(w, "", 118, -150, 140, function()
        picking.crafter = true
        Refresh()
        c.fade:Play()
    end)
    local all = Button(w, "", 264, -150, 142, function()
        CraftMatchDB.showAll = not CraftMatchDB.showAll
        Changed()
    end, nil, nil, MARK.list)
    sync[#sync + 1] = function()
        c.turn:SetText("Usually takes: " .. (TURN[me.turn or 0] or "not set"))
        spot:SetOn(me.shareSpot ~= false)
        spot:SetText("Share my map spot: " .. (me.shareSpot ~= false and "on" or "off"))
        all:SetOn(CraftMatchDB.showAll and true or false)
        all:SetText("All recipes: " .. (CraftMatchDB.showAll and "on" or "off"))
    end
    c.list = List(w, -180, 404, 50)
    c.empty = Text(w, 16, -196, "", nil, nil, COLOR.dim)
    c.openProf = Button(w, "", 16, -236, 200, function() OpenProfession(line) end, nil, 30)

    local d = Detail(w, -150, 434, -172)
    c.detail = d
    Text(d, 14, -69, Mark(MARK.bag) .. "Buyer brings the mats")
    d.own = MoneyInput(d, 198, -65, function(v) Fee().own = v end)
    local function Mode(label, x, mode)
        return Button(d, label, x, -96, 165, function() Fee().mode = mode Refresh() end)
    end
    Text(d, 14, -200, "", nil)
    d.single = Mode("One price", 14, nil)
    d.each = Mode("Price each material", 185, "item")
    d.priceLabel = Text(d, 14, -135, "", nil, 180)
    d.one = MoneyInput(d, 198, -131, function(v) Fee().incl = v end)
    d.markup = Box(d, 198, -131, 48, 3, nil, function(self, userInput)
        if userInput then me.markup = tonumber(self:GetText()) or 0 UpdateTotal() end
    end)
    d.markup:SetNumeric(true)
    d.save = function(item, v)
        local fee = Fee()
        fee.mats = fee.mats or {}
        fee.mats[item] = v
        UpdateTotal()
    end
    -- fills in every material at its auction price; ones we have no price for are left alone
    d.fromAH = Button(d, "Use AH prices", 252, -130, 98, function()
        local fee, mats, found = Fee(), me.recipes[selected.crafter].mats or {}, 0
        fee.mats = fee.mats or {}
        for _, m in ipairs(mats) do
            local each = AHPrice(m.item)
            if each then fee.mats[m.item], found = each * m.qty, found + 1 end
        end
        if found == 0 then Say("no auction prices for these materials yet. Scan the auction house first.")
        elseif found < #mats then Say("filled in " .. found .. " of " .. #mats .. " materials from " .. ScanNote(mats) .. ". There's no auction price for the rest, so set those yourself.")
        else Say("material prices filled in from " .. ScanNote(mats) .. ". Your markup is added on top.") end
        Refresh()
    end, nil, 22)
    d.fromAH:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Fills in each material's price from " .. (ScanNote(me.recipes[selected.crafter].mats) or "your latest auction house scan") .. ".\nPrices may have changed since then. This replaces prices you typed in.", 1, 1, 1)
        GameTooltip:Show()
    end)
    d.fromAH:HookScript("OnLeave", function() GameTooltip:Hide() end)
    d.suggest = Text(d, 14, -394, "", "GameFontHighlightSmall", 336, COLOR.dim)
    d.scanNote = Text(d, 14, -410, "", "GameFontHighlightSmall", 340, COLOR.dim)
end

local function BuildShopping(p)
    Text(p, 16, -62, Mark(MARK.list, 18) .. "Materials to get", "GameFontHighlightLarge")
    Text(p, 16, -86, "Click a material to search for it at the auction house. It ticks off once you have enough.", nil, nil, COLOR.dim)
    ShopList(p, 16, -114, 764, 408)
    Button(p, "Open small window", 16, -558, 160, OpenShop, nil, 26, MARK.list)
    ScanButton(p, 182, -558, 160, 26)
    Button(p, "Clear list", 704, -558, 100, function() wipe(me.shop) DrawShop() end, nil, 26)
end

function CreateWindow()
    local f = Panel(UIParent, 0, 0, 820, 600)
    f:ClearAllPoints()
    f:SetPoint("CENTER")
    f:SetFrameStrata("HIGH")
    Movable(f, "pos")
    _G.CraftMatchFrame = f
    f.sync, f.tabs = {}, {} -- sync redraws settings that can also be changed on the options page
    tinsert(UISpecialFrames, "CraftMatchFrame")
    Icon(f, 14, -10, 26):SetTexture(LOGO)
    Text(f, 46, -16, NAME, "GameFontHighlightLarge")
    for _, t in ipairs({ { "home", "Home", 146, 66, MARK.home }, { "buyer", "Find a crafter", 214, 116, MARK.find }, { "crafter", "My shop", 332, 86, MARK.shop },
        { "requests", "Requests", 420, 116, MARK.ask }, { "shopping", "Shopping list", 538, 140, MARK.list } }) do
        local key = t[1]
        local page = CreateFrame("Frame", nil, f)
        page:SetAllPoints()
        page.fade = page:CreateAnimationGroup()
        local a = page.fade:CreateAnimation("Alpha")
        a:SetFromAlpha(0.2)
        a:SetToAlpha(1)
        a:SetDuration(0.18)
        f[key] = page
        f.tabs[key] = Button(f, t[2], t[3], -10, t[4], function() Go(key) end, "tab", 35, t[5])
    end
    Arrow(Button(f, "Options", 684, -12, 94, OptionsMenu, nil, nil, MARK.options))
    local line = f:CreateTexture(nil, "ARTWORK")
    line:SetPoint("TOPLEFT", 1, -45)
    line:SetSize(818, 1)
    line:SetColorTexture(unpack(COLOR.line))
    BuildHome(f.home, Go)
    BuildBuyer(f.buyer)
    BuildCrafter(f.crafter, f.sync)
    req.Build(f.requests)
    BuildShopping(f.shopping)
    f:Hide()
    return f
end

-- clicking a pin on the world map
function OpenCrafter(who)
    window = window or CreateWindow()
    -- keep the window in front of the map
    local strata = WorldMapFrame:GetFrameStrata()
    window:SetFrameStrata((strata == "FULLSCREEN" or strata == "FULLSCREEN_DIALOG") and "FULLSCREEN_DIALOG" or "DIALOG")
    window:Show()
    if who == "You" then Go("crafter") return end
    local b = window.buyer
    b.search:SetText("")
    b.reset()
    whoFilter, b.list.picked = who, nil
    picking.buyer = false
    Go("buyer")
end

-- window size from the options page
local function SetWindowScale(scale)
    CraftMatchDB.scale = scale
    if window then window:SetScale(scale) end
    if small then small:SetScale(scale) end
end

local mini
local function Toggle()
    window = window or CreateWindow()
    window:SetShown(not window:IsShown())
    Refresh()
end

function UpdateMinimap()
    if not mini then
        mini = CreateFrame("Button", "CraftMatchMinimapButton", Minimap)
        mini:SetSize(31, 31)
        mini:SetFrameStrata("MEDIUM")
        mini:SetFrameLevel(8)
        local icon = mini:CreateTexture(nil, "BACKGROUND")
        icon:SetSize(20, 20)
        icon:SetPoint("CENTER")
        icon:SetTexture(LOGO)
        local border = mini:CreateTexture(nil, "OVERLAY")
        border:SetSize(53, 53)
        border:SetPoint("TOPLEFT")
        border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
        local function Place()
            local a, radius = CraftMatchDB.angle or 3.9, Minimap:GetWidth() / 2 + 6
            mini:ClearAllPoints()
            mini:SetPoint("CENTER", Minimap, "CENTER", math.cos(a) * radius, math.sin(a) * radius)
        end
        mini:RegisterForDrag("LeftButton")
        mini:SetScript("OnDragStart", function(self)
            self:SetScript("OnUpdate", function()
                local x, y = GetCursorPosition()
                local cx, cy = Minimap:GetCenter()
                local scale = Minimap:GetEffectiveScale()
                CraftMatchDB.angle = math.atan2(y / scale - cy, x / scale - cx)
                Place()
            end)
        end)
        mini:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
        -- the alert: a pulsing glow and the number of requests that need a look
        mini.alert = mini:CreateTexture(nil, "OVERLAY", nil, 2)
        mini.alert:SetPoint("CENTER")
        mini.alert:SetSize(58, 58)
        mini.alert:SetTexture(GLOW)
        mini.alert:SetBlendMode("ADD")
        mini.pulse = mini.alert:CreateAnimationGroup()
        mini.pulse:SetLooping("BOUNCE")
        local fade = mini.pulse:CreateAnimation("Alpha")
        fade:SetFromAlpha(1)
        fade:SetToAlpha(0.25)
        fade:SetDuration(0.7)
        mini.count = mini:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
        mini.count:SetPoint("BOTTOMRIGHT", 2, -2)
        mini:SetScript("OnClick", function()
            if req.Attention() > 0 then req.Show(req.Attention("in") > 0 and "in" or "out") else Toggle() end
        end)
        mini:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_LEFT")
            GameTooltip:AddLine(NAME)
            local n = req.Attention()
            if n > 0 then GameTooltip:AddLine(req.Attention("in") > 0 and req.Summary() or "There is news about your requests", 0.95, 0.79, 0.36) end
            GameTooltip:AddLine(n > 0 and "Click to see it, drag to move" or "Click to open, drag to move", 1, 1, 1)
            GameTooltip:Show()
        end)
        mini:SetScript("OnLeave", function() GameTooltip:Hide() end)
        Place()
    end
    -- with the button hidden, it still appears while something needs you, if you chose that kind of notification
    local n = me and req.On("minimap") and req.Attention() or 0
    mini:SetShown(CraftMatchDB.minimap ~= false or n > 0)
    mini.alert:SetShown(n > 0)
    mini.count:SetText(n > 0 and n or "")
    if n > 0 then mini.pulse:Play() else mini.pulse:Stop() end
end

-- the page under Options > AddOns > CraftMatch
local function CreateOptions()
    if options or not (Settings and Settings.RegisterCanvasLayoutCategory) then return end
    options = CreateFrame("Frame")
    options:Hide()
    Icon(options, 16, -14, 32):SetTexture(LOGO)
    Text(options, 56, -22, NAME, "GameFontNormalLarge")
    local checks, x, y = {}, 16, -60
    local function Box(label, get, set)
        local b = CreateFrame("CheckButton", nil, options, "UICheckButtonTemplate")
        b:SetPoint("TOPLEFT", x, y)
        Text(options, x + 34, y - 10, label, "GameFontHighlight")
        checks[#checks + 1] = function() b:SetChecked(get()) end
        b:SetScript("OnClick", function(self) set(self:GetChecked() and true or false) end)
        y = y - 30
    end
    local function Check(label, store, key, onByDefault)
        Box(label, function()
            local v = store()[key]
            if onByDefault then return v ~= false end
            return v and true or false
        end, function(v)
            store()[key] = v
            UpdateMinimap()
            Changed()
        end)
    end
    local function Heading(label)
        Text(options, x + 4, y - 8, label, "GameFontNormal")
        y = y - 28
    end
    local function Account() return CraftMatchDB end
    local function Character() return me end
    Heading("Display (all characters)")
    Check("Show the minimap button", Account, "minimap", true)
    Check("Show crafters on the world map", Account, "mapPins", true)
    Check("Make crafter pins glow", Account, "glow", true)
    Check("Show all my recipes", Account, "showAll", false)
    Heading("Crafting (this character)")
    Check("Open my shop, so buyers can find me", Character, "available", true)
    Check("Share my map spot", Character, "shareSpot", true)
    local turn = Arrow(Button(options, "", 20, y - 8, 220, TurnMenu))
    Arrow(Button(options, "My professions on the map", 20, y - 40, 220, ProfMenu))
    y = y - 78
    Heading("Window size")
    local size = Panel(options, 20, y - 10, 220, 14, "Slider")
    Paint(size, COLOR.field, COLOR.line)
    size:SetOrientation("HORIZONTAL")
    size:SetThumbTexture(WHITE)
    size:GetThumbTexture():SetSize(12, 20)
    size:GetThumbTexture():SetVertexColor(unpack(COLOR.gold))
    size:SetMinMaxValues(80, 140)
    size:SetValueStep(5)
    size:SetObeyStepOnDrag(true)
    local percent = Text(options, 252, y - 11, "")
    size:SetScript("OnValueChanged", function(_, value)
        value = math.floor(value / 5 + 0.5) * 5
        percent:SetText(value .. "%")
        SetWindowScale(value / 100)
    end)
    Button(options, "Open " .. NAME, 20, y - 46, 220, function()
        if SettingsPanel and HideUIPanel then HideUIPanel(SettingsPanel) end
        if not window or not window:IsShown() then SlashCmdList["CRAFTMATCH"]("") end
    end)
    -- second column
    x, y = 346, -60
    Heading("Tell me about requests with a...")
    for _, w in ipairs(req.WAYS) do
        Box(Mark(w[3], 16) .. w[2], function() return req.On(w[1]) end, function() req.Flip(w[1]) end)
    end
    Button(options, "Try it", x + 4, y - 6, 110, req.Test, nil, nil, MARK.bell)
    y = y - 40
    Heading("Crafters to show on the world map")
    for _, line in ipairs(PROF_ORDER) do
        Box(Mark(ProfIcon(ProfName(line)), 16) .. ProfName(line), function() return MapShows(line) end, function() ToggleMap(line) end)
    end
    function options.sync()
        for _, check in ipairs(checks) do check() end
        size:SetValue((CraftMatchDB.scale or 1) * 100)
        turn:SetText("Usually takes: " .. (TURN[me.turn or 0] or "not set"))
    end
    options:SetScript("OnShow", options.sync)
    options.sync()
    options.category = Settings.RegisterCanvasLayoutCategory(options, NAME)
    Settings.RegisterAddOnCategory(options.category)
end

SLASH_CRAFTMATCH1 = "/craftmatch"
SLASH_CRAFTMATCH2 = "/cm"
SlashCmdList["CRAFTMATCH"] = function(arg)
    if arg == "list" then OpenShop() return end
    if arg == "requests" then req.Show(req.Attention("in") > 0 and "in" or nil) return end
    if arg == "ledger" then req.Show("ledger") return end
    if arg == "people" then req.Show("people") return end
    if arg == "options" and options then OpenOptions() return end
    if arg == "mats" then
        local total, with = 0, 0
        for _, r in pairs(me.recipes) do
            total = total + 1
            if r.mats and #r.mats > 0 then with = with + 1 end
        end
        Say("" .. with .. " of " .. total .. " recipes have materials.")
        return
    end
    Toggle()
end

local function Scan()
    local ui = C_TradeSkillUI
    if not ui or ui.IsTradeSkillLinked() or ui.IsTradeSkillGuild() or ui.IsNPCCrafting() then return end
    local info = ui.GetBaseProfessionInfo()
    local prof = info and info.professionName
    if not prof then return end
    for _, id in ipairs(ui.GetAllRecipeIDs() or {}) do
        local recipe = ui.GetRecipeInfo(id)
        local own = recipe and recipe.learned and ProfOf(id, prof)
        if own then
            local s = ui.GetRecipeSchematic(id, false)
            local mats = {}
            for _, slot in ipairs(s and s.reagentSlotSchematics or {}) do
                local first = slot.reagents and slot.reagents[1]
                if (slot.required or slot.reagentType == Enum.CraftingReagentType.Basic) and first and first.itemID and (slot.quantityRequired or 0) > 0 then
                    mats[#mats + 1] = { item = first.itemID, qty = slot.quantityRequired }
                end
            end
            me.recipes[id] = { name = recipe.name, prof = own, item = s and s.outputItemID, icon = recipe.icon, mats = mats }
        end
    end
end

local events = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE", "GET_ITEM_INFO_RECEIVED", "CHAT_MSG_ADDON",
    "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", "AUCTION_HOUSE_BROWSE_RESULTS_ADDED", "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "BAG_UPDATE_DELAYED", "PLAYER_REGEN_ENABLED" }) do
    events:RegisterEvent(e)
end
events:SetScript("OnEvent", function(_, event, prefix, msg, _, sender)
    if event == "CHAT_MSG_ADDON" then
        if me and prefix == PREFIX then Receive(msg, sender) end
        return
    end
    if event == "PLAYER_LOGIN" then
        CraftMatchDB = CraftMatchDB or {}
        CraftMatchDB.chars = CraftMatchDB.chars or {}
        CraftMatchDB.ah = CraftMatchDB.ah or {}
        CraftMatchDB.favs = CraftMatchDB.favs or {}
        CraftMatchDB.people = CraftMatchDB.people or {}
        CraftMatchDB.sales = CraftMatchDB.sales or {}
        CraftMatchDB.history = CraftMatchDB.history or {}
        CraftMatchDB.recs = CraftMatchDB.recs or {}
        for who, from in pairs(CraftMatchDB.recs) do
            if time() - from.at > 60 * 86400 then CraftMatchDB.recs[who] = nil end
        end
        CraftMatchDB.notify = CraftMatchDB.notify or {}
        CraftMatchDB.mapHide = CraftMatchDB.mapHide or {}
        C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
        C_Timer.After(10, function() JoinTemporaryChannel(CHANNEL) end)
        -- send replies slowly so the game doesn't drop them
        C_Timer.NewTicker(1.1, function()
            local nextMsg = table.remove(req.urgent, 1) or table.remove(queue, 1)
            if nextMsg then Send(nextMsg[2], "WHISPER", nextMsg[1]) end
        end)
        C_Timer.NewTicker(5, function() if me then req.Tend() end end)
        UpdateMinimap()
        if WorldMapFrame then
            WorldMapFrame:HookScript("OnShow", UpdatePins)
            hooksecurefunc(WorldMapFrame, "OnMapChanged", UpdatePins)
        end
        local key = UnitGUID("player")
        me = CraftMatchDB.chars[key] or { recipes = {}, fees = {} }
        CraftMatchDB.chars[key] = me
        me.shop = me.shop or {}
        me.mapProfs = me.mapProfs or {}
        me.requests = me.requests or {}
        C_Timer.After(12, req.Resume)
        -- 0.11.0 could save crafts under the wrong profession. Prices are kept separately, so
        -- a craft removed here gets its price back when its profession window is next opened
        for id, r in pairs(me.recipes) do
            r.prof = ProfOf(id, r.prof)
            if not r.prof then me.recipes[id] = nil end
        end
        CreateOptions()
        local saved = 0
        for _, f in pairs(me.fees) do
            if f.own or f.incl or f.mats then saved = saved + 1 end
        end
        print(NAME .. " 0.15.0 loaded. Saved fees found: " .. saved .. ". Type /cm to open it.")
        return
    end
    if not me then return end
    if event == "PLAYER_REGEN_ENABLED" then req.Pop() return end
    if event == "AUCTION_HOUSE_SHOW" or event == "AUCTION_HOUSE_CLOSED" then ahOpen = event == "AUCTION_HOUSE_SHOW" return end
    if event == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" then
        local results = C_AuctionHouse.GetBrowseResults()
        SaveBrowse(results)
        if scanner then scan.count = #(results or {}) DrawScan() end
        return
    end
    if event == "AUCTION_HOUSE_BROWSE_RESULTS_ADDED" then
        SaveBrowse(prefix)
        if scanner then scan.count = scan.count + #(prefix or {}) DrawScan() end
        return
    end
    if event == "BAG_UPDATE_DELAYED" then
        DrawShop()
        if not GetCurrentKeyBoardFocus() then Refresh() end
        return
    end
    if event == "GET_ITEM_INFO_RECEIVED" then DrawShop() else Scan() end
    -- don't redraw while something is being typed
    if not GetCurrentKeyBoardFocus() then Refresh() end
end)
