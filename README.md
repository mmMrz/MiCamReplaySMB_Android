# 米家回看 · Android

小米摄像头把录像持续写进家里的 NAS，但用米家 App 通过 WiFi 回看内存卡很卡，
找“某样东西放哪了”要花很久。

这个 App **直接读 NAS 上的原始录像文件**：内置 SMB2/3 客户端，把 60 秒的片段整片拉到
手机本地缓存后用原生 `video_player` 播放，**不需要开电脑、不经过米家服务器、不上传任何画面**。

## 功能

- 连接页配置 NAS 地址 / 共享名 / 子路径 / 账号，登录后进主界面（底部两个 Tab：回放、设置）
- 摄像头（MAC 目录）选择，默认记住上次选中的那台，首次自动挑有录像的
- 月历选日期（格里显示当天有录像的小时数）→ 24 格小时表 → 进播放
- **整小时一条可拖动轨道**：横轴 0–3600 秒，亮块=已缓存、暗块=待下载、空洞=缺片，
  拖到哪就从哪播，播放跨片段自动衔接，同一片段内拖动直接 seek
- **两级缓存**：磁盘缓存上限 2 GB、按“最久未看”淘汰；进入某小时就在后台静默缓存整小时，
  第二次打开基本秒开（设置页可看占用、可手动清理）
- **横屏全屏**：一键强转或直接转屏；单击隐藏控件、双击左右半屏 ±10 秒、
  左侧竖滑调亮度、右侧竖滑调音量
- 切段不闪黑：新旧播放器双缓冲，新画面就绪后才销毁旧的
- 播放/暂停、±10 秒、上/下一段；音量与亮度提示 HUD

## 技术栈与版本

| 项 | 版本 |
|---|---|
| 语言 | Dart |
| 框架 | Flutter **3.44.4**（stable，Tools Dart **3.12.2**） |
| 目标平台 | **仅 Android**（未配置 iOS / 桌面） |
| Android 构建 | Gradle Kotlin DSL，`compileSdk` / `minSdk` / `targetSdk` 均取 Flutter 默认值；Java/Kotlin 目标 **17** |
| JDK | 21（实测 Microsoft OpenJDK 21） |
| SMB 客户端 | [`dart_smb2`](https://pub.dev/packages/dart_smb2) `^0.1.3`（libsmb2 FFI，支持 SMB2 / 2.1 / 3.x） |
| 播放 | `video_player` `^2.14.1`（Android 走 ExoPlayer / Media3） |
| 其他 | `path_provider` `^2.1.6`、`shared_preferences` `^2.5.6`、`flutter_lints` `^6.0.0` |

应用包名 / namespace：`com.mmrz.micam_replay_mobile`，App 显示名“米家回看”。

## 录像数据的结构

App 不解码、不改名，只按小米摄像头的原始命名规则读：

```
<root>/<MAC>/<YYYYMMDDHH>/<MM>M<SS>S_<EPOCH>.mp4
```

- 第二层是摄像头 **MAC 地址**（12 位十六进制，无分隔符），App 里显示成 `AA:BB:CC:…`
- 第三层 `YYYYMMDDHH` 是**这一小时**的开始（北京时间）
- 文件名里的 `EPOCH`（Unix 秒）是**权威时间**，前缀 `MMMSS`S 只用于展示和交叉校验
- 单片段实测 60 秒整、2560×1440、H.265/HEVC，帧率在 10 / 15 / 20 fps 间跳变，
  因此相邻文件码率可能差十几倍，播放器不能假设参数一致

## 运行

### 环境要求

- Flutter 3.44+（Dart 3.12+），Android SDK + 一台开启 USB 调试的手机
- 首次构建需要联网：`dart_smb2` 会从 GitHub Release 拉取 libsmb2 的 `.so`
  （arm64-v8a / armeabi-v7a / x86_64）

### 调试运行

```bash
flutter pub get
flutter devices          # 确认设备已连上
flutter run -d <device-id>
```

### 单元测试与静态检查

```bash
flutter analyze          # 期望 0 issue
flutter test             # 命名解析 + 轨道落点换算 + 格式化
```

### 打 release APK

```bash
flutter build apk --release --target-platform android-arm64
# 产物：build/app/outputs/flutter-apk/app-release.apk
adb install -r build/app/outputs/flutter-apk/app-release.apk
```

Windows 上也可以直接双击 `build_apk.bat`（自动找 PATH 里的 flutter，打完打开产物目录）。

> 当前 release 用的是 **debug 签名**（`build.gradle.kts` 里 `signingConfig = debug`），
> 自己用没问题；要上架或长期分发请自行配置 keystore。

## 配置

App 内「连接」页需要填 5 个字段，全部只存在手机本地（`SharedPreferences`），**仓库里不含任何默认值**：

| 字段 | 说明 | 示例 |
|---|---|---|
| SMB 地址 | NAS / 路由器的局域网地址 | `192.168.1.10` |
| 共享名 | Samba 共享目录名（支持中文） | `我的移动硬盘` |
| 子路径 | 共享根下存放录像的目录，可留空 | `xiaomi_camera_videos` |
| 用户名 | Samba 账号 | `admin` |
| 密码 | Samba 密码 | — |

要求：

- NAS 必须开启 **SMB2 / SMB2.1 / SMB3**（SMB1 不支持，`dart_smb2` 不支持 SMB1）
- 445 端口要和手机在同一局域网可达；家用路由器上跑 Samba 的共享也能用
- 登录成功后 App 不会退回连接页；退出 App 再进才需要重新登录（参数已预填）

## 缓存

- 位置：App 私有目录下 `micam_cache/<MAC>/<YYYYMMDDHH>/<片段>.mp4`，进程重启仍在
- 上限 **2 GB**，超出按“最久未使用”淘汰到约 1.6 GB；当前正在看的那一小时不会被淘汰
- 进入某小时后台串行预缓存整小时（每次优先补离当前位置最近的一片），
  连续失败 3 次自动停止，避免网络异常时反复重试
- 设置页可查看实际占用并一键清空

## 目录结构

```
lib/
├── naming.dart          # 文件名/小时目录/MAC 解析 + locateInHour（轨道落点换算）
├── format.dart          # 体积、时钟格式化（固定 UTC+8）
├── smb_service.dart     # Smb2Pool 连接、列设备/小时/片段、1MB 分块下载
├── clip_cache.dart      # 磁盘缓存：持久目录、索引、2GB LRU 淘汰、清空
├── connect_page.dart    # 连接参数页 + 错误分类提示
├── home_shell.dart      # 主界面：底部 Tab（回放 / 设置）
├── library_page.dart    # 摄像头选择 + 月历 + 24 格小时表
├── calendar_view.dart   # MonthCalendar / HourGrid
├── hour_track.dart      # 整小时可拖动轨道（CustomPainter）
├── player_page.dart     # 播放编排：双缓冲切段、整小时预缓存、拖动定位、横屏手势
├── settings_page.dart   # 设置：清除缓存 + 当前占用
├── theme.dart           # 暗底 + 薄荷青
└── widgets/
    ├── player_controls.dart
    └── download_overlay.dart

test/
├── naming_test.dart     # 解析规则 + 轨道落点换算
└── format_test.dart     # 体积格式化 + 北京时间时钟
```

## 分支

| 分支 | 用途 |
|---|---|
| `master` | 正式分支，只放可发布版本 |
| `test` | 测试分支，开发完成后推这里验证 |
| `dev` | 开发分支，日常开发都往这里推 |

## 已知限制

- **仅 Android**；且 2K HEVC 依赖机型硬解，弱机型会明显卡顿（可在设备日志里搜
  `c2.qti.hevc.decoder` 之类的解码器名确认）
- 只支持 **SMB2/3**，SMB1 的老 NAS 不支持
- 画面左上角时间戳由摄像头烧录，App 不做时间叠加
- 亮度是“压暗画面”的视觉遮罩，不改系统屏幕亮度；音量调的是播放器音量，
  不联动系统媒体音量（后者需要额外插件 + 权限）
- 视频播放期间按小时缓存整片，一小时最多约 250 MB 流量，NAS 带宽差的场合会慢

## 声明

只读取你自己 NAS 上的文件，不上传、不外传、不做任何云端索引或内容分析。
不会修改、重命名、删除 NAS 上的原始录像。
