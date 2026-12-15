import Cocoa
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var popover: NSPopover!
    private var controller: StayAwakeController!
    private var eventMonitor: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        controller = StayAwakeController()
        controller.onStateChange = { [weak self] in
            self?.updateStatusItem()
        }

        let contentView = ContentView(controller: controller) {
            NSApp.terminate(nil)
        }

        popover = NSPopover()
        popover.contentSize = NSSize(width: 312, height: 390)
        popover.behavior = .transient
        popover.animates = true
        popover.contentViewController = NSHostingController(rootView: contentView)

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.action = #selector(handleStatusItemClick(_:))
            button.target = self
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .medium)
        }

        updateStatusItem()

        eventMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            if let popover = self?.popover, popover.isShown {
                popover.performClose(nil)
            }
        }

        if !CommandLine.arguments.contains("--background") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                self?.showPopover()
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showPopover()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let eventMonitor {
            NSEvent.removeMonitor(eventMonitor)
        }
        controller?.shutdown()
    }

    private func updateStatusItem() {
        guard let button = statusItem.button else { return }
        let image = makeMenuBarIcon(active: controller.active)
        image.isTemplate = true
        button.image = image
        button.title = controller.menuBarTitle()
        button.toolTip = controller.active
            ? "Stay Awake: Active"
            : "Stay Awake: Idle"
    }

    private func makeMenuBarIcon(active: Bool) -> NSImage {
        let size = NSSize(width: 18, height: 14)
        let image = NSImage(size: size, flipped: false) { rect in
            NSColor.labelColor.setStroke()
            NSColor.labelColor.setFill()

            if active {
                let path = NSBezierPath()
                path.lineWidth = 1.6
                path.lineCapStyle = .round
                path.lineJoinStyle = .round

                let left = NSPoint(x: 1.5, y: rect.midY)
                let right = NSPoint(x: rect.maxX - 1.5, y: rect.midY)

                path.move(to: left)
                path.curve(
                    to: right,
                    controlPoint1: NSPoint(x: 5.5, y: rect.maxY - 1.0),
                    controlPoint2: NSPoint(x: rect.maxX - 5.5, y: rect.maxY - 1.0)
                )
                path.move(to: left)
                path.curve(
                    to: right,
                    controlPoint1: NSPoint(x: 5.5, y: 1.0),
                    controlPoint2: NSPoint(x: rect.maxX - 5.5, y: 1.0)
                )
                path.stroke()

                let dotRect = NSRect(x: rect.midX - 2.6, y: rect.midY - 2.6, width: 5.2, height: 5.2)
                NSBezierPath(ovalIn: dotRect).fill()
            } else {
                let path = NSBezierPath()
                path.lineWidth = 1.6
                path.lineCapStyle = .round
                path.move(to: NSPoint(x: 2.0, y: rect.midY + 1.0))
                path.curve(
                    to: NSPoint(x: rect.maxX - 2.0, y: rect.midY + 1.0),
                    controlPoint1: NSPoint(x: 6.0, y: rect.midY - 3.5),
                    controlPoint2: NSPoint(x: rect.maxX - 6.0, y: rect.midY - 3.5)
                )
                path.stroke()
            }
            return true
        }
        return image
    }

    @objc private func handleStatusItemClick(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else {
            togglePopover()
            return
        }

        if event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            showContextMenu()
        } else {
            togglePopover()
        }
    }

    private func showPopover() {
        guard let button = statusItem.button else { return }
        if !popover.isShown {
            NSApp.activate(ignoringOtherApps: true)
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    private func togglePopover() {
        if popover.isShown {
            popover.performClose(nil)
        } else {
            showPopover()
        }
    }

    private func showContextMenu() {
        if popover.isShown {
            popover.performClose(nil)
        }

        let menu = NSMenu()
        if controller.active {
            menu.addItem(withTitle: "Turn Off Stay Awake", action: #selector(menuTurnOff), keyEquivalent: "")
        } else {
            menu.addItem(withTitle: "Turn On (Indefinite)", action: #selector(menuTurnOnIndefinite), keyEquivalent: "")
        }

        menu.addItem(NSMenuItem.separator())
        menu.addItem(withTitle: "Stay Awake for 30m", action: #selector(menu30m), keyEquivalent: "")
        menu.addItem(withTitle: "Stay Awake for 1h", action: #selector(menu1h), keyEquivalent: "")
        menu.addItem(withTitle: "Stay Awake for 2h", action: #selector(menu2h), keyEquivalent: "")
        menu.addItem(withTitle: "Stay Awake for 4h", action: #selector(menu4h), keyEquivalent: "")

        menu.addItem(NSMenuItem.separator())
        menu.addItem(withTitle: "Sleep Display Now", action: #selector(menuSleepDisplay), keyEquivalent: "")
        menu.addItem(NSMenuItem.separator())
        menu.addItem(withTitle: "Quit Stay Awake", action: #selector(menuQuit), keyEquivalent: "q")

        for item in menu.items {
            item.target = self
        }

        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func menuTurnOff() { _ = controller.disable(eventReason: "Turned off from menu") }
    @objc private func menuTurnOnIndefinite() { _ = controller.enable(durationMinutes: nil, reason: "Menu indefinite") }
    @objc private func menu30m() { _ = controller.enable(durationMinutes: 30, reason: "Menu 30m") }
    @objc private func menu1h() { _ = controller.enable(durationMinutes: 60, reason: "Menu 1h") }
    @objc private func menu2h() { _ = controller.enable(durationMinutes: 120, reason: "Menu 2h") }
    @objc private func menu4h() { _ = controller.enable(durationMinutes: 240, reason: "Menu 4h") }
    @objc private func menuSleepDisplay() { _ = controller.sleepDisplayNow() }
    @objc private func menuQuit() { NSApp.terminate(nil) }
}
