# OPLUS-ACE-6T_Kernel

[![Build](https://github.com/KDJCPM/OPLUS-ACE-6T_Kernel/actions/workflows/build.yml/badge.svg)](https://github.com/KDJCPM/OPLUS-ACE-6T_Kernel/actions/workflows/build.yml)
[![Release](https://img.shields.io/github/v/release/KDJCPM/OPLUS-ACE-6T_Kernel?label=AK3)](https://github.com/KDJCPM/OPLUS-ACE-6T_Kernel/releases)

> 一加 ACE 6T（PLR110 / sm8845 / canoe）**6.12.38** 内核云端编译项目
> Droidspaces 完整容器支持 · KernelSU Next / BakaSU / SukiSU / 原版 KernelSU（可选）· SUSFS（源可自定义）· AK3 刷机包
> **全部编译在 GitHub Actions 完成，无需本地环境**

---

## 一、项目简介

本仓库用于为一加 ACE 6T 构建支持 **Droidspaces** 完整容器能力的内核，并打包成
AnyKernel3（AK3）刷机包，通过 GitHub Actions 一键云编译。

* 目标设备：一加 ACE 6T（PLR110，骁龙 8 系 sm8845，代号 canoe / sun）
* 目标内核：`6.12.38`（Android 16 / ColorOS 16）
* 内核源码（官方 OnePlusOSS，分支 `oneplus/sm8845_b_16.0.0_ace_6t`）：
  * **本项目直接编译**：`OnePlusOSS/android_kernel_common_oneplus_sm8845`（即 boot 内的 GKI/OKI common 内核 Image）
  * 厂商模块 / 设备树源码（本项目的 AK3 只替换 boot 的 Image，不重新打包 vendor_dlkm，
    厂商模块保持官方版本以维持 kABI 兼容，故无需编译这两者；如需完整重编模块可自行接入）：
    `OnePlusOSS/android_kernel_modules_and_devicetree_oneplus_sm8845`、
    `OnePlusOSS/android_kernel_oneplus_sm8845`
* 编译方式：GitHub Actions（`ubuntu-24.04`）+ AOSP LLVM/Clang 19 + Rust 1.82.0 +
  `make gki_defconfig && make Image`（与参考工程 cctv18 相同的成熟编译链路）
* 产物：`AK3_OP-ACE-6T_android16-6.12.38_<KSU>_SUSFS<true/false>_<时间>.zip`

> 只替换 boot 分区的内核 Image，**不**改动 vendor_dlkm / system_dlkm 中的厂商模块，
> 因此必须保证内核 kABI 与 vermagic 与官方内核一致（见下文“关键技术说明”）。

---

## 验证状态（2026-11-29）

本项目已通过真实 GitHub Actions 流水线多次验证。最新验证（含 **自定义 SUSFS 源** 功能）：
Run [`46863398045`](https://github.com/KDJCPM/OPLUS-ACE-6T_Kernel/actions/runs/46863398045)
（提交 `696f734`，输入 `susfs_repo=cctv18/susfs4oki`、`susfs_ref` 留空自动探测），
产物自动发布：[Release `OPLUS-ACE-6T-20261202-185407`](https://github.com/KDJCPM/OPLUS-ACE-6T_Kernel/releases/tag/OPLUS-ACE-6T-20261202-185407)；
此前默认参数验证 Run：[`46232113830`](https://github.com/KDJCPM/OPLUS-ACE-6T_Kernel/actions/runs/46232113830)。

| 校验项 | 结果 |
|---|---|
| 内核编译（Clang 19 + Rust 1.82，`make gki_defconfig && make Image`） | ✅ 成功（本地交叉复验同样 0 error，`EXIT=0`） |
| 「完整内核要求」要求项 | ✅ 满足 61 项 / 不适用 7 项 / **未满足 0 项** |
| 相对 `config.gz` 基线“不少于” | ✅ 回归 0 项 / 跳过 0 项 |
| 内核 uname / vermagic | ✅ `6.12.38-android16-5-g8c67d4274c0a-ab14275539-4k`，`SMP preempt mod_unload modversions aarch64` |
| AK3 产物 | ✅ 约 20.1 MB（Image 41.6 MB + AnyKernel3），已自动发布到 Releases |
| KernelSU Next 版本 | `33752`（pershoot dev-susfs 分支，随上游更新，以 AK3 构建信息为准） |
| SUSFS | ✅ 自动获取 `cctv18/susfs4oki` `oki-android16-6.12` 补丁 |
| KSU 版本锁定（`ksu_commit`） | ✅ 两种管理器均验证通过：<br>• Run [`47489357248`](https://github.com/KDJCPM/OPLUS-ACE-6T_Kernel/actions/runs/47489357248)：`ksu_type=ksu` + `ksu_commit=f49be695` → 日志 `KernelSU 已锁定到指定版本: f49be695 (f49be6952c43)`，AK3 构建信息 `KSU 提交: f49be6952c43 (按输入锁定: f49be695)`，SUSFS 成功启用；[Release `OPLUS-ACE-6T-20261205-144553`](https://github.com/KDJCPM/OPLUS-ACE-6T_Kernel/releases/tag/OPLUS-ACE-6T-20261205-144553)<br>• Run [`47490990274`](https://github.com/KDJCPM/OPLUS-ACE-6T_Kernel/actions/runs/47490990274)：`ksu_type=bakasu` + `ksu_commit=0f525a115ef1` → `KSU 提交: 0f525a115ef1 (按输入锁定: 0f525a115ef1)`、`BakaSU 35302`；[Release `OPLUS-ACE-6T-20261205-151046`](https://github.com/KDJCPM/OPLUS-ACE-6T_Kernel/releases/tag/OPLUS-ACE-6T-20261205-151046)<br>两次构建配置校验均为 61/7/0、基线 0 回归 |
| SUSFS 可选（`ksunext` 关闭 SUSFS） | ✅ Run [`47625205517`](https://github.com/KDJCPM/OPLUS-ACE-6T_Kernel/actions/runs/47625205517)：`ksu_type=ksunext` + `susfs_enable=false` 编译成功，AK3 为 `KernelSU-Next_SUSFSfalse`（`KernelSU-Next 33758`，tracepoint hook 模式）；[Release `OPLUS-ACE-6T-20261206-161526`](https://github.com/KDJCPM/OPLUS-ACE-6T_Kernel/releases/tag/OPLUS-ACE-6T-20261206-161526)（配置校验 61/7/0、基线 0 回归） |
| BakaSU 管理器 | ✅ Run [`47476957584`](https://github.com/KDJCPM/OPLUS-ACE-6T_Kernel/actions/runs/47476957584)：`ksu_type=bakasu` + SUSFS 编译成功，AK3 构建信息为 `BakaSU 35304`；[Release `OPLUS-ACE-6T-20261205-122242`](https://github.com/KDJCPM/OPLUS-ACE-6T_Kernel/releases/tag/OPLUS-ACE-6T-20261205-122242)（配置校验 61/7/0、基线 0 回归） |
| SukiSU 选项 / 无 SUSFS 模式 | ✅ Run [`47478387988`](https://github.com/KDJCPM/OPLUS-ACE-6T_Kernel/actions/runs/47478387988)：`ksu_type=sukisu`（重定向 BakaSU）+ `susfs_enable=false`（自动走 BakaSU tracepoint hook）编译成功，AK3 为 `SukiSU_SUSFSfalse`；[Release `OPLUS-ACE-6T-20261205-124353`](https://github.com/KDJCPM/OPLUS-ACE-6T_Kernel/releases/tag/OPLUS-ACE-6T-20261205-124353) |
| 自定义 SUSFS 源 | ✅ Run [`46863398045`](https://github.com/KDJCPM/OPLUS-ACE-6T_Kernel/actions/runs/46863398045)：输入栏填写 `susfs_repo=cctv18/susfs4oki`（简写）+ 留空 ref 自动探测，AK3 构建信息记录 `SUSFS 源: https://github.com/cctv18/susfs4oki#oki-android16-6.12@2ea91d1` |
| 原版 KernelSU 变体 | ✅ Run [`46232120589`](https://github.com/KDJCPM/OPLUS-ACE-6T_Kernel/actions/runs/46232120589)：编译成功；SUSFS 补丁不兼容时自动回退为无 SUSFS（配置校验仍 61/7/0、基线 0 回归） |

> 说明：`lz4 1.10.0 / zstd 1.5.7` 补丁在当前内核源码中**已内置**，脚本会自动识别并整体跳过
> （日志中会看到 `[WARN] 补丁与当前源码不匹配……整体跳过`，属正常现象）。

---

## 二、已实现的 Droidspaces「完整内核要求」

`完整内核要求.txt` 中 non-GKI 与 GKI 两套配置取并集，逐项落实：

| 要求 | 状态 | 说明 |
|---|---|---|
| IPC：`SYSCTL` `SYSVIPC` `POSIX_MQUEUE` | ✅ | |
| 命名空间：`NAMESPACES` `PID_NS` `UTS_NS` `IPC_NS` `NET_NS` `USER_NS` | ✅ | |
| Seccomp：`SECCOMP` `SECCOMP_FILTER` | ✅ | |
| Cgroup：`CGROUPS` `CGROUP_SCHED` `FAIR_GROUP_SCHED` `CGROUP_FREEZER` `CGROUP_NET_PRIO` | ✅ | |
| Cgroup 设备/进程限制：`CGROUP_DEVICE` `CGROUP_PIDS` | ✅ | 通过 fulldocker ABI 补丁安全开启 |
| 资源限制：`MEMCG` `CFS_BANDWIDTH` `CGROUP_CPUACCT` | ✅ | |
| `DEVTMPFS` / `OVERLAY_FS` / `TMPFS_POSIX_ACL` / `TMPFS_XATTR` | ✅ | |
| 固件加载：`FW_LOADER` `FW_LOADER_USER_HELPER` `FW_LOADER_COMPRESS` | ✅ | |
| 网络隔离：`VETH` `BRIDGE` `BRIDGE_NETFILTER` `NETFILTER` `NETFILTER_ADVANCED` `NF_CONNTRACK` `NF_TABLES` `IP_NF_*` `NF_NAT*` `IP_ADVANCED_ROUTER` `IP_MULTIPLE_TABLES` | ✅ | |
| IPv6 NAT（NAT66）：`IP6_NF_NAT` `IP6_NF_TARGET_MASQUERADE` 等 | ✅ | 附带 `config.patch` 规避部分机型 vintf 检查 |
| `MACVLAN`（macvlan 模式） | ✅ | |
| NTsync：`NTSYNC` | ✅ | 对应 `ntsync_compat_android16-6.12.patch` |
| UFW / Fail2ban：`IP_SET*` `NETFILTER_XT_SET` `XT_TARGET_LOG` `XT_MATCH_RECENT` 等 | ✅ | 默认开启，可用 `net_ext=false` 关闭 |
| `ANDROID_PARANOID_NETWORK=n` | ✅ | 6.12 已无此符号，等价于关闭 |
| `CONFIG_MEMCG_SWAP` | ⚠️ 不适用 | 6.12 已移除该选项；`MEMCG` 下 swap 计费始终启用 |
| `NF_CONNTRACK_IPV4` / `NF_NAT_IPV4` / `NF_CONNTRACK_IPV6` / `NF_NAT_IPV6` / `NF_CONNTRACK_NETLINK` | ⚠️ 不适用 | 旧版符号，5.x 起合并进 `NF_CONNTRACK` / `NF_NAT`，6.12 不存在 |
| `CGROUP_DEVICE` `CGROUP_PIDS` 的 kABI 风险 | ✅ | 由 `fulldocker` 补丁把 4 个新增 cgroup 子系统移入 ext 私有分配，冻结数组长度不变 |

此外，构建产物会自带 **配置校验报告**（`config_report.txt`），自动核对：

1. 上述要求项是否全部满足；
2. 相对 `configs/stock.config.gz`（一加 ACE 6T 官方 Gold_bug 内核配置基线）
   是否“不少于”：基线中 `=y` 的必须仍为 `=y`，`=m` 的至少仍为 `=m`。

---

## 三、KernelSU / SUSFS

| 选项 | 说明 |
|---|---|
| `ksu_type=ksunext` | **KernelSU Next（默认）**，来自 `pershoot/KernelSU-Next` 的 `dev-susfs` 分支，内置 SUSFS 支持，并附带 WildKSU / pershoot 管理器签名补丁 |
| `ksu_type=bakasu` | **BakaSU**（前身 ReSukiSU，参考工程 cctv18 的默认分支），来自 `Baka-SU/BakaSU`；内置 SUSFS inline hook，并默认开启 `CONFIG_KSU_MULTI_MANAGER_SUPPORT`，兼容多管理器 |
| `ksu_type=sukisu` | **SukiSU Ultra**：按参考工程做法重定向到 BakaSU 源码（SukiSU 长期未维护，BakaSU 管理器兼容 SukiSU Ultra 管理器），日志会给出提示 |
| BakaSU 说明 | BakaSU 编译过程中会自动执行 `headers_install` 以启用 preinit；因此内核侧不定义 `KSU_NO_PREINIT`（与 KernelSU Next 的处理相反，脚本会自动区分） |
| **KSU 版本锁定** | 通过输入栏 `ksu_commit` 指定内置管理器的 commit/tag/分支，留空=最新。等价于手工执行：<br>`git clone https://github.com/tiann/KernelSU.git KernelSU && cd KernelSU && git checkout f49be695`<br>支持所有 `ksu_type`：脚本会把该 ref 作为 setup.sh 的 checkout 目标，并**校验 HEAD 确实等于该版本**（不存在/切换失败会直接报错）。实际提交会写入 AK3 构建信息 `KSU 提交` 字段 |
| `ksu_type=ksu` | 原版 KernelSU（tiann/KernelSU，**实验性**：SUSFS 补丁与当前上游源码可能不兼容，脚本会自动回退为无 SUSFS 构建；需要 SUSFS 请用 `ksunext`） |
| `ksu_type=none` | 不内置 KernelSU（仍可刷入后配合其他 root 方案） |
| `susfs_enable=true` | 默认自动拉取 `cctv18/susfs4oki` 对应 `oki-android16-6.12` 分支的 SUSFS 补丁与源码，自动匹配内核版本 |
| **SUSFS 源自定义** | 工作流输入栏 `susfs_repo` / `susfs_ref` 可指定任意 SUSFS 源：<br>• `susfs_repo=https://github.com/owner/repo`（或 `owner/repo` 简写、本地镜像路径）<br>• `susfs_ref` 指定分支/标签/commit；留空自动探测 `oki-android16-6.12` → `oki-6.12` → `android16-6.12` → `main` → `master` → 默认分支<br>• 脚本会在源仓库的 `kernel_patches/` 中自动定位适配 6.12 的 `50_add_susfs_*.patch`，并记录实际使用的 `仓库#ref@commit` 到 AK3 构建信息中 |
| SUSFS 可选 | `susfs_enable` 可独立开关（默认开启）。关闭时各管理器自动使用非 SUSFS 模式：<br>• `ksunext`：KernelSU Next 使用 tracepoint hook（依赖 `CONFIG_KPROBES`，内核已启用）<br>• `bakasu`/`sukisu`：BakaSU 使用 tracepoint hook（Kconfig 默认 choice）<br>• `ksu`：原版 KernelSU 按自带 hook 方式构建 |

> SUSFS 为**自动获取**：脚本按 `android16` + `6.12` 自动选择补丁，无需手工指定版本。

---

## 四、如何使用（GitHub Actions 云编译）

1. Fork 或直接使用本仓库（`KDJCPM/OPLUS-ACE-6T_Kernel`）；
2. 进入 **Actions → 一加 ACE 6T (sm8845) 内核构建 6.12.38 → Run workflow**；
3. 按需选择参数（一般保持默认即可）：

| 输入 | 默认 | 说明 |
|---|---|---|
| `ksu_type` | `ksunext` | KernelSU 管理器：`ksunext`(KernelSU Next) / `bakasu`(BakaSU) / `sukisu`(SukiSU，重定向到 BakaSU) / `ksu`(原版) / `none` |
| `ksu_commit` | 空（最新） | **KernelSU 管理器版本锁定**：填写 commit 哈希 / tag / 分支，即内置该指定版本的 KSU；留空则跟随上游最新。例：`f49be695` |
| `susfs_enable` | `true` | 是否启用 SUSFS（对所有管理器均为可选项；关闭后自动使用对应管理器的非 SUSFS hook 模式） |
| `susfs_repo` | `https://github.com/cctv18/susfs4oki` | **SUSFS 源仓库**：支持完整 URL / `owner/repo` 简写 / 本地镜像路径，可换成任意含 `kernel_patches` 的 SUSFS 源 |
| `susfs_ref` | 空（自动） | SUSFS 源分支/标签/commit；留空或 `auto` 时自动探测 `oki-android16-6.12` → `oki-6.12` → `android16-6.12` → `main` → `master` → 默认分支 |
| `droidspaces_mode` | `full` | `full` 开启完整要求；`false` 不集成 Droidspaces 补丁 |
| `cgroup_pids` | `true` | `--pids-limit`（full 模式由 ABI 补丁保证安全） |
| `cgroup_device` | `true` | `--device`（full 模式由 ABI 补丁保证安全） |
| `net_ext` | `true` | ipset / iptables / UFW / Fail2ban |
| `lz4_enable` | `true` | lz4 1.10.0 + zstd 1.5.7（新源码已内置时自动跳过） |
| `adios_enable` | `true` | ADIOS I/O 调度器（参考基线包含，保证“不少于”） |
| `bbr_enable` | `false` | TCP 拥塞控制算法（`false`/`true`/`default`） |
| `kernel_release` | `android16-5-g8c67d4274c0a-ab14275539-4k` | **关键**：内核 uname 后缀，必须与官方内核完全一致 |
| `kernel_suffix` | 空 | 自定义后缀（追加在默认后缀之后） |
| `source_ref` | `oneplus/sm8845_b_16.0.0_ace_6t` | 内核源码分支，可填 commit 锁定版本 |

4. 编译约需 20~40 分钟；成功后 Actions 页面与 **Releases** 中可直接下载 AK3 zip。

---

## 五、刷入方法

> ⚠️ 刷内核有风险，请务必先备份 `boot` 分区（可用 [KernelFlasher](https://github.com/capntrips/KernelFlasher) 等）。

任选其一：

1. 已 root：用 [HorizonKernelFlasher](https://github.com/libxzr/HorizonKernelFlasher/releases)
   或 KernelSU 管理器直接刷入 AK3 zip；
2. Recovery（TWRP 等）：进入 Recovery 刷入 AK3 zip；
3. 重启后打开 Droidspaces → 设置 → 检查要求，确认全部通过。

---

## 六、关键技术说明（必读）

### 1. 为什么必须匹配 `kernel_release`（vermagic）

Android GKI 设备的 `vendor_dlkm` / `system_dlkm` 里的厂商内核模块带有
`vermagic`（内核版本串）和符号 CRC 校验。本项目只替换 boot 中的 Image，
若内核 `uname -r` 与官方不一致，厂商模块会**拒绝加载 → 无法开机 / WiFi 失效**。
因此默认把后缀固定为官方值：

```
6.12.38-android16-5-g8c67d4274c0a-ab14275539-4k
```

* 官方系统升级后若 `adb shell uname -r` 的后缀变化，请把 `kernel_release`
  改成新的后缀再编译；
* 不确定时可在设备 shell 执行 `uname -r`，去掉前缀 `6.12.38-` 后填入。

### 2. 为什么需要 fulldocker ABI 补丁

`CONFIG_CGROUP_DEVICE` / `CONFIG_CGROUP_PIDS`（以及 `CGROUP_MISC` / `CGROUP_PERF`）
会向 `enum cgroup_subsys_id` 增加子系统，导致 `struct cgroup` / `struct css_set`
等大量导出符号的 CRC 变化，厂商模块随即拒绝加载（Droidspaces 官方文档明确警告）。

`patches/core/0001-fulldocker-gki-6.12.patch` 的做法：

* 把新增的 4 个 cgroup 子系统移到枚举末尾，冻结的子系统 ID 与数组长度保持不变；
* 4 个新子系统的 `css` 存放到 `css_set` / `cgroup` 私有扩展（ext）中，
  指针复用 Android KABI 预留（`ANDROID_KABI_RESERVE` / `ANDROID_BACKPORT_RESERVE`）；
* 同时用预留 padding 重排 `struct net` / `netns_*` / netfilter / SCTP / MPLS 等
  与网络命名空间相关的结构，使 `NET_NS` + nftables + NAT 全功能开启时 ABI 不变。

> **注意**：full 模式下 4 个 cgroup 开关是“联动”的，脚本中由配置片段统一开启，
> 不要单独关闭其中某个（会破坏上述 ext 布局）。

### 3. 6.12 已不存在的旧符号

要求清单中的 `MEMCG_SWAP`、`NF_CONNTRACK_IPV4`、`NF_NAT_IPV4`、
`NF_CONNTRACK_IPV6`、`NF_NAT_IPV6`、`NF_CONNTRACK_NETLINK`、
`ANDROID_PARANOID_NETWORK` 在 6.12 内核已移除或被合并，
脚本与校验器会标记为“不适用 / 已满足”并说明原因，不影响功能。

### 4. 与参考工程的差异

* 参考工程 ③（cctv18/oppo_oplus_realme_sm8850）使用其 fork 的源码；本项目直接使用
  **OnePlusOSS 官方源码**（可用 `source_ref` 锁定 commit）；
* 参考工程仅在“保守模式”开启命名空间；本项目新增 fulldocker ABI 补丁，
  **首次在 ACE 6T 上把 `CGROUP_DEVICE` / `CGROUP_PIDS` 等完整要求全部打开**；
* 附带自动配置校验（要求项 + 基线不少于），并写入 AK3 包内报告。

---

## 七、仓库结构

```
OPLUS-ACE-6T_Kernel/
├── .github/workflows/build.yml      # 云编译工作流（workflow_dispatch）
├── scripts/
│   ├── build.sh                     # 主构建脚本（下载源码/工具链/补丁/编译/打包）
│   ├── susfs_fetch.sh               # SUSFS 源获取（支持自定义 repo/ref + 自动探测）
│   └── verify_config.py             # 内核配置校验器（要求项 + 基线不少于）
├── configs/
│   ├── droidspaces.config           # Droidspaces 完整支持配置片段
│   ├── requirements.txt             # 「完整内核要求.txt」整理后的要求项
│   └── stock.config.gz              # 参考基线（官方 Gold_bug 内核 .config）
├── patches/
│   ├── core/0001-fulldocker-gki-6.12.patch   # cgroup/netns ABI 安全大补丁
│   ├── droidspaces/                 # 一加平台修复 + NTsync + OKI sysvipc 补丁
│   ├── cgroup/                      # 仅 pids 的保守 ABI 补丁（standard 模式备用）
│   ├── optional/                    # ADIOS / lz4 / zstd（可选）
│   └── misc/                        # config.patch / apk_sign.patch
└── AK3/                             # AnyKernel3 刷机包模板
```

---

## 八、本地调试（可选）

本项目设计为**只在 Actions 编译**。如需本地复现，可安装
`build-essential bison flex bc libssl-dev libelf-dev dwarves aria2 zip unzip`
后执行：

```bash
KSU_TYPE=ksunext SUSFS_ENABLE=true DROIDSPACES_MODE=full \
KERNEL_RELEASE=android16-5-g8c67d4274c0a-ab14275539-4k \
bash scripts/build.sh
```

---

## 九、鸣谢

* [Droidspaces-OSS](https://github.com/ravindu644/Droidspaces-OSS) / [Droidspaces_Kernel_patch](https://github.com/Goldzxcbug/Droidspaces_Kernel_patch)
  —— 容器支持配置与 GKI 补丁
* [superturtlee/android_kernel_builder](https://github.com/superturtlee/android_kernel_builder)
  —— fulldocker GKI 6.12 ABI 安全补丁
* [cctv18/oppo_oplus_realme_sm8850](https://github.com/cctv18/oppo_oplus_realme_sm8850)
  —— 6.12.38 云编译流程与工具链
* [WildKernels/OnePlus_KernelSU_SUSFS](https://github.com/WildKernels/OnePlus_KernelSU_SUSFS)
  —— KernelSU Next + SUSFS 自动获取思路
* [KernelSU-Next](https://github.com/pershoot/KernelSU-Next)、[susfs4ksu](https://gitlab.com/simonpunk/susfs4ksu)、
  [AnyKernel3](https://github.com/osm0sis/AnyKernel3)
* 一加官方开源：[OnePlusOSS](https://github.com/OnePlusOSS)

---

## 十、免责声明

本项目仅供学习交流。刷入非官方内核存在变砖、数据丢失等风险，
请自行备份并承担相应后果；作者不对任何损失负责。
