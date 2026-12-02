# fanchmwrt-g68-hybrid · 技术档案（踩坑与实现路径可追溯记录）

> 本文件汇总从 README 剥离的**踩坑记录、功能实现路径、构建守卫与不变量**，供查询与复盘学习。
> 面向普通用户的刷机与使用说明见 [README.md](../README.md)；README 只讲「怎么用」，本文讲「怎么做到、为什么这么做」。
>
> 说明：以下内容按当时排查结论与构建实践记录，含历史事故与修复链；固件行为以当前 Release 与 README 为准。

---

## 一、复位键：依赖链、行为层修复与电源灯反馈（排查记录）

> 这一节记录系统运行时复位键恢复出厂的完整链路、2026-11-29 静默盲区修复经过，以及改用电源灯闪烁反馈的选型过程。

#### 复位键依赖链与守卫（进阶；只想知道怎么用可跳过）

系统运行时按复位键，与刷机时长按进 MaskROM，是**两套互不依赖的链路**：后者只由 U-Boot 在上电瞬间采样 SARADC，**完全不经过内核**；前者要穿过下面四层，任何一层缺失都表现为「按键毫无反应」。本仓是 FanchmWrt 25.12 基座，与 iStoreOS 24.10 姊妹仓的差别在于 **② 的两个 kmod 需要由设备层自己补出包定义**。

| 层 | 组件 | 作用 | 由哪道守卫锁定 |
|---|---|---|---|
| ① U-Boot（上电瞬间，2025.10） | `CONFIG_SARADC_ROCKCHIP=y` → `setup_boot_mode()` 由上游公共 `board.c:board_late_init()` 调用 | 长按上电进 MaskROM，供 RKDevTool 识别 | `verify-maskrom.sh` **源码 / 投递 / 编译产物三层断言**，并额外检查 `board.c` 调用点仍在；`maskrom-guard` workflow |
| ② 内核 ADC + 输入包 | `kmod-iio-rockchip-saradc`（io-channel）+ `kmod-input-adc-keys`（读取并上报）。25.12 上游未定义这两个 kmod，由 `device/kernel-modules/g68-iio-keys.mk` 补出包定义，`apply-device.sh` 投递到 `package/kernel/linux/modules/g68-iio-keys.mk`，强制 `CONFIG_ROCKCHIP_SARADC=m` + `CONFIG_KEYBOARD_ADC=m` | 提供 DTS `<&saradc 0>` 并把它变成按键事件；缺任一即 `/dev/input` 为空、`deferred probe` | `selftest.sh` 断言 config 必选、包定义含 `KernelPackage/iio-rockchip-saradc` 等锚点；`verify-critical.sh` 的 `RESET_KEY="kmod-iio-rockchip-saradc kmod-input-adc-keys"` 对 config / manifest **双阶段各查一次，两个包都查** |
| ③ 键码映射 | DTS `recovery-key` → `linux,code = <KEY_RESTART>`、`press-threshold-microvolt = <1750>`、`keyup = <1800000>` | 让 `button-hotplug` 识别为系统复位键 | `selftest.sh` **正向**（必须 `KEY_RESTART`）+ **反向**（禁止 `KEY_F12` 残留）守卫；`hw-audit.sh` 交叉核对 DTS ↔ 内核配置 |
| ④ 用户态 | `kmod-button-hotplug` + `kmod-input-evdev` + `base-files` 的 `/etc/rc.button/reset` | `SEEN < 5` 重启、`SEEN ≥ 5` 或 procd 5s timeout 标志触发恢复出厂 | `selftest.sh` 行为层断言（脚本存在 / 投递一致 / 无 `<1s` 分支 / `return 5` / 电源灯双频 + 零裸 GPIO）+ `verify-critical.sh` 全链 `RESET_KEY` 双阶段断言；恢复出厂只清 `/overlay`；恢复出厂只清 `/overlay`，不动固件本身 |

> **SARADC 驱动前提（重要）**：② 两个 kmod 与 ③ `KEY_RESTART` 映射必须同时成立。**早期固件（2026-11-28 之前）两项都不满足**——既缺驱动，键码又是 `KEY_F12`（不在 `button-hotplug` 映射表内），系统运行时按复位键完全无反应，**且无法在线补救**（apk / 官方 kmods 源没有 vermagic 精确匹配的 ko，内核也未开 `CONFIG_DEVMEM` / `/dev/mem`）；本版本已补齐。若仍在用旧固件又需恢复出厂，请 SSH / TTYD 执行 `firstboot -y && reboot`，或在 LuCI「系统 → 备份/升级 → 执行恢复出厂」操作。
>
> **为什么必须守到最终产物（manifest）**：2026-11-28 的早期 Release 曾出现「config 里写了 `CONFIG_PACKAGE_kmod-iio-rockchip-saradc=y`、编译也显示成功，但 `packages.manifest` 里没有驱动」——刷入后复位键依旧失效。只查 config 会漏掉「配置写了、包没进镜像」这类静默退化，因此 `verify-critical.sh` 做**双阶段 fail-fast**：`make defconfig` 后查真实 `.config`，收集产物时再查 `packages.manifest`，任一阶段缺任一 RESET_KEY 包即阻断构建 / 禁止发布。网络生命线、蜂窝 32 包移除、SMSC 以太网 PHY 保留、FanchmWrt 原生风格也都由同一套双阶段断言锁定（详见第十节「不变量」）。

#### 复位键行为层修复（2026-11-29 真机复验）

> **为什么改用户态脚本**：刷入 11.28-r1 后反馈「按复位键不起作用」。SSH 逐层取证显示内核链路**完全正常**——`CONFIG_KEYBOARD_ADC=y`、`CONFIG_ROCKCHIP_SARADC=m`、`kmod-iio-rockchip-saradc` 已加载，`/dev/input/event0` 上报 `EV_KEY / KEY_RESTART(408)` 的完整按下与释放，`button-hotplug → procd → /etc/rc.button/reset` 分发也在工作（短按确实重启、长按确实恢复出厂）。真正的断点在 `base-files` 默认脚本：只在 `SEEN < 1` 重启、`SEEN ≥ 5` 恢复出厂，**1~4 秒既不动作也不反馈**，用户因此误判按键失效。
>
> 本版本投递 G68 定制 `/etc/rc.button/reset`：任何 `<5s` 的按压都执行重启（盲区归零）；`pressed` 时 `return 5` 让 procd 在 5 秒后以 `ACTION=timeout` 回调，落下长按标志并触发 failsafe LED 提示，`released` 时「标志存在 **或** `SEEN ≥ 5`」即恢复出厂（长按判定不再依赖 `SEEN` 精度）；每次动作都写 `logger -t g68-reset`，可用 `logread | grep g68-reset` 复核。恢复出厂命令按基座自适应（iStoreOS 用 `firstboot -y`，OpenWrt 系用 `jffs2reset -y`）。
>
> **守卫**：`selftest.sh` 断言定制脚本存在、与 `files/` 投递逐字节一致、含 `return 5` / `g68_reboot` / `g68_factory_reset`、且**禁止** `<1s` 专属分支；`verify-critical.sh` 的 `RESET_KEY` 扩为 `kmod-iio-rockchip-saradc` + `kmod-button-hotplug` + `kmod-input-core`（fcm 另含 `kmod-input-adc-keys`），在 defconfig 后的 `.config` 与最终 `packages.manifest` **双阶段 fail-fast**；hybrid/DSA 另校验上游 `config-6.6` 的 `CONFIG_KEYBOARD_ADC=y` / `CONFIG_INPUT_EVDEV=y` / `CONFIG_IIO=y`，防跟随上游时静默退化。standalone 无这套脚本，改由 `docs/baseline.sha256` 冻结新文件指纹。

#### 电源灯频率反馈（2026-11-29）

> **为什么用电源灯**：外壳标 `SYS` 的下方灯在四仓 DTS、三份公开 DTS、飞牛 `fn-g18.dtb`、魔改镜像内 DTB、原机 WayOS SPI 备份里**都没有设备树节点**；SoC GPIO 候选 `gpio0 21 / 23 / 18 / 16` 逐脚受控实测（含 `pwmchip1` 两种极性）均不能点亮，判定它不在 RK3568 的 GPIO 上。为避免继续写运行时 GPIO 造成设备失联，本版本放弃第二颗灯，改用**已声明且内核已实证可控**的 `led-power`（上灯 / 电源灯）。
>
> | 按压阶段 | 电源灯表现 | 松开后动作 |
> | --- | --- | --- |
> | 平时 | **常亮**（`default-on`） | — |
> | 按下（未到 5 秒） | **慢闪** 200ms 亮 / 800ms 灭 | 普通重启，**保留全部配置** |
> | 按住满 5 秒（`ACTION=timeout`） | **快闪** 80ms 亮 / 80ms 灭 | **恢复出厂设置** |
>
> 实现只用 `/sys/class/leds/led-power` 的 `timer` trigger（真机 `/proc/config.gz` 实证 `CONFIG_LEDS_TRIGGER_TIMER=y`），**不写 `/sys/class/gpio`、不改 pinmux、不改 DTS、不触碰第二颗灯**。所有 LED 写操作都静默容错，LED 反馈是附加层，绝不会阻断 `reboot` / `firstboot`。同时不再调用 `/etc/diag.sh` 的 `set_state failsafe`，避免它争抢同一颗灯把两档频率覆盖掉。动作前保留 1 秒闪烁，保证短按也能看清一次完整慢闪。
>
> **守卫**：hybrid 系 `selftest.sh` 锁定 `g68_led_mode`、两档 `delay_on/off` 数值、`default-on` 恢复、`led-power` 路径，并**禁止**脚本出现裸 GPIO 写入、diag.sh 的 failsafe 状态函数或引用未声明的 `led-sys`；standalone 无该脚本，由 `docs/baseline.sha256` 冻结脚本指纹。

> **说明**
> - 恢复出厂只清除用户配置（`/overlay`），**不会抹掉固件本身，也不会退回旧版本**；完成后需重新走初始化设置。
> - 旧版固件因 DTS 把该键映射为 `KEY_F12`，系统运行时按复位键**没有任何反应**；新版本已修复，并在 `scripts/selftest.sh` 加了正向 + 反向守卫（必须为 `KEY_RESTART`、禁止 `KEY_F12` 残留），防止上游更新把它改回去；`verify-critical.sh` 另对 `kmod-iio-rockchip-saradc` + `kmod-input-adc-keys` 做 config / manifest 双阶段断言，防止「配置写了、产物漏包」导致驱动实际没进镜像。
> - **MaskROM 与恢复出厂互不冲突**：前者是上电瞬间 U-Boot 的行为，后者是 Linux 系统运行时的行为；因此刷机流程（第五节）保持不变。
> - 判断依据见 G68 定制 `/etc/rc.button/reset`：`SEEN < 5` 重启、`SEEN ≥ 5`（或 5s timeout 标志）恢复出厂；每次动作都会写日志，复核命令 `logread | grep g68-reset`。
> - **旧版固件刷入后不要反复按 2~4 秒**：那正是默认脚本的静默盲区；本版本已消除，若仍在用旧固件请按住满 5 秒再松开，或直接 SSH 执行 `firstboot -y && reboot`。

> 本节是新旧版本差异最容易被忽略的地方，请按序号操作。

1. **耐心等待首次启动（约 1~3 分钟）。** 首次开机会创建 `rootfs_data` 文件系统并执行初始化脚本，期间网口灯可能闪烁、页面暂时打不开，属正常现象；**不要在此阶段断电或反复重启**。
2. **进入管理页并修改密码。** 浏览器访问 **`http://192.168.1.1`**（或在电脑命令行执行 `ipconfig` / `route -n` 查看默认网关；若之前刷过 hybrid 且 dhcp 记录了旧地址，注意区分）→ **第一时间修改 root 密码**。本固件无 QuickStart 向导，直接进 LuCI。
3. **先确认 LAN，再接 WAN。**
   - 电脑接任意 LAN 口，应能自动获取 `192.168.1.x` 地址并打开管理页——**能打开管理页，说明交换机驱动与 LAN/DHCP 已正常工作**（旧版“只能当交换机、拿不到 IP”的问题即出在此环节，新固件已修复）。
   - 再把上级路由 / 光猫的网线接到 **WAN 口**，WAN 默认 DHCP 获取地址；如需 PPPoE，在「网络 → 接口」中改为拨号并填入账号密码。
4. **核对网口物理对应。** 逐一插拔网线，确认哪个口是 WAN、哪些是 LAN，并在网络接口页观察连接状态；LAN 口之间应能互相通信，WAN 口不应出现在 br-lan 网桥中。
5. **验证外网。** 在「系统 → TTYD / SSH」执行 `ping -c3 223.5.5.5`，全通即表示网络正常。本固件用 apk，包管理命令为 `apk add`，不是 `opkg install`。
6. **验证中文界面。** 中文覆盖为条件投递 + 版本指纹守卫；若某应用界面仍是英文，确认对应 `luci-i18n-*-zh-cn` 已安装，并对 `www/luci-static/*.js` 强刷一次浏览器缓存。
7. **验证 MaskROM 能力（可选）。** 下次需要刷机时，用第五节的长按 Reset 流程验证一次即可；平时不必反复进 MaskROM。
8. **完成配置后备份。** 系统 → 备份/升级 → 生成配置备份并妥善保存，便于日后恢复。
9. **常见误区**：
   - 只接了 LAN 口、没接 WAN → 能进管理页但上不了外网，属正常，接好 WAN 即可。
   - 上级路由 LAN 口与本机 LAN 同为 `192.168.1.x` → 地址冲突，先在「网络 → 接口 → LAN」把本机 LAN 改到其它网段。
   - 访问 `192.168.100.1` 打不开 → 本固件默认地址是 `192.168.1.1`（FanchmWrt 基座），不是 hybrid 的地址。

---

## 二、技术实现（进阶）

<!-- 2026-11-29 电源灯双频反馈 --> 复位键的**可视反馈**同样受守卫：hybrid 系 `selftest.sh` 锁定 `led-power` 的慢闪 200/800ms（重启）与快闪 80/80ms（恢复出厂）、`default-on` 恢复路径，并禁止裸 GPIO 写入与 diag.sh 的 failsafe 状态函数争抢；standalone 由 `docs/baseline.sha256` 冻结脚本指纹。该实现零 GPIO 操作、零 DTS 改动，跟随上游时只允许「重建并复验」，不得退回无声按压。

<!-- 2026-11-29 复位键行为层守卫 --> 系统运行时复位键除了「驱动链齐备」，**行为层**同样受守卫：`selftest.sh` 锁定定制 `/etc/rc.button/reset`（消除 1~4s 静默盲区、5s timeout 双触发长按判定、每次动作写 `g68-reset` 日志），`verify-critical.sh` 的 `RESET_KEY` 覆盖 `kmod-iio-rockchip-saradc` / `kmod-button-hotplug` / `kmod-input-core` 全链并做 config + manifest 双阶段断言；standalone 由 `docs/baseline.sha256` 冻结脚本指纹。跟随上游是「重建并复验」，不是守卫退化。

### 10.1 为什么叫“杂交”（Hybrid）

不在 FanchmWrt 上游维护长期分叉的内核 / 设备树；设备层以**整文件 overlay** 交付，上游升级时冲突面最小。三个来源各取所长：FanchmWrt 的行为管理与基座、immortalwrt 真机验证的 G68 设备层、本仓自做的 U-Boot 2025.10 MaskROM overlay。

### 10.2 关键机制

- **长按 Reset → MaskROM**：SPL 阶段读 SARADC 通道 0；按住 Reset 上电即写 BROM 下载标志并复位，RKDevTool 直接识别 MaskROM 设备。u-boot 以 overlay-only 覆盖 `src/`，并由三层断言（`download key pressed` / `adc_channel_single_shot` / `BOOT_MODE_REG=0xfdc20200`）守护。2025.10 起 `setup_boot_mode()` 由上游公共 `board.c:board_late_init()` 调用，产物级断言会检查该调用点仍在。
- **网络生命线（swconfig）**：`swconfig` + `kmod-switch-rtl8366-smi` + `kmod-switch-rtl8367b` + `dnsmasq-full` 缺一禁止构建/发布。内核补丁 `910/913/915` 按 FanchmWrt 的 `v6.12.112 + 039-*` 补丁栈重写，`patch -F0`（零 fuzz）全命中；`verify-network.sh source/dts` 按源码锚点验证，hunk 静默失败即拦截。
- **内核加载地址 vs 刷机写入地址**：FIT 镜像内 `KERNEL_LOADADDR=0x03000000` 是**内核在 RAM 中的加载/入口地址**（跟随 FanchmWrt 25.12 上游 `Device/rk3568` 基类）；刷机“强制按地址写”写的是 **eMMC 扇区地址**。U-Boot 的 `CONFIG_SYS_LOAD_ADDR=0xc00800` 与 `kernel_addr_r=0x02000000` 三套固件一致，因此两者不冲突，也不影响 MaskROM 与分区布局。
- **Feed 防漂移（fail-fast）**：滚动 feed 锁到已验证提交（`configs/feeds.lock`），同名包生效来源统一声明（`configs/feed-precedence.txt`，如 `sing-box` 固定取 `small`）；`dep-guard.sh` 在 `make defconfig` 后遍历所有选中包的版本化依赖做秒级校验。
- **只交付 squashfs**：`CONFIG_TARGET_ROOTFS_SQUASHFS=y`、`CONFIG_TARGET_ROOTFS_EXT4FS` 显式关闭并在 `make defconfig` 后二次压回；收集产物时拒绝任何 ext4 镜像。
- **4096 MiB rootfs_data**：上游 `gen_image_generic.sh` 在 25.12 无 `USERDATASIZE` 锚点，`apply-device.sh` 已在 ptgen 的 `rootfs -p` 后插入第三分区 `-p "${USERDATASIZE:-4096}m"`；产物级 `check-partition-table.py` 只读 gzip 流前 512 字节解析 MBR，要求第三分区标称 4096 MiB，防止“镜像看着对、刷进去 data 分区没了”。
- **中文条件投递（apk / opkg 双识别）**：`g68-i18n` 优先读 `/lib/apk/db/installed` 的 `P:<包名>` 固定串匹配，另有 opkg 回退；`compat_ok()` 版本指纹（行数差 > 2 跳过）；投递后清 LuCI 菜单缓存。覆盖只保留 16 项“与锁定 feed 同版、仅换中文”的文件，24.10 / iStoreOS 时代的整应用实现已全部移除。
- **CI 硬件审核**：`hw-audit.sh` 交叉核对 DTS ↔ 内核配置 ↔ 包集（RTL8367S / XPCS / adc-keys / 存储 / WiFi 豁免），缺关键项阻断构建。
- **复位键驱动链双阶段守卫（fail-fast）**：25.12 上游未定义 `kmod-iio-rockchip-saradc` / `kmod-input-adc-keys`，由设备层 `device/kernel-modules/g68-iio-keys.mk` 补出包定义（强制 `CONFIG_ROCKCHIP_SARADC=m` + `CONFIG_KEYBOARD_ADC=m`）。`selftest.sh` 断言包定义锚点、DTS 正向（`KEY_RESTART`）/ 反向（禁 `KEY_F12`）与 config 必选；`verify-critical.sh` 的 `RESET_KEY` 两包清单在 defconfig 后的 `.config` 与最终 `packages.manifest` **各断言一次**，任一缺包即阻断构建 / 禁止发布。起因是 2026-11-28「config 有 `=y`、产物却漏驱动」事故：仅守 config 不足以保证刷入后复位键可用。

### 10.3 构建流水线

```text
FanchmWrt 官方源 (fanchmwrt-25.12.6)
   │ clone
   ▼
apply-device.sh ──► 设备层注入（DTS / u-boot overlay / 内核补丁 / KERNEL_LOADADDR / 分区 / i18n）
   ▼
patch-preflight ──► 内核补丁预检（上游补丁栈 + G68 补丁，fuzz=0）
selftest / hw-audit ──► 静态自检 / 硬件级审核
   ▼
uboot-check ──► 只编译 u-boot + 长按复位进 MaskROM 三层断言
   ▼
build ──► feed-pin 固定提交 → feed-sources 固定同名包来源
          → defconfig → 关闭 ext4 → verify-critical config（网络 / RESET_KEY / 蜂窝 / SMSC / 风格）→ dep-guard
          → 全量编译 → 仅收集 squashfs → check-partition-table（4096 MiB）
          → verify-network source/dts → verify-critical manifest（网络 / RESET_KEY / 蜂窝 / SMSC / 风格）→ artifact → Release → 回写 upstream.lock
```

| 作业 | 职责 |
| --- | --- |
| `check-upstream` | 对比上游 commit 与 `upstream.lock`，决定是否构建 |
| `prepare` | 应用设备层、补丁预检、静态自检、硬件审核、包集审计 |
| `uboot-check` | 独立编译 u-boot，验证 MaskROM 链路（源码 / 投递 / 产物三层） |
| `build` | 固定 feed、defconfig 归一化、依赖守卫、**RESET_KEY 双阶段守卫（config + manifest）**、全量编译、产物校验、发布 Release、回写 `upstream.lock` |

触发方式：
- `upstream-watch`：每小时比对上游 commit，一有更新立即触发全量构建发布（跟随上游的主力机制）。
- `schedule`：**每周三 02:00 CST**（UTC 周二 18:00）定点检查；仅在上游有更新时构建发版，无变化则跳过，不产生空 Release。
- `push`（device/configs/scripts/workflow 变更）、`workflow_dispatch`（手动）。

仓库为 public，CI 免费额度充足。

### 10.4 仓库结构

```text
configs/
  g68-fanchm.config       主配置（FanchmWrt 原生风格 + hybrid 包集 + 6.12 适配 + fcm）
  feed-precedence.txt     同名包生效来源（sing-box → small）；feed-sources.sh 必需
  feeds.lock              滚动 feed 已验证提交
device/
  uboot/                  MaskROM overlay + static（dts/dtsi/defconfig）+ OVERLAY_BASE=2025.10
  kernel-patches/         910/911/913/914/915（按 v6.12.112 + 039-* 补丁栈重写）
  kernel-dts/             rk3568-nsy-g68-plus.dts（recovery-key → KEY_RESTART）
  kernel-modules/        g68-iio-keys.mk（25.12 补 SARADC / adc-keys 包定义）
  kernel-files/           RTL8367S 驱动 overlay（6 个 .c/.h）
  board.d/02_network_g68  VLAN: 0 1 2 3=LAN / 4=WAN / 6u@eth0 / 7u@eth1
  files/                  LuCI 菜单资产 + 中文覆盖 + uci-defaults（含 96-g68-fanchm-theme）
  i18n-overlay/           16 项定制标题覆盖（条件投递）
scripts/
  apply-device.sh         投递设备层（含 KERNEL_LOADADDR / 分区表 / 核心守卫）
  patch-preflight.sh      内核补丁预检（fuzz=0，40s 级）
  verify-critical.sh      网络生命线 + RESET_KEY(saradc/adc-keys) + 蜂窝 + SMSC + FCM + 风格 双阶段守卫
  verify-network.sh       910/913/915 生效守卫（source/dts）
  verify-maskrom.sh       长按复位进 MaskROM 三层守卫（含 board.c 调用点）
  check-partition-table.py  产物 MBR 分区表校验（4096 MiB rootfs_data）
  selftest.sh / hw-audit.sh / dep-guard.sh / package-guard.py / feed-*.sh
.github/workflows/
  build.yml / maskrom-guard.yml / package-guard.yml / upstream-watch.yml
```

### 10.5 不变量（跟随上游更新时同样固定不变）

**跟随上游只拉取 FanchmWrt 官方源码；设备层与全部守卫脚本都来自本仓固定文件，不随上游变动。** 上游一旦改动内核补丁栈 / U-Boot 调用点 / 文件结构而使任一守卫失配，CI 在 `prepare` 阶段就 fail-fast，**绝不产出削弱核心功能的 Release**——即"跟随的是功能更新，不是守卫退化"。任何改动（含上游同步）都不得破坏以下各条：

1. 长按 Reset → MaskROM 链路可用（三层守卫通过，含 2025.10 `board.c` 调用点）；
2. 网络生命线 swconfig / rtl8367b / dnsmasq-full 齐全，910/913/915 补丁零 fuzz 生效；
3. 核心应用能力与 hybrid 对齐：蜂窝 32 包移除、SMSC 驱动保留、FCM 全套在位；
4. FanchmWrt 原生风格：无 QuickStart / 商城 / Argon，主题为 `luci-theme-fanchmwrt`；
5. i18n 双识别 apk / opkg，16 项覆盖仅换中文、不换实现，`selftest §16` 守住；
6. 上游更新守卫挂载点不摘除，`feed-precedence.txt` 必须存在；
7. 镜像分区 `rootfs_data` 标称 4096 MiB，产物级校验不得改成“容错跳过”；
8. `DEVICE_DTS` 不带 `rockchip/` 前缀（上游 `DEVICE_DTS_DIR` 已含），三处（apply-device / build.yml 断言 / selftest）必须一致；
9. `KERNEL_LOADADDR := 0x03000000` 显式赋值，防 `mkits.sh` 空 `-a/-e`；
10. **系统运行时复位键恢复出厂链路完整且不退化**：DTS 必须 `KEY_RESTART`（禁 `KEY_F12`）、设备层 `g68-iio-keys.mk` 必须投递、config 必选 `kmod-iio-rockchip-saradc` + `kmod-input-adc-keys`、**最终 `packages.manifest` 必须真的含这两个包**；`selftest.sh` 静态断言 + `verify-critical.sh` config/manifest 双阶段断言任一失配即 fail-fast。上游更新不得摘除守卫挂载点。

### 10.6 已修复的构建失败链（不得回退）

历次全量编译在实践中暴露并已闭环的根因，均已加入 prepare 阶段守卫，让同类错误**几秒内**拦截，而不是编译几小时后才炸：

1. 缺 `include/linux/rtl8366.h`（头文件补齐）；
2. `rtl8366_smi` 内部函数缺 `static`（`-Werror=missing-prototypes`）；
3. `rtl8367b_remove` 改 `static void` 并删 `return 0`（6.12 `platform_driver.remove` 签名）；
4. `DEVICE_DTS` 双重 `rockchip/` 前缀，拼成 `rockchip/rockchip/...` 导致 DTB 编译失败（去前缀，三处一致）；
5. `KERNEL_LOADADDR` 空值 → `mkits.sh` 收到空 `-a/-e` 打印 usage 退出（设备块显式 `0x03000000` + 幂等补回 + selftest 守卫）。

---

## 十一、本地构建

```sh
git clone --depth 1 -b fanchmwrt-25.12.6 https://github.com/fanchmwrt/fanchmwrt.git
sh scripts/apply-device.sh fanchmwrt          # 注入设备层（含 KERNEL_LOADADDR / 分区 / i18n）
sh scripts/patch-preflight.sh fanchmwrt       # 内核补丁预检（fuzz=0）
sh scripts/selftest.sh fanchmwrt              # 静态自检（含 §16 i18n / DTS / LOADADDR 守卫）
sh scripts/hw-audit.sh                        # 硬件审核
cd fanchmwrt
./scripts/feeds update -a
sh ../scripts/feed-pin.sh . ../configs/feeds.lock             # 固定滚动 feed
./scripts/feeds install -a
sh ../scripts/feed-sources.sh . ../configs/feed-precedence.txt # 固定同名包来源
cp ../configs/g68-fanchm.config .config
make defconfig
sh ../scripts/verify-critical.sh config .config                # 核心功能守卫（defconfig 后）
sh ../scripts/dep-guard.sh . ../configs/feed-precedence.txt    # 依赖版本守卫
make -j"$(nproc)"
# 产物校验
python3 ../scripts/check-partition-table.py \
  bin/targets/rockchip/armv8/*nsy_g68-plus*squashfs-sysupgrade.img.gz 4096
```

> 注意：`configs/*.config`、`scripts/*.sh`、workflow 与 `device/files/` 下脚本必须保持 **LF** 行尾——CRLF 会让 `grep -qx` 自检、`make defconfig` 与 `/bin/sh` 失效（`selftest` 有扫描守卫）。通过 Git Data API 创建 blob 会绕过行尾规范化，提交前请核对远端真实行尾。

产物：`fanchmwrt/bin/targets/rockchip/armv8/*nsy_g68-plus*squashfs-sysupgrade.img.gz`

---

---

> 本文为历史排查与实现记录的可追溯归档。若实现细节与 README / 当前代码不一致，以仓库代码与 Release 产物为准。
