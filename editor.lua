-- コース作り: 車で走りながら [E] で点を置く
local editing = false

RegisterNetEvent('vvil_race:edit', function(name, laps)
    if editing then return end
    editing = true
    local pts = {}
    CreateThread(function()
        local function show()
            lib.showTextUI(('コース「%s」(%s)  点 %d個  \n[E] 点を置く  \n[Backspace] 1つ戻す  \n[Enter] 保存  \n[X] やめる'):format(name, laps > 0 and laps .. '周' or '片道', #pts), { position = 'right-center' })
        end
        show()
        while editing do
            Wait(0)
            local ped = PlayerPedId()
            local c = GetEntityCoords(ped)
            DisableControlAction(0, 73, true) DisableControlAction(0, 177, true) DisableControlAction(0, 191, true) DisableControlAction(0, 200, true)
            for i, p in ipairs(pts) do
                if #(c - p) < 250.0 then
                    DrawMarker(1, p.x, p.y, p.z - 1.5, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, Config.Radius * 2, Config.Radius * 2, 4.0, i == 1 and 80 or 255, i == 1 and 220 or 200, 80, 90, false, false, 2, false, nil, nil, false)
                end
                local n = pts[i + 1] or (laps > 0 and #pts > 2 and pts[1]) or nil
                if n then DrawLine(p.x, p.y, p.z + 1.0, n.x, n.y, n.z + 1.0, 255, 200, 40, 220) end
            end
            if IsControlJustPressed(0, 38) then
                if #pts > 0 and #(c - pts[#pts]) < Config.Radius * 2 then lib.notify({ type = 'error', description = '前の点に近すぎます。' })
                elseif #pts >= 80 then lib.notify({ type = 'error', description = '点は80個までです。' })
                else pts[#pts + 1] = c PlaySoundFrontend(-1, 'SELECT', 'HUD_FRONTEND_DEFAULT_SOUNDSET', true) show() end
            elseif IsDisabledControlJustPressed(0, 177) then pts[#pts] = nil show()
            elseif IsDisabledControlJustPressed(0, 73) then editing = false lib.notify({ type = 'inform', description = 'コース作りをやめました。' })
            elseif IsDisabledControlJustPressed(0, 191) then
                local out = {}
                for i, p in ipairs(pts) do out[i] = { x = p.x, y = p.y, z = p.z } end
                local ok, msg = lib.callback.await('vvil_race:save', false, name, laps, out)
                lib.notify({ title = 'レース', type = ok and 'success' or 'error', description = msg, duration = 8000 })
                if ok then editing = false else show() end
            end
        end
        lib.hideTextUI()
    end)
end)
