# SPDX-License-Identifier: Apache-2.0
# Package the official Caddy binary without compiling Go source.
include $(TOPDIR)/rules.mk

PKG_NAME:=caddy-prebuilt
PKG_VERSION:=2.11.9
PKG_RELEASE:=1
PKG_SOURCE:=caddy_$(PKG_VERSION)_linux_amd64.tar.gz
PKG_SOURCE_URL:=https://github.com/caddyserver/caddy/releases/download/v$(PKG_VERSION)/
PKG_HASH:=5b8cb7faf8726a2028ad96a66e54e6e81e8f361bc6175e5d22bbd997cc5177fb
PKG_LICENSE:=Apache-2.0
PKG_LICENSE_FILES:=LICENSE
PKG_BUILD_DIR:=$(BUILD_DIR)/$(PKG_NAME)-$(PKG_VERSION)

include $(INCLUDE_DIR)/package.mk

# Do not alter the official already-stripped Go executable.
RSTRIP:=:

define Package/caddy-prebuilt
  SECTION:=net
  CATEGORY:=Network
  SUBMENU:=Web Servers/Proxies
  TITLE:=Caddy (official prebuilt binary)
  URL:=https://github.com/caddyserver/caddy
  DEPENDS:=@TARGET_x86_64 +ca-bundle
  CONFLICTS:=caddy
endef

define Package/caddy-prebuilt/description
  Official static Linux amd64 Caddy release binary with procd integration.
endef

define Build/Prepare
	mkdir -p $(PKG_BUILD_DIR)
	$(TAR) -xzf $(DL_DIR)/$(PKG_SOURCE) -C $(PKG_BUILD_DIR)
	test -s $(PKG_BUILD_DIR)/caddy
	test -s $(PKG_BUILD_DIR)/LICENSE
endef

define Build/Configure
endef

define Build/Compile
endef

define Package/caddy-prebuilt/install
	$(INSTALL_DIR) $(1)/usr/bin
	$(INSTALL_BIN) $(PKG_BUILD_DIR)/caddy $(1)/usr/bin/caddy
	$(INSTALL_DIR) $(1)/etc/init.d
	$(INSTALL_BIN) ./files/caddy.init $(1)/etc/init.d/caddy
	$(INSTALL_DIR) $(1)/etc/caddy
	$(INSTALL_CONF) ./files/Caddyfile.example $(1)/etc/caddy/Caddyfile.example
	$(INSTALL_DIR) $(1)/usr/share/licenses/caddy
	$(INSTALL_DATA) $(PKG_BUILD_DIR)/LICENSE $(1)/usr/share/licenses/caddy/LICENSE
	$(INSTALL_DIR) $(1)/lib/upgrade/keep.d
	$(INSTALL_DATA) ./files/caddy.keep $(1)/lib/upgrade/keep.d/caddy
endef

$(eval $(call BuildPackage,caddy-prebuilt))
