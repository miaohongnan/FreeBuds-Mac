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

不想自己编译的话，可以直接下载 [Releases](https://github.com/miaohongnan/FreeBuds-Mac/releases) 里的 `FreeBuds-Mac-v1.0.0.zip`，解压后把 `FreeBuds.app` 拖进「应用程序」即可。

## 系统要求

- macOS 14 或更新（在 macOS 27.0.1 上实测）
- 支持 SPP 私有协议的华为蓝牙耳机（FreeBuds Pro 2 实测；其它型号未验证）
- 首次运行需要在系统弹窗里允许使用蓝牙

## 构建

只需要 Command Line Tools，不需要完整 Xcode：

```bash
./build.sh
```

产物在 `build/FreeBuds.app`，可直接双击运行，或拷到 `/Applications` 使用。首次启动会请求蓝牙权限。

> RFCOMM 通道只有在真正的 `.app` bundle 内运行才可用，直接跑编译出的可执行文件无法连接耳机。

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

- **系统 WidgetKit 小组件暂缺**：没有 Xcode / 开发者证书时，手写的 `.appex` 在 macOS 27 的 ExtensionKit bootstrap 阶段会崩溃（`EXC_BREAKPOINT`），所以用桌面悬浮面板代替。有真机签名环境时可以补上。
- 耳机同时连接手机和 Mac 时，SPP 控制通道可能被手机占用，此时读写会没有响应。
- 非华为官方工具，仅供个人使用。

## License

MIT
