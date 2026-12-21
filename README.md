# 绿联 DXP4800 虚拟机主路由固件（ImmortalWrt 25.12 + Passwall2/xray）

为绿联云 DXP4800（x86_64 / KVM 虚拟机）定制的主路由固件编译配置。
底座 **ImmortalWrt 25.12**（kernel 6.12），内置 **Passwall2 26.12.x + xray-core**，实现自动分流。

> 合规提示：Passwall2/xray 为网络代理技术，本文仅讨论技术实现。请遵守所在地法律法规，仅用于合法用途。

## 一、方案要点（2026-12-21 核实）

| 项 | 选择 | 理由 |
|---|---|---|
| 底座 | ImmortalWrt `openwrt-25.12` | x86 软路由首选，国内软件源，内核 6.12；官方源自带 xray-core/chinadns-ng 依赖 |
| 分流插件 | Passwall2（单独仓库）+ xray-core | 新装机首选，自动分流规则灵活；已迁移至 `Openwrt-Passwall` 组织 |
| 透明代理 | nftables（firewall4） | 25.12 默认 firewall4，Passwall2 的 Nftables 模式依赖 `kmod-nft-tproxy/socket` |
| 编译 | GitHub Actions 云端 | 本机 macOS 无法直接编译 OpenWrt，云端免装环境 |
| 网卡 | virtio + Intel（e1000e/igc） | DXP4800 虚拟机走 virtio 性能最佳；预留物理网卡直通驱动 |

当前版本：OpenWrt 稳定主线 25.12.6（2026-10-18）；ImmortalWrt 25.12（kernel 6.12）；
Passwall/Passwall2 26.12.13-1，Passwall2 内置 xray-core 26.10.31。

## 二、文件清单

| 文件 | 作用 |
|---|---|
| `.github/workflows/openwrt-builder.yml` | 云端编译工作流（基于 P3TERX/Actions-OpenWrt 模板改造） |
| `.config` | 编译种子配置（target + 软件包清单） |
| `diy-part1.sh` | feeds update 前的钩子（本方案留空，采用方法2） |
| `diy-part2.sh` | feeds install 后替换核心库、拉入 Passwall2 |
| `README.md` | 本文档 |

## 三、编译步骤（GitHub Actions）

1. 在 GitHub 新建一个空仓库（建议私有或公开均可，注意 Actions 免费额度）。
2. 把本目录所有文件（含 `.github` 隐藏目录）上传到该仓库根目录。
   - 用命令行最稳：
     ```sh
     cd openwrt-x86-passwall2
     git init && git add -A && git commit -m "init build config"
     git remote add origin https://github.com/<你的用户名>/<你的仓库>.git
     git branch -M main && git push -u origin main
     ```
3. 进入仓库 **Actions** 页 → 左侧选中 `Build OpenWrt (DXP4800 x86_64 + Passwall2)` → **Run workflow**。
4. 等待编译（通常 1.5–3 小时）。完成后在 Actions 右上角 **Artifacts** 下载，或到 **Releases** 下载。
   - 产物里找 `immortalwrt-x86-64-generic-squashfs-combined.img.gz`（及 `-efi` 版本）。
5. 若编译失败：进入失败的 workflow，展开 `Compile the firmware` 步骤看最后报错；
   最常见是某个包符号写错或源码拉取失败，把报错贴出来即可定位。

> 想改默认 LAN IP / 主机名 / 主题：编辑 `diy-part2.sh` 末尾被注释的 `sed` 行，取消注释并改成你的值。

## 四、部署到 DXP4800 虚拟机

> ⚠️ 刷机/替换主路由属高风险操作。先在现有网络旁路测试固件，确认分流正常后再切主路由；务必保留原网络配置的备份与回退路径。

### 4.1 创建虚拟机（绿联云 NAS 虚拟机管理器）

| 项 | 建议值 |
|---|---|
| 架构 | x86_64 |
| CPU | 2 核（DXP4800 的 Intel N100/N305 够用） |
| 内存 | ≥ 2 GB（跑 Passwall2 + xray 建议 2–4 GB） |
| 磁盘 | ≥ 8 GB（squashfs combined 镜像写入后剩余空间作 overlay） |
| 网卡 | 2 张 virtio 网卡（WAN + LAN） |
| 启动 | 若绿联虚拟机支持 UEFI，选 `-efi.img.gz` 镜像；否则用 combined 普通版 |

1. 把下载的 `.img.gz` 解压得到 `.img`（`gunzip xxx.img.gz`）。
2. 上传到绿联 NAS 存储，在虚拟机管理器里新建虚拟机，磁盘挂载该 `.img`。
3. 添加两张网卡，均选 **virtio** 模型：
   - 网卡1 → 桥接到接光猫/入户网的物理口（WAN）
   - 网卡2 → 桥接到内网交换机/AP 的物理口（LAN）
4. 启动虚拟机，控制台确认系统起来。

### 4.2 初始网络确认（在虚拟机控制台执行）

```sh
# 查看网卡是否被识别（应为 eth0 / eth1）
ip link
# 查看默认 IP（ImmortalWrt x86 默认 192.168.1.1）
uci show network.lan.ipaddr
```

- 若只有一张网卡被识别：确认虚拟机网卡模型是 virtio，且内核已含 `kmod-virtio-net`（本配置已勾选）。
- ImmortalWrt x86 默认 **eth0 为 LAN、eth1 为 WAN**（与部分固件相反），用 `ip link` 对照 MAC 地址确认哪张接外网，再在 LuCI → 网络 → 接口里把接光猫的口设为 WAN。

### 4.3 双网口主路由接线

- 光猫/入户网线 → DXP4800 物理口1 → 虚拟机网卡1（WAN，DHCP 或 PPPOE 拨号）
- 内网交换机/AP → DXP4800 物理口2 → 虚拟机网卡2（LAN，默认 192.168.1.1/24，开 DHCP）
- 电脑接内网口，浏览器打开 `http://192.168.1.1`，默认无密码（首次登录后立即设置密码）。

## 五、Passwall2 自动分流配置

1. LuCI → **服务 → PassWall2**。
2. **基本设置**：
   - 主节点：选你的代理节点（支持 VLESS / Trojan / VMess / Hysteria2 等，均走 xray-core）。
   - DNS：建议开启 `chinadns-ng` 或使用 Passwall2 内置 DNS 处理，防污染。
   - 透明代理模式：nftables 由内核模块接管，保持默认即可。
3. **分流规则**（自动分流核心）：
   - 常用做法：国内域名/IP 直连，国外走代理；可加载订阅的规则集。
   - 按设备分流：在「访问控制」里给指定 MAC 设置直连/代理，比方电视、IoT 设备直连。
4. 保存并应用，等待服务重启。

### 验收清单（分流是否真的生效）

> 原则：配置写了 ≠ 程序读了 ≠ 行为变了。必须在**真实客户端**上验，路由器本机行为可能不同。

```sh
# 1) 出口 IP —— 在已接入的电脑上执行，确认出口变成代理地区
curl -4 -s https://api.ipify.org && echo

# 2) DNS 污染检查 —— 在路由器上执行，代理域名不应返回国内污染 IP
nslookup google.com 127.0.0.1

# 3) 直连域名抽查 —— 国内站点应直连、延迟正常
curl -4 -o /dev/null -w '%{http_code} %{time_total}\n' https://www.qq.com

# 4) 确认 xray 进程在跑
ps | grep -i xray
```

- 防火墙是 nftables（fw4）时，`iptables -t nat -S` 恒为空，**不能**据此判断规则没生成；用 `nft list ruleset | grep -i passwall` 查。
- WebRTC 泄露、IPv6 双栈流量路径也要确认（有 IPv6 时尤其注意 v6 是否走了代理）。

## 六、回滚与兜底

- 固件不适配/启动异常：DXP4800 虚拟机关机后重新挂载旧镜像 `.img` 即可恢复，虚拟机磁盘是独立文件，互不影响。
- 配置改坏：LuCI → 系统 → 备份/升级，用之前导出的配置备份恢复；或控制台 `firstboot` 恢复出厂。
- 分流失效排查顺序：`ps | grep xray`（进程）→ `logread | grep -i passwall`（日志）→ `nslookup`（DNS）→ `curl ipify`（出口）。
- 编译失败：把 workflow 中 `Compile the firmware` 步骤末尾报错贴出，定位是包符号、源码拉取还是依赖冲突。

## 七、常见坑（提前规避）

- **不要同时开两个代理插件**（如 Passwall2 和 OpenClash），重定向规则会互相覆盖，表现为时通时断。本固件只编译了 Passwall2。
- **dnsmasq-full 与 dnsmasq 互斥**：配置里已 `CONFIG_PACKAGE_dnsmasq is not set`，避免替换冲突。
- **kmod 与内核版本匹配**：本配置包与 ImmortalWrt 25.12（kernel 6.12）源码同源编译，不存在 kmod 不匹配问题。
- **默认分区偏小**：ImmortalWrt x86 默认 rootfs 约 300MB 起；squashfs combined 镜像写入后 overlay 会用到剩余磁盘，建议虚拟磁盘给到 8GB 以上。
