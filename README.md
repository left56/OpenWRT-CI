# 高质量<免费>交流群

[IPQ技术讨论群](https://qm.qq.com/q/v7nMhzB4oU)

# 高质量<付费>中转站

[Krill-Code](https://www.krill-code.com/register?invite=959NHQCZGT)

# 本地编译器

https://github.com/VIKINGYFY/OWRT-Tools.git

# 自用修改版插件

https://github.com/VIKINGYFY/packages.git

# OpenWRT-CI

官方版：

https://github.com/immortalwrt/immortalwrt.git

自用版：

https://github.com/VIKINGYFY/immortalwrt.git

# U-BOOT

高通版-沉心：

https://github.com/chenxin527/uboot-qsdk12.5-build.git

高通版-小猪：

https://github.com/1980490718/u-boot-2016.git

联发科-全新版：

https://github.com/VIKINGYFY/UBOOT-CI/releases

联发科-官方版：

https://drive.wrt.moe/uboot/mediatek

# 固件简要说明

本 Fork 只编译 `VIKINGYFY/immortalwrt` 的 `owrt` 分支。

- 构建目标：Qualcomm IPQ95XX / Xiaomi BE7000（非 ES），`qualcommbe-ipq95xx-xiaomi_be7000`；另提供 x86_64 通用 PC / 虚拟机镜像。
- 软件包：禁用 `luci-app-homeproxy`、`daed` 和 `dae`；通过 [kenzok8/openwrt-honk](https://github.com/kenzok8/openwrt-honk) 引入 `honk` + `luci-app-honk`。两种平台均移除 MosDNS 和集客 AC，保留 Honk 所需的 GeoIP/GeoSite 数据包，均包含 `nlbwmon` + `luci-app-nlbwmon` + 简体中文翻译。
- BE7000：启用 `easytier-noweb`、`luci-app-easytier`、`luci-i18n-easytier-zh-cn`、`unzip`、`iftop`；继续排除 Samba4，不启用 EasyTier 内置 Web Console。
- x86_64：启用完整版 `easytier`（含 Web Console）、`luci-app-easytier`、`luci-i18n-easytier-zh-cn`、`unzip`、`iftop`、`tcpdump`、`iperf3`。Caddy 使用 `caddy-prebuilt` 本地包，从 [Caddy 官方 Release](https://github.com/caddyserver/caddy/releases/tag/v2.11.9) 下载固定版本 Linux amd64 二进制，按 SHA-256 校验，不编译源码；安装 `/usr/bin/caddy` 和 `/etc/init.d/caddy`，需自行创建 `/etc/caddy/Caddyfile`（提供 `.example`），再启动服务。
- 额外内核支持：使用固件内置 BTF 供 honk eBPF CO-RE 使用；保留既有 XDP 配置。
- 工作流：每日约 05:21（北京时间）通过 `Auto-Clean` 完成后触发 `IPQ95XX-BE7000`；也可以手动运行。
- 测试工作流：`IPQ95XX-TEST` 默认仅验证并发布最终 `.config`；正式编译请用 `IPQ95XX-BE7000`。
- 容量门禁：构建后解析 factory UBI 卷表，按 BE7000 实测 UBI 几何估算 autoresize 后 Overlay 空间；预计可用空间低于 5 MiB 时阻止发布。
- Release：BE7000 附带 UBI 布局报告；x86_64 使用 ext4 根文件系统、1 GiB 虚拟磁盘，输出 BIOS / UEFI、QCOW2 / VMDK 镜像。两种平台的 Release 说明按目标独立生成，避免 x86_64 错误标注为 BE7000。
- honk：本仓库两种目标当前使用 Linux 6.18，符合 kenzok8 稳定版的 Linux 6.12+ 要求。CI 从固定的 Honk 源码提交构建核心，并应用 `.github/patches/honk-reality-client-version.patch`，将 REALITY 握手客户端版本标识设为 `26.11.9`，用于通过 Xray v26.7.11+ 默认 `minClientVer=26.3.27` 检查；这只是兼容性标记，不代表 Honk 使用 Xray 代码。CI 仅为当前目标架构构建（BE7000=aarch64、x86_64=x86_64），并通过本地文件源打包，避免回退到未打补丁的预编译核心。honk + Doona 资源可能增加镜像体积，BE7000 必须通过 UBI 容量门禁后才能发布；XHTTP/REALITY 仍需实机验证。

固件信息里的时间为编译开始时间，便于核对上游源码提交。

# 目录简要说明

workflows——自定义CI配置

Scripts——自定义脚本

Config——自定义配置

## Star History

<a href="https://www.star-history.com/?repos=vikingyfy%2Fopenwrt-ci&type=date&legend=top-left">
 <picture>
   <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/chart?repos=vikingyfy/openwrt-ci&type=date&theme=dark&legend=top-left" />
   <source media="(prefers-color-scheme: light)" srcset="https://api.star-history.com/chart?repos=vikingyfy/openwrt-ci&type=date&legend=top-left" />
   <img alt="Star History Chart" src="https://api.star-history.com/chart?repos=vikingyfy/openwrt-ci&type=date&legend=top-left" />
 </picture>
</a>
