local Node7Core = exports['node7-core']:GetCoreObject()

local sessions = {}
local purchaseLocks = {}
local databaseReady = false
local HAIR_TABLE = 'node7_barber_hair'

local function debugLog(message)
    if Config.Debug then
        print(('[node7-barbers] %s'):format(tostring(message)))
    end
end

local function notify(src, description, notifyType)
    Node7Core.Functions.Notify(src, {
        title = Config.NotifyTitle,
        description = description,
        type = notifyType or 'info',
        duration = 5000
    })
end

local function clone(value)
    if type(value) ~= 'table' then return value end
    local output = {}
    for key, item in pairs(value) do output[key] = clone(item) end
    return output
end

local function clampNumber(value, minimum, maximum, fallback)
    value = tonumber(value) or tonumber(fallback) or minimum
    if value < minimum then value = minimum end
    if value > maximum then value = maximum end
    return value
end

local function clampInteger(value, minimum, maximum, fallback)
    return math.floor(clampNumber(value, minimum, maximum, fallback))
end

local function findLocation(barberid)
    for _, location in ipairs(Config.BarberLocations or {}) do
        if location.barberid == barberid then return location end
    end
end

local function playerNearLocation(src, location, maximumDistance)
    if not location then return false end

    local ped = GetPlayerPed(src)
    if not ped or ped <= 0 then return false end

    local coords = GetEntityCoords(ped)
    local maximumDistanceSquared = maximumDistance * maximumDistance

    local function nearPoint(point)
        local dx = coords.x - point.x
        local dy = coords.y - point.y
        local dz = coords.z - point.z
        return (dx * dx + dy * dy + dz * dz) <= maximumDistanceSquared
    end

    return nearPoint(location.coords) or nearPoint(location.seat)
end

local function valueToCitizenId(value)
    if type(value) ~= 'table' then return nil end

    local direct = value.citizenid
        or value.citizenId
        or value.CitizenId
        or value.charid
        or value.characterid
        or value.characterId

    if direct ~= nil and tostring(direct) ~= '' then
        return tostring(direct)
    end

    if type(value.PlayerData) == 'table' then
        local nested = valueToCitizenId(value.PlayerData)
        if nested then return nested end
    end

    if type(value.data) == 'table' then
        local nested = valueToCitizenId(value.data)
        if nested then return nested end
    end

    return nil
end

local function getCitizenId(player, src)
    local citizenid = valueToCitizenId(player)
    if citizenid then return citizenid end

    src = tonumber(src)
    if src and Player(src) and Player(src).state then
        local state = Player(src).state
        citizenid = state.citizenid
            or state.node7CitizenId
            or state.node7_citizenid
            or state.charid
            or state.characterid
            or state.characterId

        if citizenid ~= nil and tostring(citizenid) ~= '' then
            return tostring(citizenid)
        end
    end

    local ok, directPlayer = pcall(function()
        return src and Node7Core.Functions.GetPlayer(src) or nil
    end)

    if ok then
        citizenid = valueToCitizenId(directPlayer)
        if citizenid then return citizenid end
    end

    return nil
end

local function getGender(player)
    local charinfo = player and player.PlayerData and player.PlayerData.charinfo or {}
    local gender = charinfo.gender
    if gender == 1 or gender == '1' or gender == 'female' or gender == 'Female' then
        return 'female'
    end
    return 'male'
end

local function hairList(gender)
    return hairs_list and hairs_list[gender] and hairs_list[gender].hair or nil
end

local function sanitizeHair(gender, incoming, fallback)
    local list = hairList(gender)
    if not list then
        return { model = 0, texture = 1, hash = 0, remove = true }
    end

    incoming = type(incoming) == 'table' and incoming or fallback or {}
    fallback = type(fallback) == 'table' and fallback or {}

    local model = clampInteger(incoming.model, 0, #list, fallback.model or 0)
    if model == 0 then
        return { model = 0, texture = 1, hash = 0, remove = true }
    end

    local textures = list[model] or {}
    local texture = clampInteger(incoming.texture, 1, math.max(#textures, 1), fallback.texture or 1)
    local entry = textures[texture]

    if not entry or not tonumber(entry.hash) then
        return { model = 0, texture = 1, hash = 0, remove = true }
    end

    return {
        model = model,
        texture = texture,
        hash = tonumber(entry.hash),
        remove = false
    }
end

local function rowToHair(row)
    if type(row) ~= 'table' then return nil end
    return {
        model = tonumber(row.model) or 0,
        texture = tonumber(row.texture) or 1,
        hash = tonumber(row.component_hash) or 0,
        remove = (tonumber(row.model) or 0) == 0
    }
end

local function getHairData(player, src)
    local citizenid = getCitizenId(player, src)
    if not citizenid then return nil end

    local gender = getGender(player)
    local row = MySQL.single.await(
        ('SELECT `gender`, `model`, `texture`, `component_hash` FROM `%s` WHERE `citizenid` = ? LIMIT 1'):format(HAIR_TABLE),
        { citizenid }
    )

    local persisted = row ~= nil
    local hair = sanitizeHair(gender, persisted and rowToHair(row) or nil, nil)

    return {
        citizenid = citizenid,
        gender = gender,
        hair = hair,
        persisted = persisted
    }
end

local function saveHair(citizenid, gender, hair)
    local query = ([=[
        INSERT INTO `%s` (`citizenid`, `gender`, `model`, `texture`, `component_hash`)
        VALUES (?, ?, ?, ?, ?)
        ON DUPLICATE KEY UPDATE
            `gender` = VALUES(`gender`),
            `model` = VALUES(`model`),
            `texture` = VALUES(`texture`),
            `component_hash` = VALUES(`component_hash`),
            `updated_at` = CURRENT_TIMESTAMP
    ]=]):format(HAIR_TABLE)

    local ok, affectedOrError = pcall(function()
        return MySQL.update.await(query, {
            citizenid,
            gender,
            hair.model,
            hair.texture,
            hair.hash
        })
    end)

    if not ok then
        print(('[node7-barbers] Hair save failed for %s: %s'):format(citizenid, tostring(affectedOrError)))
        return false
    end

    if affectedOrError == nil then
        print(('[node7-barbers] Hair save returned no result for %s.'):format(citizenid))
        return false
    end

    local verified = MySQL.single.await(
        ('SELECT `gender`, `model`, `texture`, `component_hash` FROM `%s` WHERE `citizenid` = ? LIMIT 1'):format(HAIR_TABLE),
        { citizenid }
    )

    local matches = verified ~= nil
        and tostring(verified.gender or '') == tostring(gender)
        and tonumber(verified.model) == tonumber(hair.model)
        and tonumber(verified.texture) == tonumber(hair.texture)
        and tonumber(verified.component_hash) == tonumber(hair.hash)

    if not matches then
        print(('[node7-barbers] Hair verification failed for %s.'):format(citizenid))
    end

    return matches
end

local function newSessionToken(src)
    return ('%s:%s:%s'):format(src, os.time(), math.random(100000, 999999))
end

CreateThread(function()
    while GetResourceState('oxmysql') ~= 'started' do Wait(100) end

    local ok, errorMessage = pcall(function()
        MySQL.query.await(([=[
            CREATE TABLE IF NOT EXISTS `%s` (
                `citizenid` VARCHAR(64) NOT NULL,
                `gender` VARCHAR(8) NOT NULL DEFAULT 'male',
                `model` INT UNSIGNED NOT NULL DEFAULT 0,
                `texture` INT UNSIGNED NOT NULL DEFAULT 1,
                `component_hash` BIGINT UNSIGNED NOT NULL DEFAULT 0,
                `updated_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
                PRIMARY KEY (`citizenid`)
            ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci
        ]=]):format(HAIR_TABLE))

        local componentColumn = MySQL.single.await(
            ("SHOW COLUMNS FROM `%s` LIKE 'component_hash'"):format(HAIR_TABLE)
        )

        if not componentColumn then
            MySQL.query.await(
                ('ALTER TABLE `%s` ADD COLUMN `component_hash` BIGINT UNSIGNED NOT NULL DEFAULT 0 AFTER `texture`'):format(HAIR_TABLE)
            )
        end

        MySQL.query.await(('ALTER TABLE `%s` MODIFY `citizenid` VARCHAR(64) NOT NULL'):format(HAIR_TABLE))
        MySQL.query.await(('ALTER TABLE `%s` MODIFY `component_hash` BIGINT UNSIGNED NOT NULL DEFAULT 0'):format(HAIR_TABLE))
    end)

    if not ok then
        databaseReady = false
        print(('[node7-barbers] Database startup failed: %s'):format(tostring(errorMessage)))
        return
    end

    databaseReady = true
    print('[node7-barbers] Hair-only barber database is ready.')
end)

Node7Core.Functions.CreateCallback('node7-barbers:server:getSavedStyle', function(source, cb)
    if not databaseReady then
        cb({ success = false, message = 'The barber database is still starting.' })
        return
    end

    local player = Node7Core.Functions.GetPlayer(source)
    if not player then
        cb({ success = false, message = 'Your Node7 character is not loaded.' })
        return
    end

    local data = getHairData(player, source)
    if not data then
        cb({ success = false, message = 'The active character ID could not be resolved.' })
        return
    end

    cb({
        success = true,
        citizenid = data.citizenid,
        gender = data.gender,
        style = data.persisted and { hair = clone(data.hair) } or {},
        persisted = { hair = data.persisted }
    })
end)

Node7Core.Functions.CreateCallback('node7-barbers:server:getState', function(source, cb, barberid)
    if not databaseReady then
        cb({ success = false, message = 'The barber database is still starting.' })
        return
    end

    local player = Node7Core.Functions.GetPlayer(source)
    if not player then
        cb({ success = false, message = 'Your Node7 character is not loaded.' })
        return
    end

    local location = findLocation(tostring(barberid or ''))
    if not location or not playerNearLocation(source, location, Config.ServerValidationDistance) then
        cb({ success = false, message = 'Move closer to the barber chair.' })
        return
    end

    local data = getHairData(player, source)
    if not data then
        cb({ success = false, message = 'The barber could not load your saved haircut.' })
        return
    end

    local token = newSessionToken(source)
    sessions[source] = {
        token = token,
        barberid = location.barberid,
        citizenid = data.citizenid,
        expires = os.time() + 900
    }

    cb({
        success = true,
        token = token,
        style = { hair = clone(data.hair) },
        persisted = { hair = data.persisted },
        price = tonumber(Config.BarberCost) or 0,
        money = clone(player.PlayerData.money or {}),
        payments = clone(Config.PaymentMethods or {})
    })
end)

RegisterNetEvent('node7-barbers:server:closeSession', function(token)
    local src = source
    local session = sessions[src]
    if session and session.token == token then
        sessions[src] = nil
    end
end)

RegisterNetEvent('node7-barbers:server:purchase', function(token, paymentMethod, incomingStyle)
    local src = source
    if purchaseLocks[src] then return end
    purchaseLocks[src] = true

    local function finish()
        purchaseLocks[src] = nil
    end

    local function fail(message)
        TriggerClientEvent('node7-barbers:client:purchaseResult', src, false, message)
        finish()
    end

    if not databaseReady then
        fail('The barber database is still starting.')
        return
    end

    local player = Node7Core.Functions.GetPlayer(src)
    local session = sessions[src]
    local method = tostring(paymentMethod or ''):lower()

    if not player then
        fail('Your Node7 character is not loaded.')
        return
    end

    if not session or session.token ~= token or session.expires < os.time() then
        fail('The barber session expired. Reopen the chair.')
        return
    end

    local citizenid = getCitizenId(player, src)
    if not citizenid or tostring(citizenid) ~= tostring(session.citizenid) then
        sessions[src] = nil
        fail('Your active character changed. Reopen the barber chair.')
        return
    end

    local location = findLocation(session.barberid)
    if not playerNearLocation(src, location, Config.ServerValidationDistance) then
        sessions[src] = nil
        fail('You moved too far from the barber chair.')
        return
    end

    if (method ~= 'cash' and method ~= 'bank') or not Config.PaymentMethods[method] then
        fail('Choose an enabled cash or bank payment method.')
        return
    end

    local currentData = getHairData(player, src)
    if not currentData then
        fail('The barber could not load your current haircut.')
        return
    end

    incomingStyle = type(incomingStyle) == 'table' and incomingStyle or {}
    local hair = sanitizeHair(currentData.gender, incomingStyle.hair, currentData.hair)

    local price = math.max(0, math.floor(tonumber(Config.BarberCost) or 0))
    local balance = tonumber(player.Functions.GetMoney(method)) or 0
    if balance < price then
        local label = method == 'bank' and 'bank balance' or 'cash'
        local message = ('You do not have enough %s.'):format(label)
        notify(src, message, 'error')
        fail(message)
        return
    end

    local removed, removeResult = exports['node7-core']:RemovePlayerMoney(
        src,
        method,
        price,
        'node7-barbers-haircut'
    )

    if not removed then
        fail(type(removeResult) == 'string' and removeResult or 'Payment could not be completed.')
        return
    end

    if not saveHair(citizenid, currentData.gender, hair) then
        exports['node7-core']:AddPlayerMoney(src, method, price, 'node7-barbers-refund')
        notify(src, 'The haircut failed to save. Your payment was refunded.', 'error')
        fail('The haircut could not be saved. Your payment was refunded.')
        return
    end

    sessions[src] = nil
    notify(src, ('Haircut purchased for $%d using %s.'):format(price, method), 'success')
    TriggerClientEvent('node7-barbers:client:purchaseResult', src, true, nil, { hair = clone(hair) })
    debugLog(('saved haircut for %s model=%s texture=%s hash=%s'):format(
        citizenid,
        tostring(hair.model),
        tostring(hair.texture),
        tostring(hair.hash)
    ))
    finish()
end)

AddEventHandler('playerDropped', function()
    sessions[source] = nil
    purchaseLocks[source] = nil
end)

AddEventHandler('Node7Core:Server:OnPlayerUnload', function(source)
    source = tonumber(source)
    sessions[source] = nil
    purchaseLocks[source] = nil
end)
