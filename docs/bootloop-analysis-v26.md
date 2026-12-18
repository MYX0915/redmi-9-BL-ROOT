# Magisk v26.4 在 Redmi 9 (lancelot) 上的 bootloop 排查记录

## 结论

这台 Redmi 9（`lancelot`，MT6768，Android 10，MIUI 12 `V12.0.9.0.QJCCNXM`）上 **Magisk v26.4 无法正常启动**：

- 手工 cpio 修补 → 无限重启
- 官方 `assets/boot_patch.sh` 完整修补 → 仍然无限重启

最终切换到 **Magisk v24.3** 后系统正常启动并成功 Root。

---

## 1. 第一次：手工 cpio 修补

### 操作

```bash
./magiskboot unpack boot_backup.img
./magiskboot cpio ramdisk.cpio "magiskinit 0x100000 .magisk/magiskinit"
./magiskboot cpio ramdisk.cpio "add 0755 init .magisk/init"
./magiskboot cpio ramdisk.cpio "patch"
./magiskboot repack boot_backup.img magisk_patched.img
```

刷入 boot + vbmeta：

```bash
fastboot flash boot magisk_patched.img
fastboot flash vbmeta --disable-verity --disable-verification vbmeta_backup.img
fastboot reboot
```

### 现象

开机显示 Redmi Logo，然后熄屏，再显示 Logo，无限循环；无法进入系统。

### 原因

最终 ramdisk 中缺少 Magisk 正常启动必需的结构：

- `.backup/.magisk`（Magisk 配置）
- `.backup/.rmlist`
- `overlay.d/sbin/magisk64.xz`
- `overlay.d/sbin/stub.xz`
- `config`（KEEPVERITY / KEEPFORCEENCRYPT / RECOVERYMODE / SHA1）

此外 `init.orig` 的保留方式不符合 Magisk 的 `.backup/init` + `.rmlist` 机制。

### 恢复

```bash
fastboot flash boot boot.bin
fastboot flash vbmeta vbmeta.bin
fastboot reboot
```

---

## 2. 第二次：官方 Magisk v26.4 `boot_patch.sh`

### 操作

使用 Magisk v26.4 APK 自带的：

- `assets/boot_patch.sh`
- `assets/util_functions.sh`
- `assets/stub.apk`
- `lib/arm64-v8a/libmagiskinit.so` → `magiskinit`
- `lib/arm64-v8a/libmagisk64.so` → `magisk64`
- `lib/x86_64/libmagiskboot.so` → `magiskboot`

运行：

```bash
sh boot_patch.sh boot.img
# 生成 new-boot.img
```

### 校验

修补后 ramdisk 已确认包含：

- `.backup/.magisk`
- `.backup/.rmlist`
- `.backup/init`
- `overlay.d/sbin/magisk64.xz`
- `overlay.d/sbin/stub.xz`

并确认 `kernel`、`kernel_dtb`、`dtb` 与原镜像一致。

### 现象

刷入后仍然无限重启（Redmi Logo 循环）。

### 结论

不存在结构缺失问题，说明 **Magisk v26.4 与这台设备的启动机制不兼容**，而不是修补命令写错。

---

## 3. 第三次：参考紫罗兰工具箱逻辑

参考 [VioletToolBox](https://github.com/Smart-Paocai/VioletToolBox) 的修补实现（`ExecuteMagiskPatchAsync`）：

- 解包 boot
- 备份原始 ramdisk
- 生成 config
- `cpio add init magiskinit`
- 创建 `overlay.d/sbin` 并加入压缩后的 magisk / stub
- `patch`、`backup`、`mkdir .backup`、`add .backup/.magisk`

源码中没有 lancelot / MT6768 专用分支。按类似方式打包 v26.4 镜像后通过 `fastboot boot` 临时测试：

```bash
fastboot boot violet_patched.img
```

- 返回 `Sending 'boot.img' OKAY` / `Booting OKAY`
- 手机能进系统
- 但没有 `su`、没有 `magiskd`、没有 Magisk 启动日志

说明这台 MTK 设备上 `fastboot boot` 没有使用修补后的 ramdisk（临时启动只加载 kernel/dtb 的常见限制），因此不能用它判断修补镜像是否有效。

---

## 4. 最终方案

使用 **Magisk v24.3** 的官方 `boot_patch.sh`（`KEEPVERITY=false`、`KEEPFORCEENCRYPT=false`、`PATCHVBMETAFLAG=false`、`RECOVERYMODE=false`）修补原始 `boot.bin`，生成镜像后刷入：

```bash
fastboot flash boot magisk_patched_v243.img
fastboot flash vbmeta --disable-verity --disable-verification vbmeta.bin
fastboot reboot
```

系统正常启动，`magiskd` 运行，`/sbin/su` 存在；安装完整版 `Magisk-v24.3.apk` 并按提示点“确定”完成首次环境修复后，`su -c id` 返回 `uid=0(root)`。
