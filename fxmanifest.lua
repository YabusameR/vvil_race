fx_version 'cerulean'
game 'gta5'
lua54 'yes'
name 'vvil_race'
author 'vvil'
version '1.0.1'
description 'レース: 1人のタイムアタックと、参加費を出し合う対戦。観客は勝つ人に賭けられる。コースは管理者が走って作る'
shared_scripts { '@ox_lib/init.lua', 'config.lua' }
client_scripts { 'client.lua', 'editor.lua' }
server_scripts { '@oxmysql/lib/MySQL.lua', 'server.lua' }
dependencies { 'qbx_core', 'ox_lib', 'oxmysql' }
