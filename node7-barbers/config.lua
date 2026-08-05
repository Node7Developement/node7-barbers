Config = {}

Config.Debug = false
Config.InteractionDistance = 2.0
Config.ServerValidationDistance = 4.0
Config.PromptKey = 'J'
Config.BarberCost = 5
Config.PaymentMethods = {
    cash = true,
    bank = true
}

Config.CameraTransitionMs = 750
Config.ExitTransitionMs = 500
Config.NotifyTitle = 'NODE7 Barbers'

-- Hair-only persistence. The resource waits for the active character and a
-- stable MetaPed before restoring the saved haircut.
Config.Persistence = {
    BootstrapAttempts = 120,
    BootstrapRetryMs = 1000,
    PedReadyTimeoutMs = 15000,
    PedStableSamples = 8,
    PedStableSampleMs = 125,
    SettlePasses = 6,
    SettleIntervalMs = 1250
}

Config.BarberLocations = {
    {
        name = 'Valentine',
        barberid = 'val-barber',
        coords = vector3(-307.96, 814.16, 118.99),
        seat = vector4(-306.62, 813.56, 118.75, 90.60),
        camPos = vector3(-307.35, 813.45, 119.61),
        camRot = vector3(-18.29, 0.0, -79.42),
        lighting = vector3(-307.39, 813.43, 119.51),
        showblip = true
    },
    {
        name = 'Saint Denis',
        barberid = 'std-barber',
        coords = vector3(2656.16, -1180.87, 53.28),
        seat = vector4(2655.38, -1180.92, 53.00, 182.8),
        camPos = vector3(2655.38, -1181.69, 53.87),
        camRot = vector3(-16.55, 0.0, 2.01),
        lighting = vector3(2655.35, -1182.23, 54.07),
        showblip = true
    },
    {
        name = 'Blackwater',
        barberid = 'blk-barber',
        coords = vector3(-815.88, -1364.72, 43.75),
        seat = vector4(-815.17, -1368.75, 43.50, 95.5),
        camPos = vector3(-816.06, -1368.76, 44.26),
        camRot = vector3(-10.98, 0.0, -88.66),
        lighting = vector3(-816.46, -1368.77, 44.26),
        showblip = true
    }
}
