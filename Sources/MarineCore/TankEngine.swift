import Foundation

public struct MarineError: LocalizedError {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}
public struct TankEngine {
    public static let transferNames = ["Sludge M02", "Oily Bilge M03", "LO Purifier Sludge M16", "FO Purifier Sludge M17", "Piston Rod Drains PORT", "Piston Rod Drains STBD", "Scavenge Air Drains PORT", "Scavenge Air Drains STBD", "OWS Sludge"]
    public static let monitoringNames = ["Grey Water Tank M14", "Clean Fuel Drain Tank M20", "Black Water Tank"]
    public static let names = transferNames + monitoringNames
    private let points: [String: [[Double]]]
    public init(data: Data) throws {
        let decoded = try JSONDecoder().decode([String: [[Double]]].self, from: data)
        for name in Self.names + ["Clean Drains Tank M07"] {
            guard let rows = decoded[name], rows.count >= 2, rows.allSatisfy({ $0.count == 2 && $0.allSatisfy(\.isFinite) && $0[0] >= 0 && $0[1] >= 0 }), zip(rows, rows.dropFirst()).allSatisfy({ $0.0[0] < $0.1[0] && $0.0[1] <= $0.1[1] }) else { throw MarineError("Invalid calibration: \(name)") }
        }
        points = decoded
    }
    public init() throws {
        guard let url = Bundle.module.url(forResource: "calibration", withExtension: "json") else { throw MarineError("Calibration missing") }
        try self.init(data: Data(contentsOf: url))
    }
    public func calibrationPoints(_ tank: String) throws -> [[Double]] {
        guard let rows = points[tank] else { throw MarineError("Unknown tank: \(tank)") }; return rows
    }
    public func maxCm(_ tank: String) throws -> Double { try calibrationPoints(tank).last![0] }
    public func maxM3(_ tank: String) throws -> Double { try calibrationPoints(tank).last![1] }
    public func initialM3(_ tank: String) throws -> Double { try calibrationPoints(tank).first![1] }
    public func volume(_ tank: String, _ cm: Double) throws -> Double {
        let p = try calibrationPoints(tank)
        guard cm.isFinite, cm >= p[0][0], cm <= p.last![0] else { throw MarineError("Sounding outside calibration range") }
        for i in p.indices {
            if abs(cm-p[i][0]) < 1e-9 { return p[i][1] }
            if i > 0 && cm < p[i][0] { let a=p[i-1], b=p[i]; return a[1]+(cm-a[0])*(b[1]-a[1])/(b[0]-a[0]) }
        }
        return p.last![1]
    }
    public func sounding(_ tank: String, _ m3: Double) throws -> Double {
        let p = try calibrationPoints(tank)
        guard m3.isFinite, m3 >= p[0][1]-1e-8, m3 <= p.last![1]+1e-8 else { throw MarineError("Volume outside calibration range") }
        for i in p.indices {
            if abs(m3-p[i][1]) < 1e-8 { return p[i][0] }
            if i > 0 && m3 < p[i][1] { let a=p[i-1], b=p[i]; guard b[1]>a[1] else { throw MarineError("Ambiguous reverse calibration") }; return a[0]+(m3-a[1])*(b[0]-a[0])/(b[1]-a[1]) }
        }
        return p.last![0]
    }
    public func fullness(_ tank: String, _ volume: Double) throws -> Double { try volume / maxM3(tank) * 100 }
}
public enum TransferChronology {
    public static func normalize(_ value: String?) -> String? {
        let text = (value ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard let re = try? NSRegularExpression(pattern: #"^(\d{1,2}):([0-5]\d)\s*(AM|PM)?$"#, options: .caseInsensitive), let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        func group(_ n: Int) -> String { Range(m.range(at:n), in:text).map{String(text[$0])} ?? "" }
        guard var h=Int(group(1)), let minute=Int(group(2)) else { return nil }
        let ampm=group(3).uppercased()
        if !ampm.isEmpty { guard (1...12).contains(h) else { return nil }; h=h%12+(ampm == "PM" ? 12 : 0) } else { guard (0...23).contains(h) else { return nil } }
        return String(format:"%02d:%02d",h,minute)
    }
    public static func order<T>(_ rows: [T], time: (T)->String?, id: (T)->Int64) -> [T] {
        var known = rows.filter{normalize(time($0)) != nil}.sorted { a,b in let x=normalize(time(a))!, y=normalize(time(b))!; return x == y ? id(a)<id(b) : x<y }.makeIterator()
        return rows.map{normalize(time($0)) == nil ? $0 : known.next()!}
    }
}
