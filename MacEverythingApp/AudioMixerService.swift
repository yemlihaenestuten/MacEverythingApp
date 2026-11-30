import Foundation
import CoreAudio
import AppKit
import Darwin
import Combine

// MARK: - Core Audio yardımcıları

private func caHas(_ dev: AudioObjectID, _ addr: AudioObjectPropertyAddress) -> Bool {
    var a = addr
    return AudioObjectHasProperty(dev, &a)
}

private func caIsSettable(_ dev: AudioObjectID, _ addr: AudioObjectPropertyAddress) -> Bool {
    var a = addr
    var settable: DarwinBoolean = false
    let r = AudioObjectIsPropertySettable(dev, &a, &settable)
    return r == noErr && settable.boolValue
}

private func caGetU32(_ obj: AudioObjectID, _ selector: AudioObjectPropertySelector) -> UInt32? {
    var addr = AudioObjectPropertyAddress(mSelector: selector,
                                          mScope: kAudioObjectPropertyScopeGlobal,
                                          mElement: kAudioObjectPropertyElementMain)
    var value: UInt32 = 0
    var size = UInt32(MemoryLayout<UInt32>.size)
    let r = AudioObjectGetPropertyData(obj, &addr, 0, nil, &size, &value)
    return r == noErr ? value : nil
}

private func caGetPID(_ obj: AudioObjectID, _ selector: AudioObjectPropertySelector) -> pid_t? {
    var addr = AudioObjectPropertyAddress(mSelector: selector,
                                          mScope: kAudioObjectPropertyScopeGlobal,
                                          mElement: kAudioObjectPropertyElementMain)
    var value: pid_t = 0
    var size = UInt32(MemoryLayout<pid_t>.size)
    let r = AudioObjectGetPropertyData(obj, &addr, 0, nil, &size, &value)
    return r == noErr ? value : nil
}

private func caGetString(_ obj: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
    var addr = AudioObjectPropertyAddress(mSelector: selector,
                                          mScope: kAudioObjectPropertyScopeGlobal,
                                          mElement: kAudioObjectPropertyElementMain)
    var ref: CFString?
    var size = UInt32(MemoryLayout<CFString?>.size)
    let r = withUnsafeMutablePointer(to: &ref) { ptr -> OSStatus in
        AudioObjectGetPropertyData(obj, &addr, 0, nil, &size, ptr)
    }
    guard r == noErr, let s = ref else { return nil }
    return s as String
}

private func caGetProcessList() -> [AudioObjectID] {
    var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyProcessObjectList,
                                          mScope: kAudioObjectPropertyScopeGlobal,
                                          mElement: kAudioObjectPropertyElementMain)
    let sys = AudioObjectID(kAudioObjectSystemObject)
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(sys, &addr, 0, nil, &size) == noErr, size > 0 else { return [] }
    let count = Int(size) / MemoryLayout<AudioObjectID>.size
    var ids = [AudioObjectID](repeating: 0, count: count)
    let r = AudioObjectGetPropertyData(sys, &addr, 0, nil, &size, &ids)
    return r == noErr ? ids : []
}

private func caGetDeviceUID(_ dev: AudioObjectID) -> String? {
    var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDeviceUID,
                                          mScope: kAudioObjectPropertyScopeGlobal,
                                          mElement: kAudioObjectPropertyElementMain)
    var ref: CFString?
    var size = UInt32(MemoryLayout<CFString?>.size)
    let r = withUnsafeMutablePointer(to: &ref) { ptr -> OSStatus in
        AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, ptr)
    }
    guard r == noErr, let s = ref else { return nil }
    return s as String
}

private func caDefaultOutputDeviceID() -> AudioDeviceID? {
    var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                          mScope: kAudioObjectPropertyScopeGlobal,
                                          mElement: kAudioObjectPropertyElementMain)
    var id = AudioDeviceID(0)
    var size = UInt32(MemoryLayout<AudioDeviceID>.size)
    let r = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &id)
    return (r == noErr && id != 0) ? id : nil
}

/// Bir sürecin üst sürecinin PID'sini döndürür (aynı kullanıcıya ait süreçler için).
private func parentPID(of pid: pid_t) -> pid_t? {
    var info = kinfo_proc()
    var size = MemoryLayout<kinfo_proc>.stride
    var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
    let r = sysctl(&mib, u_int(mib.count), &info, &size, nil, 0)
    guard r == 0, size > 0 else { return nil }
    return info.kp_eproc.e_ppid
}

private func caProcessIsAlive(_ pid: pid_t) -> Bool {
    guard pid > 0 else { return false }
    if kill(pid, 0) == 0 { return true }
    return errno != ESRCH
}

// MARK: - Sistem (master) sesi

final class SystemVolumeService: ObservableObject {
    static let shared = SystemVolumeService()
    @Published var volume: Float = 0.5
    @Published var isMuted = false
    private var timer: Timer?

    func start() {
        guard timer == nil else { return }
        refresh()
        let t = Timer(timeInterval: 1.5, repeats: true) { [weak self] _ in self?.refresh() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    /// Ses penceresi kapanınca yoklamayı durdurur.
    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func outputDevice() -> AudioDeviceID? { caDefaultOutputDeviceID() }

    func refresh() {
        guard let dev = outputDevice() else { return }
        let mainAddr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyVolumeScalar,
                                                  mScope: kAudioDevicePropertyScopeOutput,
                                                  mElement: kAudioObjectPropertyElementMain)
        var v: Float32 = volume
        var size = UInt32(MemoryLayout<Float32>.size)
        var a = mainAddr
        if caHas(dev, mainAddr), AudioObjectGetPropertyData(dev, &a, 0, nil, &size, &v) == noErr {
            volume = v
        } else {
            var chAddr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyVolumeScalar,
                                                    mScope: kAudioDevicePropertyScopeOutput,
                                                    mElement: 1)
            if caHas(dev, chAddr), AudioObjectGetPropertyData(dev, &chAddr, 0, nil, &size, &v) == noErr {
                volume = v
            }
        }

        var mAddr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute,
                                               mScope: kAudioDevicePropertyScopeOutput,
                                               mElement: kAudioObjectPropertyElementMain)
        var m: UInt32 = 0
        var msize = UInt32(MemoryLayout<UInt32>.size)
        if caHas(dev, mAddr), AudioObjectGetPropertyData(dev, &mAddr, 0, nil, &msize, &m) == noErr {
            isMuted = m != 0
        }
    }

    func setVolume(_ v: Float) {
        let clamped = min(max(v, 0), 1)
        volume = clamped
        guard let dev = outputDevice() else { return }
        var value = clamped
        let size = UInt32(MemoryLayout<Float32>.size)

        var mainAddr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyVolumeScalar,
                                                  mScope: kAudioDevicePropertyScopeOutput,
                                                  mElement: kAudioObjectPropertyElementMain)
        if caHas(dev, mainAddr), caIsSettable(dev, mainAddr) {
            _ = AudioObjectSetPropertyData(dev, &mainAddr, 0, nil, size, &value)
            return
        }
        for ch: AudioObjectPropertyElement in [1, 2] {
            var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyVolumeScalar,
                                                  mScope: kAudioDevicePropertyScopeOutput,
                                                  mElement: ch)
            if caHas(dev, addr), caIsSettable(dev, addr) {
                _ = AudioObjectSetPropertyData(dev, &addr, 0, nil, size, &value)
            }
        }
    }

    func toggleMute() {
        guard let dev = outputDevice() else { return }
        var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute,
                                              mScope: kAudioDevicePropertyScopeOutput,
                                              mElement: kAudioObjectPropertyElementMain)
        guard caHas(dev, addr), caIsSettable(dev, addr) else { return }
        var newValue: UInt32 = isMuted ? 0 : 1
        let size = UInt32(MemoryLayout<UInt32>.size)
        if AudioObjectSetPropertyData(dev, &addr, 0, nil, size, &newValue) == noErr {
            isMuted = newValue != 0
        }
    }
}

// MARK: - Uygulama başına kademeli ses motoru (deneme → canlı)

@available(macOS 14.4, *)
final class AppGainEngine {
    let key: String
    var onStateChange: ((State) -> Void)?

    enum State: Equatable {
        case idle
        case probing
        case live
        case failed(String)
    }
    private(set) var state: State = .idle

    /// Gerçek zamanlı ses geri çağrısıyla ana iş parçacığı arasında paylaşılan durum.
    private final class RT: @unchecked Sendable {
        var gain: Float = 1
        var muted = false
        var isLive = false
        var sawSignal = false
    }
    private let rt = RT()

    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var aggregateID = AudioObjectID(kAudioObjectUnknown)
    private var ioProcID: AudioDeviceIOProcID?
    private var tapUUID = UUID()
    private var probeTimer: Timer?

    init(key: String) { self.key = key }

    func setGain(_ g: Float) { rt.gain = max(0, min(1, g)) }
    func setMuted(_ m: Bool) { rt.muted = m }

    func start(processObjectIDs: [AudioObjectID], outputDeviceUID: String) {
        probeTimer?.invalidate()
        teardownAudioObjects()
        guard !processObjectIDs.isEmpty else { return }

        rt.isLive = false
        rt.sawSignal = false
        state = .probing
        onStateChange?(.probing)

        guard createTapAndAggregate(processObjectIDs: processObjectIDs,
                                    outputDeviceUID: outputDeviceUID,
                                    muteBehavior: .unmuted) else {
            state = .failed(T("Ses yakalayıcı oluşturulamadı", "Could not create the audio tap"))
            onStateChange?(state)
            return
        }

        var elapsed: TimeInterval = 0
        let t = Timer(timeInterval: 0.25, repeats: true) { [weak self] timer in
            guard let self else { timer.invalidate(); return }
            elapsed += 0.25
            if self.rt.sawSignal {
                timer.invalidate()
                self.promoteToLive(processObjectIDs: processObjectIDs, outputDeviceUID: outputDeviceUID)
            } else if elapsed >= 3.0 {
                timer.invalidate()
                self.teardownAudioObjects()
                self.state = .failed(T("Ses algılanamadı. Sistem Ayarları > Gizlilik ve Güvenlik > Sistem Sesi Kaydı bölümünü kontrol edin.", "No audio detected. Check System Settings > Privacy & Security > System Audio Recording."))
                self.onStateChange?(self.state)
            }
        }
        RunLoop.main.add(t, forMode: .common)
        probeTimer = t
    }

    private func promoteToLive(processObjectIDs: [AudioObjectID], outputDeviceUID: String) {
        teardownAudioObjects()
        rt.isLive = true
        guard createTapAndAggregate(processObjectIDs: processObjectIDs,
                                    outputDeviceUID: outputDeviceUID,
                                    muteBehavior: .mutedWhenTapped) else {
            state = .failed(T("Canlıya geçilemedi", "Could not go live"))
            onStateChange?(state)
            return
        }
        state = .live
        onStateChange?(state)
    }

    @discardableResult
    private func createTapAndAggregate(processObjectIDs: [AudioObjectID], outputDeviceUID: String,
                                       muteBehavior: CATapMuteBehavior) -> Bool {
        guard !processObjectIDs.isEmpty else { return false }
        tapUUID = UUID()
        let desc = CATapDescription(stereoMixdownOfProcesses: processObjectIDs)
        desc.uuid = tapUUID
        desc.muteBehavior = muteBehavior
        var t = AudioObjectID(kAudioObjectUnknown)
        guard AudioHardwareCreateProcessTap(desc, &t) == noErr, t != kAudioObjectUnknown else { return false }
        tapID = t

        let aggUID = "com.maceverythingapp.gain." + tapUUID.uuidString
        let cfg: [String: Any] = [
            kAudioAggregateDeviceNameKey as String: "MacEverythingApp Gain \(key)",
            kAudioAggregateDeviceUIDKey as String: aggUID,
            kAudioAggregateDeviceIsPrivateKey as String: true,
            kAudioAggregateDeviceMainSubDeviceKey as String: outputDeviceUID,
            kAudioAggregateDeviceSubDeviceListKey as String: [
                [kAudioSubDeviceUIDKey as String: outputDeviceUID]
            ],
            kAudioAggregateDeviceTapListKey as String: [
                [kAudioSubTapUIDKey as String: tapUUID.uuidString,
                 kAudioSubTapDriftCompensationKey as String: true]
            ]
        ]
        var agg = AudioObjectID(kAudioObjectUnknown)
        guard AudioHardwareCreateAggregateDevice(cfg as CFDictionary, &agg) == noErr, agg != kAudioObjectUnknown else {
            _ = AudioHardwareDestroyProcessTap(tapID)
            tapID = AudioObjectID(kAudioObjectUnknown)
            return false
        }
        aggregateID = agg

        let rtRef = self.rt
        var procID: AudioDeviceIOProcID?
        let status = AudioDeviceCreateIOProcIDWithBlock(&procID, agg, nil) { _, inInputData, _, outOutputData, _ in
            AppGainEngine.render(rt: rtRef, input: inInputData, output: outOutputData)
        }
        guard status == noErr, let pid = procID else {
            _ = AudioHardwareDestroyAggregateDevice(agg)
            aggregateID = AudioObjectID(kAudioObjectUnknown)
            _ = AudioHardwareDestroyProcessTap(tapID)
            tapID = AudioObjectID(kAudioObjectUnknown)
            return false
        }
        ioProcID = pid
        guard AudioDeviceStart(agg, pid) == noErr else {
            _ = AudioDeviceDestroyIOProcID(agg, pid)
            ioProcID = nil
            _ = AudioHardwareDestroyAggregateDevice(agg)
            aggregateID = AudioObjectID(kAudioObjectUnknown)
            _ = AudioHardwareDestroyProcessTap(tapID)
            tapID = AudioObjectID(kAudioObjectUnknown)
            return false
        }
        return true
    }

    private static func render(rt: RT, input: UnsafePointer<AudioBufferList>, output: UnsafeMutablePointer<AudioBufferList>) {
        let inList = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
        let outList = UnsafeMutableAudioBufferListPointer(output)

        if !rt.isLive {
            // Deneme aşaması: gerçek çıkışa hiçbir şey yazılmaz, yalnızca sinyal izlenir.
            if !rt.sawSignal {
                outer: for i in 0..<inList.count {
                    guard let inData = inList[i].mData else { continue }
                    let count = Int(inList[i].mDataByteSize) / MemoryLayout<Float32>.size
                    guard count > 0 else { continue }
                    let ptr = inData.assumingMemoryBound(to: Float32.self)
                    let step = max(1, count / 32)
                    var j = 0
                    while j < count {
                        if abs(ptr[j]) > 0.0005 { rt.sawSignal = true; break outer }
                        j += step
                    }
                }
            }
            for i in 0..<outList.count {
                guard let outData = outList[i].mData else { continue }
                memset(outData, 0, Int(outList[i].mDataByteSize))
            }
            return
        }

        let g = rt.muted ? 0 : rt.gain
        for i in 0..<outList.count {
            guard let outData = outList[i].mData else { continue }
            let frameCount = Int(outList[i].mDataByteSize) / MemoryLayout<Float32>.size
            let outPtr = outData.assumingMemoryBound(to: Float32.self)
            if i < inList.count, let inData = inList[i].mData {
                let inFrameCount = Int(inList[i].mDataByteSize) / MemoryLayout<Float32>.size
                let inPtr = inData.assumingMemoryBound(to: Float32.self)
                let n = min(frameCount, inFrameCount)
                for f in 0..<n { outPtr[f] = inPtr[f] * g }
                for f in n..<frameCount { outPtr[f] = 0 }
            } else {
                memset(outData, 0, Int(outList[i].mDataByteSize))
            }
        }
    }

    func stop() {
        probeTimer?.invalidate()
        probeTimer = nil
        teardownAudioObjects()
        state = .idle
    }

    private func teardownAudioObjects() {
        if let pid = ioProcID, aggregateID != AudioObjectID(kAudioObjectUnknown) {
            _ = AudioDeviceStop(aggregateID, pid)
            _ = AudioDeviceDestroyIOProcID(aggregateID, pid)
        }
        ioProcID = nil
        if aggregateID != AudioObjectID(kAudioObjectUnknown) {
            _ = AudioHardwareDestroyAggregateDevice(aggregateID)
            aggregateID = AudioObjectID(kAudioObjectUnknown)
        }
        if tapID != AudioObjectID(kAudioObjectUnknown) {
            _ = AudioHardwareDestroyProcessTap(tapID)
            tapID = AudioObjectID(kAudioObjectUnknown)
        }
    }

    deinit { teardownAudioObjects() }
}

// MARK: - Uygulama listesi ve karıştırıcı

struct AudioApp: Identifiable, Equatable {
    let id: String                        // uygulamanın bundle kimliği (yoksa "pid:<n>")
    let name: String
    let icon: NSImage?
    var processObjectIDs: [AudioObjectID] // o an ses üreten alt süreçler (boş olabilir)
}

final class AudioMixerService: ObservableObject {
    static let shared = AudioMixerService()

    @Published private(set) var apps: [AudioApp] = []
    @Published private(set) var mutedKeys: Set<String> = []
    @Published private(set) var volumes: [String: Float] = [:]
    @Published private(set) var statusText: [String: String] = [:]
    @Published var errorMessage: String?

    private var timer: Timer?
    private var ownerPIDs: [String: pid_t] = [:]
    private var lastAppliedIDs: [String: [AudioObjectID]] = [:]
    private var engines: [String: Any] = [:]

    func start() {
        guard timer == nil else { return }
        refresh()
        let t = Timer(timeInterval: 1.5, repeats: true) { [weak self] _ in self?.refresh() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    /// Ses penceresi kapanınca çağrılır. Sesi kısılmış ya da susturulmuş bir uygulama varsa yoklama
    /// sürer (uygulamanın ses süreçleri değişince motorun yeniden kurulması gerekir); yoksa durur.
    func stopIfIdle() {
        guard engines.isEmpty else { return }
        timer?.invalidate()
        timer = nil
    }

    func refresh() {
        guard #available(macOS 14.4, *) else {
            errorMessage = T("Uygulama başına ses kontrolü macOS 14.4 ve üzerini gerektirir", "Per-app volume requires macOS 14.4 or later")
            return
        }
        let me = ProcessInfo.processInfo.processIdentifier
        var currentIDs: [String: [AudioObjectID]] = [:]
        var meta: [String: (name: String, icon: NSImage?, pid: pid_t)] = [:]

        for obj in caGetProcessList() {
            guard let running = caGetU32(obj, kAudioProcessPropertyIsRunningOutput), running != 0,
                  let pid = caGetPID(obj, kAudioProcessPropertyPID), pid > 0, pid != me else { continue }
            let owner = resolveOwningApp(pid: pid)
            let procBundleID = caGetString(obj, kAudioProcessPropertyBundleID)
            if owner == nil, let b = procBundleID, b.hasPrefix("com.apple.") { continue }
            let key = owner?.bundleIdentifier ?? procBundleID ?? "pid:\(pid)"
            let ownerPID = owner?.processIdentifier ?? pid
            meta[key] = (owner?.localizedName ?? procBundleID ?? "PID \(pid)", owner?.icon, ownerPID)
            currentIDs[key, default: []].append(obj)
        }

        for (key, m) in meta { ownerPIDs[key] = m.pid }
        for key in Array(ownerPIDs.keys) where !caProcessIsAlive(ownerPIDs[key] ?? -1) {
            stopEngine(forKey: key)
            ownerPIDs[key] = nil
            volumes[key] = nil
            mutedKeys.remove(key)
            statusText[key] = nil
        }

        var rows: [AudioApp] = []
        for key in ownerPIDs.keys {
            let existing = apps.first { $0.id == key }
            let name = meta[key]?.name ?? existing?.name ?? key
            let icon = meta[key]?.icon ?? existing?.icon
            let ids = currentIDs[key] ?? []
            rows.append(AudioApp(id: key, name: name, icon: icon, processObjectIDs: ids))

            let hasCustomSetting = (volumes[key].map { $0 != 1 } ?? false) || mutedKeys.contains(key)
            let running = engines[key] != nil

            if !ids.isEmpty, hasCustomSetting, !running {
                ensureEngine(forKey: key, processObjectIDs: ids)
            } else if !ids.isEmpty, running, lastAppliedIDs[key] != ids {
                rebuildEngine(forKey: key, processObjectIDs: ids)
            } else if ids.isEmpty, running {
                stopEngine(forKey: key)
            }
        }
        apps = rows.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private func resolveOwningApp(pid: pid_t) -> NSRunningApplication? {
        var current = pid
        for _ in 0..<6 {
            if let app = NSRunningApplication(processIdentifier: current) { return app }
            guard let parent = parentPID(of: current), parent > 1, parent != current else { break }
            current = parent
        }
        return nil
    }

    // MARK: - Genel API

    func toggleMute(_ app: AudioApp) {
        guard #available(macOS 14.4, *) else { return }
        let nowMuted = !mutedKeys.contains(app.id)
        if nowMuted { mutedKeys.insert(app.id) } else { mutedKeys.remove(app.id) }
        if let e = engines[app.id] as? AppGainEngine {
            e.setMuted(nowMuted)
        } else if !app.processObjectIDs.isEmpty {
            ensureEngine(forKey: app.id, processObjectIDs: app.processObjectIDs)
            (engines[app.id] as? AppGainEngine)?.setMuted(nowMuted)
        }
    }

    func setVolume(_ v: Float, for app: AudioApp) {
        guard #available(macOS 14.4, *) else { return }
        let clamped = max(0, min(1, v))
        volumes[app.id] = clamped
        if let e = engines[app.id] as? AppGainEngine {
            e.setGain(clamped)
        } else if !app.processObjectIDs.isEmpty {
            ensureEngine(forKey: app.id, processObjectIDs: app.processObjectIDs)
            (engines[app.id] as? AppGainEngine)?.setGain(clamped)
        }
    }

    @available(macOS 14.4, *)
    private func ensureEngine(forKey key: String, processObjectIDs: [AudioObjectID]) {
        guard engines[key] == nil, !processObjectIDs.isEmpty,
              let devID = caDefaultOutputDeviceID(), let uid = caGetDeviceUID(devID) else { return }
        let engine = AppGainEngine(key: key)
        engine.setGain(volumes[key] ?? 1)
        engine.setMuted(mutedKeys.contains(key))
        engine.onStateChange = { [weak self] state in
            DispatchQueue.main.async {
                switch state {
                case .idle, .live: self?.statusText[key] = nil
                case .probing: self?.statusText[key] = T("Bağlanıyor…", "Connecting…")
                case .failed(let msg): self?.statusText[key] = msg
                }
            }
        }
        engine.start(processObjectIDs: processObjectIDs, outputDeviceUID: uid)
        engines[key] = engine
        lastAppliedIDs[key] = processObjectIDs
    }

    @available(macOS 14.4, *)
    private func rebuildEngine(forKey key: String, processObjectIDs: [AudioObjectID]) {
        guard let devID = caDefaultOutputDeviceID(), let uid = caGetDeviceUID(devID),
              let engine = engines[key] as? AppGainEngine else { return }
        engine.start(processObjectIDs: processObjectIDs, outputDeviceUID: uid)
        lastAppliedIDs[key] = processObjectIDs
    }

    private func stopEngine(forKey key: String) {
        if #available(macOS 14.4, *), let e = engines[key] as? AppGainEngine {
            e.stop()
        }
        engines[key] = nil
        lastAppliedIDs[key] = nil
    }

    /// Acil durdur: tüm motorları anında serbest bırakır, ses hemen normale döner.
    func stopAll() {
        for key in Array(engines.keys) { stopEngine(forKey: key) }
        mutedKeys = []
        volumes = [:]
        statusText = [:]
    }

    /// Susturmadan, gerçek bir sistem sesi yakalayıcı kurup 2,5 saniye boyunca açık
    /// tutar, sonra bırakır. macOS'un Sistem Sesi Kaydı iznini uygulamayı listeye
    /// ekleyecek şekilde kaydetmesi için anlık oluşturup kapatmak yetmiyor,
    /// yakalayıcının gerçekten bir süre etkin kalması gerekiyor.
    @available(macOS 14.4, *)
    /// Gerçek bir ses dinleyicisi açarak izni ister (macOS uygulamayı ancak böyle listeye ekler).
    /// İzin verildiyse true döner.
    @discardableResult
    func requestSystemAudioPermission() -> Bool {
        let ids = caGetProcessList()
        guard !ids.isEmpty else { return false }
        let desc = CATapDescription(stereoMixdownOfProcesses: ids)
        desc.muteBehavior = .unmuted
        var probeID = AudioObjectID(kAudioObjectUnknown)
        let status = AudioHardwareCreateProcessTap(desc, &probeID)
        guard status == noErr, probeID != kAudioObjectUnknown else { return false }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            _ = AudioHardwareDestroyProcessTap(probeID)
        }
        return true
    }
}
