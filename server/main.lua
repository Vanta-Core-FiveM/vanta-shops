-- vanta-shops server. The shops are vanta-inventory shops registered here from server/config.lua, so prices
-- and stock never come from a client. A client only asks to open a shop by name; the server checks the
-- distance, job, gang and item. Every purchase goes through vanta-inventory's ItemBought hook, where the
-- server checks the shop again plus the product's job, grade, gang and licence, and the stock.

Core = exports['vanta-core']:GetCoreObject()
AddEventHandler('Vanta:Server:UpdateObject', function() Core = exports['vanta-core']:GetCoreObject() end)

local Shops = {}
VantaShops = Shops -- for the tests

local Catalog = {}   -- [shop name] = { products = { { name, price, amount, info, stock, required... } } }
local lastOpen = {}  -- [src] = ms, a small rate limit
local hooks = {}
local saveQueued = false

local function now() return GetGameTimer() end
local function inv() return exports['vanta-inventory'] end

local function notify(src, key, kind, subs)
    Core.Functions.Notify(src, Lang:t(key, subs), kind or 'error')
end

local function copy(t)
    if type(t) ~= 'table' then return t end
    local c = {}
    for k, v in pairs(t) do c[k] = copy(v) end
    return c
end

-- ── Requirements ───────────────────────────────────────────────────────────

--- Does `have` (a job or gang: { name, grade = { level } }) meet `need`?
--- need: 'name', { 'a', 'b' } (any of them) or { name = minGrade }.
function Shops.Meets(have, need)
    if need == nil then return true end
    if type(have) ~= 'table' or type(have.name) ~= 'string' then return false end
    local level = have.grade and tonumber(have.grade.level) or 0
    if type(need) == 'string' then return have.name == need end
    if type(need) ~= 'table' then return false end
    for k, v in pairs(need) do
        if type(k) == 'number' and v == have.name then return true end
        if type(k) == 'string' and k == have.name and level >= (tonumber(v) or 0) then return true end
    end
    return false
end

--- Does the character hold the licence(s)? need: 'weapon' or { 'weapon', 'driver' } (any of them).
function Shops.HasLicence(Player, need)
    if need == nil then return true end
    local licences = Player.PlayerData.metadata and Player.PlayerData.metadata.licences or {}
    if type(need) == 'string' then return licences[need] == true end
    for _, l in ipairs(need) do if licences[l] == true then return true end end
    return false
end

local function hasItem(src, item)
    if not item then return true end
    if GetResourceState('vanta-inventory') ~= 'started' then return false end
    local ok, has = pcall(function() return inv():HasItem(src, item, 1) end)
    return ok and has == true
end

--- Can src use this shop right now (exists, close enough, job/gang/item)? Returns true, or false and a text key.
function Shops.CanUseShop(src, name)
    local loc = type(name) == 'string' and Config.Locations[name]
    if not loc or not Catalog[name] then return false end
    local Player = Core.Functions.GetPlayer(src)
    if not Player then return false end
    local ped = GetPlayerPed(src)
    if not ped or ped == 0 then return false end
    local c = loc.coords
    if #(GetEntityCoords(ped) - vector3(c.x, c.y, c.z)) > Config.OpenDistance then return false, 'error.too_far' end
    local job = Player.PlayerData.job
    if loc.requiredJob then
        if not Shops.Meets(job, loc.requiredJob) then return false, 'error.not_allowed' end
        if Config.JobShopsNeedDuty and not job.onduty then return false, 'error.off_duty' end
    end
    if loc.requiredGang and not Shops.Meets(Player.PlayerData.gang, loc.requiredGang) then return false, 'error.not_allowed' end
    if loc.requiredItem and not hasItem(src, loc.requiredItem) then return false, 'error.not_allowed' end
    return true, nil, Player
end

--- Can this player buy this product? Returns true, or false and a text key (and its substitutions).
function Shops.CanBuyProduct(Player, product)
    local job = Player.PlayerData.job
    if product.requiredJob and not Shops.Meets(job, product.requiredJob) then return false, 'error.product_job' end
    if product.requiredGrade and (not job or not job.grade or (tonumber(job.grade.level) or 0) < product.requiredGrade) then
        return false, 'error.product_job'
    end
    if product.requiredGang and not Shops.Meets(Player.PlayerData.gang, product.requiredGang) then return false, 'error.product_job' end
    if product.requiredLicense and not Shops.HasLicence(Player, product.requiredLicense) then
        local need = type(product.requiredLicense) == 'table' and product.requiredLicense[1] or product.requiredLicense
        return false, 'error.missing_license', { value = need }
    end
    return true
end

-- ── Stock ──────────────────────────────────────────────────────────────────

local function saveStock()
    local out = {}
    for name, shop in pairs(Catalog) do
        if Config.Locations[name].useStock then
            out[name] = {}
            for _, p in ipairs(shop.products) do out[name][p.name] = p.stock end
        end
    end
    SaveResourceFile(GetCurrentResourceName(), Config.StockFile, json.encode(out), -1)
end

-- Many purchases in a row write the file once.
local function queueSave()
    if saveQueued then return end
    saveQueued = true
    SetTimeout(5000, function()
        saveQueued = false
        saveStock()
    end)
end

local function loadStock()
    local raw = LoadResourceFile(GetCurrentResourceName(), Config.StockFile)
    local ok, data = pcall(json.decode, raw or '')
    return ok and type(data) == 'table' and data or {}
end

-- ── Registering with vanta-inventory ───────────────────────────────────────

--- Builds the catalog from config: one copy of the products per shop (the config shares product lists
--- between shops, so stock must not be shared), dropping items Vanta Core doesn't know.
function Shops.Build()
    local saved = loadStock()
    Catalog = {}
    for name, loc in pairs(Config.Locations) do
        local products = {}
        for _, p in ipairs(loc.products or {}) do
            local price, amount = math.tointeger(tonumber(p.price)), math.tointeger(tonumber(p.amount))
            if Core.Shared.Items[p.name] and price and price >= 0 and amount and amount > 0 then
                local product = copy(p)
                product.price, product.amount = price, amount
                product.stock = amount
                if loc.useStock and saved[name] and tonumber(saved[name][p.name]) then
                    product.stock = math.max(0, math.min(amount, math.floor(tonumber(saved[name][p.name]))))
                end
                products[#products + 1] = product
            else
                print(('^3[vanta-shops] %s: skipped %s (unknown item or bad price/amount)^0'):format(name, tostring(p.name)))
            end
        end
        Catalog[name] = { products = products }
    end
end

--- (Re)registers one shop with vanta-inventory, with the current stock.
function Shops.Register(name)
    local loc, shop = Config.Locations[name], Catalog[name]
    if not loc or not shop then return end
    local items = {}
    for i, p in ipairs(shop.products) do
        items[i] = { name = p.name, price = p.price, amount = loc.useStock and p.stock or p.amount, info = copy(p.info) or {} }
    end
    pcall(function()
        inv():CreateShop({ name = name, label = loc.label, type = loc.type, coords = loc.coords, items = items })
    end)
end

-- vanta-inventory calls hooks as fn(shopType, data); take whichever argument is the table.
local function hookData(a, b) if type(b) == 'table' then return b end return type(a) == 'table' and a or nil end

--- The shop and product a purchase is for, if it's one of ours.
local function purchase(data)
    if type(data) ~= 'table' or type(data.shop) ~= 'table' or type(data.item) ~= 'table' then return end
    local name = data.shop.name
    local shop = Catalog[name]
    if not shop then return end
    local product = shop.products[tonumber(data.item.slot)]
    return name, shop, product
end

--- Before vanta-inventory takes the money: may this player buy this, here, now?
function Shops.BeforeBuy(a, b)
    local data = hookData(a, b)
    local name, _, product = purchase(data)
    if not name then return end -- not one of our shops
    local src = tonumber(data.toId)
    local amount = math.tointeger(tonumber(data.amount))
    if not src or not product or not amount or amount < 1 then return false end
    if product.name ~= data.item.name or tonumber(data.item.price) ~= product.price then return false end
    local ok, why, Player = Shops.CanUseShop(src, name)
    if not ok then
        if why then notify(src, why) end
        return false
    end
    local can, reason, subs = Shops.CanBuyProduct(Player, product)
    if not can then
        notify(src, reason, 'error', subs)
        return false
    end
    if Config.Locations[name].useStock and product.stock < amount then
        notify(src, 'error.out_of_stock')
        return false
    end
end

--- After the sale: take it off the stock (or refill a shop that doesn't use stock).
function Shops.AfterBuy(a, b)
    local data = hookData(a, b)
    local name, _, product = purchase(data)
    if not name or not product then return end
    if Config.Locations[name].useStock then
        product.stock = math.max(0, product.stock - (math.tointeger(tonumber(data.amount)) or 0))
        queueSave()
    end
    Shops.Register(name) -- keeps vanta-inventory's copy equal to ours
end

function Shops.Setup()
    Shops.Build()
    for name in pairs(Config.Locations) do Shops.Register(name) end
    pcall(function()
        hooks.before = inv():AddHook('ItemBought', Shops.BeforeBuy)
        hooks.after = inv():AddListener('ItemBought', Shops.AfterBuy)
    end)
end

CreateThread(function()
    while GetResourceState('vanta-inventory') ~= 'started' do Wait(500) end
    Shops.Setup()
end)

-- vanta-inventory forgets shops and hooks when it restarts
AddEventHandler('onResourceStart', function(resource)
    if resource == 'vanta-inventory' then SetTimeout(1000, Shops.Setup) end
end)

AddEventHandler('onResourceStop', function(resource)
    if resource ~= GetCurrentResourceName() then return end
    saveStock()
    if GetResourceState('vanta-inventory') ~= 'started' then return end
    pcall(function()
        if hooks.before then inv():RemoveHook('ItemBought', hooks.before) end
        if hooks.after then inv():RemoveListener('ItemBought', hooks.after) end
    end)
end)

-- ── Opening ────────────────────────────────────────────────────────────────

function Shops.Open(src, name)
    if lastOpen[src] and now() - lastOpen[src] < 1000 then return false end
    lastOpen[src] = now()
    local ok, why = Shops.CanUseShop(src, name)
    if not ok then
        if why then notify(src, why) end
        return false
    end
    inv():OpenShop(src, name)
    return true
end

RegisterNetEvent('vanta-shops:server:Open', function(name)
    Shops.Open(source, name)
end)

-- qb-shops's target option sent { shop = name }; same checks.
RegisterNetEvent('qb-shops:server:openShop', function(data)
    Shops.Open(source, type(data) == 'table' and data.shop or nil)
end)

-- ── Restocking ─────────────────────────────────────────────────────────────

--- Adds Config.Restock to every product of a shop that uses stock, up to its full amount.
function Shops.Restock(name)
    local loc, shop = Config.Locations[name], Catalog[name]
    if not loc or not shop or not loc.useStock then return false end
    for _, p in ipairs(shop.products) do
        p.stock = math.min(p.amount, p.stock + math.random(Config.Restock.min, Config.Restock.max))
    end
    Shops.Register(name)
    queueSave()
    return true
end

-- vanta-truckerjob fires this on the SERVER when a store is delivered to. It is deliberately not a net event
-- (no RegisterNetEvent), so clients can't send it; qb-shops's version paid any client $500 per call.
AddEventHandler('qb-shops:server:RestockShopItems', function(name)
    Shops.Restock(name)
end)

-- ── For the client: places only (no prices, no stock) ──────────────────────

local PUBLIC = { 'label', 'coords', 'ped', 'scenario', 'radius', 'targetIcon', 'targetLabel', 'showblip', 'blipsprite',
    'blipscale', 'blipcolor', 'requiredJob', 'requiredGang' }

function Shops.Public()
    local list = {}
    for name, loc in pairs(Config.Locations) do
        local p = { name = name }
        for _, k in ipairs(PUBLIC) do p[k] = loc[k] end
        list[#list + 1] = p
    end
    table.sort(list, function(x, y) return x.name < y.name end)
    return list
end

Core.Functions.CreateCallback('vanta-shops:server:Locations', function(_, cb) cb(Shops.Public()) end)

AddEventHandler('playerDropped', function()
    lastOpen[source] = nil
end)
