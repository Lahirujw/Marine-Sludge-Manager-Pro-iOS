import Foundation

public struct ManualSounding: Codable, Equatable, Identifiable {
    public var id: Int64, date: String, time: String, tank: String, cm: Double, note: String
    public init(id: Int64, date: String, time: String, tank: String, cm: Double, note: String = "") { self.id=id; self.date=date; self.time=time; self.tank=tank; self.cm=cm; self.note=note }
}
public struct RecordData: Codable, Equatable {
    public var readings: [String:[String:Reading]] = [:]
    public var transfers: [Transfer] = []
    public var manualSoundings: [ManualSounding] = []
    public var settings: [String:String] = [:]
    public init() {}
    enum CodingKeys: String, CodingKey { case readings, transfers, manualSoundings, settings }
    public init(from decoder: Decoder) throws {
        let c=try decoder.container(keyedBy:CodingKeys.self)
        readings=try c.decodeIfPresent([String:[String:Reading]].self,forKey:.readings) ?? [:]
        transfers=try c.decodeIfPresent([Transfer].self,forKey:.transfers) ?? []
        manualSoundings=try c.decodeIfPresent([ManualSounding].self,forKey:.manualSoundings) ?? []
        settings=try c.decodeIfPresent([String:String].self,forKey:.settings) ?? [:]
    }
    public var dates: [String] { Set(Array(readings.keys)+transfers.map(\.date)+manualSoundings.map(\.date)).sorted() }
    public func ledger(_ engine: TankEngine) -> LedgerReplayEngine { LedgerReplayEngine(engine:engine,readings:readings,stored:Dictionary(grouping:transfers,by:\.date)) }
}
public struct BackupEnvelope: Codable {
    public let format: String, schemaVersion: Int, data: RecordData
    public init(data: RecordData) { format="MarineSludgeManager"; schemaVersion=2; self.data=data }
}
public final class RecordStore {
    public private(set) var data: RecordData
    public let url: URL, engine: TankEngine
    public init(url: URL, engine: TankEngine) throws {
        self.url=url; self.engine=engine
        if FileManager.default.fileExists(atPath:url.path) { data=try JSONDecoder().decode(RecordData.self,from:Data(contentsOf:url)) } else { data=RecordData() }
        try validate(data)
    }
    public static func validDate(_ date:String)->Bool { let f=DateFormatter(); f.locale=Locale(identifier:"en_US_POSIX"); f.calendar=Calendar(identifier:.gregorian); f.dateFormat="yyyy-MM-dd"; f.isLenient=false; return f.date(from:date).map{f.string(from:$0)==date} ?? false }
    private func validate(_ d:RecordData) throws {
        for (day,rows) in d.readings { guard Self.validDate(day) else { throw MarineError("Invalid date") }; for (tank,r) in rows { for cm in [r.am,r.pm].compactMap({$0}) { _=try engine.volume(tank,cm) } } }
        guard Set(d.transfers.map(\.id)).count==d.transfers.count, Set(d.manualSoundings.map(\.id)).count==d.manualSoundings.count else { throw MarineError("Duplicate record IDs") }
        for t in d.transfers { guard Self.validDate(t.date), t.transferredM3.isFinite, TankEngine.transferNames.contains(t.source) || t.source=="Other Sources", TankEngine.transferNames.contains(t.receiver) || t.receiver=="Shore Facility" else { throw MarineError("Invalid transfer") } }
        for m in d.manualSoundings { guard Self.validDate(m.date), TransferChronology.normalize(m.time) != nil else { throw MarineError("Invalid manual sounding date/time") }; _=try engine.volume(m.tank,m.cm) }
    }
    public func commit(_ candidate:RecordData) throws {
        try validate(candidate); let encoded=try JSONEncoder().encode(candidate)
        try FileManager.default.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
        try encoded.write(to:url,options:.atomic); data=candidate
    }
    // Match Android: recalculate affected date snapshots and commit together; retain other dates.
    public func saveRegister(day:String, rows:[String:Reading]) throws {
        var next=data; var merged=next.readings[day] ?? [:]; for (k,v) in rows { merged[k]=v }; next.readings[day]=merged
        let changes=rows.filter{TankEngine.transferNames.contains($0.key) && $0.value.am != data.readings[day]?[$0.key]?.am}
        if !changes.isEmpty && data.transfers.contains(where:{$0.date==day}) {
            let replay=data.ledger(engine).replay(day,recalculateDates:[day],readingOverrides:[day:changes]); let snapshots=try replay.rows.filter{$0.tx.date==day}.map{try $0.snapshot()}; next.transfers.removeAll{$0.date==day}; next.transfers += snapshots
        }; try commit(next)
    }
    public func preview(day:String, rows:[Transfer]) -> [Calculation] { data.ledger(engine).replay(day,overrides:[day:rows],recalculateDates:[day]).rows.filter{$0.tx.date==day} }
    public func replaceTransfers(day:String, rows:[Transfer]) throws {
        guard rows.allSatisfy({$0.date==day}) else { throw MarineError("Transfer date mismatch") }
        let snapshots=try preview(day:day,rows:rows).map{try $0.snapshot()}; var next=data; next.transfers.removeAll{$0.date==day}; next.transfers += snapshots; try commit(next)
    }
    public func saveTransfer(_ transfer:Transfer, originalDate:String?=nil) throws {
        let old=originalDate ?? transfer.date
        if old==transfer.date { var rows=data.transfers.filter{$0.date==old && $0.id != transfer.id}; rows.append(transfer); try replaceTransfers(day:old,rows:rows); return }
        var next=data; next.transfers.removeAll{$0.id==transfer.id}; next.transfers.append(transfer)
        let days=Set([old,transfer.date]); let last=days.max()!; let overrides=Dictionary(uniqueKeysWithValues:days.map{day in (day,next.transfers.filter{$0.date==day})}); let replay=data.ledger(engine).replay(last,overrides:overrides,recalculateDates:days); let snapshots=try replay.rows.filter{days.contains($0.tx.date)}.map{try $0.snapshot()}; next.transfers.removeAll{days.contains($0.date)}; next.transfers += snapshots; try commit(next)
    }
    public func backup() throws -> Data { let e=JSONEncoder(); e.outputFormatting=[.prettyPrinted,.sortedKeys]; return try e.encode(BackupEnvelope(data:data)) }
    public func restore(_ bytes:Data) throws {
        let raw=try JSONSerialization.jsonObject(with:bytes); guard let obj=raw as? [String:Any] else { throw MarineError("Invalid backup") }
        if obj["format"] != nil { let b=try JSONDecoder().decode(BackupEnvelope.self,from:bytes); guard b.format=="MarineSludgeManager", (1...2).contains(b.schemaVersion) else { throw MarineError("Unsupported backup") }; try commit(b.data) }
        else { guard obj.isEmpty || !Set(obj.keys).isDisjoint(with:["readings","transfers","settings","manualSoundings"]) else { throw MarineError("Not a sludge backup") }; try commit(JSONDecoder().decode(RecordData.self,from:bytes)) }
    }
    public func importSoundings(_ raw:String, replace:Bool) throws -> Int {
        let map=["M02":"Sludge M02","M03":"Oily Bilge M03","M16":"LO Purifier Sludge M16","M17":"FO Purifier Sludge M17","OWS":"OWS Sludge","SA05":"Scavenge Air Drains PORT","SA06":"Scavenge Air Drains STBD","L009":"Piston Rod Drains PORT","L010":"Piston Rod Drains STBD","M14":"Grey Water Tank M14","M20":"Clean Fuel Drain Tank M20","M07":"Clean Drains Tank M07","BW":"Black Water Tank"]
        let optional:Set<String>=["M14","M20","M07","BW"]
        let lines=raw.replacingOccurrences(of:"\u{FEFF}",with:"").components(separatedBy:.newlines).filter{ !$0.trimmingCharacters(in:.whitespaces).isEmpty }
        func cells(_ s:String)->[String] { s.components(separatedBy:",").map{$0.trimmingCharacters(in:CharacterSet.whitespaces.union(CharacterSet(charactersIn:"\"")))} }
        guard lines.count>1 else { throw MarineError("CSV has no data rows") }; let header=cells(lines[0]); let keys=Array(header.dropFirst())
        guard header.first=="Date", Set(keys).count==keys.count, Set(keys).isSubset(of:Set(map.keys)), Set(map.keys).subtracting(optional).isSubset(of:Set(keys)) else { throw MarineError("Invalid CSV header") }
        var next=data, seen=Set<String>(), count=0
        for line in lines.dropFirst() { let row=cells(line); guard row.count==header.count, Self.validDate(row[0]), seen.insert(row[0]).inserted else { throw MarineError("Invalid or duplicate CSV date") }; for (i,key) in keys.enumerated() { let v=row[i+1]; if optional.contains(key) && v.isEmpty { continue }; let tank=map[key]!; guard let cm=Double(v) else { throw MarineError("Invalid sounding: \(key)") }; _=try engine.volume(tank,cm); var r=next.readings[row[0]]?[tank] ?? Reading(); if !replace && r.am != nil { continue }; r.am=cm;r.morningTime=nil;r.morningApproximate=true;next.readings[row[0],default:[:]][tank]=r;count+=1 } }
        try commit(next);return count
    }
    public func csv() -> String {
        var lines=["RECORD TYPE,DATE,TANK / SOURCE,RECEIVER,AM CM,PM CM,BEFORE CM,AFTER CM,MANUAL M3,OPENING M3,TRANSFERRED M3,FINAL M3,PREDICTED CM,NOTES,OPERATION TIME,RECEIVER AFTER CM"]
        func n(_ x:Double?)->String { x.map{String($0)} ?? "" }; func row(_ a:[String]) { lines.append(a.map{"\""+$0.replacingOccurrences(of:"\"",with:"\"\"")+"\""}.joined(separator:",")) }
        for day in data.readings.keys.sorted() { for (tank,r) in (data.readings[day] ?? [:]).sorted(by:{$0.key<$1.key}) { row(["READING",day,tank,"",n(r.am),n(r.pm),"","","","","","","",r.notes,r.morningApproximate ? "08:00–09:00 (approx.)" : r.morningTime ?? "",""]) } }
        let replay=data.ledger(engine).replay(data.dates.last ?? "0001-01-01")
        let snapshots=Dictionary(uniqueKeysWithValues:replay.rows.map{($0.tx.id,$0)})
        for original in data.transfers { var t=original;if let r=snapshots[t.id]{if let updated=try? r.snapshot(){t=updated}else{t.openingM3=nil;t.finalM3=nil;t.predictedCm=nil;t.note += " [UNVERIFIED: \(r.error ?? "invalid transfer"); quantity is stored historical value]"}};row(["TRANSFER",t.date,t.source,t.receiver,"","",n(t.beforeCm),n(t.afterCm),n(t.manualM3),n(t.openingM3),n(t.transferredM3),n(t.finalM3),n(t.predictedCm),t.note,t.operationTime ?? "",n(t.receiverAfterCm)]) }
        for m in data.manualSoundings { row(["MANUAL SOUNDING",m.date,m.tank,"",n(m.cm),"","","","","","","","",m.note,m.time,""]) };return lines.joined(separator:"\n")+"\n"
    }
}
