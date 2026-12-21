#!/bin/bash
#
# diy-part2.sh —— 在 `./scripts/feeds install -a` 之后、`make defconfig` 之前执行
# 依据 Passwall 官方 README「方法2」+ Passwall2 单独仓库（2026-12 核实）
# 作用：移除 ImmortalWrt 自带旧核心库，换入 Passwall 组织维护的最新核心与 Passwall2

# 稳健定位源码根目录：workflow 执行本脚本时已在 openwrt/ 下；
# 若手动在仓库根目录运行，则进入 openwrt/。以是否存在 feeds/ 判断。
if [ ! -d feeds ]; then
  cd openwrt || { echo "找不到 openwrt 源码目录"; exit 1; }
fi
echo "当前目录: $(pwd)"

# 1) 移除 openwrt/immortalwrt feeds 自带的旧版核心库（避免版本冲突）
rm -rf feeds/packages/net/{xray-core,v2ray-geodata,sing-box,chinadns-ng,dns2socks,hysteria,ipt2socks,microsocks,naiveproxy,shadowsocks-rust,shadowsocksr-libev,simple-obfs,tcping,v2ray-plugin,xray-plugin,geoview,shadow-tls,smartdns}
# 清理因删除源而断裂的符号链接，避免 make 报 "No rule to make target"
find package/feeds -xtype l -delete 2>/dev/null || true

# 2) 拉入 Passwall 组织维护的最新核心包（xray-core / sing-box / geoview / v2ray-geoip 等）
git clone --depth 1 https://github.com/Openwrt-Passwall/openwrt-passwall-packages.git package/passwall-packages

# 3) 修复 Go 版本：Xray-core 26.11.9 的 go.mod 要求 Go >= 1.27，
#    而 ImmortalWrt 25.12 默认 Go 为 1.26，会导致 xray-core failed to build。
#    ImmortalWrt 25.12 官方源自带 golang1.27，把这些 Go 包改用 1.27 工具链。
#    （GO_HOST_VERSION 取自 PKG_BUILD_DEPENDS 中的 golang%/host）
find package/passwall-packages -name Makefile -exec sed -i 's|golang/host|golang1.27/host|g' {} \;
echo "Go 版本已切换到 1.27："
grep -r 'PKG_BUILD_DEPENDS.*golang' package/passwall-packages/*/Makefile | head -20

# 4) 移除 feeds 中过时的 Passwall LuCI（如有），换入官方最新 Passwall2
rm -rf feeds/luci/applications/luci-app-passwall2
git clone --depth 1 https://github.com/Openwrt-Passwall/openwrt-passwall2.git package/passwall2

# 5) 重新 install，让新克隆的包进入 menuconfig
./scripts/feeds install -a

# 5) 可选定制：默认 LAN IP / 主机名 / 时区
# 主路由默认 IP，按你内网规划修改（默认 192.168.1.1）
# sed -i 's/192.168.1.1/192.168.8.1/g' package/base-files/files/bin/config_generate
# sed -i 's/OpenWrt/DXP4800-Router/g' package/base-files/files/bin/config_generate

echo "===== diy-part2.sh 执行完毕：核心库已替换为 Passwall 最新版 + Passwall2 ====="
