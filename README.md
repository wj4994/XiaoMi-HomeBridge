# HaloTV 小米电视转发桥 — 诊断与构建总结

## 问题背景

用户的电视安装了 HaloTV 后，**开机/按 Home 键始终无法自动进入该桌面**，总是回到小米原生桌面。

目标是通过 ADB 诊断找到根因，并尝试社区提出的"转发桥"方案（`com.ts.launcher` 包名绕过小米固件白名单）解决。

---

## 一、设备与软件状态

| 项目 | 实测值 |
|---|---|
| 电视型号 | 小米 MiTV-MFTP0 |
| 系统 | Android 9 / SDK 28 |
| ADB 地址 | `192.168.31.115:5555`（无线调试，已授权本机） |
| HaloTV 版本 | 标准版 5.0（versionCode 421），非最新 5.1（438） |
| 包名 | `app.halotv.launcher` |
| 系统默认桌面 | `com.mitv.tvhome/.MainActivityUserMode`（小米原生桌面 / PatchWall） |

---

## 二、诊断过程与发现

### 2.1 权限与组件检查（均正常）

- 无障碍守护服务 `HomeGuardService`：**已登记 + 已实际绑定**
- 关键权限：`WRITE_SECURE_SETTINGS`、`SYSTEM_ALERT_WINDOW`、`GET_USAGE_STATS` 均已授予
- 开机广播接收器 `BootReceiver` 已注册，`RECEIVE_BOOT_COMPLETED` 已授予
- 无旧包 `app.orchard.tv` 残留，`boot_app_componentname` 为 null
- HaloTV 本身可正常启动（直接 `am start` 验证通过）

### 2.2 关键验证

1. **按 Home 键实测**：系统直接回到 `com.mitv.tvhome/.MainActivityUserMode`，未进入 HaloTV。
2. **设置默认桌面失败**：
   - `cmd package set-home-activity app.halotv.launcher/app.orchard.tv.MainActivity` → 返回 `Success`
   - 旧版 `pm set-home-activity` → 同样返回 `Success`
   - 但 `resolve-activity` 仍指向小米桌面，设置被固件覆盖。
3. **官方诊断工具确认**：项目自带的 `halo_guard.py` 输出显示系统默认 HOME 为小米桌面，守护"无法确认绑定"（固件不提供标准诊断格式）。

### 2.3 根因

**小米 CN 固件在 HOME 解析阶段按包名白名单过滤第三方桌面。**

- 白名单文件 `/data/system/mitv_security_center.xml` 存在（39227 字节，ADB shell 无权读取内容）
- `persist.appcontrol_w_mask` 未设置 → 默认 `-1` → 所有限制位生效（`0x004` 为第三方桌面限制位）
- `query-activities` 显示 HOME 候选里**有 HaloTV**，但 `resolve-activity` 仍返回小米桌面 → 白名单过滤的典型特征
- `app.halotv.launcher` 不在白名单内，`com.ts.launcher` 在白名单内

所以命令显示 Success 但无效，不是权限问题，是固件按包名过滤掉了。

---

## 三、相关社区案例

| Issue | 机型 / 系统 | 核心问题 |
|---|---|---|
| [#164](https://github.com/Null9797/halo-tv/issues/164) | Xiaomi S75 Mini LED / MiTV-MFTR0，Android 14 | 白名单机制根因分析 + `com.ts.launcher` 转发桥方案 |
| [#129](https://github.com/Null9797/halo-tv/issues/129) | Redmi X55 2025 | 建议提供 `com.ts.launcher` 特别版 |
| [#107](https://github.com/Null9797/halo-tv/issues/107) | MiTV-MFTR0，Android 14 | Home 键先闪小米桌面 0.25 秒再回 HaloTV |
| [#120](https://github.com/Null9797/halo-tv/issues/120) | Redmi X55 2026 / MiTV-MFTR0，HyperOS 4.0.1.0 | 待机触发 `killAllThirdApp`，清空无障碍授权，守护失效 |
| [#192](https://github.com/Null9797/halo-tv/issues/192) | 红米 A Pro 65 / MiTV-ASSU0，Android 14 | 待机唤醒后守护被移除 |
| [#101](https://github.com/Null9797/halo-tv/issues/101) | MiTV_ASTR0，Android 11 | 冷启动后黑屏，需手动按 Home |

**注意**：你的机型 `MiTV-MFTP0 / Android 9` 在仓库中没有精确匹配案例，最接近的是 `MFTR0` 系列（Android 14）。白名单机制是否完全一致只能实测验证。

项目作者在项目 Issue #164 下回应：借用其他应用包名涉及冲突、签名和升级问题，不能当成所有小米电视的通用方案。

---

## 四、转发桥方案

### 4.1 原理

构建一个包名为 `com.ts.launcher`（在小米白名单内）的极小 APK，只有一个无界面的 HOME Activity：
启动时拉起 HaloTV 的 `app.orchard.tv.MainActivity`，然后 `finish()` 退出。HaloTV 自身包名不变，照常升级。

### 4.2 项目结构

```
/Users/wj/Project/HaloTV-Bridge/
├── AndroidManifest.xml              # 清单：包名 com.ts.launcher，HOME + DEFAULT 入口
├── src/com/ts/launcher/
│   └── HomeActivity.java             # 源码：拉起 HaloTV 后退出
├── HaloTV-Bridge-v1.apk              # 最终产物（8.4 KB）
├── HaloTV-Bridge-v1.apk              # 最终产物
├── build.sh                          # 构建脚本（含密钥生成步骤）
└── build/                            # 构建中间产物（已 gitignore，不上传）
    ├── bridge.jks                    # 自签名密钥（本地生成，严禁提交）
    ├── classes/                      # Javac 编译产物
    ├── dex/classes.dex               # D8 转换产物
    └── gen/                          # aapt2 生成的 R.java
```

**签名密钥不随仓库发布。** 首次构建时 `build.sh` 会生成 `build/bridge.jks`（storepass/keypass 在脚本中可自行修改）。若丢失密钥，将无法覆盖安装已装桥的设备，需先卸载旧桥再装新签名的包。

### 4.3 构建环境

| 工具 | 路径 / 版本 |
|---|---|
| Android SDK | `/Users/wj/DevelopTools/android-sdk` |
| build-tools | 36.0.0（aapt2 2.20 / d8 8.10.9 / apksigner 0.9 / zipalign） |
| platform | android-36（`android.jar`） |
| JDK | 17.0.20.1（Temurin） |

Kotlin 编译器未安装；当前 Java 版本已足够简单可靠，未采用 Kotlin。

### 4.4 APK 验证结果

| 检查项 | 结果 |
|---|---|
| 包名 | `com.ts.launcher` ✅ |
| 版本 | minSdk 26 / targetSdk 34（电视 Android 9 满足）✅ |
| HOME 入口 | `MAIN` + `HOME` + `DEFAULT` intent-filter ✅ |
| 目标组件 | DEX 内确认 `app.halotv.launcher` / `app.orchard.tv.MainActivity` ✅ |
| 签名 | v2 + v3 有效，自签名证书 ✅ |
| 大小 | 8.4 KB ✅ |
| SHA-256 | `90cab23718fc9227d43a773475b1f5b2c5b535fe9d4272733ae7c9c3dd8de51a` |

---

## 五、安装与验证（✅ 已执行，测试通过）

2026-12-20 在 MiTV-MFTP0 / Android 9 上实测：

| 步骤 | 命令 | 结果 |
|---|---|---|
| 1. 安装桥 | `adb install -r HaloTV-Bridge-v1.apk` | Success ✅ |
| 2. 确认安装 | `pm path com.ts.launcher` | `/data/app/com.ts.launcher-.../base.apk` ✅ |
| 3. 设为默认桌面 | `cmd package set-home-activity com.ts.launcher/.HomeActivity` | Success ✅ |
| 4. 验证解析 | `resolve-activity -c HOME -a MAIN` | **`com.ts.launcher/.HomeActivity`** ✅ |
| 5. Home 键实测 | `input keyevent KEYCODE_HOME` ×3 | **3/3 进入 `app.halotv.launcher/app.orchard.tv.MainActivity`** ✅ |

**关键发现：无需停用 PatchWall。** 桥设为默认桌面后，Home 键已能稳定进入 HaloTV，`com.mitv.tvhome` 保持启用状态。这比 #164 原帖的方案更简单、更安全——不用改系统应用，回退风险更小。

### 待用户手动验证

- **冷启动（关机断电再开机）**：ADB over TCP 在重启后会断开，无法远程验证，需用户手动重启电视确认是否自动进入 HaloTV
- **待机唤醒**：遥控器待机再唤醒的场景（社区案例 #120/#192 在此场景有守护失效问题，但本方案不依赖守护，理论上不受影响）

### 回退方案

```bash
pm enable --user 0 com.mitv.tvhome
pm uninstall com.ts.launcher
```

先启用 PatchWall 再卸载桥，顺序不要反。回退不影响 HaloTV 本身。

---

## 六、风险提示

- 这是社区网友方案，非项目作者提供的正式版本
- 白名单由小米云控/安全中心维护，可能被移除
- 重启后稳定性未验证（#164 原帖受限于 ADB over TCP 重启关闭，未能验证）
- 借用 `com.ts.launcher` 包名与其他应用存在冲突、签名和升级隐患
- 你的 Android 9 固件与案例中的 Android 14 不同，白名单机制可能不一致

---

## 七、方案通用性

转发桥本质上是一个**通用的包名转发器**：`com.ts.launcher` 只是借用来通过小米白名单的壳，真正启动哪个桌面由代码里的两个常量决定：

```java
private static final String TARGET_PKG = "app.halotv.launcher";
private static final String TARGET_CLS = "app.orchard.tv.MainActivity";
```

因此后续安装其他桌面（当贝桌面、乐播桌面等）时，**无需重新找方案，只需改这两个常量重新编译**，包名 `com.ts.launcher` 保持不变（这才是绕过白名单的关键）。

### 换目标桌面的步骤

1. 先确认目标桌面的包名和主 Activity：
   ```bash
   adb shell pm list packages | grep -i launcher
   adb shell cmd package resolve-activity --brief -a android.intent.action.MAIN -c android.intent.category.LAUNCHER <包名>
   ```
2. 修改 `src/com/ts/launcher/HomeActivity.java` 里的 `TARGET_PKG` / `TARGET_CLS`
3. 重新执行构建（aapt2 → javac → d8 → zipalign → apksigner）
4. 覆盖安装桥 APK（签名密钥不变，可直接覆盖）

### 注意

- **一次只能指向一个目标桌面**。桥是单入口转发，想在不同桌面间切换，要么重新编译，要么装多个不同包名的桥（但只有白名单内的包名有效）
- 目标桌面必须已安装且主 Activity 可正常启动，否则桥拉起后会直接退出，表现为黑屏或闪一下回原桌面
- 不同桌面的包名未必在小米白名单内——但本方案里**只需要桥的包名**在白名单内，目标桌面本身不需要
- 每次换桌面都要重新编译签名，建议保留 `build/bridge.jks` 和构建脚本，签名密钥丢失会导致无法覆盖安装

---

*文档生成时间：2026-12-20*
