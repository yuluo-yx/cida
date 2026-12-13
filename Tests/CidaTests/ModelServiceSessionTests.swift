import XCTest

@testable import Cida

@MainActor
final class ModelServiceSessionTests: XCTestCase {
  private let checkedAt = Date(timeIntervalSince1970: 1_735_000_000)

  func testIncompleteConfigurationGuidanceNamesOnlyTheMissingKey() {
    var settings = CidaSettings.designPreview
    settings.apiKey = ""
    let missingKey = ModelServiceSettingsPresentation.make(
      settings: settings, status: .incomplete, lastCheck: nil, isChecking: false,
      isRecentlyUpdated: false)
    XCTAssertEqual(missingKey.note,
      "还差 API Key。复制配置提示词交给 AI 助手，按它的提示把 Key 交给辞达；Key 不必发进对话。")
    XCTAssertFalse(missingKey.canCheck)
    XCTAssertFalse(missingKey.showsReturnToPanel)

    settings = .designPreview
    settings.modelService.model = ""
    let missingModel = ModelServiceSettingsPresentation.make(
      settings: settings, status: .incomplete, lastCheck: nil, isChecking: false,
      isRecentlyUpdated: false)
    XCTAssertEqual(missingModel.note, "复制配置提示词，交给 AI 助手继续配置。")
    XCTAssertFalse(missingModel.canCheck)
  }

  func testCompleteConfigurationGuidanceTracksTheCheckAndItsAge() {
    let settings = CidaSettings.designPreview
    let failed = ModelServiceStatus.failed(checkedAt)
    let passed = ModelServiceStatus.passed(checkedAt)
    for status: ModelServiceStatus in [.unchecked, .checking, passed, failed] {
      let page = ModelServiceSettingsPresentation.make(
        settings: settings, status: status, lastCheck: nil, isChecking: status == .checking,
        isRecentlyUpdated: false)
      XCTAssertEqual(page.status, status)
      XCTAssertEqual(page.canCheck, status != .checking)
      XCTAssertEqual(page.showsReturnToPanel, status == .unchecked)
      XCTAssertEqual(page.detail, status.checkedAtCaption)
      switch status {
      case .unchecked: XCTAssertEqual(page.note, "可以直接使用；想确认就点「检查」。")
      case .failed: XCTAssertEqual(page.note, "复制配置提示词，交给 AI 助手继续检查。")
      default: XCTAssertNil(page.note)
      }
    }
  }

  func testAnotherConfigurationsPendingCheckStillBlocksDuplicateRequests() {
    let page = ModelServiceSettingsPresentation.make(
      settings: .designPreview, status: .unchecked,
      lastCheck: ModelServiceCheckRecord(passed: false, checkedAt: checkedAt, fingerprint: "old"),
      isChecking: true, isRecentlyUpdated: true)
    XCTAssertEqual(page.note, "配置已更新，之前的检查结果不再适用。可以直接使用；想确认就点「检查」。")
    XCTAssertEqual(page.detail, "刚刚更新")
    XCTAssertFalse(page.canCheck)
    XCTAssertTrue(page.showsReturnToPanel)
  }

  func testOnlyResultsMatchingBothTheSubmittedAndCurrentSettingsAreRecorded() async {
    let settings = CidaSettings.designPreview
    let fingerprint = settings.modelServiceFingerprint
    let record = ModelServiceCheckRecord(passed: true, checkedAt: checkedAt, fingerprint: fingerprint)
    var saved: [ModelServiceCheckRecord] = []
    let session = ModelServiceSession(
      lastCheck: nil,
      checkService: { settings in
        ModelServiceCheckResult(
          model: settings.modelService.model, duration: 0, reply: "你好", failure: nil,
          request: nil, responseStatus: 200, responseBody: "", record: record)
      }, recordCheck: { saved.append($0) })

    XCTAssertEqual(session.status(for: CidaSettings()), .incomplete)
    await session.check(settings: CidaSettings()) { _ in
      XCTFail("Incomplete settings cannot start a check")
      return true
    }
    await session.check(settings: settings) { _ in false }
    var replacement = settings
    replacement.modelService.model = "replacement"
    await session.check(settings: replacement) { $0 == replacement.modelServiceFingerprint }
    XCTAssertTrue(saved.isEmpty)
    XCTAssertNil(session.lastCheck)
    XCTAssertFalse(session.isChecking)

    await session.check(settings: settings) { $0 == fingerprint }
    XCTAssertEqual(saved, [record])
    XCTAssertEqual(session.status(for: settings), .passed(checkedAt))
    XCTAssertEqual(session.status(for: replacement), .unchecked)
  }
}
