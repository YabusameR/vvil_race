-- レースのクライアント側: スタート地点の印とメニュー、走行中の表示
local tracks, blips, points = {}, {}, {}
local run = nil   -- { t, seq, n, startAt, race, mates }
local openTrack

local function v3(p) return vec3(p.x, p.y, p.z) end
local function say(kind, text) lib.notify({ title = 'レース', type = kind, description = text }) end
local function call(name, ...) local ok, msg = lib.callback.await('vvil_race:' .. name, false, ...) if msg then say(ok and 'success' or 'error', msg) end return ok end

local function text(x, y, s, scale)
    SetTextFont(4) SetTextScale(0.0, scale) SetTextColour(255, 255, 255, 235) SetTextOutline() SetTextCentre(true)
    BeginTextCommandDisplayText('STRING') AddTextComponentSubstringPlayerName(s) EndTextCommandDisplayText(x, y)
end

local function load(list)
    for _, b in pairs(blips) do RemoveBlip(b) end
    for _, p in pairs(points) do p:remove() end
    tracks, blips, points = {}, {}, {}
    for _, t in ipairs(list or {}) do
        tracks[t.id] = t
        local c = v3(t.points[1])
        local b = AddBlipForCoord(c.x, c.y, c.z)
        SetBlipSprite(b, 315) SetBlipColour(b, 5) SetBlipScale(b, 0.8) SetBlipAsShortRange(b, true)
        BeginTextCommandSetBlipName('STRING') AddTextComponentSubstringPlayerName('レース: ' .. t.name) EndTextCommandSetBlipName(b)
        blips[t.id] = b
        local shown = false
        local function hide() if shown then shown = false lib.hideTextUI() end end
        points[t.id] = lib.points.new({ coords = c, distance = 60.0, onExit = hide, nearby = function(self)
            if run then return hide() end
            DrawMarker(1, c.x, c.y, c.z - 1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, Config.StartRange, Config.StartRange, 1.2, 255, 200, 40, 90, false, false, 2, false, nil, nil, false)
            if self.currentDistance <= Config.StartRange / 2 + 2 and not lib.getOpenContextMenu() then
                if not shown then shown = true lib.showTextUI('[E] レース「' .. t.name .. '」') end
                if IsControlJustReleased(0, 38) then hide() CreateThread(function() openTrack(t.id) end) end
            else hide() end
        end })
    end
end

-- ===== メニュー =====
openTrack = function(id)
    local t = tracks[id]
    local i = t and lib.callback.await('vvil_race:info', false, id)
    if not i then return end
    local o, r = {}, i.race
    o[#o + 1] = { title = ('%s・%.1fkm'):format(t.laps > 0 and t.laps .. '周' or '片道', t.length / 1000), icon = 'road', readOnly = true,
        description = i.class and ('いまの車: クラス%s\n目標: %s'):format(Config.Classes[i.class].label, table.concat(i.goals, ' / ')) or '車かバイクの運転席に乗って、スタート地点で開くと走れます' }
    if i.class and not i.running and not (r and r.joined) then
        o[#o + 1] = { title = 'タイムアタックを始める', icon = 'stopwatch', description = i.mine and ('自己ベスト ' .. i.mine) or 'まだ記録がありません', onSelect = function() call('solo', id) end }
    end
    if not r then
        if i.class and not i.running then
            o[#o + 1] = { title = '対戦を開く', icon = 'flag-checkered', description = '参加費を決めて、相手を集める', onSelect = function()
                local v = lib.inputDialog('対戦を開く', {
                    { type = 'number', label = '参加費($)', default = 500, min = 0, max = Config.MaxFee, required = true },
                    { type = 'checkbox', label = ('クラス%s の車だけにする'):format(i.class) } })
                if v and call('create', id, v[1], v[2] == true) then openTrack(id) end
            end }
        end
    else
        o[#o + 1] = { title = r.started and '対戦中' or '対戦の参加者を募集中', icon = 'users', readOnly = true, description = ('参加費 $%d・%s・%d人'):format(r.fee, r.class and 'クラス' .. r.class .. 'だけ' or '車は自由', #r.racers) }
        for _, e in ipairs(r.racers) do
            local can = not r.started and not r.joined and not r.myBet
            o[#o + 1] = { title = ('%s（%s）　約%.1f倍'):format(e.name, e.class, e.odds), icon = 'coins', readOnly = not can,
                description = can and 'この人の優勝に賭ける' or nil,
                onSelect = can and function()
                    local v = lib.inputDialog(e.name .. ' の優勝に賭ける', { { type = 'number', label = '賭け金($)', default = 100, min = 10, max = Config.MaxBet, required = true } })
                    if v and call('bet', id, e.n, v[1]) then openTrack(id) end
                end or nil }
        end
        if r.myBet then o[#o + 1] = { title = ('あなたの賭け金 $%d'):format(r.myBet), icon = 'ticket', readOnly = true } end
        if not r.started then
            if r.host then
                o[#o + 1] = { title = 'スタートする', icon = 'play', disabled = #r.racers < 2, description = #r.racers < 2 and '2人以上で始められます' or '全員が車に乗ってスタート地点にいること', onSelect = function() call('start', id) end }
                o[#o + 1] = { title = '取り消す', icon = 'xmark', description = '参加費と賭け金を全員に返す', onSelect = function() call('leave', id) end }
            elseif not r.joined and i.class and not r.myBet then
                o[#o + 1] = { title = ('参加する（$%d）'):format(r.fee), icon = 'right-to-bracket', onSelect = function() if call('join', id) then openTrack(id) end end }
            end
        end
    end
    o[#o + 1] = { title = 'コース記録', icon = 'trophy', readOnly = true, description = #i.records > 0 and table.concat(i.records, '\n') or 'まだ記録がありません' }
    lib.registerContext({ id = 'vvil_race_track', title = 'レース: ' .. t.name, options = o })
    lib.showContext('vvil_race_track')
end

RegisterCommand('race', function()
    local o = {}
    for id, t in pairs(tracks) do
        o[#o + 1] = { title = t.name, icon = 'flag-checkered', description = ('%s・%.1fkm'):format(t.laps > 0 and t.laps .. '周' or '片道', t.length / 1000), n = id,
            onSelect = function() SetNewWaypoint(t.points[1].x, t.points[1].y) openTrack(id) end }
    end
    table.sort(o, function(a, b) return a.n < b.n end)
    if #o == 0 then o[1] = { title = 'コースは、まだありません', readOnly = true } end
    lib.registerContext({ id = 'vvil_race_list', title = 'レース（選ぶと目的地が出ます）', options = o })
    lib.showContext('vvil_race_list')
end, false)
RegisterCommand('racequit', function() if run then TriggerServerEvent('vvil_race:quit') end end, false)
TriggerEvent('chat:addSuggestion', '/race', 'レースのコース一覧。参加・賭け・記録')
TriggerEvent('chat:addSuggestion', '/racequit', '走行をやめる（参加費は戻りません）')

-- ===== 走行 =====
local nextBlip
local function setBlip()
    if nextBlip then RemoveBlip(nextBlip) nextBlip = nil end
    local i = run and run.seq[run.n]
    if not i then return end
    local p = run.t.points[i]
    nextBlip = AddBlipForCoord(p.x, p.y, p.z)
    SetBlipSprite(nextBlip, 1) SetBlipColour(nextBlip, 5) SetBlipRoute(nextBlip, true) SetBlipRouteColour(nextBlip, 5)
end

local function clear()
    if not run then return end
    run = nil
    setBlip()
    local veh = GetVehiclePedIsIn(PlayerPedId(), false)
    if veh ~= 0 then FreezeEntityPosition(veh, false) end
end

RegisterNetEvent('vvil_race:stop', function(ms)
    clear()
    if ms then PlaySoundFrontend(-1, 'RACE_PLACED', 'HUD_AWARDS', true) end
end)

RegisterNetEvent('vvil_race:go', function(id, isRace, mates)
    local t = tracks[id]
    if not t then return TriggerServerEvent('vvil_race:quit') end
    clear()
    local me = { t = t, seq = RaceSeq(#t.points, t.laps), n = 1, race = isRace, startAt = GetGameTimer() + Config.Countdown * 1000 }
    run = me
    lib.hideContext()
    setBlip()
    local veh = GetVehiclePedIsIn(cache.ped, false)
    FreezeEntityPosition(veh, true)
    local others = {}
    for _, s in ipairs(mates or {}) do if s ~= cache.serverId then others[#others + 1] = s end end

    CreateThread(function()
        local last = Config.Countdown + 1
        while run == me do
            Wait(0)
            local now = GetGameTimer()
            -- 対戦中は、相手の車とすり抜ける
            local mine = GetVehiclePedIsIn(PlayerPedId(), false)
            if mine ~= 0 then
                for _, s in ipairs(others) do
                    local pl = GetPlayerFromServerId(s)
                    if pl ~= -1 then
                        local ov = GetVehiclePedIsIn(GetPlayerPed(pl), false)
                        if ov ~= 0 and ov ~= mine then SetEntityNoCollisionEntity(mine, ov, true) SetEntityNoCollisionEntity(ov, mine, true) end
                    end
                end
            end
            if now < me.startAt then
                local left = math.ceil((me.startAt - now) / 1000)
                if left ~= last then last = left PlaySoundFrontend(-1, '3_2_1', 'HUD_MINI_GAME_SOUNDSET', true) end
                text(0.5, 0.35, tostring(left), 2.2)
            else
                if last ~= 0 then last = 0 FreezeEntityPosition(veh, false) PlaySoundFrontend(-1, 'GO', 'HUD_MINI_GAME_SOUNDSET', true) end
                if now - me.startAt < 1000 then text(0.5, 0.35, 'GO!', 2.2) end
                local p = t.points[me.seq[me.n]]
                if p then
                    local goal = me.n == #me.seq
                    local nx = t.points[me.seq[me.n + 1]]
                    DrawMarker(1, p.x, p.y, p.z - 1.5, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, Config.Radius * 2, Config.Radius * 2, 6.0, goal and 80 or 255, goal and 220 or 200, goal and 120 or 40, 110, false, false, 2, false, nil, nil, false)
                    if nx then
                        local dir = GetHeadingFromVector_2d(nx.x - p.x, nx.y - p.y)
                        DrawMarker(20, p.x, p.y, p.z + 3.5, 0.0, 0.0, 0.0, -90.0, dir + 180.0, 0.0, 3.0, 3.0, 3.0, 255, 255, 255, 200, false, false, 2, false, nil, nil, false)
                    end
                    local c = GetEntityCoords(PlayerPedId())
                    if #(c.xy - vec2(p.x, p.y)) <= Config.Radius and math.abs(c.z - p.z) < 12.0 then
                        TriggerServerEvent('vvil_race:cp', me.n)
                        PlaySoundFrontend(-1, 'CHECKPOINT_NORMAL', 'HUD_MINI_GAME_SOUNDSET', true)
                        me.n = me.n + 1
                        setBlip()
                    end
                end
                local lap = t.laps > 0 and ('LAP %d/%d  '):format(math.min(t.laps, (me.n - 1) // #t.points + 1), t.laps) or ''
                text(0.5, 0.88, ('%sCP %d/%d  %s'):format(lap, me.n - 1, #me.seq, RaceTime(now - me.startAt)), 0.6)
                text(0.5, 0.925, '/racequit', 0.3)
            end
        end
    end)
end)

AddStateBagChangeHandler('vvil_race_tracks', 'global', function(_, _, value) SetTimeout(0, function() load(value) end) end)
CreateThread(function() Wait(1500) load(GlobalState.vvil_race_tracks) end)
AddEventHandler('onResourceStop', function(r)
    if r ~= GetCurrentResourceName() then return end
    clear()
    lib.hideTextUI()
    for _, b in pairs(blips) do RemoveBlip(b) end
end)
