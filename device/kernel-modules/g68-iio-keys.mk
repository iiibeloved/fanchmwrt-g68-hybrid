#
# G68 (NSY G68-PLUS / RK3568) 复位键驱动链 —— 内核包定义
#
# 背景：上游 FanchmWrt 25.12 的 package/kernel/linux/modules/iio.mk 与 input.mk
# 都没有以下两个包，configs/g68-fanchm.config 里写= y 会被 make defconfig
# 静默丢弃，于是最终镜像既没有 rockchip_saradc.ko 也没有 adc-keys.ko，
# DTS 里 io-channels = <&saradc 0> 的 adc-keys 永远 deferred probe，
# 系统运行时长按 Reset 无任何效果（2026-11-28 发布产物实测缺此二包）。
#
# 这里在设备层补齐包定义，apply-device.sh 投递到
# package/kernel/linux/modules/g68-iio-keys.mk，manifest 中可见：
#   kmod-iio-rockchip-saradc  —— SARADC io-channel 提供者
#   kmod-input-adc-keys       —— ADC 阶梯按键驱动（读取 KEY_RESTART）
# 两者缺一不可，scripts/verify-critical.sh 已在 config/manifest 双阶段守卫。
#

define KernelPackage/iio-rockchip-saradc
  SUBMENU:=Industrial I/O Modules
  TITLE:=Rockchip SARADC support (G68 reset key io-channel)
  DEPENDS:=@TARGET_rockchip +kmod-iio-core +kmod-industrialio-triggered-buffer
  KCONFIG:= \
	CONFIG_RESET_CONTROLLER=y \
	CONFIG_ROCKCHIP_SARADC=m
  FILES:=$(LINUX_DIR)/drivers/iio/adc/rockchip_saradc.ko
  AUTOLOAD:=$(call AutoProbe,rockchip_saradc)
endef

define KernelPackage/iio-rockchip-saradc/description
 Support for the SARADC found in Rockchip SoCs (RK3568). Without this
 module the G68 adc-keys node cannot obtain its io-channel and the
 reset key stays dead after boot.
endef

$(eval $(call KernelPackage,iio-rockchip-saradc))

define KernelPackage/input-adc-keys
  SUBMENU:=Input modules
  TITLE:=ADC Ladder Buttons support (G68 reset key)
  DEPENDS:=+kmod-input-core +kmod-iio-core
  KCONFIG:= \
	CONFIG_INPUT_KEYBOARD=y \
	CONFIG_KEYBOARD_ADC=m
  FILES:=$(LINUX_DIR)/drivers/input/keyboard/adc-keys.ko
  AUTOLOAD:=$(call AutoProbe,adc-keys,1)
endef

define KernelPackage/input-adc-keys/description
 Buttons/keys input driver for a resistor ladder connected on an ADC.
 The G68 board uses it with saradc channel 0 and maps the key to
 KEY_RESTART (long press = factory reset at runtime).
endef

$(eval $(call KernelPackage,input-adc-keys))
