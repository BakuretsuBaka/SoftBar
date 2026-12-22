import AppKit
import ApplicationServices
import Carbon.HIToolbox
import ServiceManagement

// MARK: - Sending keys

/// Regular keyboard key (F1–F12).
func pressKey(_ code: CGKeyCode) {
    let source = CGEventSource(stateID: .hidSystemState)
    for down in [true, false] {
        CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down)?.post(tap: .cghidEventTap)
    }
}

/// Special keys (volume, brightness, media). Values are NX_KEYTYPE_* from IOKit's ev_keymap.h.
func pressMediaKey(_ key: Int) {
    for down in [true, false] {
        let state = down ? 0xA : 0xB
        NSEvent.otherEvent(with: .systemDefined,
                           location: .zero,
                           modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(state << 8)),
                           timestamp: 0,
                           windowNumber: 0,
                           context: nil,
                           subtype: 8,
                           data1: (key << 16) | (state << 8),
                           data2: -1)?.cgEvent?.post(tap: .cghidEventTap)
    }
}

func openApp(_ path: String) {
    NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: path), configuration: .init())
}

// MARK: - Views

/// A button that works on the first click even though the panel never takes focus.
final class BarButton: NSButton {
    var handler: () -> Void = {}
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    init(title: String? = nil, symbol: String? = nil, label: String, width: CGFloat,
         repeats: Bool = false, handler: @escaping () -> Void) {
        super.init(frame: .zero)
        self.handler = handler
        bezelStyle = .regularSquare
        if let symbol, let image = NSImage(systemSymbolName: symbol, accessibilityDescription: label) {
            self.image = image
            imagePosition = .imageOnly
        } else {
            self.title = title ?? label
        }
        toolTip = label
        setAccessibilityLabel(label)
        target = self
        action = #selector(fire)
        if repeats { // hold to keep adjusting
            isContinuous = true
            setPeriodicDelay(0.4, interval: 0.12)
        }
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: width).isActive = true
        heightAnchor.constraint(equalToConstant: 34).isActive = true
    }

    required init?(coder: NSCoder) { fatalError("not used") }
    @objc private func fire() { handler() }
}

/// The bar's background. Dragging it (anywhere but a button) moves the bar.
final class BarBackground: NSVisualEffectView {
    var dropped: () -> Void = {}
    private var grab = NSPoint.zero

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? {
        let view = super.hitTest(point)
        return view == nil || view is BarButton || view?.superview is BarButton ? view : self
    }
    override func mouseDown(with event: NSEvent) { grab = event.locationInWindow }
    override func mouseDragged(with event: NSEvent) {
        let mouse = NSEvent.mouseLocation
        window?.setFrameOrigin(NSPoint(x: mouse.x - grab.x, y: mouse.y - grab.y))
    }
    override func mouseUp(with event: NSEvent) { dropped() }
}

enum Edge: String { case bottom, left, right }

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    var panel: NSPanel!
    var statusItem: NSStatusItem!
    var showingFunctionKeys = false
    var trusted = AXIsProcessTrusted()
    var edge = Edge(rawValue: UserDefaults.standard.string(forKey: "edge") ?? "") ?? .bottom
    /// Where the middle of the bar is, so it stays put when its size changes.
    var centre: NSPoint?

    func applicationDidFinishLaunching(_ notification: Notification) {
        panel = NSPanel(contentRect: .zero,
                        styleMask: [.nonactivatingPanel, .borderless],
                        backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.appearance = NSAppearance(named: .darkAqua)
        if let saved = UserDefaults.standard.string(forKey: "centre") {
            centre = NSPointFromString(saved)
        }
        rebuild()
        panel.orderFrontRegardless()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "keyboard", accessibilityDescription: "SoftBar")
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        registerHotKey()

        if !trusted {
            let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
            _ = AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary)
        }
        // Drop the warning as soon as permission is granted.
        Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            guard let self, AXIsProcessTrusted() != self.trusted else { return }
            self.trusted.toggle()
            self.rebuild()
        }
    }

    func buttons() -> [NSView] {
        var views: [NSView] = []
        if showingFunctionKeys {
            let codes: [CGKeyCode] = [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111]
            for (index, code) in codes.enumerated() {
                views.append(BarButton(title: "F\(index + 1)", label: "F\(index + 1)", width: 40) { pressKey(code) })
            }
        } else {
            func media(_ symbol: String, _ label: String, _ key: Int, repeats: Bool = false) -> BarButton {
                BarButton(symbol: symbol, label: label, width: 40, repeats: repeats) { pressMediaKey(key) }
            }
            views += [
                media("sun.min", "Brightness down", 3, repeats: true),
                media("sun.max", "Brightness up", 2, repeats: true),
                BarButton(symbol: "rectangle.3.group", label: "Mission Control", width: 40) {
                    openApp("/System/Applications/Mission Control.app")
                },
                media("light.min", "Keyboard light down", 22, repeats: true),
                media("light.max", "Keyboard light up", 21, repeats: true),
                media("backward.fill", "Previous", 18),
                media("playpause.fill", "Play or pause", 16),
                media("forward.fill", "Next", 17),
                media("speaker.slash.fill", "Mute", 7),
                media("speaker.wave.1.fill", "Volume down", 1, repeats: true),
                media("speaker.wave.3.fill", "Volume up", 0, repeats: true),
            ]
            let launchpad = "/System/Applications/Launchpad.app"
            if FileManager.default.fileExists(atPath: launchpad) {
                let button = BarButton(symbol: "square.grid.3x3", label: "Launchpad", width: 40) { openApp(launchpad) }
                views.insert(button, at: 3) // after Mission Control
            }
        }
        views.append(BarButton(title: showingFunctionKeys ? "back" : "fn", label: "Switch F-keys", width: 48) { [weak self] in
            guard let self else { return }
            self.showingFunctionKeys.toggle()
            // Rebuild after the click has finished, since it replaces the clicked button.
            DispatchQueue.main.async { self.rebuild() }
        })
        views.append(BarButton(symbol: "eye.slash", label: "Hide bar (⌃⌥B to show)", width: 34) { [weak self] in
            self?.toggleBar()
        })
        return views
    }

    /// ⌃⌥B shows or hides the bar from any app. Carbon hot keys need no extra permission.
    func registerHotKey() {
        var pressed = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            (NSApp.delegate as? AppDelegate)?.toggleBar()
            return noErr
        }, 1, &pressed, nil, nil)
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(UInt32(kVK_ANSI_B), UInt32(controlKey | optionKey),
                                         EventHotKeyID(signature: 0x53424152, id: 1),
                                         GetApplicationEventTarget(), 0, &ref)
        if status != noErr { NSLog("SoftBar: could not register the shortcut (\(status))") }
    }

    func rebuild() {
        var views = buttons()
        if !trusted {
            views.append(BarButton(title: "⚠︎ Allow access", label: "Open Accessibility settings", width: 120) {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
            })
        }
        let stack = NSStackView(views: views)
        stack.spacing = 4
        if edge == .bottom {
            stack.edgeInsets = NSEdgeInsets(top: 6, left: 14, bottom: 6, right: 14)
        } else {
            stack.orientation = .vertical
            stack.edgeInsets = NSEdgeInsets(top: 14, left: 6, bottom: 14, right: 6)
            // In a column every button gets the same width.
            for case let button as BarButton in views {
                button.constraints.first { $0.firstAttribute == .width }?.constant = 48
                if !trusted && button === views.last { button.title = "⚠︎" }
            }
        }

        let background = BarBackground()
        background.dropped = { [weak self] in self?.dropped() }
        background.material = .hudWindow
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        background.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: background.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: background.trailingAnchor),
            stack.topAnchor.constraint(equalTo: background.topAnchor),
            stack.bottomAnchor.constraint(equalTo: background.bottomAnchor),
        ])

        panel.contentView = background
        place(size: stack.fittingSize)
    }

    // MARK: Position

    func screenArea() -> NSRect {
        let screen = NSScreen.screens.first { centre != nil && $0.frame.contains(centre!) } ?? NSScreen.main
        return screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
    }

    func place(size: NSSize) {
        let area = screenArea()
        let middle = centre ?? NSPoint(x: area.midX, y: area.minY + 8 + size.height / 2)
        var x = middle.x - size.width / 2
        var y = middle.y - size.height / 2
        if edge == .left { x = area.minX + 8 }
        if edge == .right { x = area.maxX - size.width - 8 }
        // Never leave part of the bar off screen.
        x = max(area.minX, min(x, area.maxX - size.width))
        y = max(area.minY, min(y, area.maxY - size.height))
        panel.setFrame(NSRect(x: x, y: y, width: size.width, height: size.height), display: true)
    }

    /// Picks the layout from where the bar was let go.
    func dropped() {
        let frame = panel.frame
        var middle = NSPoint(x: frame.midX, y: frame.midY)
        let mouse = NSEvent.mouseLocation
        centre = mouse
        let area = screenArea()
        let nearBottom = frame.minY < area.minY + 60
        if mouse.x < area.minX + 80 || (!nearBottom && frame.minX <= area.minX + 10) {
            edge = .left
        } else if mouse.x > area.maxX - 80 || (!nearBottom && frame.maxX >= area.maxX - 10) {
            edge = .right
        } else {
            // Turning back into a row: centre it on the pointer's drop spot.
            if edge != .bottom { middle = mouse }
            edge = .bottom
            if abs(middle.x - area.midX) < 40 { middle.x = area.midX }
        }
        centre = middle
        UserDefaults.standard.set(edge.rawValue, forKey: "edge")
        UserDefaults.standard.set(NSStringFromPoint(middle), forKey: "centre")
        rebuild()
    }

    // MARK: Menu bar

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let toggle = menu.addItem(withTitle: panel.isVisible ? "Hide Bar" : "Show Bar", action: #selector(toggleBar), keyEquivalent: "b")
        toggle.keyEquivalentModifierMask = [.control, .option]
        let login = menu.addItem(withTitle: "Open at Login", action: #selector(toggleLogin), keyEquivalent: "")
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit SoftBar", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    }

    @objc func toggleBar() {
        if panel.isVisible { panel.orderOut(nil) } else { panel.orderFrontRegardless() }
    }

    @objc func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    // Opening the app again brings a hidden bar back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        panel.orderFrontRegardless()
        return true
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)

// `SoftBar --snapshot out.png` draws the bar to an image and exits (for checking the layout).
if let flag = CommandLine.arguments.firstIndex(of: "--snapshot"), CommandLine.arguments.count > flag + 1 {
    delegate.panel = NSPanel(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: false)
    delegate.panel.appearance = NSAppearance(named: .darkAqua)
    delegate.trusted = true
    delegate.edge = CommandLine.arguments.contains("left") ? .left : .bottom
    delegate.rebuild()
    let view = delegate.panel.contentView!
    view.layoutSubtreeIfNeeded()
    let image = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
    view.cacheDisplay(in: view.bounds, to: image)
    try! image.representation(using: .png, properties: [:])!
        .write(to: URL(fileURLWithPath: CommandLine.arguments[flag + 1]))
    exit(0)
}

app.run()
