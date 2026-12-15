import AppKit
import LedgerCore
import SwiftUI

struct ImportImageReview: View {
  let store: LedgerStore
  @Binding var image: ReviewImage
  let preview: () -> Void
  let remove: () -> Void
  var body: some View {
    HStack(alignment: .top, spacing: 20) {
      VStack(alignment: .leading, spacing: 12) {
        ScreenshotPreview(url: image.url).frame(maxWidth: .infinity, maxHeight: 460)
          .frame(height: 460).background(Color.primary.opacity(0.025), in: RoundedRectangle(cornerRadius: 12))
          .contentShape(Rectangle()).onTapGesture(count: 2, perform: preview)

        Button("查看完整原图", systemImage: "arrow.up.right.square", action: preview)
          .buttonStyle(LedgerButtonStyle())
        TextField("截图备注（可选），如：支付宝156", text: $image.note, axis: .vertical).lineLimit(2...4)
      }.frame(width: 240)
      VStack(alignment: .leading, spacing: 16) {
        HStack(alignment: .bottom) {
          LedgerInput("账户 / 平台（可选）", text: $image.account)

          Menu("常用平台") {
            ForEach(["支付宝", "招行", "微信", "京东金融"], id: \.self) { account in
              Button(account) { image.account = account }
            }
            Button("不指定") { image.account = "" }
          }.fixedSize()
          Spacer()
          Button(role: .destructive, action: remove) { Label("删除截图", systemImage: "trash") }
            .buttonStyle(LedgerButtonStyle())
        }
        Toggle("这是养老金账户内的产品明细", isOn: $image.isPensionDetails).font(.callout)
        if image.isPensionDetails {
          VStack(spacing: 12) {
            HStack {
              LedgerMoneyInput("账户总额 · 元", text: $image.pensionTotal)
              LedgerMoneyInput("账户收益 · 元", text: $image.pensionGain)
            }
            LedgerMoneyInput("现金余额 · 元", text: $image.pensionCash)
            let accounts = store.assets.filter { $0.kind == .pension }
            if !accounts.isEmpty {
              LedgerChoice(title: "养老金账户", selection: $image.pensionAsset,
                options: [(nil, accounts.count == 1 ? "使用已有账户" : "请选择账户")] + accounts.map { (Optional($0.id), $0.account + " · " + $0.name) })
            }
            Text("多页明细合并为一份账户估值，总额只计入资产一次。请核对完整账户总额。")
              .font(.caption).foregroundStyle(.secondary)
          }.padding(14).background(Color.primary.opacity(0.025), in: RoundedRectangle(cornerRadius: 10))
        }
        ForEach(reviewWarnings, id: \.self) { Text($0).font(.caption).foregroundStyle(.orange) }
        ForEach(image.rows) { row in
          ImportReviewRow(row: $image.rows.identifiedElement(row), categories: store.ledger.categories,
            pension: image.isPensionDetails).id(row.id)
        }
      }.frame(maxWidth: .infinity, alignment: .leading)
    }.id("review")
  }
  private var reviewWarnings: [String] {
    image.parsed.warnings.map { warning in
      // Previously saved drafts may still contain the old pending-amount prompt.
      warning.contains("京东页面只展示部分持仓")
        ? "京东页面只展示部分持仓，请核对是否完整。" : warning
    }.filter { !$0.hasPrefix("核对图片中的账户") && !$0.contains("买入中") }
  }
}

private struct ImportReviewRow: View {
  @Binding var row: ReviewRow
  let categories: [String]
  let pension: Bool
  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Toggle("录入此项", isOn: $row.enabled).font(.callout)
        .accessibilityLabel("录入 " + row.name).padding(.horizontal, 16).padding(.top, 12)
      ReviewRowView(row: $row, categories: categories, pension: pension)
    }.background(.background, in: RoundedRectangle(cornerRadius: 10))
      .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(row.validationMessage == nil ? Color.primary.opacity(0.07) : Color.orange.opacity(0.4)))
  }
}
