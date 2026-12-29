import Foundation

struct FoodEstimate: Codable, Equatable {
    struct Item: Codable, Equatable, Hashable { let name: String; let grams: Double; let kcal: Double }
    let is_food: Bool
    let name: String
    let items: [Item]
    let kcal: Double
    let kcal_low: Double
    let kcal_high: Double
    let protein_g: Double
    let carbs_g: Double
    let fat_g: Double
    let note: String

    /// Models can return nonsense. Only a believable meal gets through.
    var isBelievable: Bool {
        let all = [kcal, kcal_low, kcal_high, protein_g, carbs_g, fat_g]
        return all.allSatisfy { $0.isFinite && $0 >= 0 } && kcal <= 10_000 && kcal_low <= kcal && kcal <= kcal_high
    }
}

/// Talks to OpenRouter with your own key. Off until you add one.
struct OpenRouter {
    static let models: [(id: String, name: String)] = [
        ("openai/gpt-6.1-terra", "OpenAI GPT-6.1 Terra"),
        ("google/gemini-4-hydrogen", "Google Gemini 4 Hydrogen"),
        ("anthropic/claude-sonnet-5.6", "Anthropic Claude Sonnet 5.6")
    ]
    static let keychain = KeychainItem(account: "openrouter-key")
    static var hasKey: Bool { keychain.load()?.isEmpty == false }
    static var model: String {
        get { UserDefaults.standard.string(forKey: "aiModel") ?? models[0].id }
        set { UserDefaults.standard.set(newValue, forKey: "aiModel") }
    }

    enum Problem: LocalizedError, Equatable {
        case noKey, badKey, noCredit, noPrivateProvider, busy, notFood, unclear, server(String)
        var errorDescription: String? {
            switch self {
            case .noKey: "Add your OpenRouter key in Settings › AI first."
            case .badKey: "OpenRouter didn't accept your key. Check it in Settings › AI."
            case .noCredit: "Your OpenRouter account is out of credit."
            case .noPrivateProvider: "No provider for this model meets your privacy rules right now, so the request was refused. Try another model in Settings › AI."
            case .busy: "The AI service is busy. Try again in a minute."
            case .notFood: "The AI didn't see any food in this photo. You can still type it in."
            case .unclear: "The answer didn't make sense, so it was ignored. Try again, or type the numbers in."
            case .server(let text): text
            }
        }
    }

    static let instructions = """
    Estimate the nutrition of the meal in the photo. List each visible food with its likely cooked weight in grams and its kcal. \
    Include oil, ghee, butter, sugar and sauces that such a dish usually contains. Judge size from plates, cutlery and hands. \
    kcal is your best single estimate for everything shown; kcal_low and kcal_high are a realistic range. \
    If the person describes the meal, trust that over the picture. Keep name under 6 words and note under 20 words, naming the biggest uncertainty. \
    If there is no food, set is_food to false and all numbers to 0. Don't describe people.
    """

    /// Everything that leaves the phone is built here. No name, account, date, location or Health data.
    static func body(photo: Data, hint: String, model: String) throws -> Data {
        let number: [String: Any] = ["type": "number"], text: [String: Any] = ["type": "string"]
        func object(_ p: [String: Any]) -> [String: Any] {
            ["type": "object", "properties": p, "required": p.keys.sorted(), "additionalProperties": false]
        }
        let schema = object([
            "is_food": ["type": "boolean"], "name": text, "note": text,
            "items": ["type": "array", "items": object(["name": text, "grams": number, "kcal": number])],
            "kcal": number, "kcal_low": number, "kcal_high": number, "protein_g": number, "carbs_g": number, "fat_g": number
        ])
        var content: [[String: Any]] = [["type": "image_url", "image_url": ["url": "data:image/jpeg;base64," + photo.base64EncodedString()]]]
        let hint = hint.trimmingCharacters(in: .whitespacesAndNewlines)
        content.insert(["type": "text", "text": hint.isEmpty ? "Estimate this meal." : "Estimate this meal. Description: \(hint)"], at: 0)
        return try JSONSerialization.data(withJSONObject: [
            "model": model,
            "messages": [["role": "system", "content": instructions], ["role": "user", "content": content]],
            "response_format": ["type": "json_schema", "json_schema": ["name": "meal", "strict": true, "schema": schema]],
            "max_tokens": 4000,
            // Only providers that keep nothing and don't train on it. OpenRouter refuses the request if there are none.
            "provider": ["zdr": true, "data_collection": "deny", "require_parameters": true]
        ] as [String: Any], options: .sortedKeys)
    }

    static func estimate(photo: Data, hint: String, model: String) async throws -> FoodEstimate {
        guard let raw = keychain.load(), let key = String(data: raw, encoding: .utf8), !key.isEmpty else { throw Problem.noKey }
        var request = URLRequest(url: URL(string: "https://openrouter.ai/api/v1/chat/completions")!, timeoutInterval: 90)
        request.httpMethod = "POST"
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try body(photo: photo, hint: hint, model: model)
        let session = URLSession(configuration: .ephemeral)   // nothing cached on disk
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(for: request)
        return try parse(data, status: (response as? HTTPURLResponse)?.statusCode ?? 0)
    }

    static func parse(_ data: Data, status: Int) throws -> FoodEstimate {
        struct Failure: Decodable { struct E: Decodable { let message: String? }; let error: E? }
        struct Reply: Decodable { struct C: Decodable { struct M: Decodable { let content: String? }; let message: M }; let choices: [C] }
        let message = (try? JSONDecoder().decode(Failure.self, from: data))?.error?.message
        switch status {
        case 200: break
        case 401, 403: throw Problem.badKey
        case 402: throw Problem.noCredit
        case 404: throw Problem.noPrivateProvider
        case 429, 502, 503: throw Problem.busy
        default: throw Problem.server(message ?? "The AI service returned an error (\(status)).")
        }
        if let message { throw Problem.server(message) }
        guard let text = try? JSONDecoder().decode(Reply.self, from: data).choices.first?.message.content,
              let estimate = try? JSONDecoder().decode(FoodEstimate.self, from: Data(text.utf8)) else { throw Problem.unclear }
        guard estimate.is_food else { throw Problem.notFood }
        guard estimate.isBelievable else { throw Problem.unclear }
        return estimate
    }
}
