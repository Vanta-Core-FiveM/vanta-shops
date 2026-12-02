Config = Config or {}

-- vanta-target is the default; set the UseTarget convar to false for [E] prompts instead.
Config.UseTarget = GetConvar('UseTarget', 'true') ~= 'false' and GetResourceState('vanta-target') ~= 'missing'

Config.OpenDistance = 4.0        -- how close (m) to the shopkeeper's spot you must be to open a shop (checked on the server)
Config.JobShopsNeedDuty = true   -- job shops (requiredJob on the shop) only open for players on duty

-- Stock (shops with useStock): what a delivery adds to each product, never above its full amount
Config.Restock = { min = 10, max = 50 }
Config.StockFile = 'data/stock.json' -- saved here so stock survives restarts

-- The Shops (Config.Locations) and their products are in server/config.lua (server only).
