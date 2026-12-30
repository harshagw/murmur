import Foundation

@MainActor
enum CleanupEvaluation {
  private struct Fixture: Decodable {
    struct Example: Decodable {
      let id, transcript, expected: String
    }
    let dictionary: String
    let examples: [Example]
  }

  private struct Result: Encodable {
    let id, variant, input, expected, output, outcome: String
    let model, response, requestedEffort, reportedEffort: String?
    let httpStatus, milliseconds, headersMilliseconds, firstTextMilliseconds: Int?
    let tokens, inputTokens, outputTokens, reasoningTokens, cachedInputTokens: Int?
  }

  static func run(_ arguments: [String]) async throws {
    guard (3...4).contains(arguments.count) else {
      throw EvaluationError(
        "Usage: Murmur --evaluate-cleanup <model> <prompt.txt> <examples.json> [short-prompt.txt]")
    }
    let (model, promptPath, fixturePath) = (arguments[0], arguments[1], arguments[2])
    func readPrompt(_ path: String) throws -> String {
      let prompt = try String(contentsOfFile: path, encoding: .utf8)
      guard !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
        throw EvaluationError("Provide a nonempty prompt.")
      }
      return prompt
    }
    let prompt = try readPrompt(promptPath)
    let fixture = try JSONDecoder().decode(
      Fixture.self, from: Data(contentsOf: URL(fileURLWithPath: fixturePath)))
    guard !fixture.examples.isEmpty else { throw EvaluationError("Provide at least one example.") }

    var variants = [("baseline", ChatGPT.Evaluation(
      model: model, prompt: prompt, dictionary: fixture.dictionary))]
    if arguments.count == 4 {
      variants.append(("reasoning-none", ChatGPT.Evaluation(
        model: model, prompt: prompt, dictionary: fixture.dictionary, effort: "none")))
      variants.append(("short-prompt", ChatGPT.Evaluation(
        model: model, prompt: try readPrompt(arguments[3]), dictionary: fixture.dictionary)))
    }

    let chatGPT = ChatGPT()
    guard try await chatGPT.prepareEvaluation(model: model) else {
      throw EvaluationError(
        "A current ChatGPT session with access to \(model) is required. Open Murmur and refresh models or reconnect.")
    }
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    for (index, example) in fixture.examples.enumerated() {
      // Rotate the order, and issue one request at a time to resemble real dictation.
      for offset in variants.indices {
        let (variant, evaluation) = variants[(index + offset) % variants.count]
        let cleaned = await chatGPT.clean(example.transcript, evaluation: evaluation)
        let details = cleaned.details
        let usage = details?.usage
        let result = Result(
          id: example.id, variant: variant, input: example.transcript,
          expected: example.expected, output: cleaned.text, outcome: details?.outcome ?? "Skipped",
          model: details?.returnedModel, response: details?.returnedText,
          requestedEffort: details?.requestedEffort, reportedEffort: details?.reportedEffort,
          httpStatus: details?.httpStatus, milliseconds: details?.milliseconds,
          headersMilliseconds: details?.headersMilliseconds,
          firstTextMilliseconds: details?.firstTextMilliseconds, tokens: usage?.total_tokens,
          inputTokens: usage?.input_tokens, outputTokens: usage?.output_tokens,
          reasoningTokens: usage?.output_tokens_details?.reasoning_tokens,
          cachedInputTokens: usage?.input_tokens_details?.cached_tokens)
        FileHandle.standardOutput.write(try encoder.encode(result) + Data([10]))
      }
    }
  }

  private struct EvaluationError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
  }
}
