pragma Singleton
import QtQuick

// One place for every colour, font and timing. Light and dark only differ here.
QtObject {
    readonly property bool dark: ori.dark
    // Night: StandBy-style red, so the room stays dark and it's easy on sleepy eyes.
    readonly property bool red: ori.night && ori.nightSettings.red !== false

    readonly property color bg:      dark ? "#0d0d10" : "#f5f3ef"
    readonly property color ink:     red ? "#ff453a" : dark ? "#f5f5f7" : "#17161c"
    readonly property color muted:   red ? "#a3261f" : dark ? "#a1a1aa" : "#5d5b66"
    readonly property color track:   dark ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(0.09, 0.086, 0.11, 0.10)
    // Liquid Glass: set by the wallpaper layer (Wallpaper.qml). backdrop is the wallpaper,
    // already blurred once, so every glass panel can show its patch of it cheaply.
    property Item backdrop: null
    property Item lensBackdrop: null   // the wallpaper exactly as seen (sharp), for the glass digits to bend
    property bool wallOn: false
    readonly property color glass:   wallOn ? (dark ? Qt.rgba(0.14, 0.14, 0.17, 0.40) : Qt.rgba(1, 1, 1, 0.38))
                                            : (dark ? Qt.rgba(1, 1, 1, 0.08) : Qt.rgba(1, 1, 1, 0.72))
    readonly property color glassHi: dark ? Qt.rgba(1, 1, 1, 0.16) : Qt.rgba(1, 1, 1, 0.95)
    readonly property color line:    dark ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(1, 1, 1, 0.95)
    readonly property color shadow:  dark ? Qt.rgba(0, 0, 0, 0.45) : Qt.rgba(0.12, 0.12, 0.24, 0.10)
    readonly property color onTile:  "#ffffff"
    readonly property color onTileInk: "#17161c"

    // StandBy digit colours, four per palette (one per digit).
    readonly property var palettes: ({
        "blue":  { "light": ["#1d7fe6", "#56b8f2", "#2a90ee", "#7cc9f5"], "dark": ["#2f8cff", "#6cc4ff", "#3d9bff", "#8fd3ff"] },
        "coral": { "light": ["#f0544f", "#ff8a65", "#f26b5b", "#ffab91"], "dark": ["#ff6b5e", "#ff9a7a", "#ff7d6b", "#ffb59e"] },
        "mint":  { "light": ["#12a37a", "#4fd1a5", "#1db88a", "#7ee0bd"], "dark": ["#2ee6a6", "#7cf2c8", "#3fe0a8", "#a3f7d8"] },
        "lilac": { "light": ["#7c5cff", "#a98bff", "#8a6dff", "#c4b0ff"], "dark": ["#9b7dff", "#c2a8ff", "#a68dff", "#d6c8ff"] },
        // Kept for anyone who picked the old "glass" palette; the glass look is now a theme.
        "glass": { "light": ["#2f6fe4", "#5b8ff0", "#3b7be9", "#7aa6f5"], "dark": ["#8fb4ff", "#b3ccff", "#9dbdff", "#c9dbff"] }
    })
    readonly property var paletteNames: ["blue", "coral", "mint", "lilac"]
    readonly property var digits: red ? ["#ff3b30", "#e0352b", "#ff453a", "#c92f26"]
                                      : (palettes[ori.palette] || palettes["blue"])[dark ? "dark" : "light"]
    readonly property color accent: digits[0]

    // Lyric emphasis colours.
    readonly property var lyricAccents: red
        ? ["#ff6b5e", "#ff453a", "#ff8a7a", "#e0352b", "#ff9f8f"]
        : dark
        ? ["#ff6b6b", "#5ea2ff", "#a98bff", "#3ddc97", "#ff9f43"]
        : ["#e5484d", "#1f6feb", "#7c4dff", "#138a55", "#d9480f"]

    readonly property string clockFont: (ori.clockFace && ori.clockFace.font) ? ori.clockFace.font : ori.clockFont
    readonly property string uiFont: "Inter"
    readonly property string serifFont: "Instrument Serif"
    readonly property string posterFont: "Anton"        // heavy condensed capitals, for the Stage lyrics
    readonly property string typeFont: "Arimo"          // plain Helvetica/Arial-style, for the Typewriter lyrics

    readonly property int radius: 28
    readonly property int fast: 180
    readonly property int normal: 320
}
