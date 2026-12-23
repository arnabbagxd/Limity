import Foundation

/// One scannable line: a weekly allowance, with its shorter limits kept for the detail underneath.
struct Line {
    let service: Service
    var pool: String?
    var main: Window?
    var others: [Window] = []

    static func make(_ service: Service, _ windows: [Window]) -> [Line] {
        if service == .antigravity {
            let weekly = " weekly"
            let pools = windows.filter { $0.name.hasSuffix(weekly) }.map { String($0.name.dropLast(weekly.count)) }
            if !pools.isEmpty {
                return pools.map { pool in
                    Line(service: service, pool: pool, main: windows.first { $0.name == pool + weekly },
                         others: windows.filter { $0.name.hasPrefix(pool + " ") && $0.name != pool + weekly })
                }
            }
        }
        guard let index = windows.firstIndex(where: { $0.name == "Weekly" }) ?? windows.firstIndex(where: { !$0.short })
                ?? windows.indices.first else { return [Line(service: service)] }
        var others = windows
        let main = others.remove(at: index)
        return [Line(service: service, pool: main.short ? main.name : nil, main: main, others: others)]
    }

    func label(_ window: Window) -> String {
        guard let pool, window.name.hasPrefix(pool + " ") else { return window.name }
        return String(window.name.dropFirst(pool.count + 1))
    }
}

extension Window { var low: Bool { remaining.share <= 0.20 } }
