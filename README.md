# Redmi 9 (lancelot) BL 解锁 + Magisk Root 完整记录

> 设备：Redmi 9 / 小米 Redmi 9（codename: `lancelot`，型号 `M2004J19C`，SoC MT6768）  
> 记录日期：2026-12-18  
> 结果：**Bootloader 已解锁，Magisk v24.3 Root 成功**

本仓库记录这台 Redmi 9 从 BL 解锁状态确认、mtkclient 备份、Magisk 修补、刷入、踩坑（两次 bootloop 与回滚），到最终用 **Magisk v24.3** 成功 Root 的完整可复现过程。

---

## 1. 最终状态（已验证）

| 项 | 值 |
|---|---|
| 型号 | Redmi 9 (`lancelot`) / `M2004J19C` |
| SoC | MT6768（Helio G80） |
| Android | 10 / SDK 29 / MIUI 12（`V12.0.9.0.QJCCNXM`） |
| 内核 | 4.14.141-perf-gfa55c68 |
| 架构 | arm64-v8a |
| Bootloader | **Unlocked**（`ro.boot.flash.locked=0`，`ro.boot.verifiedbootstate=orange`，`fastboot getvar unlocked` → `unlocked: yes`） |
| Root | **Magisk v24.3 (24300)**，`magiskd` 运行中，`/sbin/su -> ./magisk`，`su -c id` → `uid=0(root)` |
| SELinux | Enforcing（`u:r:magisk:s0` 上下文） |
| 刷入的 boot | 原始 `boot.bin` + Magisk v24.3 官方 `boot_patch.sh` 修补 |
| vbmeta | 使用原始 `vbmeta.bin`，刷入时带 `--disable-verity --disable-verification` |

Root 验证输出：

```text
$ adb -s 8c640ec70406 shell "su -c id"
uid=0(root) gid=0(root) groups=0(root) context=u:r:magisk:s0
```

Magisk App：

```text
package: com.topjohnwu.magisk
versionName=24.3  versionCode=24300
```

> 注意：这台机器上 Magisk App 不能是 APK 内嵌的 stub（`versionName=1.0`），否则会一直提示“需要下载完整版 Magisk”。必须是完整的 `Magisk-v24.3.apk`。

---

## 2. 关键镜像与备份校验

原始分区备份（mtkclient，位于 `~/Desktop/bl/backup/`）：

| 文件 | 大小 | SHA-256 |
|---|---|---|
| `boot.bin` | 64 MiB（67,108,864 B） | `1bbaf98c1c26ac40abe249a3bd210c7485b79b07923343fd5ae7ceb2f7e48b08` |
| `vbmeta.bin` | 8 MiB（8,388,608 B） | `c31acaac584ca5d38f43018dbb477028cea82a6a102a76140da59f179bf0dc52` |

最终可启动的 Magisk v24.3 修补镜像：

| 文件 | 大小 | SHA-256 |
|---|---|---|
| `magisk_patched_v243.img` | 64 MiB | `8394ec08b3fad4ab949129f16fe5d60abdb6f58ac4ad15dd5a153b625390c2a9` |

重建方式：使用官方 `boot_patch.sh` + 参数 `KEEPVERITY=false KEEPFORCEENCRYPT=false PATCHVBMETAFLAG=false RECOVERYMODE=false`，在基于原始 `boot.bin` 的基础上生成。使用 x86_64 版 `magiskboot`（Linux 容器内）或 arm64 版 `magiskboot`（OrbStack 下）生成的结果一致，SHA-256 相同：`8394ec08...`。

> 仓库不提交 64 MiB 的 `*.img` / `*.bin` / `*.apk`（见 `.gitignore`）；用 `scripts/patch-boot.sh` 对同一份 `boot.bin` 重新生成即可得到完全相同的镜像（SHA-256 一致）。

---

## 3. 分区信息

Redmi 9 `lancelot` GPT 中相关分区（`/dev/block/platform/bootdevice/by-name/`）：

| 分区 | 设备节点 | 偏移 | 大小 |
|---|---|---|---|
| boot | `/dev/block/mmcblk0p34` | `0x29a80000` | `0x4000000`（64 MiB） |
| vbmeta | `/dev/block/mmcblk0p6` | `0x05608000` | `0x800000`（8 MiB） |
| vbmeta_system | `/dev/block/mmcblk0p7` | `0x05e08000` | `0x800000` |
| vbmeta_vendor | `/dev/block/mmcblk0p8` | `0x06608000` | `0x800000` |
| recovery | — | `0x00008000` | `0x4000000` |
| dtbo | `/dev/block/mmcblk0p35` | `0x2da80000` | `0x1000000` |

无 A/B 槽位（`fastboot getvar current-slot` 返回 Not found；无 slot_suffix）。

---

## 4. 准备：ADB、Fastboot、mtkclient 与备份

### 4.1 工具

- `adb` / `fastboot`：macOS 上 Android platform-tools（本次使用 `37.0.1`）
- `mtkclient`：MTK BROM 读取与备份（`~/Desktop/bl/mtkclient`）
- 虚拟环境：`~/Desktop/bl/.venv-mtk`
- 设备连接：USB 序列号 `8c640ec70406`（`adb devices`）

### 4.2 确认设备连接

```bash
adb devices
# List of devices attached
# 8c640ec70406	device

adb -s 8c640ec70406 shell getprop ro.product.model
# M2004J19C
adb -s 8c640ec70406 shell getprop ro.product.device
# lancelot
adb -s 8c640ec70406 shell getprop ro.build.version.release
# 10
adb -s 8c640ec70406 shell getprop ro.build.display.id
# V12.0.9.0.QJCCNXM
adb -s 8c640ec70406 shell getprop ro.product.cpu.abi
# arm64-v8a
```

### 4.3 备份原厂分区（强烈建议）

这台机器使用的是 mtkclient 的 BROM 方式备份。完整备份目录中保存了全部分区（boot、vbmeta、super 等）以及 `SHA256SUMS.txt`。

最小恢复只需要 `boot.bin` 和 `vbmeta.bin`，建议连同全部分区一起备份：

```bash
cd ~/Desktop/bl/mtkclient

# 进入 BROM 模式：关机后按住 音量+/- 键再插入 USB（按 mtkclient 提示操作）
# 打印分区表
~/Desktop/bl/.venv-mtk/bin/python mtk.py printgpt

# 读取 boot 与 vbmeta
~/Desktop/bl/.venv-mtk/bin/python mtk.py r boot ~/Desktop/bl/backup/boot.bin
~/Desktop/bl/.venv-mtk/bin/python mtk.py r vbmeta ~/Desktop/bl/backup/vbmeta.bin

# 校验
shasum -a 256 ~/Desktop/bl/backup/boot.bin ~/Desktop/bl/backup/vbmeta.bin
```

本次备份的原始文件校验值见第 2 节。

> 说明：mtkclient 通常还需要 `pyusb`、`libusb` 等依赖；BROM 模式下需要按提示连接 USB。恢复前请确认已有正确的 `boot.bin` / `vbmeta.bin`。

---

## 5. Bootloader 解锁（本次 Root 前已完成）

这台 Redmi 9 的 BL 在本次 Root 操作之前已经解锁，因此 root 流程直接从解锁状态验证开始，没有重新执行解锁。

### 5.1 解锁状态验证（实机输出）

```bash
adb -s 8c640ec70406 shell getprop ro.boot.verifiedbootstate
# orange

adb -s 8c640ec70406 shell getprop ro.boot.flash.locked
# 0

fastboot getvar unlocked
# unlocked: yes
```

`verifiedbootstate=orange` + `flash.locked=0` 表示 Bootloader 已解锁（橙色状态）。

### 5.2 解锁的一般流程（参考，本次未重新执行）

小米设备的官方解锁流程大致为：

1. 手机上登录小米账号，开启「开发者选项 → USB 调试」和「OEM 解锁」；
2. 在「设置 → 更多设置 → 开发者选项 → 设备解锁状态」绑定账号，等待解锁资格（常见为 168 小时）；
3. 电脑安装小米解锁工具，手机进入 fastboot 后按工具提示解锁；
4. 解锁成功后手机会清除数据并显示橙色预警状态。

> 也可以使用 mtkclient 针对该机型的 `seccfg unlock` 方式解锁（本机已解锁，未执行）。解锁会清空数据，操作前请自行评估风险。

---

## 6. 第一次尝试：Magisk v26.4（失败 → bootloop）

### 6.1 手工 cpio 修补（失败）

按常见手工流程，直接用 Magisk v26.4 APK 里的 `magiskinit` 修改 ramdisk：

```bash
# 解包
./magiskboot unpack boot_backup.img

# 手工把 magiskinit 放进 ramdisk（这种写法不完整）
./magiskboot cpio ramdisk.cpio "magiskinit 0x100000 .magisk/magiskinit"
./magiskboot cpio ramdisk.cpio "add 0755 init .magisk/init"
./magiskboot cpio ramdisk.cpio "patch"
./magiskboot repack boot_backup.img magisk_patched.img
```

刷入：

```bash
fastboot flash boot magisk_patched.img
fastboot flash vbmeta --disable-verity --disable-verification vbmeta_backup.img
fastboot reboot
```

**结果：** 手机无限重启（Redmi Logo 后熄屏，再亮起循环），无法进入系统。

**原因分析：** 手工流程生成的 ramdisk 缺少 Magisk 正常启动必需的结构：

- `.backup/.magisk`（Magisk 配置）
- `.backup/.rmlist`
- `overlay.d/sbin/magisk64.xz` / `overlay.d/sbin/stub.xz`
- `config`（KEEPVERITY / KEEPFORCEENCRYPT / RECOVERYMODE / SHA1）

此外，手工的 `init.orig` 也不是 Magisk 官方备份机制（官方使用 `.backup/init` + `.backup/.rmlist`）。`magiskinit` 启动时依赖 `.backup/.magisk` 和 overlay 中的 magisk 二进制完成初始化，缺失时会卡在 init 阶段循环重启。

### 6.2 回滚

进入 fastboot（关机后按住 **音量减 + 电源键** 插入 USB），刷回原厂备份：

```bash
fastboot devices                  # 确认设备
fastboot flash boot boot.bin
fastboot flash vbmeta vbmeta.bin
fastboot reboot
```

手机恢复正常启动，ADB 恢复可用。

### 6.3 官方 Magisk v26.4 `boot_patch.sh`（仍然 bootloop）

之后改用官方脚本完整修补：

```bash
# 从 Magisk v26.4 APK 中准备:
#   assets/boot_patch.sh
#   assets/util_functions.sh
#   lib/arm64-v8a/libmagiskinit.so  -> magiskinit
#   lib/arm64-v8a/libmagisk64.so    -> magisk64
#   lib/x86_64/libmagiskboot.so     -> magiskboot（在 Linux 容器中执行用）
#   assets/stub.apk                 -> stub.apk

sh boot_patch.sh boot.img
# 生成 new-boot.img
```

校验修补后的 ramdisk 已包含 `.backup/.magisk`、`.backup/.rmlist`、`.backup/init`、`overlay.d/sbin/magisk64.xz`、`overlay.d/sbin/stub.xz`，且 kernel / kernel_dtb / dtb 与原镜像一致。

刷入后 **同样 bootloop**。回滚方式同上。

**结论：** 这台 Redmi 9（MT6768 / Android 10 / MIUI 12）上 **Magisk v26.4 不兼容**，即使使用完整的官方补丁流程也无法正常启动。问题不在缺少 ramdisk 结构，而在 v26 系列与老 MTK 平台的兼容性。

### 6.4 额外观察：`fastboot boot` 临时启动

尝试用临时加载避免刷分区：

```bash
fastboot boot violet_patched.img
```

命令返回 `Sending 'boot.img' OKAY` / `Booting OKAY`，手机也进入了系统，但：

- 没有 `su`
- 没有 `magiskd`
- 没有 Magisk 相关日志

说明在这台 MTK 设备上 `fastboot boot` 没有把修补后的 ramdisk 带入启动流程（常见于老 MTK 平台：只临时使用 kernel/dtb，ramdisk 仍来自存储中的 boot 分区）。因此 **临时启动不能用于验证 ramdisk 修补是否成功**，必须实际刷入 boot 分区做测试。

### 6.5 参考：紫罗兰工具箱源码

也查看了开源项目 [VioletToolBox](https://github.com/Smart-Paocai/VioletToolBox)（紫罗兰工具箱）的 Magisk 修补实现。其逻辑同样是：解包 boot → 备份 ramdisk → 生成 `config` → 用 `magiskboot cpio` 把 `magiskinit` 作为 `init`、`magisk`/`stub` 放入 `overlay.d/sbin`、执行 `patch`、`backup`、创建 `.backup/.magisk` → repack。源码中没有 lancelot / MT6768 的特殊分支。

---

## 7. 最终成功：Magisk v24.3

### 7.1 下载

- https://github.com/topjohnwu/Magisk/releases/download/v24.3/Magisk-v24.3.apk
- 本地文件：`~/Desktop/magisk_work/Magisk-v24.3.apk`（10,878,069 字节）

### 7.2 修补 boot（在 Linux 容器中运行官方工具）

Magisk APK 里只提供 Android 的 ELF 可执行文件，macOS 上无法直接执行，所以使用 Linux x86_64 容器（Docker / OrbStack）运行 `magiskboot`：

```bash
# 在临时目录中准备 Magisk v24.3 文件
unzip -o Magisk-v24.3.apk -d magisk243

cp magisk243/assets/boot_patch.sh  .
cp magisk243/assets/util_functions.sh .
cp magisk243/lib/arm64-v8a/libmagiskinit.so  magiskinit
cp magisk243/lib/arm64-v8a/libmagisk64.so    magisk64
cp magisk243/lib/arm64-v8a/libbusybox.so     busybox
cp magisk243/lib/x86_64/libmagiskboot.so     magiskboot   # 容器内执行用的 x86_64 版本
cp boot.bin                                  boot.img

docker run --rm --platform linux/amd64 \
  -v "$PWD":/work -w /work alpine:3.19 \
  sh -c 'chmod +x magiskboot magiskinit magisk64 busybox boot_patch.sh util_functions.sh && \
         KEEPVERITY=false KEEPFORCEENCRYPT=false PATCHVBMETAFLAG=false RECOVERYMODE=false \
         sh boot_patch.sh boot.img'

# 输出：new-boot.img
```

> 说明：
> - `KEEPVERITY=false`、`KEEPFORCEENCRYPT=false`、`PATCHVBMETAFLAG=false`、`RECOVERYMODE=false`。
> - 修补后生成的 config 包含 `KEEPVERITY=false`、`KEEPFORCEENCRYPT=false`、`RECOVERYMODE=false`、`SHA1=1179621bc3192209975ecb7c2b2a3afdfddf1e5f`。
> - `v24.3` 的 ramdisk 结构：`init`（magiskinit）、`overlay.d/sbin/magisk64.xz`、`.backup/.magisk`、`.backup/.rmlist`、`.backup/init` 等。
> - 用 x86_64 `magiskboot` 与 arm64 `magiskboot` 重新生成的结果一致，SHA-256 均为 `8394ec08b3fad4ab949129f16fe5d60abdb6f58ac4ad15dd5a153b625390c2a9`。
> - 可直接用本仓库的 [`scripts/patch-boot.sh`](scripts/patch-boot.sh) 完成这一步。

### 7.3 刷入并重启

手机进入 fastboot（关机状态按住 **音量减 + 电源键**）：

```bash
adb -s 8c640ec70406 reboot bootloader
fastboot devices
# 8c640ec70406	 fastboot

fastboot flash boot magisk_patched_v243.img
fastboot flash vbmeta --disable-verity --disable-verification ~/Desktop/bl/backup/vbmeta.bin
fastboot reboot
```

> 本次成功组合：Magisk v24.3 修补 boot + 原厂 vbmeta（带 disable-verity / disable-verification 参数）。  
> 之前失败的是 Magisk v26.4。

### 7.4 启动验证

```bash
adb -s 8c640ec70406 shell "getprop sys.boot_completed"
# 1

adb -s 8c640ec70406 shell "ps -A | grep -i magiskd"
# root          2294     1 ... magiskd

adb -s 8c640ec70406 shell "ls -l /sbin/su"
# lrwxrwxrwx 1 root root 8 ... /sbin/su -> ./magisk
```

### 7.5 安装完整的 Magisk App（关键一步）

刷入后系统里出现的 `com.topjohnwu.magisk` 是 **stub**：

```text
versionName=1.0  versionCode=1
```

打开会弹“需要下载完整版 Magisk，才能正常运行”。此时不要点下载，直接安装 `Magisk-v24.3.apk`：

```bash
adb -s 8c640ec70406 install -r ~/Desktop/magisk_work/Magisk-v24.3.apk
```

如果遇到 MIUI 拦截：

```text
Failure [INSTALL_FAILED_USER_RESTRICTED: Install canceled by user]
```

处理方法：

1. 设置 → 更多设置 → 开发者选项 → 打开 **USB 安装 / 通过 USB 安装应用**；
2. 重新执行 `adb install -r Magisk-v24.3.apk`；
3. 手机上出现安装确认时点「允许」。

安装完成后确认：

```text
versionName=24.3  versionCode=24300
```

### 7.6 首次运行 Magisk App

打开 Magisk App 会弹出：

> 需要修复运行环境  
> 需要一些额外的安装才能使 Magisk 正常工作。完成后自动重启，是否继续？

点 **确定**，等待 Magisk 完成额外设置并自动重启。这是正常的首次初始化步骤。

重启完成后验证 root：

```bash
adb -s 8c640ec70406 shell "su -c id"
# uid=0(root) gid=0(root) groups=0(root) context=u:r:magisk:s0
```

首次执行 `su` 时手机上会弹出 Magisk 授权框，点「允许」。

---

## 8. 从零复现的完整步骤

1. 确认设备已解锁 BL：

```bash
adb -s <serial> shell getprop ro.boot.verifiedbootstate   # orange
adb -s <serial> shell getprop ro.boot.flash.locked        # 0
```

2. 用 mtkclient 备份原始 `boot.bin`、`vbmeta.bin`（并妥善保存 `SHA256SUMS.txt`）。

3. 下载 Magisk v24.3 APK。

4. 用 [`scripts/patch-boot.sh`](scripts/patch-boot.sh) 修补 `boot.bin`：

```bash
./scripts/patch-boot.sh boot.bin Magisk-v24.3.apk magisk_patched_v243.img
```

5. 进入 fastboot，刷入：

```bash
fastboot flash boot magisk_patched_v243.img
fastboot flash vbmeta --disable-verity --disable-verification vbmeta.bin
fastboot reboot
```

6. 系统启动后安装 `Magisk-v24.3.apk`（完整版，不是 stub）。

7. 打开 Magisk App，按提示点「确定」修复运行环境并等待自动重启。

8. 验证 root：

```bash
./scripts/verify-root.sh <serial>
```

---

## 9. 回滚 / 救砖

### 9.1 进入 fastboot

- 关机（无限重启时长按电源键约 10 秒强制关机）；
- 按住 **音量减 + 电源键** 插 USB，直到出现 fastboot 界面；
- `fastboot devices` 确认设备。

### 9.2 刷回原厂 boot 与 vbmeta

```bash
fastboot flash boot boot.bin
fastboot flash vbmeta vbmeta.bin
fastboot reboot
```

不需要加 `--disable-verity`，直接用备份的原厂分区。等待系统正常启动，确认 `adb devices` 恢复。

### 9.3 BROM 兜底（fastboot 无法进入时）

```bash
cd ~/Desktop/bl/mtkclient
# 关机后按 BROM 方式连接 USB
sudo ~/Desktop/bl/.venv-mtk/bin/python mtk.py w boot ~/Desktop/bl/backup/boot.bin
sudo ~/Desktop/bl/.venv-mtk/bin/python mtk.py w vbmeta ~/Desktop/bl/backup/vbmeta.bin
sudo ~/Desktop/bl/.venv-mtk/bin/python mtk.py reset
```

> BROM 模式下按键连接方式：关机后按住音量加/音量减/全部键再插入 USB；可按 mtkclient 提示操作。

---

## 10. 踩坑与经验

1. **Magisk v26.4 在 lancelot 上 bootloop**：手工 cpio 与官方 `boot_patch.sh` 都失败。最终换 **Magisk v24.3** 成功。
2. **手工 cpio 不完整**：缺少 `.backup/.magisk`、`.backup/.rmlist`、`overlay.d/sbin/magisk64.xz`、`stub.xz` 等会卡 init。请始终使用官方 `boot_patch.sh`。
3. **`fastboot boot` 不能验证 ramdisk**：这台 MTK 设备临时启动会进入系统但没有 Magisk，ramdisk 未被使用。验证必须靠实际刷入 boot 分区（配合随时回滚）。
4. **Magisk App 必须是完整版**：APK 内嵌的 stub（versionName=1.0）会反复提示“需要下载完整版 Magisk”。安装 `Magisk-v24.3.apk` 即可。
5. **MIUI 安装拦截**：`INSTALL_FAILED_USER_RESTRICTED` → 开发者选项打开「USB 安装」并在手机上允许。
6. **首次打开 App 的“需要修复运行环境”是正常提示**：点确定后自动重启即可。
7. **刷 boot 后修改了 vbmeta**：本次成功流程使用了带 `--disable-verity --disable-verification` 的原厂 vbmeta，回滚时直接刷回原厂 `vbmeta.bin`。
8. **Magisk 版本与 App 版本要一致**：核心与 App 都使用 v24.3，避免再次触发版本不匹配提示；不要升级到 v26.x。
9. **备份是底线**：刷前务必确认 `boot.bin`/`vbmeta.bin` 的 SHA-256 与备份一致。

---

## 11. 时间线（2026-12-18）

| 时间 | 事件 |
|---|---|
| 12:06 | mtkclient 备份完成（boot.bin、vbmeta.bin 等） |
| 12:15 | 确认 BL 已解锁（verifiedbootstate=orange、flash.locked=0） |
| 12:26–12:29 | Magisk v26.4：手工 cpio 修补 → 刷入 → bootloop |
| 12:29–12:31 | fastboot 刷回原 boot/vbmeta → 恢复开机 |
| 12:37–12:38 | Magisk v26.4 官方 `boot_patch.sh` → 刷入 → 仍 bootloop → 回滚 |
| 12:45 | 参考紫罗兰工具箱逻辑重新打包（v26.4）→ `fastboot boot` 能进系统但无 Magisk |
| 12:50 | 下载 Magisk v24.3 |
| 12:50–12:51 | v24.3 官方 `boot_patch.sh` 生成镜像并刷入 → 系统正常启动，`magiskd` 运行 |
| 12:52 | 手机显示 stub，提示需要完整版；adb 安装被 MIUI 拦截；随后开启 USB 安装并安装完整 APK |
| 12:55 | 打开 Magisk App 显示“需要修复运行环境”→ 确定 → 自动重启 |
| 12:56 | `su -c id` 返回 `uid=0(root) ... u:r:magisk:s0`，Root 成功 |

---

## 12. 文件与脚本

```text
redmi-9-BL-ROOT/
├── README.md                    # 本文档
├── scripts/
│   ├── patch-boot.sh            # 用 Magisk v24.3 官方脚本修补 boot.img
│   └── verify-root.sh           # 验证 root 状态
├── docs/
│   └── bootloop-analysis-v26.md # v26.4 bootloop 排查记录
└── .gitignore
```

参考项目与工具：

- Magisk v24.3：https://github.com/topjohnwu/Magisk/releases/tag/v24.3
- mtkclient：https://github.com/bkerler/mtkclient
- 紫罗兰工具箱（VioletToolBox）：https://github.com/Smart-Paocai/VioletToolBox

---

## 13. 免责声明

本仓库仅记录对本人持有设备的解锁与 Root 过程，供学习与维护参考。解锁 BL、修改 boot 分区存在清空数据、变砖、保修失效等风险；操作前请完整备份并自行承担风险。
