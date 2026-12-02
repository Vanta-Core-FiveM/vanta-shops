fx_version 'cerulean'
game 'gta5'
lua54 'yes'
name 'vanta-shops'
author 'Vanta Core (based on qb-shops by Kakarot)'
description 'Shops for Vanta Core on top of vanta-inventory: prices, stock, licences and jobs are checked by the server'
version '2.0.0'
repository 'https://github.com/Vanta-Core-FiveM/vanta-shops'

-- Resources that look for qb-shops (vanta-truckerjob's restock, qb-inventory's stock event) keep working.
provide 'qb-shops'

shared_scripts {
    '@vanta-core/shared/locale.lua',
    'locales/en.lua',
    'locales/*.lua',
    'config.lua',
}

-- The shops, prices and stock: server only
server_scripts {
    'server/config.lua',
    'server/main.lua',
}

-- No PolyZone: lib/ has the target/[E] prompts
client_scripts {
    'lib/client.lua',
    'lib/spots.lua',
    'client/main.lua',
}

dependencies {
    'vanta-core',
    'vanta-inventory',
}
