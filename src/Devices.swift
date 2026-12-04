import Foundation

// MARK: - 能力描述
//
// 华为各型号虽然共用同一套 SPP 协议，但支持的命令集合差别很大：
// SE 系列没有降噪，FreeBuds 3 没有 EQ，FreeBuds Studio / FreeLace 这类
// 颈挂头戴只上报整体电量（没有左右耳 + 仓三段）。这里把差异抽成能力位，
// 界面按能力位决定显示什么，避免在 UI 里堆机型判断。
//
// 机型与能力的对应关系参考 OpenFreebuds 的各机型驱动配置。

struct DeviceCapabilities: Codable, Equatable {
    /// 支持降噪 / 透传
    var anc = true
    /// 降噪有档位（均衡 / 轻度 / 深度），否则只有开与关
    var ancLevels = true
    /// 降噪多一个「动态」档
    var ancDynamic = true
    /// 透传有「语音增强」档
    var voiceBoost = true
    /// 上报入耳佩戴状态
    var inEar = true
    /// 支持 EQ 预设
    var eq = true
    /// EQ 预设备选集（设备没上报时的兜底）
    var eqPresets: [Int] = [2, 3, 5, 9]
    /// 支持双设备连接
    var dualConnect = true
    /// 支持切换语音语言
    var voiceLanguage = true
    /// 支持摘下暂停
    var autoPause = true
    /// 支持滑动调节音量
    var swipe = true
    /// 支持长按手势
    var longTap = true
    /// 长按手势左右耳分开存储（否则只能整体设置）
    var longTapSplit = true
    /// 长按循环的档位选择
    var ancCycle = true
    /// 音质偏好（连接稳定 / 音质优先）
    var soundQuality = true
    /// 上报左 / 右 / 仓三段电量；false 表示只有整体电量
    var twsBattery = true
    /// 有充电盒电量
    var caseBattery = true

    /// 全功能（FreeBuds Pro 2 / 3 / 4 / 5 这类旗舰）
    static let full = DeviceCapabilities()

    /// 没有降噪的入门款
    static let noANC = DeviceCapabilities(
        anc: false, ancLevels: false, ancDynamic: false, voiceBoost: false,
        ancCycle: false, soundQuality: false
    )

    func with(_ transform: (inout DeviceCapabilities) -> Void) -> DeviceCapabilities {
        var copy = self
        transform(&copy)
        return copy
    }
}

// MARK: - 机型

struct DeviceProfile: Equatable {
    /// 内部标识，会写进状态里
    let id: String
    /// 界面上显示的名字
    let displayName: String
    /// 蓝牙设备名（精确匹配）
    let names: [String]
    let caps: DeviceCapabilities

    /// 名称里出现这些片段时也认为是耳机（用于未收录的新型号）
    static let keywords = ["FreeBuds", "FreeLace", "FreeClip", "Earbuds", "荣耀"]
}

enum DeviceCatalog {
    static let genericID = "generic"

    /// 未收录的机型：先按全功能显示，握手后用实际应答裁剪。
    static let generic = DeviceProfile(
        id: genericID,
        displayName: "华为耳机",
        names: [],
        caps: .full
    )

    static let all: [DeviceProfile] = [
        // ---- Pro 系列 ----
        DeviceProfile(id: "pro-2", displayName: "FreeBuds Pro 2", names: ["HUAWEI FreeBuds Pro 2"], caps: .full),
        DeviceProfile(id: "pro-3", displayName: "FreeBuds Pro 3", names: ["HUAWEI FreeBuds Pro 3"], caps: .full),
        DeviceProfile(id: "pro-4", displayName: "FreeBuds Pro 4", names: ["HUAWEI FreeBuds Pro 4"], caps: .full),
        DeviceProfile(id: "pro-5", displayName: "FreeBuds Pro 5", names: ["HUAWEI FreeBuds Pro 5"], caps: .full),
        DeviceProfile(id: "pro-1", displayName: "FreeBuds Pro",
                      names: ["HUAWEI FreeBuds Pro"],
                      caps: .full.with {
                          // 一代没有 EQ，也没有摘下暂停的设置项
                          $0.eq = false
                          $0.eqPresets = []
                          $0.autoPause = false
                      }),

        // ---- 数字系列 ----
        DeviceProfile(id: "buds-3", displayName: "FreeBuds 3",
                      names: ["HUAWEI FreeBuds 3", "FreeBuds 3"],
                      caps: .full.with {
                          // 只实现了双击与语音语言；没有可读写的降噪命令
                          $0.anc = false
                          $0.ancLevels = false
                          $0.ancDynamic = false
                          $0.voiceBoost = false
                          $0.ancCycle = false
                          $0.eq = false
                          $0.eqPresets = []
                          $0.dualConnect = false
                          $0.autoPause = false
                          $0.swipe = false
                          $0.longTap = false
                          $0.longTapSplit = false
                          $0.soundQuality = false
                      }),

        // ---- i 系列 ----
        DeviceProfile(id: "buds-4i", displayName: "FreeBuds 4i",
                      names: ["HUAWEI FreeBuds 4i", "HONOR Earbuds 2",
                              "HONOR Earbuds 2 SE", "HONOR Earbuds 2 Lite"],
                      caps: .full.with {
                          // 降噪只有开与关，没有档位与动态；没有 EQ、滑动、双连
                          $0.ancLevels = false
                          $0.ancDynamic = false
                          $0.voiceBoost = false
                          $0.ancCycle = false
                          $0.eq = false
                          $0.eqPresets = []
                          $0.dualConnect = false
                          $0.swipe = false
                          $0.soundQuality = false
                      }),
        DeviceProfile(id: "buds-5i", displayName: "FreeBuds 5i",
                      names: ["HUAWEI FreeBuds 5i"], caps: .full),
        DeviceProfile(id: "buds-6i", displayName: "FreeBuds 6i",
                      names: ["HUAWEI FreeBuds 6i"], caps: .full),

        // ---- SE 系列（无降噪）----
        DeviceProfile(id: "se-1", displayName: "FreeBuds SE",
                      names: ["HUAWEI FreeBuds SE"],
                      caps: .noANC.with {
                          // 只有电量和双击，连佩戴检测都没有
                          $0.inEar = false
                          $0.autoPause = false
                          $0.eq = false
                          $0.eqPresets = []
                          $0.dualConnect = false
                          $0.voiceLanguage = false
                          $0.swipe = false
                          $0.longTap = false
                          $0.longTapSplit = false
                      }),
        DeviceProfile(id: "se-2", displayName: "FreeBuds SE 2",
                      names: ["HUAWEI FreeBuds SE 2"],
                      caps: .noANC.with {
                          $0.inEar = false
                          $0.autoPause = false
                          $0.dualConnect = false
                          $0.voiceLanguage = false
                          $0.swipe = false
                          $0.longTapSplit = false
                          $0.eqPresets = [1, 2, 3, 9]
                      }),
        DeviceProfile(id: "se-4", displayName: "FreeBuds SE 4 ANC",
                      names: ["HUAWEI FreeBuds SE 4 ANC"],
                      caps: .full.with {
                          $0.inEar = false
                          $0.autoPause = false
                          $0.dualConnect = false
                          $0.voiceLanguage = false
                          $0.swipe = false
                          $0.soundQuality = false
                      }),

        // ---- 其它形态 ----
        DeviceProfile(id: "freeclip-1", displayName: "FreeClip",
                      names: ["HUAWEI FreeClip"], caps: .full),
        DeviceProfile(id: "freeclip-2", displayName: "FreeClip 2",
                      names: ["HUAWEI FreeClip 2"],
                      caps: .full.with {
                          $0.anc = false
                          $0.ancLevels = false
                          $0.ancDynamic = false
                          $0.voiceBoost = false
                          $0.ancCycle = false
                      }),
        DeviceProfile(id: "studio", displayName: "FreeBuds Studio",
                      names: ["HUAWEI FreeBuds Studio"],
                      caps: .full.with {
                          // 头戴：整体电量，没有左右耳、没有佩戴检测
                          $0.twsBattery = false
                          $0.caseBattery = false
                          $0.inEar = false
                          $0.swipe = false
                          $0.longTap = false
                          $0.longTapSplit = false
                          $0.ancCycle = false
                          $0.dualConnect = false
                          $0.voiceLanguage = false
                          $0.soundQuality = false
                          $0.eqPresets = [1, 2, 3]
                      }),
        DeviceProfile(id: "lace-pro", displayName: "FreeLace Pro",
                      names: ["HUAWEI FreeLace Pro"],
                      caps: .full.with {
                          // 颈挂：整体电量、无佩戴检测、长按不分左右
                          $0.twsBattery = false
                          $0.caseBattery = false
                          $0.inEar = false
                          $0.autoPause = false
                          $0.swipe = false
                          $0.longTapSplit = false
                          $0.ancCycle = false
                          $0.ancDynamic = false
                          $0.voiceBoost = false
                          $0.eq = false
                          $0.eqPresets = []
                          $0.dualConnect = false
                          $0.soundQuality = false
                      }),
        DeviceProfile(id: "lace-pro-2", displayName: "FreeLace Pro 2",
                      names: ["HUAWEI FreeLace Pro 2"],
                      caps: .full.with {
                          $0.twsBattery = false
                          $0.caseBattery = false
                          $0.inEar = false
                          $0.autoPause = false
                          $0.swipe = false
                          $0.ancCycle = false
                      }),
        DeviceProfile(id: "honor-s2", displayName: "荣耀 Earbuds S2",
                      names: ["HONOR Earbuds S2", "荣耀Earbuds S2"],
                      caps: .full.with {
                          $0.ancDynamic = false
                          $0.voiceBoost = false
                          $0.ancCycle = false
                          $0.eq = false
                          $0.eqPresets = []
                          $0.dualConnect = false
                          $0.swipe = false
                          $0.longTap = false
                          $0.longTapSplit = false
                          $0.autoPause = false
                          $0.soundQuality = false
                      }),
    ]

    /// 按蓝牙名称精确匹配机型。
    static func match(name: String) -> DeviceProfile? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return all.first { $0.names.contains(trimmed) }
    }

    /// 判断一个蓝牙设备名是否可能是华为耳机。
    /// 用于过滤已配对设备列表，也用于未收录型号的兜底识别。
    static func looksLikeEarbuds(_ name: String) -> Bool {
        if match(name: name) != nil { return true }
        let lowered = name.lowercased()
        return DeviceProfile.keywords.contains { lowered.contains($0.lowercased()) }
    }
}
