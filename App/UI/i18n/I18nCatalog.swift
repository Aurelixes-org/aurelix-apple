import Foundation

enum I18nKey {
    // Common
    case languageSystem
    case languageToggleShort
    case refresh
    case apply
    case copy
    case copied
    case clear
    case pause
    case resume
    case delete
    case revoke
    case closeAll
    case signOut
    case updateRequiredPrefix
    case recoveredProxyNotice

    // Navigation & Sidebar
    case navOverview
    case navProxies
    case navConnections
    case navLogs
    case navSettings
    case statusTunProtected
    case statusProxyActive
    case statusKernelReady
    case statusDisconnected

    // Login
    case loginSubtitle
    case loginEmailLabel
    case loginEmailPlaceholder
    case loginPasswordLabel
    case loginSignIn
    case loginSigningIn
    case loginOrDivider
    case loginFooterDevicePrefix

    // Overview & Kernel Status
    case overviewNotConnected
    case overviewOnlineBadge
    case overviewIdleBadge
    case overviewConnect
    case overviewDisconnect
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
    case planCountFormat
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
    case planUsedFormat
    case planRemainingFormat
    case planStateActive
    case planStatePreparing
    case planStateLimited
    case planStatePaused
    case planStateExpired
    case planStateCancelled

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
    case settingsHelperUninstall
    case settingsHelperOpenSystemSettings
    case helperStateNotRegistered
    case helperStateEnabled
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
    case settingsOpenDataFolder

    // MenuBarExtra
    case menuSignInRequired
    case menuSignInAction
    case menuCheckUpdates
    case menuQuit
    case menuPlanPrefix
    case menuSystemProxyActive
    case menuEnableSystemProxy
    case menuTunActive
    case menuEnableTun
    case menuTunInstallHint
    case menuRoutingModeFormat
    case menuSyncSubscription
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
        case .apply: return "应用"
        case .copy: return "复制"
        case .copied: return "已复制"
        case .clear: return "清空"
        case .pause: return "暂停"
        case .resume: return "继续"
        case .delete: return "删除"
        case .revoke: return "移除"
        case .closeAll: return "断开全部"
        case .signOut: return "退出登录"
        case .updateRequiredPrefix: return "需要更新"
        case .recoveredProxyNotice: return "已从上次异常退出自动恢复系统代理设置。"

        // Navigation & Sidebar
        case .navOverview: return "概览"
        case .navProxies: return "节点"
        case .navConnections: return "连接"
        case .navLogs: return "日志"
        case .navSettings: return "设置"
        case .statusTunProtected: return "TUN 已保护"
        case .statusProxyActive: return "代理已开启"
        case .statusKernelReady: return "内核就绪"
        case .statusDisconnected: return "未连接"

        // Login
        case .loginSubtitle: return "登录你的 Aurelix 账号以同步订阅并开始连接。"
        case .loginEmailLabel: return "邮箱"
        case .loginEmailPlaceholder: return "you@example.com"
        case .loginPasswordLabel: return "密码"
        case .loginSignIn: return "登录"
        case .loginSigningIn: return "正在登录…"
        case .loginOrDivider: return "或"
        case .loginFooterDevicePrefix: return "设备"

        // Overview & Kernel Status
        case .overviewNotConnected: return "未连接"
        case .overviewOnlineBadge: return "运行中"
        case .overviewIdleBadge: return "待机"
        case .overviewConnect: return "立即连接"
        case .overviewDisconnect: return "断开连接"
        case .lifecycleStopped: return "已停止"
        case .lifecycleStarting: return "启动中…"
        case .lifecycleRunningFormat: return "运行中（%@，%@）"
        case .lifecycleReloading: return "重载中…"
        case .lifecycleStopping: return "停止中…"
        case .lifecycleFailedPrefix: return "异常"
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
        case .planCountFormat: return "共 %d 个套餐"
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
        case .planUsedFormat: return "已用 %@ / %@"
        case .planRemainingFormat: return "剩余 %@"
        case .planStateActive: return "生效中"
        case .planStatePreparing: return "准备中"
        case .planStateLimited: return "受限"
        case .planStatePaused: return "已暂停"
        case .planStateExpired: return "已过期"
        case .planStateCancelled: return "已取消"

        // Proxies
        case .proxiesSearchPlaceholder: return "搜索节点…"
        case .proxiesTestGroup: return "整组测速"
        case .proxiesTesting: return "测速中…"
        case .proxiesEmptyKernelTitle: return "内核未运行"
        case .proxiesEmptyKernelSubtitle: return "请先在概览页同步套餐并连接，即可查看策略组与切换节点。"
        case .proxiesEmptyGroupsTitle: return "暂无策略组"
        case .proxiesEmptyGroupsSubtitle: return "请在概览页点击「同步并应用」拉取最新订阅配置。"
        case .proxiesPing: return "测速"
        case .proxiesTimeout: return "超时"
        case .proxiesPinFavoriteHelp: return "收藏到菜单栏快捷切换"
        case .proxiesUnpinFavoriteHelp: return "取消菜单栏收藏"
        case .proxiesTestNodeHelp: return "测试该节点延迟"

        // Connections
        case .connectionsDownloadLabel: return "下行速率"
        case .connectionsUploadLabel: return "上行速率"
        case .connectionsTotalDownFormat: return "总下行 %@"
        case .connectionsTotalUpFormat: return "总上行 %@"
        case .connectionsActiveCountFormat: return "活跃连接 %d"
        case .connectionsSearchPlaceholder: return "搜索域名、IP、进程或规则…"
        case .connectionsEmptyKernelTitle: return "内核未运行"
        case .connectionsEmptyKernelSubtitle: return "连接后可在此实时查看吞吐趋势与活跃连接。"
        case .connectionsEmptyActiveTitle: return "暂无活跃连接"
        case .connectionsEmptyActiveSubtitle: return "经过 Mihomo 路由的出站连接会实时显示在这里。"
        case .connectionsEmptySearchTitle: return "无匹配连接"
        case .connectionsEmptySearchSubtitle: return "请尝试清空搜索关键词。"
        case .connectionsCloseHelp: return "断开此连接"

        // Logs
        case .logsFilterAll: return "全部"
        case .logsFilterError: return "错误"
        case .logsFilterWarning: return "警告"
        case .logsFilterInfo: return "信息"
        case .logsFilterDebug: return "调试"
        case .logsFilterKernel: return "内核"
        case .logsSearchPlaceholder: return "搜索日志…"
        case .logsEmptyTitle: return "暂无日志"
        case .logsEmptySubtitle: return "内核与应用运行事件会实时输出到这里。"
        case .logsEmptySearchTitle: return "无匹配日志"
        case .logsEmptySearchSubtitle: return "请尝试切换级别筛选或清空搜索词。"

        // Settings
        case .settingsGeneralSection: return "通用与内核"
        case .settingsLanguageTitle: return "显示语言"
        case .settingsLanguageSubtitle: return "切换简体中文、英文或跟随 macOS 系统语言。"
        case .settingsAppearanceTitle: return "界面外观"
        case .settingsAppearanceSubtitle: return "Vantage 深色模式与 Aurelix 主站保持一致。"
        case .appearanceDark: return "Vantage 深色"
        case .appearanceSystem: return "跟随系统"
        case .appearanceLight: return "浅色"
        case .settingsLaunchAtLoginTitle: return "开机自动启动"
        case .settingsLaunchAtLoginSubtitle: return "登录 macOS 时自动启动 Aurelix。"
        case .settingsMixedPortTitle: return "混合代理端口"
        case .settingsMixedPortSubtitle: return "本地 HTTP/HTTPS/SOCKS5 回环监听端口。"
        case .settingsAllowLanTitle: return "允许局域网连接"
        case .settingsAllowLanSubtitle: return "允许同一局域网内的其他设备通过本机代理上网。"
        case .settingsLogLevelTitle: return "内核日志级别"
        case .settingsLogLevelSubtitle: return "控制 Mihomo 输出到日志页的详细程度。"
        case .settingsTunSection: return "TUN 模式（特权 Helper）"
        case .settingsTunToggleTitle: return "开启 TUN 模式（utun）"
        case .settingsTunToggleSubtitle: return "通过 Mihomo 虚拟网卡接管全系统 TCP/UDP 流量。"
        case .settingsHelperDaemonFormat: return "特权守护进程（%@）"
        case .settingsHelperDaemonSubtitle: return "通过 SMAppService 一次性授权；未安装时系统代理模式完全可用。"
        case .settingsHelperInstall: return "安装 Helper"
        case .settingsHelperUninstall: return "卸载"
        case .settingsHelperOpenSystemSettings: return "打开系统设置"
        case .helperStateNotRegistered: return "未安装"
        case .helperStateEnabled: return "已安装并启用"
        case .helperStateRequiresApproval: return "需在系统设置中批准"
        case .helperStateNotFound: return "未打包 Helper 配置"
        case .settingsAccountDeviceSection: return "账号与设备"
        case .settingsHWIDTitle: return "设备硬件标识（HWID）"
        case .settingsBoundDevicesTitle: return "已绑定设备"
        case .settingsThisMacSuffix: return "（本机）"
        case .settingsLastSeenFormat: return "最近活跃：%@"
        case .settingsSignedInAsFormat: return "当前登录：%@"
        case .settingsUpdatesSection: return "更新与诊断"
        case .settingsAutoUpdatesTitle: return "自动检查更新"
        case .settingsAutoUpdatesSubtitle: return "由 Sparkle 2 提供增量更新支持。"
        case .settingsVersionFormat: return "版本 %@  •  契约 v%@"
        case .settingsCheckUpdates: return "检查更新"
        case .settingsOpenDataFolder: return "打开数据目录"

        // MenuBarExtra
        case .menuSignInRequired: return "Aurelix • 请先登录"
        case .menuSignInAction: return "打开登录窗口…"
        case .menuCheckUpdates: return "检查更新…"
        case .menuQuit: return "退出 Aurelix"
        case .menuPlanPrefix: return "套餐"
        case .menuSystemProxyActive: return "系统代理（已开启）"
        case .menuEnableSystemProxy: return "开启系统代理"
        case .menuTunActive: return "TUN 模式（已开启）"
        case .menuEnableTun: return "开启 TUN 模式"
        case .menuTunInstallHint: return "TUN 模式（需先在设置中安装 Helper）"
        case .menuRoutingModeFormat: return "路由模式：%@"
        case .menuSyncSubscription: return "同步最新订阅"
        case .menuFavoriteNodes: return "收藏节点"
        case .menuQuickNodeFormat: return "快速切换（%@）"
        case .menuStopKernel: return "停止 Mihomo 内核"
        case .menuStartKernel: return "启动 Mihomo 内核"
        case .menuOpenWindow: return "打开 Aurelix 主窗口"
        }
    }

    static func en(_ key: I18nKey) -> String {
        switch key {
        // Common
        case .languageSystem: return "System"
        case .languageToggleShort: return "中文"
        case .refresh: return "Refresh"
        case .apply: return "Apply"
        case .copy: return "Copy"
        case .copied: return "Copied"
        case .clear: return "Clear"
        case .pause: return "Pause"
        case .resume: return "Resume"
        case .delete: return "Delete"
        case .revoke: return "Revoke"
        case .closeAll: return "Close All"
        case .signOut: return "Sign Out"
        case .updateRequiredPrefix: return "Update Required"
        case .recoveredProxyNotice: return "Recovered system proxy settings from a previous unexpected exit."

        // Navigation & Sidebar
        case .navOverview: return "Overview"
        case .navProxies: return "Proxies"
        case .navConnections: return "Connections"
        case .navLogs: return "Logs"
        case .navSettings: return "Settings"
        case .statusTunProtected: return "TUN Protected"
        case .statusProxyActive: return "Proxy Active"
        case .statusKernelReady: return "Kernel Ready"
        case .statusDisconnected: return "Disconnected"

        // Login
        case .loginSubtitle: return "Sign in to your Aurelix account to sync subscriptions and connect."
        case .loginEmailLabel: return "EMAIL"
        case .loginEmailPlaceholder: return "you@example.com"
        case .loginPasswordLabel: return "PASSWORD"
        case .loginSignIn: return "Sign In"
        case .loginSigningIn: return "Signing In…"
        case .loginOrDivider: return "OR"
        case .loginFooterDevicePrefix: return "Device"

        // Overview & Kernel Status
        case .overviewNotConnected: return "Not Connected"
        case .overviewOnlineBadge: return "ONLINE"
        case .overviewIdleBadge: return "IDLE"
        case .overviewConnect: return "Connect"
        case .overviewDisconnect: return "Disconnect"
        case .lifecycleStopped: return "Stopped"
        case .lifecycleStarting: return "Starting…"
        case .lifecycleRunningFormat: return "Running (%@, %@)"
        case .lifecycleReloading: return "Reloading…"
        case .lifecycleStopping: return "Stopping…"
        case .lifecycleFailedPrefix: return "Failed"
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
        case .planSectionTitle: return "PLAN"
        case .planCountFormat: return "%d Plans"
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
        case .planUsedFormat: return "Used %@ / %@"
        case .planRemainingFormat: return "Remaining %@"
        case .planStateActive: return "ACTIVE"
        case .planStatePreparing: return "PREPARING"
        case .planStateLimited: return "LIMITED"
        case .planStatePaused: return "PAUSED"
        case .planStateExpired: return "EXPIRED"
        case .planStateCancelled: return "CANCELLED"

        // Proxies
        case .proxiesSearchPlaceholder: return "Filter nodes…"
        case .proxiesTestGroup: return "Test Group"
        case .proxiesTesting: return "Testing…"
        case .proxiesEmptyKernelTitle: return "Kernel Not Running"
        case .proxiesEmptyKernelSubtitle: return "Sync your plan and connect from Overview to inspect proxy groups and switch nodes."
        case .proxiesEmptyGroupsTitle: return "No Proxy Groups"
        case .proxiesEmptyGroupsSubtitle: return "Click Sync & Apply on Overview to download your subscription configuration."
        case .proxiesPing: return "Ping"
        case .proxiesTimeout: return "Timeout"
        case .proxiesPinFavoriteHelp: return "Pin to Menu Bar favorites"
        case .proxiesUnpinFavoriteHelp: return "Remove from Menu Bar favorites"
        case .proxiesTestNodeHelp: return "Test latency for this node"

        // Connections
        case .connectionsDownloadLabel: return "DOWNLOAD"
        case .connectionsUploadLabel: return "UPLOAD"
        case .connectionsTotalDownFormat: return "Total ↓ %@"
        case .connectionsTotalUpFormat: return "Total ↑ %@"
        case .connectionsActiveCountFormat: return "Active %d"
        case .connectionsSearchPlaceholder: return "Search host, IP, process, or rule…"
        case .connectionsEmptyKernelTitle: return "Kernel Not Running"
        case .connectionsEmptyKernelSubtitle: return "Connect to monitor live throughput and active outbound connections."
        case .connectionsEmptyActiveTitle: return "No Active Connections"
        case .connectionsEmptyActiveSubtitle: return "Outbound traffic routed through Mihomo will appear here in real time."
        case .connectionsEmptySearchTitle: return "No Matching Connections"
        case .connectionsEmptySearchSubtitle: return "Try clearing your search filter."
        case .connectionsCloseHelp: return "Close connection"

        // Logs
        case .logsFilterAll: return "All"
        case .logsFilterError: return "Error"
        case .logsFilterWarning: return "Warning"
        case .logsFilterInfo: return "Info"
        case .logsFilterDebug: return "Debug"
        case .logsFilterKernel: return "Kernel"
        case .logsSearchPlaceholder: return "Search logs…"
        case .logsEmptyTitle: return "No Logs Yet"
        case .logsEmptySubtitle: return "Kernel and application events will stream here."
        case .logsEmptySearchTitle: return "No Matching Logs"
        case .logsEmptySearchSubtitle: return "Try another level filter or clear your search."

        // Settings
        case .settingsGeneralSection: return "GENERAL & KERNEL"
        case .settingsLanguageTitle: return "Language"
        case .settingsLanguageSubtitle: return "Switch between Chinese, English, or follow macOS system language."
        case .settingsAppearanceTitle: return "Appearance"
        case .settingsAppearanceSubtitle: return "Vantage Dark aligns with the Aurelix Web portal."
        case .appearanceDark: return "Vantage Dark"
        case .appearanceSystem: return "System"
        case .appearanceLight: return "Light"
        case .settingsLaunchAtLoginTitle: return "Launch at Login"
        case .settingsLaunchAtLoginSubtitle: return "Automatically start Aurelix when you sign in to macOS."
        case .settingsMixedPortTitle: return "Mixed Proxy Port"
        case .settingsMixedPortSubtitle: return "Local HTTP/HTTPS/SOCKS5 loopback listener port."
        case .settingsAllowLanTitle: return "Allow LAN Connections"
        case .settingsAllowLanSubtitle: return "Accept proxy connections from other devices on your local network."
        case .settingsLogLevelTitle: return "Kernel Log Level"
        case .settingsLogLevelSubtitle: return "Controls Mihomo log verbosity streamed to the Logs view."
        case .settingsTunSection: return "TUN MODE (PRIVILEGED HELPER)"
        case .settingsTunToggleTitle: return "Enable TUN Mode (utun)"
        case .settingsTunToggleSubtitle: return "Routes all system TCP/UDP traffic via Mihomo's virtual interface."
        case .settingsHelperDaemonFormat: return "Helper Daemon (%@)"
        case .settingsHelperDaemonSubtitle: return "One-time authorization via SMAppService. System Proxy works without installing the Helper."
        case .settingsHelperInstall: return "Install Helper"
        case .settingsHelperUninstall: return "Uninstall"
        case .settingsHelperOpenSystemSettings: return "Open System Settings"
        case .helperStateNotRegistered: return "Not Installed"
        case .helperStateEnabled: return "Installed & Active"
        case .helperStateRequiresApproval: return "Requires Approval in System Settings"
        case .helperStateNotFound: return "Helper Plist Not Bundled"
        case .settingsAccountDeviceSection: return "ACCOUNT & DEVICE"
        case .settingsHWIDTitle: return "Hardware ID (HWID)"
        case .settingsBoundDevicesTitle: return "Bound Devices"
        case .settingsThisMacSuffix: return " (This Mac)"
        case .settingsLastSeenFormat: return "Last seen %@"
        case .settingsSignedInAsFormat: return "Signed in as %@"
        case .settingsUpdatesSection: return "UPDATES & DIAGNOSTICS"
        case .settingsAutoUpdatesTitle: return "Automatically Check for Updates"
        case .settingsAutoUpdatesSubtitle: return "Powered by Sparkle 2."
        case .settingsVersionFormat: return "Version %@  •  Contract v%@"
        case .settingsCheckUpdates: return "Check for Updates"
        case .settingsOpenDataFolder: return "Open Data Folder"

        // MenuBarExtra
        case .menuSignInRequired: return "Aurelix • Sign in required"
        case .menuSignInAction: return "Sign In…"
        case .menuCheckUpdates: return "Check for Updates…"
        case .menuQuit: return "Quit Aurelix"
        case .menuPlanPrefix: return "Plan"
        case .menuSystemProxyActive: return "System Proxy (Active)"
        case .menuEnableSystemProxy: return "Enable System Proxy"
        case .menuTunActive: return "TUN Mode (Active)"
        case .menuEnableTun: return "Enable TUN Mode"
        case .menuTunInstallHint: return "TUN Mode (Install Helper in Settings)"
        case .menuRoutingModeFormat: return "Routing Mode: %@"
        case .menuSyncSubscription: return "Sync Subscription"
        case .menuFavoriteNodes: return "Favorite Nodes"
        case .menuQuickNodeFormat: return "Quick Node (%@)"
        case .menuStopKernel: return "Stop Mihomo Kernel"
        case .menuStartKernel: return "Start Mihomo Kernel"
        case .menuOpenWindow: return "Open Aurelix Window"
        }
    }
}
