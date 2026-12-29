import Foundation
import PDFKit
import Testing
import UIKit
@testable import HealthDash

struct LabTests {
    private func read(_ line: String) -> LabReading? { LabParser.parse(line) }

    @Test(arguments: [
        ("Haemoglobin 14.2 g/dL 13.0 - 17.0", "hb", 14.2, "g/dL", 13.0, 17.0),
        ("Hemoglobin (Hb)  Photometry  14.2 gm/dl (13-17)", "hb", 14.2, "g/dL", 13, 17),
        ("HbA1c (Glycated Haemoglobin) 5.6 % 4.0 – 5.6", "hba1c", 5.6, "%", 4, 5.6),
        ("SGPT / ALT 32 U/L 0-45", "alt", 32, "U/L", 0, 45),
        ("ALT (SGPT) 32 IU/L 5 - 45", "alt", 32, "U/L", 5, 45),
        ("Platelet Count 2.5 lakhs/cumm 1.5 - 4.5", "plt", 2.5, "lakh/µL", 1.5, 4.5),
        ("Platelet Count 2,50,000 /cumm 1,50,000 - 4,50,000", "plt", 250_000, "/µL", 150_000, 450_000),
        ("Potassium 4.1 mmol/L 3.5-5.1 12-11-2026", "k", 4.1, "mmol/L", 3.5, 5.1),
        ("WBC Count 7.2 10^3/µL 4.0-11.0", "wbc", 7.2, "10^3/µL", 4, 11),
        ("Total Leucocyte Count 7200 cells/cu.mm 4000 - 11000", "wbc", 7200, "/µL", 4000, 11000),
        ("White blood cells 7.2 x10³/µL 4 - 11", "wbc", 7.2, "10^3/µL", 4, 11),
        ("RBC Count 5.1 million/cumm 4.5 - 5.5", "rbc", 5.1, "million/µL", 4.5, 5.5),
        ("TSH 2.35 µIU/mL 0.40 - 4.20", "tsh", 2.35, "mIU/L", 0.4, 4.2),
        ("25-Hydroxy Vitamin D 21.5 ng/mL 30 - 100", "vitd", 21.5, "ng/mL", 30, 100),
        ("Vitamin D (25-OH) 21.5 ng/mL 30 to 100", "vitd", 21.5, "ng/mL", 30, 100),
        ("Vitamin B12 410 pg/mL 211-911", "b12", 410, "pg/mL", 211, 911),
        ("S. Creatinine 0.92 mg/dL 0.7 - 1.3", "creat", 0.92, "mg/dL", 0.7, 1.3),
        ("Serum Sodium 140 mmol/L 135-145", "na", 140, "mmol/L", 135, 145),
        ("3 Glucose, Fasting 92 mg/dL 70 - 100", "glucose", 92, "mg/dL", 70, 100),
        ("Haemoglobin 13-17 14.2 H g/dL", "hb", 14.2, "g/dL", 13, 17)
    ])
    func readsCommonLayouts(_ line: String, _ id: String, _ value: Double, _ unit: String, _ low: Double, _ high: Double) throws {
        let r = try #require(read(line))
        #expect(r.test.id == id && r.value == value && r.unit == unit && r.low == low && r.high == high, "\(r)")
        #expect(r.doubt == nil)
    }

    @Test func oneSidedRanges() throws {
        let ldl = try #require(read("LDL Cholesterol 108 mg/dL < 100"))
        #expect(ldl.value == 108 && ldl.low == nil && ldl.high == 100 && ldl.doubt == nil)
        let hdl = try #require(read("HDL-Cholesterol 48 mg/dL >40"))
        #expect(hdl.value == 48 && hdl.low == 40 && hdl.high == nil)
        #expect(try #require(read("Triglycerides 130 mg/dL up to 150")).high == 150)
    }

    @Test(arguments: ["LDL / HDL Ratio 2.3", "Total Cholesterol/HDL Ratio 4.1", "Albumin / Globulin Ratio 1.6", "Iron Binding Capacity 310 µg/dL",
                      "Non-HDL Cholesterol 130 mg/dL", "VLDL 22 mg/dL", "Bilirubin Direct 0.2 mg/dL", "Mean Corpuscular Haemoglobin 29 pg", "Creatinine, Urine 90 mg/dL",
                      "Haemoglobin", "Patient ID 12345", "TSH < 0.01 mIU/L 0.4 - 4.2", "Ironwood Hospital 24", "Haemoglobin A2 2.4 %", ""])
    func skipsOtherTestsAndUnclearResults(_ line: String) {
        if let r = read(line) { #expect(r.doubt != nil, "\(line) → \(r)") }
    }

    @Test func doubtfulLinesAreFlagged() throws {
        #expect(try #require(read("Haemoglobin 142 g/dL 13 - 17")).doubt != nil)          // lost decimal point
        #expect(try #require(read("Haemoglobin 14.2 13.9 g/dL 13 - 17")).doubt != nil)     // this visit and the last one
        #expect(try #require(read("Haemoglobin 14.2 13 - 17")).doubt != nil)               // no unit
        let both = try #require(read("Haemoglobin 14.2 g/dL M: 13 - 17 F: 12 - 15"))
        #expect(both.doubt != nil && both.low == nil && both.high == nil)                  // whose range?
        #expect(try #require(read("Haemoglobin 14.2 g/dL 13 - 17 12/11/2026")).doubt == nil)
    }

    @Test func statusUsesTheLabsRange() {
        #expect(LabStatus(value: 12, low: 13, high: 17) == .below)
        #expect(LabStatus(value: 13, low: 13, high: 17) == .inRange)
        #expect(LabStatus(value: 108, low: nil, high: 100) == .above)
        #expect(LabStatus(value: 5, low: nil, high: nil) == .unknown)
    }

    @Test @MainActor func smallValuesKeepTheirDigits() {
        #expect(GymMath.parseNumber(NumberField.text(0.008, digits: 5)) == 0.008)
        #expect(GymMath.parseNumber(NumberField.text(62.5, digits: 2)) == 62.5)
    }

    @Test func everyUnitHasASpelling() {
        for t in LabTest.all { for u in t.units { #expect(LabTest.unitSpellings[u.name]?.isEmpty == false, "\(t.id) \(u.name)") } }
        #expect(Set(LabTest.all.map(\.id)).count == LabTest.all.count)
    }

    // MARK: Whole reports

    private static let table: [[String]] = [
        ["Test", "Result", "Unit", "Reference"], ["Haemoglobin", "14.2", "g/dL", "13.0 - 17.0"], ["Platelet Count", "250", "10^3/uL", "150 - 450"],
        ["Fasting Blood Sugar", "92", "mg/dL", "70 - 100"], ["LDL Cholesterol", "108", "mg/dL", "< 100"], ["LDL / HDL Ratio", "2.3", "", "< 3.5"],
        ["TSH", "2.35", "mIU/L", "0.40 - 4.20"], ["Vitamin D (25-OH)", "21.5", "ng/mL", "30 - 100"]
    ]
    private static let expected: [String: Double] = ["hb": 14.2, "plt": 250, "glucose": 92, "ldl": 108, "tsh": 2.35, "vitd": 21.5]

    private static func draw(scale: CGFloat) {
        UIColor.white.setFill()
        UIRectFill(CGRect(x: 0, y: 0, width: 595 * scale, height: 842 * scale))
        ("Sample Lab    Name: Test Person    Age 30" as NSString).draw(at: CGPoint(x: 40 * scale, y: 40 * scale), withAttributes: [.font: UIFont.systemFont(ofSize: 12 * scale)])
        for (y, row) in table.enumerated() {
            for (x, cell) in zip([40, 240, 330, 430], row) {
                (cell as NSString).draw(at: CGPoint(x: CGFloat(x) * scale, y: CGFloat(110 + y * 28) * scale), withAttributes: [.font: UIFont.systemFont(ofSize: 12 * scale)])
            }
        }
    }

    @Test func readsADigitalReport() throws {
        let pdf = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 595, height: 842)).pdfData { c in c.beginPage(); Self.draw(scale: 1) }
        let found = try LabReader.read(pdf)
        #expect(Dictionary(uniqueKeysWithValues: found.map { ($0.reading.test.id, $0.reading.value) }) == Self.expected)
        #expect(found.allSatisfy { $0.reading.doubt == nil && $0.picture != nil })
    }

    @Test func readsAScannedReport() throws {
        let f = UIGraphicsImageRendererFormat(); f.scale = 1
        let photo = UIGraphicsImageRenderer(size: CGSize(width: 595 * 4, height: 842 * 4), format: f).jpegData(withCompressionQuality: 0.8) { _ in Self.draw(scale: 4) }
        let found = try LabReader.read(DocumentTools.pdf(from: photo))
        print("SCAN", found.map { "\($0.reading.test.id)=\($0.reading.value) \($0.reading.doubt ?? "ok")" })
        #expect(Dictionary(found.map { ($0.reading.test.id, $0.reading.value) }, uniquingKeysWith: { a, _ in a }) == Self.expected)
    }

    @Test func unreadableFilesSaySo() {
        #expect(throws: LabReader.Problem.unreadable) { try LabReader.read(Data("nope".utf8)) }
    }
}
