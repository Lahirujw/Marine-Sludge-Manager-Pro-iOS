import Foundation

public struct Reading: Codable, Equatable {
    public var am: Double?, pm: Double?, notes: String, morningTime: String?, morningApproximate: Bool
    public init(am: Double? = nil, pm: Double? = nil, notes: String = "", morningTime: String? = nil, morningApproximate: Bool = false) { self.am=am; self.pm=pm; self.notes=notes; self.morningTime=morningTime; self.morningApproximate=morningApproximate }
    enum CodingKeys: String, CodingKey { case am,pm,notes,morningTime,morningApproximate }
    public init(from decoder: Decoder) throws { let c=try decoder.container(keyedBy:CodingKeys.self); am=try c.decodeIfPresent(Double.self,forKey:.am);pm=try c.decodeIfPresent(Double.self,forKey:.pm);notes=try c.decodeIfPresent(String.self,forKey:.notes) ?? "";morningTime=try c.decodeIfPresent(String.self,forKey:.morningTime);morningApproximate=try c.decodeIfPresent(Bool.self,forKey:.morningApproximate) ?? false }

}
public struct Transfer: Codable, Equatable {
    public var id: Int64, date: String, source: String, receiver: String
    public var beforeCm: Double?, afterCm: Double?, manualM3: Double?, openingM3: Double?, transferredM3: Double, finalM3: Double?, predictedCm: Double?, note: String, reconciliationM3: Double?, receiverAfterCm: Double?, operationTime: String?
    public init(id: Int64, date: String, source: String, receiver: String, beforeCm: Double? = nil, afterCm: Double? = nil, manualM3: Double? = nil, openingM3: Double? = nil, transferredM3: Double = 0, finalM3: Double? = nil, predictedCm: Double? = nil, note: String = "", reconciliationM3: Double? = nil, receiverAfterCm: Double? = nil, operationTime: String? = nil) {
        self.id=id; self.date=date; self.source=source; self.receiver=receiver; self.beforeCm=beforeCm; self.afterCm=afterCm; self.manualM3=manualM3; self.openingM3=openingM3; self.transferredM3=transferredM3; self.finalM3=finalM3; self.predictedCm=predictedCm; self.note=note; self.reconciliationM3=reconciliationM3; self.receiverAfterCm=receiverAfterCm; self.operationTime=operationTime
    }
}
public struct Physical { public let date: String, label: String, cm: Double }
public struct Residual { public let date: String, tank: String, amount: Double }
public struct Calculation {
    public let tx: Transfer
    public var opening: Double?, qty: Double?, finalM3: Double?, finalCm: Double?, percent: Double?, beforeM3: Double?, afterM3: Double?, discrepancy: Double?, error: String?
    public func snapshot() throws -> Transfer {
        guard error == nil, let qty else { throw MarineError(error ?? "Missing quantity") }
        var result=tx; result.openingM3=opening; result.transferredM3=qty; result.finalM3=finalM3; result.predictedCm=finalCm; result.reconciliationM3=discrepancy; return result
    }
}
public struct Replay {
    public var balances: [String:Double] = [:], actual: [String:Physical] = [:], morningDiff: [String:Double] = [:], uncertain: Set<String> = [], rows: [Calculation] = [], residuals: [Residual] = [], transferredSinceReading: Set<String> = []
}
public struct LedgerReplayEngine {
    public let engine: TankEngine
    public let readings: [String:[String:Reading]], stored: [String:[Transfer]]
    public init(engine: TankEngine, readings: [String:[String:Reading]] = [:], stored: [String:[Transfer]] = [:]) { self.engine=engine; self.readings=readings; self.stored=stored }
    private func volume(_ tank: String, _ cm: Double?) -> Double? { guard let cm else { return nil }; return try? engine.volume(tank,cm) }
    private func required<T>(_ value: T?, _ message: String) throws -> T { guard let value else { throw MarineError(message) }; return value }
    private func check(_ condition: Bool, _ message: String) throws { if !condition { throw MarineError(message) } }
    public func replay(_ date: String, overrides: [String:[Transfer]] = [:], recalculateDates: Set<String> = [], readingOverrides: [String:[String:Reading]] = [:]) -> Replay {
        let names=Set(TankEngine.transferNames)
        let days=Set(Array(readings.keys)+Array(stored.keys)+Array(overrides.keys)+Array(readingOverrides.keys)+[date]).filter{$0<=date}.sorted()
        let storedIDs=Set(days.flatMap{stored[$0] ?? []}.map(\.id))
        var state=Replay()
        for day in days {
            for tank in TankEngine.transferNames {
                let r=readingOverrides[day]?[tank] ?? readings[day]?[tank] ?? Reading()
                guard let cm=r.am, let v=volume(tank,cm) else { continue }
                if !state.uncertain.contains(tank), let prior=state.balances[tank] { state.residuals.append(Residual(date:day,tank:tank,amount:v-prior)); if day==date { state.morningDiff[tank]=v-prior } }
                state.transferredSinceReading.remove(tank); state.balances[tank]=v; state.actual[tank]=Physical(date:day,label:"Morning",cm:cm); state.uncertain.remove(tank)
            }
            var rows=overrides[day] ?? stored[day] ?? []
            if recalculateDates.contains(day) { rows=TransferChronology.order(rows,time:{$0.operationTime},id:{$0.id}) }
            if !rows.isEmpty {
                if recalculateDates.contains(day) {
                    var base=[String:Double](), seen=Set<String>()
                    for tx in stored[day] ?? [] {
                        if names.contains(tx.source), seen.insert(tx.source).inserted {
                            let opening = tx.receiver == "Shore Facility" ? tx.openingM3 : volume(tx.source,tx.beforeCm).flatMap { b in tx.reconciliationM3.map{b-$0} }
                            base[tx.source]=opening
                        }
                        if names.contains(tx.receiver), seen.insert(tx.receiver).inserted { base[tx.receiver]=tx.openingM3 }
                    }
                    for (tank,value) in base where state.balances[tank] == nil && !state.uncertain.contains(tank) && readings[day]?[tank]?.am == nil && readingOverrides[day]?[tank] == nil { state.balances[tank]=value }
                }
                for (tank,r) in readingOverrides[day] ?? [:] where r.am == nil { state.balances.removeValue(forKey:tank); state.uncertain.insert(tank) }
            }
            for tx in rows {
                let uncertainReceiver=state.uncertain.contains(tx.receiver)
                var c=Calculation(tx:tx)
                do {
                    try check(names.contains(tx.source) || tx.source == "Other Sources", "Unknown source tank")
                    try check(names.contains(tx.receiver) || tx.receiver == "Shore Facility", "Unknown receiver")
                    if storedIDs.contains(tx.id) && !recalculateDates.contains(day) {
                        c.beforeM3=volume(tx.source,tx.beforeCm); c.afterM3=volume(tx.source,tx.afterCm); c.opening=tx.openingM3; c.qty=tx.transferredM3; c.finalM3=tx.finalM3; c.finalCm=tx.predictedCm; c.discrepancy=tx.reconciliationM3
                        try check(tx.transferredM3.isFinite && tx.transferredM3>0,"Saved transfer quantity invalid; review in History")
                        let tank=tx.receiver == "Shore Facility" ? tx.source : tx.receiver
                        let closing=try required(c.finalM3,"Saved transfer snapshot incomplete; review in History")
                        if tx.receiver != "Shore Facility" { _ = try required(c.opening,"Saved opening balance missing; review in History") }
                        if names.contains(tx.source) { _ = try required(c.afterM3,"Saved source after sounding missing; review in History") }
                        c.percent=try engine.fullness(tank,closing); state.balances[tank]=closing
                    } else if tx.receiver == "Shore Facility" {
                        try check(names.contains(tx.source),"Select a calibrated source tank for shore discharge")
                        let before=try engine.volume(tx.source,required(tx.beforeCm,"Enter before sounding")), after=try engine.volume(tx.source,required(tx.afterCm,"Enter after sounding"))
                        c.beforeM3=before; c.afterM3=after; c.qty=before-after; try check(before>after,"Discharge quantity must be positive")
                        c.opening=state.balances[tx.source]; c.discrepancy=c.opening.map{before-$0}; c.finalM3=after; c.finalCm=tx.afterCm; c.percent=try engine.fullness(tx.source,after); state.balances[tx.source]=after
                    } else {
                        try check(tx.source != tx.receiver,"Source must differ from receiver")
                        if tx.source == "Other Sources" {
                            try check(["Sludge M02","LO Purifier Sludge M16","FO Purifier Sludge M17"].contains(tx.receiver),"Other Sources can transfer to M02, M16 or M17")
                            let before=try required(state.balances[tx.receiver],"No opening sounding for \(tx.receiver). Save its Daily Register sounding first.")
                            if let cm=tx.receiverAfterCm { let after=try engine.volume(tx.receiver,cm); try check(after>before+1e-9,"Final sounding must indicate a higher volume than its opening balance"); c.qty=after-before }
                            else { let q=try required(tx.manualM3,"Enter final sounding (cm)"); try check(q.isFinite && q>0,"Manual volume must be positive"); c.qty=q }
                        } else {
                            let before=try engine.volume(tx.source,required(tx.beforeCm,"Enter source before sounding")), after=try engine.volume(tx.source,required(tx.afterCm,"Enter source after sounding"))
                            c.beforeM3=before; c.afterM3=after; try check(before>after,"Source after sounding must be lower"); c.discrepancy=state.balances[tx.source].map{before-$0}; c.qty=before-after
                        }
                        let opening=try required(state.balances[tx.receiver],"No opening sounding for \(tx.receiver). Save its Daily Register sounding first.")
                        let q=try required(c.qty,"Missing quantity"); c.opening=opening; let final=opening+q
                        let cm: Double
                        if tx.source == "Other Sources", let measured=tx.receiverAfterCm { cm=measured } else { cm=try engine.sounding(tx.receiver,final) }
                        c.finalM3=final; c.finalCm=cm; c.percent=try engine.fullness(tx.receiver,final); state.balances[tx.receiver]=final
                    }
                } catch { c.error=error.localizedDescription }
                if c.error == nil {
                    if names.contains(tx.source) { state.transferredSinceReading.insert(tx.source) }
                    if names.contains(tx.receiver) { state.transferredSinceReading.insert(tx.receiver) }
                    if names.contains(tx.source), !state.uncertain.contains(tx.source), let diff=c.discrepancy { state.residuals.append(Residual(date:day,tank:tx.source,amount:diff)) }
                    if names.contains(tx.source), let after=c.afterM3, let cm=tx.afterCm { state.balances[tx.source]=after; state.actual[tx.source]=Physical(date:day,label:"Transfer after",cm:cm); state.uncertain.remove(tx.source) }
                    if tx.source == "Other Sources", let cm=tx.receiverAfterCm { state.actual[tx.receiver]=Physical(date:day,label:"Other sources after",cm:cm); state.uncertain.remove(tx.receiver) }
                }
                if uncertainReceiver && tx.source == "Other Sources" { state.uncertain.insert(tx.receiver) }
                if c.error != nil { if names.contains(tx.source) { state.uncertain.insert(tx.source) }; if names.contains(tx.receiver) { state.uncertain.insert(tx.receiver) } }
                state.rows.append(c)
            }
        }
        return state
    }
}

/// Android M02 daily movement and morning reconciliation calculations, without UI or persistence.
public struct M02Reconciliation {
    public let morningActual: Double?, internalIn: Double, otherIn: Double, internalOut: Double, shore: Double, closing: Double?, net: Double?, adjustment: Double?, morningDifference: Double?, priorEstimate: Double?, priorSounding: Double?, soundingDifference: Double?, uncertain: Bool
    public init(engine: TankEngine, date: String, morningCm: Double?, replay: Replay) {
        let tank="Sludge M02", names=Set(TankEngine.transferNames)
        let actual=morningCm.flatMap{try? engine.volume(tank,$0)}
        let rows=replay.rows.filter{$0.tx.date==date && ($0.tx.source==tank || $0.tx.receiver==tank)}
        let valid=rows.filter{$0.error==nil}
        func amount(_ predicate:(Calculation)->Bool)->Double { valid.filter(predicate).reduce(0){$0+($1.qty ?? 0)} }
        let incoming=amount{$0.tx.receiver==tank && names.contains($0.tx.source)}, other=amount{$0.tx.receiver==tank && $0.tx.source=="Other Sources"}, outgoing=amount{$0.tx.source==tank && names.contains($0.tx.receiver)}, discharged=amount{$0.tx.source==tank && $0.tx.receiver=="Shore Facility"}
        let unsure=rows.contains{$0.error != nil} || replay.uncertain.contains(tank)
        let end=unsure ? nil : (valid.isEmpty ? actual : replay.balances[tank])
        let movement=end.flatMap{e in actual.map{e-$0}}
        let diff=actual == nil ? nil : replay.morningDiff[tank]
        let prior=actual.flatMap{a in diff.map{a-$0}}
        let priorCm=prior.flatMap{try? engine.sounding(tank,$0)}
        morningActual=actual; internalIn=incoming; otherIn=other; internalOut=outgoing; shore=discharged; closing=end; net=movement; adjustment=movement.map{$0-(incoming+other-outgoing-discharged)}; morningDifference=diff; priorEstimate=prior; priorSounding=priorCm; soundingDifference=morningCm.flatMap{a in priorCm.map{a-$0}}; uncertain=unsure
    }
}
