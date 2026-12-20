// SPDX-License-Identifier: GPL-3.0-or-later

/// Icon ids the cluster renders. Ids repeat on purpose: they are scoped to the frame slot the byte
/// travels in, not to a flat catalog. `menuArrowLeft`, `liveArrowLeft`, `popupArrowLeft`,
/// `liveCancelOneButton`, `popupCancel` and `call` are all 1; the cluster tells them apart by
/// which field carries them, so renumbering a block to remove a collision would break rendering.
/// ``fromId(_:)`` is therefore ambiguous by construction and only safe where the slot is already
/// known.
///
/// Two icons are equal only when both their id and their catalogue name match, so
/// `liveArrowLeft != menuArrowLeft` even though both travel as `0x01`.
public struct IconId: Hashable, Sendable, CustomStringConvertible {

    /// The byte the frame carries.
    public let id: UInt8

    /// The catalogue name of the icon, e.g. `LIVE_PLAY`.
    public let name: String

    private init(id: UInt8, name: String) {
        self.id = id
        self.name = name
    }

    public var description: String { name }

    /// The first icon in catalogue order that carries `id`, or `nil` when none does.
    public static func fromId(_ id: Int) -> IconId? {
        allCases.first { Int($0.id) == id }
    }

    public static let icNone = IconId(id: 0, name: "IC_NONE")

    // System & Navigation Arrows
    public static let menuArrowLeft = IconId(id: 1, name: "MENU_ARROW_LEFT")
    public static let menuArrowRight = IconId(id: 2, name: "MENU_ARROW_RIGHT")
    public static let menuArrowUp = IconId(id: 3, name: "MENU_ARROW_UP")
    public static let menuArrowDown = IconId(id: 4, name: "MENU_ARROW_DOWN")
    public static let menuArrowRightBig = IconId(id: 5, name: "MENU_ARROW_RIGHT_BIG")
    public static let liveArrowLeft = IconId(id: 1, name: "LIVE_ARROW_LEFT")
    public static let liveArrowRight = IconId(id: 2, name: "LIVE_ARROW_RIGHT")
    public static let liveArrowUp = IconId(id: 3, name: "LIVE_ARROW_UP")
    public static let liveArrowDown = IconId(id: 4, name: "LIVE_ARROW_DOWN")
    public static let popupArrowLeft = IconId(id: 1, name: "POPUP_ARROW_LEFT")
    public static let popupArrowRight = IconId(id: 2, name: "POPUP_ARROW_RIGHT")
    public static let popupArrowUp = IconId(id: 3, name: "POPUP_ARROW_UP")
    public static let popupArrowDown = IconId(id: 4, name: "POPUP_ARROW_DOWN")

    // Live Screen & Popup Action Buttons
    public static let liveCancelOneButton = IconId(id: 1, name: "LIVE_CANCEL_ONE_BUTTON")
    public static let liveHangUpOneButton = IconId(id: 2, name: "LIVE_HANG_UP_ONE_BUTTON")
    public static let livePlay = IconId(id: 3, name: "LIVE_PLAY")
    public static let livePause = IconId(id: 4, name: "LIVE_PAUSE")
    public static let liveNext = IconId(id: 5, name: "LIVE_NEXT")
    public static let liveRetry = IconId(id: 6, name: "LIVE_RETRY")
    public static let liveSend = IconId(id: 7, name: "LIVE_SEND")
    public static let liveCancelTwoButtons = IconId(id: 8, name: "LIVE_CANCEL_TWO_BUTTONS")
    public static let liveAccept = IconId(id: 9, name: "LIVE_ACCEPT")
    public static let liveVolumeDown = IconId(id: 10, name: "LIVE_VOLUME_DOWN")
    public static let liveVolumeUp = IconId(id: 11, name: "LIVE_VOLUME_UP")
    public static let liveHangUpTwoButtons = IconId(id: 12, name: "LIVE_HANG_UP_TWO_BUTTONS")
    public static let liveCall = IconId(id: 13, name: "LIVE_CALL")
    public static let liveReply = IconId(id: 14, name: "LIVE_REPLY")
    public static let liveNegative = IconId(id: 15, name: "LIVE_NEGATIVE")
    public static let popupCancel = IconId(id: 1, name: "POPUP_CANCEL")
    public static let popupHangup = IconId(id: 2, name: "POPUP_HANGUP")
    public static let popupCall = IconId(id: 3, name: "POPUP_CALL")
    public static let popupPlay = IconId(id: 4, name: "POPUP_PLAY")
    public static let popupPause = IconId(id: 5, name: "POPUP_PAUSE")
    public static let popupNext = IconId(id: 6, name: "POPUP_NEXT")
    public static let popupRetry = IconId(id: 7, name: "POPUP_RETRY")
    public static let popupSend = IconId(id: 8, name: "POPUP_SEND")
    public static let popupAccept = IconId(id: 9, name: "POPUP_ACCEPT")
    public static let popupVolumeDown = IconId(id: 10, name: "POPUP_VOLUME_DOWN")
    public static let popupVolumeUp = IconId(id: 11, name: "POPUP_VOLUME_UP")
    public static let popupReply = IconId(id: 12, name: "POPUP_REPLY")

    // Main Menu Categories
    public static let call = IconId(id: 1, name: "CALL")
    public static let navigation = IconId(id: 2, name: "NAVIGATION")
    public static let music = IconId(id: 3, name: "MUSIC")
    public static let message = IconId(id: 4, name: "MESSAGE")
    public static let volume = IconId(id: 5, name: "VOLUME")
    public static let search = IconId(id: 6, name: "SEARCH")
    public static let mic = IconId(id: 7, name: "MIC")
    public static let review = IconId(id: 8, name: "REVIEW")
    public static let send = IconId(id: 9, name: "SEND")

    // Weather
    public static let weatherSunny = IconId(id: 10, name: "WEATHER_SUNNY")
    public static let weatherClear = IconId(id: 11, name: "WEATHER_CLEAR")
    public static let weatherSunAndCloud = IconId(id: 12, name: "WEATHER_SUN_AND_CLOUD")
    public static let weatherCloudy = IconId(id: 13, name: "WEATHER_CLOUDY")
    public static let weatherRain = IconId(id: 14, name: "WEATHER_RAIN")
    public static let weatherStorm = IconId(id: 15, name: "WEATHER_STORM")
    public static let weatherSnow = IconId(id: 16, name: "WEATHER_SNOW")
    public static let weatherFog = IconId(id: 17, name: "WEATHER_FOG")
    public static let forecast = IconId(id: 90, name: "FORECAST")
    public static let noWeather = IconId(id: 91, name: "NO_WEATHER")

    // Lane Guidance
    public static let daLaneDots = IconId(id: 18, name: "DA_LANE_DOTS")
    public static let daLaneStraightTall = IconId(id: 19, name: "DA_LANE_STRAIGHT_TALL")
    public static let daLaneStraight = IconId(id: 20, name: "DA_LANE_STRAIGHT")
    public static let daLaneStub = IconId(id: 21, name: "DA_LANE_STUB")
    public static let daLaneguidanceTick = IconId(id: 22, name: "DA_LANEGUIDANCE_TICK")
    public static let daLaneNormalShort = IconId(id: 23, name: "DA_LANE_NORMAL_SHORT")
    public static let daLaneNormal = IconId(id: 24, name: "DA_LANE_NORMAL")
    public static let daLaneSharpShort = IconId(id: 25, name: "DA_LANE_SHARP_SHORT")
    public static let daLaneSharp = IconId(id: 26, name: "DA_LANE_SHARP")
    public static let daLaneSlightTall = IconId(id: 27, name: "DA_LANE_SLIGHT_TALL")
    public static let daLaneSlight = IconId(id: 28, name: "DA_LANE_SLIGHT")
    public static let daLaneUturnShort = IconId(id: 29, name: "DA_LANE_UTURN_SHORT")
    public static let daLaneUturn = IconId(id: 30, name: "DA_LANE_UTURN")
    public static let daLaneNormalShortLeft = IconId(id: 31, name: "DA_LANE_NORMAL_SHORT_LEFT")
    public static let daLaneNormalLeft = IconId(id: 32, name: "DA_LANE_NORMAL_LEFT")
    public static let daLaneSharpShortLeft = IconId(id: 33, name: "DA_LANE_SHARP_SHORT_LEFT")
    public static let daLaneSharpLeft = IconId(id: 34, name: "DA_LANE_SHARP_LEFT")
    public static let daLaneSlightTallLeft = IconId(id: 35, name: "DA_LANE_SLIGHT_TALL_LEFT")
    public static let daLaneSlightLeft = IconId(id: 36, name: "DA_LANE_SLIGHT_LEFT")
    public static let daLaneUturnShortLeft = IconId(id: 37, name: "DA_LANE_UTURN_SHORT_LEFT")
    public static let daLaneUturnLeft = IconId(id: 38, name: "DA_LANE_UTURN_LEFT")

    // Turn-by-Turn Drive Assist Maneuvers
    public static let daTurnStraight = IconId(id: 39, name: "DA_TURN_STRAIGHT")
    public static let daTurnArrive = IconId(id: 40, name: "DA_TURN_ARRIVE")
    public static let daTurnDepart = IconId(id: 41, name: "DA_TURN_DEPART")
    public static let daTurnGenericMerge = IconId(id: 42, name: "DA_TURN_GENERIC_MERGE")
    public static let daTurnMylocation = IconId(id: 43, name: "DA_TURN_MYLOCATION")
    public static let daTurnRight = IconId(id: 44, name: "DA_TURN_RIGHT")
    public static let daTurnSharpRight = IconId(id: 45, name: "DA_TURN_SHARP_RIGHT")
    public static let daTurnSlightRight = IconId(id: 46, name: "DA_TURN_SLIGHT_RIGHT")
    public static let daTurnUturn = IconId(id: 47, name: "DA_TURN_UTURN")
    public static let daTurnForkRight = IconId(id: 48, name: "DA_TURN_FORK_RIGHT")
    public static let daTurnGenericRoundabout = IconId(id: 49, name: "DA_TURN_GENERIC_ROUNDABOUT")
    public static let daTurnRampRight = IconId(id: 50, name: "DA_TURN_RAMP_RIGHT")
    public static let daTurnRoundaboutExit = IconId(id: 51, name: "DA_TURN_ROUNDABOUT_EXIT")
    public static let daTurnArriveRight = IconId(id: 52, name: "DA_TURN_ARRIVE_RIGHT")
    public static let daTurnLeft = IconId(id: 53, name: "DA_TURN_LEFT")
    public static let daTurnSharpLeft = IconId(id: 54, name: "DA_TURN_SHARP_LEFT")
    public static let daTurnSlightLeft = IconId(id: 55, name: "DA_TURN_SLIGHT_LEFT")
    public static let daTurnUturnLeft = IconId(id: 56, name: "DA_TURN_UTURN_LEFT")
    public static let daTurnForkLeft = IconId(id: 57, name: "DA_TURN_FORK_LEFT")
    public static let daTurnGenericRoundaboutLeft = IconId(id: 58, name: "DA_TURN_GENERIC_ROUNDABOUT_LEFT")
    public static let daTurnRampLeft = IconId(id: 59, name: "DA_TURN_RAMP_LEFT")
    public static let daTurnRoundaboutExitLeft = IconId(id: 60, name: "DA_TURN_ROUNDABOUT_EXIT_LEFT")
    public static let daTurnArriveLeft = IconId(id: 61, name: "DA_TURN_ARRIVE_LEFT")

    // Roundabouts Right
    public static let daTurnRoundabout1 = IconId(id: 62, name: "DA_TURN_ROUNDABOUT_1")
    public static let daTurnRoundabout2 = IconId(id: 63, name: "DA_TURN_ROUNDABOUT_2")
    public static let daTurnRoundabout3 = IconId(id: 64, name: "DA_TURN_ROUNDABOUT_3")
    public static let daTurnRoundabout4 = IconId(id: 65, name: "DA_TURN_ROUNDABOUT_4")
    public static let daTurnRoundabout5 = IconId(id: 66, name: "DA_TURN_ROUNDABOUT_5")
    public static let daTurnRoundabout6 = IconId(id: 67, name: "DA_TURN_ROUNDABOUT_6")
    public static let daTurnRoundabout7 = IconId(id: 68, name: "DA_TURN_ROUNDABOUT_7")
    public static let daTurnRoundabout8 = IconId(id: 69, name: "DA_TURN_ROUNDABOUT_8")

    // Roundabouts Left
    public static let daTurnRoundabout1Left = IconId(id: 70, name: "DA_TURN_ROUNDABOUT_1_LEFT")
    public static let daTurnRoundabout2Left = IconId(id: 71, name: "DA_TURN_ROUNDABOUT_2_LEFT")
    public static let daTurnRoundabout3Left = IconId(id: 72, name: "DA_TURN_ROUNDABOUT_3_LEFT")
    public static let daTurnRoundabout4Left = IconId(id: 73, name: "DA_TURN_ROUNDABOUT_4_LEFT")
    public static let daTurnRoundabout5Left = IconId(id: 74, name: "DA_TURN_ROUNDABOUT_5_LEFT")
    public static let daTurnRoundabout6Left = IconId(id: 75, name: "DA_TURN_ROUNDABOUT_6_LEFT")
    public static let daTurnRoundabout7Left = IconId(id: 76, name: "DA_TURN_ROUNDABOUT_7_LEFT")
    public static let daTurnRoundabout8Left = IconId(id: 77, name: "DA_TURN_ROUNDABOUT_8_LEFT")

    // Special Indicators
    public static let daTurnFerry = IconId(id: 78, name: "DA_TURN_FERRY")
    public static let daYens = IconId(id: 79, name: "DA_YENS")
    public static let daConstruction = IconId(id: 80, name: "DA_CONSTRUCTION")
    public static let daRotate = IconId(id: 81, name: "DA_ROTATE")
    public static let daRotateLeft = IconId(id: 82, name: "DA_ROTATE_LEFT")
    public static let daFlagEnd = IconId(id: 83, name: "DA_FLAG_END")
    public static let daFlagA = IconId(id: 84, name: "DA_FLAG_A")
    public static let daFlagB = IconId(id: 85, name: "DA_FLAG_B")

    // Telephony, PDI, DFU, Volume
    public static let dfuWarning = IconId(id: 86, name: "DFU_WARNING")
    public static let dfuDownload = IconId(id: 87, name: "DFU_DOWNLOAD")
    public static let dfuUpload = IconId(id: 88, name: "DFU_UPLOAD")
    public static let loading = IconId(id: 89, name: "LOADING")
    public static let activeNavigation = IconId(id: 92, name: "ACTIVE_NAVIGATION")
    public static let activeCall = IconId(id: 93, name: "ACTIVE_CALL")
    public static let activeMusic = IconId(id: 94, name: "ACTIVE_MUSIC")
    public static let nearbyPlaces = IconId(id: 95, name: "NEARBY_PLACES")
    public static let favoritePlace = IconId(id: 96, name: "FAVORITE_PLACE")
    public static let noFavorite = IconId(id: 97, name: "NO_FAVORITE")
    public static let placeResult = IconId(id: 98, name: "PLACE_RESULT")
    public static let noResults = IconId(id: 99, name: "NO_RESULTS")
    public static let noNetwork = IconId(id: 100, name: "NO_NETWORK")
    public static let cancel = IconId(id: 101, name: "CANCEL")
    public static let navigationEnded = IconId(id: 102, name: "NAVIGATION_ENDED")
    public static let favoriteContact = IconId(id: 103, name: "FAVORITE_CONTACT")
    public static let contactResult = IconId(id: 104, name: "CONTACT_RESULT")
    public static let sim = IconId(id: 105, name: "SIM")
    public static let hangUp = IconId(id: 106, name: "HANG_UP")
    public static let incomingCall = IconId(id: 107, name: "INCOMING_CALL")
    public static let incomingMessage = IconId(id: 108, name: "INCOMING_MESSAGE")
    public static let reply = IconId(id: 109, name: "REPLY")
    public static let retry = IconId(id: 110, name: "RETRY")
    public static let musicPlayer = IconId(id: 111, name: "MUSIC_PLAYER")
    public static let gasStation = IconId(id: 112, name: "GAS_STATION")
    public static let atm = IconId(id: 113, name: "ATM")
    public static let parking = IconId(id: 114, name: "PARKING")
    public static let convenienceStore = IconId(id: 115, name: "CONVENIENCE_STORE")
    public static let repairShop = IconId(id: 116, name: "REPAIR_SHOP")
    public static let volumeStatic = IconId(id: 117, name: "VOLUME_STATIC")
    public static let volumeLevel0 = IconId(id: 118, name: "VOLUME_LEVEL_0")
    public static let volumeLevel1 = IconId(id: 119, name: "VOLUME_LEVEL_1")
    public static let volumeLevel2 = IconId(id: 120, name: "VOLUME_LEVEL_2")
    public static let volumeLevel3 = IconId(id: 121, name: "VOLUME_LEVEL_3")
    public static let volumeLevel4 = IconId(id: 122, name: "VOLUME_LEVEL_4")
    public static let volumeLevel5 = IconId(id: 123, name: "VOLUME_LEVEL_5")

    /// Every icon in catalogue order; ``fromId(_:)`` resolves an id to the first entry that carries it.
    public static let allCases: [IconId] = [
        .icNone, .menuArrowLeft, .menuArrowRight, .menuArrowUp,
        .menuArrowDown, .menuArrowRightBig, .liveArrowLeft, .liveArrowRight,
        .liveArrowUp, .liveArrowDown, .popupArrowLeft, .popupArrowRight,
        .popupArrowUp, .popupArrowDown, .liveCancelOneButton, .liveHangUpOneButton,
        .livePlay, .livePause, .liveNext, .liveRetry,
        .liveSend, .liveCancelTwoButtons, .liveAccept, .liveVolumeDown,
        .liveVolumeUp, .liveHangUpTwoButtons, .liveCall, .liveReply,
        .liveNegative, .popupCancel, .popupHangup, .popupCall,
        .popupPlay, .popupPause, .popupNext, .popupRetry,
        .popupSend, .popupAccept, .popupVolumeDown, .popupVolumeUp,
        .popupReply, .call, .navigation, .music,
        .message, .volume, .search, .mic,
        .review, .send, .weatherSunny, .weatherClear,
        .weatherSunAndCloud, .weatherCloudy, .weatherRain, .weatherStorm,
        .weatherSnow, .weatherFog, .forecast, .noWeather,
        .daLaneDots, .daLaneStraightTall, .daLaneStraight, .daLaneStub,
        .daLaneguidanceTick, .daLaneNormalShort, .daLaneNormal, .daLaneSharpShort,
        .daLaneSharp, .daLaneSlightTall, .daLaneSlight, .daLaneUturnShort,
        .daLaneUturn, .daLaneNormalShortLeft, .daLaneNormalLeft, .daLaneSharpShortLeft,
        .daLaneSharpLeft, .daLaneSlightTallLeft, .daLaneSlightLeft, .daLaneUturnShortLeft,
        .daLaneUturnLeft, .daTurnStraight, .daTurnArrive, .daTurnDepart,
        .daTurnGenericMerge, .daTurnMylocation, .daTurnRight, .daTurnSharpRight,
        .daTurnSlightRight, .daTurnUturn, .daTurnForkRight, .daTurnGenericRoundabout,
        .daTurnRampRight, .daTurnRoundaboutExit, .daTurnArriveRight, .daTurnLeft,
        .daTurnSharpLeft, .daTurnSlightLeft, .daTurnUturnLeft, .daTurnForkLeft,
        .daTurnGenericRoundaboutLeft, .daTurnRampLeft, .daTurnRoundaboutExitLeft, .daTurnArriveLeft,
        .daTurnRoundabout1, .daTurnRoundabout2, .daTurnRoundabout3, .daTurnRoundabout4,
        .daTurnRoundabout5, .daTurnRoundabout6, .daTurnRoundabout7, .daTurnRoundabout8,
        .daTurnRoundabout1Left, .daTurnRoundabout2Left, .daTurnRoundabout3Left, .daTurnRoundabout4Left,
        .daTurnRoundabout5Left, .daTurnRoundabout6Left, .daTurnRoundabout7Left, .daTurnRoundabout8Left,
        .daTurnFerry, .daYens, .daConstruction, .daRotate,
        .daRotateLeft, .daFlagEnd, .daFlagA, .daFlagB,
        .dfuWarning, .dfuDownload, .dfuUpload, .loading,
        .activeNavigation, .activeCall, .activeMusic, .nearbyPlaces,
        .favoritePlace, .noFavorite, .placeResult, .noResults,
        .noNetwork, .cancel, .navigationEnded, .favoriteContact,
        .contactResult, .sim, .hangUp, .incomingCall,
        .incomingMessage, .reply, .retry, .musicPlayer,
        .gasStation, .atm, .parking, .convenienceStore,
        .repairShop, .volumeStatic, .volumeLevel0, .volumeLevel1,
        .volumeLevel2, .volumeLevel3, .volumeLevel4, .volumeLevel5,
    ]
}
