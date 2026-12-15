import AppKit
import SwiftUI

struct SettingsView: View {
  let store: LedgerStore
  @State private var page = "外观"
  var body: some View {
    HStack(spacing: 0) {
      VStack(alignment: .leading, spacing: 8) {
        Text("偏好设置").font(.title3.weight(.semibold)).padding(.horizontal, 12).padding(.bottom, 22)
        navigation("外观", "paintpalette")
        navigation("基金分类", "square.stack.3d.up")
        navigation("备份与导入导出", "externaldrive")
        navigation("关于", "info.circle")
        Spacer()
      }.padding(18).frame(width: 206).background(Color.primary.opacity(0.025))
      Divider()
      VStack(alignment: .leading, spacing: 22) {
        Text(page).font(.title2.weight(.semibold)).frame(height: 32, alignment: .leading)
        ScrollView {
          VStack(alignment: .leading, spacing: 20) {
            switch page {
            case "基金分类": ClassificationSettings(store: store)
            case "备份与导入导出": BackupSettingsView(store: store)
            case "关于": AboutSettingsView()
            default: AppearanceSettingsView()
            }
          }.frame(maxWidth: .infinity, alignment: .leading).padding(2)
        }.id(page)
      }.padding(26).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }.frame(width: 820, height: 650).background(Palette.canvas)
  }
  private func navigation(_ title: String, _ icon: String) -> some View {
    Button { page = title } label: {
      HStack(spacing: 10) { Image(systemName: icon).frame(width: 18); Text(title); Spacer(minLength: 0) }
        .font(.system(size: 13, weight: page == title ? .semibold : .regular))
        .padding(.horizontal, 12).frame(height: 40)
        .background(page == title ? Palette.accent.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 9))
        .foregroundStyle(page == title ? Palette.accent : .primary).contentShape(Rectangle())
    }.buttonStyle(.plain).accessibilityAddTraits(page == title ? .isSelected : [])
  }
}

private struct AppearanceSettingsView: View {
  @Bindable private var appearance = AppAppearance.shared
  var body: some View {
    Panel("显示模式") {
      LedgerSegments(title: "显示模式", selection: $appearance.mode,
        options: [("system", "跟随系统"), ("light", "浅色"), ("dark", "深色")])
    }
    Panel("主题色") {
      HStack(spacing: 10) {
        ForEach(LedgerTheme.allCases) { theme in
          Button { appearance.theme = theme } label: {
            VStack(spacing: 12) {
              Circle().fill(theme.solidColor).frame(width: 34, height: 34)
                .overlay { if appearance.theme == theme { Image(systemName: "checkmark").font(.system(size: 14, weight: .bold)).foregroundStyle(.white) } }
              Text(theme.name).font(.system(size: 12, weight: appearance.theme == theme ? .semibold : .regular))
            }.frame(maxWidth: .infinity).padding(.vertical, 14)
              .background(appearance.theme == theme ? theme.color.opacity(0.09) : .clear, in: RoundedRectangle(cornerRadius: 12))
              .overlay(RoundedRectangle(cornerRadius: 12).stroke(appearance.theme == theme ? theme.color.opacity(0.6) : Color.primary.opacity(0.08)))
              .contentShape(Rectangle())
          }.buttonStyle(.plain).accessibilityLabel("主题色：" + theme.name)
            .accessibilityAddTraits(appearance.theme == theme ? .isSelected : [])
        }
      }
    }
    Panel("效果预览") {
      HStack {
        VStack(alignment: .leading, spacing: 8) {
          Text("净资产").font(LedgerTypography.name)
          Text("¥128,600.00").font(.system(size: 24, weight: .semibold)).monospacedDigit()
        }
        Spacer()
        Image(systemName: "chart.line.uptrend.xyaxis").font(.title).opacity(0.7)
      }.padding(20).foregroundStyle(.white).background { BalanceBackdrop() }
    }
  }
}

private struct AboutSettingsView: View {
  private var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "开发版" }
  private var build: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—" }
  var body: some View {
    Panel("OneLedger") {
      HStack(spacing: 18) {
        Image(nsImage: NSApplication.shared.applicationIconImage).resizable().frame(width: 64, height: 64)
        VStack(alignment: .leading, spacing: 9) {
          Text("个人与家庭资产记录").font(.system(size: 15, weight: .medium))
          Text("版本 \(version)（构建 \(build)）").foregroundStyle(.secondary).textSelection(.enabled)
        }
      }.padding(.vertical, 8)
      Divider()
      Label("持仓截图在本机识别", systemImage: "text.viewfinder")
      Label("账本与原图保存在本机", systemImage: "externaldrive")
    }
  }
}
