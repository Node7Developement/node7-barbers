fx_version 'cerulean'
game 'rdr3'

rdr3_warning 'I acknowledge that this is a prerelease build of RedM, and I am aware my resources *will* become incompatible once RedM ships.'

name 'node7-barbers'
author 'NODE7 Development Studios'
description 'Node7 RedM native barber with hair, beard, facial customization, chair previews, cash/bank checkout, and verified persistence.'
version '1.6.0'

lua54 'yes'

ui_page 'html/index.html'

shared_scripts {
    'config.lua',
    'shared/hairs.lua',
    'shared/features.lua'
}

client_scripts {
    'shared/overlays.lua',
    'client/cosmetics.lua',
    'client/main.lua'
}

server_scripts {
    'server/main.lua'
}

files {
    'html/index.html',
    'html/reset.css',
    'html/style.css',
    'html/app.js'
}

dependencies {
    'oxmysql',
    'node7-core',
    'node7-appearance'
}
