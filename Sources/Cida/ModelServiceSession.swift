import Foundation
import Observation

/// Owns the model service's diagnostic and configuration handoff state. `AppModel` keeps the
/// application-level facade so panel and Settings callers do not need to know this boundary.
@MainActor
@Observable
final class ModelServiceSession {
  private(set) var lastCheck: ModelServiceCheckRecord?
  var isChecking: Bool { checkingFingerprint != nil }
  private(set) var isRecentlyUpdated = false
  private(set) var hasCopiedPrompt = false
  private(set) var isShowingCopiedFeedback = false

  private var checkingFingerprint: String?
  @ObservationIgnored private var configurationPromptFeedbackTask: Task<Void, Never>?
  @ObservationIgnored private var recentUpdateTask: Task<Void, Never>?
  private let checkService: @Sendable (CidaSettings) async -> ModelServiceCheckResult
  private let recordCheck: @MainActor (ModelServiceCheckRecord) -> Void

  init(
    lastCheck: ModelServiceCheckRecord?,
    checkService: @escaping @Sendable (CidaSettings) async -> ModelServiceCheckResult,
    recordCheck: @escaping @MainActor (ModelServiceCheckRecord) -> Void
  ) {
    self.lastCheck = lastCheck
    self.checkService = checkService
    self.recordCheck = recordCheck
  }

  func currentCheck(for settings: CidaSettings) -> ModelServiceCheckRecord? {
    guard settings.isModelServiceComplete,
      let lastCheck,
      lastCheck.fingerprint == settings.modelServiceFingerprint
    else { return nil }
    return lastCheck
  }

  func status(for settings: CidaSettings) -> ModelServiceStatus {
    guard settings.isModelServiceComplete else { return .incomplete }
    if let checkingFingerprint, checkingFingerprint == settings.modelServiceFingerprint {
      return .checking
    }
    guard let check = currentCheck(for: settings) else { return .unchecked }
    return check.passed ? .passed(check.checkedAt) : .failed(check.checkedAt)
  }

  func configurationPrompt(
    settings: CidaSettings,
    requestFailure: ProcessingFailure?,
    previewFailure: ProcessingFailure?
  ) -> String {
    ConfigurationPrompt.text(
      settings: settings,
      lastCheck: currentCheck(for: settings),
      requestFailure: requestFailure,
      previewFailure: previewFailure
    )
  }

  func copyPrompt() {
    hasCopiedPrompt = true
    isShowingCopiedFeedback = true
    configurationPromptFeedbackTask?.cancel()
    configurationPromptFeedbackTask = Task { @MainActor [weak self] in
      try? await Task.sleep(for: .milliseconds(CidaMotion.copiedHoldMilliseconds))
      guard !Task.isCancelled else { return }
      self?.isShowingCopiedFeedback = false
    }
  }

  func applyExternalSettings(
    _ settings: CidaSettings, replacing previous: CidaSettings, lastCheck: ModelServiceCheckRecord?
  ) {
    let changed = settings.modelService != previous.modelService || settings.apiKey != previous.apiKey
      || lastCheck != self.lastCheck
    self.lastCheck = lastCheck
    if settings.isModelServiceComplete { hasCopiedPrompt = false }
    guard changed else { return }
    isRecentlyUpdated = true
    recentUpdateTask?.cancel()
    recentUpdateTask = Task { @MainActor [weak self] in
      try? await Task.sleep(for: .seconds(3))
      guard !Task.isCancelled else { return }
      self?.isRecentlyUpdated = false
    }
  }

  #if DEBUG
    func setDesignState(
      copied: Bool = false,
      recentlyUpdated: Bool = false,
      checking: Bool = false,
      lastCheck: ModelServiceCheckRecord? = nil,
      fingerprint: String? = nil
    ) {
      hasCopiedPrompt = copied
      isShowingCopiedFeedback = copied
      isRecentlyUpdated = recentlyUpdated
      checkingFingerprint = checking ? fingerprint : nil
      self.lastCheck = lastCheck
    }
  #endif

  func check(
    settings: CidaSettings,
    isCurrent: @MainActor (String) -> Bool
  ) async {
    guard !isChecking, settings.isModelServiceComplete else { return }
    let fingerprint = settings.modelServiceFingerprint
    checkingFingerprint = fingerprint
    defer { checkingFingerprint = nil }
    let result = await checkService(settings)
    if result.record.fingerprint == fingerprint, isCurrent(fingerprint) {
      recordCheck(result.record)
      lastCheck = result.record
    }
  }
}
