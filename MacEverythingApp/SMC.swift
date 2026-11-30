import Foundation
import IOKit

// SMC yazma ve fan kilidi açma dizisi Stats projesinden uyarlanmıştır:
// https://github.com/exelban/stats  (MIT Lisansı, © Serhiy Mytrovtsiy)

struct SMCValue {
    var key: String
    var size: UInt32 = 0
    var type: String = ""
    var bytes: [UInt8] = Array(repeating: 0, count: 32)
    init(_ key: String) { self.key = key }
}

func sysctlString(_ name: String) -> String {
    var size = 0
    guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return "?" }
    var buf = [CChar](repeating: 0, count: size)
    guard sysctlbyname(name, &buf, &size, nil, 0) == 0 else { return "?" }
    return String(cString: buf)
}

final class SMC {
    static let shared = SMC()

    private struct Vers {
        var major: UInt8 = 0
        var minor: UInt8 = 0
        var build: UInt8 = 0
        var reserved: UInt8 = 0
        var release: UInt16 = 0
    }
    private struct PLimit {
        var version: UInt16 = 0
        var length: UInt16 = 0
        var cpuPLimit: UInt32 = 0
        var gpuPLimit: UInt32 = 0
        var memPLimit: UInt32 = 0
    }
    private struct KeyInfo {
        var dataSize: UInt32 = 0
        var dataType: UInt32 = 0
        var dataAttributes: UInt8 = 0
    }
    private typealias Bytes = (UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
                               UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
                               UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
                               UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8)
    private struct KeyData {
        var key: UInt32 = 0
        var vers = Vers()
        var pLimitData = PLimit()
        var keyInfo = KeyInfo()
        var padding: UInt16 = 0
        var result: UInt8 = 0
        var status: UInt8 = 0
        var data8: UInt8 = 0
        var data32: UInt32 = 0
        var bytes: Bytes = (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
                            0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
    }

    private var conn: io_connect_t = 0
    private let ioLock = NSLock()
    private let keysLock = NSLock()
    private var cachedKeys: [String]?
    private var modeKeyLower: Bool?
    private(set) var isOpen = false
    private(set) var openError: String?
    private(set) var lastError = ""

    private init() {
        guard MemoryLayout<KeyData>.stride == 80 else {
            openError = "KeyData size \(MemoryLayout<KeyData>.stride) (must be 80)"
            return
        }
        var iterator: io_iterator_t = 0
        let matching: CFMutableDictionary = IOServiceMatching("AppleSMC")
        let r = IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator)
        guard r == kIOReturnSuccess else { openError = "IOServiceGetMatchingServices \(hex(r))"; return }
        let device = IOIteratorNext(iterator)
        IOObjectRelease(iterator)
        guard device != 0 else { openError = T("AppleSMC servisi bulunamadı", "AppleSMC service not found"); return }
        let o = IOServiceOpen(device, mach_task_self_, 0, &conn)
        IOObjectRelease(device)
        guard o == kIOReturnSuccess else { openError = "IOServiceOpen \(hex(o))"; return }
        isOpen = true
    }

    deinit { if isOpen { IOServiceClose(conn) } }

    private func hex(_ r: kern_return_t) -> String {
        String(format: "0x%08x", UInt32(bitPattern: r))
    }

    private func fourCC(_ s: String) -> UInt32 {
        s.utf8.reduce(0) { ($0 << 8) | UInt32($1) }
    }

    private func fourCCString(_ v: UInt32) -> String {
        let b: [UInt8] = [UInt8((v >> 24) & 0xFF), UInt8((v >> 16) & 0xFF), UInt8((v >> 8) & 0xFF), UInt8(v & 0xFF)]
        return String(bytes: b, encoding: .ascii) ?? ""
    }

    private func call(_ input: inout KeyData, _ output: inout KeyData) -> kern_return_t {
        let size = MemoryLayout<KeyData>.stride
        var outSize = size
        ioLock.lock()
        defer { ioLock.unlock() }
        return IOConnectCallStructMethod(conn, 2, &input, size, &output, &outSize)
    }

    // MARK: - Okuma

    func read(_ key: String) -> SMCValue? {
        guard isOpen else { return nil }
        var input = KeyData()
        var output = KeyData()
        input.key = fourCC(key)
        input.data8 = 9                                   // GetKeyInfo
        guard call(&input, &output) == kIOReturnSuccess, output.result == 0 else { return nil }

        var v = SMCValue(key)
        v.size = output.keyInfo.dataSize
        v.type = fourCCString(output.keyInfo.dataType)

        input.keyInfo.dataSize = output.keyInfo.dataSize
        input.data8 = 5                                   // ReadBytes
        guard call(&input, &output) == kIOReturnSuccess, output.result == 0 else { return nil }

        let raw = withUnsafeBytes(of: output.bytes) { Array($0) }
        for i in 0..<min(Int(v.size), 32) { v.bytes[i] = raw[i] }
        return v
    }

    func double(_ key: String) -> Double? {
        guard let v = read(key), v.size > 0 else { return nil }
        let b = v.bytes
        switch v.type {
        case "ui8 ":
            return Double(b[0])
        case "ui16":
            return Double(Int(b[0]) << 8 | Int(b[1]))
        case "ui32":
            var x = 0
            for i in 0..<4 { x = (x << 8) | Int(b[i]) }
            return Double(x)
        case "flt ":
            var raw: UInt32 = 0
            for i in 0..<4 { raw |= UInt32(b[i]) << UInt32(8 * i) }
            return Double(Float(bitPattern: raw))
        case "fpe2":
            return Double((Int(b[0]) << 6) + (Int(b[1]) >> 2))
        case "sp78":
            let hi = UInt16(b[0]) << 8
            let lo = UInt16(b[1])
            return Double(Int16(bitPattern: hi | lo)) / 256
        default:
            return nil
        }
    }

    func allKeys() -> [String] {
        keysLock.lock()
        defer { keysLock.unlock() }
        if let k = cachedKeys { return k }
        guard isOpen, let n = double("#KEY") else { return [] }
        var list: [String] = []
        for i in 0..<Int(n) {
            var input = KeyData()
            var output = KeyData()
            input.data8 = 8                               // ReadIndex
            input.data32 = UInt32(i)
            guard call(&input, &output) == kIOReturnSuccess else { continue }
            list.append(fourCCString(output.key))
        }
        cachedKeys = list
        return list
    }

    // MARK: - Yazma

    private func write(_ v: SMCValue) -> Bool {
        var input = KeyData()
        var output = KeyData()
        input.key = fourCC(v.key)
        input.data8 = 6                                   // WriteBytes
        input.keyInfo.dataSize = v.size
        withUnsafeMutableBytes(of: &input.bytes) { raw in
            for i in 0..<min(32, v.bytes.count) { raw[i] = v.bytes[i] }
        }
        guard call(&input, &output) == kIOReturnSuccess else { return false }
        return output.result == 0
    }

    private func writeRetry(_ v: SMCValue, attempts: Int = 10, delayMicros: UInt32 = 50_000) -> Bool {
        for i in 0..<attempts {
            if write(v) { return true }
            if i < attempts - 1 { usleep(delayMicros) }
        }
        return false
    }

    // MARK: - Fan

    private func modeKey(_ id: Int) -> String {
        if modeKeyLower == nil {
            modeKeyLower = (read("F0md")?.size ?? 0) > 0
        }
        return modeKeyLower! ? "F\(id)md" : "F\(id)Md"
    }

    func fanMode(_ id: Int) -> Int? {
        double(modeKey(id)).map { Int($0) }
    }

    func forceFansFull() -> Bool {
        #if arch(arm64)
        guard let n = double("FNum"), n > 0 else { lastError = T("Fan bulunamadı", "No fan found"); return false }
        var ok = true
        for i in 0..<Int(n) {
            guard let mx = double("F\(i)Mx"), mx > 0 else {
                lastError = "F\(i)Mx " + T("okunamadı", "unreadable")
                ok = false
                continue
            }
            if !unlockFan(i) { ok = false; continue }
            if !setTarget(i, rpm: mx) { ok = false }
        }
        return ok
        #else
        lastError = T("Fan kontrolü yalnızca Apple Silicon'da destekleniyor", "Fan control is only supported on Apple silicon")
        return false
        #endif
    }

    func restoreAutomatic() -> Bool {
        #if arch(arm64)
        let count = Int(double("FNum") ?? 0)
        for i in 0..<count {
            if var m = read(modeKey(i)), m.size > 0, m.bytes[0] != 0 {
                m.bytes[0] = 0
                _ = writeRetry(m)
            }
            if var t = read("F\(i)Tg"), t.type == "flt " {
                for j in 0..<4 { t.bytes[j] = 0 }
                _ = writeRetry(t)
            }
        }
        if var f = read("Ftst"), f.size > 0, f.bytes[0] != 0 {
            f.bytes[0] = 0
            _ = writeRetry(f)
        }
        let stillForced = (0..<count).contains { (fanMode($0) ?? 0) == 1 }
        if stillForced { lastError = T("Fan modu hâlâ zorlanmış görünüyor", "Fan mode still appears forced") }
        return !stillForced
        #else
        lastError = T("Fan kontrolü yalnızca Apple Silicon'da destekleniyor", "Fan control is only supported on Apple silicon")
        return false
        #endif
    }

    #if arch(arm64)
    private func unlockFan(_ id: Int) -> Bool {
        let key = modeKey(id)
        guard var mode = read(key) else { lastError = "\(key) " + T("okunamadı", "unreadable"); return false }
        mode.bytes[0] = 1
        if write(mode) { return true }

        // Doğrudan yazma olmadı; Ftst ile kilidi aç (M1-M4)
        guard var ftst = read("Ftst"), ftst.size > 0 else {
            lastError = T("\(key) yazılamadı ve Ftst anahtarı yok", "\(key) not writable and no Ftst key")
            return false
        }
        if ftst.bytes[0] == 1 { return retryMode(id, attempts: 20) }
        ftst.bytes[0] = 1
        guard writeRetry(ftst, attempts: 100) else { lastError = T("Ftst yazılamadı", "Could not write Ftst"); return false }
        usleep(3_000_000)                                 // thermalmonitord'un kontrolü bırakmasını bekle
        return retryMode(id, attempts: 300)
    }

    private func retryMode(_ id: Int, attempts: Int) -> Bool {
        let key = modeKey(id)
        guard var mode = read(key) else { lastError = "\(key) " + T("okunamadı", "unreadable"); return false }
        mode.bytes[0] = 1
        let ok = writeRetry(mode, attempts: attempts, delayMicros: 100_000)
        if !ok { lastError = T("\(key)=1 yazılamadı (\(attempts) deneme)", "Could not write \(key)=1 (\(attempts) attempts)") }
        return ok
    }

    private func setTarget(_ id: Int, rpm: Double) -> Bool {
        guard var t = read("F\(id)Tg") else { lastError = "F\(id)Tg " + T("okunamadı", "unreadable"); return false }
        if t.type == "flt " {
            let bytes = withUnsafeBytes(of: Float(rpm)) { Array($0) }
            for i in 0..<4 { t.bytes[i] = bytes[i] }
        } else if t.type == "fpe2" {
            let s = Int(rpm)
            t.bytes[0] = UInt8(s >> 6)
            t.bytes[1] = UInt8((s << 2) ^ ((s >> 6) << 8))
            t.bytes[2] = 0
            t.bytes[3] = 0
        } else {
            lastError = "F\(id)Tg tipi desteklenmiyor: \(t.type)"
            return false
        }
        let ok = writeRetry(t)
        if !ok { lastError = T("F\(id)Tg yazılamadı", "Could not write F\(id)Tg") }
        return ok
    }
    #endif

    // MARK: - Tanı

    func diagnostics() -> String {
        var s = "MacEverythingApp SMC diagnostics\n"
        s += "Model: \(sysctlString("hw.model"))\n"
        s += "Chip: \(sysctlString("machdep.cpu.brand_string"))\n"
        s += "macOS: \(ProcessInfo.processInfo.operatingSystemVersionString)\n"
        s += "SMC open: \(isOpen) \(openError ?? "")\n"
        s += "KeyData boyutu: \(MemoryLayout<KeyData>.stride)\n"
        let keys = allKeys()
        let total = double("#KEY").map { String(Int($0)) } ?? "yok"
        s += "Key count: \(keys.count) (#KEY=\(total))\n"
        s += "F keys: \(keys.filter { $0.hasPrefix("F") }.joined(separator: " "))\n"
        for k in ["FNum", "F0Ac", "F0Mn", "F0Mx", "F0Tg", "F0Md", "F0md", "Ftst"] {
            if let v = read(k) {
                let d = double(k).map { String($0) } ?? "?"
                s += "\(k) type=\(v.type) size=\(v.size) value=\(d)\n"
            } else {
                s += "\(k): yok\n"
            }
        }
        s += "T key count: \(keys.filter { $0.hasPrefix("T") }.count)\n"
        return s
    }
}

/// Uygulama `--fan-cli full|auto` argümanıyla (root olarak) çağrılırsa tek işlem yapıp çıkar.
enum FanCLI {
    static func runIfRequested() {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--fan-cli"), i + 1 < args.count else { return }
        guard geteuid() == 0 else {
            print("root yetkisi gerekli")
            exit(2)
        }
        let smc = SMC.shared
        var ok = false
        switch args[i + 1] {
        case "full": ok = smc.forceFansFull()
        case "auto": ok = smc.restoreAutomatic()
        default: print("bilinmeyen komut")
        }
        print(ok ? "ok" : "hata: \(smc.lastError)")
        exit(ok ? 0 : 1)
    }
}
