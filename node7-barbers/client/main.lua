local Node7Core = exports['node7-core']:GetCoreObject()

Node7Barbers = Node7Barbers or {}
Node7Barbers.PlayerLoaded = false

local activeSession = false
local openingSession = false
local purchasePending = false
local currentLocation = nil
local sessionToken = nil
local originalHair = nil
local workingHair = nil
local savedHair = nil
local savedHairPersisted = false
local activeCharacterKey = nil
local camera = nil
local lighting = nil
local promptNames = {}
local blips = {}
local worldInteractionsReady = false
local bootstrapRevision = 0
local restoreRevision = 0
local callbackPending = false
local reapplyingSaved = false

local HAIR_CATEGORY = 0x864B03AE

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

local function persistenceConfig(key, fallback)
    local settings = type(Config.Persistence) == 'table' and Config.Persistence or {}
    return tonumber(settings[key]) or fallback
end

local function hasLoadedCharacter()
    return Node7Barbers.PlayerLoaded == true
        and activeCharacterKey ~= nil
        and tostring(activeCharacterKey) ~= ''
end

local function findLocation(barberid)
    for _, location in ipairs(Config.BarberLocations or {}) do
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

local function waitForStablePed(revision)
    local timeoutAt = GetGameTimer() + persistenceConfig('PedReadyTimeoutMs', 15000)
    local requiredSamples = math.max(1, math.floor(persistenceConfig('PedStableSamples', 8)))
    local sampleDelay = math.max(50, math.floor(persistenceConfig('PedStableSampleMs', 125)))
    local stableSamples = 0
    local lastPed = 0
    local lastModel = 0

    while GetGameTimer() < timeoutAt do
        if revision and revision ~= restoreRevision then return nil end
        if not hasLoadedCharacter() or activeSession or openingSession then return nil end

        local ped = PlayerPedId()
        local model = DoesEntityExist(ped) and GetEntityModel(ped) or 0
        local ready = ped > 0
            and DoesEntityExist(ped)
            and model ~= 0
            and nativeHasPedComponentLoaded(ped)

        if ready and ped == lastPed and model == lastModel then
            stableSamples = stableSamples + 1
            if stableSamples >= requiredSamples then return ped end
        elseif ready then
            lastPed = ped
            lastModel = model
            stableSamples = 1
        else
            stableSamples = 0
            lastPed = 0
            lastModel = 0
        end

        Wait(sampleDelay)
    end

    debugLog('timed out waiting for a stable player MetaPed')
    return nil
end

local function nativeUpdatePedVariation(ped)
    Citizen.InvokeNative(0x704C908E9C405136, ped)
    Citizen.InvokeNative(0xCC8CA3E88256E58F, ped, false, true, true, true, false)
    Citizen.InvokeNative(0xAAB86462966168CE, ped, true)

    local timeout = GetGameTimer() + 2500
    while DoesEntityExist(ped)
        and not nativeHasPedComponentLoaded(ped)
        and GetGameTimer() < timeout do
        Wait(0)
    end
end

local function getGender()
    return IsPedMale(PlayerPedId()) and 'male' or 'female'
end

local function getHairList(gender)
    return hairs_list and hairs_list[gender] and hairs_list[gender].hair or nil
end

local function sanitizeHair(gender, selection)
    local list = getHairList(gender)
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

local function applyHair(selection, immediate, skipVariation)
    local ped = PlayerPedId()
    if not DoesEntityExist(ped) then return false end

    local normalized = sanitizeHair(getGender(), selection)
    if not normalized then return false end

    local ok, errorMessage = pcall(function()
        if normalized.model == 0 then
            Citizen.InvokeNative(0xD710A5007C2AC539, ped, HAIR_CATEGORY, 0)
        else
            Citizen.InvokeNative(
                0xD3A7B003ED343FD9,
                ped,
                normalized.hash,
                immediate == true,
                true,
                false
            )
        end

        if not skipVariation then
            nativeUpdatePedVariation(ped)
        end
    end)

    if not ok then
        debugLog(('hair apply failed: %s'):format(tostring(errorMessage)))
        return false
    end

    return true, normalized
end

local function buildCatalogMetadata(gender)
    local list = getHairList(gender)
    local textures = {}
    if list then
        for model = 1, #list do
            textures[tostring(model)] = #(list[model] or {})
        end
    end

    return {
        hair = {
            models = list and #list or 0,
            textures = textures
        }
    }
end

local function deletePrompts()
    for _, name in ipairs(promptNames) do
        pcall(function()
            exports['node7-core']:deletePrompt(name)
        end)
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
    for _, location in ipairs(Config.BarberLocations or {}) do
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

local function exitChair(restoreHair, notifyServer)
    if not activeSession and not openingSession then return end

    local token = sessionToken
    activeSession = false
    openingSession = false
    purchasePending = false

    SendNUIMessage({ action = 'close' })
    SetNuiFocus(false, false)
    pcall(function() SetNuiFocusKeepInput(false) end)

    if restoreHair and originalHair then
        applyHair(originalHair, false, false)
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
    originalHair = nil
    workingHair = nil
end

local function startChairSession(location, state)
    if activeSession or not location or not state or not state.success then return end

    local hair = sanitizeHair(getGender(), state.style and state.style.hair)
        or { model = 0, texture = 1, hash = 0, remove = true }

    originalHair = clone(hair)
    workingHair = clone(hair)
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
        style = { hair = workingHair },
        catalog = buildCatalogMetadata(getGender()),
        price = state.price or Config.BarberCost,
        money = state.money or {},
        payments = state.payments or Config.PaymentMethods
    })

    Wait(0)
    SetNuiFocus(true, true)
    pcall(function() SetNuiFocusKeepInput(false) end)
end

local function applyCachedHair(revision)
    if not hasLoadedCharacter() then return false end
    if not savedHairPersisted or not savedHair then return true end
    if reapplyingSaved or activeSession or openingSession then return false end

    local ped = waitForStablePed(revision)
    if not ped or ped ~= PlayerPedId() then return false end

    reapplyingSaved = true
    local ok, result = pcall(function()
        local applied = applyHair(savedHair, false, false)
        Wait(100)
        return applied
    end)
    reapplyingSaved = false

    if not ok then
        debugLog(('saved haircut restore failed: %s'):format(tostring(result)))
        return false
    end

    return result == true
end

local function queueHairRestore()
    restoreRevision = restoreRevision + 1
    local revision = restoreRevision
    local passes = math.max(1, math.floor(persistenceConfig('SettlePasses', 6)))
    local interval = math.max(500, math.floor(persistenceConfig('SettleIntervalMs', 1250)))

    CreateThread(function()
        for _ = 1, passes do
            if revision ~= restoreRevision
                or not hasLoadedCharacter()
                or activeSession
                or openingSession then
                return
            end

            applyCachedHair(revision)
            Wait(interval)
        end
    end)
end

local function requestAndApplySavedData(delay, maximumAttempts)
    bootstrapRevision = bootstrapRevision + 1
    local revision = bootstrapRevision
    maximumAttempts = math.max(
        tonumber(maximumAttempts) or persistenceConfig('BootstrapAttempts', 120),
        1
    )
    local retryDelay = math.max(250, math.floor(persistenceConfig('BootstrapRetryMs', 1000)))

    CreateThread(function()
        Wait(delay or 0)
        local attempts = 0

        while revision == bootstrapRevision and attempts < maximumAttempts do
            if activeSession or openingSession then
                Wait(500)
            elseif callbackPending then
                Wait(250)
            else
                attempts = attempts + 1
                callbackPending = true

                local callbackFinished = false
                local callbackResult = nil

                Node7Core.Functions.TriggerCallback('node7-barbers:server:getSavedStyle', function(result)
                    callbackResult = result
                    callbackFinished = true
                    callbackPending = false
                end)

                local timeout = GetGameTimer() + 5000
                while revision == bootstrapRevision
                    and not callbackFinished
                    and GetGameTimer() < timeout do
                    Wait(50)
                end

                if not callbackFinished then
                    callbackPending = false
                elseif revision ~= bootstrapRevision then
                    return
                elseif callbackResult and callbackResult.success and callbackResult.citizenid then
                    local citizenid = tostring(callbackResult.citizenid)
                    local characterChanged = activeCharacterKey
                        and tostring(activeCharacterKey) ~= citizenid

                    if characterChanged then
                        restoreRevision = restoreRevision + 1
                        savedHair = nil
                        savedHairPersisted = false
                    end

                    activeCharacterKey = citizenid
                    Node7Barbers.PlayerLoaded = true

                    if not worldInteractionsReady then
                        setupWorldInteractions()
                        worldInteractionsReady = true
                    end

                    savedHairPersisted = callbackResult.persisted
                        and callbackResult.persisted.hair == true
                    savedHair = savedHairPersisted
                        and sanitizeHair(getGender(), callbackResult.style and callbackResult.style.hair)
                        or nil

                    debugLog(('loaded hair persistence for %s (saved=%s)'):format(
                        citizenid,
                        tostring(savedHairPersisted)
                    ))

                    queueHairRestore()
                    return
                end

                Wait(retryDelay)
            end
        end

        if revision == bootstrapRevision then
            debugLog(('active Node7 character was unavailable after %d barber bootstrap attempts'):format(attempts))
        end
    end)
end

local function activateForPlayer()
    requestAndApplySavedData(250, persistenceConfig('BootstrapAttempts', 120))
end

local function deactivateForPlayer()
    if activeSession or openingSession then exitChair(true, true) end
    Node7Barbers.PlayerLoaded = false
    activeCharacterKey = nil
    savedHair = nil
    savedHairPersisted = false
    bootstrapRevision = bootstrapRevision + 1
    restoreRevision = restoreRevision + 1
    callbackPending = false
    reapplyingSaved = false
    deletePrompts()
    removeBlips()
    worldInteractionsReady = false
end

RegisterNetEvent('node7-barbers:client:open', function(barberid)
    if not hasLoadedCharacter() then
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

    if tostring(data.category or '') ~= 'hair' then
        cb({ success = false, message = 'Invalid barber category.' })
        return
    end

    local success, normalized = applyHair({
        model = data.model,
        texture = data.texture
    }, false, false)

    if success and normalized then
        workingHair = normalized
        cb({ success = true, selection = normalized })
        return
    end

    cb({ success = false, message = 'Unable to apply that haircut.' })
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

    if not workingHair then
        cb({ success = false, message = 'Choose a haircut first.' })
        return
    end

    purchasePending = true
    TriggerServerEvent(
        'node7-barbers:server:purchase',
        sessionToken,
        method,
        { hair = workingHair }
    )
    cb({ success = true })
end)

RegisterNUICallback('close', function(_, cb)
    exitChair(true, true)
    cb({ success = true })
end)

RegisterNetEvent('node7-barbers:client:purchaseResult', function(success, message, savedStyle)
    purchasePending = false
    if not activeSession then return end

    if not success then
        SendNUIMessage({
            action = 'purchaseResult',
            success = false,
            message = message or 'Payment failed.'
        })
        return
    end

    local saved = sanitizeHair(getGender(), savedStyle and savedStyle.hair)
    if saved then
        workingHair = clone(saved)
        originalHair = clone(saved)
        savedHair = clone(saved)
        savedHairPersisted = true
    end

    SendNUIMessage({ action = 'purchaseResult', success = true })
    Wait(300)
    exitChair(false, false)
end)

RegisterNetEvent('node7-barbers:client:restoreHair', function()
    queueHairRestore()
end)

RegisterNetEvent('node7-barbers:client:restoreAll', function()
    queueHairRestore()
end)

RegisterNetEvent('Node7Core:Client:OnPlayerLoaded', function()
    activateForPlayer()
end)

RegisterNetEvent('Node7Core:Client:OnPlayerUnload', function()
    deactivateForPlayer()
end)

exports('RestoreHairNow', function()
    if not savedHairPersisted or not savedHair then return false end
    return applyHair(savedHair, false, false) == true
end)

exports('RestoreHair', function()
    queueHairRestore()
    return true
end)

exports('RestoreAll', function()
    queueHairRestore()
    return true
end)

local observedPed = 0
local observedModel = 0
local observedComponentsReady = false

CreateThread(function()
    while true do
        if hasLoadedCharacter() and not activeSession and not openingSession then
            local ped = PlayerPedId()
            local model = DoesEntityExist(ped) and GetEntityModel(ped) or 0
            local componentsReady = ped > 0
                and DoesEntityExist(ped)
                and model ~= 0
                and nativeHasPedComponentLoaded(ped)

            if ped ~= observedPed
                or model ~= observedModel
                or (componentsReady and not observedComponentsReady) then
                observedPed = ped
                observedModel = model
                observedComponentsReady = componentsReady
                if componentsReady then queueHairRestore() end
            else
                observedComponentsReady = componentsReady
            end

            Wait(500)
        else
            observedPed = 0
            observedModel = 0
            observedComponentsReady = false
            Wait(1000)
        end
    end
end)

RegisterCommand('node7barberdebug', function()
    print(('[node7-barbers] loaded=%s citizenid=%s ped=%s model=%s hairSaved=%s hairModel=%s hairTexture=%s'):format(
        tostring(Node7Barbers.PlayerLoaded),
        tostring(activeCharacterKey),
        tostring(PlayerPedId()),
        tostring(DoesEntityExist(PlayerPedId()) and GetEntityModel(PlayerPedId()) or 0),
        tostring(savedHairPersisted),
        tostring(savedHair and savedHair.model or 'none'),
        tostring(savedHair and savedHair.texture or 'none')
    ))
    activateForPlayer()
end, false)

AddEventHandler('onClientResourceStart', function(resourceName)
    if resourceName ~= GetCurrentResourceName() and resourceName ~= 'node7-core' then return end

    if resourceName == 'node7-core' then
        worldInteractionsReady = false
        promptNames = {}
    end

    CreateThread(function()
        Wait(resourceName == GetCurrentResourceName() and 750 or 1500)
        activateForPlayer()
    end)
end)

CreateThread(function()
    Wait(1000)
    activateForPlayer()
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
end)
