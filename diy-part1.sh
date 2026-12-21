#!/bin/bash
#
# diy-part1.sh —— 在 `./scripts/feeds update -a` 之前执行
# 本方案采用官方 README「方法2」：不改动 feeds.conf.default，
# 全部替换动作放到 diy-part2.sh（feeds install 之后）完成，更可控。
#
# 这里保留一个可选示例：如需更换 LuCI 主题，取消注释即可。
# sed -i 's/luci-theme-bootstrap/luci-theme-argon/g' feeds/luci/collections/luci/Makefile

echo "===== diy-part1.sh：无需前置改动（采用方法2，见 diy-part2.sh）====="
