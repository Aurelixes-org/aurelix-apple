import AurelixShared
import Foundation

enum I18nKey {
    // Common
    case languageSystem
    case languageToggleShort
    case refresh
    case refreshing
    case apply
    case copy
    case copied
    case clear
    case pause
    case resume
    case delete
    case revoke
    case cancel
    case unbindDevice
    case unbindCurrentDevice
    case unbindCurrentConfirmTitle
    case unbindCurrentConfirmMessage
    case closeAll
    case signOut
    case updateRequiredPrefix
    case recoveredProxyNotice

    // Navigation & Sidebar
    case navOverview
    case navProxies
    case navRules
    case navConnections
    case navLogs
    case navSettings
    case statusTunProtected
    case statusProxyActive
    case statusKernelReady
    case statusDisconnected

    // Login
    case loginWelcomeTitle
    case loginSubtitle
    case loginEmailLabel
    case loginEmailPlaceholder
    case loginPasswordLabel
    case loginSignIn
    case loginSigningIn
    case loginOrDivider
    case loginContinueGoogle
    case loginContinueGitHub
    case loginNoAccountPrompt
    case loginRegisterAction
    case loginFooterDevicePrefix
    case loginRestoringSession

    // Overview & Kernel Status
    case overviewNotConnected
    case overviewOnlineBadge
    case overviewIdleBadge
    case overviewConnect
    case overviewDisconnect
    case tunPromptTitle
    case tunPromptMessage
    case tunPromptInstallAndConnect
    case tunPromptUseSystemProxy
    case tunUpdatePromptTitle
    case tunUpdatePromptMessage
    case tunUpdatePromptAction
    case tunUpdatePromptUseSystemProxy
    case overviewSystemProxyLabel
    case overviewTunModeLabel
    case overviewTerminalProxyCopy
    case overviewTerminalProxyCopied
    case overviewDirectModeSubtitle
    case overviewNoNodeSelected
    case lifecycleStopped
    case lifecycleStarting
    case lifecycleRunningFormat
    case lifecycleReloading
    case lifecycleStopping
    case lifecycleFailedPrefix
    case execModePrivileged
    case execModeUser
    case proxyModeRule
    case proxyModeGlobal
    case proxyModeDirect

    // Account Card
    case accountSectionTitle
    case accountStatusActive
    case accountUserIdPrefix
    case accountBoundDevices
    case accountThisDevice
    case accountSubscriptionCredential
    case accountCredentialActive
    case accountCredentialNotIssued
    case accountNextRotation
    case accountLoading

    // Plan Card
    case planSectionTitle
    case planTabPlans
    case planTabTrafficPacks
    case planCountFormat
    case trafficPackTotalRemainingFormat
    case trafficPackItemTitleFormat
    case trafficPackPurchasedPrefix
    case trafficPackEmptyTitle
    case trafficPackEmptySubtitle
    case trafficPackBuyAction
    case planBuyAction
    case trafficPackAvailableBadge
    case trafficPackDepletedBadge
    case planEmptyTitle
    case planEmptySubtitle
    case planSyncedBadge
    case planTypeShared
    case planTypeDedicated
    case planSubTypeSubscription
    case planSubTypeOneTime
    case planStartPrefix
    case planExpiresPrefix
    case planSyncAndApply
    case planResyncConfig
    case planSyncing
    case planSyncDone
    case planUsedFormat
    case planRemainingFormat
    case planBaseTrafficLabel
    case planTotalUsedFormat
    case planTotalBreakdownFormat
    case planQuotaDepletedLabel
    case planDevicesLimitFormat
    case planDevicesUnlimitedFormat
    case planDevicesEmpty
    case planStateActive
    case planStatePreparing
    case planStateLimited
    case planStatePaused
    case planStateQuotaExhausted
    case planStateExpired
    case planStateCancelled
    case proxiesSwitchedFormat

    // Proxies
    case proxiesSearchPlaceholder
    case proxiesTestGroup
    case proxiesTesting
    case proxiesEmptyKernelTitle
    case proxiesEmptyKernelSubtitle
    case proxiesEmptyGroupsTitle
    case proxiesEmptyGroupsSubtitle
    case proxiesPing
    case proxiesTimeout
    case proxiesPinFavoriteHelp
    case proxiesUnpinFavoriteHelp
    case proxiesTestNodeHelp

    // Rules
    case rulesQuickAddTitle
    case rulesQuickAddSubtitle
    case rulesInputPlaceholder
    case rulesMatchAuto
    case rulesMatchDomainSuffix
    case rulesMatchDomain
    case rulesMatchKeyword
    case rulesMatchIPCIDR
    case rulesActionDirect
    case rulesActionProxy
    case rulesActionReject
    case rulesAddAction
    case rulesDetectedFormat
    case rulesSearchPlaceholder
    case rulesCountFormat
    case rulesEmptyTitle
    case rulesEmptySubtitle
    case rulesEmptySearchTitle
    case rulesEmptySearchSubtitle
    case rulesClearAllConfirmTitle
    case rulesClearAllConfirmMessage

    // Connections
    case connectionsDownloadLabel
    case connectionsUploadLabel
    case connectionsTotalDownFormat
    case connectionsTotalUpFormat
    case connectionsActiveCountFormat
    case connectionsSearchPlaceholder
    case connectionsEmptyKernelTitle
    case connectionsEmptyKernelSubtitle
    case connectionsEmptyActiveTitle
    case connectionsEmptyActiveSubtitle
    case connectionsEmptySearchTitle
    case connectionsEmptySearchSubtitle
    case connectionsCloseHelp
    case connectionsQuickRuleHelp
    case connectionsQuickRuleDomainFormat
    case connectionsQuickRuleIPFormat
    case connectionsQuickRuleAppliedFormat

    // Logs
    case logsFilterAll
    case logsFilterError
    case logsFilterWarning
    case logsFilterInfo
    case logsFilterDebug
    case logsFilterKernel
    case logsSearchPlaceholder
    case logsEmptyTitle
    case logsEmptySubtitle
    case logsEmptySearchTitle
    case logsEmptySearchSubtitle

    // Settings
    case settingsGeneralSection
    case settingsLanguageTitle
    case settingsLanguageSubtitle
    case settingsAppearanceTitle
    case settingsAppearanceSubtitle
    case appearanceDark
    case appearanceSystem
    case appearanceLight
    case settingsLaunchAtLoginTitle
    case settingsLaunchAtLoginSubtitle
    case settingsMixedPortTitle
    case settingsMixedPortSubtitle
    case settingsAllowLanTitle
    case settingsAllowLanSubtitle
    case settingsLogLevelTitle
    case settingsLogLevelSubtitle
    case settingsTunSection
    case settingsTunToggleTitle
    case settingsTunToggleSubtitle
    case settingsHelperDaemonFormat
    case settingsHelperDaemonSubtitle
    case settingsHelperInstall
    case settingsHelperUpdate
    case settingsHelperUninstall
    case settingsHelperOpenSystemSettings
    case helperStateNotRegistered
    case helperStateEnabled
    case helperStateNeedsUpdate
    case helperStateRequiresApproval
    case helperStateNotFound
    case settingsAccountDeviceSection
    case settingsHWIDTitle
    case settingsBoundDevicesTitle
    case settingsThisMacSuffix
    case settingsLastSeenFormat
    case settingsSignedInAsFormat
    case settingsUpdatesSection
    case settingsAutoUpdatesTitle
    case settingsAutoUpdatesSubtitle
    case settingsVersionFormat
    case settingsCheckUpdates

    // MenuBarExtra
    case menuSignInRequired
    case menuSignInAction
    case menuCheckUpdates
    case menuQuit
    case menuSystemProxy
    case menuEnhancedMode
    case menuUpdateHelper
    case menuRoutingModeFormat
    case menuFavoriteNodes
    case menuQuickNodeFormat
    case menuStopKernel
    case menuStartKernel
    case menuOpenWindow
}

enum I18nCatalog {
    static func zhHans(_ key: I18nKey) -> String {
        switch key {
        // Common
        case .languageSystem: return "跟随系统"
        case .languageToggleShort: return "EN"
        case .refresh: return "刷新"
        case .refreshing: return "刷新中…"
        case .apply: return "应用"
        case .copy: return "复制"
        case .copied: return "已复制"
        case .clear: return "清空"
        case .pause: return "暂停"
        case .resume: return "继续"
        case .delete: return "删除"
        case .revoke: return "移除"
        case .cancel: return "取消"
        case .unbindDevice: return "解绑"
        case .unbindCurrentDevice: return "解绑当前设备"
        case .unbindCurrentConfirmTitle: return "解绑当前设备？"
        case .unbindCurrentConfirmMessage: return "解绑后将立即断开当前连接并释放该套餐的设备名额，不会退出账号登录。"
        case .closeAll: return "断开全部"
        case .signOut: return "退出登录"
        case .updateRequiredPrefix: return "需要更新"
        case .recoveredProxyNotice: return "已从上次异常退出自动恢复系统代理设置。"

        // Navigation & Sidebar
        case .navOverview: return "概览"
        case .navProxies: return "节点"
        case .navRules: return "规则"
        case .navConnections: return "连接"
        case .navLogs: return "日志"
        case .navSettings: return "设置"
        case .statusTunProtected: return "TUN 已保护"
        case .statusProxyActive: return "代理已开启"
        case .statusKernelReady: return "服务就绪"
        case .statusDisconnected: return "未连接"

        // Login
        case .loginWelcomeTitle: return "欢迎回来"
        case .loginSubtitle: return "登录你的 Aurelix 账户"
        case .loginEmailLabel: return "邮箱"
        case .loginEmailPlaceholder: return "you@example.com"
        case .loginPasswordLabel: return "密码"
        case .loginSignIn: return "登录"
        case .loginSigningIn: return "正在登录…"
        case .loginOrDivider: return "或"
        case .loginContinueGoogle: return "使用 Google 继续"
        case .loginContinueGitHub: return "使用 GitHub 继续"
        case .loginNoAccountPrompt: return "还没有账户？"
        case .loginRegisterAction: return "注册账户"
        case .loginFooterDevicePrefix: return "设备"
        case .loginRestoringSession: return "正在恢复登录状态…"

        // Overview & Kernel Status
        case .overviewNotConnected: return "未连接"
        case .overviewOnlineBadge: return "运行中"
        case .overviewIdleBadge: return "待机"
        case .overviewConnect: return "立即连接"
        case .overviewDisconnect: return "断开连接"
        case .tunPromptTitle: return "安装系统网络服务？"
        case .tunPromptMessage: return "安装后可开启增强模式（TUN），接管全系统网络流量（包含终端与不支持系统代理的应用）。您也可以先使用系统代理，随时在设置中安装。"
        case .tunPromptInstallAndConnect: return "安装并连接"
        case .tunPromptUseSystemProxy: return "暂不安装，直接连接"
        case .tunUpdatePromptTitle: return "更新系统网络服务？"
        case .tunUpdatePromptMessage: return "检测到当前安装的系统网络服务版本过旧，与新版 Aurelix 不兼容。点击「更新并连接」即可原地升级并继续连接。"
        case .tunUpdatePromptAction: return "更新并连接"
        case .tunUpdatePromptUseSystemProxy: return "仅使用系统代理"
        case .overviewSystemProxyLabel: return "系统代理"
        case .overviewTunModeLabel: return "TUN 模式"
        case .overviewTerminalProxyCopy: return "终端代理命令"
        case .overviewTerminalProxyCopied: return "已复制终端命令"
        case .overviewDirectModeSubtitle: return "直连模式"
        case .overviewNoNodeSelected: return "暂未选择节点"
        case .lifecycleStopped: return "未启动"
        case .lifecycleStarting: return "连接中…"
        case .lifecycleRunningFormat: return "运行中"
        case .lifecycleReloading: return "更新配置中…"
        case .lifecycleStopping: return "断开中…"
        case .lifecycleFailedPrefix: return "连接异常"
        case .execModePrivileged: return "特权"
        case .execModeUser: return "用户态"
        case .proxyModeRule: return "规则"
        case .proxyModeGlobal: return "全局"
        case .proxyModeDirect: return "直连"

        // Account Card
        case .accountSectionTitle: return "账号信息"
        case .accountStatusActive: return "正常"
        case .accountUserIdPrefix: return "账号 ID"
        case .accountBoundDevices: return "已绑定设备"
        case .accountThisDevice: return "当前设备"
        case .accountSubscriptionCredential: return "订阅凭证"
        case .accountCredentialActive: return "已就绪"
        case .accountCredentialNotIssued: return "未生成"
        case .accountNextRotation: return "下次轮换"
        case .accountLoading: return "正在加载账号信息…"

        // Plan Card
        case .planSectionTitle: return "我的套餐"
        case .planTabPlans: return "生效套餐"
        case .planTabTrafficPacks: return "已购流量包"
        case .planCountFormat: return "共 %d 个套餐"
        case .trafficPackTotalRemainingFormat: return "流量包总剩余 %@"
        case .trafficPackItemTitleFormat: return "%@ 流量包"
        case .trafficPackPurchasedPrefix: return "购买时间"
        case .trafficPackEmptyTitle: return "暂无已购流量包"
        case .trafficPackEmptySubtitle: return "在 Aurelix 主站购买流量包后，将自动同步显示在此处。"
        case .trafficPackBuyAction: return "购买流量包"
        case .planBuyAction: return "购买套餐"
        case .trafficPackAvailableBadge: return "可用"
        case .trafficPackDepletedBadge: return "已用尽"
        case .planEmptyTitle: return "当前账号暂无生效中的套餐"
        case .planEmptySubtitle: return "请前往 Aurelix 主站开通套餐后点击上方刷新。"
        case .planSyncedBadge: return "已同步"
        case .planTypeShared: return "共享节点"
        case .planTypeDedicated: return "独享节点"
        case .planSubTypeSubscription: return "订阅制"
        case .planSubTypeOneTime: return "一次性"
        case .planStartPrefix: return "生效"
        case .planExpiresPrefix: return "到期"
        case .planSyncAndApply: return "同步并应用"
        case .planResyncConfig: return "重新同步"
        case .planSyncing: return "同步中…"
        case .planSyncDone: return "同步成功"
        case .planUsedFormat: return "已用 %@ / %@"
        case .planRemainingFormat: return "剩余 %@"
        case .planBaseTrafficLabel: return "套餐包含流量"
        case .planTotalUsedFormat: return "本月总流量 %@"
        case .planTotalBreakdownFormat: return "（套餐 %@ + 流量包 %@）"
        case .planQuotaDepletedLabel: return "已用尽"
        case .planDevicesLimitFormat: return "设备 %d/%d"
        case .planDevicesUnlimitedFormat: return "设备 %d · 不限"
        case .planDevicesEmpty: return "该套餐暂未绑定设备，连接时将自动绑定本机。"
        case .planStateActive: return "生效中"
        case .planStatePreparing: return "准备中"
        case .planStateLimited: return "受限"
        case .planStatePaused: return "已暂停"
        case .planStateQuotaExhausted: return "流量已用尽"
        case .proxiesSwitchedFormat: return "已切换至 %@"
        case .planStateExpired: return "已过期"
        case .planStateCancelled: return "已取消"

        // Proxies
        case .proxiesSearchPlaceholder: return "搜索节点…"
        case .proxiesTestGroup: return "整组测速"
        case .proxiesTesting: return "测速中…"
        case .proxiesEmptyKernelTitle: return "尚未连接"
        case .proxiesEmptyKernelSubtitle: return "请先在概览页同步套餐并连接，即可查看与切换节点。"
        case .proxiesEmptyGroupsTitle: return "暂无可用节点"
        case .proxiesEmptyGroupsSubtitle: return "请在概览页同步最新套餐配置。"
        case .proxiesPing: return "测速"
        case .proxiesTimeout: return "超时"
        case .proxiesPinFavoriteHelp: return "收藏到菜单栏快捷切换"
        case .proxiesUnpinFavoriteHelp: return "取消菜单栏收藏"
        case .proxiesTestNodeHelp: return "测试该节点延迟"

        // Rules
        case .rulesQuickAddTitle: return "快捷规则"
        case .rulesQuickAddSubtitle: return "自定义规则优先级高于订阅规则，且不受订阅更新覆盖，修改后热重载立即生效。"
        case .rulesInputPlaceholder: return "输入域名、URL 或 IP / CIDR（如 example.com、1.2.3.4、10.0.0.0/8）"
        case .rulesMatchAuto: return "自动识别"
        case .rulesMatchDomainSuffix: return "域名后缀"
        case .rulesMatchDomain: return "精确域名"
        case .rulesMatchKeyword: return "关键词"
        case .rulesMatchIPCIDR: return "IP / CIDR"
        case .rulesActionDirect: return "直连"
        case .rulesActionProxy: return "代理"
        case .rulesActionReject: return "拦截"
        case .rulesAddAction: return "添加规则"
        case .rulesDetectedFormat: return "将生成：%@"
        case .rulesSearchPlaceholder: return "搜索规则域名、IP 或动作…"
        case .rulesCountFormat: return "已启用 %d / 共 %d 条"
        case .rulesEmptyTitle: return "暂无自定义规则"
        case .rulesEmptySubtitle: return "在上方输入域名或 IP 快速添加，或在「连接」页一键为活跃连接指定直连、代理或拦截。"
        case .rulesEmptySearchTitle: return "无匹配规则"
        case .rulesEmptySearchSubtitle: return "请尝试清空搜索关键词。"
        case .rulesClearAllConfirmTitle: return "清空全部自定义规则？"
        case .rulesClearAllConfirmMessage: return "清空后将恢复仅使用当前订阅自带的分流规则。"

        // Connections
        case .connectionsDownloadLabel: return "下行速率"
        case .connectionsUploadLabel: return "上行速率"
        case .connectionsTotalDownFormat: return "总下行 %@"
        case .connectionsTotalUpFormat: return "总上行 %@"
        case .connectionsActiveCountFormat: return "活跃连接 %d"
        case .connectionsSearchPlaceholder: return "搜索域名、IP、进程或规则…"
        case .connectionsEmptyKernelTitle: return "尚未连接"
        case .connectionsEmptyKernelSubtitle: return "连接后可在此实时查看网络速率与活跃连接。"
        case .connectionsEmptyActiveTitle: return "暂无活跃连接"
        case .connectionsEmptyActiveSubtitle: return "当前没有进行中的代理连接。"
        case .connectionsEmptySearchTitle: return "无匹配连接"
        case .connectionsEmptySearchSubtitle: return "请尝试清空搜索关键词。"
        case .connectionsCloseHelp: return "断开此连接"
        case .connectionsQuickRuleHelp: return "快速添加分流规则"
        case .connectionsQuickRuleDomainFormat: return "域名：%@"
        case .connectionsQuickRuleIPFormat: return "IP：%@"
        case .connectionsQuickRuleAppliedFormat: return "已应用规则：%@ → %@"

        // Logs
        case .logsFilterAll: return "全部"
        case .logsFilterError: return "错误"
        case .logsFilterWarning: return "警告"
        case .logsFilterInfo: return "信息"
        case .logsFilterDebug: return "调试"
        case .logsFilterKernel: return "内核"
        case .logsSearchPlaceholder: return "搜索日志…"
        case .logsEmptyTitle: return "暂无日志"
        case .logsEmptySubtitle: return "连接与运行事件将实时显示在这里。"
        case .logsEmptySearchTitle: return "无匹配日志"
        case .logsEmptySearchSubtitle: return "请尝试切换级别筛选或清空搜索词。"

        // Settings
        case .settingsGeneralSection: return "通用"
        case .settingsLanguageTitle: return "语言"
        case .settingsLanguageSubtitle: return ""
        case .settingsAppearanceTitle: return "外观"
        case .settingsAppearanceSubtitle: return ""
        case .appearanceDark: return "深色"
        case .appearanceSystem: return "跟随系统"
        case .appearanceLight: return "浅色"
        case .settingsLaunchAtLoginTitle: return "开机自动启动"
        case .settingsLaunchAtLoginSubtitle: return ""
        case .settingsMixedPortTitle: return "本地代理端口"
        case .settingsMixedPortSubtitle: return ""
        case .settingsAllowLanTitle: return "允许局域网共享"
        case .settingsAllowLanSubtitle: return ""
        case .settingsLogLevelTitle: return "日志级别"
        case .settingsLogLevelSubtitle: return ""
        case .settingsTunSection: return "增强模式 (TUN)"
        case .settingsTunToggleTitle: return "开启增强模式"
        case .settingsTunToggleSubtitle: return "接管全系统网络流量，适用于不支持系统代理的应用。"
        case .settingsHelperDaemonFormat: return "系统网络服务"
        case .settingsHelperDaemonSubtitle: return "开启增强模式需先安装本地服务；未安装时系统代理可正常使用。"
        case .settingsHelperInstall: return "安装服务"
        case .settingsHelperUpdate: return "更新服务"
        case .settingsHelperUninstall: return "卸载"
        case .settingsHelperOpenSystemSettings: return "前往系统设置"
        case .helperStateNotRegistered: return "未安装"
        case .helperStateEnabled: return "已启用"
        case .helperStateNeedsUpdate: return "需要更新"
        case .helperStateRequiresApproval: return "待系统授权"
        case .helperStateNotFound: return "未就绪"
        case .settingsAccountDeviceSection: return "账号与设备"
        case .settingsHWIDTitle: return "设备标识"
        case .settingsBoundDevicesTitle: return "已绑定设备"
        case .settingsThisMacSuffix: return "（本机）"
        case .settingsLastSeenFormat: return "最近活跃：%@"
        case .settingsSignedInAsFormat: return "当前账号：%@"
        case .settingsUpdatesSection: return "关于与更新"
        case .settingsAutoUpdatesTitle: return "自动检查更新"
        case .settingsAutoUpdatesSubtitle: return ""
        case .settingsVersionFormat: return "Aurelix %@"
        case .settingsCheckUpdates: return "检查更新"

        // MenuBarExtra
        case .menuSignInRequired: return "Aurelix • 请先登录"
        case .menuSignInAction: return "打开登录窗口…"
        case .menuCheckUpdates: return "检查更新…"
        case .menuQuit: return "退出 Aurelix"
        case .menuSystemProxy: return "系统代理"
        case .menuEnhancedMode: return "增强模式"
        case .menuUpdateHelper: return "更新系统网络服务…"
        case .menuRoutingModeFormat: return "路由模式：%@"
        case .menuFavoriteNodes: return "收藏节点"
        case .menuQuickNodeFormat: return "快速切换（%@）"
        case .menuStopKernel: return "断开服务"
        case .menuStartKernel: return "启动服务"
        case .menuOpenWindow: return "打开 Aurelix"
        }
    }

    static func en(_ key: I18nKey) -> String {
        switch key {
        // Common
        case .languageSystem: return "System"
        case .languageToggleShort: return "中文"
        case .refresh: return "Refresh"
        case .refreshing: return "Refreshing…"
        case .apply: return "Apply"
        case .copy: return "Copy"
        case .copied: return "Copied"
        case .clear: return "Clear"
        case .pause: return "Pause"
        case .resume: return "Resume"
        case .delete: return "Delete"
        case .revoke: return "Revoke"
        case .cancel: return "Cancel"
        case .unbindDevice: return "Unbind"
        case .unbindCurrentDevice: return "Unbind This Device"
        case .unbindCurrentConfirmTitle: return "Unbind This Device?"
        case .unbindCurrentConfirmMessage: return "This will immediately disconnect your active session and free this plan's device slot without signing you out."
        case .closeAll: return "Close All"
        case .signOut: return "Sign Out"
        case .updateRequiredPrefix: return "Update Required"
        case .recoveredProxyNotice: return "Recovered system proxy settings from a previous unexpected exit."

        // Navigation & Sidebar
        case .navOverview: return "Overview"
        case .navProxies: return "Proxies"
        case .navRules: return "Rules"
        case .navConnections: return "Connections"
        case .navLogs: return "Logs"
        case .navSettings: return "Settings"
        case .statusTunProtected: return "TUN Protected"
        case .statusProxyActive: return "Proxy Active"
        case .statusKernelReady: return "Ready"
        case .statusDisconnected: return "Disconnected"

        // Login
        case .loginWelcomeTitle: return "Welcome back"
        case .loginSubtitle: return "Sign in to your Aurelix account"
        case .loginEmailLabel: return "Email"
        case .loginEmailPlaceholder: return "you@example.com"
        case .loginPasswordLabel: return "Password"
        case .loginSignIn: return "Sign In"
        case .loginSigningIn: return "Signing In…"
        case .loginOrDivider: return "OR"
        case .loginContinueGoogle: return "Continue with Google"
        case .loginContinueGitHub: return "Continue with GitHub"
        case .loginNoAccountPrompt: return "Don't have an account?"
        case .loginRegisterAction: return "Create account"
        case .loginFooterDevicePrefix: return "Device"
        case .loginRestoringSession: return "Restoring session…"

        // Overview & Kernel Status
        case .overviewNotConnected: return "Not Connected"
        case .overviewOnlineBadge: return "ONLINE"
        case .overviewIdleBadge: return "IDLE"
        case .overviewConnect: return "Connect"
        case .overviewDisconnect: return "Disconnect"
        case .tunPromptTitle: return "Install Network Service?"
        case .tunPromptMessage: return "Installing enables Enhanced Mode (TUN) to route all system traffic, including terminal and apps that ignore system proxy. You can also continue with System Proxy and install anytime in Settings."
        case .tunPromptInstallAndConnect: return "Install & Connect"
        case .tunPromptUseSystemProxy: return "Use System Proxy"
        case .tunUpdatePromptTitle: return "Update Network Service?"
        case .tunUpdatePromptMessage: return "The installed system network service is outdated and incompatible with this version of Aurelix. Click \"Update & Connect\" to upgrade in place and continue."
        case .tunUpdatePromptAction: return "Update & Connect"
        case .tunUpdatePromptUseSystemProxy: return "Use System Proxy Only"
        case .overviewSystemProxyLabel: return "System Proxy"
        case .overviewTunModeLabel: return "TUN Mode"
        case .overviewTerminalProxyCopy: return "Terminal Proxy"
        case .overviewTerminalProxyCopied: return "Copied Command"
        case .overviewDirectModeSubtitle: return "Direct Mode"
        case .overviewNoNodeSelected: return "No node selected"
        case .lifecycleStopped: return "Stopped"
        case .lifecycleStarting: return "Connecting…"
        case .lifecycleRunningFormat: return "Running"
        case .lifecycleReloading: return "Updating…"
        case .lifecycleStopping: return "Disconnecting…"
        case .lifecycleFailedPrefix: return "Error"
        case .execModePrivileged: return "privileged"
        case .execModeUser: return "user"
        case .proxyModeRule: return "Rule"
        case .proxyModeGlobal: return "Global"
        case .proxyModeDirect: return "Direct"

        // Account Card
        case .accountSectionTitle: return "ACCOUNT"
        case .accountStatusActive: return "ACTIVE"
        case .accountUserIdPrefix: return "User ID"
        case .accountBoundDevices: return "BOUND DEVICES"
        case .accountThisDevice: return "THIS DEVICE"
        case .accountSubscriptionCredential: return "CREDENTIAL"
        case .accountCredentialActive: return "Active"
        case .accountCredentialNotIssued: return "Not Issued"
        case .accountNextRotation: return "NEXT ROTATION"
        case .accountLoading: return "Loading account details…"

        // Plan Card
        case .planSectionTitle: return "PLAN & TRAFFIC"
        case .planTabPlans: return "Active Plans"
        case .planTabTrafficPacks: return "Traffic Packs"
        case .planCountFormat: return "%d Plans"
        case .trafficPackTotalRemainingFormat: return "Total Remaining %@"
        case .trafficPackItemTitleFormat: return "%@ Traffic Pack"
        case .trafficPackPurchasedPrefix: return "Purchased"
        case .trafficPackEmptyTitle: return "No Purchased Traffic Packs"
        case .trafficPackEmptySubtitle: return "Traffic packs purchased on the Aurelix web portal will appear here automatically."
        case .trafficPackBuyAction: return "Buy Traffic Pack"
        case .planBuyAction: return "Purchase Plan"
        case .trafficPackAvailableBadge: return "AVAILABLE"
        case .trafficPackDepletedBadge: return "DEPLETED"
        case .planEmptyTitle: return "No active plans on this account"
        case .planEmptySubtitle: return "Subscribe to a plan on the Aurelix web portal, then click Refresh above."
        case .planSyncedBadge: return "SYNCED"
        case .planTypeShared: return "Shared"
        case .planTypeDedicated: return "Dedicated"
        case .planSubTypeSubscription: return "Subscription"
        case .planSubTypeOneTime: return "One-time"
        case .planStartPrefix: return "Start"
        case .planExpiresPrefix: return "Expires"
        case .planSyncAndApply: return "Sync & Apply"
        case .planResyncConfig: return "Re-sync"
        case .planSyncing: return "Syncing…"
        case .planSyncDone: return "Synced"
        case .planUsedFormat: return "Used %@ / %@"
        case .planRemainingFormat: return "Remaining %@"
        case .planBaseTrafficLabel: return "Plan Traffic"
        case .planTotalUsedFormat: return "Total %@"
        case .planTotalBreakdownFormat: return "(Plan %@ + Pack %@)"
        case .planQuotaDepletedLabel: return "Depleted"
        case .planDevicesLimitFormat: return "Devices %d/%d"
        case .planDevicesUnlimitedFormat: return "Devices %d · Unlimited"
        case .planDevicesEmpty: return "No devices bound to this plan yet. Connecting will bind this Mac automatically."
        case .planStateActive: return "ACTIVE"
        case .proxiesSwitchedFormat: return "Switched to %@"
        case .planStatePreparing: return "PREPARING"
        case .planStateLimited: return "LIMITED"
        case .planStatePaused: return "PAUSED"
        case .planStateQuotaExhausted: return "QUOTA EXHAUSTED"
        case .planStateExpired: return "EXPIRED"
        case .planStateCancelled: return "CANCELLED"

        // Proxies
        case .proxiesSearchPlaceholder: return "Filter nodes…"
        case .proxiesTestGroup: return "Test Group"
        case .proxiesTesting: return "Testing…"
        case .proxiesEmptyKernelTitle: return "Not Connected"
        case .proxiesEmptyKernelSubtitle: return "Sync your plan and connect from Overview to view and switch nodes."
        case .proxiesEmptyGroupsTitle: return "No Nodes Available"
        case .proxiesEmptyGroupsSubtitle: return "Sync your plan from Overview to load available nodes."
        case .proxiesPing: return "Ping"
        case .proxiesTimeout: return "Timeout"
        case .proxiesPinFavoriteHelp: return "Pin to Menu Bar favorites"
        case .proxiesUnpinFavoriteHelp: return "Remove from Menu Bar favorites"
        case .proxiesTestNodeHelp: return "Test latency for this node"

        // Rules
        case .rulesQuickAddTitle: return "QUICK RULES"
        case .rulesQuickAddSubtitle: return "Custom rules take top priority, survive subscription syncs, and apply immediately via hot reload."
        case .rulesInputPlaceholder: return "Domain, URL, or IP / CIDR (e.g. example.com, 1.2.3.4, 10.0.0.0/8)"
        case .rulesMatchAuto: return "Auto"
        case .rulesMatchDomainSuffix: return "Suffix"
        case .rulesMatchDomain: return "Exact"
        case .rulesMatchKeyword: return "Keyword"
        case .rulesMatchIPCIDR: return "IP / CIDR"
        case .rulesActionDirect: return "Direct"
        case .rulesActionProxy: return "Proxy"
        case .rulesActionReject: return "Reject"
        case .rulesAddAction: return "Add Rule"
        case .rulesDetectedFormat: return "Rule: %@"
        case .rulesSearchPlaceholder: return "Filter rules by domain, IP, or action…"
        case .rulesCountFormat: return "%d active / %d total"
        case .rulesEmptyTitle: return "No Custom Rules"
        case .rulesEmptySubtitle: return "Add a domain or IP above, or add a one-click rule directly from any active item in Connections."
        case .rulesEmptySearchTitle: return "No Matching Rules"
        case .rulesEmptySearchSubtitle: return "Try clearing your search filter."
        case .rulesClearAllConfirmTitle: return "Clear All Custom Rules?"
        case .rulesClearAllConfirmMessage: return "This removes all custom rules and restores your subscription's default routing."

        // Connections
        case .connectionsDownloadLabel: return "DOWNLOAD"
        case .connectionsUploadLabel: return "UPLOAD"
        case .connectionsTotalDownFormat: return "Total ↓ %@"
        case .connectionsTotalUpFormat: return "Total ↑ %@"
        case .connectionsActiveCountFormat: return "Active %d"
        case .connectionsSearchPlaceholder: return "Search host, IP, process, or rule…"
        case .connectionsEmptyKernelTitle: return "Not Connected"
        case .connectionsEmptyKernelSubtitle: return "Connect to view live throughput and active connections."
        case .connectionsEmptyActiveTitle: return "No Active Connections"
        case .connectionsEmptyActiveSubtitle: return "Active proxy connections will appear here."
        case .connectionsEmptySearchTitle: return "No Matching Connections"
        case .connectionsEmptySearchSubtitle: return "Try clearing your search filter."
        case .connectionsCloseHelp: return "Close connection"
        case .connectionsQuickRuleHelp: return "Add quick rule"
        case .connectionsQuickRuleDomainFormat: return "Domain: %@"
        case .connectionsQuickRuleIPFormat: return "IP: %@"
        case .connectionsQuickRuleAppliedFormat: return "Rule applied: %@ → %@"

        // Logs
        case .logsFilterAll: return "All"
        case .logsFilterError: return "Error"
        case .logsFilterWarning: return "Warning"
        case .logsFilterInfo: return "Info"
        case .logsFilterDebug: return "Debug"
        case .logsFilterKernel: return "Kernel"
        case .logsSearchPlaceholder: return "Search logs…"
        case .logsEmptyTitle: return "No Logs Yet"
        case .logsEmptySubtitle: return "Connection and runtime events will appear here."
        case .logsEmptySearchTitle: return "No Matching Logs"
        case .logsEmptySearchSubtitle: return "Try another level filter or clear your search."

        // Settings
        case .settingsGeneralSection: return "GENERAL"
        case .settingsLanguageTitle: return "Language"
        case .settingsLanguageSubtitle: return ""
        case .settingsAppearanceTitle: return "Appearance"
        case .settingsAppearanceSubtitle: return ""
        case .appearanceDark: return "Dark"
        case .appearanceSystem: return "System"
        case .appearanceLight: return "Light"
        case .settingsLaunchAtLoginTitle: return "Launch at Login"
        case .settingsLaunchAtLoginSubtitle: return ""
        case .settingsMixedPortTitle: return "Local Proxy Port"
        case .settingsMixedPortSubtitle: return ""
        case .settingsAllowLanTitle: return "Allow LAN Sharing"
        case .settingsAllowLanSubtitle: return ""
        case .settingsLogLevelTitle: return "Log Level"
        case .settingsLogLevelSubtitle: return ""
        case .settingsTunSection: return "ENHANCED MODE (TUN)"
        case .settingsTunToggleTitle: return "Enable Enhanced Mode"
        case .settingsTunToggleSubtitle: return "Routes all system traffic, including apps that ignore system proxy."
        case .settingsHelperDaemonFormat: return "System Network Service"
        case .settingsHelperDaemonSubtitle: return "Required for Enhanced Mode. System Proxy works without it."
        case .settingsHelperInstall: return "Install Service"
        case .settingsHelperUpdate: return "Update Service"
        case .settingsHelperUninstall: return "Uninstall"
        case .settingsHelperOpenSystemSettings: return "Open System Settings"
        case .helperStateNotRegistered: return "Not Installed"
        case .helperStateEnabled: return "Active"
        case .helperStateNeedsUpdate: return "Update Required"
        case .helperStateRequiresApproval: return "Approval Needed"
        case .helperStateNotFound: return "Unavailable"
        case .settingsAccountDeviceSection: return "ACCOUNT & DEVICES"
        case .settingsHWIDTitle: return "Device ID"
        case .settingsBoundDevicesTitle: return "Bound Devices"
        case .settingsThisMacSuffix: return " (This Mac)"
        case .settingsLastSeenFormat: return "Last active: %@"
        case .settingsSignedInAsFormat: return "Account: %@"
        case .settingsUpdatesSection: return "ABOUT & UPDATES"
        case .settingsAutoUpdatesTitle: return "Automatically Check for Updates"
        case .settingsAutoUpdatesSubtitle: return ""
        case .settingsVersionFormat: return "Aurelix %@"
        case .settingsCheckUpdates: return "Check for Updates"

        // MenuBarExtra
        case .menuSignInRequired: return "Aurelix • Sign in required"
        case .menuSignInAction: return "Sign In…"
        case .menuCheckUpdates: return "Check for Updates…"
        case .menuQuit: return "Quit Aurelix"
        case .menuSystemProxy: return "System Proxy"
        case .menuEnhancedMode: return "Enhanced Mode"
        case .menuUpdateHelper: return "Update Network Service…"
        case .menuRoutingModeFormat: return "Routing Mode: %@"
        case .menuFavoriteNodes: return "Favorite Nodes"
        case .menuQuickNodeFormat: return "Quick Node (%@)"
        case .menuStopKernel: return "Disconnect Service"
        case .menuStartKernel: return "Start Service"
        case .menuOpenWindow: return "Open Aurelix"
        }
    }

    static func notice(_ notice: AppNotice, isChinese: Bool) -> String {
        if isChinese {
            switch notice {
            case .accountDisabled:
                return "当前账号状态异常，暂时无法连接。"
            case .noActivePlan:
                return "当前无生效中的套餐或套餐已过期，请切换其他生效套餐或购买套餐。"
            case .planQuotaExhausted(let planName):
                return "当前套餐「\(planName)」与流量包流量均已耗尽，请切换其他套餐或购买流量包。"
            case .deviceLimitExceeded(let planName, let limit):
                if let planName, let limit {
                    return "套餐「\(planName)」已达设备上限（\(limit) 台），请先解绑旧设备或切换其他套餐。"
                }
                if let planName {
                    return "套餐「\(planName)」已达设备数量上限，请先解绑旧设备或切换其他套餐。"
                }
                return "当前套餐已达设备数量上限，请先解绑旧设备或切换其他套餐。"
            case .planInactive:
                return "当前套餐已失效或过期，请切换其他生效套餐。"
            case .autoDisconnectedAccountDisabled:
                return "当前账号状态异常，已自动断开连接。"
            case .autoDisconnectedPlanExpired:
                return "当前套餐已失效或过期，已自动断开连接。"
            case .autoDisconnectedQuotaExhausted(let planName):
                return "当前套餐「\(planName)」与流量包流量已耗尽，已自动断开连接。"
            case .autoDisconnectedDeviceUnbound(let planName):
                return "当前设备已从套餐「\(planName)」解绑，已自动断开连接。"
            case .tunHelperRequired:
                return "增强模式需要先在设置中安装并启用系统网络服务。"
            case .helperUpdateRequired:
                return "当前系统网络服务版本过旧，请点击更新服务后继续。"
            case .helperUnavailable(let detail):
                return "无法连接系统网络服务，请稍后重试或在设置中重新安装（\(detail)）。"
            case .helperRejected(let detail):
                return "系统网络服务拒绝了请求：\(detail)"
            case .invalidPortRange:
                return "本地代理端口必须在 1024 到 65535 之间。"
            case .invalidCustomRuleInput:
                return "规则格式无效，请输入有效的域名、关键词或 IP / CIDR（如 example.com、1.2.3.4、10.0.0.0/8）。"
            case .launchAtLoginFailed(let detail):
                return "更新开机自动启动失败：\(detail)"
            case .helperInstallFailed(let detail):
                return "系统网络服务操作失败：\(detail)"
            case .helperDaemonDidNotStart:
                return "系统网络服务已安装，但未能及时启动，请稍后重试或在系统设置中检查后台项目。"
            case .signInRequiredToSync:
                return "请先登录账号后再同步订阅。"
            case .noActiveMembershipToSync:
                return "当前账号没有可同步的生效套餐。"
            case .invalidCredentials:
                return "邮箱或密码不正确，请重试。"
            case .sessionExpired:
                return "登录状态已失效，请重新登录。"
            case .oauthSecurityFailed:
                return "第三方登录安全校验失败，请重试。"
            case .tokenReuseDetected:
                return "检测到登录凭证异常，为保障账号安全已退出，请重新登录。"
            case .networkError(let detail):
                return "网络请求失败：\(detail)"
            case .invalidURL(let url):
                return "地址格式无效：\(url)"
            case .invalidConfigYAML:
                return "订阅配置格式无效，请稍后重新同步。"
            case .kernelUnavailable:
                return "核心网络组件缺失或不可用，请重新安装 Aurelix。"
            case .kernelNotReady:
                return "网络服务启动超时，请稍后重试。"
            case .systemProxyFailed(let detail):
                return "系统代理设置失败：\(detail)"
            case .serverError(let statusCode, let message):
                return "服务请求失败（\(statusCode)）：\(message)"
            case .raw(let message):
                return message
            }
        } else {
            switch notice {
            case .accountDisabled:
                return "Your account is currently disabled and cannot connect."
            case .noActivePlan:
                return "No active plan available or your plan has expired. Please switch to an active plan or purchase one."
            case .planQuotaExhausted(let planName):
                return "Data quota for \"\(planName)\" and traffic packs is exhausted. Please switch plans or buy a traffic pack."
            case .deviceLimitExceeded(let planName, let limit):
                if let planName, let limit {
                    return "Plan \"\(planName)\" has reached its device limit (\(limit)). Unbind an existing device or switch plans."
                }
                if let planName {
                    return "Plan \"\(planName)\" has reached its device limit. Unbind an existing device or switch plans."
                }
                return "This plan has reached its device limit. Unbind an existing device or switch plans."
            case .planInactive:
                return "This plan is inactive or expired. Please switch to an active plan."
            case .autoDisconnectedAccountDisabled:
                return "Disconnected automatically because your account is disabled."
            case .autoDisconnectedPlanExpired:
                return "Disconnected automatically because your plan is inactive or expired."
            case .autoDisconnectedQuotaExhausted(let planName):
                return "Disconnected automatically because data quota for \"\(planName)\" and traffic packs is exhausted."
            case .autoDisconnectedDeviceUnbound(let planName):
                return "Disconnected automatically because this Mac was unbound from \"\(planName)\"."
            case .tunHelperRequired:
                return "Enhanced Mode (TUN) requires the system network service to be installed and enabled in Settings."
            case .helperUpdateRequired:
                return "The installed system network service is outdated. Please update it to continue."
            case .helperUnavailable(let detail):
                return "Unable to reach the system network service. Please retry or reinstall it in Settings (\(detail))."
            case .helperRejected(let detail):
                return "The system network service rejected the request: \(detail)"
            case .invalidPortRange:
                return "Local proxy port must be between 1024 and 65535."
            case .invalidCustomRuleInput:
                return "Invalid rule target. Enter a valid domain, keyword, or IP / CIDR (e.g. example.com, 1.2.3.4, 10.0.0.0/8)."
            case .launchAtLoginFailed(let detail):
                return "Failed to update Launch at Login: \(detail)"
            case .helperInstallFailed(let detail):
                return "System network service error: \(detail)"
            case .helperDaemonDidNotStart:
                return "System network service was installed but did not start in time. Please retry or check Login Items in System Settings."
            case .signInRequiredToSync:
                return "Please sign in before syncing your subscription."
            case .noActiveMembershipToSync:
                return "No active plan available to sync on this account."
            case .invalidCredentials:
                return "Invalid email or password. Please try again."
            case .sessionExpired:
                return "Your session has expired. Please sign in again."
            case .oauthSecurityFailed:
                return "Sign-in security verification failed. Please try again."
            case .tokenReuseDetected:
                return "Unusual session activity detected. You have been signed out for security; please sign in again."
            case .networkError(let detail):
                return "Network request failed: \(detail)"
            case .invalidURL(let url):
                return "Invalid URL: \(url)"
            case .invalidConfigYAML:
                return "Subscription configuration is invalid. Please re-sync later."
            case .kernelUnavailable:
                return "Core networking component is missing. Please reinstall Aurelix."
            case .kernelNotReady:
                return "Network service did not respond in time. Please try again."
            case .systemProxyFailed(let detail):
                return "System proxy update failed: \(detail)"
            case .serverError(let statusCode, let message):
                return "Request failed (\(statusCode)): \(message)"
            case .raw(let message):
                return message
            }
        }
    }
}
