Config = {
    Radius = 12.0,          -- チェックポイントの半径(m)
    StartRange = 25.0,      -- スタート地点の受付の範囲(m)
    Countdown = 5,          -- 秒
    MaxMinutes = 15,        -- これを過ぎた走行は終わりにする
    FinishWait = 60,        -- 対戦: 1位のゴールから、この秒数で締め切る
    MaxFee = 50000,         -- 参加費の上限
    MaxRacers = 8,
    Split = { 0.7, 0.3 },   -- 3人以上のときの1位・2位の取り分(2人なら1位が全部)
    MaxBet = 5000,          -- 観客1人の賭け金の上限(1レース)
    HouseBet = 200,         -- 走る人ひとりひとりに、NPCの観客が賭ける額(少人数でもオッズが付くように)
    -- 車のクラス。目標タイムは、コースの長さ ÷ speed(m/s)
    Classes = {
        S = { label = 'S（スーパー）',   speed = 33 },
        A = { label = 'A（スポーツ）',   speed = 30 },
        B = { label = 'B（マッスル・クーペなど）', speed = 27 },
        C = { label = 'C（ふつうの車）', speed = 24 },
        M = { label = 'M（バイク）',     speed = 30 },
    },
    ClassOrder = { 'S', 'A', 'B', 'C', 'M' },
    Categories = { super = 'S', openwheel = 'S', sports = 'A', muscle = 'B', coupes = 'B', sportsclassics = 'B', motorcycles = 'M' },
    -- タイムアタックの賞金: コース1kmあたり $200 を金として、銀・銅はその割合。1日・1コースにつき、いちばん良いメダルの分まで
    PrizePerKm = 200, PrizeMin = 200, PrizeMax = 1500,
    Medals = {
        { id = 'gold',   label = '金', time = 1.00, pay = 1.0 },
        { id = 'silver', label = '銀', time = 1.15, pay = 0.6 },
        { id = 'bronze', label = '銅', time = 1.35, pay = 0.3 },
    },
    -- 記録保持者のボーナス: 持っている記録(コース×クラス)1つにつき、1日1回
    RecordBonus = 100, RecordBonusMax = 5,
}

-- 走る順番(点の番号の並び)。先頭はスタート地点の次から。周回コースは、最後に1番へ戻る
function RaceSeq(points, laps)
    local seq = {}
    if laps > 0 then
        for _ = 1, laps do
            for i = 2, points do seq[#seq + 1] = i end
            seq[#seq + 1] = 1
        end
    else
        for i = 2, points do seq[#seq + 1] = i end
    end
    return seq
end

function RaceTime(ms)
    ms = math.floor(ms)
    return ('%d:%02d.%03d'):format(ms // 60000, ms // 1000 % 60, ms % 1000)
end
