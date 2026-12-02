# 农商云NSY G68-PLUS和彼度云G18 Pro（RK3568,8+256） · FanchmWrt 杂交固件

[![构建状态](https://github.com/iiibeloved/fanchmwrt-g68-hybrid/actions/workflows/build.yml/badge.svg)](https://github.com/iiibeloved/fanchmwrt-g68-hybrid/actions/workflows/build.yml)
[![最新 Release](https://img.shields.io/github/v/release/iiibeloved/fanchmwrt-g68-hybrid)](https://github.com/iiibeloved/fanchmwrt-g68-hybrid/releases/latest)

> 一句话简介：给 **农商云NSY G68-PLUS和彼度云G18 Pro（RK3568,8+256）** 用的 **FanchmWrt 原生**固件，保留 FanchmWrt 的行为管理能力（`fwx` + `shortcut-fe` + 原生主题），支持**长按 Reset 直接进 MaskROM** 刷机；网络采用久经真机验证的 **RTL8367S / swconfig（4 个 LAN + 1 个 WAN）** 方案。

第一次接触本固件？按顺序看这四节即可完成刷机：**[固件特点](#二固件特点) → [刷机前注意事项](#四刷机前注意事项) → [刷机方法](#五刷机方法) → [刷机后注意事项](#六刷机后注意事项)**。想了解实现细节与排错过程，见文末[进阶文档](#十一进阶与可追溯文档)。

> 本仓库是**独立产品线**：与 [iStoreOS swconfig 版](https://github.com/iiibeloved/istoreos-hybrid-g68) / [DSA 版](https://github.com/iiibeloved/istoreos-hybrid-g68-dsa) 共用 G68 设备层与刷机方式，但**系统基座、管理地址、软件生态不同**——本固件是 FanchmWrt 原生风格（无商店 / 无向导 / 无 Argon），管理地址 `192.168.1.1`，刷前请分清下载的是哪个仓库的镜像。

---

## 目录

- [一、这是什么](#一这是什么)
- [二、固件特点](#二固件特点)
- [三、包含内容](#三包含内容)
- [四、刷机前注意事项](#四刷机前注意事项)
- [五、刷机方法](#五刷机方法)
- [六、刷机后注意事项](#六刷机后注意事项)
- [七、下载与校验](#七下载与校验)
- [八、已知限制](#八已知限制)
- [九、常见问题](#九常见问题)
- [十、本地编译](#十本地编译)
- [十一、进阶与可追溯文档](#十一进阶与可追溯文档)
- [致谢](#致谢)

---

## 一、这是什么

本固件面向 **农商云NSY G68-PLUS和彼度云G18 Pro（RK3568,8+256） 软路由 / NAS 小板**，把经过真机验证的系统、设备适配与网络方案组合在一起：

| 组成 | 来源 | 带来的好处 |
| --- | --- | --- |
| **系统基座 / 内核 / 行为管理** | [FanchmWrt](https://github.com/fanchmwrt/fanchmwrt) `fanchmwrt-25.12.6`（OpenWrt 25.12 / 内核 **6.12.112** / **apk** / U-Boot **2025.10**） | `fwx.ko` + `fwxd` + `shortcut-fe` + `luci-theme-fanchmwrt`，家长控制 / 上网行为管理等原生能力 |
| **设备适配层（swconfig 双 GMAC）** | [zhoufuli/immortalwrt-rk356x](https://github.com/zhoufuli/immortalwrt-rk356x) 的 `nsy_g68-plus`（真机验证 OK 路线） | DTS / VLAN 映射 / RTL8367S 驱动；**不走 DSA** |
| **长按复位进 MaskROM** | 本仓 `device/uboot/`（按 U-Boot **2025.10** 原版重做） | 长按 Reset 即可刷机 |

它**不是 iStoreOS 风格**：无 QuickStart 初始化向导、无应用商城、无 Argon 主题，默认主题为 FanchmWrt 原生。

> 为什么不能直接刷上游成品：FanchmWrt 上游 rockchip 目标只有 radxa / bpi 等板且走 DSA，没有 G68 设备树，刷入会导致网口全乱。

---

## 二、固件特点

> **✨ 本版主打特性 · 复位键按多久，电源灯就告诉你结果**：系统运行时按下 Reset，电源灯**慢闪**（200ms 亮 / 800ms 灭）→ 松开后**普通重启、保留全部配置**；按住满 5 秒切为**快闪**（80ms 亮 / 80ms 灭）→ 松开后**恢复出厂设置**。任何按压时长都有可视反馈，日常不用猜。

- **复位键按时间分流 + 电源灯双频反馈**：短按 / 中按 → 慢闪 → 普通重启（保留配置）；按住满 5 秒 → 快闪 → 恢复出厂。反馈只驱动已声明的电源灯，不写裸 GPIO、不改设备树。
- **刷机省心：长按 Reset 就能进 MaskROM**：上电时按住 Reset 即可被 RKDevTool 识别，无需拆机短接测试点；刷写方式为 USB 双公头 + RKDevTool + 强制按地址写。
- **5 口全千兆，开箱就能上网**：RTL8367S 由 `swconfig` 正确初始化为 **4 个 LAN 口 + 1 个 WAN 口**；LAN DHCP 服务端、WAN DHCP 客户端默认可用。
- **FanchmWrt 原生行为管理**：内置 `fwx`（内核模块 + 守护进程）、`shortcut-fe`、`nft-fullcone` 与全套 `luci-app-fwx-*` 管理界面；蜂窝能力整体移除、SMSC 以太网 PHY 保留。
- **原生外观，不给“假商城”**：无 QuickStart / 商城 / Argon；以 `luci-theme-fanchmwrt` 为默认主题，中文覆盖只改少量定制标题，不替换应用实现。
- **稳定可升级、持续跟随上游**：滚动 feed 锁到已验证提交、同名包来源统一指定、编译前做依赖版本校验；上游更新时自动触发构建，任一守卫失败即中止、不发 Release。
- **中文到位，不留孤儿菜单**：`g68-i18n` 同时识别 apk / opkg，只在对应应用确实安装时才覆盖其中文界面；版本指纹守卫防止旧覆盖把应用降级。
- **服务菜单一键排序**：内置 `luci-app-menusort`（与 standalone 版一致），在「服务」菜单按「英文名 A-Z → 中文名拼音」整理，执行后页面自动刷新；命令 `menusort` / `menusort --list` 亦可手动调用。 menusort 与 AdGuard Home 均在每次构建时拉取各自仓库最新版，不写死版本（以 Release 页面 / `packages.manifest` 为准）。
- **核心功能有自动守卫**：网络生命线、蜂窝能力移除、长按进 MaskROM 与复位键按时分流在构建过程被逐项校验，跟随上游更新不会让这些能力退化（见[进阶文档](#十一进阶与可追溯文档)）。

---

## 三、包含内容

### 3.1 主要软件

| 类别 | 代表组件 |
| --- | --- |
| 行为管理 | `kmod-fwx` + `fwxd`、`kmod-shortcut-fe`、`kmod-nft-fullcone`、`luci-app-fwx-*` 全套（dashboard / network / firewall / session-stat 等） |
| 系统外观 | `luci-theme-fanchmwrt`（默认）、`96-g68-fanchm-theme` 首次启动写默认主题 |
| 网络 / DNS | `dnsmasq-full`（DNS + DHCP）、`firewall4`、`netifd`、`swconfig` |
| 交换芯片 | `kmod-swconfig`、`kmod-switch-rtl8366-smi`、`kmod-switch-rtl8367b` |
| USB 网卡 | `kmod-phy-smsc`、`kmod-usb-net-smsc95xx`、`kmod-usb-net-asix-ax88179`（**保留**，与蜂窝无关） |
| 中文 | 官方 `luci-i18n-*-zh-cn` + 本仓 16 项定制标题覆盖 |

> 完整且权威的清单是每次 Release 附件中的 **`packages.manifest`**（含依赖展开）。本表只列代表组件，数量与版本以该 manifest 为准。
>
> 已整体移除：4G/5G/短信相关应用（`wwan` / `comgt` / `qmi` / `mbim` / `modemmanager` / `sms-tool` / `luci-proto-*` 等 32 项），并由构建守卫拦截回流。

### 3.2 网口与网络

| 逻辑接口 | 硬件端口 | 角色 |
| --- | --- | --- |
| `lan`（br-lan） | RTL8367S port 0~3 | 4 个 LAN 口，同一网桥，硬件二层转发，DHCP 服务端 |
| `wan` | RTL8367S port 4 | 1 个 WAN 口，DHCP 客户端（可改 PPPoE） |
| CPU 上联 | port 6u → `eth0`、port 7u → `eth1` | 交换芯片与 SoC 的两条上联（SGMII fixed-link） |

- 物理网口编号与逻辑口（LAN/WAN）的对应以刷机后实测为准（见[刷机后注意事项](#六刷机后注意事项)）。
- 网口按 SGMII 1000 Mb/s fixed-link 工作（与 hybrid 同一硬件，真机实测）。

### 3.3 分区布局

| 分区 | 大小 | 用途 |
| --- | --- | --- |
| `uboot` | 16 MiB | u-boot / SPL |
| `kernel` | 16 MiB | 内核 + DTB（FIT 镜像） |
| `rootfs` | 500 MiB | 只读 squashfs 系统 |
| `rootfs_data` | 4096 MiB | 可写 overlay（配置、apk 数据、Docker 数据） |

> 本次镜像约 **187 MiB**（squashfs 压缩后）。`rootfs_data` 在镜像中只写 MBR 分区表标称 **4096 MiB**，文件系统首次启动时自动创建——所以**不要用镜像文件大小判断是否完整**，产物校验是读 MBR 分区表完成的。

---

## 四、刷机前注意事项

1. **准备工具**：双公头 USB 数据线、`RKDevTool_Release_v3.18`、驱动 `Rockchip_DriverAssitant_v5.12`，以及**解压成 `.img` 的固件**（刷机工具不认 `.img.gz`）。
2. **核对文件**：下载后用 `sha256sum -c sha256sums` 校验镜像，不一致请重新下载。
3. **备份配置**：旧系统还能进入时，先在 LuCI「系统 → 备份/升级」导出配置备份。
4. **接对 USB 口**：用靠近网口一侧的 **USB OTG 口**连接电脑。
5. **保证供电**：刷写与首次启动期间**不要断电**，eMMC 写入中断最难恢复。
6. **理清网口角色**：本固件是 **4 LAN + 1 WAN**；刷机后需按实测确认哪个口是 WAN，再把上级路由 / 光猫接到 WAN 口（见第六节）。
7. **管理地址预期**：默认网关为 **`192.168.1.1`**（FanchmWrt / OpenWrt 25.12 基座默认）。**这与 iStoreOS hybrid 的 `192.168.100.1` 不同**——如果电脑上不了 `192.168.100.1`，试试 `192.168.1.1`，或以实际获取到的默认网关为准。

---

## 五、刷机方法

### 5.1 系统还能进 → 在线升级（仅限已刷本固件的设备）

```
LuCI → 系统 → 备份/升级 → 上传 .img.gz → 勾选「保留配置」（如需清空则不勾）→ 执行
```

> 从 iStoreOS / 其它固件**首次**换到本固件，请用下面的 MaskROM 全擦除流程，不要直接在线升级。

### 5.2 首次刷写 / 进不去系统 → MaskROM（USB 刷机）

1. 电脑安装驱动 `Rockchip_DriverAssitant_v5.12`，打开 `RKDevTool_Release_v3.18`。
2. 设备**断电**，双公头 USB 线连接电脑与设备 OTG 口。
3. **按住 Reset 键不松开 → 接通电源 → 待 RKDevTool 提示“发现一个 MaskROM 设备”后松开 Reset。**
   - 若长按无效，可用拆机短接测试点的传统方式兜底（loader 相同）。
4. 「高级功能」→ 加载 `rk356x_spl_loader_v1.21.113.bin`，点「下载」。
5. 「获取当前存储」→「**擦除所有**」，进度到 100% 才算成功（若“秒擦除”，需检查 eMMC）。
6. 「下载镜像」→ 选择**解压后的 `.img`** → **勾选「强制按地址写」** → 点击「执行」，等到 100% 成功。
7. 完成后断开 USB、重新上电，接好网线。

> **“强制按地址写”必须勾选**，否则可能写入不完整或校验失败。

---

## 六、刷机后注意事项

### 复位键的正确用法

同一个物理按键在两个阶段的作用完全不同，请勿混淆：

| 场景 | 操作 | 结果 |
| --- | --- | --- |
| **刷机进 MaskROM** | **断电 → 按住 Reset 不松开 → 通电**，待 RKDevTool 识别到设备后再松开 | 进入 MaskROM，用 USB 刷机（见[第五节](#五刷机方法)） |
| **系统运行时 · 短按 / 中按** | 点按，或按住 1~4 秒后松开 | 电源灯**慢闪** → **普通重启，保留全部配置** |
| **系统运行时 · 按住到约 5 秒** | 按住不松手 | 电源灯由**慢闪切快闪**，提示“可松手恢复出厂”，并非进入救援模式 |
| **系统运行时 · 长按 ≥ 5 秒** | 看到闪烁提示后、或按住满 5 秒再松开 | **恢复出厂设置**：清空配置并自动重启，首次启动需再等 1~3 分钟 |

> **恢复出厂只清除用户配置**（`/overlay`），不会抹掉固件本身，也不会退回旧版本；完成后需重新走初始化设置。
> **MaskROM 与恢复出厂互不冲突**：前者是上电瞬间 U-Boot 的行为，后者是 Linux 系统运行时的行为，刷机流程保持不变。

### 刷机后操作清单

1. **耐心等待首次启动（约 1~3 分钟）。** 首次开机会创建 `rootfs_data` 并执行初始化脚本，期间网口灯闪烁、页面暂时打不开属正常现象；**不要断电或反复重启**。
2. **进入管理页并修改密码。** 浏览器访问 **`http://192.168.1.1`**（或执行 `ipconfig` / `route -n` 查看默认网关；若之前刷过 hybrid 且 dhcp 记录了旧地址，注意区分）→ **第一时间修改 root 密码**。本固件无 QuickStart 向导，直接进 LuCI。
3. **先确认 LAN，再接 WAN。** 电脑接任意 LAN 口，应能自动获取 `192.168.1.x` 并打开管理页；再把上级路由 / 光猫接到 **WAN 口**（默认 DHCP，可改 PPPoE）。
4. **核对网口物理对应。** 逐一插拔网线，确认哪个口是 WAN、哪些是 LAN，并在网络接口页观察连接状态；LAN 口之间应能互通，WAN 口不应出现在 br-lan 网桥中。
5. **验证外网。** 在「系统 → TTYD / SSH」执行 `ping -c3 223.5.5.5`，全通即正常。本固件用 apk，包管理命令为 `apk add`，不是 `opkg install`。
6. **验证中文界面。** 若某应用界面仍是英文，确认对应 `luci-i18n-*-zh-cn` 已安装，并对 `www/luci-static/*.js` 强刷一次浏览器缓存。
7. **完成配置后备份。** 系统 → 备份/升级 → 生成配置备份并妥善保存。

### 常见误区

- 只接了 LAN 口、没接 WAN → 能进管理页但上不了外网，属正常，接好 WAN 即可。
- 上级路由 LAN 口与本机 LAN 同为 `192.168.1.x` → 地址冲突，先在「网络 → 接口 → LAN」把本机 LAN 改到其它网段。
- 访问 `192.168.100.1` 打不开 → 本固件默认地址是 `192.168.1.1`（FanchmWrt 基座），不是 hybrid 的地址。

---

## 七、下载与校验

- **最新 Release**：<https://github.com/iiibeloved/fanchmwrt-g68-hybrid/releases/latest>
- 版本号、镜像与校验值**以 Release 页面为准**（本仓库持续更新，本文不写死版本号与哈希，避免过期）。

| 资产 | 说明 |
| --- | --- |
| `openwrt-rockchip-armv8-nsy_g68-plus-squashfs-sysupgrade.img.gz` | 固件镜像（约 187 MiB，刷机前需解压） |
| `sha256sums` | 镜像校验值 |
| `packages.manifest` | 本次构建完整包清单（含依赖展开，以 Release 附件为准） |

**国内加速**（把 `<tag>` 和 `<file>` 替换为实际版本号与文件名，`https://` 后拼接以下前缀）：

- `https://gh-proxy.com/https://github.com/iiibeloved/fanchmwrt-g68-hybrid/releases/download/<tag>/<file>`
- `https://ghfast.top/https://github.com/iiibeloved/fanchmwrt-g68-hybrid/releases/download/<tag>/<file>`
- `https://ghproxy.net/https://github.com/iiibeloved/fanchmwrt-g68-hybrid/releases/download/<tag>/<file>`

---

## 八、已知限制

- **不使用 WiFi**：G68 的 MT7916 未启用（WiFi 栈整体不选），需要无线请另行方案。
- **DNS/DHCP 用 `dnsmasq-full`**：与 `dnsmasq` 互斥，二者只能选其一。
- **网口 1000 Mb/s**：SGMII 1000 Mb/s fixed-link 工作（真机实测）。
- **无 QuickStart / 商城 / Argon**：这是刻意选择的 FanchmWrt 原生风格，不是缺少功能；需要软件包页面可自行把 config 里 `luci-app-package-manager` 改为 `=y`。
- **无蜂窝能力**：4G/5G/短信整体移除，需要请另选固件。
- **家长控制用途限制**：FanchmWrt 上游声明家长控制功能仅供个人使用，不得用于公司或集成进商用产品（见[致谢](#致谢)）。
- **需真机验收**：LAN/WAN、eMMC/USB、长按 Reset、中文界面与浏览器缓存建议实机逐项确认。

---

## 九、常见问题

| 现象 | 处理 |
| --- | --- |
| 刷机后只能当交换机、拿不到 IP、无 WAN | 确认所用镜像是带 RTL8367S 驱动的新版（见 Release 的 `packages.manifest` 是否含 `kmod-switch-rtl8367b` / `kmod-switch-rtl8366-smi` / `kmod-swconfig`）；旧版无这些驱动，需重刷新版。排查细节见[进阶文档](#十一进阶与可追溯文档) |
| 能进管理页但上不了外网 | 检查 WAN 口是否接了上级路由 / 光猫；WAN 是否为 DHCP；上级 LAN 是否与本机能正常连通 |
| 访问 `192.168.100.1` 打不开 | 本固件默认地址是 **`192.168.1.1`**（FanchmWrt 基座），不是 iStoreOS hybrid 的地址；用 `ipconfig` / `route -n` 查实际默认网关 |
| 管理页打不开 | 用 `ipconfig` 查电脑默认网关再访问；首次启动请等 1~3 分钟；确认电脑不在 `192.168.1.x` 之外的静态网段 |
| RKDevTool 找不到 MaskROM 设备 | 检查驱动、USB 线（须为数据线）与 OTG 口；长按 Reset 时序或改用短接触点法 |
| 刷机中途报错 / 校验失败 | 重新“擦除所有”后**勾选“强制按地址写”**再刷；核对 sha256 |
| `opkg` 命令不存在 | 25.12 基座用 **apk**，包管理命令是 `apk add` / `apk info`，不是 `opkg` |
| 某应用中文不生效 | 确认对应 `luci-i18n-*-zh-cn` 已安装；中文覆盖有版本指纹守卫，上游换实现时会主动跳过以防降级；强刷浏览器 JS 缓存 |

---

## 十、本地编译

> 想自己编译或复现 Release 时按本节执行；日常刷机无需编译。以下命令在 **Ubuntu 22.04** 上验证，全程在本仓库根目录操作，磁盘建议留 **60 GB 以上**。每一步都对应自动构建里的同名守卫，顺序不要调换。

**① 安装编译依赖**（干净系统必做）：

```sh
sudo apt-get update
sudo apt-get install -y build-essential clang flex bison g++ gawk gcc-multilib g++-multilib gettext git libelf-dev libncurses-dev libssl-dev python3 rsync swig unzip zlib1g-dev file wget curl ca-certificates ccache time python3-pyelftools python3-setuptools python3-dev libgnutls28-dev device-tree-compiler bc bzip2 patch perl cpio xsltproc
```

**② 克隆本仓库**，再克隆上游源码到本仓库目录内并注入设备层：

```sh
git clone https://github.com/iiibeloved/fanchmwrt-g68-hybrid.git
cd fanchmwrt-g68-hybrid
git clone --depth 1 -b fanchmwrt-25.12.6 https://github.com/fanchmwrt/fanchmwrt.git
sh scripts/apply-device.sh fanchmwrt          # 注入设备层（含内核加载地址/分区/i18n/小包源）
sh scripts/patch-preflight.sh fanchmwrt       # 内核补丁预检（fuzz=0，提前拦截漂移）
sh scripts/selftest.sh fanchmwrt              # 静态自检（含 i18n / DTS / LOADADDR 守卫）
sh scripts/hw-audit.sh                        # 硬件级审核
```

**③ 更新 feeds 并锁定版本**（`../scripts`、`../configs` 指本仓库根目录）：

```sh
cd fanchmwrt
./scripts/feeds update -a
sh ../scripts/feed-pin.sh . ../configs/feeds.lock            # 固定滚动 feed 到已验证提交
./scripts/feeds install -a
# 按名补装官方 feeds 未收纳的包（缺任一会被跳过，不会中断）
for p in luci-app-ddns-go ddns-go luci-app-openclash luci-app-passwall luci-app-homeproxy \
         sing-box xray-core geoview smartdns haproxy shadowsocks-rust \
         shadowsocksr-libev simple-obfs v2ray-plugin chinadns-ng dns2socks microsocks tcping; do
  ./scripts/feeds install "$p" >/dev/null 2>&1 || echo "跳过 $p"
done
sh ../scripts/feed-sources.sh . ../configs/feed-precedence.txt # 固定同名包生效来源
# Go 工具链放宽：FanchmWrt 的 golang 1.23 固定 local，small 的 Go 包要求 >=1.25
for f in $(grep -rl 'GOTOOLCHAIN=local' feeds/packages/lang/golang/ 2>/dev/null); do
  sed -i 's/GOTOOLCHAIN=local/GOTOOLCHAIN=auto/g' "$f"
done
```

**④ 写入配置并做编译前守卫**：

```sh
cp ../configs/g68-fanchm.config .config
make defconfig
# defconfig 会把 EXT4FS 拉回 y，必须二次压回，否则镜像阶段 make_ext4fs 容量不足
sed -i -E 's/^CONFIG_TARGET_ROOTFS_EXT4FS=y$/# CONFIG_TARGET_ROOTFS_EXT4FS is not set/' .config
sh ../scripts/dep-guard.sh . ../configs/feed-precedence.txt  # 依赖版本守卫
sh ../scripts/verify-critical.sh config .config              # 核心网络包/复位键守卫（defconfig 后）
```

**⑤ 编译**（并行失败时自动给出单线程重试命令）：

```sh
make -j"$(nproc)" || make -j1 V=s
```

**⑥ 编译后校验**（确认补丁真实生效、分区表正确、包齐全）：

```sh
KDIR=$(ls -d build_dir/target-*/linux-rockchip_armv8/linux-6.12.* | head -1)
sh ../scripts/verify-network.sh source "$KDIR"               # 补丁 hunk 应用后守卫
sh ../scripts/verify-network.sh dts device/kernel-dts/rk3568-nsy-g68-plus.dts
python3 ../scripts/check-partition-table.py bin/targets/rockchip/armv8/*nsy_g68-plus*squashfs-sysupgrade.img.gz 4096
cat bin/targets/rockchip/armv8/*.manifest > ../packages.manifest
sh ../scripts/verify-critical.sh manifest ../packages.manifest # 最终产物包级守卫
```

产物（相对本仓库根目录）：`fanchmwrt/bin/targets/rockchip/armv8/*nsy_g68-plus*squashfs-sysupgrade.img.gz`

> 注意：`configs/*.config`、`scripts/*.sh`、workflow 与 `device/files/` 下脚本必须保持 **LF** 行尾——CRLF 会让 `grep -qx` 自检、`make defconfig` 与 `/bin/sh` 失效。任一步守卫报错都不要刷机，详见[进阶文档](#十一进阶与可追溯文档)。

---

## 十一、进阶与可追溯文档

本 README 只讲**怎么用**。以下踩坑记录、实现路径与构建机制已整理到独立档案，供查询与学习：

- [docs/TECHNICAL_NOTES.md](docs/TECHNICAL_NOTES.md) —— 复位键依赖链与静默盲区修复、电源灯选型过程、内核加载地址与刷机写入地址的区别、4096 MiB 分区实现、关键机制、构建流水线、仓库结构、不变量清单、已修复的构建失败链。本地编译命令见[十、本地编译](#十本地编译)。

---

## 致谢

- [FanchmWrt](https://github.com/fanchmwrt/fanchmwrt) —— 系统基座、行为管理与原生主题
- [immortalwrt / zhoufuli](https://github.com/zhoufuli/immortalwrt-rk356x) —— G68 设备层与真机验证经验
- [iStoreOS hybrid](https://github.com/iiibeloved/istoreos-hybrid-g68) —— 设备层、刷机方式与 CI 守卫体系参考
- 所有上游包维护者

> 本项目仅做设备层移植与 CI 编排，固件内容遵循各上游组件许可证。FanchmWrt 上游声明家长控制功能**仅供个人使用，不得用于公司或集成进商用产品**；本工作区仅供个人家用研究。
