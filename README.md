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

## 下载

不想自己编译的话，可以直接下载 [Releases](https://github.com/miaohongnan/FreeBuds-Mac/releases) 里的 `FreeBuds-Mac-v1.0.2.zip`，解压后把 `FreeBuds.app` 拖进「应用程序」即可。

## 系统要求

- **macOS 12 Monterey 或更新**，Intel Mac 与 Apple Silicon 都支持（macOS 12.7.6 / Intel Xeon 实测）
- 支持 SPP 私有协议的华为蓝牙耳机（FreeBuds Pro 2 实测；其它型号未验证）
- 首次运行需要在系统弹窗里允许使用蓝牙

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

### 跨系统版本的兼容做法

源码只依赖 macOS 12 就已经提供的 API，之后版本才有的东西统一收在 [`src/Compat.swift`](src/Compat.swift)：

- `onChange`：macOS 14 把闭包签名改成了 `(oldValue, newValue)`，用 `onValueChange(of:)` 包一层，按运行期版本分流
- `LabeledContent` / `formStyle(.grouped)`（macOS 13+）：设置页改用自己画的 `SettingsCard` + `InfoRow`，一套布局在 12 / 13 / 14 上外观一致，也不再需要版本判断
- `containerBackground`（macOS 14+，连 macOS 13 SDK 里都没有）：Widget 里用 `#if compiler(>=5.9)` + `if #available` 双层兜底，旧 SDK 编译时退回普通 `ZStack` 背景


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

- **系统 WidgetKit 小组件默认不打包**：手写的 `.appex` 在 macOS 14+ 的 ExtensionKit bootstrap 阶段需要正常签名，否则会崩溃（`EXC_BREAKPOINT`）；ad-hoc 签名下扩展也不一定被 `pluginkit` 注册。代码已经改好在 macOS 12 / 13 / 14 都能编译（`ENABLE_WIDGET=1` 可打包试），但没有真机签名环境时不建议启用，桌面悬浮面板是更稳的替代。
- 耳机同时连接手机和 Mac 时，SPP 控制通道可能被手机占用，此时读写会没有响应。
- 非华为官方工具，仅供个人使用。

## License

MIT
