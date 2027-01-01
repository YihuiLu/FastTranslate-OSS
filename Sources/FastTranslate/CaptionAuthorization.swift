import Foundation

// Capture only routing metadata before authorization. Never send a key to a changed destination.
// 先固定服务地址和模型，再请求授权。服务发生变更时禁止沿用密钥。
struct CaptionServiceRoute {
    let translation: TranslationDestination
    let recognition: OnlineRecognitionProvider?
    let recognitionAddress: String?
    let recognitionModel: String?

    static func current(source: CaptionRecognitionSource) -> Self {
        let defaults = UserDefaults.standard
        let provider: OnlineRecognitionProvider? = source == .local ? nil :
            (OnlineRecognitionProvider(rawValue: defaults.string(forKey: "onlineRecognitionProvider") ?? "") ?? Config.defaultRecognitionProvider)
        return Self(
            translation: .current, recognition: provider,
            recognitionAddress: provider == .custom ? defaults.string(forKey: "onlineCaptionEndpoint") : nil,
            recognitionModel: provider == .custom ? defaults.string(forKey: "onlineCaptionModel") : nil
        )
    }

    var usesBailian: Bool { recognition == .bailian || translation.service != .compatible }

    func matches(_ other: Self) -> Bool {
        recognition == other.recognition && recognitionAddress == other.recognitionAddress
            && recognitionModel == other.recognitionModel
            && (!usesBailian || translation.workspace == other.translation.workspace)
            && translation.id == other.translation.id
    }

    struct Authorization {
        let connection: OnlineCaptionConfiguration?
        let translation: CaptionTranslation.Authorization
    }

    func authorize(
        readBailian: () async throws -> String = { try await BailianCredential.readForUse() },
        readRecognition: () throws -> ServiceCredentials.Snapshot = { Config.credentials.snapshot(.recognition) },
        validateCompatible: (TranslationDestination) throws -> Void = { _ = try $0.chatRequest() }
    ) async throws -> Authorization {
        try Task.checkCancellation()
        if translation.service == .compatible { try validateCompatible(translation) }
        if usesBailian { _ = try QwenTranslation.host(workspace: translation.workspace) }
        try Task.checkCancellation()
        let key = usesBailian ? try await readBailian() : nil
        try Task.checkCancellation()
        let connection: OnlineCaptionConfiguration?
        switch recognition {
        case .none:
            connection = nil
        case .bailian:
            guard let key else { throw BailianCredential.Failure.missing }
            connection = try OnlineCaptionConfiguration(workspace: translation.workspace, bailianKey: key)
        case .custom:
            let saved = try readRecognition()
            guard saved.endpoint == recognitionAddress, saved.model == recognitionModel else {
                throw TranslatorError.destinationChanged
            }
            if let issue = saved.issue { throw CredentialFailure(message: issue) }
            connection = try OnlineCaptionConfiguration(endpoint: saved.endpoint, model: saved.model, apiKey: saved.key)
        }
        try Task.checkCancellation()
        return Authorization(
            connection: connection,
            translation: CaptionTranslation.Authorization(route: translation, bailianKey: key)
        )
    }
}
