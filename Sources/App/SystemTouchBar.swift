// Bridge to Apple's unofficial Touch Bar APIs, which show an item even while another app is in front.
// If Apple removes them, this stops working but does not crash.
import AppKit

@MainActor
enum SystemTouchBar {
    private static let dfr = dlopen(
        "/System/Library/PrivateFrameworks/DFRFoundation.framework/DFRFoundation", RTLD_NOW)

    private static let addTray = NSSelectorFromString("addSystemTrayItem:")
    private static let present = NSSelectorFromString("presentSystemModalTouchBar:systemTrayItemIdentifier:")
    private static let dismissSel = NSSelectorFromString("dismissSystemModalTouchBar:")

    static var isAvailable: Bool {
        let item = NSTouchBarItem.self as AnyObject
        let bar = NSTouchBar.self as AnyObject
        return dfr != nil
            && dlsym(dfr, "DFRElementSetControlStripPresenceForIdentifier") != nil
            && item.responds(to: addTray) && bar.responds(to: present) && bar.responds(to: dismissSel)
    }

    static func addToControlStrip(_ item: NSTouchBarItem) {
        guard isAvailable else { return }
        typealias CloseBox = @convention(c) (Bool) -> Void
        if let p = dlsym(dfr, "DFRSystemModalShowsCloseBoxWhenFrontMost") {
            unsafeBitCast(p, to: CloseBox.self)(true)
        }
        _ = (NSTouchBarItem.self as AnyObject).perform(addTray, with: item)
        showInControlStrip(item.identifier)
    }

    static func showInControlStrip(_ id: NSTouchBarItem.Identifier) {
        typealias Presence = @convention(c) (NSString, Bool) -> Void
        guard let p = dlsym(dfr, "DFRElementSetControlStripPresenceForIdentifier") else { return }
        unsafeBitCast(p, to: Presence.self)(id.rawValue as NSString, true)
    }

    static func open(_ bar: NSTouchBar, from id: NSTouchBarItem.Identifier) {
        guard isAvailable else { return }
        _ = (NSTouchBar.self as AnyObject).perform(present, with: bar, with: id.rawValue as NSString)
    }

    static func close(_ bar: NSTouchBar) {
        guard isAvailable else { return }
        _ = (NSTouchBar.self as AnyObject).perform(dismissSel, with: bar)
    }
}
