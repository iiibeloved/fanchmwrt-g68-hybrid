#!/bin/sh
# =============================================================================
#  把 G68 (NSY G68-PLUS / RK3568) 设备层应用到 FanchmWrt 25.12.6 源码树
#
#  投递方式：**overlay-only**（不使用任何 u-boot .patch）
#    OpenWrt 的 Build/Prepare/Default 在解压 tarball 后执行：
#        [ ! -d ./src/ ] || cp ./src/. $PKG_BUILD_DIR
#    因此把改动文件放进 package/boot/uboot-rockchip/src/ 即会在编译前进入源码树。
#    我们投递 4 个"上游原版 + patch101 等价改动"的完整文件：
#      arch/arm/mach-rockchip/Makefile          boot_mode.o 编入 SPL
#      arch/arm/mach-rockchip/boot_mode.c       SPL 读 SARADC ch0 → 写 BROM 标志→复位进 MaskROM
#      arch/arm/mach-rockchip/rk3568/rk3568.c   spl_board_init() → setup_boot_mode()
#      arch/arm/dts/Makefile                    登记 rk3568-nsy-g68-plus.dtb
#    其余为纯新增板级文件（dts/dtsi/defconfig）与内核 DTS。
#
#  版本守卫：device/uboot/OVERLAY_BASE 锁定 u-boot 基准版本；FanchmWrt 升级
#  u-boot 时直接失败并提示重新生成 overlay，绝不带病构建。
#
#  结束时调用 scripts/verify-maskrom.sh 校验核心功能（长按 Reset→MaskROM），
#  不通过则构建失败。
# =============================================================================
set -eu

ROOT="${1:?用法: apply-device.sh <FanchmWrt源码根目录>}"
HERE="$(cd "$(dirname "$0")/.." && pwd)"
DEV="$HERE/device"
UB="$ROOT/package/boot/uboot-rockchip"
LOG="$HERE/apply-device.log"
: > "$LOG"

say() { echo "[apply-device] $*" | tee -a "$LOG"; }
die() { echo "[apply-device][FATAL] $*" | tee -a "$LOG" >&2; exit 1; }

[ -d "$UB" ] || die "找不到 $UB（FanchmWrt 源码根目录不对？）"
[ -d "$DEV/uboot/overlay" ] || die "缺少 device/uboot/overlay"

# ---------- 0) 版本守卫 ----------
UV=$(sed -n 's/^PKG_VERSION:=//p' "$UB/Makefile" | head -1)
[ -n "$UV" ] || die "无法从 $UB/Makefile 读出 PKG_VERSION"
BASE=$(cat "$DEV/uboot/OVERLAY_BASE" 2>/dev/null || echo "")
[ "$UV" = "$BASE" ] || die "u-boot 版本不匹配：FanchmWrt=$UV，overlay 基准=${BASE:-未定义}。
  FanchmWrt 升级 u-boot 后请重新生成 device/uboot/overlay（u-boot v$UV 原版 + patch101 等价改动）。"
say "u-boot 版本校验通过：$UV"

# ---------- 1) overlay：4 个上游文件的完整替换 ----------
cp -a "$DEV/uboot/overlay/." "$UB/src/"
say "overlay 已投递到 $UB/src/（Makefile / boot_mode.c / rk3568.c / dts/Makefile）"

# ---------- 2) 纯新增板级文件 ----------
mkdir -p "$UB/src/arch/arm/dts" "$UB/src/configs"
cp -f "$DEV/uboot/static/rk3568-nsy-g68-plus.dts"         "$UB/src/arch/arm/dts/"
cp -f "$DEV/uboot/static/rk3568-nsy-g68-plus-u-boot.dtsi" "$UB/src/arch/arm/dts/"
cp -f "$DEV/uboot/static/nsy-g68-plus-rk3568_defconfig"   "$UB/src/configs/"
say "板级文件已放置（u-boot dts / dtsi / defconfig）"

# ---------- 3) 内核补丁（XPCS / SGMII 2.5G / combphy / dwmac 自适应）----------
if [ -d "$DEV/kernel-patches" ]; then
	mkdir -p "$ROOT/target/linux/rockchip/patches-6.12"
	cp -f "$DEV/kernel-patches/"*.patch "$ROOT/target/linux/rockchip/patches-6.12/"
	say "内核补丁已放置: $(ls "$DEV/kernel-patches" | tr '\n' ' ')"
fi

# ---------- 3.5) 内核驱动文件覆盖（RTL8367S 交换机，swconfig 路线）----------
# FanchmWrt 上游的 rtl8367b.c 不支持 RTL8367S；这里用 immortalwrt standalone
# 已验证的驱动替换（并同步 rtl8366_smi.c/h 的新增寄存器读写接口与头文件枚举）。
# 版本守卫：仅在内核 6.12 上覆盖，避免上游升级内核后带病构建。
KMAKE="$ROOT/target/linux/rockchip/Makefile"
KPVER=$(sed -n 's/^KERNEL_PATCHVER:=//p' "$KMAKE" 2>/dev/null | head -1)
[ -n "$KPVER" ] || die "无法从 $KMAKE 读出 KERNEL_PATCHVER"
[ "$KPVER" = "6.12" ] || die "内核版本不匹配：FanchmWrt=$KPVER，本配方锁定 6.12。
  上游升级内核后请基于新版本重新移植 device/kernel-files/generic/。"
if [ -d "$DEV/kernel-files/generic" ]; then
	mkdir -p "$ROOT/target/linux/generic/files"
	cp -a "$DEV/kernel-files/generic/." "$ROOT/target/linux/generic/files/"
	N=$(cd "$DEV/kernel-files/generic" && find . -type f | wc -l)
	say "内核驱动 overlay 已投递到 target/linux/generic/files/（$N 个文件，RTL8367S/swconfig）"
else
	say "警告: 缺 device/kernel-files/generic，跳过交换机驱动覆盖"
fi

# ---------- 4) 内核 DTS ----------
mkdir -p "$ROOT/target/linux/rockchip/files/arch/arm64/boot/dts/rockchip"
cp -f "$DEV/kernel-dts/rk3568-nsy-g68-plus.dts" \
      "$ROOT/target/linux/rockchip/files/arch/arm64/boot/dts/rockchip/"
say "内核 DTS 已放置"

# ---------- 5) uboot-rockchip/Makefile：插入目标定义 + TARGETS ----------
MK="$UB/Makefile"
if ! grep -q "U-Boot/nsy-g68-plus-rk3568" "$MK"; then
	awk '
		/^define U-Boot\/rk3568\/Default/ && !done {
			print "define U-Boot/nsy-g68-plus-rk3568"
			print "  $(U-Boot/rk3568/Default)"
			print "  NAME:=NSY G68 PLUS"
			print "  BUILD_DEVICES:= \\"
			print "    nsy_g68-plus"
			print "endef"
			print ""
			done=1
		}
		{ print }
	' "$MK" > "$MK.new" && mv "$MK.new" "$MK"
	say "uboot-rockchip/Makefile: 已插入 U-Boot/nsy-g68-plus-rk3568"
fi
if ! sed -n '/^UBOOT_TARGETS/,/^$/p' "$MK" | grep -q "nsy-g68-plus-rk3568"; then
	awk '
		/^UBOOT_TARGETS/ { inlist=1 }
		inlist && /-rk3568[ \t]*\\?$/ && !done {
			print; print "  nsy-g68-plus-rk3568 \\"; done=1; next
		}
		{ print }
	' "$MK" > "$MK.new2" && mv "$MK.new2" "$MK"
	sed -n '/^UBOOT_TARGETS/,/^$/p' "$MK" | grep -q "nsy-g68-plus-rk3568" \
		|| die "UBOOT_TARGETS 插入失败（FanchmWrt Makefile 结构变化）"
	say "uboot-rockchip/Makefile: UBOOT_TARGETS 已加入 nsy-g68-plus-rk3568"
fi

# ---------- 6) image/armv8.mk：追加 Device 块 ----------
IMG="$ROOT/target/linux/rockchip/image/armv8.mk"
[ -f "$IMG" ] || die "找不到 $IMG"
if ! grep -q "Device/nsy_g68-plus" "$IMG"; then
	cat >> "$IMG" <<'IMGBLOCK'

# ---- NSY G68-PLUS (RK3568) ----
define Device/nsy_g68-plus
  DEVICE_VENDOR := NSY
  DEVICE_MODEL := G68-PLUS
  SOC := rk3568
  # 6.12 image/Default 的 KERNEL_LOADADDR 为空，必须显式继承 rk3568 基类值；
  # 否则 Build/fit 传给 mkits.sh 的 -a/-e 均为空，mkits.sh 直接 usage + exit 1。
  KERNEL_LOADADDR := 0x03000000
  DEVICE_DTS := rk3568-nsy-g68-plus
  UBOOT_DEVICE_NAME := nsy-g68-plus-rk3568
endef
TARGET_DEVICES += nsy_g68-plus
IMGBLOCK
	say "image/armv8.mk: 已追加 Device/nsy_g68-plus"
else
	# 历史版本创建的 Device 块缺 KERNEL_LOADADDR；幂等补回，避免同一根因复现。
	if ! sed -n '/^define Device\/nsy_g68-plus/,/^endef/p' "$IMG" | grep -q 'KERNEL_LOADADDR'; then
		sed -i '/^define Device\/nsy_g68-plus/,/^endef/s/^  SOC := rk3568$/  SOC := rk3568\n  KERNEL_LOADADDR := 0x03000000/' "$IMG"
		grep -q 'KERNEL_LOADADDR := 0x03000000' "$IMG" \
			|| die "KERNEL_LOADADDR 幂等补回失败（armv8.mk 结构变化）"
		say "image/armv8.mk: 已补回 KERNEL_LOADADDR（历史 Device 块修复）"
	fi
fi

# ---------- 7) gen_image_generic.sh：补回 4096 MiB rootfs_data 分区 ----------
# 24.10 上游脚本有 USERDATASIZE="2048"，改成 4096 即可；25.12 上游（实测
# fanchmwrt-25.12.6）把该变量和第三个分区一起删了：pine64-img 只给 ptgen
# 传 kernel/rootfs 两组 -t/-p，镜像 MBR 只有 2 个分区。
# 但 squashfs 固件必须有一块独立 rootfs_data 才能保存 overlay/配置；
# build.yml 的 check-partition-table.py 也按 4096 MiB 校验产物，
# 不补分区会在「编译成功后的收集产物步骤」必然失败（此前构建均未跑到该步）。
GEN="$ROOT/scripts/gen_image_generic.sh"
[ -f "$GEN" ] || die "找不到 $GEN"
if grep -q 'USERDATASIZE:-4096' "$GEN"; then
	say "gen_image_generic.sh: rootfs_data 分区已补齐（4096 MiB，跳过）"
elif grep -q '^USERDATASIZE="2048"$' "$GEN"; then
	sed -i 's/^USERDATASIZE="2048"$/USERDATASIZE="${ROOTFS_DATA_PARTSIZE:-4096}"/' "$GEN"
	grep -q 'ROOTFS_DATA_PARTSIZE:-4096' "$GEN" \
		|| die "gen_image_generic.sh: USERDATASIZE 改写失败"
	say "gen_image_generic.sh: USERDATASIZE 2048 -> 4096 MiB"
elif grep -Fq -- '-t "${ROOTFSPARTTYPE}" -p "${ROOTFSSIZE}m"' "$GEN"; then
	# 在 rootfs 之后追加第三块分区；ptgen 多返回一组 offset/size，
	# 脚本只取 $1~$4（kernel/rootfs），因此后续 dd 寻址不受影响。
	sed -i 's|-t "${ROOTFSPARTTYPE}" -p "${ROOTFSSIZE}m"|-t "${ROOTFSPARTTYPE}" -p "${ROOTFSSIZE}m" -t "${ROOTFSPARTTYPE}" -p "${USERDATASIZE:-4096}m"|' "$GEN"
	grep -Fq -- '-p "${USERDATASIZE:-4096}m"' "$GEN" \
		|| die "gen_image_generic.sh: rootfs_data 分区插入失败（结构变化）"
	say "gen_image_generic.sh: 已补第三块 rootfs_data 分区（默认 4096 MiB，MBR 标称）"
else
	die "gen_image_generic.sh: 找不到 USERDATASIZE 或 ptgen 分区锚点，无法保证 rootfs_data 4096 MiB（产物校验会失败）"
fi

# ---------- 7.5) 自定义 files/（菜单资产 / uci-defaults / 中文覆盖数据）----------
if [ -d "$DEV/files" ]; then
	mkdir -p "$ROOT/files"
	cp -a "$DEV/files/." "$ROOT/files/"
	say "自定义文件已放置到 $ROOT/files/（$(cd "$DEV/files" && find . -type f | wc -l) 个文件）"

	# ---------- 7.51) 可执行位修正（必须显式做，不能依赖 cp -a）----------
	# 本仓库在 Windows 上开发，git 的 core.filemode=false 使所有文件一律存成 100644；
	# CI 在 Linux checkout 后 `cp -a` 会原样保留 644，于是：
	#   /etc/init.d/g68-i18n   -> `enable` 直接 Permission denied（开机中文永不生效）
	#   /usr/bin/g68-i18n      -> init.d 里 `[ -x ]` 判假，整条中文链路静默失效
	#   /etc/uci-defaults/*    -> 上游以 `.` source，能跑；但统一 0755 与官方一致，避免后续变更踩坑
	# 这里按目录语义显式修正，保证在任何 checkout 环境结果一致。
	for d in "$ROOT/files/usr/bin" "$ROOT/files/etc/init.d" "$ROOT/files/etc/uci-defaults"; do
		[ -d "$d" ] || continue
		find "$d" -maxdepth 1 -type f -exec chmod 0755 {} + 2>/dev/null || true
	done
	for f in "$ROOT/files/usr/bin/g68-i18n" "$ROOT/files/etc/init.d/g68-i18n"; do
		[ -f "$f" ] || continue
		[ -x "$f" ] || die "可执行位修正失败：$f 仍不可执行（中文覆盖会失效）"
	done
	say "可执行位已修正：/usr/bin/g68-i18n、/etc/init.d/g68-i18n、/etc/uci-defaults/*（0755）"
fi

# ---------- 7.52) 板级网络映射（独立 board.d 脚本，不改上游 02_network）----------
# board_detect 按字母序 source /etc/board.d/*，02_network_g68 排在 02_network 之后，
# 因此可覆盖 G68 映射而不触碰上游文件；上游更新 02_network 时本脚本照旧生效。
BDSRC="$DEV/board.d/02_network_g68"
BDDST="$ROOT/target/linux/rockchip/armv8/base-files/etc/board.d"
if [ -f "$BDSRC" ]; then
	mkdir -p "$BDDST"
	cp -f "$BDSRC" "$BDDST/02_network_g68"
	chmod 0755 "$BDDST/02_network_g68"
	say "board.d: 已投递 02_network_g68（switch0: 0-3=lan / 4=wan / 6u@eth0 / 7u@eth1）"
else
	die "缺少 $BDSRC（G68 网络映射会缺失，LAN/WAN 不可用）"
fi

# ---------- 7.54) 内核 swconfig LED 选项（规避 -Werror）----------
NETDEV_MK="$ROOT/package/kernel/linux/modules/netdevices.mk"
if [ -f "$NETDEV_MK" ] && grep -q 'CONFIG_SWCONFIG_LEDS=y' "$NETDEV_MK"; then
	sed -i 's/CONFIG_SWCONFIG_LEDS=y/CONFIG_SWCONFIG_LEDS=n/' "$NETDEV_MK"
	grep -q 'CONFIG_SWCONFIG_LEDS=n' "$NETDEV_MK" || die "netdevices.mk 结构变化：无法关闭 SWCONFIG_LEDS"
	say "netdevices.mk: 已关闭 CONFIG_SWCONFIG_LEDS（kernel swconfig_leds -Werror 规避（6.12 按需））"
fi

# ---------- 7.545) 复位键驱动链内核包（SARADC + adc-keys）----------
# 上游 FanchmWrt 25.12 的 modules/iio.mk、modules/input.mk 都不定义这两个包，
# 只在 configs/ 写 =y 会被 make defconfig 静默丢弃，镜像里既没有
# rockchip_saradc.ko 也没有 adc-keys.ko，DTS 的 io-channels 永远 deferred probe。
# 设备层补齐包定义并投递到 modules/*.mk（package/kernel/linux/Makefile 会 wildcard 载入），
# 使产物 manifest 中确实出现 kmod-iio-rockchip-saradc + kmod-input-adc-keys。
if [ -f "$DEV/kernel-modules/g68-iio-keys.mk" ]; then
	mkdir -p "$ROOT/package/kernel/linux/modules"
	cp -f "$DEV/kernel-modules/g68-iio-keys.mk" "$ROOT/package/kernel/linux/modules/g68-iio-keys.mk"
	cmp -s "$DEV/kernel-modules/g68-iio-keys.mk" "$ROOT/package/kernel/linux/modules/g68-iio-keys.mk" \
		|| die "复位键驱动链内核包投递失败"
	say "内核模块包已投递: package/kernel/linux/modules/g68-iio-keys.mk（SARADC + adc-keys）"
else
	die "缺少 device/kernel-modules/g68-iio-keys.mk（复位键驱动链将在 defconfig 阶段丢失）"
fi

# ---------- 7.55) 中文覆盖数据（按已安装应用条件投递）----------
if [ -d "$DEV/i18n-overlay" ]; then
	mkdir -p "$ROOT/files/usr/share/g68/i18n-overlay"
	cp -a "$DEV/i18n-overlay/." "$ROOT/files/usr/share/g68/i18n-overlay/"
	say "中文覆盖数据已放置: files/usr/share/g68/i18n-overlay/（$(cd "$DEV/i18n-overlay" && find . -type f | wc -l) 个文件）"
fi

# ---------- 7.6) 设备内核配置对齐（交换机驱动符号，仅供审计/自检核对）----------
if [ -f "$DEV/kernel-config" ]; then
	KCONF="$ROOT/target/linux/rockchip/armv8/config-6.12"
	[ -f "$KCONF" ] || { say "警告: 找不到 $KCONF，跳过内核配置对齐"; }
	if [ -f "$KCONF" ]; then
		if grep -q "G68 设备内核配置" "$KCONF"; then
			say "内核配置已对齐（跳过）"
		else
			{ echo ""; echo "# --- G68 设备内核配置（RTL8367S / swconfig）---"; cat "$DEV/kernel-config"; } >> "$KCONF"
			say "已向 config-6.12 追加 G68 内核配置（SWCONFIG / RTL8366_SMI / RTL8367B_PHY）"
		fi
	fi
fi

# ---------- 7.7) 第三方 feed：行为管理所需 small 源（按需）----------
# FanchmWrt 官方 feed 已含 fcm 全套；此处 small 源仅补充 hybrid 应用包（ddns-go 等）以对齐应用集。
# 这里只声明 small 源；安装由 build.yml 按名执行，避免 install -a 覆盖官方同名包。
FCL="$ROOT/feeds.conf"
[ -f "$FCL" ] || cp "$ROOT/feeds.conf.default" "$FCL"
if ! grep -q '^src-git small ' "$FCL"; then
	echo 'src-git small https://github.com/kenzok8/small-package.git;main' >> "$FCL"
	say "feeds.conf: 已追加 small 源（hybrid 应用包对齐）"
else
	say "feeds.conf: small 源已存在"
fi


# ---------- 7.8) 服务菜单排序应用 luci-app-menusort（独立仓库单包）----------
# LuCI 服务菜单默认按英文 A-Z 排，中文界面下看起来杂乱。本包提供按
# 「英文名 A-Z → 中文名拼音」一键排序（/usr/bin/menusort），架构 all，
# 仅依赖 luci-base；与 standalone 固件保持一致。overlay-only 仓库没有
# 完整源码树，构建开始时把该包 clone 进上游 package/ 即可被 config 选中。
MENUDIR="$ROOT/package/luci-app-menusort"
if [ -f "$MENUDIR/Makefile" ] && grep -q 'PKG_NAME:=luci-app-menusort' "$MENUDIR/Makefile"; then
	say "menusort 已存在（$MENUDIR），跳过 clone"
	MENU_COMMIT=$(git ls-remote "https://github.com/iiibeloved/luci-app-menusort" HEAD 2>/dev/null | cut -f1 | cut -c1-12 || true)
else
	rm -rf "$MENUDIR"
	if git clone --depth 1 "https://github.com/iiibeloved/luci-app-menusort" "$MENUDIR"; then
		MENU_COMMIT=$(git -C "$MENUDIR" rev-parse --short=12 HEAD)
		rm -rf "$MENUDIR/.git" "$MENUDIR/.github"
		say "menusort 已投递到 package/luci-app-menusort"
	else
		rm -rf "$MENUDIR"
		die "menusort 克隆失败——服务菜单排序能力不可缺失"
	fi
fi



# ---------- 7.9) AdGuard Home 管理应用 luci-app-adguardhome（独立仓库单包）----------
# LuCI 服务菜单管理 Docker 版 AdGuard Home：安装插件仅添加菜单，进入页面
# 配置目录并点击「安装」后才真正拉取镜像部署容器（与 Home Assistant 一致）。
# overlay-only 仓库没有完整源码树，构建开始时 clone 进上游 package/ 即可被 config 选中。
AGHDIR="$ROOT/package/luci-app-adguardhome"
if [ -f "$AGHDIR/Makefile" ] && grep -q 'PKG_NAME:=luci-app-adguardhome' "$AGHDIR/Makefile"; then
	say "adguardhome 已存在（$AGHDIR），跳过 clone"
	AGH_COMMIT=$(git ls-remote "https://github.com/iiibeloved/luci-app-adguardhome" HEAD 2>/dev/null | cut -f1 | cut -c1-12 || true)
else
	rm -rf "$AGHDIR"
	if git clone --depth 1 "https://github.com/iiibeloved/luci-app-adguardhome" "$AGHDIR"; then
		AGH_COMMIT=$(git -C "$AGHDIR" rev-parse --short=12 HEAD)
		rm -rf "$AGHDIR/.git" "$AGHDIR/.github"
		say "adguardhome 已投递到 package/luci-app-adguardhome"
	else
		rm -rf "$AGHDIR"
		die "adguardhome 克隆失败——AdGuard Home 服务菜单不可缺失"
	fi
fi

# ---------- 7.10) 内置独立仓库应用版本守卫 + 构建时版本记录 ----------
# 两个单包仓库每次构建都实时拉取 main 最新版，版本是动态的：这里从实际投递的
# Makefile 读出版本，做最低版本守卫（回退即终止），并记录版本与源码 commit。
# 结果写入 files/etc/g68-app-versions 随固件发布，Release 说明再从这里取用。
MENUSORT_MIN_VERSION=1.0.8
ADGUARDHOME_MIN_VERSION=1.0.0

g68_pkg_field() {
	sed -n "s/^$2:=//p" "$1/Makefile" 2>/dev/null | head -n1 | tr -d '[:space:]'
}

g68_version_guard() {
	# $1=包名 $2=包目录 $3=最低版本
	V=$(g68_pkg_field "$2" PKG_VERSION)
	R=$(g68_pkg_field "$2" PKG_RELEASE)
	[ -n "$V" ] && printf '%s' "$V" | grep -Eq '^[0-9]+(\.[0-9]+){1,3}$' \
		|| die "$1 Makefile 缺少合法 PKG_VERSION（读到: '$V'）"
	[ -n "$R" ] && printf '%s' "$R" | grep -Eq '^[0-9]+$' \
		|| die "$1 Makefile 缺少合法 PKG_RELEASE（读到: '$R'）"
	LOWEST=$(printf '%s\n%s\n' "$3" "$V" | sort -V | head -n1)
	[ "$LOWEST" = "$3" ] || die "$1 版本回退: $V < 最低要求 $3"
	G68_VER="${V}-r${R}"
}

g68_version_guard luci-app-menusort "$MENUDIR" "$MENUSORT_MIN_VERSION"
MENUSORT_VERSION="$G68_VER"
g68_version_guard luci-app-adguardhome "$AGHDIR" "$ADGUARDHOME_MIN_VERSION"
ADGUARDHOME_VERSION="$G68_VER"

mkdir -p "$ROOT/files/etc"
{
	echo "# G68 内置独立仓库应用版本（构建时生成，勿手工编辑）"
	echo "MENUSORT_VERSION=$MENUSORT_VERSION"
	echo "MENUSORT_COMMIT=${MENU_COMMIT:-unknown}"
	echo "ADGUARDHOME_VERSION=$ADGUARDHOME_VERSION"
	echo "ADGUARDHOME_COMMIT=${AGH_COMMIT:-unknown}"
} > "$ROOT/files/etc/g68-app-versions"
say "内置应用版本: menusort $MENUSORT_VERSION / adguardhome $ADGUARDHOME_VERSION（已写入 files/etc/g68-app-versions）"

# ---------- 8) 核心功能守卫 ----------
sh "$HERE/scripts/verify-maskrom.sh" "$ROOT" || die "长按 Reset→MaskROM 核心功能校验失败"
say "完成（overlay-only，u-boot $UV，核心功能守卫通过）"
