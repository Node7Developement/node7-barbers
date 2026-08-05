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
Config.FeatureMinimum = -100
Config.FeatureMaximum = 100
Config.FeatureStep = 1

Config.FeatureGroups = {
    {
        id = 'face',
        label = 'Face',
        description = 'Overall face, forehead, and neck proportions.',
        features = {
            'head_width', 'face_width', 'face_depth', 'forehead_size', 'neck_width', 'neck_depth'
        }
    },
    {
        id = 'brows',
        label = 'Eyebrows',
        description = 'Eyebrow height, width, and depth.',
        features = {
            'eyebrow_height', 'eyebrow_width', 'eyebrow_depth'
        }
    },
    {
        id = 'eyes',
        label = 'Eyes',
        description = 'Eyelids, eye depth, angle, spacing, and height.',
        features = {
            'eyelid_height', 'eyelid_width', 'eyes_depth', 'eyes_angle', 'eyes_distance', 'eyes_height'
        }
    },
    {
        id = 'nose',
        label = 'Nose',
        description = 'Nose size, shape, position, and nostril spacing.',
        features = {
            'nose_width', 'nose_size', 'nose_height', 'nose_angle', 'nose_curvature', 'nostrils_distance'
        }
    },
    {
        id = 'mouth',
        label = 'Mouth',
        description = 'Mouth width, depth, and position.',
        features = {
            'mouth_width', 'mouth_depth', 'mouth_y_pos', 'mouth_x_pos'
        }
    },
    {
        id = 'lips',
        label = 'Lips',
        description = 'Upper and lower lip shape.',
        features = {
            'upper_lip_height', 'upper_lip_width', 'upper_lip_depth', 'lower_lip_height', 'lower_lip_width',
            'mouth_corner_left_width', 'mouth_corner_right_width', 'mouth_corner_left_depth',
            'mouth_corner_right_depth', 'mouth_corner_left_height', 'mouth_corner_right_height',
            'mouth_corner_left_lips_distance', 'mouth_corner_right_lips_distance'
        }
    },
    {
        id = 'jaw',
        label = 'Jaw',
        description = 'Jaw height, width, and depth.',
        features = {
            'jaw_height', 'jaw_width', 'jaw_depth'
        }
    },
    {
        id = 'chin',
        label = 'Chin',
        description = 'Chin height, width, and depth.',
        features = {
            'chin_height', 'chin_width', 'chin_depth'
        }
    },
    {
        id = 'cheeks',
        label = 'Cheeks',
        description = 'Cheekbone height, width, and depth.',
        features = {
            'cheekbones_height', 'cheekbones_width', 'cheekbones_depth'
        }
    },
    {
        id = 'ears',
        label = 'Ears',
        description = 'Ear width, angle, height, and size.',
        features = {
            'ears_width', 'ears_angle', 'ears_height', 'ears_size'
        }
    }
}

Config.FeatureLabels = {
    head_width = 'Head Width',
    face_width = 'Face Width',
    face_depth = 'Face Depth',
    forehead_size = 'Forehead Size',
    neck_width = 'Neck Width',
    neck_depth = 'Neck Depth',
    eyebrow_height = 'Eyebrow Height',
    eyebrow_width = 'Eyebrow Width',
    eyebrow_depth = 'Eyebrow Depth',
    eyelid_height = 'Eyelid Height',
    eyelid_width = 'Eyelid Width',
    eyes_depth = 'Eye Depth',
    eyes_angle = 'Eye Angle',
    eyes_distance = 'Eye Spacing',
    eyes_height = 'Eye Height',
    nose_width = 'Nose Width',
    nose_size = 'Nose Size',
    nose_height = 'Nose Height',
    nose_angle = 'Nose Angle',
    nose_curvature = 'Nose Curvature',
    nostrils_distance = 'Nostril Spacing',
    mouth_width = 'Mouth Width',
    mouth_depth = 'Mouth Depth',
    mouth_y_pos = 'Mouth Vertical Position',
    mouth_x_pos = 'Mouth Horizontal Position',
    upper_lip_height = 'Upper Lip Height',
    upper_lip_width = 'Upper Lip Width',
    upper_lip_depth = 'Upper Lip Depth',
    lower_lip_height = 'Lower Lip Height',
    lower_lip_width = 'Lower Lip Width',
    mouth_corner_left_width = 'Left Corner Width',
    mouth_corner_right_width = 'Right Corner Width',
    mouth_corner_left_depth = 'Left Corner Depth',
    mouth_corner_right_depth = 'Right Corner Depth',
    mouth_corner_left_height = 'Left Corner Height',
    mouth_corner_right_height = 'Right Corner Height',
    mouth_corner_left_lips_distance = 'Left Corner Distance',
    mouth_corner_right_lips_distance = 'Right Corner Distance',
    jaw_height = 'Jaw Height',
    jaw_width = 'Jaw Width',
    jaw_depth = 'Jaw Depth',
    chin_height = 'Chin Height',
    chin_width = 'Chin Width',
    chin_depth = 'Chin Depth',
    cheekbones_height = 'Cheekbone Height',
    cheekbones_width = 'Cheekbone Width',
    cheekbones_depth = 'Cheekbone Depth',
    ears_width = 'Ear Width',
    ears_angle = 'Ear Angle',
    ears_height = 'Ear Height',
    ears_size = 'Ear Size'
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
