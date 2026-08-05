local Node7Core = exports['node7-core']:GetCoreObject()
local sessions = {}
local purchaseLocks = {}
local databaseReady = false

local HAIR_TABLE = 'node7_barber_hair'
local BEARD_TABLE = 'node7_barber_beard'
local FACE_TABLE = 'node7_barber_face'

local COSMETIC_RULES = {
    eyes_color = { 1, 14, 1 },
    eyebrows_t = { 1, 24, 1 },
    eyebrows_id = { 1, 25, 1 },
    eyebrows_c1 = { 0, 63, 0 },
    eyebrows_op = { 0, 100, 100 }
}

local function dbQuery(query, params)
    return exports.oxmysql:query_async(query, params or {})
end

local function dbSingle(query, params)
    local rows = dbQuery(query, params)
    return type(rows) == 'table' and rows[1] or nil
end

local function debugLog(message)
    if Config.Debug then print(('[node7-barbers] %s'):format(tostring(message))) end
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
    for _, location in ipairs(Config.BarberLocations) do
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

local function getCitizenId(player)
    return player and player.PlayerData and player.PlayerData.citizenid or nil
end

local function getGender(player)
    local charinfo = player and player.PlayerData and player.PlayerData.charinfo or {}
    local gender = charinfo.gender
    if gender == 1 or gender == '1' or gender == 'female' or gender == 'Female' then return 'female' end
    return 'male'
end

local function categoryList(gender, category)
    return hairs_list and hairs_list[gender] and hairs_list[gender][category] or nil
end

local function sanitizeSelection(gender, category, incoming, fallback)
    local list = categoryList(gender, category)
    if not list then return { model = 0, texture = 1, hash = 0, remove = true } end

    incoming = type(incoming) == 'table' and incoming or fallback or {}
    local model = clampInteger(incoming.model, 0, #list, fallback and fallback.model or 0)
    if model == 0 then return { model = 0, texture = 1, hash = 0, remove = true } end

    local textures = list[model] or {}
    local texture = clampInteger(incoming.texture, 1, math.max(#textures, 1), fallback and fallback.texture or 1)
    local entry = textures[texture]
    if not entry or not tonumber(entry.hash) then return { model = 0, texture = 1, hash = 0, remove = true } end

    return {
        model = model,
        texture = texture,
        hash = tonumber(entry.hash),
        remove = false
    }
end

local function rowToSelection(row)
    if type(row) ~= 'table' then return nil end
    return {
        model = tonumber(row.model) or 0,
        texture = tonumber(row.texture) or 1,
        hash = tonumber(row.component_hash) or 0,
        remove = (tonumber(row.model) or 0) == 0
    }
end

local function sanitizeFeatures(incoming, fallback)
    local normalized = {}
    incoming = type(incoming) == 'table' and incoming or {}
    fallback = type(fallback) == 'table' and fallback or {}
    for feature in pairs(Node7BarberFeatures or {}) do
        normalized[feature] = clampInteger(
            incoming[feature],
            tonumber(Config.FeatureMinimum) or -100,
            tonumber(Config.FeatureMaximum) or 100,
            fallback[feature] or 0
        )
    end
    return normalized
end

local function sanitizeCosmetics(incoming, fallback)
    incoming = type(incoming) == 'table' and incoming or {}
    fallback = type(fallback) == 'table' and fallback or {}
    local normalized = {}
    for key, rule in pairs(COSMETIC_RULES) do
        normalized[key] = clampInteger(incoming[key], rule[1], rule[2], fallback[key] or rule[3])
    end
    return normalized
end

local function mergeCosmetics(skin, cosmetics)
    local output = type(skin) == 'table' and clone(skin) or {}
    for key, value in pairs(sanitizeCosmetics(cosmetics, output)) do output[key] = value end
    return output
end

local function mergeFeatures(skin, features)
    local output = type(skin) == 'table' and clone(skin) or {}
    for feature, value in pairs(sanitizeFeatures(features, output)) do
        output[feature] = value
    end
    return output
end

local function defaultSkin(gender)
    return mergeCosmetics(mergeFeatures({
        sex = gender == 'female' and 2 or 1,
        model = gender == 'female' and 'mp_female' or 'mp_male',
        head = 1,
        skin_tone = 1,
        body_size = 1,
        body_waist = 11,
        chest_size = 6,
        height = 100
    }, {}), {})
end

local function getAppearanceSkin(citizenid, gender)
    if GetResourceState('node7-appearance') ~= 'started' then
        return defaultSkin(gender), false
    end

    local ok, skin = pcall(function()
        return exports['node7-appearance']:GetSkin(citizenid)
    end)
    if ok and type(skin) == 'table' then
        return mergeFeatures(skin, skin), true
    end
    return defaultSkin(gender), false
end

local function saveAppearanceSkin(citizenid, skin)
    if GetResourceState('node7-appearance') ~= 'started' then
        return false, 'node7-appearance is not started'
    end

    local ok, saved, normalized = pcall(function()
        return exports['node7-appearance']:SaveSkin(citizenid, skin)
    end)
    if not ok then return false, tostring(saved) end
    if saved ~= true then return false, tostring(normalized or 'appearance save rejected') end
    return true, type(normalized) == 'table' and normalized or skin
end

local function upsertHair(citizenid, gender, hair)
    local ok = pcall(function()
        dbQuery(([=[
            INSERT INTO `%s` (`citizenid`, `gender`, `model`, `texture`, `component_hash`)
            VALUES (?, ?, ?, ?, ?)
            ON DUPLICATE KEY UPDATE
                `gender` = VALUES(`gender`),
                `model` = VALUES(`model`),
                `texture` = VALUES(`texture`),
                `component_hash` = VALUES(`component_hash`),
                `updated_at` = CURRENT_TIMESTAMP
        ]=]):format(HAIR_TABLE), { citizenid, gender, hair.model, hair.texture, hair.hash })
    end)
    if not ok then return false end

    local row = dbSingle(('SELECT `gender`, `model`, `texture`, `component_hash` FROM `%s` WHERE `citizenid` = ? LIMIT 1'):format(HAIR_TABLE), { citizenid })
    return row ~= nil
        and tostring(row.gender or '') == tostring(gender)
        and tonumber(row.model) == tonumber(hair.model)
        and tonumber(row.texture) == tonumber(hair.texture)
        and tonumber(row.component_hash) == tonumber(hair.hash)
end

local function upsertBeard(citizenid, beard)
    local ok = pcall(function()
        dbQuery(([=[
            INSERT INTO `%s` (`citizenid`, `model`, `texture`, `component_hash`)
            VALUES (?, ?, ?, ?)
            ON DUPLICATE KEY UPDATE
                `model` = VALUES(`model`),
                `texture` = VALUES(`texture`),
                `component_hash` = VALUES(`component_hash`),
                `updated_at` = CURRENT_TIMESTAMP
        ]=]):format(BEARD_TABLE), { citizenid, beard.model, beard.texture, beard.hash })
    end)
    if not ok then return false end

    -- Beard has its own table and is verified independently from hair.
    local row = dbSingle(('SELECT `model`, `texture`, `component_hash` FROM `%s` WHERE `citizenid` = ? LIMIT 1'):format(BEARD_TABLE), { citizenid })
    return row ~= nil
        and tonumber(row.model) == tonumber(beard.model)
        and tonumber(row.texture) == tonumber(beard.texture)
        and tonumber(row.component_hash) == tonumber(beard.hash)
end

local function upsertFace(citizenid, features, cosmetics)
    local combined = clone(features)
    for key, value in pairs(cosmetics or {}) do combined[key] = value end
    local encoded = json.encode(combined)
    local ok = pcall(function()
        dbQuery(([=[
            INSERT INTO `%s` (`citizenid`, `features`)
            VALUES (?, ?)
            ON DUPLICATE KEY UPDATE
                `features` = VALUES(`features`),
                `updated_at` = CURRENT_TIMESTAMP
        ]=]):format(FACE_TABLE), { citizenid, encoded })
    end)
    if not ok then return false end

    local row = dbSingle(('SELECT `features` FROM `%s` WHERE `citizenid` = ? LIMIT 1'):format(FACE_TABLE), { citizenid })
    if not row or type(row.features) ~= 'string' then return false end
    local decodedOk, decoded = pcall(json.decode, row.features)
    if not decodedOk or type(decoded) ~= 'table' then return false end
    for feature, value in pairs(combined) do
        if tonumber(decoded[feature]) ~= tonumber(value) then return false end
    end
    return true
end

local function upsertBarberData(citizenid, gender, hair, beard, features, cosmetics)
    local hairSaved = upsertHair(citizenid, gender, hair)
    local beardSaved = upsertBeard(citizenid, beard)
    local faceSaved = upsertFace(citizenid, features, cosmetics)
    return hairSaved and beardSaved and faceSaved, {
        hair = hairSaved,
        beard = beardSaved,
        face = faceSaved
    }
end

local function readFaceFeatures(citizenid)
    local row = dbSingle(('SELECT `features` FROM `%s` WHERE `citizenid` = ? LIMIT 1'):format(FACE_TABLE), { citizenid })
    if not row or not row.features then return nil end
    local ok, decoded = pcall(json.decode, row.features)
    return ok and type(decoded) == 'table' and decoded or nil
end

local function getOrCreateData(player)
    local citizenid = getCitizenId(player)
    if not citizenid then return nil end

    local gender = getGender(player)
    local appearanceSkin = getAppearanceSkin(citizenid, gender)
    local faceData = readFaceFeatures(citizenid)
    local features = sanitizeFeatures(faceData or appearanceSkin, appearanceSkin)
    local cosmetics = sanitizeCosmetics(faceData or appearanceSkin, appearanceSkin)
    local skin = mergeCosmetics(mergeFeatures(appearanceSkin, features), cosmetics)

    local hairRow = dbSingle(('SELECT `model`, `texture`, `component_hash`, `gender` FROM `%s` WHERE `citizenid` = ? LIMIT 1'):format(HAIR_TABLE), { citizenid })
    local beardRow = dbSingle(('SELECT `model`, `texture`, `component_hash` FROM `%s` WHERE `citizenid` = ? LIMIT 1'):format(BEARD_TABLE), { citizenid })

    local hairFallback = type(skin.hair) == 'table' and skin.hair or { model = 0, texture = 1 }
    local beardFallback = type(skin.beard) == 'table' and skin.beard or { model = 0, texture = 1 }
    local hair = sanitizeSelection(gender, 'hair', hairRow and rowToSelection(hairRow) or hairFallback, hairFallback)
    local beard = gender == 'male'
        and sanitizeSelection(gender, 'beard', beardRow and rowToSelection(beardRow) or beardFallback, beardFallback)
        or { model = 0, texture = 1, hash = 0, remove = true }

    if not hairRow or not beardRow or not faceData then
        if not upsertBarberData(citizenid, gender, hair, beard, features, cosmetics) then return nil end
    end

    skin.hair = clone(hair)
    skin.beard = clone(beard)

    return {
        style = { hair = hair, beard = beard },
        features = features,
        cosmetics = cosmetics,
        skin = skin
    }
end

local function newSessionToken(src)
    return ('%d:%d:%d'):format(src, os.time(), math.random(100000, 999999))
end

CreateThread(function()
    while GetResourceState('oxmysql') ~= 'started' do Wait(100) end

    local ok, errorMessage = pcall(function()
        dbQuery(([=[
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

        dbQuery(([=[
            CREATE TABLE IF NOT EXISTS `%s` (
                `citizenid` VARCHAR(64) NOT NULL,
                `model` INT UNSIGNED NOT NULL DEFAULT 0,
                `texture` INT UNSIGNED NOT NULL DEFAULT 1,
                `component_hash` BIGINT UNSIGNED NOT NULL DEFAULT 0,
                `updated_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
                PRIMARY KEY (`citizenid`)
            ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci
        ]=]):format(BEARD_TABLE))

        dbQuery(([=[
            CREATE TABLE IF NOT EXISTS `%s` (
                `citizenid` VARCHAR(64) NOT NULL,
                `features` LONGTEXT NOT NULL,
                `updated_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
                PRIMARY KEY (`citizenid`)
            ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci
        ]=]):format(FACE_TABLE))
    end)

    if not ok then
        databaseReady = false
        print(('[node7-barbers] Database startup failed: %s'):format(tostring(errorMessage)))
        return
    end

    databaseReady = true
    print('[node7-barbers] Hair, beard, and facial feature database tables are ready.')
end)

Node7Core.Functions.CreateCallback('node7-barbers:server:getSavedStyle', function(source, cb)
    if not databaseReady then cb({ success = false, message = 'The barber database is still starting.' }); return end
    local player = Node7Core.Functions.GetPlayer(source)
    if not player then cb({ success = false }); return end
    local data = getOrCreateData(player)
    cb({
        success = type(data) == 'table',
        style = data and data.style or nil,
        features = data and data.features or nil,
        cosmetics = data and data.cosmetics or nil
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

    local data = getOrCreateData(player)
    if not data then
        cb({ success = false, message = 'The barber database could not load your saved hair, beard, or face.' })
        return
    end

    local token = newSessionToken(source)
    sessions[source] = { token = token, barberid = location.barberid, expires = os.time() + 900 }

    cb({
        success = true,
        token = token,
        style = data.style,
        skin = data.skin,
        features = data.features,
        cosmetics = data.cosmetics,
        price = tonumber(Config.BarberCost) or 0,
        money = clone(player.PlayerData.money or {}),
        payments = clone(Config.PaymentMethods or {})
    })
end)

RegisterNetEvent('node7-barbers:server:closeSession', function(token)
    local src = source
    local session = sessions[src]
    if session and session.token == token then sessions[src] = nil end
end)

RegisterNetEvent('node7-barbers:server:purchase', function(token, paymentMethod, incomingStyle, incomingFeatures, incomingCosmetics)
    local src = source
    if purchaseLocks[src] then return end
    purchaseLocks[src] = true

    local function finish() purchaseLocks[src] = nil end
    local function fail(message)
        TriggerClientEvent('node7-barbers:client:purchaseResult', src, false, message)
        finish()
    end

    if not databaseReady then fail('The barber database is still starting.'); return end

    local player = Node7Core.Functions.GetPlayer(src)
    local session = sessions[src]
    local method = tostring(paymentMethod or ''):lower()

    if not player then fail('Your Node7 character is not loaded.'); return end
    if not session or session.token ~= token or session.expires < os.time() then
        fail('The barber session expired. Reopen the chair.')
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

    local currentData = getOrCreateData(player)
    if not currentData then fail('The barber could not load your current appearance.'); return end

    local gender = getGender(player)
    incomingStyle = type(incomingStyle) == 'table' and incomingStyle or {}
    local hair = sanitizeSelection(gender, 'hair', incomingStyle.hair, currentData.style.hair)
    local beard = gender == 'male'
        and sanitizeSelection(gender, 'beard', incomingStyle.beard, currentData.style.beard)
        or { model = 0, texture = 1, hash = 0, remove = true }
    local features = sanitizeFeatures(incomingFeatures, currentData.features)
    local cosmetics = sanitizeCosmetics(incomingCosmetics, currentData.cosmetics)

    local price = math.max(0, math.floor(tonumber(Config.BarberCost) or 0))
    local balance = tonumber(player.Functions.GetMoney(method)) or 0
    if balance < price then
        local label = method == 'bank' and 'bank balance' or 'cash'
        local message = ('You do not have enough %s.'):format(label)
        notify(src, message, 'error')
        fail(message)
        return
    end

    local removed, removeResult = exports['node7-core']:RemovePlayerMoney(src, method, price, 'node7-barbers-purchase')
    if not removed then
        fail(type(removeResult) == 'string' and removeResult or 'Payment could not be completed.')
        return
    end

    local citizenid = getCitizenId(player)
    local originalSkin = clone(currentData.skin)
    local mergedSkin = mergeCosmetics(mergeFeatures(currentData.skin, features), cosmetics)
    mergedSkin.hair = clone(hair)
    mergedSkin.beard = clone(beard)

    local appearanceSaved, savedSkinOrError = saveAppearanceSkin(citizenid, mergedSkin)
    if not appearanceSaved then
        exports['node7-core']:AddPlayerMoney(src, method, price, 'node7-barbers-refund')
        notify(src, 'Appearance save failed. Your payment was refunded.', 'error')
        fail('Appearance could not be saved. Your payment was refunded.')
        return
    end

    local saved, saveState = upsertBarberData(citizenid, gender, hair, beard, features, cosmetics)
    if not saved then
        -- Restore every barber-owned row and the appearance skin before refunding.
        upsertBarberData(
            citizenid,
            gender,
            currentData.style.hair,
            currentData.style.beard,
            currentData.features,
            currentData.cosmetics
        )
        saveAppearanceSkin(citizenid, originalSkin)
        exports['node7-core']:AddPlayerMoney(src, method, price, 'node7-barbers-refund')

        local failed = {}
        if not saveState or not saveState.hair then failed[#failed + 1] = 'hair' end
        if not saveState or not saveState.beard then failed[#failed + 1] = 'beard' end
        if not saveState or not saveState.face then failed[#failed + 1] = 'face' end
        local failedLabel = #failed > 0 and table.concat(failed, ', ') or 'barber data'

        notify(src, ('%s failed to save. Your payment was refunded.'):format(failedLabel), 'error')
        fail(('%s could not be saved. Your payment was refunded.'):format(failedLabel))
        return
    end

    sessions[src] = nil
    local style = { hair = hair, beard = beard }
    local savedSkin = type(savedSkinOrError) == 'table' and savedSkinOrError or mergedSkin
    notify(src, ('Barber service purchased for $%d using %s.'):format(price, method), 'success')
    TriggerClientEvent('node7-barbers:client:purchaseResult', src, true, nil, style, savedSkin)
    debugLog(('saved hair, beard, and face for %s'):format(citizenid))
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
