import XCTest
@testable import LedgerCore

final class PlatformTests: XCTestCase {
  private func document(_ header: String, body: String = "") -> OCRDocument {
    OCRDocument(hash: "", boxes: [
      TextBox(text: header, x: 0, y: 0.1, width: 1, height: 0.05, confidence: 1),
      TextBox(text: body, x: 0, y: 0.5, width: 1, height: 0.05, confidence: 1)
    ])
  }
  func testPlatformUsesBrandOrLayoutNotFundIssuer() {
    XCTAssertEqual(ScreenshotParser.platform(document("京东金融")), "京东金融")
    XCTAssertEqual(ScreenshotParser.platform(document("支付宝")), "支付宝")
    XCTAssertEqual(ScreenshotParser.platform(document("理财通")), "微信")
    XCTAssertEqual(ScreenshotParser.platform(document("账户总览", body: "专项账户 直接可用")), "招行")
    XCTAssertEqual(ScreenshotParser.platform(document("基金", body: "招商中证白酒指数A")), "待填写平台")
  }
  func testBankScrollPositionAndMergedIncomeLabels() {
    func box(_ text: String, _ x: Double, _ y: Double) -> TextBox {
      TextBox(text: text, x: x, y: y, width: 0.2, height: 0.014, confidence: 1)
    }
    let doc = OCRDocument(hash: "mobile-bank", boxes: [
      box("账户总览", 0.42, 0.076),
      box("兴业兴睿两年持有期混合C", 0.075, 0.119),
      box("1,302.90", 0.725, 0.149),
      box("昨日收益 -57.52", 0.075, 0.155),
      box("持仓收益 302.90", 0.075, 0.181),
      box("招商中证白酒指数A", 0.075, 0.4),
      box("23,125.04", 0.704, 0.43),
      box("昨日收益 -188.01", 0.075, 0.433),
      box("持仓收益 -26,419.96", 0.075, 0.461)
    ])
    let rows = ScreenshotParser.parse(doc).rows
    XCTAssertEqual(rows.map(\.name), ["兴业兴睿两年持有期混合C", "招商中证白酒指数A"])
    XCTAssertEqual(rows.map(\.value), [130290, 2312504])
    XCTAssertEqual(rows.map(\.gain), [30290, -2641996])
    XCTAssertEqual(rows.map(\.costCandidate), [100000, 4954500])
  }
}
