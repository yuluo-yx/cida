import Foundation

/// The model page's user-facing state, kept separate from its SwiftUI layout.
struct ModelServiceSettingsPresentation: Equatable, Sendable {
  let status: ModelServiceStatus
  let note: String?
  let detail: String?
  let canCheck: Bool
  let showsReturnToPanel: Bool

  static func make(
    settings: CidaSettings,
    status: ModelServiceStatus,
    lastCheck: ModelServiceCheckRecord?,
    isChecking: Bool,
    isRecentlyUpdated: Bool
  ) -> Self {
    let note: String?
    switch status {
    case .incomplete:
      note = settings.modelService.missingFields(hasAPIKey: !settings.apiKey.isEmpty)
        .contains("api-key")
        ? "还差 API Key。复制配置提示词交给 AI 助手，按它的提示把 Key 交给辞达；Key 不必发进对话。"
        : "复制配置提示词，交给 AI 助手继续配置。"
    case .failed:
      note = "复制配置提示词，交给 AI 助手继续检查。"
    case .unchecked:
      let changed = lastCheck == nil ? "" : "配置已更新，之前的检查结果不再适用。"
      note = changed + "可以直接使用；想确认就点「检查」。"
    case .checking, .passed:
      note = nil
    }

    let detail = [status.checkedAtCaption, isRecentlyUpdated ? "刚刚更新" : nil]
      .compactMap { $0 }
      .joined(separator: " · ")

    return Self(
      status: status,
      note: note,
      detail: detail.isEmpty ? nil : detail,
      canCheck: settings.isModelServiceComplete && !isChecking,
      showsReturnToPanel: status == .unchecked
    )
  }
}
