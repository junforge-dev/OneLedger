<p align="center"><img src="docs/images/icon.png" width="94" alt="OneLedger 应用图标"></p>
<h1 align="center">OneLedger</h1>
<p align="center">一本放在自己电脑里的家庭资产账本。按月看净资产，分账本管理投资和借贷。</p>
<p align="center">
  <a href="https://junforge-dev.github.io/OneLedger/"><strong>项目主页 · 观看 26 秒短片</strong></a> ·
  <a href="https://github.com/junforge-dev/OneLedger/releases/latest"><strong>下载安装包</strong></a> ·
  <a href="guides/quickstart.txt">Mac 使用说明</a> ·
  <a href="Windows/README.md">Windows 说明</a> ·
  <a href="https://github.com/junforge-dev/OneLedger/issues">反馈问题</a>
</p>

![OneLedger 资产总览，显示本月余额、资产分布和十二个月的净资产变化](docs/images/overview.png)

*图中为 Mac 版实际界面。姓名、账户、产品和金额均为虚构示例。Windows 版使用原生 WPF 界面。*

## 下载与安装

> **升级前**　请在设置中导出完整的 `.oneledger` 备份。从 Windows 1.2.0 升级到 1.3.0 时，记账与汇总规则保持不变。若从更早版本升级，请留意 [1.2.0 的余额沿用和借贷归档调整](https://github.com/junforge-dev/OneLedger/releases/tag/v1.2.0)。

| 设备 | 安装包 | 安装方法 |
| --- | --- | --- |
| Apple 芯片的 Mac，macOS 14 及以上 | [下载 Mac 1.2.0 DMG](https://github.com/junforge-dev/OneLedger/releases/download/v1.2.0/OneLedger-1.2.0-macOS-arm64.dmg) | 打开映像，把 OneLedger 拖入“应用程序”。 |
| 常见 Intel 或 AMD 电脑，Windows 10 2004 及以上或 Windows 11 | [下载 1.3.0 x64 ZIP](https://github.com/junforge-dev/OneLedger/releases/download/v1.3.0/OneLedger-1.3.0-win-x64.zip) | 完整解压，运行 `OneLedger.exe`。 |
| ARM 处理器的 Windows 电脑 | [下载 1.3.0 ARM64 ZIP](https://github.com/junforge-dev/OneLedger/releases/download/v1.3.0/OneLedger-1.3.0-win-arm64.zip) | 完整解压，运行 `OneLedger.exe`。 |

**Windows 全屏**　主窗口按 **F11** 或点月份右侧的全屏图标，按 **Esc** 或再次按 **F11** 返回。退出时还原之前的窗口大小、位置或最大化状态，保留当前账本、月份和页面。小屏上启动时会自动调整过大的窗口，让标题栏留在工作区内。

Windows 包自带 .NET 运行时。按 <kbd>F11</kbd> 或点月份右侧的图标进入全屏，按 <kbd>Esc</kbd> 或 <kbd>F11</kbd> 退出。需要开始菜单快捷方式时，在解压后的目录中运行 `安装到当前用户.cmd`。ZIP 版可手工登记、核对和保存原图，系统 OCR 需要具有包身份的安装版，详见 [Windows 平台说明](Windows/README.md#msix-安装版与-ocr)。

Mac 包使用临时签名，未经 Apple 公证。Windows 版未做发布者签名。系统可能提示无法验证开发者。请从本仓库的 [Releases](https://github.com/junforge-dev/OneLedger/releases) 下载，核对 [SHA-256 校验值](https://github.com/junforge-dev/OneLedger/releases/download/v1.3.0/SHA256SUMS.txt) 后再安装。已有账本时，先导出一份完整备份。

<details>
<summary>如何核对下载文件</summary>

在下载目录打开终端，执行与你的文件对应的命令，把输出与 `SHA256SUMS.txt` 中同名文件的值逐字比较。不一致时请勿打开。

macOS

```sh
shasum -a 256 OneLedger-1.2.0-macOS-arm64.dmg
```

Windows PowerShell

```powershell
Get-FileHash .\OneLedger-1.3.0-win-*.zip -Algorithm SHA256 | Format-List
```
</details>

## 第一次记账

1. **先选账本和月份。** 可以给家人分别建账。切到「家庭总览」即可查看汇总，原始记录仍由各自的账本管理。
2. **按类登记余额。** 从现金和存款开始，再补充基金、养老金、黄金与负债。基金可以按账户或投资方向分组。
3. **记录借贷。** 分开登记借入与借出，查看还款计划，按实际发生日期记录收付。
4. **月底核对。** 在个人或家庭总览点「待核对」或「余额核对」。核对遗漏和沿用的余额，再查看净资产变化，完成后导出备份。

## 月底如何核对余额

上个月有三只基金，这个月只填了一只，其他两只去哪了？每本账按类别汇总。**某类资产本月一笔都没填时，沿用上次登记的整组余额。一旦填写了其中一笔，这一类就只计算本月记录。** 未分期信用卡等负债余额不沿用。清仓时请明确登记零余额。

1. **查缺项。** 在「待核对」里按名称、账户或代码搜索。「未计入」提示上次有余额、本月没计入的项目，「沿用」提示总览仍在使用旧估值。有流水却没有当月估值的项目也会列出。家庭总览可追溯到账本。
2. **补余额。** 在个人账本点「补登记」。现金余额可用「补入上次账户」添加缺少的账户名，已输入的内容保持不变。余额和备注留空，金额没变的行可逐项确认填入。
3. **看原因。** 切到「变动明细」，分项比较上月末和本月。负债减少会增加净资产。首次登记没有上月基准时不推算变化。要查看投资收益，请到月度分析。

| Mac · 余额核对 | Mac · 变动明细 |
| --- | --- |
| [![对照上月末余额和总览计入的金额](docs/images/review.png)](docs/images/review.png) | [![查看资产和负债变动对净资产的影响](docs/images/changes.png)](docs/images/changes.png) |

<details>
<summary>查看 Windows 版家庭余额核对</summary>

[![Windows 版按家庭成员核对上月末余额和本月计入额](docs/images/review-windows.png)](docs/images/review-windows.png)

</details>

**借贷记录**　归档会保留明细，并从各月汇总和计划中排除该笔借贷。恢复后重新计入。Windows 版新增前段只收息、后段分期的还款计划，并将已登记的借出本金和起息日分开处理。

## 更多界面

| 逐笔核对基金持仓 | 查看月度变化 |
| --- | --- |
| [![按基金查看持仓市值、本金与收益](docs/images/funds.png)](docs/images/funds.png) | [![对照月末本金、市值和持仓收益](docs/images/monthly.png)](docs/images/monthly.png) |
| **查看借出计划和回款记录** | **汇总多个账本** |
| [![借出记录、应收和未来计划](docs/images/loans.png)](docs/images/loans.png) | [![按账本列出净资产的家庭总览](docs/images/family.png)](docs/images/family.png) |

## 数据和备份

- **本机存储**　Mac 默认保存在 `~/Library/Application Support/OneLedger`，Windows 默认保存在 `%LOCALAPPDATA%\OneLedger`。安装包不含个人账本。
- **完整迁移**　在设置中导出 `.oneledger` 文件，复制到另一台电脑再恢复。完整恢复会替换目标账本，先备份目标数据。两台电脑之间不会自动合并账本。Excel 用于表格交换，不能代替完整备份。
- **原图与隐私**　完整备份包含账本与原图，请妥善保存。Mac 可选择 iCloud 云盘备份。开启在线基金目录时，Mac 下载公开目录并在本机匹配。截图识别结果请逐项核对后再入账。
- **反馈问题**　请写明平台、版本和复现步骤。公开 Issue 里请使用虚构数字和脱敏截图，不要上传真实账本或备份。

更多细节见 [Mac 操作说明](guides/quickstart.txt)、[投资核算规则](guides/investment-accounting.md) 和 [Windows 功能范围](Windows/README.md)。

## 从源码构建

Mac 版采用 SwiftUI、Swift 和 SQLite。使用带 Swift 6 的 Xcode 或命令行工具，目标系统为 macOS 14 及以上。

```sh
git clone https://github.com/junforge-dev/OneLedger.git
cd OneLedger
swift test
./script/package.sh release
```

构建结果为 `dist/OneLedger.app`。在 Apple 芯片的 Mac 上执行 `./script/create_dmg.sh` 可生成磁盘映像和校验文件。调试时可用 `ONELEDGER_DATA_DIR` 指向独立的空目录，将测试账本与日常数据分开。

Windows 版使用 .NET 10 和 WPF。在安装了 .NET 10 SDK 的 Windows 电脑上，从仓库根目录运行 PowerShell。

```powershell
./Windows/scripts/build.ps1 -Action Test
./Windows/scripts/build.ps1 -Action Run
./Windows/scripts/build.ps1 -Action Package -Runtime win-x64
```

`Sources/LedgerCore` 包含核算、存储和备份逻辑，`Sources/OneLedger` 为 Mac 应用，`Windows` 为 Windows 工程。两端的兼容性测试使用合成账本。可查看 [Windows x64 和 ARM64 的打包与运行检查](https://github.com/junforge-dev/OneLedger/actions/runs/49959543053)。网页源码位于 `docs`，可直接用静态服务器预览。

