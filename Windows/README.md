# OneLedger Windows

参照当前 Mac 端建立的原生 WPF 应用：C# / .NET 10，SQLite，Windows 本地 OCR。

## 运行

使用 `artifacts/OneLedger-1.3.0-win-x64.zip` 或 `win-arm64.zip`，解压整个目录后双击 `OneLedger.exe`。发布包自带运行时，最低 Windows 10 2004 / Windows 11。可运行包内的 `安装到当前用户.cmd` 创建开始菜单快捷方式，无需管理员权限。

**系统 OCR 需要 MSIX 安装版。** ZIP 便携版支持原图核对、手工填写和全部记账功能；[微软明确要求 OCR 桌面应用具备包身份](https://learn.microsoft.com/uwp/api/windows.media.ocr)。MSIX 安装版还需要 Windows 安装相应的中文 OCR 语言组件。

## 全屏和窗口

在主窗口按 **F11** 或点右上角的全屏图标，账本铺满当前显示器。按 **Esc** 或再次按 **F11** 退出，恢复到之前的大小和位置。最大化时进入全屏，退出后仍是最大化。下拉列表和独立对话框会优先处理自己的键盘操作。

启动时会按当前屏幕的工作区和缩放比例调整过大的窗口，为标题栏和任务栏留出空间。全屏与窗口模式使用同一个账本视图。

## 开发与验证

安装 [.NET 10 SDK](https://dotnet.microsoft.com/download/dotnet/10.0)，可用 Visual Studio 打开 `OneLedger.sln`。在 Windows 双击 `启动Windows版.cmd` 或运行：

```powershell
./scripts/build.ps1 -Action Run
./scripts/build.ps1 -Action Test
./scripts/build.ps1 -Action Smoke
./scripts/build.ps1 -Action Package -Runtime win-x64
./scripts/build.ps1 -Action Package -Runtime win-arm64
```

Mac / Linux 可以运行核心测试以及交叉编译（`EnableWindowsTargeting` 已启用），WPF 和 OCR 需要 Windows 才能运行：

```sh
dotnet run --project Windows/OneLedger.Core.Tests
dotnet build Windows/OneLedger.Windows -c Release
dotnet publish Windows/OneLedger.Windows -c Release -r win-x64 --self-contained true -o Windows/artifacts/OneLedger-1.3.0-win-x64
```

`OneLedger.Core.Tests` 是可直接运行的回归测试程序，失败返回非零状态。测试数据全部为合成数据。`Compatibility/main.swift` 与 Mac `LedgerCore` 源码一起编译可重新生成 `.oneledger` 和金额预期，测试比较两端完整分期计划、已产生利息、累计收付、未结期次、余额及月度收益；还可以让 Swift 验证 Windows 再导出的备份：

```sh
xcrun swiftc -module-cache-path /tmp/oneledger-swift-cache Sources/LedgerCore/*.swift Windows/Compatibility/main.swift -o /tmp/oneledger-compatibility -lsqlite3
/tmp/oneledger-compatibility Windows/OneLedger.Core.Tests/Fixtures
dotnet run --project Windows/OneLedger.Core.Tests -- /tmp/windows-roundtrip.oneledger
/tmp/oneledger-compatibility --verify /tmp/windows-roundtrip.oneledger
```

`.github/workflows/windows.yml` 在 Windows runner 运行核心测试、原生窗口冒烟和双架构打包。`scripts/WindowChecks.cs` 对解压后的程序发送窗口按键和系统命令，检查工作区、全屏内容尺寸、还原位置和最小化行为。工作流不会自动发布版本。

## MSIX 安装版与 OCR

在 Windows 安装 Windows 10/11 SDK 的打包工具后，可以生成 MSIX：

```powershell
./scripts/package-msix.ps1 -Runtime win-x64
# 使用当前用户证书存储中已安装的代码签名证书签名；Publisher 必须匹配证书 Subject。
./scripts/package-msix.ps1 -Runtime win-x64 -Publisher 'CN=YourPublisher' -CertificateThumbprint 'YOUR_CERTIFICATE_THUMBPRINT'
```

不传证书时只生成未签名 MSIX，不能直接安装。安装需使用目标 Windows 信任的签名证书；脚本不会创建证书、修改系统信任或开启开发者模式。签名并安装后，Windows OCR 才具有支持的包身份。本项目在 Release 里提供 ZIP 版。

## 1.2.0 余额核对

- 个人和家庭总览提供待核对清单、跨账户搜索和净资产变动明细。个人账本可从清单补登记。
- 以账本和资产类型分别判断是否沿用整组估值。未估值的流水及上月有余额、本月漏项的账户会提示核对。投资收益与编辑只用实际记录。
- 批量登记现金可以补入上次非零账户。核对后再填金额。支持借贷归档、恢复、前段只收息后分期。已登记的借出本金在起息前也计入。
- Windows 工作流实际解压 ZIP，在 x64 和 ARM64 原生运行，使用空账本和合成数据检查 26 个页面状态。已归档合同不计入历史月份的汇总。
- 使用 `/tmp/oneledger-compatibility --refresh Windows/OneLedger.Core.Tests/Fixtures` 可以从同一份合成备份重新生成 Mac 预期值。

## 1.1.0

- 借入与借出的有日期期次到期后默认已还 / 已收，实际收付款优先；随借随还本金保持未结状态。
- 个人借入支持一次性约定总利息；借出支持固定月息、部分还本和最后一期按天折算。
- 往来余额展示借出已产生未收利息，详情展示累计本金、利息与总收付；计划使用同一份计算快照。
- 信用卡未分期余额单独按月登记，可填写出账日和还款日，与分期本金共同汇总负债。
- 基金按基金、投资方向或账户汇总，可按金额、本金、收益排序；同一基金跨平台合计后应用 2,000 元小额筛选，未知收益保持未知。
- 现金支持整表登记、同批校验和事务保存；用户备注在截图合并、删除和养老金更新时保留。

## 已实现

- 侧栏工作区、全局月份、独立账本与家庭总览、12 个月净资产趋势。
- 基金与其他资产登记、编辑、查找、分类、历史、按月删除及资金流水。
- 基金多图 OCR、原图核对、手工修正、剪贴板粘贴、草稿、差异确认、来源去重、不同来源累计、月度图片备注和多选删除。
- 养老金总额、现金、产品明细、可选收益、缴存与领取。
- 借入借出、四种固定还款方式、随借随还、信用卡分期、合同编辑、实收付编辑与删除、未收标记、延期、附件和未来计划。
- 月度投资收益及资料完整性检查；人民币整数分与 decimal 利率计算。
- SQLite 事务保存、单写入进程、完整备份恢复、SHA-256 原图校验、恢复前安全备份。

## 与 Mac 的范围差异

Windows 目前使用本地关键词和手工分类，不调用在线基金目录；养老金截图没有专用自动解析，需要填写产品明细。Windows 没有调度系统收款通知，Mac 的提醒时间和分类设置会在备份中保留。Windows 原生 UI 和中文 OCR 尚需实机验收，不能以 Mac 上的交叉编译代替运行验证。

WPF 及 OCR 的平台接口依据：[Microsoft WPF 文档](https://learn.microsoft.com/dotnet/desktop/wpf/)、[Windows OcrEngine](https://learn.microsoft.com/uwp/api/windows.media.ocr.ocrengine)。OCR 只在本机处理图片，需要 MSIX 包身份和对应的识别语言；无法识别时仍可手工核对。

## 数据与验收

默认 `%LOCALAPPDATA%\OneLedger`，测试可以设置 `ONELEDGER_DATA_DIR`。数据库与原图结构和 Mac 一致，分类偏好在 Windows 的 SQLite 设置表保存，导出时转换回相同备份格式。导入草稿仅在本机保存，不包含在完整备份里。

在 Windows 上执行 `-Action Smoke` 会使用独立的临时数据目录打开全部页面并输出页面截图。发布前还需人工验证：中文 OCR 语言安装、真实基金截图识别与人工修正、剪贴板、文件对话框、窗口缩放、附件预览和跨平台恢复。程序包尚未代码签名。
