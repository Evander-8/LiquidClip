# Views/
> L2 | Parent: ../../../GEMINI.md

成员清单
Inspectors/ - 按 ClipType 拆分的多格式内容检查器子模块 (5 个检查器文件)
Settings/ - 分栏偏好设置子页与共享卡片组件 (5 个设置模块文件)
AboutView.swift: 可复用的液态玻璃关于界面，提供 Hero 信息、交互式更新检测、架构微卡片与诊断信息复制
ClipDetailView.swift: 右侧内容检查器路由容器，负责顶部粘贴/纯文本/复制/分组/收藏工具栏与分发渲染
ClipRowView.swift: 左侧历史列表行视图，支持 Equatable 精确比对、异步缩略图、双击粘贴与列表拖拽
ExcludedAppsSettingsSection.swift: 忽略应用可视化管理组件，支持从运行中应用一键添加或手动输入 Bundle ID
GlassComponents.swift: 通用液态玻璃基础组件，包含应用/文件图标缓存、键盘角标、聚焦搜索框、悬浮按钮与 FlowLayout 自动换行布局
MainWindowView.swift: 主窗口根视图，兼容 macOS 26/27 原生 Liquid Glass 面板宿主、剪贴板权限拒绝横幅、绑定 MainWindowViewModel 缓存派生数据
NewGroupModal.swift: 自定义分组新建与编辑弹窗，提供名称输入与 21 款 SF Symbol 图标网格选择器
SettingsView.swift: macOS 分栏导航式偏好设置中心，集成侧边栏 Tab、按需权限轮询与各分栏子页
VisualEffectView.swift: 视觉材质层，提供 macOS 26+ 原生 NSGlassEffectView 宿主、adaptiveModalSurface/adaptiveGlassCapsule、深浅色自适应描边与 macOS 14–15 降级桥接

[PROTOCOL]: Update this header on change, then check GEMINI.md
