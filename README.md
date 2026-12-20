# XiaoMi HomeBridge

一个用于小米 / Redmi 电视的**桌面转发桥**：让第三方桌面（如 HaloTV）能够绕过小米固件的第三方桌面白名单限制，成为开机和 Home 键真正进入的桌面。

已在 **小米 MiTV-MFTP0 / Android 9** 上实测：安装后按 Home 键 3/3 进入 HaloTV，且**无需禁用系统原生桌面（PatchWall）**。

> 这是社区方案的本地实现，非任何桌面应用的官方组件。使用前请阅读[风险提示](#风险提示)。

---

## 快速开始

### 适用条件

- 小米 / Redmi 电视，Android 系统（非 Tizen / webOS / VIDAA）
- 已开启 ADB 调试并通过网络授权
- 目标桌面（如 HaloTV）已安装且可正常打开
- 已知限制：借用 `com.ts.launcher` 包名，依赖小米固件白名单，见[原理](#原理)

### 安装

```bash
# 1. 安装转发桥
adb connect <电视IP>:5555
adb install -r HaloTV-Bridge-v1.apk

# 2. 确认安装成功（有路径输出即成功）
adb shell pm path com.ts.launcher

# 3. 设为默认桌面
adb shell cmd package set-home-activity com.ts.launcher/.HomeActivity

# 4. 验证解析结果（应输出 com.ts.launcher/.HomeActivity）
adb shell cmd package resolve-activity --brief \
  -a android.intent.action.MAIN -c android.intent.category.HOME
```

完成。按 Home 键即可进入目标桌面（默认指向 HaloTV）。

**首次使用注意**：包内预编译 APK 使用仓库自带的自签名密钥。若之前装过其他签名的桥，需先卸载再装。

### 验证

- 按遥控器 Home 键，应进入目标桌面
- 连续按 3 次确认稳定
- 建议再手动验证冷启动（关机断电再开机）和待机唤醒

### 回退

```bash
# 恢复小米原生桌面（当前方案无需执行，保留备用）
adb shell pm enable --user 0 com.mitv.tvhome
# 卸载转发桥
adb shell pm uninstall com.ts.launcher
```

卸载桥不影响目标桌面本身。

---

## 原理

小米 CN 固件在 HOME 解析阶段会按**包名白名单**过滤第三方桌面候选。即使 `set-home-activity` 返回 `Success`，不在白名单内的桌面仍会被丢弃，Home 键依然回到 PatchWall 或 FallbackHome。

- 白名单文件：`/data/system/mitv_security_center.xml`
- 限制位：`persist.appcontrol_w_mask` 的 `0x004` 位（第三方桌面）
- 白名单内的包名包括 `com.ts.launcher`、`com.thunderstone.idun`、`com.bytv.launcher` 等

本方案的桥使用白名单内的 `com.ts.launcher` 作为包名，只有一个无界面的 HOME Activity：被系统拉起后启动目标桌面（`app.orchard.tv.MainActivity`），然后 `finish()` 退出。**目标桌面本身无需在白名单内，包名也不用改。**

### 为什么不用守护服务

社区常见的另一种方案是靠无障碍守护服务"事后抢回"桌面，但存在明显短板：Home 键会先闪一下原桌面、待机唤醒后固件可能强停应用并清空无障碍授权，导致守护失效。本方案让系统直接把桥解析为默认桌面，不依赖守护，因此更稳定。

---

## 实测记录

2026-12-20 在 **MiTV-MFTP0 / Android 9 / HaloTV 5.0 标准版** 上验证：

| 步骤 | 结果 |
|---|---|
| `adb install -r` | Success |
| `pm path com.ts.launcher` | 有路径输出 |
| `cmd package set-home-activity com.ts.launcher/.HomeActivity` | Success |
| `resolve-activity -c HOME -a MAIN` | `com.ts.launcher/.HomeActivity` |
| Home 键 ×3 | 3/3 进入 HaloTV |
| 是否需停用 PatchWall | **否**，保持启用即可 |

**尚未验证**：冷启动（关机断电再开机）与待机唤醒后的表现。ADB over TCP 在重启后会断开，需手动确认。

---

## 项目结构

```
.
├── AndroidManifest.xml                 # 清单：com.ts.launcher，HOME 入口
├── src/com/ts/launcher/HomeActivity.java  # 转发逻辑
├── HaloTV-Bridge-v1.apk                # 预编译 APK
├── build.sh                            # 一键构建脚本
├── .gitignore                          # 排除密钥与中间产物
└── README.md
```

签名密钥 `build/bridge.jks` 不随仓库发布，首次构建由 `build.sh` 自动生成。密钥丢失将无法覆盖安装已装桥的设备，需先卸载旧桥。

---

## 构建

### 环境要求

- Android SDK：build-tools 36.0.0（aapt2 / d8 / apksigner / zipalign）、platform android-36
- JDK 17
- 设置 `ANDROID_SDK_ROOT` 指向 SDK 根目录（脚本默认回退到常见路径）

### 命令

```bash
export ANDROID_SDK_ROOT=/path/to/android-sdk
./build.sh [输出APK路径]
```

脚本会依次执行 aapt2 link → javac → d8 → 打包 dex → zipalign → apksigner，并生成签名密钥（如不存在）。

### 预编译 APK

| 项目 | 值 |
|---|---|
| 包名 | `com.ts.launcher` |
| minSdk / targetSdk | 26 / 34 |
| 入口 | `MAIN` + `HOME` + `DEFAULT` |
| 签名 | v2 + v3，自签名 |
| 大小 | 8.4 KB |
| SHA-256 | `90cab23718fc9227d43a773475b1f5b2c5b535fe9d4272733ae7c9c3dd8de51a` |

该校验值对应仓库中的 `HaloTV-Bridge-v1.apk`。用 `build.sh` 重新构建的 APK 因签名密钥不同，校验值会变化。

---

## 换用其他桌面

桥是通用的包名转发器，改 `HomeActivity.java` 里两个常量即可指向其他桌面：

```java
private static final String TARGET_PKG = "app.halotv.launcher";
private static final String TARGET_CLS = "app.orchard.tv.MainActivity";
```

步骤：

1. 查询目标桌面的包名和主 Activity：
   ```bash
   adb shell pm list packages | grep -i launcher
   adb shell cmd package resolve-activity --brief \
     -a android.intent.action.MAIN -c android.intent.category.LAUNCHER <包名>
   ```
2. 修改 `TARGET_PKG` / `TARGET_CLS`
3. 运行 `./build.sh` 重新构建
4. 用同一密钥覆盖安装（密钥不变可直接覆盖）

注意：一次只能指向一个桌面；目标桌面必须已安装且主 Activity 可启动；切换桌面需重新编译。

---

## 风险提示

- 借用 `com.ts.launcher` 包名可能与其他应用冲突，涉及签名和后续升级问题
- 白名单由小米云控 / 安全中心维护，可能在固件更新后失效
- 冷启动和待机唤醒的稳定性尚未验证，不同机型 / 固件版本表现可能不同
- 本方案不修改系统应用，回退简单；但仍建议在了解风险后使用
- 原项目作者明确指出：借用包名不能视为所有小米电视的通用方案

---

## 相关案例

- [Null9797/halo-tv #164](https://github.com/Null9797/halo-tv/issues/164) — 小米 CN 固件白名单机制与转发桥方案（本方案来源）
- [#129](https://github.com/Null9797/halo-tv/issues/129) — 建议提供 `com.ts.launcher` 特别版
- [#107](https://github.com/Null9797/halo-tv/issues/107) — Home 键闪现原桌面
- [#120](https://github.com/Null9797/halo-tv/issues/120) — 待机触发 force-stop 清空无障碍授权
- [#192](https://github.com/Null9797/halo-tv/issues/192) — 待机唤醒后守护被移除
- [#101](https://github.com/Null9797/halo-tv/issues/101) — 冷启动黑屏

---

*2026-12-20*
