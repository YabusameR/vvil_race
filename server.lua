-- レースのサーバー側。順番・位置・時間・お金は、すべてここで決める
local tracks, runs, races = {}, {}, {}   -- runs[src] = 走行中の人 / races[trackId] = 募集中・開催中の対戦
local busy, ready, nextUid = {}, false, os.time()
local CLASS = {}                         -- モデルのハッシュ -> クラス

local function say(src, kind, text, ms) TriggerClientEvent('ox_lib:notify', src, { title = 'レース', type = kind, description = text, duration = ms or 6000 }) end

local function who(src)
    local p = exports.qbx_core:GetPlayer(src)
    if not p then return end
    local c = p.PlayerData.charinfo or {}
    return p, p.PlayerData.citizenid, ((c.firstname or '') .. ' ' .. (c.lastname or '')):gsub('^%s+', ''):gsub('%s+$', '')
end

local function lengthOf(points, laps)
    local len = 0
    for i = 2, #points do len = len + #(points[i] - points[i - 1]) end
    if laps > 0 then len = (len + #(points[1] - points[#points])) * laps end
    return len
end

local function targetOf(t, class) return t.length / Config.Classes[class].speed * 1000 * t.factor end

local function publish()
    local out = {}
    for id, t in pairs(tracks) do
        local pts = {}
        for i, p in ipairs(t.points) do pts[i] = { x = p.x, y = p.y, z = p.z } end
        out[#out + 1] = { id = id, name = t.name, laps = t.laps, points = pts, length = math.floor(t.length) }
    end
    table.sort(out, function(a, b) return a.id < b.id end)
    GlobalState.vvil_race_tracks = out
end

local function addTrack(r)
    local pts = {}
    for i, p in ipairs(json.decode(r.points)) do pts[i] = vec3(p.x + 0.0, p.y + 0.0, p.z + 0.0) end
    tracks[r.id] = { id = r.id, name = r.name, laps = r.laps, factor = tonumber(r.factor) or 1.0, points = pts, length = lengthOf(pts, r.laps), seq = RaceSeq(#pts, r.laps) }
end

-- ===== お金(預かり) =====
-- 参加費と賭け金は vvil_race_held に残し、精算のときに消す。途中でサーバーが止まったら、次の起動で返す
local function owe(cid, amount, note)
    if amount > 0 then MySQL.insert.await('INSERT INTO vvil_race_owed (citizenid, amount, note) VALUES (?, ?, ?)', { cid, amount, note }) end
end

local function payOwed(src)
    local p, cid = who(src)
    if not p then return end
    for _, r in ipairs(MySQL.query.await('SELECT id, amount, note FROM vvil_race_owed WHERE citizenid = ?', { cid }) or {}) do
        if MySQL.update.await('DELETE FROM vvil_race_owed WHERE id = ?', { r.id }) == 1 then
            p.Functions.AddMoney('cash', r.amount, 'vvil_race:' .. (r.note and r.note:find('賭け') and 'bet' or 'pot'))
            say(src, 'success', ('%s $%d'):format(r.note or '受け取り', r.amount), 9000)
        end
    end
end

local function pay(cid, amount, note)
    amount = math.floor(amount)
    if amount <= 0 then return end
    owe(cid, amount, note)
    local p = exports.qbx_core:GetPlayerByCitizenId(cid)
    if p then payOwed(p.PlayerData.source) end
end

local function hold(p, cid, uid, amount, reason)
    if amount <= 0 then return true end
    if (p.PlayerData.money.cash or 0) < amount or not p.Functions.RemoveMoney('cash', amount, reason) then return false end
    MySQL.insert.await('INSERT INTO vvil_race_held (race, citizenid, amount) VALUES (?, ?, ?)', { uid, cid, amount })
    return true
end

local function release(uid) MySQL.update.await('DELETE FROM vvil_race_held WHERE race = ?', { uid }) end

MySQL.ready(function()
    for _, q in ipairs({
        [[CREATE TABLE IF NOT EXISTS vvil_race_tracks (id INT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY, name VARCHAR(60) NOT NULL,
            laps INT NOT NULL DEFAULT 0, points LONGTEXT NOT NULL, factor FLOAT NOT NULL DEFAULT 1)]],
        [[CREATE TABLE IF NOT EXISTS vvil_race_records (track INT UNSIGNED NOT NULL, class CHAR(1) NOT NULL, citizenid VARCHAR(50) NOT NULL,
            name VARCHAR(100) NULL, ms INT UNSIGNED NOT NULL, PRIMARY KEY (track, class, citizenid))]],
        [[CREATE TABLE IF NOT EXISTS vvil_race_daily (day CHAR(8) NOT NULL, citizenid VARCHAR(50) NOT NULL, track INT UNSIGNED NOT NULL,
            paid INT NOT NULL DEFAULT 0, PRIMARY KEY (day, citizenid, track))]],
        [[CREATE TABLE IF NOT EXISTS vvil_race_held (id INT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY, race INT UNSIGNED NOT NULL,
            citizenid VARCHAR(50) NOT NULL, amount INT NOT NULL, INDEX (race))]],
        [[CREATE TABLE IF NOT EXISTS vvil_race_owed (id INT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY, citizenid VARCHAR(50) NOT NULL,
            amount INT NOT NULL, note VARCHAR(100) NULL, INDEX (citizenid))]],
    }) do MySQL.query.await(q) end
    -- 前回、精算されずに終わった分を返す
    MySQL.transaction.await({
        { query = "INSERT INTO vvil_race_owed (citizenid, amount, note) SELECT citizenid, amount, 'レースが中止になったので返金しました。' FROM vvil_race_held", values = {} },
        { query = 'DELETE FROM vvil_race_held', values = {} },
    })
    for _, v in pairs(exports.qbx_core:GetVehiclesByName() or {}) do
        if v.model then CLASS[joaat(v.model) & 0xFFFFFFFF] = Config.Categories[v.category] or 'C' end
    end
    for _, r in ipairs(MySQL.query.await('SELECT * FROM vvil_race_tracks') or {}) do addTrack(r) end
    publish()
    ready = true
    for _, s in ipairs(GetPlayers()) do payOwed(tonumber(s)) end
end)

-- ===== 走る人の確認 =====
-- 運転席に乗っている車。車とバイクだけ
local function driving(src)
    local ped = GetPlayerPed(src)
    if ped == 0 then return end
    local veh = GetVehiclePedIsIn(ped, false)
    if veh == 0 or GetPedInVehicleSeat(veh, -1) ~= ped then return end
    local kind = GetVehicleType(veh)
    if kind ~= 'automobile' and kind ~= 'bike' then return end
    return veh, CLASS[GetEntityModel(veh) & 0xFFFFFFFF] or (kind == 'bike' and 'M' or 'C')
end

local function atStart(src, t, extra)
    local ped = GetPlayerPed(src)
    return ped ~= 0 and #(GetEntityCoords(ped) - t.points[1]) <= Config.StartRange + (extra or 15.0)
end

local function guard(src, fn)
    if not ready then return false, '準備中です。少し待ってください。' end
    if busy[src] then return false, '少し待ってください。' end
    busy[src] = true
    local ok, a, b = pcall(fn)
    busy[src] = nil
    if not ok then print('[vvil_race] ' .. tostring(a)) return false, 'うまくいきませんでした。' end
    return a, b
end

local function begin(src, t, veh, class, race)
    runs[src] = { track = t, veh = veh, class = class, n = 1, race = race, startAt = GetGameTimer() + Config.Countdown * 1000 }
    TriggerClientEvent('vvil_race:go', src, t.id, race ~= nil, race and race.names or nil)
end

local endRace, finished

local function stopRun(src, text)
    local r = runs[src]
    if not r then return end
    runs[src] = nil
    TriggerClientEvent('vvil_race:stop', src)
    if text then say(src, 'error', text) end
    if r.race then
        r.race.left = r.race.left - 1
        if r.race.left <= 0 then endRace(r.race) end
    end
end

-- 記録を残す。戻り値: 自己ベストか、コースの新記録か
local function record(t, class, cid, name, ms)
    local top = MySQL.scalar.await('SELECT MIN(ms) FROM vvil_race_records WHERE track = ? AND class = ?', { t.id, class })
    local mine = MySQL.scalar.await('SELECT ms FROM vvil_race_records WHERE track = ? AND class = ? AND citizenid = ?', { t.id, class, cid })
    if mine and mine <= ms then return false, false end
    MySQL.insert.await('INSERT INTO vvil_race_records (track, class, citizenid, name, ms) VALUES (?, ?, ?, ?, ?) ON DUPLICATE KEY UPDATE ms = VALUES(ms), name = VALUES(name)', { t.id, class, cid, name, ms })
    return true, top == nil or ms < top
end

local function prizeOf(t) return math.max(Config.PrizeMin, math.min(Config.PrizeMax, math.floor(t.length / 1000 * Config.PrizePerKm))) end

finished = function(src, r, ms)
    local p, cid, name = who(src)
    if not p then return end
    local t = r.track
    local best, top = record(t, r.class, cid, name, ms)
    local text = ('%s　%s'):format(t.name, RaceTime(ms))
    if r.race then
        say(src, 'success', ('%d着でゴール！　%s'):format(#r.race.order, RaceTime(ms)), 9000)
    else
        local medal
        for _, m in ipairs(Config.Medals) do if ms <= targetOf(t, r.class) * m.time then medal = m break end end
        if medal then
            -- 1日・1コースにつき、いちばん良いメダルの額まで。差額だけ払う
            local day, full = os.date('%Y%m%d'), math.floor(prizeOf(t) * medal.pay)
            local paid = MySQL.scalar.await('SELECT paid FROM vvil_race_daily WHERE day = ? AND citizenid = ? AND track = ?', { day, cid, t.id }) or 0
            if full > paid then
                MySQL.insert.await('INSERT INTO vvil_race_daily (day, citizenid, track, paid) VALUES (?, ?, ?, ?) ON DUPLICATE KEY UPDATE paid = VALUES(paid)', { day, cid, t.id, full })
                p.Functions.AddMoney('cash', full - paid, 'vvil_race:timeattack')
                text = text .. ('　%sメダル！ 賞金 $%d'):format(medal.label, full - paid)
            else
                text = text .. ('　%sメダル（今日の賞金は受け取り済み）'):format(medal.label)
            end
        else
            text = text .. ('　メダルまで あと%.1f秒'):format((ms - targetOf(t, r.class) * Config.Medals[#Config.Medals].time) / 1000)
        end
        if best and not top then text = text .. '　自己ベスト！' end
        say(src, medal and 'success' or 'inform', text, 10000)
    end
    if top then say(-1, 'inform', ('%s が「%s」クラス%s の新記録！　%s'):format(name, t.name, r.class, RaceTime(ms)), 9000) end
end

RegisterNetEvent('vvil_race:cp', function(n)
    local src = source
    local r = runs[src]
    if not r or r.done then return end
    local now, t = GetGameTimer(), r.track
    local target = t.points[t.seq[r.n]]
    local veh = driving(src)
    if n ~= r.n or now < r.startAt or veh ~= r.veh then return stopRun(src, '走行が無効になりました（車を降りた・乗り換えたなど）。') end
    -- 位置は少し遅れて届くので、余裕を持たせる。直線で120m/sより速い通過は認めない
    local prev = t.points[r.n == 1 and 1 or t.seq[r.n - 1]]
    local since = (now - (r.lastAt or r.startAt)) / 1000
    if #(GetEntityCoords(veh).xy - target.xy) > Config.Radius + 60.0 or since + 0.5 < (#(target - prev) - 2 * Config.Radius) / 120 then
        return stopRun(src, 'チェックポイントを確認できなかったので、走行を止めました。')
    end
    r.n, r.lastAt = r.n + 1, now
    if r.race then r.race.progress[src] = r.n end
    if r.n <= #t.seq then return end
    r.done = true
    local ms = now - r.startAt
    if r.race then
        local _, cid, name = who(src)
        r.race.order[#r.race.order + 1] = { cid = cid, name = name, ms = ms }
        if not r.race.closeAt then
            r.race.closeAt = now + Config.FinishWait * 1000
            for s, o in pairs(runs) do if o.race == r.race and s ~= src then say(s, 'inform', ('1位がゴールしました。あと%d秒で締め切ります。'):format(Config.FinishWait)) end end
        end
    end
    TriggerClientEvent('vvil_race:stop', src, ms)
    finished(src, r, ms)
    stopRun(src)
end)

RegisterNetEvent('vvil_race:quit', function() stopRun(source, '走行をやめました。') end)

-- ===== 対戦 =====
local function openRace(trackId) local r = races[trackId] return r and not r.started and r or nil end

-- 処理の途中で一覧が変わっても困らないように、写しを作ってから回す
local function allRaces() local l = {} for _, r in pairs(races) do l[#l + 1] = r end return l end

local function refund(race, note)
    release(race.uid)
    for _, e in ipairs(race.racers) do pay(e.cid, race.fee, note) end
    for _, b in ipairs(race.bets) do pay(b.cid, b.amount, note:gsub('参加費', '賭け金')) end
end

endRace = function(race)
    if race.over then return end
    race.over = true
    races[race.track.id] = nil
    for s, o in pairs(runs) do
        if o.race == race then runs[s] = nil TriggerClientEvent('vvil_race:stop', s) say(s, 'inform', 'レースが終わりました。') end
    end
    local order = race.order
    if #order == 0 then
        refund(race, '完走者がいないので、参加費を返しました。')
        say(-1, 'inform', ('「%s」のレースは、完走者がいませんでした。'):format(race.track.name))
        return
    end
    release(race.uid)
    local pot = race.fee * #race.racers
    if #race.racers <= 2 or #order == 1 then
        pay(order[1].cid, pot, '優勝賞金')
    else
        local second = math.floor(pot * Config.Split[2])
        pay(order[1].cid, pot - second, '優勝賞金')
        pay(order[2].cid, second, '2位の賞金')
    end
    -- 観客の賭け: 全部の賭け金(NPCの分も)を、当てた人で分ける。当てた人がいなければ全員に返す
    local win, total, hit = order[1].cid, Config.HouseBet * #race.racers, Config.HouseBet
    local any = false
    for _, b in ipairs(race.bets) do
        total = total + b.amount
        if b.on == win then hit, any = hit + b.amount, true end
    end
    for _, b in ipairs(race.bets) do
        if not any then pay(b.cid, b.amount, '当たった人がいないので、賭け金を返しました。')
        elseif b.on == win then pay(b.cid, b.amount / hit * total, 'レースの賭けが当たりました！') end
    end
    local line = {}
    for i, o in ipairs(order) do if i <= 3 then line[i] = ('%d位 %s %s'):format(i, o.name, RaceTime(o.ms)) end end
    say(-1, 'success', ('「%s」結果: %s%s'):format(race.track.name, table.concat(line, '、'), pot > 0 and ('　賞金総額 $' .. pot) or ''), 12000)
end

lib.callback.register('vvil_race:info', function(src, id)
    local t, _, cid = tracks[id], who(src)
    if not t or not cid then return end
    local _, class = driving(src)
    local recs = {}
    for _, c in ipairs(Config.ClassOrder) do
        local r = MySQL.single.await('SELECT name, ms FROM vvil_race_records WHERE track = ? AND class = ? ORDER BY ms LIMIT 1', { id, c })
        if r then recs[#recs + 1] = ('%s: %s %s'):format(c, RaceTime(r.ms), r.name or '???') end
    end
    local mine = class and MySQL.scalar.await('SELECT ms FROM vvil_race_records WHERE track = ? AND class = ? AND citizenid = ?', { id, class, cid })
    local race, view = races[id], nil
    if race then
        view = { started = race.started, fee = race.fee, class = race.class, host = race.host == cid, joined = false, racers = {}, myBet = nil }
        local total, on = Config.HouseBet * #race.racers, {}
        for _, b in ipairs(race.bets) do
            total, on[b.on] = total + b.amount, (on[b.on] or 0) + b.amount
            if b.cid == cid then view.myBet = b.amount end
        end
        for n, e in ipairs(race.racers) do
            if e.cid == cid then view.joined = true end
            view.racers[n] = { n = n, name = e.name, class = e.class, odds = total / (Config.HouseBet + (on[e.cid] or 0)) }
        end
    end
    local goals = {}
    if class then for i, m in ipairs(Config.Medals) do goals[i] = ('%s %s（$%d）'):format(m.label, RaceTime(targetOf(t, class) * m.time), math.floor(prizeOf(t) * m.pay)) end end
    return { class = class, records = recs, mine = mine and RaceTime(mine) or nil, race = view, goals = goals, running = runs[src] ~= nil }
end)

lib.callback.register('vvil_race:solo', function(src, id)
    return guard(src, function()
        local t = tracks[id]
        if not t or runs[src] then return false, 'いまは走れません。' end
        local veh, class = driving(src)
        if not veh or not atStart(src, t) then return false, '車かバイクの運転席に乗って、スタート地点で始めてください。' end
        for _, r in pairs(races) do for _, e in ipairs(r.racers) do if e.src == src then return false, '対戦に参加中です。' end end end
        begin(src, t, veh, class)
        return true
    end)
end)

local function enter(src, race)
    local p, cid, name = who(src)
    if not p or runs[src] then return false, 'いまは参加できません。' end
    local veh, class = driving(src)
    if not veh or not atStart(src, race.track) then return false, '車かバイクの運転席に乗って、スタート地点で参加してください。' end
    if race.class and race.class ~= class then return false, ('このレースは クラス%s だけです。'):format(race.class) end
    if #race.racers >= Config.MaxRacers then return false, '満員です。' end
    for _, r in pairs(races) do for _, e in ipairs(r.racers) do if e.cid == cid then return false, 'もう参加しています。' end end end
    for _, b in ipairs(race.bets) do if b.cid == cid then return false, 'このレースに賭けた人は、参加できません。' end end
    local entry = { src = src, cid = cid, name = name, class = class }
    race.racers[#race.racers + 1] = entry
    if not hold(p, cid, race.uid, race.fee, 'vvil_race:fee') then
        for n, e in ipairs(race.racers) do if e == entry then table.remove(race.racers, n) break end end
        return false, ('参加費の現金 $%d が足りません。'):format(race.fee)
    end
    return true, '参加しました。スタートまで、車に乗って待っていてください。'
end

lib.callback.register('vvil_race:create', function(src, id, fee, sameClass)
    return guard(src, function()
        local t = tracks[id]
        fee = math.floor(tonumber(fee) or -1)
        if not t or fee < 0 or fee > Config.MaxFee then return false, '参加費が正しくありません。' end
        if races[id] then return false, 'このコースでは、もうレースが開かれています。' end
        local _, class = driving(src)
        local _, cid, name = who(src)
        nextUid = nextUid + 1
        local race = { uid = nextUid, track = t, fee = fee, class = sameClass and class or nil, host = cid, racers = {}, bets = {}, order = {}, progress = {}, left = 0 }
        races[id] = race
        local ok, msg = enter(src, race)
        if not ok then races[id] = nil return false, msg end
        say(-1, 'inform', ('%s が「%s」でレースを開きました。参加費 $%d%s。参加・賭けは /race から。'):format(name, t.name, fee, race.class and ('・クラス' .. race.class) or ''), 12000)
        return true, 'レースを開きました。人がそろったら、スタートしてください。'
    end)
end)

lib.callback.register('vvil_race:join', function(src, id)
    return guard(src, function()
        local race = openRace(id)
        if not race then return false, '募集中のレースはありません。' end
        local ok, msg = enter(src, race)
        if ok then for _, e in ipairs(race.racers) do if e.src ~= src then say(e.src, 'inform', ('参加者が増えました（%d人）。'):format(#race.racers)) end end end
        return ok, msg
    end)
end)

lib.callback.register('vvil_race:bet', function(src, id, n, amount)
    return guard(src, function()
        local race = openRace(id)
        local p, cid = who(src)
        amount = math.floor(tonumber(amount) or 0)
        local e = race and race.racers[n]
        if not p or not e then return false, 'もう賭けられません。' end
        if amount < 10 or amount > Config.MaxBet then return false, ('賭け金は $10〜$%d です。'):format(Config.MaxBet) end
        for _, x in ipairs(race.racers) do if x.cid == cid then return false, '走る人は賭けられません。' end end
        for _, b in ipairs(race.bets) do if b.cid == cid then return false, '賭けられるのは、1レースに1回です。' end end
        local bet = { cid = cid, on = e.cid, amount = amount }
        race.bets[#race.bets + 1] = bet
        if not hold(p, cid, race.uid, amount, 'vvil_race:bet') then
            for k, b in ipairs(race.bets) do if b == bet then table.remove(race.bets, k) break end end
            return false, '現金が足りません。'
        end
        return true, ('%s に $%d 賭けました。'):format(e.name, amount)
    end)
end)

lib.callback.register('vvil_race:start', function(src, id)
    return guard(src, function()
        local race = openRace(id)
        local _, cid = who(src)
        if not race or race.host ~= cid then return false, 'スタートできるのは、開いた人だけです。' end
        if #race.racers < 2 then return false, '2人以上そろってから、スタートできます。' end
        local go = {}
        for _, e in ipairs(race.racers) do
            local veh, class = driving(e.src)
            local _, c = who(e.src)
            if not veh or c ~= e.cid or not atStart(e.src, race.track) or (race.class and class ~= race.class) then
                return false, ('%s がスタート地点で車に乗っていません。'):format(e.name)
            end
            go[#go + 1] = { src = e.src, veh = veh, class = class }
        end
        race.started, race.left, race.names = true, #go, {}
        for n, g in ipairs(go) do race.names[n] = g.src end
        for _, g in ipairs(go) do begin(g.src, race.track, g.veh, g.class, race) end
        return true, 'まもなくスタートします！'
    end)
end)

local function cancel(race, why)
    races[race.track.id] = nil
    race.over = true
    refund(race, 'レースが中止になり、参加費を返しました。')
    say(-1, 'inform', ('「%s」のレースは中止になりました。%s'):format(race.track.name, why or ''))
end

lib.callback.register('vvil_race:leave', function(src, id)
    return guard(src, function()
        local race = openRace(id)
        local _, cid = who(src)
        if not race then return false, 'もう取り消せません。' end
        if race.host ~= cid then return false, '取り消せるのは、開いた人だけです。' end
        cancel(race, '（開いた人が取り消し）')
        return true, 'レースを取り消しました。'
    end)
end)

-- 抜けた人: 募集中なら中止、走行中なら棄権
AddEventHandler('playerDropped', function()
    local src = source
    busy[src] = nil
    for _, race in ipairs(allRaces()) do
        if not race.started and not race.over then
            for _, e in ipairs(race.racers) do if e.src == src then cancel(race, '（参加者が抜けました）') break end end
        end
    end
    stopRun(src)
end)

-- 時間切れと、車を降りたままの人を見張る
CreateThread(function()
    while true do
        Wait(2000)
        local now = GetGameTimer()
        local list = {}
        for src, r in pairs(runs) do list[#list + 1] = { src, r } end
        for _, x in ipairs(list) do
            local src, r = x[1], x[2]
            if runs[src] == r and not r.done then
                if driving(src) == r.veh then r.off = nil else r.off = (r.off or 0) + 1 end
                if (r.off or 0) >= 5 then stopRun(src, '車から離れたので、棄権になりました。')
                elseif now - r.startAt > Config.MaxMinutes * 60000 then stopRun(src, '時間切れです。') end
            end
        end
        for _, race in ipairs(allRaces()) do
            if race.started and race.closeAt and now > race.closeAt then endRace(race) end
        end
    end
end)

-- 記録保持者のボーナス(1日1回、ログインしている人に)
CreateThread(function()
    while true do
        Wait(300000)
        if ready then
            local day = os.date('%Y%m%d')
            for _, s in ipairs(GetPlayers()) do
                local src = tonumber(s)
                local p, cid = who(src)
                if p then
                    local n = MySQL.scalar.await([[SELECT COUNT(*) FROM vvil_race_records r WHERE r.citizenid = ? AND r.ms =
                        (SELECT MIN(ms) FROM vvil_race_records x WHERE x.track = r.track AND x.class = r.class)]], { cid }) or 0
                    -- track = 0 は、ボーナスを払った印
                    if n > 0 and MySQL.update.await('INSERT IGNORE INTO vvil_race_daily (day, citizenid, track, paid) VALUES (?, ?, 0, 1)', { day, cid }) == 1 then
                        local amount = math.min(n, Config.RecordBonusMax) * Config.RecordBonus
                        p.Functions.AddMoney('cash', amount, 'vvil_race:record')
                        say(src, 'success', ('コース記録 %d個の保持者ボーナス $%d'):format(n, amount), 9000)
                    end
                end
            end
        end
    end
end)

AddEventHandler('QBCore:Server:PlayerLoaded', function(p)
    local src = p and p.PlayerData and p.PlayerData.source
    if src then SetTimeout(9000, function() if ready then payOwed(src) end end) end
end)

-- ===== コース作り(管理者) =====
lib.addCommand('racetrack', {
    help = 'レースのコース: new 名前 [周回数] / list / delete 番号 / target 番号 倍率(1.0が標準。大きいほど目標タイムが緩い)',
    -- type = 'string' にすると、ox_lib が数字だけの言葉（番号・周回数）を断るので、a と b には付けない
    params = { { name = 'sub', type = 'string' }, { name = 'a', optional = true }, { name = 'b', optional = true } },
    restricted = 'group.admin',
}, function(src, args)
    local id = tonumber(args.a)
    if args.sub == 'new' and args.a and src > 0 then
        TriggerClientEvent('vvil_race:edit', src, args.a:sub(1, 30), math.max(0, math.min(10, math.floor(tonumber(args.b) or 0))))
    elseif args.sub == 'list' then
        local n = 0
        for i, t in pairs(tracks) do n = n + 1 say(src, 'inform', ('%d: %s（%s・%.1fkm・点%d個）'):format(i, t.name, t.laps > 0 and t.laps .. '周' or '片道', t.length / 1000, #t.points), 12000) end
        if n == 0 then say(src, 'inform', 'コースは、まだありません。') end
    elseif args.sub == 'delete' and id and tracks[id] then
        if races[id] then return say(src, 'error', 'レース中のコースは消せません。') end
        MySQL.update.await('DELETE FROM vvil_race_tracks WHERE id = ?', { id })
        MySQL.update.await('DELETE FROM vvil_race_records WHERE track = ?', { id })
        tracks[id] = nil
        publish()
        say(src, 'success', 'コースを消しました。')
    elseif args.sub == 'target' and id and tracks[id] and tonumber(args.b) then
        local f = math.max(0.5, math.min(3.0, tonumber(args.b)))
        MySQL.update.await('UPDATE vvil_race_tracks SET factor = ? WHERE id = ?', { f, id })
        tracks[id].factor = f
        say(src, 'success', ('目標タイムの倍率を %.2f にしました。'):format(f))
    else
        say(src, 'error', '/racetrack new 名前 [周回数] | list | delete 番号 | target 番号 倍率')
    end
end)

lib.callback.register('vvil_race:save', function(src, name, laps, pts)
    if not ready or not IsPlayerAceAllowed(src, 'command.racetrack') then return false, '権限がありません。' end
    if type(name) ~= 'string' or type(pts) ~= 'table' or math.type(laps) ~= 'integer' or laps < 0 or laps > 10 or #pts > 80 then return false, '正しくありません。' end
    if #pts < (laps > 0 and 3 or 2) then return false, '点が足りません（片道は2つ、周回は3つ以上）。' end
    local v = {}
    for i, p in ipairs(pts) do
        if type(p) ~= 'table' or not tonumber(p.x) or not tonumber(p.y) or not tonumber(p.z) then return false, '正しくありません。' end
        v[i] = vec3(p.x + 0.0, p.y + 0.0, p.z + 0.0)
    end
    if lengthOf(v, laps) < 500 then return false, 'コースが短すぎます（500m以上）。' end
    local data = json.encode(pts)
    local id = MySQL.insert.await('INSERT INTO vvil_race_tracks (name, laps, points) VALUES (?, ?, ?)', { name, laps, data })
    if not id then return false, '保存できませんでした。' end
    addTrack({ id = id, name = name, laps = laps, points = data, factor = 1.0 })
    publish()
    return true, ('コース「%s」を保存しました（%d番・%.1fkm）。'):format(name, id, tracks[id].length / 1000)
end)
