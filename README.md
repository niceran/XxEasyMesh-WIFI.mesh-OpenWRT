# XxEasyMesh 源码套件（BT-R320 / MediaTek 闭源驱动适配版）

这是一个**自包含**的 XxEasyMesh 插件源码文件夹，把 BT-R320 固件里用到的
XxEasyMesh 相关源码集中在一起，方便以后**重新编译固件时直接添加**，或**打包成独立插件**给其他同类设备使用。

所有内容都来自真机验证通过的版本，不依赖临时下载。

## 一、目录结构

```
XxEasyMesh/
├── README.md                          本说明
├── install.sh                         一键安装脚本（把源码装进 OpenWrt 编译树）
├── packages/
│   ├── xxeasymesh/                    守护进程包（预编译 aarch64 二进制，非交叉编译）
│   │   ├── Makefile
│   │   └── src/
│   │       ├── xxeasymeshd            Go 静态二进制，sha256=85713cf8...（勿改动）
│   │       ├── xxeasymesh.init        procd 启动脚本 -> /etc/init.d/xxeasymesh
│   │       ├── xxeasymesh.config      默认 UCI 配置  -> /etc/config/xxeasymesh
│   │       ├── xxeasymesh-join-ap.sh  一键转透明 AP   -> /usr/libexec/
│   │       ├── VERSION / ARCH / sha256sums.upstream
│   │       └── vendors/*.json         EasyMesh 厂商参数（mtk_turnkey / h3c）
│   └── luci-app-xxeasymesh/           LuCI 界面包（纯脚本 LUCI_PKGARCH:=all）
│       ├── Makefile
│       ├── htdocs/.../overview.js     概览页
│       └── root/...                   rpcd 脚本 / menu / acl / cgi 代理
└── files/                              闭源 mtwifi 兼容层 overlay（真机验证修复）
    ├── etc/init.d/xxeasymesh-compat
    ├── etc/uci-defaults/60-xxeasymesh-compat
    └── usr/share/xxeasymesh-compat/
        ├── hostapd-compat.uc
        └── sync-template.sh
```

## 二、来源与版本

| 组件 | 来源 | 说明 |
| --- | --- | --- |
| `xxeasymesh` | `qwe-qaq/Actions-PonWrt-AN758X` → `packages/xxeasymesh` | 2.0.3，上游只发 aarch64 预编译包，无源码；本包只做校验 + 安装 |
| `luci-app-xxeasymesh` | 同上仓库 → `packages/luci-app-xxeasymesh` | 纯 LuCI 界面，服务 → XxEasyMesh |
| `files/` 兼容层 | 本项目真机调试产出 | 修复闭源 mtwifi 下 WiFi 不上报、模板 SSID 不生效 |

脚本文件已统一转成 LF；`xxeasymeshd` 二进制保持原样（sha256 校验通过），**不要对它做换行转换**。

## 三、用法 A：编译固件时添加

在 OpenWrt/ImmortalWrt 源码根目录执行：

```bash
cd /path/to/your/openwrt
/path/to/XxEasyMesh/install.sh "$(pwd)" "$(pwd)/.config"
```

脚本会把两个源码包装进 `package/`、把兼容层装进 `files/`、并追加这几行编译选项：

```
CONFIG_PACKAGE_xxeasymesh=y
CONFIG_PACKAGE_luci-app-xxeasymesh=y
CONFIG_PACKAGE_kmod-nft-bridge=y
```

然后正常 `make defconfig && make -j`，或在云编译 workflow 里把本文件夹的 `packages/` 和 `files/` 对应放到仓库的 `package/`、`files/` 即可（BT-R320 仓库的 workflow 会自动 `mv files openwrt/files`）。

**重要：不用 mtk-easymesh 时不要同时编译它。** XxEasyMesh 与 `luci-app-mtk-easymesh` / `mtwifi-wapp` 是二选一，同时启用会互相改写无线配置。

## 四、用法 B：打包成独立插件

把 `packages/xxeasymesh` 与 `packages/luci-app-xxeasymesh` 整个目录拷进任意 OpenWrt 源码树的 `package/` 即可编译 ipk：

```bash
make package/xxeasymesh/compile V=s
make package/luci-app-xxeasymesh/compile V=s
# 产物在 bin/packages/.../
```

但要注意：**`files/` 兼容层不是 ipk 的一部分**，它是刷进 rootfs 的 overlay（开机自启服务）。如果只做 ipk 不给目标设备刷完整固件，需要把 `files/` 里的 4 个文件单独安装到设备对应路径：

```bash
scp files/usr/share/xxeasymesh-compat/* root@设备:/usr/share/xxeasymesh-compat/
scp files/etc/init.d/xxeasymesh-compat root@设备:/etc/init.d/
scp files/etc/uci-defaults/60-xxeasymesh-compat root@设备:/etc/uci-defaults/
ssh root@设备 '/etc/init.d/xxeasymesh-compat enable; /etc/init.d/xxeasymesh-compat start'
```

兼容层只针对**闭源 mtwifi 驱动**（BT-R320 / MT798x）。若目标设备用开源 `wpad` + mac80211（有标准 `hostapd.<ifname>` ubus 对象），则不需要这层，装两个包即可。

## 五、兼容层解决的两个问题（为什么需要 files/）

1. **WiFi 信息不上报**：预编译 Agent 按标准 OpenWrt 约定查找 `hostapd.<接口名>` ubus 对象读 BSS，但闭源 mtwifi 的 hostapd 只注册全局 `hostapd` 对象（且无 nl80211）。结果主节点一直 `has_wifi:false`、`bsses:null`。`hostapd-compat.uc` 用 ucode 发布 `hostapd.ra0`/`hostapd.rax0`（数据取自 `iwinfo`），恢复 BSS/客户端/信道上报。
2. **模板 SSID 不生效**：Agent 把模板写进 `default_radio0/1`，但这两个 section 在 mtwifi 下没有真实 netdev（ifname 为 `0`），实际广播走 `default_MT7981_1_1/2`。`sync-template.sh` 在模板变化时把 ssid/encryption/key 镜像到真实 section，并按需重载 radio。

`files/etc/init.d/xxeasymesh-compat`（`START=90`，早于 xxeasymesh 的 95）用 procd 托管两个守护并支持异常自动拉起；uci-defaults 负责首次启动 enable。

## 六、依赖与其他注意

- 依赖：`nftables` + `kmod-nft-bridge` + `ubus` + `jshn` + `rpcd`（BT-R320 的配置里已启用）。
- 架构：仅 **aarch64**（`xxeasymeshd` 是预编译 ARM64 静态二进制），其他架构不能用。
- 守护进程默认监听 `0.0.0.0:7890`，建议只在可信 LAN 内使用。
- 本套件用于**编译/打包**，不含刷机救砖材料。刷机前仍需备份原厂固件、eMMC 分区表、factory/EEPROM、MAC 与 U-Boot 环境变量，并遵守目标设备的 U-Boot 布局要求。

## 七、相关文件（本工作区）

- 固件仓库：`F:/WorkBuddy/2026-12-19-02-31-15/Actions-BT-R320-Immortalwrt`
- 兼容层补丁：`output/bt-r320-xxeasymesh-compat.patch`
- 编译说明：`output/编译说明.md`
- 资料库补丁：https://www.workbuddy.cn/space/d/FMZrSX4nRX9bRW50enuzwe
- **本套件 zip**：https://www.workbuddy.cn/space/d/FMFv87Yc0EzjbKY9XCCEcQ
