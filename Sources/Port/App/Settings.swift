import Foundation

/// How the engine blurs what moves in a game.
enum MotionBlur: String, Codable, CaseIterable {
    case off
    /// Each frame is blended with the few before it. Only as smooth as the game is fast.
    case blend
    /// The engine works out how the picture moved and smears along it. Smooth at any frame rate.
    case flow

    var title: String {
        switch self {
        case .off: "Off"
        case .blend: "Blend"
        case .flow: "Smooth"
        }
    }

    /// What the engine is told: how, and how many milliseconds of motion to blur.
    var engineSetting: String {
        switch self {
        case .off: "off"
        case .blend: "blend 32"
        case .flow: "flow 16"
        }
    }

    /// Writes the choice where the engine looks for it. A running game picks it up within a second.
    func tellEngine() {
        try? engineSetting.write(to: Paths.motionBlur, atomically: true, encoding: .utf8)
    }
}

extension Settings {
    /// The engine looks for a file named "competitive" beside the motion blur's when a game starts: with it there,
    /// the game keeps two frames in hand, not three, and always has the raw mouse.
    func tellEngineAboutCompetitive() {
        let file = Paths.motionBlur.deletingLastPathComponent().appendingPathComponent("competitive")
        if competitive { try? Data().write(to: file) } else { try? FileManager.default.removeItem(at: file) }
    }
}

/// What draws the FPS counter.
enum FrameRateStyle: String, Codable, CaseIterable {
    /// Port's own: a bare number drawn into the game's frames by the add-on (engine/companion/counter.m).
    case port
    /// Apple's Metal overlay, cut down to its frame rate. It also writes frame times to the log (scripts/dev/fps.sh).
    case metal

    var title: String {
        switch self {
        case .port: "Port's"
        case .metal: "Apple's Metal overlay"
        }
    }
}

/// What a game that fills the screen gets.
enum FullScreen: String, Codable, CaseIterable {
    /// A full-screen space of its own, over the whole display.
    case wholeScreen
    /// The same, but below the notch: the game is told that the screen starts where the notch ends.
    case belowNotch
    /// As in Port 1.1: a window on top of everything else on the desktop, drawn by the window code of that version
    /// (`Paths.classic`), so none of what came after it runs.
    case desktop

    var title: String {
        switch self {
        case .wholeScreen: "Fill Screen"
        case .belowNotch: "Black Bar at Notch"
        case .desktop: "Classic"
        }
    }

    /// What the engine is told (PORT_FULLSCREEN_SPACE).
    var engineSetting: String {
        switch self {
        case .wholeScreen: "1"
        case .belowNotch: "2"
        case .desktop: "0"
        }
    }
}

/// How the library is laid out.
enum LibraryStyle: String, Codable, CaseIterable {
    /// Posters, each opening its own page.
    case grid
    /// A list down the side with the chosen game's page beside it.
    case sidebar

    var title: String { self == .grid ? "Grid" : "Sidebar" }
}

/// The user's choices, saved as Settings.json.
struct Settings: Codable, Equatable {
    /// Play starts games without showing Steam; Steam appears only when opened or to install something.
    var keepSteamInBackground = true
    /// Steam runs only while a game is open or something is downloading: it starts with a game and stops after it.
    var closeSteamWhenIdle = false
    /// A small FPS readout in the top-left corner of games.
    var frameRateCounter = false
    /// Which counter that is.
    var frameRateStyle = FrameRateStyle.port
    /// Note in the log what a game was doing each time it froze.
    var recordsFreezes = false
    /// What Home shows under your games.
    var showsFriends = true
    var showsThisWeek = true
    var showsAchievements = true
    var showsNews = true
    /// Patch notes drawn as cards: a card for each section, and what each line changed as a coloured tag.
    var patchNoteCards = true
    /// Home opens with the latest game's banner across the whole top, as it did up to 1.4, where now it is a card.
    var largeHomeBanner = false
    /// Motion blur the engine adds to games.
    var motionBlur = MotionBlur.off
    /// Less delay between hand and screen, for a little less frame rate. See `tellEngineAboutCompetitive`.
    var competitive = false
    /// Port asks Steam's questions in its own window where it knows how. See `SteamDoor`.
    var asksForSteam = false
    /// Show the game being played as your Discord status.
    var showOnDiscord = true
    /// Draw at the display's full Retina resolution: sharp text, more work for the GPU.
    var retina = true
    /// Where games that fill the screen go.
    var fullScreen = FullScreen.belowNotch
    /// How much of the display's own resolution games are given, from 0.5 to 1. Less is faster and softer.
    /// The display itself is never switched: the engine stretches each frame (patch 0042).
    var renderScale = 1.0
    static let renderScales = [1.0, 0.875, 0.75, 0.625, 0.5]
    var libraryStyle = LibraryStyle.sidebar
    /// Ease Port's own pages along between the trackpad's reports.
    var smoothScrolling = true
    /// Give each game a small app of its own, which puts it in the Games app and Spotlight.
    var showInGamesApp = true
    /// Played when a game has finished downloading.
    var downloadSound = DownloadSound.deepWater
    /// Port's own notification for that (`DownloadNotice`).
    var downloadNotice = true
    /// Played when Steam has stopped at a question, and when Port has a problem to tell of.
    var questionSound = true
    var problemSound = true
    /// Music while Port is being set up. The setup pages have a button for it.
    var setupMusic = true
    /// Look on GitHub now and then for a newer Port.
    var checksForUpdates = true
    /// How you rated games yourself, by app id. Goes before what Port measured.
    var ratings: [Int: PlayRating] = [:]
    /// Which app icon Port wears.
    var appIcon = AppIcon.portHole
    /// Which engine runs Steam and the games. Iridium 27 has a Steam of its own (`EngineKind`).
    /// Without a choice it is 26, so that nobody is moved; a first setup offers `EngineKind.recommended`.
    var engine = EngineKind.iridium26

    init() {}

    /// Missing keys keep their defaults, so a file saved by an older build still loads.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        keepSteamInBackground = (try? values.decode(Bool.self, forKey: .keepSteamInBackground)) ?? true
        closeSteamWhenIdle = (try? values.decode(Bool.self, forKey: .closeSteamWhenIdle)) ?? false
        frameRateCounter = (try? values.decode(Bool.self, forKey: .frameRateCounter)) ?? false
        frameRateStyle = (try? values.decode(FrameRateStyle.self, forKey: .frameRateStyle)) ?? .port
        recordsFreezes = (try? values.decode(Bool.self, forKey: .recordsFreezes)) ?? frameRateCounter   // once one setting
        showsFriends = (try? values.decode(Bool.self, forKey: .showsFriends)) ?? true
        showsThisWeek = (try? values.decode(Bool.self, forKey: .showsThisWeek)) ?? true
        showsAchievements = (try? values.decode(Bool.self, forKey: .showsAchievements)) ?? true
        showsNews = (try? values.decode(Bool.self, forKey: .showsNews)) ?? true
        patchNoteCards = (try? values.decode(Bool.self, forKey: .patchNoteCards)) ?? true
        largeHomeBanner = (try? values.decode(Bool.self, forKey: .largeHomeBanner)) ?? false
        motionBlur = (try? values.decode(MotionBlur.self, forKey: .motionBlur)) ?? .off
        competitive = (try? values.decode(Bool.self, forKey: .competitive)) ?? false
        asksForSteam = (try? values.decode(Bool.self, forKey: .asksForSteam)) ?? false
        showOnDiscord = (try? values.decode(Bool.self, forKey: .showOnDiscord)) ?? true
        retina = (try? values.decode(Bool.self, forKey: .retina)) ?? true
        fullScreen = (try? values.decode(FullScreen.self, forKey: .fullScreen)) ?? .belowNotch
        renderScale = (try? values.decode(Double.self, forKey: .renderScale)).flatMap { Settings.renderScales.contains($0) ? $0 : nil } ?? 1
        libraryStyle = (try? values.decode(LibraryStyle.self, forKey: .libraryStyle)) ?? .sidebar
        smoothScrolling = (try? values.decode(Bool.self, forKey: .smoothScrolling)) ?? true
        showInGamesApp = (try? values.decode(Bool.self, forKey: .showInGamesApp)) ?? true
        downloadSound = (try? values.decode(DownloadSound.self, forKey: .downloadSound)) ?? .deepWater
        downloadNotice = (try? values.decode(Bool.self, forKey: .downloadNotice)) ?? true
        questionSound = (try? values.decode(Bool.self, forKey: .questionSound)) ?? true
        problemSound = (try? values.decode(Bool.self, forKey: .problemSound)) ?? true
        setupMusic = (try? values.decode(Bool.self, forKey: .setupMusic)) ?? true
        checksForUpdates = (try? values.decode(Bool.self, forKey: .checksForUpdates)) ?? true
        ratings = (try? values.decode([Int: PlayRating].self, forKey: .ratings)) ?? [:]
        appIcon = (try? values.decode(AppIcon.self, forKey: .appIcon)) ?? .portHole
        engine = (try? values.decode(EngineKind.self, forKey: .engine)) ?? .iridium26
    }

    static func load() -> Settings {
        guard let data = try? Data(contentsOf: Paths.settings),
              let settings = try? JSONDecoder().decode(Settings.self, from: data) else { return Settings() }
        return settings
    }

    func save() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try? encoder.encode(self).write(to: Paths.settings, options: .atomic)
    }
}
