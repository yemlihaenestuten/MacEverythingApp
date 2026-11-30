import AppKit
import SwiftUI
import Carbon
import Combine

struct Shortcut: Codable, Equatable {
    var keyCode: UInt32
    var modifiers: UInt32      // Carbon: cmdKey, shiftKey, optionKey, controlKey
    var label: String

    var display: String {
        var s = ""
        if modifiers & UInt32(controlKey) != 0 { s += "⌃" }
        if modifiers & UInt32(optionKey) != 0 { s += "⌥" }
        if modifiers & UInt32(shiftKey) != 0 { s += "⇧" }
        if modifiers & UInt32(cmdKey) != 0 { s += "⌘" }
        return s + label
    }

    static func carbonModifiers(_ f: NSEvent.ModifierFlags) -> UInt32 {
        var m: UInt32 = 0
        if f.contains(.command) { m |= UInt32(cmdKey) }
        if f.contains(.option) { m |= UInt32(optionKey) }
        if f.contains(.control) { m |= UInt32(controlKey) }
        if f.contains(.shift) { m |= UInt32(shiftKey) }
        return m
    }

    static func keyName(for event: NSEvent) -> String {
        let special: [UInt16: String] = [
            123: "←", 124: "→", 125: "↓", 126: "↑", 36: "↩", 48: "⇥", 49: "Space",
            51: "⌫", 117: "⌦", 116: "⇞", 121: "⇟", 115: "↖", 119: "↘",
            122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6",
            98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12"
        ]
        if let s = special[event.keyCode] { return s }
        return (event.charactersIgnoringModifiers ?? "?").uppercased()
    }
}

final class HotKeyManager {
    static let shared = HotKeyManager()
    private var refs: [UInt32: EventHotKeyRef] = [:]
    private var handlers: [UInt32: () -> Void] = [:]
    private var handlerInstalled = false

    @discardableResult
    func register(id: UInt32, shortcut: Shortcut, action: @escaping () -> Void) -> OSStatus {
        installHandlerIfNeeded()
        unregister(id: id)
        var ref: EventHotKeyRef?
        let hkID = EventHotKeyID(signature: 0x4F4D4E49, id: id)
        let status = RegisterEventHotKey(shortcut.keyCode, shortcut.modifiers, hkID,
                                         GetApplicationEventTarget(), 0, &ref)
        if status == noErr, let ref {
            refs[id] = ref
            handlers[id] = action
        }
        return status
    }

    func unregister(id: UInt32) {
        if let r = refs.removeValue(forKey: id) { UnregisterEventHotKey(r) }
        handlers[id] = nil
    }

    fileprivate func fire(_ id: UInt32) { handlers[id]?() }

    private func installHandlerIfNeeded() {
        guard !handlerInstalled else { return }
        handlerInstalled = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                 eventKind: UInt32(kEventHotKeyPressed))
        _ = InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var hk = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject),
                              EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &hk)
            let id = hk.id
            DispatchQueue.main.async { HotKeyManager.shared.fire(id) }
            return noErr
        }, 1, &spec, nil, nil)
    }
}

final class WindowShortcuts: ObservableObject {
    static let shared = WindowShortcuts()
    @Published private(set) var map: [String: Shortcut] = [:]
    @Published private(set) var status: [String: String] = [:]
    @Published private(set) var lastEvent = T("Henüz tetiklenmedi", "Not triggered yet")
    private let storeKey = "macEverythingApp.windowShortcuts"

    private init() {
        if let d = UserDefaults.standard.data(forKey: storeKey),
           let m = try? JSONDecoder().decode([String: Shortcut].self, from: d) {
            map = m
        }
    }

    func start() {
        for l in WindowLayout.allCases { registerHotKey(l) }
    }

    func suspend() {
        for l in WindowLayout.allCases { HotKeyManager.shared.unregister(id: hotKeyID(l)) }
    }

    func log(_ layout: WindowLayout, _ result: String, test: Bool = false) {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        lastEvent = "\(f.string(from: Date())) \(test ? T("Dene", "Test") : T("Kısayol", "Shortcut")): \(layout.shortTitle) → \(result)"
    }

    func note(_ text: String) { lastEvent = text }

    func set(_ shortcut: Shortcut?, for layout: WindowLayout) {
        if let s = shortcut {
            for (k, v) in map where v.keyCode == s.keyCode && v.modifiers == s.modifiers && k != layout.rawValue {
                map[k] = nil
                if let other = WindowLayout(rawValue: k) { registerHotKey(other) }
            }
        }
        map[layout.rawValue] = shortcut
        if let d = try? JSONEncoder().encode(map) { UserDefaults.standard.set(d, forKey: storeKey) }
        registerHotKey(layout)
    }

    private func hotKeyID(_ l: WindowLayout) -> UInt32 {
        UInt32((WindowLayout.allCases.firstIndex(of: l) ?? 0) + 1)
    }

    static var registeredText: String { T("Kayıtlı", "Registered") }

    private func describe(_ s: OSStatus) -> String {
        switch s {
        case noErr: return Self.registeredText
        case -9878: return T("Bu kombinasyonu başka bir uygulama veya macOS kullanıyor", "Another app or macOS already uses this combination")
        default: return T("Kaydedilemedi (kod \(s))", "Could not register (code \(s))")
        }
    }

    private func registerHotKey(_ layout: WindowLayout) {
        let id = hotKeyID(layout)
        if let s = map[layout.rawValue] {
            let r = HotKeyManager.shared.register(id: id, shortcut: s) { [weak self] in
                let result = WindowManager.apply(layout)
                self?.log(layout, result)
            }
            status[layout.rawValue] = describe(r)
        } else {
            HotKeyManager.shared.unregister(id: id)
            status[layout.rawValue] = nil
        }
    }
}

struct ShortcutRecorder: View {
    let layout: WindowLayout
    @ObservedObject private var store = WindowShortcuts.shared
    @State private var recording = false
    @State private var monitor: Any?

    var body: some View {
        VStack(alignment: .trailing, spacing: 2) {
            HStack(spacing: 6) {
                Button(action: toggle) {
                    Text(recording ? T("Tuşlara basın…", "Press keys…") : (store.map[layout.rawValue]?.display ?? T("Kısayol ata", "Set shortcut")))
                        .frame(minWidth: 110)
                }
                Button(T("Dene", "Test")) {
                    store.log(layout, WindowManager.apply(layout), test: true)
                }
                if store.map[layout.rawValue] != nil, !recording {
                    Button { store.set(nil, for: layout) } label: {
                        Image(systemName: "xmark.circle.fill")
                    }
                    .buttonStyle(.plain)
                }
            }
            if let s = store.status[layout.rawValue], s != WindowShortcuts.registeredText {
                Text(s).font(.caption2).foregroundStyle(.red)
            }
        }
        .onDisappear { stop() }
    }

    private func toggle() { recording ? stop() : start() }

    private func start() {
        recording = true
        store.suspend()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            if e.keyCode == 53 { stop(); return nil }
            let mods = Shortcut.carbonModifiers(e.modifierFlags)
            let needed = UInt32(cmdKey | controlKey)
            guard mods & needed != 0 else {
                NSSound.beep()
                store.note(T("Kombinasyon Cmd veya Ctrl içermeli", "The combination must include Cmd or Ctrl"))
                return nil
            }
            let s = Shortcut(keyCode: UInt32(e.keyCode), modifiers: mods, label: Shortcut.keyName(for: e))
            store.set(s, for: layout)
            stop()
            return nil
        }
    }

    private func stop() {
        if let m = monitor { NSEvent.removeMonitor(m) }
        monitor = nil
        recording = false
        store.start()
    }
}
