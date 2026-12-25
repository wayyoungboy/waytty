# waytty 与 XTerminal 桌面功能对照

对照基线为 waytty 主线 `8701d7f` 加本次工作区改动。连接中心、协议管理、列设置和导入入口参考本机 XTerminal 5.12.18.462。其他页面以文中链接的 XTerminal 公开文档为准，文档可能与本机版本不同。未读取 XTerminal 的连接库、密码或私钥，未使用已保存的服务器验证。

## 连接中心预览

![waytty 中文桌面连接中心，使用示例主机](screenshots/connection-center/connections-desktop-zh.png)

[英文窄窗口](screenshots/connection-center/connections-compact-en.png) · [首次启动的空列表](screenshots/connection-center/connections-first-use-zh.png)

以上截图由 Flutter 界面测试生成，主机、延迟、容量均为测试数据。系统窗口按钮由 macOS 绘制，截图不包含这些按钮。

## SSH 工作区预览

![waytty 桌面 SSH 工作区，使用模拟终端、文件和监控数据](screenshots/ssh-workspace/desktop-zh.png)

本机 XTerminal 当时停在连接中心。SSH 页参考 [XTerminal 官方示例](https://docs.xterminal.cn/assets/images/ssh-terminal-rich-6360d4186823a010039deb8531fc4a9b.png)和 [SSH 设置说明](https://docs.xterminal.cn/settings/ssh/)，按指定布局将文件放在左侧、监控放在右侧，命令栏位于终端下方。图中是 macOS 平台设置下的 Flutter 组件测试画面，使用虚构地址和模拟采样。窗口按钮由系统绘制，图中未展示。

当前发布应用使用 [Flutter 主工程](../crossplatform/app)。[macOS 原生窗口](../crossplatform/app/macos/Runner/MainFlutterWindow.swift)由 Swift 和 AppKit 实现，工作区由 Flutter 渲染。根目录的 [SwiftTerm 原型](../Package.swift)仅供参考。

## 这次能直接用的功能

- 点击左侧分组查看该组和子组，展开后可点选单台主机。重名主机按各自的连接 ID 定位。双击主机或点「连接」发起连接。长按列表行可拖到其他分组。
- 搜索框可切换「当前组」和「全部分组」。输入多个词可同时匹配名称、地址、端口、用户名、分组、备注和标签。勾选表头后，批量连接只处理当前可见结果。
- 点击名称或地址表头轮换升序、降序和默认顺序。拖动表头分隔线调整相邻列。右侧齿轮可隐藏、排序或恢复默认列，协议栏齿轮可调整协议顺序和可见性。偏好保存在本机。
- 地址旁的复制按钮包含端口，IPv6 地址自动加方括号。眼睛按钮隐藏地址列的值和复制按钮。**名称、分组、备注、搜索框和导出的文件仍可能含有地址**，共享屏幕前需检查。
- 延迟只取自已连接的 SSH 会话。打开主机监控后，列表可在本次运行中显示最近一次采集的逻辑核心数、内存总量和根分区容量。离线主机没有延迟数据时显示横线。不会为填满表格主动连接其他服务器。
- 在 SSH 文件工作区，准星按钮单次定位，旁边的双箭头可开启「跟随终端目录」。需要 Shell Integration 提供当前路径。跟随默认关闭，只对当前会话生效。隐藏面板或切换标签后暂停跟随，回来时读取最新目录。

- 文件树和监控可以独立调整宽度、关闭和重开。终端标题栏右端可最大化终端并恢复两边面板。新桌面配置默认使用 Midnight 主题，已有全局或主机主题优先。
- 可输入的终端默认带底部命令栏。恢复会话时沿用原有开关。左侧终端图标控制开关，点击历史命令只填入输入框，回车或发送按钮才提交。分屏开启广播时显示黄色提示，提交目标为当前分屏组中可输入的窗格。
- [右侧监控](MONITORING.md)按会话保存采样和 CPU 视图。Linux 主机可显示系统名称、时区、各核心占用、内存分布、各网卡流量、磁盘读写和进程资源占用。

## 还差哪些功能

| 使用场景 | waytty 目前能做什么 | 与参考产品的差距 |
|---|---|---|
| 从 XTerminal 迁移 | [导入面板](../crossplatform/app/lib/widgets/import_panel.dart)支持 SSH Config、CSV、waytty JSON、PuTTY、MobaXterm、SecureCRT、WinSCP、Ansible、Termius、SSH URI 等 | 本机 XTerminal 还提供文本、JSON、备份导入。未验证其专用导出结构和加密备份兼容性。直接导入前应以脱敏样本核对字段和数量，尤其是分组、跳板和端口 |
| 连接中心与仓库 | 已支持 SSH、Telnet、隧道、串口，顶部提供本地终端、SFTP、工具、全局搜索和设置 | XTerminal 连接中心还可管理 [RDP 和 VNC](https://docs.xterminal.cn/)。waytty 当前[连接入口](../crossplatform/app/lib/providers/session_provider.dart)明确不提供 RDP，VNC 未启用。云端入口用于备份，未提供同等的独立云端仓库和修改仓库密码流程 |
| SSH 中断后继续工作 | 按设置自动重连，支持启动目录、手动重连和会话模板 | [XTerminal SSH 设置](https://docs.xterminal.cn/settings/ssh/)提供重连后尝试恢复断线前目录、本地回显和 rz/sz。waytty 未发现等效的用户入口。预设启动目录和中断前目录可能不同 |
| 管理远程文件 | [SFTP 与文件树](FILE_WORKSPACE.md)支持双栏传输、续传、编辑、权限、目录历史、会话书签和按会话跟随 | [XTerminal 文件浏览器](https://docs.xterminal.cn/sftp/browser/)提供目录书签。waytty 的书签在断开后清空，尚不能跨会话使用，自动跟随也依赖终端上报路径 |
| 重开项目与多个分屏 | 本地 Shell 配置、标签、递归分屏、广播、搜索、录制和部分会话恢复 | [XTerminal 本地工作区](https://docs.xterminal.cn/advanced/local-terminal/)可按项目目录分组管理多个终端。[waytty 的保存逻辑](../crossplatform/app/lib/screens/main_screen.dart)只保存可恢复的可见主机标签，重开时不还原本地终端和完整分屏树 |
| 多设备共用连接和命令 | [账号保险库](CLOUD_ACCOUNT.md)可手动备份和恢复连接，依赖自行配置服务。另有本地命令库、历史和路径建议 | [XTerminal 快速命令](https://docs.xterminal.cn/quick-commands/overview/)支持命令的云端仓库。waytty 未提供等效的跨设备命令同步、自动合并和历史版本 |
| AI 与工具 | 内置流式 AI 对话和本地 MCP，支持自定义模型接口 | [XTerminal 功能概览](https://docs.xterminal.cn/)列有自动协助和手动确认。waytty 的多步诊断、逐步授权、执行后复核仍在[运维助手规划](plans/AI_OPERATIONS_ASSISTANT.md)中 |
| 笔记 | 主机可保存备注，已有命令片段 | XTerminal 有[独立笔记入口](https://docs.xterminal.cn/advanced/local-terminal/)。waytty 主线在 `2c85b85` 主动移除 Markdown 笔记，本次保留该决定 |

## 后续优先级建议

1. **先让断线和重启后能接着工作。** 保存分屏布局、焦点与各会话目录。验收时重开两个同名主机和一个本地分屏，检查位置、比例、活动窗格和目录是否正确，认证仍按原设置进行。
2. **减少反复输入路径和迁移配置的工作量。** 将会话书签扩展为可按主机保存的目录书签，基于脱敏的 XTerminal 导出样本验证导入。先预览新增、重复和无法识别的记录，再由用户决定是否导入。
3. **单独评估范围较大的能力。** 若主要管理 Windows 或图形桌面，优先重新评估 RDP 和 VNC 的产品范围。若主要使用 SSH，优先实现命令库跨设备同步和 rz/sz。

## 验证入口

[连接中心与桌面宽度测试](../crossplatform/app/test/widgets/connection_center_search_test.dart)覆盖 460 至 1440 像素、选择、筛选、排序、地址隐藏、列设置、宽度与恢复默认、重名主机和容量缓存。[文件工作区测试](../crossplatform/app/test/widgets/terminal_file_workspace_test.dart)覆盖手动定位、会话隔离、后台暂停和恢复。[三栏工作区测试](../crossplatform/app/test/widgets/terminal_workspace_retention_test.dart)覆盖 800 到 1440 像素、调整宽度、最大化与恢复、书签、列表切换、历史填入、命令发送和断线。SSH 与 SFTP 回环测试使用临时本机服务。未对真实远程桌面、云端账号或用户的现有连接做端到端验证。
