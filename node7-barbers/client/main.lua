local Node7Core = exports['node7-core']:GetCoreObject()

Node7Barbers = Node7Barbers or {}
Node7Barbers.PlayerLoaded = false

local activeSession = false
local openingSession = false
local purchasePending = false
local currentLocation = nil
local sessionToken = nil
local originalStyle = nil
local workingStyle = nil
local originalSkin = nil
local workingSkin = nil
local camera = nil
local lighting = nil
local promptNames = {}
local blips = {}
local savedStyleCache = nil
local savedFeaturesCache = nil
local reapplyRevision = 0
local reapplyingSaved = false
local beardRestoreRevision = 0
local beardDataRequestPending = false
local queuePermanentBeardRestore

local HAIR_CATEGORY = 0x864B03AE
local BEARD_CATEGORY = 0xF8016BCA
local EYES_CATEGORY = 0xEA24B45E
local eyebrowTextureId = -1

local function debugLog(message)
    if Config.Debug then
        print(('[node7-barbers] %s'):format(tostring(message)))
    end
end

local function notify(description, notifyType)
    Node7Core.Functions.Notify({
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

local function isNearLocation(location, maximumDistance)
    if not location then return false end
    local coords = GetEntityCoords(PlayerPedId())
    local dx = coords.x - location.coords.x
    local dy = coords.y - location.coords.y
    local dz = coords.z - location.coords.z
    return (dx * dx + dy * dy + dz * dz) <= (maximumDistance * maximumDistance)
end

local function nativeHasPedComponentLoaded(ped)
    local loaded = Citizen.InvokeNative(0xA0BC8FAED8CFEB3C, ped)
    return loaded == true or loaded == 1
end

local function nativeUpdatePedVariation(ped)
    Citizen.InvokeNative(0x704C908E9C405136, ped)
    Citizen.InvokeNative(0xCC8CA3E88256E58F, ped, false, true, true, true, false)
    Citizen.InvokeNative(0xAAB86462966168CE, ped, true)

    local timeout = GetGameTimer() + 2500
    while DoesEntityExist(ped) and not nativeHasPedComponentLoaded(ped) and GetGameTimer() < timeout do
        Wait(0)
    end
end

local function refreshFace(ped)
    Citizen.InvokeNative(0xCC8CA3E88256E58F, ped, false, true, true, true, false)
    Citizen.InvokeNative(0xAAB86462966168CE, ped, true)
end

local function getGender()
    return IsPedMale(PlayerPedId()) and 'male' or 'female'
end

local function getCategoryList(gender, category)
    return hairs_list
        and hairs_list[gender]
        and hairs_list[gender][category]
        or nil
end

local function sanitizeSelection(gender, category, selection)
    local list = getCategoryList(gender, category)
    if not list then return nil end

    selection = type(selection) == 'table' and selection or {}
    local model = clampInteger(selection.model, 0, #list, 0)
    if model == 0 then
        return { model = 0, texture = 1, hash = 0, remove = true }
    end

    local textures = list[model] or {}
    local texture = clampInteger(selection.texture, 1, math.max(#textures, 1), 1)
    local entry = textures[texture]
    if not entry or not tonumber(entry.hash) then return nil end

    return {
        model = model,
        texture = texture,
        hash = tonumber(entry.hash),
        remove = false
    }
end

-- This deliberately matches the supplied RSG barber component flow:
-- equip with D3A7B003ED343FD9; only use D710A5007C2AC539 for None.
-- Keep the final ApplyShopItemToPed flag true. RedM MP shop items,
-- including facial hair, require the normal shop-item commit path.
local function applyNativeCategory(category, selection, skipVariation, immediate)
    local ped = PlayerPedId()
    if not DoesEntityExist(ped) then return false end

    local gender = IsPedMale(ped) and 'male' or 'female'
    if category == 'beard' and gender ~= 'male' then return false end

    local normalized = sanitizeSelection(gender, category, selection)
    if not normalized then return false end

    if normalized.model == 0 then
        Citizen.InvokeNative(
            0xD710A5007C2AC539,
            ped,
            category == 'hair' and HAIR_CATEGORY or BEARD_CATEGORY,
            0
        )
    else
        -- The first flag is the immediate apply mode. Permanent beard restores
        -- must use it because they intentionally do not run a full MetaPed
        -- variation refresh afterward (that refresh is what lets masks remove it).
        Citizen.InvokeNative(
            0xD3A7B003ED343FD9,
            ped,
            normalized.hash,
            immediate == true,
            true,
            true
        )
    end

    if not skipVariation then
        nativeUpdatePedVariation(ped)
    end

    return true, normalized
end

local function setNativeComponent(ped, componentHash, deferVariation)
    componentHash = tonumber(componentHash)
    if not componentHash or componentHash == 0 then return false end

    local ok, errorMessage = pcall(function()
        local categoryHash = Citizen.InvokeNative(0x5FF9A878C3D115B8, componentHash, not IsPedMale(ped), true)
        if categoryHash and categoryHash ~= 0 then
            Citizen.InvokeNative(0x59BD177A1A48600A, ped, categoryHash)
        end
        Citizen.InvokeNative(0xD3A7B003ED343FD9, ped, componentHash, false, true, true)
        if not deferVariation then nativeUpdatePedVariation(ped) end
    end)

    if not ok then debugLog(('component apply failed: %s'):format(tostring(errorMessage))) end
    return ok
end

local function applyEyeColor(value, deferVariation)
    local ped = PlayerPedId()
    if not DoesEntityExist(ped) then return false end

    local gender = IsPedMale(ped) and 'male' or 'female'
    local list = Node7BarberCosmetics and Node7BarberCosmetics.eyes and Node7BarberCosmetics.eyes[gender] or nil
    if not list or #list == 0 then return false end

    local normalized = clampInteger(value, 1, #list, 1)
    Citizen.InvokeNative(0xD710A5007C2AC539, ped, EYES_CATEGORY, 0)
    local applied = setNativeComponent(ped, list[normalized], true)
    if applied and not deferVariation then nativeUpdatePedVariation(ped) end
    return applied, normalized
end

local function releaseEyebrowTexture()
    if eyebrowTextureId == -1 then return end
    Citizen.InvokeNative(0xB63B9178D0F58D82, eyebrowTextureId)
    Citizen.InvokeNative(0x6BEFAA907B076859, eyebrowTextureId)
    eyebrowTextureId = -1
end

-- Uses the original working RedM overlay flow from the supplied RSG barber.
-- The UI only changes these values; the native texture stack applies them.
local function applyEyebrows(skin)
    local ped = PlayerPedId()
    if not DoesEntityExist(ped) then return false end
    if type(overlays_info) ~= 'table' or type(overlays_info.eyebrows) ~= 'table' then return false end
    if type(color_palettes) ~= 'table' or type(texture_types) ~= 'table' then return false end

    local style = clampInteger(skin and skin.eyebrows_t, 1, #overlays_info.eyebrows, 1)
    local paletteIndex = clampInteger(skin and skin.eyebrows_id, 1, #color_palettes, 1)
    local color = clampInteger(skin and skin.eyebrows_c1, 0, 63, 0)
    local opacity = clampInteger(skin and skin.eyebrows_op, 0, 100, 100)
    local textureSettings = texture_types[IsPedMale(ped) and 'male' or 'female']
    local overlayData = overlays_info.eyebrows[style]
    local paletteData = color_palettes[paletteIndex]

    if not textureSettings or not overlayData or not paletteData then return false end

    local ok, errorMessage = pcall(function()
        releaseEyebrowTexture()

        eyebrowTextureId = Citizen.InvokeNative(
            0xC5E7204F322E49EB,
            textureSettings.albedo,
            textureSettings.normal,
            textureSettings.material
        )

        if eyebrowTextureId == nil or eyebrowTextureId == -1 then
            error('unable to create head overlay texture')
        end

        local overlayId = Citizen.InvokeNative(
            0x86BB5FF45F193A02,
            eyebrowTextureId,
            overlayData.id,
            0,
            0,
            0,
            1.0,
            0
        )

        Citizen.InvokeNative(0x1ED8588524AC9BE1, eyebrowTextureId, overlayId, paletteData[1])
        Citizen.InvokeNative(0x2DF59FFE6FFD6044, eyebrowTextureId, overlayId, color, 0, 0)
        Citizen.InvokeNative(0x3329AAE2882FC8E4, eyebrowTextureId, overlayId, 0)
        Citizen.InvokeNative(0x6C76BC24F8BB709A, eyebrowTextureId, overlayId, opacity / 100.0)

        local timeout = GetGameTimer() + 5000
        while not Citizen.InvokeNative(0x31DC8D3F216D8509, eyebrowTextureId) do
            if GetGameTimer() >= timeout then error('eyebrow texture loading timed out') end
            Wait(0)
        end

        Citizen.InvokeNative(0x92DAABA2C1C10B0E, eyebrowTextureId)
        Citizen.InvokeNative(0x8472A1789478F82F, eyebrowTextureId)
        Citizen.InvokeNative(0x0B46E25761519058, ped, GetHashKey('heads'), eyebrowTextureId)
        Citizen.InvokeNative(0xCC8CA3E88256E58F, ped, 0, 1, 1, 1, false)
    end)

    if not ok then
        debugLog(('eyebrow native apply failed: %s'):format(tostring(errorMessage)))
        releaseEyebrowTexture()
        return false
    end

    return true, {
        eyebrows_t = style,
        eyebrows_id = paletteIndex,
        eyebrows_c1 = color,
        eyebrows_op = opacity
    }
end

local function applyCosmetics(skin)
    skin = type(skin) == 'table' and skin or {}
    local eyesApplied = applyEyeColor(skin.eyes_color or 1, true)
    if eyesApplied then nativeUpdatePedVariation(PlayerPedId()) end
    local browsApplied = applyEyebrows(skin)
    return eyesApplied == true or browsApplied == true
end

local function applyFeature(feature, value, deferRefresh)
    local featureHash = Node7BarberFeatures and Node7BarberFeatures[feature]
    if not featureHash then return false end

    local ped = PlayerPedId()
    if not DoesEntityExist(ped) then return false end

    local normalized = clampInteger(
        value,
        tonumber(Config.FeatureMinimum) or -100,
        tonumber(Config.FeatureMaximum) or 100,
        0
    )

    Citizen.InvokeNative(0x5653AB26C82938CF, ped, featureHash, normalized / 100.0)
    if not deferRefresh then refreshFace(ped) end
    return true, normalized
end

local function applyFaceMorphs(skin)
    if type(skin) ~= 'table' then return false end
    local applied = false
    for feature in pairs(Node7BarberFeatures or {}) do
        if skin[feature] ~= nil then
            local success = applyFeature(feature, skin[feature], true)
            applied = applied or success == true
        end
    end
    if applied then refreshFace(PlayerPedId()) end
    return applied
end

local function applyFeatureSet(skin)
    local applied = applyFaceMorphs(skin)
    local cosmeticsApplied = applyCosmetics(skin)
    return applied or cosmeticsApplied
end

local function applyStyle(style, beardLastNoRefresh)
    if type(style) ~= 'table' then return false end

    local hairOk = applyNativeCategory('hair', style.hair)
    Wait(75)

    local beardOk = true
    if IsPedMale(PlayerPedId()) then
        beardOk = applyNativeCategory('beard', style.beard, beardLastNoRefresh == true)
    end

    return hairOk == true and beardOk == true
end

-- Deterministic RedM head rebuild order:
-- face morphs + eyes, hair, eyebrow overlay, then beard as the absolute final
-- component. Nothing is allowed to refresh MetaPed after the final beard equip.
local function applyBarberState(style, skin)
    local applied = false
    local ped = PlayerPedId()

    if type(skin) == 'table' then
        applied = applyFaceMorphs(skin) == true or applied
        local eyesApplied = applyEyeColor(skin.eyes_color or 1, true)
        applied = eyesApplied == true or applied
        Wait(35)
    end

    if type(style) == 'table' then
        -- Hair may refresh MetaPed, so apply it before overlays and beard.
        applied = applyNativeCategory('hair', style.hair) == true or applied
    elseif type(skin) == 'table' then
        nativeUpdatePedVariation(ped)
    end

    if type(skin) == 'table' then
        -- Eyebrow overlay performs its own head refresh and must happen before beard.
        applied = applyEyebrows(skin) == true or applied
        Wait(50)
    end

    if type(style) == 'table' and IsPedMale(ped) then
        -- Beard is last and intentionally does not call nativeUpdatePedVariation.
        -- This prevents masks/bandanas from immediately removing it again.
        applied = applyNativeCategory('beard', style.beard, true, true) == true or applied
    end

    return applied
end

local function getSavedBeardSelection()
    if not IsPedMale(PlayerPedId()) then return nil end
    if type(savedStyleCache) ~= 'table' or type(savedStyleCache.beard) ~= 'table' then return nil end

    local beard = savedStyleCache.beard
    if tonumber(beard.model) == nil or tonumber(beard.model) <= 0 then return nil end
    if tonumber(beard.hash) == nil or tonumber(beard.hash) == 0 then return nil end
    return beard
end

local function applySavedBeardNow(_, commitVariation)
    if activeSession or openingSession then return false end

    local beard = getSavedBeardSelection()
    if not beard then return false end

    local ped = PlayerPedId()
    if not DoesEntityExist(ped) or not IsPedMale(ped) then return false end

    local componentHash = tonumber(beard.hash)
    if not componentHash or componentHash == 0 then return false end

    local ok, errorMessage = pcall(function()
        -- Do not remove the beard category first. If the follow-up apply is delayed
        -- or rejected, force-removing the category leaves the player permanently bald.
        local categoryHash = Citizen.InvokeNative(0x5FF9A878C3D115B8, componentHash, false, true)
        if categoryHash and categoryHash ~= 0 then
            Citizen.InvokeNative(0x59BD177A1A48600A, ped, categoryHash)
        end

        -- Queue the saved paid beard with the normal RedM MP shop-item flags.
        Citizen.InvokeNative(0xD3A7B003ED343FD9, ped, componentHash, false, true, true)
    end)

    if not ok then
        debugLog(('saved beard prepare failed: %s'):format(tostring(errorMessage)))
        return false
    end

    if commitVariation then
        nativeUpdatePedVariation(ped)
    end

    local finalOk, finalError = pcall(function()
        -- Reassert the beard as the final component. No variation refresh follows.
        Citizen.InvokeNative(0xD3A7B003ED343FD9, ped, componentHash, true, true, true)
    end)

    if not finalOk then
        debugLog(('saved beard final apply failed: %s'):format(tostring(finalError)))
        return false
    end

    return true
end

local function requestSavedBarberDataForBeard()
    if beardDataRequestPending or activeSession or openingSession then return end
    if not Node7Barbers.PlayerLoaded then return end

    beardDataRequestPending = true
    Node7Core.Functions.TriggerCallback('node7-barbers:server:getSavedStyle', function(result)
        beardDataRequestPending = false
        if not Node7Barbers.PlayerLoaded or activeSession or openingSession then return end
        if not result or not result.success then return end

        local savedData = clone(result.features or {})
        for key, value in pairs(result.cosmetics or {}) do savedData[key] = value end
        if type(result.style) == 'table' then savedStyleCache = clone(result.style) end
        if type(savedData) == 'table' then savedFeaturesCache = clone(savedData) end
        applySavedBeardNow(true, true)
    end)
end

local function restoreSavedBeard(delay, revision, forceReplace, commitVariation)
    CreateThread(function()
        Wait(delay or 0)
        if revision and revision ~= beardRestoreRevision then return end
        if applySavedBeardNow(forceReplace, commitVariation) then return end
        if getSavedBeardSelection() == nil then requestSavedBarberDataForBeard() end
    end)
end

local function cacheSavedBarberData(style, features)
    if type(style) == 'table' then savedStyleCache = clone(style) end
    if type(features) == 'table' then savedFeaturesCache = clone(features) end
end

local function reapplySavedBarberData(delay)
    reapplyRevision = reapplyRevision + 1
    local revision = reapplyRevision

    CreateThread(function()
        Wait(delay or 0)
        if revision ~= reapplyRevision then return end
        if reapplyingSaved or activeSession or openingSession then return end
        if not Node7Barbers.PlayerLoaded then return end
        if type(savedStyleCache) ~= 'table' and type(savedFeaturesCache) ~= 'table' then return end

        reapplyingSaved = true
        local ok, errorMessage = pcall(function()
            applyBarberState(savedStyleCache, savedFeaturesCache)
            Wait(100)
        end)
        reapplyingSaved = false
        if not ok then debugLog(('saved barber reapply failed: %s'):format(tostring(errorMessage))) end
    end)
end

local function buildCatalogMetadata(gender)
    local output = {}
    for _, category in ipairs({ 'hair', 'beard' }) do
        local list = getCategoryList(gender, category)
        local textures = {}
        if list then
            for model = 1, #list do textures[tostring(model)] = #(list[model] or {}) end
        end
        output[category] = {
            models = list and #list or 0,
            textures = textures
        }
    end
    return output
end

local function extractCosmetics(skin)
    local gender = getGender()
    local eyeList = Node7BarberCosmetics and Node7BarberCosmetics.eyes and Node7BarberCosmetics.eyes[gender] or {}
    local eyebrowStyles = Node7BarberCosmetics and Node7BarberCosmetics.eyebrows or {}
    local palettes = Node7BarberCosmetics and Node7BarberCosmetics.palettes or {}
    return {
        eyes_color = clampInteger(skin and skin.eyes_color, 1, math.max(#eyeList, 1), 1),
        eyes_color_max = math.max(#eyeList, 1),
        eyebrows_t = clampInteger(skin and skin.eyebrows_t, 1, math.max(#eyebrowStyles, 1), 1),
        eyebrows_t_max = math.max(#eyebrowStyles, 1),
        eyebrows_id = clampInteger(skin and skin.eyebrows_id, 1, math.max(#palettes, 1), 1),
        eyebrows_id_max = math.max(#palettes, 1),
        eyebrows_c1 = clampInteger(skin and skin.eyebrows_c1, 0, 63, 0),
        eyebrows_c1_max = 63,
        eyebrows_op = clampInteger(skin and skin.eyebrows_op, 0, 100, 100)
    }
end

local function buildFeatureGroups(skin)
    local groups = {}
    for _, group in ipairs(Config.FeatureGroups or {}) do
        local features = {}
        for _, feature in ipairs(group.features or {}) do
            if Node7BarberFeatures and Node7BarberFeatures[feature] then
                features[#features + 1] = {
                    key = feature,
                    label = (Config.FeatureLabels and Config.FeatureLabels[feature]) or feature,
                    value = clampInteger(
                        skin and skin[feature],
                        tonumber(Config.FeatureMinimum) or -100,
                        tonumber(Config.FeatureMaximum) or 100,
                        0
                    ),
                    min = tonumber(Config.FeatureMinimum) or -100,
                    max = tonumber(Config.FeatureMaximum) or 100,
                    step = tonumber(Config.FeatureStep) or 1
                }
            end
        end
        groups[#groups + 1] = {
            id = group.id,
            label = group.label,
            description = group.description,
            features = features
        }
    end
    return groups
end

local function extractFeatures(skin)
    local output = {}
    for feature in pairs(Node7BarberFeatures or {}) do
        output[feature] = clampInteger(
            skin and skin[feature],
            tonumber(Config.FeatureMinimum) or -100,
            tonumber(Config.FeatureMaximum) or 100,
            0
        )
    end
    return output
end

local function deletePrompts()
    for _, name in ipairs(promptNames) do
        pcall(function() exports['node7-core']:deletePrompt(name) end)
    end
    promptNames = {}
end

local function removeBlips()
    for _, blip in ipairs(blips) do
        if DoesBlipExist(blip) then RemoveBlip(blip) end
    end
    blips = {}
end

local function setupWorldInteractions()
    deletePrompts()
    removeBlips()

    local key = Node7Core.Shared.Keybinds[Config.PromptKey] or Node7Core.Shared.Keybinds.J
    for _, location in ipairs(Config.BarberLocations) do
        local promptName = ('node7-barbers:%s'):format(location.barberid)
        exports['node7-core']:createPrompt(promptName, location.coords, key, 'Visit Barber', {
            type = 'client',
            event = 'node7-barbers:client:open',
            args = { location.barberid }
        })
        promptNames[#promptNames + 1] = promptName

        if location.showblip then
            local blip = BlipAddForCoords(1664425300, location.coords)
            SetBlipSprite(blip, -2090472724, true)
            SetBlipScale(blip, 0.2)
            SetBlipName(blip, ('%s Barber'):format(location.name))
            blips[#blips + 1] = blip
        end
    end
end

local function stopCamera()
    if not camera then return end
    RenderScriptCams(false, true, Config.ExitTransitionMs, true, true)
    SetCamActive(camera, false)
    DestroyCam(camera, true)
    camera = nil
end

local function exitChair(restoreAppearance, notifyServer)
    if not activeSession and not openingSession then return end

    local token = sessionToken
    activeSession = false
    openingSession = false
    purchasePending = false

    SendNUIMessage({ action = 'close' })
    SetNuiFocus(false, false)
    pcall(function() SetNuiFocusKeepInput(false) end)

    if restoreAppearance then
        applyBarberState(originalStyle, originalSkin)
    end

    stopCamera()
    lighting = nil

    local ped = PlayerPedId()
    FreezeEntityPosition(ped, false)
    ClearPedTasks(ped)
    ClearPedSecondaryTask(ped)

    if notifyServer and token then
        TriggerServerEvent('node7-barbers:server:closeSession', token)
    end

    currentLocation = nil
    sessionToken = nil
    originalStyle = nil
    workingStyle = nil
    originalSkin = nil
    workingSkin = nil
end

local function startChairSession(location, state)
    if activeSession or not location or not state or not state.success then return end

    local gender = getGender()
    local style = type(state.style) == 'table' and clone(state.style) or {}
    style.hair = sanitizeSelection(gender, 'hair', style.hair) or { model = 0, texture = 1, hash = 0, remove = true }
    style.beard = gender == 'male'
        and (sanitizeSelection(gender, 'beard', style.beard) or { model = 0, texture = 1, hash = 0, remove = true })
        or { model = 0, texture = 1, hash = 0, remove = true }

    local skin = type(state.skin) == 'table' and clone(state.skin) or {}
    for feature, value in pairs(state.features or {}) do skin[feature] = value end
    for key, value in pairs(state.cosmetics or {}) do skin[key] = value end

    originalStyle = clone(style)
    workingStyle = clone(style)
    originalSkin = clone(skin)
    workingSkin = clone(skin)
    currentLocation = location
    sessionToken = state.token

    local ped = PlayerPedId()
    local seatScenario = GetHashKey('PROP_PLAYER_BARBER_SEAT')
    Citizen.InvokeNative(0x4D1F61FC34AF3CD1, ped, seatScenario, location.seat, 0, 0, 1)
    Wait(600)
    FreezeEntityPosition(ped, true)

    camera = CreateCam('DEFAULT_SCRIPTED_CAMERA', true)
    SetCamFov(camera, GetGameplayCamFov())
    SetCamCoord(camera, location.camPos)
    SetCamRot(camera, location.camRot, 2)
    SetCamActive(camera, true)
    RenderScriptCams(true, true, Config.CameraTransitionMs, true, true)
    lighting = location.lighting

    activeSession = true
    openingSession = false

    SendNUIMessage({
        action = 'open',
        shop = location.name,
        style = workingStyle,
        gender = gender,
        catalog = buildCatalogMetadata(gender),
        featureGroups = buildFeatureGroups(workingSkin),
        features = extractFeatures(workingSkin),
        cosmetics = extractCosmetics(workingSkin),
        price = state.price or Config.BarberCost,
        money = state.money or {},
        payments = state.payments or Config.PaymentMethods
    })

    Wait(0)
    SetNuiFocus(true, true)
    pcall(function() SetNuiFocusKeepInput(false) end)
end

local function requestAndApplySavedData(delay)
    CreateThread(function()
        Wait(delay or 0)
        if not Node7Barbers.PlayerLoaded or activeSession then return end
        Node7Core.Functions.TriggerCallback('node7-barbers:server:getSavedStyle', function(result)
            if not Node7Barbers.PlayerLoaded or activeSession then return end
            if result and result.success then
                local savedData = clone(result.features or {})
                for key, value in pairs(result.cosmetics or {}) do savedData[key] = value end
                cacheSavedBarberData(result.style, savedData)
                reapplySavedBarberData(0)
            end
        end)
    end)
end

RegisterNetEvent('node7-barbers:client:open', function(barberid)
    if not Node7Barbers.PlayerLoaded or not LocalPlayer.state.isLoggedIn then
        notify('Load a character before using the barber.', 'error')
        return
    end
    if activeSession or openingSession then return end

    local location = findLocation(tostring(barberid or ''))
    if not location or not isNearLocation(location, Config.InteractionDistance + 0.5) then
        notify('Move closer to the barber chair.', 'error')
        return
    end

    openingSession = true
    Node7Core.Functions.TriggerCallback('node7-barbers:server:getState', function(state)
        if not openingSession then return end
        if not state or not state.success then
            openingSession = false
            notify(state and state.message or 'The barber could not be opened.', 'error')
            return
        end
        if not isNearLocation(location, Config.InteractionDistance + 0.75) then
            openingSession = false
            TriggerServerEvent('node7-barbers:server:closeSession', state.token)
            return
        end
        startChairSession(location, state)
    end, location.barberid)
end)

RegisterNUICallback('focus', function(_, cb)
    if activeSession and not purchasePending then
        SetNuiFocus(true, true)
        pcall(function() SetNuiFocusKeepInput(false) end)
        cb({ success = true })
        return
    end
    cb({ success = false })
end)

RegisterNUICallback('previewStyle', function(data, cb)
    if not activeSession or purchasePending or type(data) ~= 'table' then
        cb({ success = false, message = 'No active barber session.' })
        return
    end

    local category = tostring(data.category or '')
    if category ~= 'hair' and category ~= 'beard' then
        cb({ success = false, message = 'Invalid barber category.' })
        return
    end
    if category == 'beard' and not IsPedMale(PlayerPedId()) then
        cb({ success = false, message = 'Beards are not available for this character.' })
        return
    end

    local success, normalized = applyNativeCategory(category, {
        model = data.model,
        texture = data.texture
    })

    if success and normalized then
        workingStyle[category] = normalized
        cb({ success = true, selection = normalized })
        return
    end

    cb({ success = false, message = ('Unable to apply %s style.'):format(category) })
end)

RegisterNUICallback('previewFeature', function(data, cb)
    if not activeSession or purchasePending or type(data) ~= 'table' then
        cb({ success = false, message = 'No active barber session.' })
        return
    end

    local feature = tostring(data.feature or '')
    local success, normalized = applyFeature(feature, data.value, false)
    if not success then
        cb({ success = false, message = 'Invalid facial feature.' })
        return
    end

    workingSkin[feature] = normalized
    cb({ success = true, value = normalized })
end)

RegisterNUICallback('previewCosmetic', function(data, cb)
    if not activeSession or purchasePending or type(data) ~= 'table' then
        cb({ success = false, message = 'No active barber session.' })
        return
    end

    local cosmetic = tostring(data.cosmetic or '')
    if cosmetic == 'eyes_color' then
        local success, normalized = applyEyeColor(data.value, false)
        if success then
            workingSkin.eyes_color = normalized
            applyStyle(workingStyle)
            applyEyebrows(workingSkin)
            cb({ success = true, value = normalized })
            return
        end
        cb({ success = false, message = 'Unable to apply that eye color.' })
        return
    end

    if cosmetic == 'eyebrows_t' or cosmetic == 'eyebrows_id' or cosmetic == 'eyebrows_c1' or cosmetic == 'eyebrows_op' then
        local cosmetics = extractCosmetics(workingSkin)
        cosmetics[cosmetic] = data.value
        for key, value in pairs(cosmetics) do
            if not tostring(key):find('_max$', 1, false) then workingSkin[key] = value end
        end
        local success, normalized = applyEyebrows(workingSkin)
        if success and normalized then
            for key, value in pairs(normalized) do workingSkin[key] = value end
            cb({ success = true, value = normalized[cosmetic], cosmetics = normalized })
            return
        end
        cb({ success = false, message = 'Unable to apply that eyebrow option.' })
        return
    end

    cb({ success = false, message = 'Invalid cosmetic option.' })
end)

RegisterNUICallback('purchase', function(data, cb)
    if not activeSession or purchasePending then
        cb({ success = false, message = 'A purchase is already processing.' })
        return
    end

    local method = type(data) == 'table' and tostring(data.method or ''):lower() or ''
    if method ~= 'cash' and method ~= 'bank' then
        cb({ success = false, message = 'Choose cash or bank.' })
        return
    end

    if type(data.features) == 'table' then
        for feature, value in pairs(data.features) do
            if Node7BarberFeatures and Node7BarberFeatures[feature] then
                workingSkin[feature] = clampInteger(
                    value,
                    tonumber(Config.FeatureMinimum) or -100,
                    tonumber(Config.FeatureMaximum) or 100,
                    workingSkin[feature] or 0
                )
            end
        end
    end

    if type(data.cosmetics) == 'table' then
        for _, key in ipairs({ 'eyes_color', 'eyebrows_t', 'eyebrows_id', 'eyebrows_c1', 'eyebrows_op' }) do
            if data.cosmetics[key] ~= nil then workingSkin[key] = data.cosmetics[key] end
        end
    end

    -- One deterministic native rebuild before checkout; no duplicate refreshes.
    applyBarberState(workingStyle, workingSkin)

    purchasePending = true
    TriggerServerEvent(
        'node7-barbers:server:purchase',
        sessionToken,
        method,
        workingStyle,
        extractFeatures(workingSkin),
        extractCosmetics(workingSkin)
    )
    cb({ success = true })
end)

RegisterNUICallback('close', function(_, cb)
    exitChair(true, true)
    cb({ success = true })
end)

RegisterNetEvent('node7-barbers:client:purchaseResult', function(success, message, savedStyle, savedSkin)
    purchasePending = false
    if not activeSession then return end

    if not success then
        SendNUIMessage({ action = 'purchaseResult', success = false, message = message or 'Payment failed.' })
        return
    end

    if type(savedStyle) == 'table' then workingStyle = clone(savedStyle) end
    if type(savedSkin) == 'table' then workingSkin = clone(savedSkin) end
    local savedData = extractFeatures(workingSkin)
    for key, value in pairs(extractCosmetics(workingSkin)) do
        if not tostring(key):find('_max$', 1, false) then savedData[key] = value end
    end
    cacheSavedBarberData(workingStyle, savedData)

    if GetResourceState('node7-appearance') == 'started' then
        TriggerEvent('node7-appearance:client:setBarberState', workingStyle, workingSkin)
    end

    originalStyle = clone(workingStyle)
    originalSkin = clone(workingSkin)
    SendNUIMessage({ action = 'purchaseResult', success = true })
    Wait(300)
    exitChair(false, false)
end)

local function activateForPlayer()
    if Node7Barbers.PlayerLoaded then return end
    Node7Barbers.PlayerLoaded = true
    setupWorldInteractions()
    requestAndApplySavedData(1200)
end

local function deactivateForPlayer()
    if not Node7Barbers.PlayerLoaded and not activeSession and not openingSession then return end
    if activeSession or openingSession then exitChair(true, true) end
    Node7Barbers.PlayerLoaded = false
    reapplyRevision = reapplyRevision + 1
    savedStyleCache = nil
    savedFeaturesCache = nil
    reapplyingSaved = false
    beardRestoreRevision = beardRestoreRevision + 1
    beardDataRequestPending = false
    deletePrompts()
    removeBlips()
end

RegisterNetEvent('node7-appearance:client:applied', function()
    -- Clothing and appearance rebuilds finish through this supported Node7 event.
    -- Restore the full barber state, then run the beard-only native commit after
    -- every remaining face/hair refresh has settled.
    if type(savedStyleCache) == 'table' or type(savedFeaturesCache) == 'table' then
        reapplySavedBarberData(175)
    else
        requestAndApplySavedData(175)
    end

    CreateThread(function()
        Wait(425)
        queuePermanentBeardRestore()
    end)
end)

RegisterNetEvent('node7-barbers:client:restoreAll', function()
    reapplySavedBarberData(100)
end)

RegisterNetEvent('Node7Core:Client:OnPlayerLoaded', activateForPlayer)
RegisterNetEvent('Node7Core:Client:OnPlayerUnload', deactivateForPlayer)
RegisterNetEvent('node7-charselect:client:chooseChar', deactivateForPlayer)

CreateThread(function()
    Wait(1500)
    if LocalPlayer.state.isLoggedIn then activateForPlayer() end
end)

queuePermanentBeardRestore = function()
    beardRestoreRevision = beardRestoreRevision + 1
    local revision = beardRestoreRevision

    -- The first pass commits the beard after the face-covering change. Follow-up
    -- passes only reassert it as the final component without another head rebuild.
    restoreSavedBeard(0, revision, false, true)
    restoreSavedBeard(150, revision, false, false)
    restoreSavedBeard(400, revision, false, false)
    restoreSavedBeard(900, revision, false, false)
end

RegisterNetEvent('node7-barbers:client:restoreBeard', function()
    queuePermanentBeardRestore()
end)

RegisterNetEvent('node7-clothing:client:applied', function()
    queuePermanentBeardRestore()
end)

RegisterNetEvent('node7-clothing:client:componentApplied', function(category)
    category = tostring(category or ''):lower()
    if category == '' or category == 'masks' or category == 'mask' or category == 'neckwear' or category == 'bandana' then
        queuePermanentBeardRestore()
    end
end)

exports('RestoreBeardNow', function()
    if applySavedBeardNow(false, true) then return true end
    if getSavedBeardSelection() == nil then requestSavedBarberDataForBeard() end
    return false
end)

exports('RestoreBeard', function()
    queuePermanentBeardRestore()
    return true
end)

exports('RestoreAll', function()
    reapplySavedBarberData(100)
    return true
end)

-- Permanent beard keeper. This does not inspect MetaPed components and does not
-- run a variation refresh; it simply reasserts the already purchased beard hash.
-- The low cadence prevents masks, bandanas, outfit changes, respawns, or another
-- resource's delayed compatibility pass from leaving the beard removed.
CreateThread(function()
    while true do
        if Node7Barbers.PlayerLoaded
            and not activeSession
            and not openingSession
            and IsPedMale(PlayerPedId())
            and getSavedBeardSelection() then
            applySavedBeardNow(false, false)
            Wait(1000)
        else
            Wait(2500)
        end
    end
end)

CreateThread(function()
    while true do
        if activeSession and camera and currentLocation then
            DrawLightWithRange(lighting, 255, 255, 255, 2.5, 50.0)
            SetCamCoord(camera, currentLocation.camPos)
            SetCamRot(camera, currentLocation.camRot, 2)
            DisableControlAction(0, 0x4A903C11, true)
            DisableControlAction(0, 0x07CE1E61, true)
            DisableControlAction(0, 0xF84FA74F, true)
            Wait(0)
        else
            Wait(750)
        end
    end
end)

AddEventHandler('onResourceStop', function(resourceName)
    if resourceName ~= GetCurrentResourceName() then return end
    if activeSession or openingSession then exitChair(true, true) end
    deletePrompts()
    removeBlips()
    releaseEyebrowTexture()
end)
