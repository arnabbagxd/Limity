import Foundation

/// What the tokens in a log would have cost through the API. Nobody on a plan pays this, so the app always calls it an estimate.
struct Tokens: Equatable, Sendable {
    /// Neither read from the cache nor written to it
    var input = 0
    var cached = 0
    var written = 0
    /// Written to be kept longer, which costs more
    var writtenLong = 0
    var output = 0
    var fast = false

    var prompt: Int { input + cached + written + writtenLong }
}

/// Dollars for a million tokens, as published on 27 December 2026. Check both pages before each release:
/// https://platform.claude.com/docs/en/about-claude/pricing and https://developers.openai.com/api/docs/pricing
struct Price: Sendable {
    let input: Double, cached: Double, output: Double
    /// A prompt longer than this costs more, for the whole request.
    var limit = Int.max
    var longInput = 1.0, longOutput = 1.0

    func dollars(_ tokens: Tokens) -> Double {
        let long = tokens.prompt > limit
        // Both companies ask 1.25 times the input price to write to the cache, and twice for the longer kind.
        let prompt = (Double(tokens.input) + 1.25 * Double(tokens.written) + 2 * Double(tokens.writtenLong)) * input
            + Double(tokens.cached) * cached
        let total = prompt * (long ? longInput : 1) + Double(tokens.output) * output * (long ? longOutput : 1)
        return total * (tokens.fast ? 2 : 1) / 1_000_000
    }

    /// Nil for a model without a known price. Nothing is guessed from a similar name.
    static func of(_ model: String) -> Price? { all[ModelUse.name(model)] }

    private static func gpt(_ input: Double, _ cached: Double, _ output: Double) -> Price {
        Price(input: input, cached: cached, output: output, limit: 272_000, longInput: 2, longOutput: 1.5)
    }

    /// By the name `ModelUse.name` gives
    private static let all: [String: Price] = [
        "Fable 5.2": Price(input: 8, cached: 0.2, output: 40), "Mythos 5.2": Price(input: 8, cached: 0.2, output: 40),
        "Fable 5.1": Price(input: 10, cached: 0.25, output: 50), "Mythos 5.1": Price(input: 10, cached: 0.25, output: 50),
        "Fable 5": Price(input: 10, cached: 1, output: 50), "Mythos 5": Price(input: 10, cached: 1, output: 50),
        "Opus 5.6": Price(input: 4, cached: 0.2, output: 20), "Opus 5.5": Price(input: 4, cached: 0.2, output: 20),
        "Opus 5": Price(input: 5, cached: 0.5, output: 25), "Opus 4.8": Price(input: 5, cached: 0.5, output: 25),
        "Opus 4.7": Price(input: 5, cached: 0.5, output: 25), "Opus 4.6": Price(input: 5, cached: 0.5, output: 25),
        "Opus 4.5": Price(input: 5, cached: 0.5, output: 25),
        "Sonnet 5.6": Price(input: 2, cached: 0.1, output: 10), "Sonnet 5.5": Price(input: 2, cached: 0.1, output: 10),
        "Sonnet 5": Price(input: 2, cached: 0.2, output: 10), "Sonnet 4.6": Price(input: 3, cached: 0.3, output: 15),
        "Sonnet 4.5": Price(input: 3, cached: 0.3, output: 15),
        "Haiku 5.5": Price(input: 0.1, cached: 0.01, output: 0.5, limit: 100_000, longInput: 5, longOutput: 5),
        "Haiku 4.5": Price(input: 1, cached: 0.1, output: 5),

        "GPT-6.3 Astra": gpt(8, 0.4, 40), "GPT-6.2 Astra": gpt(8, 0.4, 40), "GPT-6 Astra": gpt(10, 1, 50),
        "GPT-6.2 Sol": gpt(2, 0.1, 10), "GPT-6.1 Sol": gpt(2, 0.1, 10), "GPT-6 Sol": gpt(2, 0.2, 10),
        "GPT-6.1 Terra": gpt(1, 0.05, 5), "GPT-6 Luna": gpt(0.1, 0.01, 0.5),
        "GPT-5.6 Sol": gpt(5, 0.5, 30), "GPT-5.6 Terra": gpt(2, 0.2, 12), "GPT-5.6 Luna": gpt(0.2, 0.02, 1.2),
        "GPT-5.5": gpt(5, 0.5, 30), "GPT-5.4": gpt(2.5, 0.25, 15),
        "GPT-5.3 Codex": Price(input: 1.75, cached: 0.175, output: 14)
    ]
}

struct Cost: Equatable, Sendable {
    var dollars: Double
    /// False when a model had no known price, so the real number is higher
    var complete = true

    /// "About $38 in the last 7 days". Nil when nothing true can be said.
    var text: String? {
        let whole = Int(dollars.rounded())
        guard dollars >= 1 else { return complete && dollars > 0 ? "Less than $1 in the last 7 days" : nil }
        let amount = whole.formatted(.number.locale(Locale(identifier: "en_US")))
        // "At least" has to stay true, so it never rounds up.
        return complete ? "About $\(amount) in the last 7 days"
            : "At least $\(Int(dollars).formatted(.number.locale(Locale(identifier: "en_US")))) in the last 7 days"
    }
}
