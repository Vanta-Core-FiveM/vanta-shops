-- Interaction spots: a vanta-target box zone each, or an [E] prompt at the closest one when target is off
-- (or when the spot asks for one: opts.prompt, for things done from a car).
-- canInteract only decides what is shown; the server checks everything again.

Spots = {}

local list = {}
local shown = nil

--- Waits for vanta-target when it is used (call once before adding spots).
function Spots.Ready()
    if not Config.UseTarget then return end
    while GetResourceState('vanta-target') ~= 'started' do Wait(100) end
end

--- opts: { label, icon, distance, length, width, heading, prompt, entity (target this entity instead of a box),
---         canInteract = function() -> bool, action = function() }
function Spots.Add(name, coords, opts)
    list[#list + 1] = { name = name, coords = coords, opts = opts }
    if not Config.UseTarget or opts.prompt then return end
    local option = {
        icon = opts.icon or 'fas fa-hand',
        label = opts.label,
        action = function() opts.action() end,
        canInteract = function() return not Util.Busy() and (not opts.canInteract or opts.canInteract()) end,
    }
    if opts.entity then
        exports['vanta-target']:AddTargetEntity(opts.entity, { options = { option }, distance = opts.distance or 1.5 })
        return
    end
    exports['vanta-target']:AddBoxZone(name, coords, opts.length or 1.0, opts.width or 1.0, {
        name = name, heading = opts.heading or 0.0, minZ = coords.z - 1.0, maxZ = coords.z + 1.0, debugPoly = false,
    }, {
        options = { option },
        distance = opts.distance or 1.5,
    })
end

function Spots.RemoveAll()
    if Config.UseTarget then
        for _, s in ipairs(list) do
            if s.opts.entity then
                exports['vanta-target']:RemoveTargetEntity(s.opts.entity)
            elseif not s.opts.prompt then
                exports['vanta-target']:RemoveZone(s.name)
            end
        end
    end
    list = {}
    if shown then exports['vanta-core']:HideText() shown = nil end
end

-- [E] prompts
CreateThread(function()
    while true do
        local sleep = 500
        local best
        if LocalPlayer.state.isLoggedIn and not Util.Busy() then
            local pos = GetEntityCoords(PlayerPedId())
            local bestDist
            for _, s in ipairs(list) do
                local d = #(pos - s.coords)
                if d < 6.0 then sleep = 100 end
                if (not Config.UseTarget or s.opts.prompt) and d <= (s.opts.distance or 1.5) and (not bestDist or d < bestDist) and (not s.opts.canInteract or s.opts.canInteract()) then
                    best, bestDist = s, d
                end
            end
        end
        if best then
            sleep = 0
            if shown ~= best then
                shown = best
                exports['vanta-core']:DrawText('[E] ' .. best.opts.label, 'left')
            end
            if IsControlJustPressed(0, 38) then
                exports['vanta-core']:HideText()
                shown = nil
                best.opts.action()
                Wait(500)
            end
        elseif shown then
            shown = nil
            exports['vanta-core']:HideText()
        end
        Wait(sleep)
    end
end)

AddEventHandler('onResourceStop', function(name)
    if name == GetCurrentResourceName() and shown then exports['vanta-core']:HideText() end
end)
