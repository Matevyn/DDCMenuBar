import Cocoa
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private var popover: NSPopover?
    private var eventMonitor: Any?

    private let controller = DDCController()

    func applicationDidFinishLaunching(_ notification: Notification) {
        controller.writeToLog("App launched at \(Date())")

        controller.onConnectionStateChanged = { [weak self] connected in
            if connected {
                self?.showStatusItem()
            } else {
                self?.hideStatusItemAndReleaseUI()
            }
        }

        controller.startMonitoring()
    }

    func applicationWillTerminate(_ notification: Notification) {
        controller.stopAllActivity()
        if let monitor = eventMonitor {
            NSEvent.removeMonitor(monitor)
        }
    }

    private func showStatusItem() {
        guard statusItem == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.image = NSImage(systemSymbolName: "display", accessibilityDescription: "DDCMenuBar")
            button.action = #selector(statusBarClicked(_:))
            button.target = self
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        self.statusItem = item
    }

    private func hideStatusItemAndReleaseUI() {
        closePopover()
        popover = nil
        if let item = statusItem {
            NSStatusBar.system.removeStatusItem(item)
            statusItem = nil
        }
    }

    private func ensurePopover() -> NSPopover {
        if let existing = popover {
            return existing
        }
        let newPopover = NSPopover()
        newPopover.behavior = .transient
        newPopover.animates = true
        let rootView = PopoverView(controller: controller) {
            NSApplication.shared.terminate(nil)
        }
        let hostingController = NSHostingController(rootView: rootView)
        hostingController.sizingOptions = .preferredContentSize
        newPopover.contentViewController = hostingController
        self.popover = newPopover
        return newPopover
    }

    @objc private func statusBarClicked(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else {
            togglePopover(sender)
            return
        }

        if event.type == .rightMouseUp {
            let menu = NSMenu()
            let quitItem = NSMenuItem(title: "Ukončiť DDCMenuBar", action: #selector(quitApp), keyEquivalent: "q")
            quitItem.target = self
            menu.addItem(quitItem)
            statusItem?.menu = menu
            statusItem?.button?.performClick(nil)
            statusItem?.menu = nil
        } else {
            togglePopover(sender)
        }
    }

    private func togglePopover(_ sender: NSStatusBarButton) {
        let pop = ensurePopover()
        if pop.isShown {
            closePopover()
        } else {
            controller.refreshMonitorInfo()
            pop.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
            pop.contentViewController?.view.window?.makeKey()

            eventMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                Task { @MainActor in
                    self?.closePopover()
                }
            }
        }
    }

    private func closePopover() {
        popover?.performClose(nil)
        if let monitor = eventMonitor {
            NSEvent.removeMonitor(monitor)
            eventMonitor = nil
        }
    }

    @objc private func quitApp() {
        NSApplication.shared.terminate(nil)
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.run()
}
