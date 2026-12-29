import Foundation
import SwiftData

/// A blood test the app knows by name. Values stay in the unit your lab printed; nothing is converted.
struct LabTest: Identifiable, Hashable {
    struct Unit: Hashable {
        let name: String
        /// Outside this, a value was almost certainly misread. This is not a healthy range.
        let plausible: ClosedRange<Double>
    }

    let id: String
    let name: String
    let aliases: [String]
    let units: [Unit]

    static func == (a: LabTest, b: LabTest) -> Bool { a.id == b.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    func isPlausible(_ value: Double, unit: String) -> Bool {
        units.first { $0.name == unit }?.plausible.contains(value) ?? false
    }

    private init(_ id: String, _ name: String, _ aliases: [String], _ units: [(String, ClosedRange<Double>)]) {
        self.id = id
        self.name = name
        self.aliases = aliases
        self.units = units.map { Unit(name: $0.0, plausible: $0.1) }
    }

    static func named(_ id: String) -> LabTest? { byID[id] }
    private static let byID = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })

    static let all: [LabTest] = [
        // Blood count
        .init("hb", "Haemoglobin", ["haemoglobin", "hemoglobin", "hb", "hgb"], [("g/dL", 3...25), ("g/L", 30...250)]),
        .init("rbc", "Red blood cells", ["red blood cell count", "red blood cells", "rbc count", "total rbc count", "rbc"], [("million/µL", 1...10), ("10^12/L", 1...10)]),
        .init("wbc", "White blood cells", ["white blood cell count", "white blood cells", "total leucocyte count", "total leukocyte count", "total wbc count", "wbc count", "wbc", "tlc"],
              [("10^3/µL", 0.3...150), ("10^9/L", 0.3...150), ("/µL", 300...150_000)]),
        .init("plt", "Platelets", ["platelet count", "platelets count", "platelets", "platelet", "plt"],
              [("10^3/µL", 5...1500), ("10^9/L", 5...1500), ("/µL", 5_000...1_500_000), ("lakh/µL", 0.05...15)]),
        .init("pcv", "Haematocrit", ["packed cell volume", "haematocrit", "hematocrit", "pcv", "hct"], [("%", 10...75)]),
        .init("mcv", "MCV", ["mean corpuscular volume", "mean cell volume", "mcv"], [("fL", 40...150)]),
        .init("esr", "ESR", ["erythrocyte sedimentation rate", "esr"], [("mm/hr", 0...150)]),
        // Sugar
        .init("glucose", "Fasting glucose", ["fasting blood glucose", "fasting blood sugar", "fasting plasma glucose", "fasting glucose", "glucose fasting",
                                             "blood sugar fasting", "blood glucose fasting", "plasma glucose fasting", "sugar fasting", "fbs", "fpg"],
              [("mg/dL", 20...800), ("mmol/L", 1...45)]),
        .init("hba1c", "HbA1c", ["glycated haemoglobin", "glycated hemoglobin", "glycosylated haemoglobin", "glycosylated hemoglobin",
                                 "haemoglobin a1c", "hemoglobin a1c", "hba1c", "hb a1c", "a1c"], [("%", 3...20), ("mmol/mol", 9...200)]),
        // Fats
        .init("chol", "Total cholesterol", ["total cholesterol", "cholesterol total", "cholesterol"], [("mg/dL", 50...800), ("mmol/L", 1...21)]),
        .init("ldl", "LDL cholesterol", ["ldl cholesterol", "cholesterol ldl", "ldl cholesterol calculated", "ldl"], [("mg/dL", 5...600), ("mmol/L", 0.1...16)]),
        .init("hdl", "HDL cholesterol", ["hdl cholesterol", "cholesterol hdl", "hdl"], [("mg/dL", 5...200), ("mmol/L", 0.1...5.5)]),
        .init("tg", "Triglycerides", ["triglycerides", "triglyceride"], [("mg/dL", 15...5000), ("mmol/L", 0.15...57)]),
        // Kidney
        .init("creat", "Creatinine", ["creatinine"], [("mg/dL", 0.1...25), ("µmol/L", 9...2200)]),
        .init("urea", "Urea", ["blood urea", "urea"], [("mg/dL", 3...400), ("mmol/L", 0.5...67)]),
        .init("bun", "Urea nitrogen", ["blood urea nitrogen", "urea nitrogen", "bun"], [("mg/dL", 1...200), ("mmol/L", 0.4...71)]),
        .init("uric", "Uric acid", ["uric acid"], [("mg/dL", 0.5...25), ("µmol/L", 30...1500)]),
        .init("egfr", "eGFR", ["estimated glomerular filtration rate", "estimated gfr", "egfr", "gfr"], [("mL/min/1.73m²", 2...200)]),
        // Liver
        .init("alt", "ALT (SGPT)", ["alanine aminotransferase", "alanine transaminase", "sgpt", "alt"], [("U/L", 1...10_000)]),
        .init("ast", "AST (SGOT)", ["aspartate aminotransferase", "aspartate transaminase", "sgot", "ast"], [("U/L", 1...10_000)]),
        .init("alp", "Alkaline phosphatase", ["alkaline phosphatase", "alp"], [("U/L", 5...5000)]),
        .init("ggt", "GGT", ["gamma glutamyl transferase", "gamma gt", "ggtp", "ggt"], [("U/L", 1...5000)]),
        .init("bili", "Total bilirubin", ["total bilirubin", "bilirubin total"], [("mg/dL", 0.05...50), ("µmol/L", 1...850)]),
        .init("alb", "Albumin", ["albumin"], [("g/dL", 1...7), ("g/L", 10...70)]),
        .init("tp", "Total protein", ["total protein", "total proteins", "protein total"], [("g/dL", 2...15), ("g/L", 20...150)]),
        // Thyroid
        .init("tsh", "TSH", ["thyroid stimulating hormone", "tsh ultrasensitive", "tsh"], [("mIU/L", 0.001...200)]),
        .init("ft4", "Free T4", ["free thyroxine", "free t4", "ft4"], [("ng/dL", 0.05...10), ("pmol/L", 0.5...130)]),
        .init("ft3", "Free T3", ["free triiodothyronine", "free t3", "ft3"], [("pg/mL", 0.3...35), ("pmol/L", 0.5...55)]),
        // Vitamins and iron
        .init("vitd", "Vitamin D", ["25 hydroxy vitamin d", "25 oh vitamin d", "hydroxy vitamin d", "oh vitamin d", "vitamin d 25 hydroxy", "vitamin d 25 oh",
                                    "vitamin d total", "vitamin d3", "vitamin d"], [("ng/mL", 2...250), ("nmol/L", 5...620)]),
        .init("b12", "Vitamin B12", ["vitamin b12", "vitamin b 12", "cyanocobalamin", "cobalamin", "b12"], [("pg/mL", 30...6000), ("pmol/L", 20...4500)]),
        .init("folate", "Folate", ["folic acid", "folate"], [("ng/mL", 0.3...60), ("nmol/L", 0.7...140)]),
        .init("ferritin", "Ferritin", ["ferritin"], [("ng/mL", 0.5...20_000), ("µg/L", 0.5...20_000)]),
        .init("iron", "Iron", ["iron"], [("µg/dL", 3...600), ("µmol/L", 0.5...110)]),
        // Inflammation
        .init("hscrp", "hs-CRP", ["high sensitivity c reactive protein", "high sensitivity crp", "hs crp", "hscrp"], [("mg/L", 0.01...300), ("mg/dL", 0.001...30)]),
        .init("crp", "CRP", ["c reactive protein", "crp"], [("mg/L", 0.01...600), ("mg/dL", 0.001...60)]),
        // Salts and minerals
        .init("na", "Sodium", ["sodium"], [("mmol/L", 90...200)]),
        .init("k", "Potassium", ["potassium"], [("mmol/L", 1...12)]),
        .init("cl", "Chloride", ["chloride"], [("mmol/L", 60...160)]),
        .init("ca", "Calcium", ["total calcium", "calcium total", "calcium"], [("mg/dL", 3...20), ("mmol/L", 0.7...5)]),
        .init("mg", "Magnesium", ["magnesium"], [("mg/dL", 0.3...10), ("mmol/L", 0.1...4)]),
        .init("phos", "Phosphorus", ["inorganic phosphorus", "phosphorus", "phosphate"], [("mg/dL", 0.3...20), ("mmol/L", 0.1...6.5)]),
        // Hormones
        .init("testo", "Total testosterone", ["total testosterone", "testosterone total", "testosterone"], [("ng/dL", 1...3000), ("nmol/L", 0.03...105)]),
        .init("psa", "PSA", ["prostate specific antigen total", "prostate specific antigen", "psa total", "total psa", "psa"], [("ng/mL", 0.003...5000)])
    ]

    /// Ways labs print the same unit, all in lower case with µ written as u.
    static let unitSpellings: [String: [String]] = [
        "g/dL": ["g/dl", "gm/dl", "gms/dl", "gm%", "g%"], "g/L": ["g/l"], "mg/dL": ["mg/dl", "mg%"], "mg/L": ["mg/l"],
        "mmol/L": ["mmol/l", "meq/l"], "µmol/L": ["umol/l"], "nmol/L": ["nmol/l"], "pmol/L": ["pmol/l"], "mmol/mol": ["mmol/mol"],
        "ng/mL": ["ng/ml"], "ng/dL": ["ng/dl"], "pg/mL": ["pg/ml"], "µg/L": ["ug/l"], "µg/dL": ["ug/dl", "mcg/dl"],
        "U/L": ["u/l", "iu/l"], "mIU/L": ["miu/l", "uiu/ml", "mu/l", "uu/ml", "micro iu/ml"], "%": ["%"], "fL": ["fl"],
        "mm/hr": ["mm/hr", "mm/h", "mm/1st hr", "mm/1hr", "mm 1st hour"], "mL/min/1.73m²": ["ml/min/1.73m2", "ml/min/1.73 m2", "ml/min/1.73sq.m", "ml/min"],
        "million/µL": ["million/ul", "mill/ul", "millions/cumm", "million/cumm", "mill/cumm", "mil/cumm", "10^6/ul", "10*6/ul"],
        "10^12/L": ["10^12/l", "10*12/l"], "10^9/L": ["10^9/l", "10*9/l"],
        "10^3/µL": ["10^3/ul", "10*3/ul", "10^3/cumm", "thou/ul", "thousand/ul", "k/ul"],
        "/µL": ["cells/ul", "cells/cumm", "cells/cu.mm", "/cumm", "/cu.mm", "/ul"],
        "lakh/µL": ["lakhs/cumm", "lakh/cumm", "lakhs/ul", "lakh/ul", "lac/cumm", "lacs/cumm"]
    ]
}

/// One lab value you confirmed.
@Model
final class LabResult {
    var id: UUID = UUID()
    var createdAt: Date = Date.now
    var updatedAt: Date = Date.now
    var date: Date = Date.now
    var testID: String = ""
    var value: Double = 0
    var unit: String = ""
    /// The normal range printed on that report.
    var low: Double?
    var high: Double?
    var documentID: UUID?

    init(testID: String, value: Double, unit: String, low: Double? = nil, high: Double? = nil, date: Date = .now, documentID: UUID? = nil) {
        self.testID = testID
        self.value = value
        self.unit = unit
        self.low = low
        self.high = high
        self.date = date
        self.documentID = documentID
    }

    var name: String { LabTest.named(testID)?.name ?? testID }
    var status: LabStatus { LabStatus(value: value, low: low, high: high) }
}

enum LabStatus: Equatable {
    case below, inRange, above, unknown

    init(value: Double, low: Double?, high: Double?) {
        if let low, value < low { self = .below }
        else if let high, value > high { self = .above }
        else { self = low == nil && high == nil ? .unknown : .inRange }
    }

    var text: String {
        switch self {
        case .below: "Below the lab's range"
        case .above: "Above the lab's range"
        case .inRange: "In the lab's range"
        case .unknown: "No range saved"
        }
    }
    var isOutside: Bool { self == .below || self == .above }
}
