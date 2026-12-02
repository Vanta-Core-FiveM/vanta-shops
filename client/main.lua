-- vanta-shops client: blips, shopkeepers and the "open shop" prompt for the places the server sends. Prices,
-- stock and every check live on the server; canInteract here only hides options that would be refused anyway.

local shops = {}   -- from the server: name, label, coords, ped, blip settings...
local peds = {}
local blips = {}
local loaded = false

local DEFAULT_ICON = 'fas fa-shopping-cart'

local function meets(have, need)
    if need == nil then return true end
    if type(have) ~= 'table' then return false end
    if type(need) == 'string' then return have.name == need end
    local level = have.grade and tonumber(have.grade.level) or 0
    for k, v in pairs(need) do
        if type(k) == 'number' and v == have.name then return true end
        if type(k) == 'string' and k == have.name and level >= (tonumber(v) or 0) then return true end
    end
    return false
end

local function canSee(shop)
    local pd = Core.Functions.GetPlayerData()
    return meets(pd.job, shop.requiredJob) and meets(pd.gang, shop.requiredGang)
end

local function addBlip(shop)
    if not shop.showblip then return end
    local c = shop.coords
    local blip = AddBlipForCoord(c.x, c.y, c.z)
    SetBlipSprite(blip, shop.blipsprite or 52)
    SetBlipScale(blip, shop.blipscale or 0.6)
    SetBlipDisplay(blip, 4)
    SetBlipColour(blip, shop.blipcolor or 0)
    SetBlipAsShortRange(blip, true)
    BeginTextCommandSetBlipName('STRING')
    AddTextComponentSubstringPlayerName(shop.label or shop.name)
    EndTextCommandSetBlipName(blip)
    blips[#blips + 1] = blip
end

local function addPed(shop)
    if not shop.ped then return nil end
    local model = Util.LoadModel(shop.ped)
    if not model then return nil end
    local c = shop.coords
    -- Local (not networked) ped: every client makes its own, so nobody can move or kill "the" shopkeeper
    local ped = CreatePed(0, model, c.x, c.y, c.z - 1.0, c.w or 0.0, false, false)
    SetModelAsNoLongerNeeded(model)
    if shop.scenario then TaskStartScenarioInPlace(ped, shop.scenario, 0, true) end
    FreezeEntityPosition(ped, true)
    SetEntityInvincible(ped, true)
    SetBlockingOfNonTemporaryEvents(ped, true)
    peds[#peds + 1] = ped
    return ped
end

local function setup()
    if loaded then return end
    local list = Core.Functions.TriggerCallback('vanta-shops:server:Locations')
    if type(list) ~= 'table' or loaded then return end
    loaded = true
    shops = list
    Spots.Ready()
    for _, shop in ipairs(shops) do
        addBlip(shop)
        local ped = addPed(shop)
        local c = shop.coords
        Spots.Add('vanta_shop_' .. shop.name, vector3(c.x, c.y, c.z), {
            label = shop.targetLabel or Lang:t('info.open_shop'),
            icon = shop.targetIcon or DEFAULT_ICON,
            entity = ped,
            length = 1.5, width = 1.5, heading = c.w,
            distance = ped and 2.0 or (shop.radius or 1.5),
            canInteract = function() return canSee(shop) end,
            action = function() TriggerServerEvent('vanta-shops:server:Open', shop.name) end,
        })
    end
end

local function teardown()
    Spots.RemoveAll()
    for _, ped in ipairs(peds) do if DoesEntityExist(ped) then DeletePed(ped) end end
    for _, blip in ipairs(blips) do RemoveBlip(blip) end
    peds, blips, shops = {}, {}, {}
    loaded = false
end

RegisterNetEvent('Vanta:Client:OnPlayerLoaded', function() CreateThread(setup) end)
RegisterNetEvent('Vanta:Client:OnPlayerUnload', teardown)

AddEventHandler('onResourceStart', function(name)
    if name == GetCurrentResourceName() and LocalPlayer.state.isLoggedIn then CreateThread(setup) end
end)

AddEventHandler('onResourceStop', function(name)
    if name == GetCurrentResourceName() then teardown() end
end)
