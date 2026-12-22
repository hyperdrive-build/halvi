import Foundation

nonisolated enum Timing {
    static let on = UserDefaults.standard.bool(forKey: "timing")
    private static let lock = NSLock()
    nonisolated(unsafe) private static var peak = 0
    nonisolated(unsafe) private static var mark = 800 << 20
    private static let sampler: DispatchSourceTimer? = {
        guard on else { return nil }
        let t = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "footprint"))
        t.schedule(deadline: .now(), repeating: .milliseconds(100))
        t.setEventHandler {
            let f = footprint()
            lock.lock()
            peak = max(peak, f)
            let passed = f > mark
            if passed { mark = ((f >> 20) / 100 + 1) * 100 << 20 }
            lock.unlock()
            if passed { note("footprint passed \(f >> 20) MB") }
        }
        t.resume()
        return t
    }()

    private static func takePeak() -> Int { _ = sampler; let p = max(peak, footprint()); peak = 0; return p }

    static func note(_ line: String) {
        guard on else { return }
        lock.lock(); defer { lock.unlock() }
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("timing.txt")
        let text = String(format: "%.3f %4d MB, peak %4d MB ", Date().timeIntervalSince1970, footprint() >> 20, takePeak() >> 20) + line + "\n"
        if let h = try? FileHandle(forWritingTo: url) {
            h.seekToEndOfFile(); h.write(Data(text.utf8)); try? h.close()
        } else {
            try? Data(text.utf8).write(to: url)
        }
    }

    static func footprint() -> Int {
        var info = task_vm_info_data_t()
        var n = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let r = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &n) } }
        return r == KERN_SUCCESS ? Int(info.phys_footprint) : 0
    }
}
