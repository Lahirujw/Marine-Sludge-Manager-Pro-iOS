import XCTest
@testable import MarineCore

final class LedgerReplayEngineTests: XCTestCase {
    let day="2026-12-12", next="2026-12-13", m02="Sludge M02", m03="Oily Bilge M03"
    var engine: TankEngine { get throws { try TankEngine() } }
    func reading(_ tank:String,_ v:Double) throws -> Reading { Reading(am:try engine.sounding(tank,v)) }
    func ledger(_ readings:[String:[String:Reading]]?=nil, _ stored:[String:[Transfer]]=[:]) throws -> LedgerReplayEngine {
        let r=try readings ?? [day:[m02:reading(m02,31.2),m03:reading(m03,20)]]
        return LedgerReplayEngine(engine:try engine,readings:r,stored:stored)
    }
    func other(_ qty:Double=6)->Transfer { Transfer(id:1,date:day,source:"Other Sources",receiver:m02,manualM3:qty,operationTime:"09:00") }
    func shore(_ before:Double=37.1,_ after:Double=9.1)throws->Transfer { Transfer(id:2,date:day,source:m02,receiver:"Shore Facility",beforeCm:try engine.sounding(m02,before),afterCm:try engine.sounding(m02,after),operationTime:"11:00") }
    func internalTransfer(_ receiver:String?=nil)throws->Transfer { Transfer(id:3,date:day,source:m03,receiver:receiver ?? m02,beforeCm:try engine.sounding(m03,20),afterCm:try engine.sounding(m03,15),operationTime:"10:00") }
    func replay(_ tx:Transfer...)throws->Replay { try ledger().replay(day,overrides:[day:tx],recalculateDates:[day]) }
    func eq(_ expected:Double,_ actual:Double?,file:StaticString=#filePath,line:UInt=#line) { guard let actual else { XCTFail("Missing value",file:file,line:line); return }; XCTAssertEqual(expected,actual,accuracy:1e-8,file:file,line:line) }
    func valid(_ s:Replay,file:StaticString=#filePath,line:UInt=#line) { XCTAssertTrue(s.rows.allSatisfy{$0.error==nil},s.rows.compactMap(\.error).joined(separator:", "),file:file,line:line) }
    func testInternalTransferConservesVolume()throws { let s=try replay(internalTransfer()); valid(s); eq(5,s.rows.first?.qty); eq(36.2,s.balances[m02]); eq(15,s.balances[m03]); eq(51.2,s.balances.values.reduce(0,+)); eq(0,s.rows.first?.discrepancy) }
    func testOtherSourcesManualQuantity()throws { let s=try replay(other()); valid(s); eq(6,s.rows.first?.qty); eq(37.2,s.balances[m02]) }
    func testOtherSourcesMeasuredAfterSounding()throws { var t=other(); t.manualM3=nil; t.receiverAfterCm=try engine.sounding(m02,37.2); let s=try replay(t); valid(s); eq(6,s.rows.first?.qty); eq(37.2,s.balances[m02]); eq(try engine.sounding(m02,37.2),s.actual[m02]?.cm) }
    func testShoreDischargeUsesPhysicalSoundings()throws { let s=try replay(shore(31.2,3.2)); valid(s); eq(28,s.rows.first?.qty); eq(3.2,s.balances[m02]); eq(0,s.rows.first?.discrepancy) }
    func testMultipleTransfersAndReconciliation()throws { let s=try replay(shore(),other()); valid(s); XCTAssertEqual(s.rows.map{$0.tx.id},[1,2]); eq(37.2,s.rows.last?.opening); eq(28,s.rows.last?.qty); eq(9.1,s.balances[m02]); eq(-0.1,s.rows.last?.discrepancy); let residuals=s.residuals.filter{$0.tank==m02}; XCTAssertEqual(residuals.count,1); eq(-0.1,residuals.first?.amount) }
    func testDeletionRecalculatesRemainingLedger()throws { let saved=try replay(other(),internalTransfer()).rows.map{try $0.snapshot()}; let s=try ledger(nil,[day:saved]).replay(day,overrides:[day:saved.filter{$0.id != 1}],recalculateDates:[day]); valid(s); eq(36.2,s.balances[m02]); eq(15,s.balances[m03]); XCTAssertEqual(s.rows.count,1) }
    func testDeletingAllTransfersRestoresMorningBalances()throws { let saved=try replay(other()).rows.map{try $0.snapshot()}; let s=try ledger(nil,[day:saved]).replay(day,overrides:[day:[]],recalculateDates:[day]); valid(s); eq(31.2,s.balances[m02]); eq(20,s.balances[m03]); XCTAssertTrue(s.rows.isEmpty) }
    func testEditingHistoricalQuantityRecalculatesFollowingOperation()throws { let saved=try replay(other(),internalTransfer()).rows.map{try $0.snapshot()}; let edited=saved.map{ t in var t=t; if t.id==1 {t.manualM3=4}; return t }; let s=try ledger(nil,[day:saved]).replay(day,overrides:[day:edited],recalculateDates:[day]); valid(s); eq(35.2,s.rows.last?.opening); eq(40.2,s.balances[m02]) }
    func testConfirmedSnapshotsRemainUnchangedWhenViewing()throws { let saved=try replay(other()).rows.map{try $0.snapshot()}; let s=try ledger(nil,[day:saved]).replay(day); valid(s); XCTAssertEqual(saved.first,s.rows.first?.tx); eq(37.2,s.balances[m02]); eq(6,s.rows.first?.qty) }
    func testCarryForwardAndNextMorningReconciliation()throws { let saved=try replay(other()).rows.map{try $0.snapshot()}; var base=[day:[m02:try reading(m02,31.2)]]; let carry=try ledger(base,[day:saved]).replay(next); valid(carry); eq(37.2,carry.balances[m02]); base[next]=[m02:try reading(m02,37.1)]; let morning=try ledger(base,[day:saved]).replay(next); valid(morning); eq(37.1,morning.balances[m02]); eq(-0.1,morning.morningDiff[m02]) }
    func testOverCapacityRejectedWithoutChangingBalance()throws { let s=try replay(other(100)); XCTAssertNotNil(s.rows.first?.error); eq(31.2,s.balances[m02]); XCTAssertTrue(s.uncertain.contains(m02)) }
    func testInvalidNegativeAndZeroQuantitiesRejected()throws { for q in [-1.0,0.0,Double.nan] { let s=try replay(other(q)); XCTAssertNotNil(s.rows.first?.error); eq(31.2,s.balances[m02]) } }
    func testMissingOpeningAndSelfTransferRejected()throws { let s=try ledger([:]).replay(day,overrides:[day:[other()]],recalculateDates:[day]); XCTAssertNotNil(s.rows.first?.error); XCTAssertNotNil(try replay(internalTransfer(m03)).rows.first?.error) }
    func testCorrectedMorningReadingOverridesSavedSnapshot()throws { let saved=try replay(other()).rows.map{try $0.snapshot()}; let s=try ledger(nil,[day:saved]).replay(day,overrides:[day:saved],recalculateDates:[day],readingOverrides:[day:[m02:reading(m02,30)]]); valid(s); eq(30,s.rows.first?.opening); eq(36,s.balances[m02]) }
    func testM02DailyMovementSummary() throws {
        let s=try replay(shore(),other()); let e=try engine
        let m=M02Reconciliation(engine:e,date:day,morningCm:try e.sounding(m02,31.2),replay:s)
        eq(31.2,m.morningActual); eq(6,m.otherIn); eq(28,m.shore); eq(9.1,m.closing); eq(-22.1,m.net); eq(-0.1,m.adjustment); XCTAssertFalse(m.uncertain); XCTAssertNil(m.morningDifference)
    }
    func testM02MorningSummaryAndUncertainClosing() throws {
        let e=try engine; let saved=try replay(other()).rows.map{try $0.snapshot()}
        let readings=[day:[m02:try reading(m02,31.2)],next:[m02:try reading(m02,37.1)]]
        let s=try ledger(readings,[day:saved]).replay(next)
        let m=M02Reconciliation(engine:e,date:next,morningCm:readings[next]?[m02]?.am,replay:s)
        eq(37.2,m.priorEstimate); eq(-0.1,m.morningDifference); eq(37.1,m.closing)
        let invalid=try replay(other(100)); let bad=M02Reconciliation(engine:e,date:day,morningCm:readings[day]?[m02]?.am,replay:invalid)
        XCTAssertTrue(bad.uncertain); XCTAssertNil(bad.closing); XCTAssertNil(bad.net)
    }
}
