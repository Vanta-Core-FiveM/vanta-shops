-- Tests for vanta-shops's server, run with stock Lua 5.4 against fake natives, a fake Vanta Core and a fake
-- vanta-inventory that buys the way the real one does (hook, money, stock, listener).
-- Usage (from the repo root): lua tools/test_server.lua
local failures, passes = 0, 0
local realPrint = print
local function check(name, cond, detail)
    if cond then passes = passes + 1 else
        failures = failures + 1
        realPrint('FAIL ' .. name .. (detail ~= nil and (': ' .. tostring(detail)) or ''))
    end
end
print = function() end

local function loadFile(path, env)
    local f = assert(io.open(path, 'rb'))
    local src = f:read('a'):gsub('`([^`\n]*)`', "joaat('%1')"):gsub('([%w_%.%[%]\'"]+)%s*([%+%-%*/])=%s*', '%1 = %1 %2 ')
    f:close()
    assert(load(src, '@' .. path, 't', env or _G))()
end

-- ── natives ──
local V = {}
V.__index = V
V.__sub = function(a, b) return setmetatable({ x = a.x - b.x, y = a.y - b.y, z = a.z - b.z }, V) end
V.__add = function(a, b) return setmetatable({ x = a.x + b.x, y = a.y + b.y, z = a.z + b.z }, V) end
V.__len = function(v) return math.sqrt(v.x * v.x + v.y * v.y + v.z * v.z) end
function vector3(x, y, z) return setmetatable({ x = x, y = y, z = z }, V) end
function vector4(x, y, z, w) return setmetatable({ x = x, y = y, z = z, w = w }, V) end
function joaat(s) local h = 0 for i = 1, #s do h = (h * 31 + s:lower():byte(i)) % 4294967296 end return h end
local now = 100000
function GetGameTimer() return now end
local threads = {}
function CreateThread(fn) threads[#threads + 1] = fn end
function Wait() end
local timeouts = {}
function SetTimeout(_, fn) timeouts[#timeouts + 1] = fn end
local function runTimeouts() local t = timeouts timeouts = {} for _, fn in ipairs(t) do fn() end end
function GetConvar(_, d) return d end
local resources = { ['vanta-inventory'] = 'started', ['vanta-target'] = 'started' }
function GetResourceState(name) return resources[name] or 'missing' end
function GetCurrentResourceName() return 'vanta-shops' end
local rolls = {}
math.random = function(a, b) local r = table.remove(rolls, 1) if a and b then return r or a end return r or 0.5 end

local peds = {}
function GetPlayerPed(id) id = tonumber(id) return peds[id] and (1000 + id) or 0 end
function GetEntityCoords(e) return peds[e - 1000] end
function TriggerClientEvent() end
local net, handlers = {}, {}
function RegisterNetEvent(name, fn) net[name] = fn end
function AddEventHandler(name, fn) handlers[name] = handlers[name] or {} table.insert(handlers[name], fn) end
local function fire(name, ...) for _, fn in ipairs(handlers[name] or {}) do fn(...) end end

-- resource files and json (kept as tables)
local files, blobs = {}, {}
local function deep(t) if type(t) ~= 'table' then return t end local c = {} for k, v in pairs(t) do c[k] = deep(v) end return c end
json = {
    encode = function(t) blobs[#blobs + 1] = deep(t) return 'blob' .. #blobs end,
    decode = function(s) local t = blobs[tonumber(tostring(s):match('^blob(%d+)$') or '')] if not t then error('bad json') end return deep(t) end,
}
function SaveResourceFile(_, path, data) files[path] = data end
function LoadResourceFile(_, path) return files[path] end

-- ── fake core ──
VantaCore = { Shared = {} }
loadFile('../vanta-core/shared/items.lua')
local players, callbacks, notes = {}, {}, {}
local Core = { Functions = {}, Shared = { Items = VantaCore.Shared.Items } }
function Core.Functions.GetPlayer(id) return players[id] end
function Core.Functions.Notify(id, text, kind) notes[#notes + 1] = { id = id, text = text, kind = kind } end
function Core.Functions.CreateCallback(name, fn) callbacks[name] = fn end

-- ── fake vanta-inventory (the parts of server/main.lua's attemptPurchase that matter) ──
local registered, opened, hooks, listeners, carried = {}, {}, {}, {}, {}
local inventory = {}
function inventory:CreateShop(d)
    local items = {}
    for _, it in ipairs(d.items) do
        if Core.Shared.Items[it.name:lower()] then items[#items + 1] = { name = it.name, price = it.price, amount = tonumber(it.amount), info = it.info, slot = #items + 1 } end
    end
    registered[d.name] = { name = d.name, label = d.label, coords = d.coords, type = d.type, items = items }
end
function inventory:OpenShop(src, name) opened[#opened + 1] = { src = src, name = name } end
function inventory:AddHook(kind, fn) hooks[kind] = fn return 1 end
function inventory:AddListener(kind, fn) listeners[kind] = fn return 1 end
function inventory:RemoveHook() end
function inventory:RemoveListener() end
function inventory:HasItem(src, item) return (carried[src] or {})[item] == true end
exports = setmetatable({}, {
    __index = function(_, name)
        if name == 'vanta-core' then return { GetCoreObject = function() return Core end } end
        if name == 'vanta-inventory' then return inventory end
    end,
})

local function join(id, pos, job, licences)
    peds[id] = pos
    local p = { PlayerData = { citizenid = 'C' .. id, money = { cash = 100000 }, items = {},
        job = job or { name = 'unemployed', onduty = true, grade = { level = 0 } }, gang = { name = 'none', grade = { level = 0 } },
        metadata = { licences = licences or { driver = true, weapon = false } } }, Functions = {} }
    function p.Functions.RemoveMoney(_, n) if p.PlayerData.money.cash < n then return false end p.PlayerData.money.cash = p.PlayerData.money.cash - n return true end
    players[id] = p
    return p
end

local bought = {}
--- Buys like vanta-inventory: the shop's own item in that slot, the hook, cash, stock, the listener.
local function buy(src, shop, slot, amount)
    local s = registered[shop]
    local item = s and s.items[slot]
    if not item or amount > item.amount or item.amount <= 0 then return false end
    local shopType = s.type or (s.name:gsub('%d+$', ''))
    local data = { shopType = shopType, shop = s, toId = src, item = deep(item), amount = amount, totalPrice = item.price * amount }
    if hooks.ItemBought and hooks.ItemBought(shopType, data) == false then return false end
    if not players[src].Functions.RemoveMoney('cash', item.price * amount) then return false end
    bought[#bought + 1] = { src = src, name = item.name, amount = amount }
    item.amount = item.amount - amount
    if listeners.ItemBought then listeners.ItemBought(shopType, data) end
    return true
end
local function slotOf(shop, name) for i, it in ipairs(registered[shop].items) do if it.name == name then return i end end end
local function from(src, name, ...) _G.source = src net[name](...) _G.source = nil end
local function lastNote(id) for i = #notes, 1, -1 do if notes[i].id == id then return notes[i] end end end
local function openedBy(src, name) for _, o in ipairs(opened) do if o.src == src and o.name == name then return true end end return false end
local function at(name) local c = Config.Locations[name].coords return vector3(c.x + 1.0, c.y, c.z) end

loadFile('../vanta-core/shared/locale.lua')
loadFile('locales/en.lua')
loadFile('config.lua')
loadFile('server/config.lua')
loadFile('server/main.lua')
local Shops = VantaShops
threads[1]() -- waits for vanta-inventory, then registers everything

-- ── setup ──
check('every shop is registered with vanta-inventory', (function() for name in pairs(Config.Locations) do if not registered[name] then return false end end return true end)())
check('hook and listener on ItemBought', hooks.ItemBought ~= nil and listeners.ItemBought ~= nil)
check('the police armory and prison canteen are left to vanta-policejob / vanta-prison', not Config.Locations.police and not Config.Locations.prison)
check('the black market\'s advanced lockpick is a real item now (qb used advanced_lockpick, silently dropped)', slotOf('blackmarket', 'advancedlockpick') ~= nil)
check('Ammu-Nation keeps its shop type', registered.ammunation.type == 'weapon')

-- ── truckerjob store names ──
local tj = { vector3 = vector3, vector4 = vector4, GetConvar = GetConvar, GetResourceState = GetResourceState }
tj.Config = {}
local okTj = pcall(loadFile, '../vanta-truckerjob/config.lua', tj)
check('vanta-truckerjob config loads (it sits next to this repo)', okTj)
if okTj then
    local missing = {}
    for _, store in ipairs(tj.Config.TruckerJobLocations.stores) do
        if not Config.Locations[store.name] then missing[#missing + 1] = store.name end
    end
    check('every vanta-truckerjob store is a shop here', #missing == 0, table.concat(missing, ', '))
end

-- ── the client gets places, not prices ──
local pub
callbacks['vanta-shops:server:Locations'](1, function(l) pub = l end)
local leaks = false
for _, p in ipairs(pub) do if p.products or p.useStock then leaks = true end end
check('the shop list sent to clients has no products, prices or stock', #pub > 0 and not leaks)

-- ── opening ──
local civ = join(1, at('247supermarket'))
from(1, 'vanta-shops:server:Open', '247supermarket')
check('open a shop you stand at', openedBy(1, '247supermarket'))
now = now + 2000
peds[1] = vector3(0, 0, 0)
from(1, 'vanta-shops:server:Open', '247supermarket2')
check('not one across the map', not openedBy(1, '247supermarket2') and lastNote(1).text == Lang:t('error.too_far'))
now = now + 2000
from(1, 'vanta-shops:server:Open', 'nope')
check('not one that doesn\'t exist', #opened == 1)
peds[1] = at('ambulance')
now = now + 2000
from(1, 'vanta-shops:server:Open', 'ambulance')
check('a civilian can\'t open the EMS shop (qb only hid it on the client)', not openedBy(1, 'ambulance'))
local medic = join(2, at('ambulance'), { name = 'ambulance', onduty = false, grade = { level = 0 } })
from(2, 'vanta-shops:server:Open', 'ambulance')
check('EMS off duty can\'t either', not openedBy(2, 'ambulance') and lastNote(2).text == Lang:t('error.off_duty'))
medic.PlayerData.job.onduty = true
now = now + 2000
from(2, 'vanta-shops:server:Open', 'ambulance')
check('EMS on duty can', openedBy(2, 'ambulance'))
from(2, 'vanta-shops:server:Open', 'ambulance')
check('opening is rate limited', #opened == 2)
peds[1] = at('247supermarket')
now = now + 2000
from(1, 'qb-shops:server:openShop', { shop = '247supermarket2' })
check('the old qb-shops open event goes through the same checks', not openedBy(1, '247supermarket2'))

-- ── buying from a job shop ──
local bandage = slotOf('ambulance', 'bandage')
check('EMS buys from the EMS shop', buy(2, 'ambulance', bandage, 1))
peds[1] = at('ambulance')
check('a civilian can\'t buy from it even with the menu open (qb checked nothing at purchase)', not buy(1, 'ambulance', bandage, 1))
peds[1] = at('247supermarket')

-- ── licences ──
local shooter = join(3, at('ammunation'))
local pistol = slotOf('ammunation', 'weapon_pistol')
check('no weapon licence, no pistol', not buy(3, 'ammunation', pistol, 1) and lastNote(3).text == Lang:t('error.missing_license', { value = 'weapon' }))
check('but a knife is fine', buy(3, 'ammunation', slotOf('ammunation', 'weapon_knife'), 1))
shooter.PlayerData.metadata.licences.weapon = true
check('with the licence, the pistol', buy(3, 'ammunation', pistol, 1))
shooter.PlayerData.metadata.licences.weapon = false
check('the licence is checked on every purchase, not when the shop was opened', not buy(3, 'ammunation', pistol, 1))
peds[3] = vector3(0, 0, 0)
check('buying from far away is refused', not buy(3, 'ammunation', slotOf('ammunation', 'weapon_knife'), 1))

-- ── product jobs ──
local mech = join(4, at('hardware'), { name = 'mechanic', onduty = true, grade = { level = 0 } })
local repair = slotOf('hardware', 'repairkit')
check('the repair kit is for mechanics and police', buy(4, 'hardware', repair, 1))
peds[1] = at('hardware')
check('not civilians', not buy(1, 'hardware', repair, 1))
check('a civilian still buys a lockpick there', buy(1, 'hardware', slotOf('hardware', 'lockpick'), 1))
mech.PlayerData.job = { name = 'mechanic', onduty = true, grade = { level = 0 } }

-- ── prices are the server's ──
local cash = civ.PlayerData.money.cash
peds[1] = at('247supermarket2')
buy(1, '247supermarket2', slotOf('247supermarket2', 'water_bottle'), 3)
check('the price is the config price', cash - civ.PlayerData.money.cash == 3 * 2)
registered['247supermarket2'].items[slotOf('247supermarket2', 'water_bottle')].price = 0
check('a shop re-registered with other prices is refused', not buy(1, '247supermarket2', slotOf('247supermarket2', 'water_bottle'), 1))
Shops.Register('247supermarket2')
check('hooks leave other resources\' shops alone', Shops.BeforeBuy('vending-', { shop = { name = 'vending-5', items = {} }, item = { name = 'water_bottle', slot = 1 }, toId = 1, amount = 1 }) == nil)

-- ── stock ──
peds[1] = at('247supermarket')
local tosti = slotOf('247supermarket', 'tosti')
local full = registered['247supermarket'].items[tosti].amount
check('a stocked shop starts full', full == 50)
check('buy 45', buy(1, '247supermarket', tosti, 45))
check('stock goes down on the server', registered['247supermarket'].items[tosti].amount == 5)
check('you can\'t buy more than is left', not buy(1, '247supermarket', tosti, 6))
check('other shops sharing the product list keep their own stock', registered['247supermarket2'].items[slotOf('247supermarket2', 'tosti')].amount == 50)
peds[1] = at('247supermarket2')
buy(1, '247supermarket2', slotOf('247supermarket2', 'tosti'), 10)
check('a shop without stock refills after a sale', registered['247supermarket2'].items[slotOf('247supermarket2', 'tosti')].amount == 50)
runTimeouts()
check('stock is saved', files[Config.StockFile] ~= nil and json.decode(files[Config.StockFile])['247supermarket'].tosti == 5)

-- ── restocking (vanta-truckerjob) ──
check('restocking is not a net event (qb\'s paid any client $500 per call)', net['qb-shops:server:RestockShopItems'] == nil)
check('nor are the stock update and the delivery job pay events', net['qb-shops:server:UpdateShopItems'] == nil and net['qb-shops:server:PaySlip'] == nil and net['qb-shops:server:DoBail'] == nil)
local before = civ.PlayerData.money.cash
rolls = { 20 }
fire('qb-shops:server:RestockShopItems', '247supermarket')
check('a delivery restocks the shelves', registered['247supermarket'].items[tosti].amount == 25)
check('and pays nobody here (vanta-truckerjob pays)', civ.PlayerData.money.cash == before)
for _ = 1, 10 do fire('qb-shops:server:RestockShopItems', '247supermarket') end
check('restocking stops at full', registered['247supermarket'].items[tosti].amount == full)
fire('qb-shops:server:RestockShopItems', 'nope')
check('an unknown store is ignored', true)

-- stock survives a restart
peds[1] = at('247supermarket')
buy(1, '247supermarket', tosti, 7)
runTimeouts()
Shops.Setup()
check('stock comes back after a restart', registered['247supermarket'].items[tosti].amount == full - 7)

-- vanta-inventory restarting forgets shops; we register again
registered = {}
fire('onResourceStart', 'vanta-inventory')
runTimeouts()
check('shops come back when vanta-inventory restarts', registered['247supermarket'] ~= nil)

-- ── every text key exists ──
for _, file in ipairs({ 'server/main.lua', 'client/main.lua' }) do
    local f = assert(io.open(file, 'rb'))
    local src = f:read('a')
    f:close()
    for key in src:gmatch("'([%w_]+%.[%w_]+)'") do
        if key:match('^error%.') or key:match('^info%.') then check('English has ' .. key, Lang:t(key) ~= key) end
    end
end

-- ── the client files and locales at least load ──
for _, file in ipairs({ 'client/main.lua', 'lib/client.lua', 'lib/spots.lua', 'fxmanifest.lua' }) do
    local ok, err = loadfile(file)
    check(file .. ' compiles', ok ~= nil, err)
end
for _, lang in ipairs({ 'ar', 'bg', 'cs', 'da', 'de', 'es', 'et', 'fa', 'fi', 'fr', 'ge', 'it', 'lt', 'nl', 'pt-br', 'pt', 'sv', 'tr' }) do
    local ok, err = loadfile('locales/' .. lang .. '.lua')
    check('locales/' .. lang .. '.lua compiles', ok ~= nil, err)
end

realPrint(('%d passed, %d failed'):format(passes, failures))
os.exit(failures == 0 and 0 or 1)
