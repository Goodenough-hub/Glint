import Foundation
import Testing
@testable import GlintCore

@Suite struct PinPreferencesTests {
    private let image = CGSize(width: 400, height: 200)
    private let screen = CGSize(width: 1200, height: 900)

    @Test func defaultDoubleClickClosesOnlyTheSelectedPin() {
        let defaults = PinPreferences()
        var pin = PinPresentation()
        let other = PinPresentation()
        pin.doubleClick(defaults.doubleClick)
        #expect(pin.activeAction == .close)
        #expect(other.activeAction == nil)
        #expect(PinPreferences.DoubleClick.allCases.contains(.close))
    }

    @Test(arguments: ["originalSize", "hide", "halfOpacity"])
    func existingDoubleClickPreferencesRemainIntact(action: String) throws {
        let json = """
        {"scale":50,"opacity":41,"showBorder":false,"showShadow":false,"doubleClick":"\(action)"}
        """
        let saved = try JSONDecoder().decode(PinPreferences.self, from: Data(json.utf8))
        #expect(saved.doubleClick.rawValue == action)
        #expect(saved.opacity == 41)
        #expect(saved.scale == .half)
        #expect(!saved.showBorder)
        #expect(!saved.showShadow)
    }

    @Test func selectedRegionKeepsGlobalPointFrameRegardlessOfScreenAndScale() {
        var preferences = PinPreferences()
        preferences.scale = .half
        let visible = CGRect(origin: .zero, size: screen)
        for frame in [CGRect(x: -1700.5, y: -80, width: 1490, height: 860),
                      CGRect(x: 1524, y: 1010, width: 20, height: 13)] {
            var pin = PinPresentation()
            let initial = pin.initialFrame(at: frame, preferences: preferences, original: frame.size,
                                           visibleFrame: visible, cascadeIndex: 3)
            #expect(initial == frame)
            var updated = preferences
            updated.showShadow = false
            pin.update(from: preferences, to: updated)
            #expect(pin.size(for: updated, original: frame.size, screen: screen) == frame.size)
        }
    }

    @Test func clipboardUsesDefaultScaleAndCascadesFromVisibleCenter() {
        let visible = CGRect(x: -1200, y: 40, width: 1200, height: 900)
        var pin = PinPresentation()
        for index in [0, 1, 5] {
            let frame = pin.initialFrame(at: nil, preferences: PinPreferences(), original: image,
                                         visibleFrame: visible, cascadeIndex: index)
            let offset: CGFloat = index == 1 ? 24 : 0
            #expect(frame == CGRect(x: -750 + offset, y: 415 - offset, width: 300, height: 150))
        }
    }

    @Test func zoomKeepsPointerOverSameImagePointAndFitsVisibleArea() {
        let visible = CGRect(x: -1200, y: 40, width: 1200, height: 900)
        let frame = CGRect(x: -800, y: 300, width: 400, height: 200)
        let anchor = CGPoint(x: -700, y: 450)
        let zoom = PinPresentation.zoomedFrame(frame, by: 1.5, around: anchor,
                                               originalWidth: image.width, visibleFrame: visible)
        #expect(zoom == CGRect(x: -850, y: 225, width: 600, height: 300))
        let maximum = PinPresentation.zoomedFrame(frame, by: 100, around: anchor,
                                                  originalWidth: image.width, visibleFrame: visible)
        #expect(maximum.width == visible.width - 28)
        #expect(maximum.width == maximum.height * 2)
        #expect(visible.insetBy(dx: 14, dy: 14).contains(maximum))
    }

    @Test func tinySelectionCanZoomBackToOriginalSize() {
        let visible = CGRect(x: -1200, y: 40, width: 1200, height: 900)
        let tiny = CGRect(x: -800, y: 300, width: 18, height: 9)
        let enlarged = PinPresentation.zoomedFrame(tiny, by: 2, around: tiny.origin,
                                                   originalWidth: tiny.width, visibleFrame: visible)
        let restored = PinPresentation.zoomedFrame(enlarged, by: 0.4, around: tiny.origin,
                                                   originalWidth: tiny.width, visibleFrame: visible)
        #expect(restored == tiny)
        var pin = PinPresentation()
        pin.setManualSize(enlarged.size)
        pin.doubleClick(.originalSize)
        #expect(pin.size(for: PinPreferences(), original: tiny.size) == tiny.size)
        pin.doubleClick(.originalSize)
        #expect(pin.size(for: PinPreferences(), original: tiny.size) == enlarged.size)
    }

    @Test func customPreferencesRoundTrip() throws {
        var preferences = PinPreferences()
        preferences.opacity = 32
        preferences.scale = .enlarged
        preferences.showBorder = false
        preferences.showShadow = false
        preferences.doubleClick = .hide
        let data = try JSONEncoder().encode(preferences)
        #expect(try JSONDecoder().decode(PinPreferences.self, from: data) == preferences)
    }

    @Test func defaultScaleFitsScreenButOriginalSizeIsReversible() {
        var preferences = PinPreferences()
        preferences.doubleClick = .originalSize
        var pin = PinPresentation()
        let large = CGSize(width: 1920, height: 1080)
        #expect(pin.size(for: preferences, original: image, screen: screen) == CGSize(width: 300, height: 150))
        let fitted = pin.size(for: preferences, original: large, screen: screen)
        #expect(fitted == CGSize(width: 960, height: 540))
        pin.doubleClick(preferences.doubleClick)
        #expect(pin.size(for: preferences, original: large, screen: screen) == large)
        pin.doubleClick(preferences.doubleClick)
        #expect(pin.size(for: preferences, original: large, screen: screen) == fitted)
    }

    @Test func manualZoomSurvivesDoubleClickAndAppearanceChanges() {
        let preferences = PinPreferences()
        var pin = PinPresentation()
        let manual = CGSize(width: 480, height: 240)
        pin.setManualSize(manual)
        pin.doubleClick(.originalSize)
        #expect(pin.size(for: preferences, original: image, screen: screen) == image)
        pin.doubleClick(.originalSize)
        #expect(pin.size(for: preferences, original: image, screen: screen) == manual)

        var updated = preferences
        updated.opacity = 26
        pin.update(from: preferences, to: updated)
        #expect(pin.size(for: updated, original: image, screen: screen) == manual)
        updated.scale = .enlarged
        pin.update(from: preferences, to: updated)
        #expect(pin.size(for: updated, original: image, screen: screen) == CGSize(width: 500, height: 250))
    }

    @Test func halfOpacityAndHidingAreTemporaryAndIndependentPerPin() {
        var preferences = PinPreferences()
        preferences.opacity = 82
        var pin = PinPresentation()
        let otherPin = PinPresentation()
        pin.doubleClick(.halfOpacity)
        #expect(pin.opacity(for: preferences) == 0.5)
        #expect(otherPin.opacity(for: preferences) == 0.82)
        pin.doubleClick(.halfOpacity)
        #expect(pin.opacity(for: preferences) == 0.82)
        pin.doubleClick(.hide)
        #expect(pin.activeAction == .hide)
        #expect(otherPin.activeAction == nil)
        pin.doubleClick(.hide)
        #expect(pin.activeAction == nil)
    }
}
