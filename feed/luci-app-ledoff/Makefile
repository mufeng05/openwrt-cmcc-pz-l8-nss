# SPDX-License-Identifier: GPL-2.0-only
#
# LED off: turn every panel LED off during a daily window, or all day.
#
# Ported unmodified from Quens/rtl9617c-immortalwrt (package/luci-app-ledoff,
# master as of 2026-12-17), where it has been verified working.  The package
# itself is board-agnostic: it walks /sys/class/leds and saves/restores each
# LED's trigger and brightness.  The two rtl9617c-only steps are guarded and
# no-ops here (no /etc/init.d/pon-leds, no lan1 interface and no *mdio:* PHY
# LED on the PZ-L8 / Magic boards):
#
#   * apply_off stops /etc/init.d/pon-leds while the LEDs are forced off;
#   * sync_lan_led_to_link mirrors lan1's carrier onto the RTL8221B PHY LEDs.

include $(TOPDIR)/rules.mk

PKG_VERSION:=1.0.0
PKG_RELEASE:=1

LUCI_TITLE:=LuCI LED off control (schedule or all-day)
LUCI_DESCRIPTION:=Turn off all panel LEDs during a daily time window or all day
LUCI_DEPENDS:=+luci-base
LUCI_PKGARCH:=all
PKG_LICENSE:=GPL-2.0-only

include $(TOPDIR)/feeds/luci/luci.mk

# call BuildPackage - OpenWrt buildroot signature
