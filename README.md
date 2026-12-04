# FreeBuds Mac

在 macOS 菜单栏和桌面上显示华为 FreeBuds 耳机的状态，并直接控制降噪模式。

![桌面悬浮面板](docs/panel.png)
![菜单栏弹窗](docs/popover.png)

## 功能

- **状态**：左 / 右 / 充电盒电量、充电状态、入耳佩戴、连接状态，2 秒刷新
- **降噪**：关闭 / 降噪 / 透传三档；降噪支持均衡 / 轻度 / 深度 / 动态自适应四档；透传支持语音增强 / 普通两档
- **其它设置**：EQ 预设、长按手势、滑动、摘下暂停、双设备连接、语音语言、音质偏好
- **设备信息**：型号、固件、硬件版本、序列号
- **低电量提醒**：≤ 20% 系统通知（回到 25% 以上或开始充电复位）
- **开机自启**：默认开启，可在设置里关闭
- **两种界面**：菜单栏图标（电量百分比）+ 桌面悬浮玻璃面板，面板可置顶、可拖动
- **多机型**：自动识别已配对的耳机，按机型支持的功能显示界面；同时配对多副时可在设置里切换

## 下载

不想自己编译的话，可以直接下载 [Releases](https://github.com/miaohongnan/FreeBuds-Mac/releases) 里的 `FreeBuds-Mac-v1.1.1.zip`，解压后把 `FreeBuds.app` 拖进「应用程序」即可。

## 首次打开被系统拦截怎么办

**先看这一节**，否则一定会卡住。

双击后如果弹出下面这类提示，**不是软件坏了，也不是系统版本不够**：

> 「FreeBuds」需要更新。请联系开发者了解更多信息。
> 或：「FreeBuds」已损坏，无法打开。你应该将它移到废纸篓。

原因是这个包用 **ad-hoc 签名**（没有 Apple 开发者证书，也就没法做公证 notarization），浏览器下载时又给它打上了 `com.apple.quarantine` 隔离标记，Gatekeeper 评估时不认这种签名，直接拒绝。

注意：这种弹窗通常**只有「好」一个按钮，没有「仍要打开」**，所以右键 → 打开是没有用的。正确的解法是去掉隔离标记，在「终端」里执行一次（把路径换成你实际放的位置）：

```bash
xattr -dr com.apple.quarantine /Applications/FreeBuds.app
```

之后正常双击即可，不需要每次执行。

判断签名是否完好（能对上就不存在文件损坏问题）：

```bash
codesign --verify --deep --strict /Applications/FreeBuds.app && echo "签名有效"
```

> 想彻底免掉这一步，只能买 Apple Developer ID（99 美元/年）做签名 + 公证后重新发布，与代码无关。

## 系统要求

- **macOS 12 Monterey 或更新**，Intel Mac 与 Apple Silicon 都支持（macOS 12.7.6 / Intel Xeon 实测）
- 耳机需要先在本机蓝牙里配对过（系统「蓝牙」设置里出现过即可）
- 首次运行需要在系统弹窗里允许使用蓝牙

## 支持机型

不需要手动填蓝牙地址：程序启动时会扫描已配对的华为耳机，自动选一台（优先当前已连接的），
并在设置页「设备」里列出全部候选，可随时切换。

| 机型 | 降噪 | 降噪档位 | 佩戴检测 | EQ | 双设备 | 电量 |
| --- | --- | --- | --- | --- | --- | --- |
| FreeBuds Pro 2 / 3 / 4 / 5 | ✅ | 四档 + 动态 | ✅ | ✅ | ✅ | 左 / 右 / 盒 |
| FreeBuds Pro | ✅ | 四档 + 动态 | ✅ | — | ✅ | 左 / 右 / 盒 |
| FreeBuds 5i / 6i | ✅ | 四档 + 动态 | ✅ | ✅ | ✅ | 左 / 右 / 盒 |
| FreeBuds 4i、荣耀 Earbuds 2 系列 | ✅ | 开 / 关 | ✅ | — | — | 左 / 右 / 盒 |
| FreeBuds 3 | — | — | ✅ | — | — | 左 / 右 / 盒 |
| FreeBuds SE | — | — | — | — | — | 左 / 右 / 盒 |
| FreeBuds SE 2 | — | — | — | ✅ | — | 左 / 右 / 盒 |
| FreeBuds SE 4 ANC | ✅ | 四档 + 动态 | — | ✅ | — | 左 / 右 / 盒 |
| FreeClip | ✅ | 四档 + 动态 | ✅ | ✅ | ✅ | 左 / 右 / 盒 |
| FreeClip 2 | — | — | ✅ | ✅ | ✅ | 左 / 右 / 盒 |
| FreeBuds Studio | ✅ | 四档 + 动态 | — | ✅ | — | 整体电量 |
| FreeLace Pro | ✅ | 三档 | — | — | — | 整体电量 |
| FreeLace Pro 2 | ✅ | 四档 + 动态 | — | ✅ | ✅ | 整体电量 |

**表里没有的型号也能直接用**：程序会在握手时把各项功能读一遍，哪个没应答就隐藏对应控件，
所以界面只会出现这台设备真正支持的东西（机型名会显示「未收录型号」）。

功能对应关系参考 [OpenFreebuds](https://github.com/melianmiko/OpenFreebuds) 的各机型驱动配置。
颈挂与头戴只上报一个整体电量，所以电量位置显示单个环而不是三个。

## 构建

只需要 Command Line Tools，不需要完整 Xcode：

```bash
./build.sh
```

产物在 `build/FreeBuds.app`，可直接双击运行，或拷到 `/Applications` 使用。首次启动会请求蓝牙权限。

构建脚本支持三个环境变量：

| 变量 | 默认值 | 说明 |
| --- | --- | --- |
| `MACOS_MIN` | `12.0` | 最低系统版本，写入 Info.plist 的 `LSMinimumSystemVersion` |
| `ARCHS` | 本机架构 | 默认只编当前机器；`ARCHS=universal` 同时编 arm64 + x86_64，出通用二进制 |
| `ENABLE_WIDGET` | `0` | 是否附带 WidgetKit 小组件扩展（见「已知限制」，默认关闭） |

```bash
ARCHS=universal ./build.sh                      # Intel + Apple Silicon 通用包
ENABLE_WIDGET=1 ARCHS=universal ./build.sh      # 连小组件一起打包
```

> RFCOMM 通道只有在真正的 `.app` bundle 内运行才可用，直接跑编译出的可执行文件无法连接耳机。

### 发布

`tools/gh_push.py` 通过 GitHub 的 Git Data API 提交文件，适合 `git push` 不通的网络环境（只需要能访问 `api.github.com` 和 `uploads.github.com`）。

```bash
GH_TOKEN=ghp_xxx GH_REPO=owner/FreeBuds-Mac \
  python3 tools/gh_push.py \
    --branch main \
    --message "feat: ..." \
    --release v1.1.1 \
    --asset build/FreeBuds-Mac-v1.1.1.zip \
    --target "$(cat notes.md)"
```

它会在目标分支 HEAD 之上追加一次提交（不覆盖历史），`--release` 会创建对应 tag 的 Release 并上传资产；同名资产会被替换。`build/` 与 `.DS_Store` 自动跳过。

### 跨系统版本的兼容做法

源码只依赖 macOS 12 就已经提供的 API，之后版本才有的东西统一收在 [`src/Compat.swift`](src/Compat.swift)：

- `onChange`：macOS 14 把闭包签名改成了 `(oldValue, newValue)`，用 `onValueChange(of:)` 包一层，按运行期版本分流
- `LabeledContent` / `formStyle(.grouped)`（macOS 13+）：设置页改用自己画的 `SettingsCard` + `InfoRow`，一套布局在 12 / 13 / 14 上外观一致，也不再需要版本判断
- `containerBackground`（macOS 14+，连 macOS 13 SDK 里都没有）：Widget 里用 `#if compiler(>=5.9)` + `if #available` 双层兜底，旧 SDK 编译时退回普通 `ZStack` 背景

### 多机型适配的做法

机型差异没有散落到界面代码里，都收敛到 [`src/Devices.swift`](src/Devices.swift) 的能力位：

```swift
struct DeviceCapabilities {
    var anc: Bool          // 有没有降噪
    var ancLevels: Bool    // 降噪有没有档位
    var ancDynamic: Bool   // 有没有「动态」档
    var inEar: Bool        // 上不上报佩戴状态
    var eq: Bool           // 有没有 EQ
    var twsBattery: Bool   // 三段电量还是整体电量
    // ...
}
```

`DeviceCatalog` 按蓝牙设备名把机型映射到能力集，界面只判断能力位，不判断机型名。
加新机型就是往机型表里加一条；完全不认识的型号落到 `generic`，握手后按实际应答裁剪：

```swift
caps.anc = answered.contains(Cmd.ancRead)      // 没应答 = 不支持
caps.eq  = answered.contains(Cmd.eqRead)
```

设备发现同样不依赖固定地址：`DeviceLocator.paired()` 过滤已配对设备里的华为耳机，
优先当前已连接的那台，用户选择会记进 `UserDefaults`。

## 协议

与耳机走 RFCOMM SPP（通道 1）：

```
5A | lenHi lenLo | 00 | cmdHi cmdLo | TLV 参数... | CRC16-XMODEM
```

- `len` = 命令 + 参数的总字节数（含 cmd 的 2 字节和前面的 00）
- TLV 为 tag / length / value，结果码用 tag `0x7F`
- 空闲 3 秒耳机断开通道，因此每 2 秒轮询一次电量保活
- 关键命令：电量 `0108`、电量变化通知 `0127`、设备信息 `0107`、ANC 读写 `2B2A` / `2B04`、入耳通知 `2B03`、EQ `2B4A` / `2B49`

细节见 [`src/Protocol.swift`](src/Protocol.swift)，协议来源参考 OpenFreebuds 与 mmk.pw 的 FreeBuds 逆向文档。

## 已知限制

- **机型表只有 FreeBuds Pro 2 做过真机验证**，其余型号是按 OpenFreebuds 的同类驱动配置推导的；未收录型号靠握手应答推断，可能出现个别功能误判（重启应用会重新探测一次）。
- **没有 Apple 开发者签名**：`build.sh` 用 ad-hoc 签名（`codesign -s -`），本地编译出的包能直接运行，但下载来的副本带隔离标记会被 Gatekeeper 拦下，需要按上面的[首次打开被系统拦截怎么办](#首次打开被系统拦截怎么办)处理一次。
- **系统 WidgetKit 小组件默认不打包**：手写的 `.appex` 在 macOS 14+ 的 ExtensionKit bootstrap 阶段需要正常签名，否则会崩溃（`EXC_BREAKPOINT`）；ad-hoc 签名下扩展也不一定被 `pluginkit` 注册。代码已经改好在 macOS 12 / 13 / 14 都能编译（`ENABLE_WIDGET=1` 可打包试），但没有真机签名环境时不建议启用，桌面悬浮面板是更稳的替代。
- 耳机同时连接手机和 Mac 时，SPP 控制通道可能被手机占用，此时读写会没有响应。
- 非华为官方工具，仅供个人使用。

## License

MIT
