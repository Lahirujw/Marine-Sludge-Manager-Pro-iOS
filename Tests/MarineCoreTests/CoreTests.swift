import XCTest
@testable import MarineCore
final class TankEngineTest: XCTestCase {
    func testReferencePointsAndInterpolation() throws {
        let engine=try TankEngine()
        let url=try XCTUnwrap(Bundle.module.url(forResource:"calibration-reference",withExtension:"csv"))
        let lines=try String(contentsOf:url,encoding:.utf8).split(whereSeparator: \.isNewline).dropFirst()
        XCTAssertEqual(lines.count,214)
        let groups=Dictionary(grouping:lines.map{$0.split(separator:",").map(String.init)},by:{$0[0]})
        for (tank,rows) in groups {
            let points=try rows.map{[try XCTUnwrap(Double($0[1])),try XCTUnwrap(Double($0[2]))]}
            XCTAssertEqual(try engine.calibrationPoints(tank).count,points.count)
            for p in points { XCTAssertEqual(try engine.volume(tank,p[0]),p[1],accuracy:1e-9); XCTAssertEqual(try engine.sounding(tank,p[1]),p[0],accuracy:1e-7) }
            for (a,b) in zip(points,points.dropFirst()) { let cm=(a[0]+b[0])/2, m3=(a[1]+b[1])/2; XCTAssertEqual(try engine.volume(tank,cm),m3,accuracy:1e-9); XCTAssertEqual(try engine.sounding(tank,m3),cm,accuracy:1e-7) }
        }
    }
    func testM02HighRange() throws { let e=try TankEngine(); XCTAssertEqual(try e.volume("Sludge M02",217),51.024,accuracy:1e-9); XCTAssertEqual(try e.maxCm("Sludge M02"),220) }
    func testInvalidSoundings() throws { let e=try TankEngine(); for t in TankEngine.names { for cm in [-1,Double.nan,Double.infinity,try e.maxCm(t)+1] { XCTAssertThrowsError(try e.volume(t,cm)) } } }
    func testReverseRoundTrip() throws { let e=try TankEngine(); XCTAssertEqual(try e.volume("Sludge M02",e.sounding("Sludge M02",32.2)),32.2,accuracy:1e-9) }
    func testPlateauUsesFirstSounding() throws { XCTAssertEqual(try TankEngine().sounding("Grey Water Tank M14",36.86),300,accuracy:1e-9) }
}
final class TransferChronologyTest: XCTestCase {
    struct Row { var id:Int64; var time:String? }
    func ordered(_ rows:[Row])->[Int64] { TransferChronology.order(rows,time:{$0.time},id:{$0.id}).map(\.id) }
    func testNormalizeTimes(){ XCTAssertEqual(TransferChronology.normalize("9:00 AM"),"09:00"); XCTAssertEqual(TransferChronology.normalize("2:30 PM"),"14:30"); XCTAssertEqual(TransferChronology.normalize("12:00 AM"),"00:00"); XCTAssertNil(TransferChronology.normalize("25:00")) }
    func testReversedEntryOrder(){ XCTAssertEqual(ordered([Row(id:1,time:"11:00"),Row(id:2,time:"09:00")]),[2,1]) }
    func testEditedTime(){ XCTAssertEqual(ordered([Row(id:1,time:"11:00"),Row(id:2,time:"12:00")]),[1,2]) }
    func testUnknownSlotAndTies(){ XCTAssertEqual(ordered([Row(id:1,time:"11:00"),Row(id:3,time:nil),Row(id:2,time:"09:00")]),[2,3,1]); XCTAssertEqual(ordered([Row(id:2,time:"09:00"),Row(id:1,time:"09:00")]),[1,2]) }
}
