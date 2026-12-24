# TGOS Images 仓库

[English](README.md) | 中文

## 简介

本仓库包含 TGOS 相关镜像的构建脚本、补丁与辅助工具，覆盖以下内容：

- 面向具体平台的 Linux、ArceOS 与 StarryOS 构建流程
- `scripts/os/` 下的通用 OS 构建器
- `scripts/rootfs/` 下的根文件系统生成器
- 打包与发布辅助脚本
- 使用 `http_server.py` 进行本地镜像分发

仓库目前已经按职责对 `scripts/` 重新分层，不再是所有脚本都平铺在同一级目录下。

## 仓库结构

| 路径 | 说明 |
| --- | --- |
| `build.sh` | OS、rootfs、release 的统一入口 |
| `run.sh` | QEMU Linux 镜像的快速启动辅助脚本 |
| `scripts/platform/` | 各平台入口脚本，如 Phytium Pi、QEMU、Orange Pi 等 |
| `scripts/os/` | 通用 OS 构建器，如 ArceOS、StarryOS、Zephyr、FreeRTOS 和 RT-Thread |
| `scripts/apps/` | 使用 TGOSImages 工具链构建外部仓库应用的入口及中文说明 |
| `scripts/rootfs/` | BusyBox、Alpine、Debian 根文件系统生成脚本 |
| `scripts/tools/` | 打包、发布及其他辅助工具 |
| `scripts/lib/` | 共享 shell 工具函数 |
| `patches/` | 构建过程中应用到上游项目的补丁 |
| `IMAGES/` | 最终构建产物 |
| `build/` | 下载缓存、源码目录和临时构建输出 |
| `release/` | 打包脚本生成的归档文件 |

## 脚本分类

### 平台脚本

这类脚本是面向具体平台的主入口，通常负责拉取源码、打补丁、调用厂商或上游构建系统，并将产物复制到 `IMAGES/`。

| 脚本 | 主要职责 |
| --- | --- |
| `scripts/platform/phytiumpi.sh` | 构建 Phytium Pi 客户机镜像 |
| `scripts/platform/roc-rk3568-pc.sh` | 构建 ROC-RK3568-PC 客户机镜像 |
| `scripts/platform/evm3588.sh` | 构建 EVM3588 客户机镜像 |
| `scripts/platform/tac-e400-plc.sh` | 构建 TAC-E400-PLC 客户机镜像 |
| `scripts/platform/orangepi-5-plus.sh` | 构建 Orange Pi 5 Plus 客户机镜像 |
| `scripts/platform/rdk-s100p.sh` | 构建 RDK-S100P 客户机镜像 |
| `scripts/platform/bst-a1000.sh` | 构建 BST-A1000 客户机镜像 |
| `scripts/platform/qemu.sh` | 构建 QEMU 客户机镜像，并在需要时串联 rootfs 生成流程 |

### 通用 OS 构建器

这类脚本提供可复用的 OS 构建流程，可被平台脚本调用，也可以直接单独执行。

| 脚本 | 主要职责 |
| --- | --- |
| `scripts/os/arceos.sh` | 通用 ArceOS 构建器 |
| `scripts/os/starry.sh` | StarryOS 客户机内核构建器 |
| `scripts/os/zephyr.sh` | 通用 Zephyr 构建器 |
| `scripts/os/freertos.sh` | 通用 FreeRTOS 构建器 |
| `scripts/os/rtthread.sh` | 通用 RT-Thread 构建器 |

外部应用入口的使用方法见 `scripts/apps/README.md`。当前入口覆盖 Orange Pi IVSHMEM
板端客户机包、Linux 客户机 IVSHMEM 模块、QEMU mixed-guest IVSHMEM 镜像和三客户机
功能测试 Zephyr 镜像。

### Rootfs 生成脚本

这类脚本负责生成文件系统内容或根文件系统镜像。

| 脚本 | 主要职责 | 典型产物 |
| --- | --- | --- |
| `scripts/rootfs/busybox.sh` | 基于 BusyBox 生成最小 rootfs | `initramfs-<arch>-busybox.cpio.gz`、`rootfs-<arch>-busybox.img` |
| `scripts/rootfs/alpine.sh` | 下载 Alpine minirootfs 并生成 ext4 镜像 | `rootfs-<arch>-alpine.img` |
| `scripts/rootfs/debian.sh` | 基于 Docker + debootstrap 生成 Debian rootfs 镜像 | `rootfs-<arch>-debian.img` |

## 支持的目标

### 平台 OS 目标

`build.sh os <target>` 当前支持以下平台目标：

- `phytiumpi`
- `roc-rk3568-pc`
- `evm3588`
- `tac-e400-plc`
- `orangepi-5-plus`
- `rdk-s100p`
- `bst-a1000`
- `qemu`
- `qemu-aarch64`
- `qemu-riscv64`
- `qemu-x86_64`
- `qemu-loongarch64`

其中：

- `qemu` 会顺序执行 `qemu-aarch64`、`qemu-x86_64`、`qemu-riscv64`、`qemu-loongarch64`
- `qemu-aarch64`、`qemu-riscv64`、`qemu-x86_64`、`qemu-loongarch64` 底层调用的是 `scripts/platform/qemu.sh`

`scripts/platform/qemu.sh` 当前支持：

- `aarch64`
- `riscv64`
- `x86_64`
- `loongarch64`

### Rootfs 目标

`build.sh rootfs <target>` 当前支持：

- `busybox`
- `alpine`

`scripts/rootfs/debian.sh` 目前作为独立脚本提供，支持：

- `aarch64`
- `riscv64`
- `x86_64`
- `loongarch64`

`scripts/rootfs/alpine.sh` 当前支持：

- `aarch64`
- `loongarch64`
- `riscv64`
- `x86_64`

说明：
`loongarch64` 已经作为 Debian 脚本目标存在，但 Debian `trixie` 主仓库当前并不提供 `loong64` 包，因此该架构建议使用 `sid` / `unstable` 等更合适的 suite。

## 构建环境准备

执行构建前，请确保宿主机具备足够磁盘空间、可访问所需源码仓库或内网 SDK 服务，并安装相应工具链。

在 Ubuntu 24.04 或相近发行版上，可先安装一组实用的基础依赖：

```bash
sudo apt update
sudo apt install \
  flex bison libelf-dev libssl-dev \
  gcc-aarch64-linux-gnu g++-aarch64-linux-gnu \
  gcc-riscv64-linux-gnu g++-riscv64-linux-gnu \
  bc fakeroot coreutils cpio gzip rsync file \
  debootstrap binfmt-support debian-archive-keyring eatmydata \
  e2fsprogs util-linux fdisk docker.io \
  python3 python3-venv curl git openssh-client libmpc-dev libgmp-dev \
  lz4 chrpath gawk texinfo diffstat expect cmake \
  clang libclang-dev libudev-dev
```

其中不太直观的几项：

| 包 | 被何处依赖 |
| --- | --- |
| `util-linux`（`flock`）、`fdisk`（`sfdisk`） | `scripts/lib/build-lock.sh` 与 `scripts/lib/rootfs-disk.sh` |
| `clang`、`libclang-dev` | `bindgen`，经由 `ax-posix-api` 与 `lwprintf-rs` crate |
| `libudev-dev` | `libudev-sys` crate，经由 tgoskits 的 xtask |

部分平台还需要：

- 访问私有仓库
- 访问内网 SDK 主机 `10.3.10.194`
- 安装厂商 SDK 依赖
- 具备管理员权限或免密 sudo

## 快速开始

### 统一入口

`build.sh` 是推荐的统一入口。

```bash
./build.sh help

# 平台 OS 构建
./build.sh platform phytiumpi
./build.sh platform qemu all
./build.sh platform qemu-aarch64 linux
./build.sh platform qemu all --rootfs busybox,alpine,debian

# Orange Pi 5 Plus StarryOS 客户机内核
./build.sh platform orangepi-5-plus starry

# Orange Pi 分阶段构建及完整可烧写镜像
./build.sh platform orangepi-5-plus linux
./build.sh platform orangepi-5-plus rootfs
./build.sh platform orangepi-5-plus all

# rootfs 构建
./build.sh rootfs busybox aarch64 --out_dir IMAGES/rootfs
./build.sh rootfs alpine riscv64 --out_dir IMAGES/rootfs/alpine-riscv64.img

# 打包
./build.sh release pack
```

### 直接执行脚本

如果需要更细粒度的控制，可以直接调用平台脚本：

```bash
scripts/platform/phytiumpi.sh all
scripts/platform/qemu.sh aarch64 linux
scripts/platform/qemu.sh riscv64 all
scripts/platform/evm3588.sh arceos
```

如果只需要 rootfs，可直接调用 rootfs 脚本：

```bash
scripts/rootfs/busybox.sh aarch64 --out_dir IMAGES/rootfs
scripts/rootfs/alpine.sh x86_64 --img-size 2G
scripts/rootfs/debian.sh riscv64 --debian trixie --out_dir IMAGES/rootfs
scripts/rootfs/debian.sh loongarch64 --debian unstable --out_dir IMAGES/rootfs
```

## Rootfs 说明

### 外层与嵌套镜像

每个 ext4 构建器都从同一个干净基础镜像分出两条独立的组合分支：

```text
干净基础镜像
├── 客户机分支 + 客户机测试插件 -> 嵌套 rootfs
└── 外层分支 + 外层测试插件 + /guest 平台文件
    ├── /guest/rootfs-<arch>-<type>-0.img
    ├── /guest/rootfs-<arch>-<type>-1.img
    └── ... 直到 -(ROOTFS_GUEST_COUNT-1).img
```

客户机插件安装到嵌套镜像的 `/guest-tests/<plugin>`。外层镜像在 `/guest`
下包含平台文件，并保存上述独立的原始嵌套镜像；
外层专用平台文件和 `/opt/ltp` 不会进入嵌套镜像。系统刻意不生成
`run-all.sh`：选择测试只负责打包测试资源，不规定执行顺序，也不会自动运行。

默认值如下：

| 镜像范围 | BusyBox | Alpine | Debian |
| --- | --- | --- | --- |
| 外层测试 | `none` | `ltp` | `none` |
| 嵌套客户机测试 | `cyclictest,lmbench,iozone` | `cyclictest,lmbench,iozone` | `cyclictest,lmbench,iozone` |

`ROOTFS_GUEST_COUNT` 默认为 `2`，接受大于等于 `1` 的十进制整数，不设置固定上限。所有 guest 初始内容相同，使用同一套 `--guest-tests` 配置；测例只构建一次，镜像以可独立写入的普通文件保存，不使用硬链接，文件名始终从 `-0` 开始编号。这些副本初始 UUID 相同，客户机按各自块设备挂载。

在 `platform` 任务图中，每个测例插件是独立叶子节点。插件完成后分别合并 outer/guest overlay，再构建 rootfs 和平台镜像；因此不同架构、平台及测例可以共享全局并发预算，失败只阻断依赖该测例的镜像链。

每份嵌套 ext4 与外层 ext4 默认各保留 256 MiB 空闲空间，`--guest-free-size` 对每份 guest 分别生效。外层文件系统会根据全部 guest 文件、平台载荷、元数据和 `--outer-free-size` 自动扩容，因此原始镜像大小近似随 `ROOTFS_GUEST_COUNT` 线性增长。嵌套镜像以未压缩原始文件
嵌入，因此外层原始镜像可能明显变大；发布阶段的 xz 压缩包仍可能小得多，
但不保证固定压缩大小阈值。BusyBox ext4 同样参与组合。旧有 initramfs
继续保留平台文件注入，但不包含客户机测试插件和嵌套 rootfs。

直接构建 rootfs 的示例：

```bash
scripts/rootfs/busybox.sh x86_64 \
  --outer-tests none --guest-tests cyclictest \
  --guest-free-size 128M --outer-free-size 384M
scripts/rootfs/alpine.sh aarch64 \
  --outer-tests ltp --guest-tests cyclictest,lmbench,iozone \
  --guest-free-size 256M --outer-free-size 512M
```

QEMU 流程会透传相同选项：

```bash
./build.sh platform qemu-x86_64 linux --rootfs busybox,alpine,debian \
  --outer-tests none --guest-tests cyclictest \
  --guest-free-size 256M --outer-free-size 512M
```

使用 `none` 可让某个范围不安装测试；非默认构建可传入逗号分隔的明确列表。

### Rootfs 测试插件

可执行的 `scripts/rootfs-test-plugins/plugins/*.sh` 文件是扩展入口。插件实现两个命令：

- `describe` 必须恰好输出 `name=`、`arches=`、`rootfs=`、`scopes=` 四行。
- `build --arch <arch> --rootfs <type> --scope <outer|guest> --output <empty-dir>`
  向指定空目录写入 overlay。客户机插件通常使用 `guest-tests/<name>/`，
  外层插件则写入它在外层 rootfs 中的原生路径。

新增插件时，可复制一个现有的小型插件，固定上游版本与 SHA256，只声明实际支持
的组合；如包含二进制，应为所选架构生成静态 ELF64，并扩展快速插件测试。
框架会自动发现插件，无需维护中央列表。Overlay 只接受目录、普通文件和符号链接；
特殊节点与额外的元数据路径会被拒绝。下载缓存与解压源码按已校验的 checksum
区分并记录 checksum 来源，构建容器则由配置中的镜像版本固定。

每次构建都会重新编译本次选中的插件。已校验的源码下载、解压源码目录和构建
容器仍可复用，但不缓存已经完成的 overlay 产物。发布压缩继续使用 `xz -T0 -9e`。

### BusyBox

每次构建都会执行 `make distclean`、重新配置并重新编译 BusyBox。下载后的 Git
源码目录仍会复用，并在构建前恢复到固定 ref。

- 同时生成 initramfs 和 ext4 rootfs 镜像
- 被 `scripts/platform/qemu.sh` 用于 QEMU 的 Linux / ArceOS 流程
- 当前支持 `aarch64`、`loongarch64`、`riscv64`、`x86_64`

### Alpine

- 下载 Alpine 官方 `minirootfs`
- 使用 SHA256 校验下载文件
- 只生成干净的 Alpine 基础镜像；默认外层 `ltp` 插件另行构建并把筛选后的 LTP 20260529 内容安装到 `/opt/ltp`
- 遵循 Alpine 排除规则：跳过 `fmtmsg` 目录与 `timer_create01`、`timer_create03`，保留 `timer_create02`
- 通过共享且校验 checksum 的 Alpine 插件构建器编译 LTP
- 生成 ext4 rootfs 镜像
- 当前支持 `aarch64`、`loongarch64`、`riscv64`、`x86_64`

### Debian

每次构建都会通过 `debootstrap` 重新创建 Debian 基础文件系统，不缓存已经完成的
基础 ext4 镜像。Docker 仍会复用本地构建镜像，但 APT 软件包会在临时构建环境中
重新下载。

- 基于 Docker + `debootstrap`
- 生成 ext4 rootfs 镜像
- 默认 suite 为 `trixie`
- 支持 `aarch64`、`riscv64`、`x86_64`、`loongarch64`

### Rootfs 验证

按修改范围选择对应的快速回归测试，无需每次全部运行：

```bash
scripts/tests/rootfs/rootfs-nested-content-test.sh
scripts/tests/rootfs/qemu-rootfs-test-options.sh
scripts/tests/rootfs/rootfs-builder-options.sh
scripts/tests/rootfs/rootfs-plugin-framework.sh
scripts/tests/rootfs/rootfs-compose.sh
scripts/tests/rootfs/rootfs-disk.sh
scripts/tests/platform/orangepi-rootfs-flow.sh
scripts/tests/platform/starry-release-smoke.sh
```

构建完成后，可在不挂载镜像的情况下验证指定内容：

```bash
scripts/tests/rootfs/rootfs-nested-content.sh --image-dir IMAGES/rootfs \
  --arch x86_64 --rootfs busybox \
  --guest-tests cyclictest,lmbench,iozone \
  --guest-free-size 256M --outer-free-size 256M
scripts/tests/rootfs/alpine-ltp-content.sh --image-dir IMAGES/rootfs --arch x86_64
bash scripts/tests/platform/orangepi-nested-content.sh \
  --image IMAGES/rootfs/orangepi-5-plus.img
```

BusyBox 端到端夹具构建需要显式启用：

```bash
scripts/tests/rootfs/rootfs-builder-options.sh --integration
```

完整 QEMU 验证同样是可选的，并需按架构手动执行：

```bash
./build.sh platform qemu-aarch64 all --rootfs busybox,alpine,debian
./build.sh platform qemu-riscv64 all --rootfs busybox,alpine,debian
./build.sh platform qemu-x86_64 all --rootfs busybox,alpine,debian
./build.sh platform qemu-loongarch64 all --rootfs busybox,alpine
```

这些构建或验证命令都不会自动执行 `run-all.sh`；工作负载必须在客户机中显式调用。

## 输出目录

构建产物统一收集到 `IMAGES/`。常见位置如下：

| 路径 | 内容 |
| --- | --- |
| `IMAGES/qemu-<arch>/linux` | 对应架构的 QEMU Linux 内核产物 |
| `IMAGES/qemu-<arch>/arceos` | 对应架构的 QEMU ArceOS 二进制 |
| `IMAGES/rootfs` | 直接由 rootfs 脚本生成的独立镜像 |
| `IMAGES/<platform>/linux` | 某硬件平台的 Linux 产物 |
| `IMAGES/<platform>/arceos` | 某硬件平台的 ArceOS 产物 |
| `IMAGES/orangepi/starry/orangepi-5-plus` | 可放入客户机根文件系统 `/guest/starry/orangepi-5-plus` 的 StarryOS 内核 |
| `IMAGES/orangepi-5-plus-starry` | 独立 StarryOS 发布包的暂存目录（镜像、manifest 和 SHA256） |
| `IMAGES/orangepi/ivshmem` | Orange Pi 板端 BallPick 与 Linux/Zephyr IVSHMEM benchmark 的客户机包 |
| `IMAGES/orangepi/ivshmem-latency` | Orange Pi 板端 IVSHMEM 客户机间延迟基准的板端文件系统运行物 |
| `IMAGES/qemu-aarch64/ivshmem-mix` | QEMU AArch64 mixed-guest IVSHMEM payload |
| `IMAGES/rootfs/rootfs-aarch64-orangepi-jammy.img` | 包含三个 benchmark 的 Orange Pi Jammy 客户机 rootfs |
| `IMAGES/rootfs/orangepi-5-plus.img` | 带同源嵌套客户机 rootfs 的可烧写 Ubuntu Jammy minimal 镜像 |

当前板端 IVSHMEM 输入位于 `IMAGES/orangepi/ivshmem`，平台输出中原有的
`robot-dual` 包继续保持可用。请使用
[scripts/apps/README.md](scripts/apps/README.md) 中的板端与 QEMU IVSHMEM builder；
平台入口分别为 `./build.sh platform orangepi-5-plus ivshmem` 和
`./build.sh platform qemu-aarch64 ivshmem-mix`。延迟基准的客户机输入使用
`./build.sh platform orangepi-5-plus ivshmem-latency`。
发布构建应从干净的 `IMAGES/` 和输出目录开始。

### Orange Pi 5 Plus Linux 镜像

Orange Pi 命令分别发布各自的产物。只构建内核和 DTB：

```bash
./build.sh platform orangepi-5-plus linux
```

只构建包含三个测例的 Jammy 客户机 rootfs：

```bash
./build.sh platform orangepi-5-plus rootfs
```

构建 Orange Pi 的全部载荷并生成最终可烧写镜像：

```bash
./build.sh platform orangepi-5-plus all
```

`all` 会先构建 Linux、U-Boot、ArceOS、StarryOS、Zephyr、FreeRTOS 和
benchmark 客户机 rootfs，再发布 `IMAGES/rootfs/orangepi-5-plus.img`。普通 `all`
流程将可复用的板端 IVSHMEM 输入交给专用 builder 生成，详见
[scripts/apps/README.md](scripts/apps/README.md)。
各单项构建命令不会发布该镜像。最终 Ubuntu Jammy minimal 根文件系统会在
`/guest` 下包含全部平台载荷以及嵌套 rootfs：

```text
/guest/rootfs-aarch64-orangepi-jammy-0.img
/guest/rootfs-aarch64-orangepi-jammy-1.img
└── /guest-tests/
    ├── cyclictest/
    ├── lmbench/
    └── iozone/
```

客户机 ext4 从固定 Orange Pi Jammy rootfs 归档生成，并在最终镜像组合前注入三个
静态链接的 AArch64 测例。客户机和外层文件系统默认各保留 256 MiB 可写空间。
构建需要 `lz4`、`mke2fs`、`sfdisk`、`python3`、`debugfs`、
`dumpe2fs`、`e2fsck` 和 `resize2fs`，但镜像组合不需要 loop mount。构建只打包
测例，不会自动执行 benchmark，也不会改写已有模块索引。验证命令：

```bash
bash scripts/tests/platform/orangepi-nested-content.sh \
  --image IMAGES/rootfs/orangepi-5-plus.img
```

### Orange Pi 5 Plus StarryOS

推荐使用统一入口：

```bash
./build.sh platform orangepi-5-plus starry
```

构建脚本默认使用 tgoskits `dev` 分支中的
`os/StarryOS/configs/board/orangepi-5-plus.toml`，并应用一个启用上游
`ax-driver/virtio-blk` feature 的本地配置补丁。驱动实现由 tgoskits 提供，
本仓库不再维护驱动代码补丁。生成的 `manifest.toml` 会记录实际构建的基础提交。
需要复现或验证指定提交时可显式覆盖：

```bash
./build.sh platform orangepi-5-plus starry --ref <tgoskits-commit>
```

构建完成后：

- 客户机加载文件：`IMAGES/orangepi/starry/orangepi-5-plus`
- 独立发布暂存目录：`IMAGES/orangepi-5-plus-starry/`
- 发布归档：执行 `./build.sh release pack` 后得到
  `release/orangepi-5-plus-starry.tar.xz`
- 清理产物：`./build.sh platform orangepi-5-plus starry clean`

发布包可由镜像注册表识别为 `orangepi-5-plus-starry`（`aarch64`）。本地验证脚本：

```bash
scripts/tests/platform/starry-release-smoke.sh
```

QEMU Linux 的典型文件包括：

- `Image`，用于 `aarch64` / `riscv64`
- `bzImage`，用于 `x86_64`
- `vmlinuz.efi` 与 `vmlinux.elf`，用于 `loongarch64`
- `linux-qemu` 作为通用 QEMU Linux 入口名；对于 `loongarch64`，它是从 `vmlinux.elf` 复制得到的 ELF 镜像
- BusyBox 产物，如 `initramfs-<arch>-busybox.cpio.gz`、`rootfs-<arch>-busybox.img`

## QEMU 快速验证

可以用 `run.sh` 快速启动本地 QEMU 进行验证：

```bash
./run.sh aarch64 ramfs
./run.sh riscv64 rootfs
./run.sh x86_64 rootfs
```

QEMU 平台构建产物现在统一位于 `IMAGES/qemu-<arch>/` 下。
对于 LoongArch64，平台包 `qemu-loongarch64.tar.xz` 会同时包含
`linux/vmlinuz.efi` 与 `linux/vmlinux.elf`；其中 `linux/linux-qemu` 是 QEMU
平台流程使用的通用入口名，指向 `vmlinux.elf`。
rootfs 独立发布，默认包括 `initramfs-loongarch64-busybox.cpio.gz.tar.xz`、
`rootfs-loongarch64-busybox.img.tar.xz` 与 `rootfs-loongarch64-alpine.img.tar.xz`。

## 打包与发布

### 打包产物

```bash
./build.sh release pack

# 或直接调用脚本，输入可为镜像根或单个平台目录
scripts/tools/pack.sh --in_dir IMAGES --out_dir release
scripts/tools/pack.sh --per-file --in_dir IMAGE --out_dir release
```

打包器在默认和 `--per-file` 模式下都对当前输入做普通归档：保留当前目录内容和相对
路径，不筛选看似历史的成员，不改写 initramfs，不检查 Starry/Zephyr 缓存标记，也不
刷新模块索引。

发布构建应使用干净的 `IMAGES/` 输入和专用的空输出目录。历史目录或归档是否出现在
发布结果中由输入目录内容决定；`pack.sh` 不负责清理它们。

因此，`orangepi.tar.xz` 原样反映当前 `IMAGES/orangepi`。当前板端构建在该目录下提供
顶层 `ivshmem/{benchmark,ballpick}`、`ivshmem/manifest.toml` 和
`ivshmem/SHA256SUMS`；原有的 `robot-dual` 包存在时也随当前输入保留。已构建延迟基准
包时，`ivshmem-latency/{linux/ivshmem-linux-latency,zephyr/zephyr.bin,zephyr/zephyr.dtb}`
及其 `manifest.toml`、`SHA256SUMS` 同样是当前输入。QEMU 归档
同样原样包含当前输入，包括现行的 `arceos-ivshmem-*` 和 `ivshmem-mix` 产物。

板端和 QEMU payload builder 都支持显式 `--tgoskits-src` 与 `--tgoskits-ref`，用于固定
已准备的 checkout 或主线提交。TGOSKits 官方默认 `dev` 分支已包含两条流程使用的应用和
配置。板端 builder 默认把客户机树写入 `IMAGES/orangepi/ivshmem/`，独立归档默认写入
构建工作区。例如：

```bash
./scripts/apps/ivshmem-board-artifacts.sh \
  --tgoskits-ref <mainline-commit> \
  --linux-kdir <matching-linux-kdir> \
  --busybox <aarch64-busybox> \
  --output-dir IMAGES/orangepi/ivshmem \
  --archive /tmp/tgos-images-ivshmem.tar.gz
```

独立归档根目录为 `ivshmem/`。解包后进入该目录，对 `SHA256SUMS` 执行
`sha256sum -c SHA256SUMS`；校验清单中的文件路径为 `benchmark/...`、`ballpick/...`
和 `manifest.toml`。

### 发布到 GitHub Release

`--pack IMAGES,release` 表示先将 `IMAGES/` 中的产物打包到 `release/`，然后发布 `release/` 目录中的文件。
仅打包不会发布，也不会持续覆盖已发布版本；下面的命令是独立、显式的发布操作。

```bash
./build.sh release github \
  --pack IMAGES,release \
  --token <GITHUB_TOKEN> \
  --repo rcore-os/tgosimages \
  --tag v0.0.10

# 或直接调用脚本
scripts/tools/github.sh \
  --pack IMAGES,release \
  --token <GITHUB_TOKEN> \
  --repo rcore-os/tgosimages \
  --tag v0.0.10
```

## 本地分发

`http_server.py` 基于 Python 标准库从 `IMAGES/` 提供 HTTP 文件服务。

```bash
python3 http_server.py start
python3 http_server.py status
python3 http_server.py restart -p 9000 -b 127.0.0.1
python3 http_server.py stop
```

如果需要在共享网络中暴露该服务，建议结合防火墙或反向代理限制访问。

## 贡献

欢迎围绕以下方向提交改进：

- 新平台脚本
- 现有构建流程优化
- rootfs 生成能力增强
- 文档修正与补充

提交 Pull Request 前，请保持脚本风格一致，并说明复现步骤。

## 许可证

本项目基于 MIT License，详见 [LICENSE](LICENSE)。

### 平台构建日志

`./build.sh platform ...` 和直接执行 `scripts/platform/*.sh` 使用相同的日志布局：

```text
logs/platform/<平台>-<操作>-<时间>-<唯一标识>/
├── build.log       # 串行阶段、子脚本输出和并行调度信息
├── summary.log     # 整次调用的开始、最终结果和退出码
└── steps/          # 每组并行任务的 summary.log 和各步骤日志
```

并行编译的详细输出保留在 `steps/` 中；串行准备、镜像注入等后处理输出保留在 `build.log` 中。以顶层 `summary.log` 判断整次调用的结果，步骤组完成不代表后处理已成功。QEMU 的日志目录名包含架构和操作。帮助命令不创建默认日志。

可用 `LOG_DIR=/path/to/logs` 更改日志根目录。显式设置 `LOG_FILE` 时保留调用方的日志管理方式；`LOG_CREATE_DEFAULT_FILE=0` 可关闭自动创建整次调用日志（并行步骤日志仍会生成）。历史日志不迁移、不删除。

`platform all` 与 `platform qemu all` 使用同一套批量进度显示：`START`、`STARTED`、`RUNNING`（默认每 60 秒）、`DONE` / `FAILED`、`COMPLETE`。板卡目标仍依次执行；QEMU 阶段按架构并行，收集全部架构结果后汇总失败。失败任务显示日志末尾 20 行。批量日志目录包含 `summary.log`、`<目标>.log` 和 `steps/`；编译详细输出写入目标日志，避免刷屏。可用 `PARALLEL_HEARTBEAT_INTERVAL` 调整进度间隔（秒）。

终端日志中，进度为青色、成功为绿色、警告为黄色、失败为红色，不再为具体节点或架构设置特殊颜色。默认 `LOG_COLOR=auto` 仅在终端着色，并尊重 `NO_COLOR`；`LOG_COLOR=always` 强制着色，`LOG_COLOR=never` 关闭颜色。框架日志文件保持纯文本。

### 统一日志显示

宿主机构建入口（platform、os、rootfs、apps、release）及辅助脚本共用 `scripts/lib/log.sh`，消息格式为 `[YYYY-MM-DD HH:MM:SS] [INFO|SUCCESS|WARN|ERROR|DEBUG] 内容`；`DEBUG` 由 `VERBOSE=1` 开启。单任务启动时提示自动日志文件路径。平台、OS、rootfs 的批量任务共用进度格式和失败摘要（最后 20 行），原有串行/并行调度及 rootfs 架构进度上报保留。工具原始输出和机器可读输出保持原样。

### 全局构建加速

公共构建入口统一管理线程预算、编译缓存及耗时日志；声明完整输入后，可使用补丁感知的源码准备和整项任务缓存。新增目标的接入方式、环境变量和缓存失效规则见 [全局构建规范与目标接入要求](docs/build-framework_CN.md)。

```bash
./build.sh platform qemu all
```

默认总编译线程预算为当前进程可用逻辑 CPU 的八分之五。任务图从预算平方根数量的并发槽位起步；cgroup 可用时根据同一构建 cgroup 的 CPU 使用量和 CPU、I/O、内存压力调整后续节点准入。已启动工具的 `-j` 不变，但可回收调度预留量以启动新节点。无压力指标时保持保守槽位。显式设置 `BUILD_PARALLEL_TASKS` 可固定并发上限、关闭自动调节。

各架构使用 `build/workspaces/qemu-<架构>/`，单架构命令也使用相同工作区和锁。Git 下载缓存共用 `build/.cache/git/`，checkout、补丁状态和中间产物独立。旧构建目录保留，新工作区首次使用时会重新准备源码。
