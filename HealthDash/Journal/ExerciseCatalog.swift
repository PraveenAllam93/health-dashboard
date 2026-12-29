import Foundation

enum Muscle: String, CaseIterable, Identifiable, Codable {
    case chest, shoulders, traps, lats, lowerBack, biceps, triceps, forearms
    case abs, obliques, glutes, quads, hamstrings, calves

    var id: String { rawValue }
    var name: String { self == .lowerBack ? "Lower back" : rawValue.capitalized }
}

struct ExerciseInfo: Identifiable, Hashable {
    let name: String
    let primary: Muscle
    var secondary: [Muscle] = []
    var id: String { name }
}

enum ExerciseCatalog {
    static let all: [ExerciseInfo] = [
        .init(name: "Bench press", primary: .chest, secondary: [.triceps, .shoulders]),
        .init(name: "Incline bench press", primary: .chest, secondary: [.shoulders, .triceps]),
        .init(name: "Dumbbell bench press", primary: .chest, secondary: [.triceps, .shoulders]),
        .init(name: "Incline dumbbell press", primary: .chest, secondary: [.shoulders, .triceps]),
        .init(name: "Chest fly", primary: .chest),
        .init(name: "Cable crossover", primary: .chest),
        .init(name: "Push-up", primary: .chest, secondary: [.triceps, .shoulders]),
        .init(name: "Dip", primary: .triceps, secondary: [.chest, .shoulders]),
        .init(name: "Overhead press", primary: .shoulders, secondary: [.triceps]),
        .init(name: "Dumbbell shoulder press", primary: .shoulders, secondary: [.triceps]),
        .init(name: "Lateral raise", primary: .shoulders),
        .init(name: "Rear delt fly", primary: .shoulders, secondary: [.traps]),
        .init(name: "Face pull", primary: .shoulders, secondary: [.traps]),
        .init(name: "Shrug", primary: .traps, secondary: [.forearms]),
        .init(name: "Pull-up", primary: .lats, secondary: [.biceps]),
        .init(name: "Chin-up", primary: .lats, secondary: [.biceps]),
        .init(name: "Lat pulldown", primary: .lats, secondary: [.biceps]),
        .init(name: "Barbell row", primary: .lats, secondary: [.traps, .biceps, .lowerBack]),
        .init(name: "Dumbbell row", primary: .lats, secondary: [.traps, .biceps]),
        .init(name: "Seated cable row", primary: .lats, secondary: [.traps, .biceps]),
        .init(name: "Deadlift", primary: .lowerBack, secondary: [.glutes, .hamstrings, .traps]),
        .init(name: "Back extension", primary: .lowerBack, secondary: [.glutes]),
        .init(name: "Barbell curl", primary: .biceps, secondary: [.forearms]),
        .init(name: "Dumbbell curl", primary: .biceps, secondary: [.forearms]),
        .init(name: "Hammer curl", primary: .biceps, secondary: [.forearms]),
        .init(name: "Triceps pushdown", primary: .triceps),
        .init(name: "Skull crusher", primary: .triceps),
        .init(name: "Overhead triceps extension", primary: .triceps),
        .init(name: "Wrist curl", primary: .forearms),
        .init(name: "Farmer's walk", primary: .forearms, secondary: [.traps]),
        .init(name: "Back squat", primary: .quads, secondary: [.glutes, .lowerBack]),
        .init(name: "Front squat", primary: .quads, secondary: [.glutes, .abs]),
        .init(name: "Leg press", primary: .quads, secondary: [.glutes]),
        .init(name: "Leg extension", primary: .quads),
        .init(name: "Lunge", primary: .quads, secondary: [.glutes, .hamstrings]),
        .init(name: "Bulgarian split squat", primary: .quads, secondary: [.glutes]),
        .init(name: "Romanian deadlift", primary: .hamstrings, secondary: [.glutes, .lowerBack]),
        .init(name: "Leg curl", primary: .hamstrings),
        .init(name: "Hip thrust", primary: .glutes, secondary: [.hamstrings]),
        .init(name: "Standing calf raise", primary: .calves),
        .init(name: "Seated calf raise", primary: .calves),
        .init(name: "Crunch", primary: .abs),
        .init(name: "Hanging leg raise", primary: .abs, secondary: [.obliques]),
        .init(name: "Cable crunch", primary: .abs),
        .init(name: "Russian twist", primary: .obliques, secondary: [.abs]),
        .init(name: "Cable woodchop", primary: .obliques, secondary: [.abs])
    ]

    private static let byName = Dictionary(uniqueKeysWithValues: all.map { ($0.name.lowercased(), $0) })

    static func info(_ name: String) -> ExerciseInfo? { byName[name.lowercased()] }
    static func secondary(_ name: String) -> [Muscle] { info(name)?.secondary ?? [] }
}
