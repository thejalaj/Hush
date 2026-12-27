import AppKit
import AVFoundation
import Carbon.HIToolbox
import ServiceManagement

/// The shortcut that works in every app. Change it here and run build.sh again.
enum Shortcut {
    static let key = kVK_ANSI_M
    static let modifiers = controlKey | optionKey
    static let label = "⌃⌥M"
}

@main
enum Main {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.delegate = Hush.shared
        app.run()
    }
}

@MainActor
final class Hush: NSObject, NSApplicationDelegate {
    static let shared = Hush()

    private let keeper = MuteKeeper(store: .standard)
    private let banner = Banner()
    private var watcher: DeviceWatcher?
    private var statusItem: NSStatusItem?
    private var hotKey: EventHotKeyRef?
    private var recheck: Timer?
    private var probe: MicProbe?
    private var isUpdating = false
    private var mics: [(name: String, state: MicState)] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Start at the right end of the menu bar, where the notch can't hide it. Command-drag moves it, and that is remembered.
        let place = "NSStatusItem Preferred Position mute"
        if UserDefaults.standard.object(forKey: place) == nil { UserDefaults.standard.set(0.0, forKey: place) }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.autosaveName = "mute"
        item.isVisible = true
        item.button?.target = self
        item.button?.action = #selector(clicked)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        statusItem = item
        watcher = DeviceWatcher { MainActor.assumeIsolated { Hush.shared.sync() } }
        registerShortcut()
        sync()
    }

    /// Opening Hush again from Spotlight or Finder also switches the mic, in case the icon can't be seen.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        toggle()
        return false
    }

    // MARK: Muting

    func toggle() {
        keeper.isOn.toggle()
        sync()
        if !keeper.isOn {
            banner.show("Microphone on", symbol: "mic.fill", color: .systemGreen)
        } else if let live = stillLive {
            banner.show("\(live) can't be muted and is still live", symbol: "exclamationmark.triangle.fill", color: .systemYellow, seconds: 4)
        } else {
            banner.show("Microphone off", symbol: "mic.slash.fill", color: .systemRed)
        }
    }

    private var stillLive: String? { mics.first { $0.state == .cannotMute }?.name }

    private func sync() {
        let devices = InputDevice.all()
        watcher?.watch(devices)
        let states = keeper.sync(devices)
        mics = zip(devices, states).map { ($0.name, $1) }
        updateIcon()

        // Some drivers change without telling anyone, so look again now and then while muted.
        if keeper.isOn, recheck == nil {
            let timer = Timer(timeInterval: 2, repeats: true) { _ in
                MainActor.assumeIsolated { Hush.shared.sync() }
            }
            timer.tolerance = 0.5
            RunLoop.main.add(timer, forMode: .common) // also while a menu or message is open
            recheck = timer
        } else if !keeper.isOn {
            recheck?.invalidate()
            recheck = nil
        }
    }

    private func updateIcon() {
        guard let button = statusItem?.button else { return }
        let symbol: String, text: String, color: NSColor?
        if !keeper.isOn {
            (symbol, text, color) = ("mic.fill", "Microphone on", nil)
        } else if let live = stillLive {
            (symbol, text, color) = ("exclamationmark.triangle.fill", "\(live) is still live", .systemYellow)
        } else {
            (symbol, text, color) = ("mic.slash.fill", "Microphone off", .systemRed)
        }
        let tip = "\(text). Click to switch, right-click for more."
        if button.toolTip == tip { return }
        button.toolTip = tip
        var image = NSImage(systemSymbolName: symbol, accessibilityDescription: text)
        if let color {
            image = image?.withSymbolConfiguration(NSImage.SymbolConfiguration(paletteColors: [color]))
        }
        image?.isTemplate = color == nil
        button.image = image
    }

    // MARK: Shortcut

    private func registerShortcut() {
        var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { Hush.shared.toggle() } }
            return noErr
        }, 1, &event, nil, nil)
        registerHotKey()
    }

    private func registerHotKey() {
        let id = EventHotKeyID(signature: OSType(0x48555348), id: 1) // "HUSH"
        RegisterEventHotKey(UInt32(Shortcut.key), UInt32(Shortcut.modifiers), id, GetApplicationEventTarget(), 0, &hotKey)
    }

    // MARK: Menu

    @objc private func clicked() {
        let event = NSApp.currentEvent
        let wantsMenu = event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true
        guard wantsMenu, let item = statusItem else { return toggle() }
        sync()
        item.menu = makeMenu()
        item.button?.performClick(nil)
        item.menu = nil // so the next left click switches again
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        func add(_ title: String, _ action: Selector? = nil) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            item.isEnabled = action != nil
            menu.addItem(item)
            return item
        }
        let hint = hotKey == nil ? "" : "  (\(Shortcut.label))"
        _ = add((keeper.isOn ? "Unmute" : "Mute") + hint, #selector(toggleFromMenu))
        if hotKey == nil { _ = add("\(Shortcut.label) is taken by another app") }
        menu.addItem(.separator())
        if mics.isEmpty { _ = add("No microphones connected") }
        for mic in mics {
            let state: String
            switch mic.state {
            case .on: state = "on"
            case .muted: state = "muted"
            case .volumeZero: state = "volume held at zero"
            case .cannotMute: state = "STILL LIVE, can't be muted"
            }
            _ = add("\(mic.name): \(state)")
        }
        menu.addItem(.separator())
        _ = add("Test Microphone…", #selector(test))
        add("Open at Login", #selector(switchLogin)).state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(.separator())
        _ = add("Hush \(Updater.currentVersion)")
        _ = add(isUpdating ? "Updating…" : "Check for Updates…", isUpdating ? nil : #selector(checkForUpdates))
        menu.addItem(.separator())
        _ = add(keeper.isOn ? "Unmute and Quit" : "Quit", #selector(quit))
        return menu
    }

    @objc private func toggleFromMenu() { toggle() }

    @objc private func switchLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            say("Could not change Open at Login", error.localizedDescription)
        }
    }

    /// Only this item unmutes. Logging out or a crash leaves the mic muted.
    @objc private func quit() {
        keeper.isOn = false
        sync()
        NSApp.terminate(nil)
    }

    // MARK: Updates

    @objc private func checkForUpdates() {
        guard !isUpdating else { return }
        isUpdating = true
        Task { @MainActor in
            do {
                let latest = try await Updater.latestVersion()
                if isNewer(latest, than: Updater.currentVersion) {
                    show { Hush.shared.offer(latest) }
                } else {
                    isUpdating = false
                    say("Hush is up to date", "You have version \(Updater.currentVersion).")
                }
            } catch {
                isUpdating = false
                say("Could not check for updates", error.localizedDescription)
            }
        }
    }

    private func offer(_ version: String) {
        let alert = NSAlert()
        alert.messageText = "Hush \(version) is available"
        alert.informativeText = "You have \(Updater.currentVersion). Hush will download the new version from GitHub, build it and reopen. Your mic stays as it is now."
        alert.addButton(withTitle: "Update")
        alert.addButton(withTitle: "Not Now")
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else {
            isUpdating = false
            return
        }
        banner.show("Updating Hush…", symbol: "arrow.down.circle.fill", color: .systemBlue, seconds: 3)
        Task { @MainActor in
            do {
                try await Updater.install()
                reopen()
            } catch {
                isUpdating = false
                say("The update did not work", "You still have version \(Updater.currentVersion).\n\n\(error.localizedDescription)")
            }
        }
    }

    /// Starts the new version, then leaves without touching the mic. The new one reads the same saved state.
    private func reopen() {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        hotKey = nil
        let options = NSWorkspace.OpenConfiguration()
        options.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Updater.app, configuration: options) { _, error in
            let problem = error?.localizedDescription
            DispatchQueue.main.async { MainActor.assumeIsolated { Hush.shared.finishReopen(problem) } }
        }
    }

    private func finishReopen(_ problem: String?) {
        guard let problem else { return NSApp.terminate(nil) }
        isUpdating = false
        registerHotKey()
        say("Hush was updated but did not reopen", "Quit Hush and open it again from the Applications folder in your home folder. \(problem)")
    }

    // MARK: Test

    @objc private func test() {
        guard probe == nil else { return }
        AVCaptureDevice.requestAccess(for: .audio) { allowed in
            DispatchQueue.main.async { MainActor.assumeIsolated { Hush.shared.runTest(allowed) } }
        }
    }

    private func runTest(_ allowed: Bool) {
        guard probe == nil else { return }
        guard allowed else {
            // Without permission macOS sends silence, which would look like a pass.
            return say("Hush needs the microphone to test it", "Allow Hush in System Settings > Privacy & Security > Microphone. Muting works without this.")
        }
        let probe = MicProbe()
        do { try probe.start() } catch { return say("The test could not start", error.localizedDescription) }
        self.probe = probe
        let wasMuted = keeper.isOn
        banner.show("Testing. Say something…", symbol: "waveform", color: .systemBlue, seconds: 3)
        _ = Timer.scheduledTimer(withTimeInterval: 3, repeats: false) { _ in
            MainActor.assumeIsolated { Hush.shared.finishTest(wasMuted) }
        }
    }

    private func finishTest(_ wasMuted: Bool) {
        guard let probe else { return }
        self.probe = nil
        let peak = probe.stop()
        guard wasMuted == keeper.isOn else { return say("Test stopped", "The mic was switched during the test. Try again.") }
        guard let peak else { return say("No audio arrived", "The mic sent nothing at all, so this test proves nothing. Try again.") }
        let level = peak > 0 ? "\(Int((20 * log10(peak)).rounded())) dB" : "complete silence"
        let isSilent = peak < 0.00003 // about -90 dB, quieter than any live mic
        switch (wasMuted, isSilent) {
        case (true, true): say("Muted: nothing got through", "Loudest sound: \(level). This tests the mic selected in Sound settings.")
        case (true, false): say("Sound is still getting through", "Loudest sound: \(level). Do not rely on Hush for this mic.")
        case (false, true): say("The mic is on but silent", "Loudest sound: \(level). Check the input in Sound settings.")
        case (false, false): say("The mic is on and working", "Loudest sound: \(level). Mute it and test again to compare.")
        }
    }

    private func say(_ title: String, _ text: String) {
        show {
            let alert = NSAlert()
            alert.messageText = title
            alert.informativeText = text
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
        }
    }

    /// Opens a message from the run loop. Opened from the main queue, it would block the shortcut and mic changes until closed.
    private func show(_ body: @escaping @MainActor () -> Void) {
        RunLoop.main.perform { MainActor.assumeIsolated { body() } }
    }
}
