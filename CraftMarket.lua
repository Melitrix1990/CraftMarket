-- CraftMarket 0.10.2: landing page, crafter pricing and a preview of the buyer view.
local window, me, filter, nearest = nil, nil, "", false
local CreateWindow, UpdateMinimap, FindCrafters
local view, selected, Refresh = "home", {}, nil

local function Money(c)
    if not c then return "|cff808080not offered|r" end
    local function coin(n, name) return n .. "|TInterface\\MoneyFrame\\UI-" .. name .. "Icon:0|t " end
    return coin(math.floor(c / 10000), "Gold") .. coin(math.floor(c / 100) % 100, "Silver") .. coin(c % 100, "Copper")
end

local function Wanted(r)
    if CraftMarketDB.showAll then return true end
    if r.prof == "Enchanting" or r.name:find("^Transmute") then return true end
    if not r.item then return false end
    local _, _, quality, _, minLevel, _, _, _, _, _, _, classID, _, bind = C_Item.GetItemInfo(r.item)
    if not quality then C_Item.RequestLoadItemDataByID(r.item) return false end
    return (quality == 3 or quality == 4) and bind == 2 and (classID == 2 or classID == 4) and minLevel >= 55
end

local function Recipes()
    local list = {}
    for id, r in pairs(me.recipes) do
        if Wanted(r) then list[#list + 1] = { id = id, name = r.name } end
    end
    table.sort(list, function(a, b) return a.name < b.name end)
    return list
end


local function ItemLook(id, fallbackName, fallbackIcon)
    if not id then return "|cff71d5ff" .. fallbackName .. "|r", fallbackIcon or 134400 end
    local name, _, q = C_Item.GetItemInfo(id)
    if not name then C_Item.RequestLoadItemDataByID(id) end
    local color = q and ITEM_QUALITY_COLORS[q].hex or "|cffffffff"
    return color .. (name or fallbackName or "Loading...") .. "|r", C_Item.GetItemIconByID(id) or fallbackIcon or 134400
end

local function Text(parent, x, y, str, font, width)
    local t = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
    t:SetPoint("TOPLEFT", x, y)
    t:SetJustifyH("LEFT")
    if width then t:SetWidth(width) t:SetWordWrap(false) end
    t:SetText(str or "")
    return t
end

local function Tip(owner, item, spell)
    if not item and not spell then return end
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    if item then GameTooltip:SetItemByID(item) else GameTooltip:SetSpellByID(spell) end
    GameTooltip:Show()
end

local function Panel(parent, x, y, w, h, kind)
    local p = CreateFrame(kind or "Frame", nil, parent, "BackdropTemplate")
    p:SetPoint("TOPLEFT", x, y)
    p:SetSize(w, h)
    p:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
    p:SetBackdropColor(0.07, 0.06, 0.09, 0.96)
    p:SetBackdropBorderColor(0.75, 0.6, 0.25)
    return p
end

local function Icon(parent, x, y, size)
    local t = parent:CreateTexture(nil, "ARTWORK")
    t:SetPoint("TOPLEFT", x, y)
    t:SetSize(size, size)
    return t
end

local function Button(parent, label, x, y, w, onClick)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetPoint("TOPLEFT", x, y)
    b:SetSize(w, 22)
    b:SetText(label)
    b:SetScript("OnClick", onClick)
    return b
end

local function Box(parent, x, y, w, letters)
    local b = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
    b:SetPoint("TOPLEFT", x, y)
    b:SetSize(w, 18)
    b:SetAutoFocus(false)
    b:SetMaxLetters(letters)
    b:SetScript("OnEnterPressed", b.ClearFocus)
    return b
end

local function MoneyInput(parent, x, y, onChange)
    local m = CreateFrame("Frame", nil, parent)
    m:SetPoint("TOPLEFT", x, y)
    m:SetSize(150, 18)
    local boxes = { Box(m, 0, 0, 40, 6), Box(m, 62, 0, 22, 2), Box(m, 108, 0, 22, 2) }
    local coins = { "Gold", "Silver", "Copper" }
    for i, b in ipairs(boxes) do
        Text(m, ({ 42, 86, 132 })[i], -3, "|TInterface\\MoneyFrame\\UI-" .. coins[i] .. "Icon:12|t")
        b:SetNumeric(true)
        b:SetScript("OnTextChanged", function(_, userInput)
            if not userInput then return end
            local g, s, c = boxes[1]:GetText(), boxes[2]:GetText(), boxes[3]:GetText()
            if g .. s .. c == "" then onChange(nil)
            else onChange((tonumber(g) or 0) * 10000 + (tonumber(s) or 0) * 100 + (tonumber(c) or 0)) end
        end)
    end
    function m:Set(v)
        local parts = v and { math.floor(v / 10000), math.floor(v / 100) % 100, v % 100 }
        for i, b in ipairs(boxes) do
            b:SetText(parts and tostring(parts[i]) or "")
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

local PREFIX, CHANNEL = "CraftMkt", "CraftMarketNet"
local found, queue, asked, token = {}, {}, {}, tostring(math.random(100000, 999999))
local profFilter, slotFilter
local guildOnly = false

-- cheapest auction price for one item: Auctionator if installed, else what you last saw at the auction house
local function AHPrice(item)
    local api = Auctionator and Auctionator.API and Auctionator.API.v1
    if api then
        local ok, price = pcall(api.GetAuctionPriceByItemID, "CraftMarket", item)
        if ok and price then return price, "Auctionator" end
    end
    local seen = CraftMarketDB.ah[item]
    if seen then return seen.price, "seen " .. date("%d %b %H:%M", seen.time) end
end

local function SaveBrowse(results)
    for _, r in ipairs(results or {}) do
        local item = r.itemKey and r.itemKey.itemID
        local old = item and CraftMarketDB.ah[item]
        if item and r.minPrice and r.minPrice > 0 and (r.totalQuantity or 0) > 0
            and not (old and time() - old.time < 600 and old.price < r.minPrice) then
            CraftMarketDB.ah[item] = { price = r.minPrice, time = time() }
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

local mapProf, mapFavs, favOnly, mapButton = nil, false, false, nil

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
    local function add(who, prof, map, x, y)
        if not (map and x and y) then return end
        local c = people[who] or { who = who, profs = {}, map = map, x = x, y = y }
        c.profs[prof] = true
        people[who] = c
    end
    for _, l in pairs(found) do add(l.who, l.r.prof, l.map, l.x, l.y) end
    -- your own pin, so you can see what others would see
    if me and me.available ~= false and me.shareSpot ~= false then
        local map = C_Map.GetBestMapForUnit("player")
        local pos = map and C_Map.GetPlayerMapPosition(map, "player")
        if pos then
            for _, r in pairs(me.recipes) do add("You", r.prof, map, pos.x, pos.y) end
        end
    end
    return people
end

local UpdatePins
local function MapMenu()
    MenuUtil.CreateContextMenu(mapButton, function(_, root)
        root:CreateButton("All professions", function() mapProf = nil UpdatePins() end)
        local seen = {}
        for _, c in pairs(Crafters()) do
            for prof in pairs(c.profs) do seen[prof] = true end
        end
        for prof in pairs(seen) do
            root:CreateButton(prof, function() mapProf = prof UpdatePins() end)
        end
        root:CreateButton(mapFavs and "Show everyone" or "Favourites only", function() mapFavs = not mapFavs UpdatePins() end)
        root:CreateButton("Find crafters again", function() FindCrafters() end)
    end)
end

function UpdatePins()
    for _, p in ipairs(pins) do p:Hide() end
    if not CraftMarketDB or not WorldMapFrame or not WorldMapFrame:IsShown() then return end
    local enabled = CraftMarketDB.mapPins ~= false
    if not mapButton then
        mapButton = CreateFrame("Button", nil, WorldMapFrame.ScrollContainer, "UIPanelButtonTemplate")
        mapButton:SetSize(210, 22)
        mapButton:SetPoint("BOTTOMLEFT", 8, 8)
        mapButton:SetFrameLevel(3000)
        mapButton:SetScript("OnClick", MapMenu)
    end
    mapButton:SetShown(enabled)
    if not enabled then return end
    mapButton:SetText((mapFavs and "Favourite " or "Crafters: ") .. (mapProf or "all professions"))
    local canvas, map = WorldMapFrame:GetCanvas(), WorldMapFrame:GetMapID()
    local groups = {}
    for who, c in pairs(Crafters()) do
        if (not mapProf or c.profs[mapProf]) and (not mapFavs or CraftMarketDB.favs[who]) then
            local x, y = Project(c.map, c.x, c.y, map)
            if x then
                local cell = math.floor(x * 50) .. ":" .. math.floor(y * 50)
                local g = groups[cell] or { x = x, y = y, lines = {} }
                local profs = {}
                for prof in pairs(c.profs) do profs[#profs + 1] = prof end
                g.lines[#g.lines + 1] = who .. " - " .. table.concat(profs, ", ")
                groups[cell] = g
            end
        end
    end
    local n = 0
    for _, g in pairs(groups) do
        n = n + 1
        local p = pins[n]
        if not p then
            p = CreateFrame("Frame", nil, canvas)
            p:SetSize(20, 20)
            p:SetFrameLevel(2500)
            p:EnableMouse(true)
            local t = p:CreateTexture(nil, "OVERLAY")
            t:SetAllPoints()
            t:SetTexture("Interface\\Icons\\Trade_BlackSmithing")
            p.count = p:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
            p.count:SetPoint("BOTTOMRIGHT", 3, -3)
            p:SetScript("OnEnter", function(self)
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:AddLine("CraftMarket crafters")
                for i = 1, math.min(#self.lines, 15) do GameTooltip:AddLine(self.lines[i], 1, 1, 1) end
                if #self.lines > 15 then GameTooltip:AddLine("and " .. (#self.lines - 15) .. " more") end
                GameTooltip:Show()
            end)
            p:SetScript("OnLeave", function() GameTooltip:Hide() end)
            pins[n] = p
        end
        local scale = 1 / canvas:GetScale()
        p.lines = g.lines
        p.count:SetText(#g.lines > 1 and #g.lines or "")
        p:SetScale(scale)
        p:ClearAllPoints()
        p:SetPoint("CENTER", canvas, "TOPLEFT", g.x * canvas:GetWidth() / scale, -g.y * canvas:GetHeight() / scale)
        p:Show()
    end
end

local function Where()
    if me.shareSpot == false then return 0, 0, 0 end
    local map = C_Map.GetBestMapForUnit("player")
    local pos = map and C_Map.GetPlayerMapPosition(map, "player")
    if not pos then return 0, 0, 0 end
    return map, string.format("%.3f", pos.x), string.format("%.3f", pos.y)
end

local function ScanAH()
    if not ahOpen then print("CraftMarket: open the auction house first.") return end
    if scanner then print("CraftMarket: already scanning.") return end
    C_AuctionHouse.SendBrowseQuery({ searchString = "", sorts = {}, filters = {}, itemClassFilters = {} })
    print("CraftMarket: scanning. Keep the auction house open.")
    local waited = 0
    scanner = C_Timer.NewTicker(1, function(self)
        waited = waited + 1
        if not ahOpen or waited > 600 then
            print("CraftMarket: scan stopped early.")
        elseif waited > 2 and C_AuctionHouse.HasFullBrowseResults() then
            print("CraftMarket: scan finished.")
        else
            if waited > 2 and C_AuctionHouse.IsThrottledMessageSystemReady() then C_AuctionHouse.RequestMoreBrowseResults() end
            return
        end
        self:Cancel()
        scanner = nil
    end)
end

local function Send(msg, kind, target) C_ChatInfo.SendAddonMessage(PREFIX, msg, kind, target) end

function FindCrafters()
    wipe(found)
    UpdatePins()
    local id = GetChannelName(CHANNEL)
    if id and id > 0 then Send("Q~" .. token, "CHANNEL", id) end
    if IsInGuild() then Send("Q~" .. token, "GUILD") end
    print("CraftMarket: asking for available crafters...")
end

local function Answer(to)
    if me.available == false or (asked[to] and GetTime() - asked[to] < 15) then return end
    asked[to] = GetTime()
    for id, f in pairs(me.fees) do
        local r = me.recipes[id]
        if r and (f.own or WithMats(r, f, me.markup or 0)) then
            queue[#queue + 1] = { to, table.concat({ "L", id, r.name, r.prof, GetZoneText(), r.item or 0, r.icon or 0,
                f.own or -1, f.incl or -1, f.mode == "item" and 1 or 0, me.markup or 0, GetGuildInfo("player") or "", Where() }, "~") }
            local mats = {}
            for _, m in ipairs(r.mats or {}) do
                mats[#mats + 1] = m.item .. ":" .. m.qty .. ":" .. (f.mats and f.mats[m.item] or -1)
            end
            queue[#queue + 1] = { to, "M~" .. id .. "~" .. table.concat(mats, ",") }
        end
    end
end

local function Receive(msg, sender)
    local part = { strsplit("~", (msg:gsub("|", ""))) }
    if part[1] == "Q" then
        if part[2] ~= token then Answer(sender) end
        return
    end
    local key = sender .. "#" .. (part[2] or "")
    local function money(v) v = tonumber(v) return v and v >= 0 and v or nil end
    if part[1] == "L" and #part >= 11 then
        local item = tonumber(part[6])
        found[key] = { who = sender, guild = part[12], map = tonumber(part[13]), x = tonumber(part[14]), y = tonumber(part[15]), zone = part[5], markup = tonumber(part[11]) or 0,
            r = { name = part[3], prof = part[4], item = item ~= 0 and item or nil, icon = tonumber(part[7]), mats = {} },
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

local function Listings()
    local all, out, zone = {}, {}, GetZoneText()
    for id, f in pairs(me.fees) do
        local r = me.recipes[id]
        if r and Wanted(r) then
            all[#all + 1] = { key = "me#" .. id, who = me.available ~= false and "You (available)" or "You (hidden)", zone = zone, r = r, f = f, markup = me.markup or 0 }
        end
    end
    for key, l in pairs(found) do
        l.key = key
        all[#all + 1] = l
    end
    for _, l in ipairs(all) do
        local name = ItemLook(l.r.item, l.r.name, l.r.icon)
        local mine = GetGuildInfo("player")
        if (not favOnly or CraftMarketDB.favs[l.who]) and (not guildOnly or (mine and l.guild == mine)) and (l.f.own or WithMats(l.r, l.f, l.markup)) and name:lower():find(filter, 1, true)
            and (not profFilter or l.r.prof == profFilter) and (not slotFilter or Category(l.r) == slotFilter) then
            out[#out + 1] = l
        end
    end
    table.sort(out, function(a, b)
        if nearest and (a.zone == zone) ~= (b.zone == zone) then return a.zone == zone end
        local fa, fb = CraftMarketDB.favs[a.who], CraftMarketDB.favs[b.who]
        if fa ~= fb then return fa == true end
        local x, y = a.f.own or math.huge, b.f.own or math.huge
        if x ~= y then return x < y end
        return a.key < b.key
    end)
    return out, all
end

local function List(page)
    local scroll = CreateFrame("ScrollFrame", nil, page, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 14, -96)
    scroll:SetPoint("BOTTOMRIGHT", page, "BOTTOMLEFT", 292, 34)
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(276, 1)
    scroll:SetScrollChild(content)
    content.cards = {}
    return content
end

local function Fill(content, list, key)
    for i, e in ipairs(list) do
        local card = content.cards[i]
        if not card then
            card = Panel(content, 0, -(i - 1) * 46, 276, 44, "Button")
            card.icon = Icon(card, 7, -7, 30)
            card.title = Text(card, 44, -8, "", "GameFontNormalSmall", 224)
            card.sub = Text(card, 44, -25, "", nil, 224)
            card:SetScript("OnClick", function(self)
                local focus = GetCurrentKeyBoardFocus()
                if focus then focus:ClearFocus() end
                selected[view] = self.key
                Refresh()
            end)
            card:SetScript("OnEnter", function(self) Tip(self, self.item, self.spell) end)
            card:SetScript("OnLeave", function() GameTooltip:Hide() end)
            content.cards[i] = card
        end
        card.key, card.item, card.spell = e.key, e.item, e.spell
        card.title:SetText(e.title)
        card.icon:SetTexture(e.icon)
        card.sub:SetText(e.sub)
        if e.key == selected[key] then card:SetBackdropColor(0.28, 0.2, 0.06, 1)
        else card:SetBackdropColor(0.07, 0.06, 0.09, 0.96) end
        card:Show()
    end
    for i = #list + 1, #content.cards do content.cards[i]:Hide() end
    content:SetHeight(math.max(#list * 46, 1))
end

local function Detail(page, editable)
    local d = Panel(page, 318, -62, 388, 384)
    d.icon = Icon(d, 12, -12, 40)
    d.title = Text(d, 60, -15, "", "GameFontNormal", 315)
    d.sub = Text(d, 60, -35, "", nil, 315)
    d.ownLabel = Text(d, 12, -64, "You supply mats - fee:")
    d.inclLabel = Text(d, 12, -90, "Crafter supplies mats:")
    d.header = Text(d, 12, -120, "Required materials", "GameFontNormalSmall")
    d.total = Text(d, 12, -352, "", "GameFontNormalSmall", 365)
    d.ah = Text(d, 12, -332, "", nil, 365)
    d.rows = {}
    local hover = CreateFrame("Frame", nil, d)
    hover:SetPoint("TOPLEFT", 12, -12)
    hover:SetSize(360, 40)
    hover:EnableMouse(true)
    hover:SetScript("OnEnter", function(self) Tip(self, d.item, d.spell) end)
    hover:SetScript("OnLeave", function() GameTooltip:Hide() end)
    if editable then d.suggest = Text(d, 12, -367, "", nil, 365) end
    return d
end

local function MatRow(d, i)
    local row = d.rows[i]
    if row then return row end
    row = CreateFrame("Frame", nil, d)
    row:SetPoint("TOPLEFT", 12, -136 - (i - 1) * 23)
    row:SetSize(365, 22)
    row.icon = Icon(row, 0, -2, 18)
    row.name = Text(row, 24, -5, "", nil, 160)
    row.price = Text(row, 195, -5, "", nil, 170)
    row:EnableMouse(true)
    row:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        local price, source = AHPrice(self.item)
        GameTooltip:AddLine("Auction price each")
        GameTooltip:AddLine(price and (Money(price) .. "(" .. source .. ")") or "Unknown - search it at the auction house", 1, 1, 1)
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    if d.save then
        row.input = MoneyInput(row, 200, -2, function(v) d.save(row.item, v) end)
    end
    d.rows[i] = row
    return row
end

local function DrawMats(d, r, f, editing, showPrices)
    local mats = r.mats or {}
    for i = 1, math.max(#mats, #d.rows) do
        local m = mats[i]
        if m then
            local row = MatRow(d, i)
            row.item = m.item
            local name, icon = ItemLook(m.item)
            row.icon:SetTexture(icon)
            row.name:SetText(m.qty .. " x " .. name)
            local price = f.mats and f.mats[m.item]
            local each = AHPrice(m.item)
            if editing then row.price:SetText("")
            elseif showPrices then row.price:SetText(Money(price))
            else row.price:SetText(each and "AH: " .. Money(each * m.qty) or "AH: unknown") end
            if row.input then
                row.input:SetShown(editing)
                row.input:Set(price)
            end
            row:Show()
        else
            d.rows[i]:Hide()
        end
    end
    local sum, known = 0, 0
    for _, m in ipairs(mats) do
        local each = AHPrice(m.item)
        if each then sum, known = sum + each * m.qty, known + 1 end
    end
    d.ah:SetText(known > 0 and "Auction value: " .. Money(sum) .. "(" .. known .. " of " .. #mats .. " priced)" or "")
    d.header:SetText(#mats > 0 and "Required materials" .. (editing and " (your price for the full amount)" or "")
        or "No materials read yet - open the profession window.")
end

local function TotalLine(r, f, markup)
    local total, sum = WithMats(r, f, markup)
    if f.mode ~= "item" then return "Single price set by the crafter" end
    if not total then return "Price every material to offer this" end
    return Money(sum) .. "mats + " .. markup .. "% = " .. Money(total)
end

-- suggest just under the cheapest auction listing; your-mats fee is what's left after materials
local function Suggestion(r)
    if not r.item then return "" end
    local price = AHPrice(r.item)
    if not price then return "No auction price for this item yet - search for it." end
    local mine = math.floor(price * 0.95 / 100) * 100
    local mats = 0
    for _, m in ipairs(r.mats or {}) do
        local each = AHPrice(m.item)
        if not each then mats = nil break end
        mats = mats + each * m.qty
    end
    if not mats or #(r.mats or {}) == 0 then return "Suggested with your mats: " .. Money(mine) end
    if mine <= mats then return "Item is listed below material value - no suggestion." end
    return "Suggest: my mats " .. Money(mine) .. "| their mats " .. Money(mine - mats)
end

local function DrawCrafter()
    local cards = {}
    for _, e in ipairs(Recipes()) do
        local r = me.recipes[e.id]
        local title, icon = ItemLook(r.item, r.name, r.icon)
        local f = me.fees[e.id]
        local listed = f and (f.own or WithMats(r, f, me.markup or 0))
        cards[#cards + 1] = { key = e.id, title = title, icon = icon, item = r.item, spell = e.id,
            sub = listed and "|cff40ff40Priced|r" or "|cff808080Not priced|r" }
    end
    if not me.recipes[selected.crafter] then selected.crafter = cards[1] and cards[1].key end
    Fill(window.crafter.list, cards, "crafter")
    window.empty:SetShown(#cards == 0)
    local d, id = window.crafter.detail, selected.crafter
    d:SetShown(id ~= nil)
    if not id then return end
    local r, f = me.recipes[id], me.fees[id] or {}
    local title, icon = ItemLook(r.item, r.name, r.icon)
    d.title:SetText(title)
    d.icon:SetTexture(icon)
    d.sub:SetText(r.prof)
    d.item, d.spell = r.item, id
    d.suggest:SetText(Suggestion(r))
    d.own:Set(f.own)
    local item = f.mode == "item"
    d.mode:SetText(item and "Itemised" or "One price")
    d.one:SetShown(not item)
    d.one:Set(f.incl)
    d.markLabel:SetShown(item)
    d.markup:SetShown(item)
    d.markup:SetText(tostring(me.markup or 0))
    d.markup:SetCursorPosition(0)
    DrawMats(d, r, f, item, false)
    d.total:SetText(TotalLine(r, f, me.markup or 0))
end

local function DrawBuyer()
    local list, cards, chosen = Listings(), {}, nil
    for _, l in ipairs(list) do
        if l.key == selected.buyer then chosen = l end
    end
    chosen = chosen or list[1]
    selected.buyer = chosen and chosen.key
    for _, l in ipairs(list) do
        local title, icon = ItemLook(l.r.item, l.r.name, l.r.icon)
        cards[#cards + 1] = { key = l.key, title = title, icon = icon, item = l.r.item, spell = tonumber(l.key:match("#(%d+)$")), sub = (CraftMarketDB.favs[l.who] and "|cffffd100Favourite|r " or "") .. l.who .. " - " .. l.zone }
    end
    Fill(window.buyer.list, cards, "buyer")
    local d = window.buyer.detail
    d:SetShown(chosen ~= nil)
    if not chosen then return end
    local r, f = chosen.r, chosen.f
    d.mats = r.mats
    d.item, d.spell = r.item, tonumber(chosen.key:match("#(%d+)$"))
    local title, icon = ItemLook(r.item, r.name, r.icon)
    d.title:SetText(title)
    d.icon:SetTexture(icon)
    d.sub:SetText(chosen.who .. " - " .. chosen.zone)
    d.ownValue:SetText(Money(f.own))
    d.inclValue:SetText(Money((WithMats(r, f, chosen.markup))))
    DrawMats(d, r, f, false, f.mode == "item")
    d.total:SetText(WithMats(r, f, chosen.markup) and TotalLine(r, f, chosen.markup) or "")
end

function Refresh()
    if not window or not window:IsShown() then return end
    for _, key in ipairs({ "home", "crafter", "buyer" }) do window[key]:SetShown(view == key) end
    if view == "crafter" then DrawCrafter() elseif view == "buyer" then DrawBuyer() end
end

local function Go(key)
    local focus = GetCurrentKeyBoardFocus()
    if focus then focus:ClearFocus() end
    view = key
    Refresh()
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

local shop

local function SearchAH(item)
    if not ahOpen then print("CraftMarket: open the auction house, then click the item again.") return end
    if scanner then print("CraftMarket: wait for the scan to finish.") return end
    local name = C_Item.GetItemInfo(item)
    if not name then C_Item.RequestLoadItemDataByID(item) print("CraftMarket: still loading, click again.") return end
    C_AuctionHouse.SendBrowseQuery({ searchString = name, sorts = {}, filters = {}, itemClassFilters = {} })
end

local function DrawShop()
    if not shop or not shop:IsShown() then return end
    local items = {}
    for item in pairs(me.shop) do items[#items + 1] = item end
    table.sort(items)
    for i, item in ipairs(items) do
        local row = shop.rows[i]
        if not row then
            row = CreateFrame("Button", nil, shop.content)
            row:SetSize(280, 24)
            row:SetPoint("TOPLEFT", 0, -(i - 1) * 24)
            row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
            row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
            row.tick = Icon(row, 0, -3, 18)
            row.icon = Icon(row, 22, -3, 18)
            row.label = Text(row, 46, -7, "", nil, 230)
            row:SetScript("OnClick", function(self, button)
                if button == "RightButton" then me.shop[self.item] = nil DrawShop() else SearchAH(self.item) end
            end)
            shop.rows[i] = row
        end
        local need, have = me.shop[item], C_Item.GetItemCount(item)
        local name, icon = ItemLook(item)
        row.item = item
        row.icon:SetTexture(icon)
        row.tick:SetTexture("Interface\\RaidFrame\\ReadyCheck-Ready")
        row.tick:SetShown(have >= need)
        row.label:SetText(math.min(have, need) .. "/" .. need .. "  " .. name)
        row:Show()
    end
    for i = #items + 1, #shop.rows do shop.rows[i]:Hide() end
    shop.content:SetHeight(math.max(#items * 24, 1))
    shop.empty:SetShown(#items == 0)
end

local function OpenShop()
    if not shop then
        shop = Panel(UIParent, 0, 0, 340, 380)
        shop:ClearAllPoints()
        shop:SetPoint("LEFT", 30, 0)
        shop:SetFrameStrata("DIALOG")
        shop:SetMovable(true)
        shop:EnableMouse(true)
        shop:RegisterForDrag("LeftButton")
        shop:SetScript("OnDragStart", shop.StartMoving)
        shop:SetScript("OnDragStop", shop.StopMovingOrSizing)
        Text(shop, 14, -12, "Shopping list", "GameFontNormalLarge")
        Text(shop, 14, -34, "Click: search auction house. Right-click: remove.")
        CreateFrame("Button", nil, shop, "UIPanelCloseButton"):SetPoint("TOPRIGHT", -4, -4)
        local scroll = CreateFrame("ScrollFrame", nil, shop, "UIPanelScrollFrameTemplate")
        scroll:SetPoint("TOPLEFT", 14, -54)
        scroll:SetPoint("BOTTOMRIGHT", -34, 40)
        shop.content = CreateFrame("Frame", nil, scroll)
        shop.content:SetSize(280, 1)
        scroll:SetScrollChild(shop.content)
        shop.rows = {}
        shop.empty = Text(shop, 14, -64, "Nothing on your list yet.")
        Button(shop, "Clear list", 14, -348, 100, function() wipe(me.shop) DrawShop() end)
    end
    shop:Show()
    DrawShop()
end

function CreateWindow()
    local f = Panel(UIParent, 0, 0, 720, 490)
    f:ClearAllPoints()
    f:SetPoint("CENTER")
    f:SetFrameStrata("HIGH")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    _G.CraftMarketFrame = f
    tinsert(UISpecialFrames, "CraftMarketFrame")
    Text(f, 16, -14, "|cffffd100Craft|r|cffa335eeMarket|r", "GameFontNormalLarge")
    CreateFrame("Button", nil, f, "UIPanelCloseButton"):SetPoint("TOPRIGHT", -4, -4)
    Button(f, "Home", 440, -10, 70, function() Go("home") end)
    Button(f, "Sell crafts", 514, -10, 80, function() Go("crafter") end)
    Button(f, "Find crafter", 598, -10, 86, function() Go("buyer") end)
    for _, key in ipairs({ "home", "crafter", "buyer" }) do
        f[key] = CreateFrame("Frame", nil, f)
        f[key]:SetAllPoints()
    end

    local h = f.home
    Text(h, 30, -70, "Skip the trade chat spam.", "GameFontNormalHuge")
    Text(h, 30, -100, "Clear prices. No paid rankings.", "GameFontHighlight")
    local function Tile(x, icon, title, line, key)
        local t = Panel(h, x, -140, 320, 250, "Button")
        Icon(t, 128, -30, 64):SetTexture(icon)
        for i, s in ipairs({ title, line }) do
            local label = Text(t, 10, -40 - i * 75, s, i == 1 and "GameFontNormalLarge" or "GameFontHighlight", 300)
            label:SetJustifyH("CENTER")
        end
        t:SetScript("OnClick", function() Go(key) end)
        t:SetScript("OnEnter", function() t:SetBackdropColor(0.22, 0.14, 0.3, 1) end)
        t:SetScript("OnLeave", function() t:SetBackdropColor(0.07, 0.06, 0.09, 0.96) end)
    end
    Tile(30, "Interface\\Icons\\INV_Misc_Note_01", "Find a crafter", "Compare prices and materials", "buyer")
    Tile(370, "Interface\\Icons\\Trade_BlackSmithing", "Sell your crafts", "Set your own fees", "crafter")
    Text(h, 30, -420, "Crafters: tick Available. Buyers: click Find crafters.")

    Button(f, "Scan AH", 346, -10, 86, ScanAH)
    local function Setting(x, label, key, apply)
        local b
        local function text() b:SetText(label .. (CraftMarketDB[key] ~= false and ": on" or ": off")) end
        b = Button(h, "", x, -445, 200, function()
            CraftMarketDB[key] = CraftMarketDB[key] == false
            text()
            apply()
        end)
        text()
    end
    Setting(30, "Crafters on world map", "mapPins", UpdatePins)
    Setting(240, "Minimap button", "minimap", UpdateMinimap)
    Button(h, "Shopping list", 450, -445, 200, OpenShop)

    local c = f.crafter
    Text(c, 16, -66, "Your recipes", "GameFontNormalLarge")
    c.list = List(c)
    f.empty = Text(c, 40, -200, "Open your profession window,\nor tick 'Show all recipes'.")
    local all = CreateFrame("CheckButton", nil, c, "UICheckButtonTemplate")
    all:SetPoint("BOTTOMLEFT", 10, 6)
    all:SetChecked(CraftMarketDB.showAll)
    all:SetScript("OnClick", function(self)
        CraftMarketDB.showAll = self:GetChecked() and true or false
        Refresh()
    end)
    Text(c, 44, -465, "Show all recipes (test mode)")
    local open = CreateFrame("CheckButton", nil, c, "UICheckButtonTemplate")
    open:SetPoint("TOPLEFT", 180, -60)
    open:SetChecked(me.available ~= false)
    open:SetScript("OnClick", function(self) me.available = self:GetChecked() and true or false end)
    Text(c, 212, -69, "Available")
    local spot = CreateFrame("CheckButton", nil, c, "UICheckButtonTemplate")
    spot:SetPoint("TOPLEFT", 180, -36)
    spot:SetChecked(me.shareSpot ~= false)
    spot:SetScript("OnClick", function(self) me.shareSpot = self:GetChecked() and true or false end)
    Text(c, 212, -45, "Share my map spot")
    local d = Detail(c, true)
    c.detail = d
    d.own = MoneyInput(d, 180, -62, function(v) Fee().own = v end)
    d.mode = Button(d, "", 140, -85, 84, function()
        local fee = Fee()
        fee.mode = fee.mode ~= "item" and "item" or nil
        Refresh()
    end)
    d.one = MoneyInput(d, 236, -88, function(v) Fee().incl = v end)
    d.markLabel = Text(d, 242, -90, "Markup %")
    d.markup = Box(d, 310, -87, 34, 3)
    d.markup:SetNumeric(true)
    d.markup:SetScript("OnTextChanged", function(self, userInput)
        if userInput then me.markup = tonumber(self:GetText()) or 0 UpdateTotal() end
    end)
    d.save = function(item, v)
        local fee = Fee()
        fee.mats = fee.mats or {}
        fee.mats[item] = v
        UpdateTotal()
    end

    local b = f.buyer
    Text(b, 16, -48, "Search", "GameFontNormalSmall")
    local search = Box(b, 22, -66, 160, 40)
    search:SetScript("OnTextChanged", function(self)
        filter = self:GetText():lower()
        Refresh()
    end)
    local sort
    sort = Button(b, "Sort: cheapest", 190, -64, 110, function()
        nearest = not nearest
        sort:SetText(nearest and "Sort: nearest" or "Sort: cheapest")
        Refresh()
    end)
    b.list = List(b)
    b.list:GetParent():SetPoint("TOPLEFT", 14, -122)
    local function Menu(x, all, values, set)
        local button
        button = Button(b, all, x, -92, 136, function()
            MenuUtil.CreateContextMenu(button, function(_, root)
                local function pick(label, value)
                    root:CreateButton(label, function()
                        set(value)
                        button:SetText(label)
                        Refresh()
                    end)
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
        end)
        return button
    end
    local slotButton
    Menu(16, "All professions", function(l) return l.r.prof end, function(v)
        profFilter, slotFilter = v, nil
        slotButton:SetText("All types")
    end)
    slotButton = Menu(160, "All types", function(l)
        if not profFilter or l.r.prof == profFilter then return Category(l.r) end
    end, function(v) slotFilter = v end)
    Button(b, "Find crafters", 190, -40, 110, FindCrafters)
    local fav
    fav = Button(b, "Favourites only: off", 318, -36, 160, function()
        favOnly = not favOnly
        fav:SetText(favOnly and "Favourites only: on" or "Favourites only: off")
        Refresh()
    end)
    local guild
    guild = Button(b, "Showing: everyone", 200, -10, 140, function()
        guildOnly = not guildOnly
        guild:SetText(guildOnly and "Showing: guild" or "Showing: everyone")
        Refresh()
    end)
    d = Detail(b, false)
    b.detail = d
    d.ownValue = Text(d, 180, -64)
    d.inclValue = Text(d, 180, -90)
    Button(d, "Add to shopping list", 130, -316, 150, function()
        local d = window.buyer.detail
        if not d.mats or #d.mats == 0 then print("CraftMarket: no materials known for this craft.") return end
        for _, m in ipairs(d.mats) do me.shop[m.item] = (me.shop[m.item] or 0) + m.qty end
        OpenShop()
    end)
    Button(d, "Favourite +/-", 12, -316, 110, function()
        local l = selected.buyer and found[selected.buyer]
        if not l then print("CraftMarket: that's your own listing.") return end
        CraftMarketDB.favs[l.who] = not CraftMarketDB.favs[l.who] or nil
        Refresh()
        UpdatePins()
    end)
    Button(d, "Whisper", 290, -316, 84, function()
        local who = selected.buyer and found[selected.buyer] and found[selected.buyer].who
        if not who then print("CraftMarket: that's your own listing.") return end
        if ChatFrameUtil and ChatFrameUtil.SendTell then ChatFrameUtil.SendTell(who)
        else ChatFrame_OpenChat("/w " .. who .. " ") end
    end)
    f:Hide()
    return f
end
local mini
local function Toggle()
    window = window or CreateWindow()
    window:SetShown(not window:IsShown())
    Refresh()
end

function UpdateMinimap()
    if not mini then
        mini = CreateFrame("Button", "CraftMarketMinimapButton", Minimap)
        mini:SetSize(31, 31)
        mini:SetFrameStrata("MEDIUM")
        mini:SetFrameLevel(8)
        local icon = mini:CreateTexture(nil, "BACKGROUND")
        icon:SetSize(20, 20)
        icon:SetPoint("CENTER")
        icon:SetTexture("Interface\\Icons\\Trade_BlackSmithing")
        local border = mini:CreateTexture(nil, "OVERLAY")
        border:SetSize(53, 53)
        border:SetPoint("TOPLEFT")
        border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
        local function Place()
            local a, radius = CraftMarketDB.angle or 3.9, Minimap:GetWidth() / 2 + 6
            mini:ClearAllPoints()
            mini:SetPoint("CENTER", Minimap, "CENTER", math.cos(a) * radius, math.sin(a) * radius)
        end
        mini:RegisterForDrag("LeftButton")
        mini:SetScript("OnDragStart", function(self)
            self:SetScript("OnUpdate", function()
                local x, y = GetCursorPosition()
                local cx, cy = Minimap:GetCenter()
                local scale = Minimap:GetEffectiveScale()
                CraftMarketDB.angle = math.atan2(y / scale - cy, x / scale - cx)
                Place()
            end)
        end)
        mini:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
        mini:SetScript("OnClick", Toggle)
        mini:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_LEFT")
            GameTooltip:AddLine("CraftMarket")
            GameTooltip:AddLine("Click to open, drag to move", 1, 1, 1)
            GameTooltip:Show()
        end)
        mini:SetScript("OnLeave", function() GameTooltip:Hide() end)
        Place()
    end
    mini:SetShown(CraftMarketDB.minimap ~= false)
end

SLASH_CRAFTMARKET1 = "/craftmarket"
SLASH_CRAFTMARKET2 = "/cm"
SlashCmdList["CRAFTMARKET"] = function(arg)
    if arg == "list" then OpenShop() return end
    if arg == "mats" then
        local total, with = 0, 0
        for _, r in pairs(me.recipes) do
            total = total + 1
            if r.mats and #r.mats > 0 then with = with + 1 end
        end
        print("CraftMarket: " .. with .. " of " .. total .. " recipes have materials.")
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
        if recipe and recipe.learned then
            local s = ui.GetRecipeSchematic(id, false)
            local mats = {}
            for _, slot in ipairs(s and s.reagentSlotSchematics or {}) do
                local first = slot.reagents and slot.reagents[1]
                if (slot.required or slot.reagentType == Enum.CraftingReagentType.Basic) and first and first.itemID and (slot.quantityRequired or 0) > 0 then
                    mats[#mats + 1] = { item = first.itemID, qty = slot.quantityRequired }
                end
            end
            me.recipes[id] = { name = recipe.name, prof = prof, item = s and s.outputItemID, icon = recipe.icon, mats = mats }
        end
    end
end

local events = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE", "GET_ITEM_INFO_RECEIVED", "CHAT_MSG_ADDON",
    "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", "AUCTION_HOUSE_BROWSE_RESULTS_ADDED", "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "BAG_UPDATE_DELAYED" }) do
    events:RegisterEvent(e)
end
events:SetScript("OnEvent", function(_, event, prefix, msg, _, sender)
    if event == "CHAT_MSG_ADDON" then
        if me and prefix == PREFIX then Receive(msg, sender) end
        return
    end
    if event == "PLAYER_LOGIN" then
        CraftMarketDB = CraftMarketDB or {}
        CraftMarketDB.chars = CraftMarketDB.chars or {}
        CraftMarketDB.ah = CraftMarketDB.ah or {}
        CraftMarketDB.favs = CraftMarketDB.favs or {}
        C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
        C_Timer.After(10, function() JoinTemporaryChannel(CHANNEL) end)
        -- send replies slowly so the game doesn't drop them
        C_Timer.NewTicker(1.1, function()
            local nextMsg = table.remove(queue, 1)
            if nextMsg then Send(nextMsg[2], "WHISPER", nextMsg[1]) end
        end)
        UpdateMinimap()
        if WorldMapFrame then
            WorldMapFrame:HookScript("OnShow", UpdatePins)
            hooksecurefunc(WorldMapFrame, "OnMapChanged", UpdatePins)
        end
        local key = UnitGUID("player")
        me = CraftMarketDB.chars[key] or { recipes = {}, fees = {} }
        CraftMarketDB.chars[key] = me
        me.shop = me.shop or {}
        local saved = 0
        for _, f in pairs(me.fees) do
            if f.own or f.incl or f.mats then saved = saved + 1 end
        end
        print("CraftMarket 0.10.2 loaded. Saved fees found: " .. saved .. ". Type /cm to open it.")
        return
    end
    if not me then return end
    if event == "AUCTION_HOUSE_SHOW" or event == "AUCTION_HOUSE_CLOSED" then ahOpen = event == "AUCTION_HOUSE_SHOW" return end
    if event == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" then SaveBrowse(C_AuctionHouse.GetBrowseResults()) return end
    if event == "AUCTION_HOUSE_BROWSE_RESULTS_ADDED" then SaveBrowse(prefix) return end
    if event == "BAG_UPDATE_DELAYED" then DrawShop() return end
    if event == "GET_ITEM_INFO_RECEIVED" then DrawShop() else Scan() end
    -- don't redraw while something is being typed
    if not GetCurrentKeyBoardFocus() then Refresh() end
end)
