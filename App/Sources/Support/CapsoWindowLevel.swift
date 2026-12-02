// App/Sources/Support/CapsoWindowLevel.swift
import AppKit

/// The level Capso's capture chrome (selection overlay, capture toolbars, Quick Access cards,
/// recording HUD) floats at. Callers offset from it (`overlay + 1`, `overlay - 1`) to keep their
/// order relative to one another.
///
/// It has to clear Focus Bear, which floats its routine window at 999 and the blank windows that
/// cover secondary displays during a routine at 1499 (`assistiveTechHigh - 1`). `.screenSaver`
/// (1000) beat the routine window but not those covers, so a stack parked on a second display
/// vanished behind one. At the assistive-technology level the chrome ties with VoiceOver's caption
/// panel rather than covering it, and windows Capso orders in later still win the tie.
enum CapsoWindowLevel {
    static let overlay = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.assistiveTechHighWindow)))
}
