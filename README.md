# MantaSFTP

> Native macOS SFTP client. MIT. libssh2. Crafted with care.

MantaSFTP 是一个 macOS 原生的 SFTP 客户端,用 SwiftUI + AppKit 构建,传输引擎基于进程内静态链接的 libssh2。

目标不是做一个功能最全的传输工具,而是做一个**第一眼就能感受到用心、每次操作都流畅自然**的 SFTP 客户端——克制原生的视觉,精致而不张扬的动效,稳定不丢不卡的传输引擎。

## 为什么再做一个 SFTP 客户端

| | Cyberduck | FileZilla | Transmit | termo | **MantaSFTP** |
|---|---|---|---|---|---|
| 原生度 | Java + 桥接 | wxWidgets 非原生 | 原生 Swift/AppKit | 原生 SwiftUI | **原生 SwiftUI** |
| 开源 | GPL-3 | GPL-3 | 闭源 | 非商业 | **MIT** |
| 引擎 | sshj (Java) | PuTTY 代码 | 闭源 | libssh2 进程内 | **libssh2 进程内** |

开源生态里,一个「SwiftUI + MIT + 沙盒公证 + libssh2 进程内」的 SFTP 客户端目前没有直接对标者。这是 MantaSFTP 的起点。

## 状态

🚧 早期开发中,首版尚未发布。

### 首版范围(M1–M6)

- ✅ M1 仓库与项目骨架
- ⬜ M2 传输引擎可跑通(libssh2 桥接 + SFTP connect/list/upload/download)
- ⬜ M3 最小可用 UI(连接表单 + Table 浏览 + 手动传输 + 进度)
- ⬜ M4 传输引擎做扎实(断点续传 + 暂停/恢复/取消 + 并发队列 + Keychain + host key 校验)
- ✅ M5 动效打磨(进度节流采样 + 转场 + 拖拽反馈 + 错误 toast)
- ✅ M6 打磨发布(图标 + 公证 + Sparkle 更新 + v0.1 tag)

### 首版只做

- SFTP 浏览 + 上传/下载 + 断点续传 + 暂停/恢复 + Keychain 集成 + 精致动效 + Sparkle 自动更新

### 已发布

**v0.1.0** - 首个发布版本。GitHub Release 下载,Developer ID 公证,Sparkle 自动更新。

### 明确不做(留到 v2+)

- FTP / FTPS(通过 `RemoteFilesystem` 协议抽象预留扩展点)
- WebDAV / S3 / 云存储
- 远程就地编辑
- SSH 终端(可复用连接池)
- 同步功能

## 技术栈

| 层 | 选型 | 理由 |
|---|---|---|
| 传输引擎 | libssh2(静态链接,BSD-3)+ OpenSSL 后端 | 活跃维护、BSD 友好、SFTP 功能完整含断点续传、可静态进 App 满足沙盒 |
| Swift 封装 | 自写 async/await 薄封装,串行 `DispatchQueue` + `CheckedContinuation` | libssh2 单会话非线程安全;不依赖任何已停维护的第三方 Swift SSH 库 |
| UI 主体 | SwiftUI(`Table`/`List` + `@Observable`,macOS 14+) | 现代原生,覆盖 80% 场景 |
| AppKit 互操作 | file-promise 拖拽 / 菜单栏 / 大列表兜底 | SwiftUI 在这些点力有不逮 |
| License | MIT | 与 libssh2(BSD)/OpenSSL(Apache-2.0)兼容 |

## 架构

四层,自下而上:

```
┌─────────────────────────────────────────────┐
│  UI 层      SwiftUI + AppKit 互操作          │  动效 / 浏览 / 传输面板
├─────────────────────────────────────────────┤
│  传输层     TransferJob 状态机 + 并发队列     │  断点续传 / 暂停恢复 / 节流采样
├─────────────────────────────────────────────┤
│  引擎层     SFTPSession + 连接池 + 协议抽象   │  libssh2 桥接 / host key 校验
├─────────────────────────────────────────────┤
│  Vendor     libssh2.xcframework + OpenSSL    │  静态链接,零运行时依赖
└─────────────────────────────────────────────┘
```

- **引擎层**无 UI 依赖,可独立测试。
- **`RemoteFilesystem` 协议**首版只有 SFTP 实现,但接口已抽象——v2 加 FTP/FTPS 不动 UI 层。

## 项目结构

```
MantaSFTP/
├── MantaSFTP/
│   ├── App/                # @main、全局状态
│   ├── Core/
│   │   ├── Engine/         # libssh2 桥接、SFTP 会话、连接池、协议抽象
│   │   ├── Transfer/       # 传输状态机、并发队列、续传 token、进度节流
│   │   └── Models/         # 连接配置、远程条目、凭据
│   ├── Features/           # 连接管理 / 浏览 / 传输面板 / 编辑器(v2)
│   ├── UI/                 # 主题、动效常量、自定义组件
│   ├── Resources/          # Assets
│   └── Vendor/             # libssh2.xcframework
└── Scripts/
    └── build-libssh2.sh    # 编译 libssh2 + OpenSSL -> xcframework
```

## 开发

需要 macOS 14+、Xcode 15+、Swift 6。

```bash
# 首次需构建 libssh2 静态库(进入 Vendor/)
./Scripts/build-libssh2.sh

open MantaSFTP.xcodeproj
```

## 路线图

- **v0.1** SFTP 浏览 + 上传/下载 + 断点续传 + 精致动效
- **v0.2** SSH 终端(复用连接池)
- **v0.3** 远程就地编辑
- **v1.0** FTP/FTPS 支持 + 同步 + 公证发布

## License

MIT © Zhang Tao
