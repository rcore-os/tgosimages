# 外部应用构建入口

本目录存放“业务应用属于其他仓库、系统构建环境属于 TGOSImages”场景的薄封装脚本。

当前包含五个入口：

```text
scripts/apps/ivshmem-board-artifacts.sh
scripts/apps/ivshmem-latency-artifacts.sh
scripts/apps/ivshmem-linux-module.sh
scripts/apps/ivshmem-qemu-mix.sh
scripts/apps/zephyr-triple-guest-functional.sh
```

`ivshmem-board-artifacts.sh` 从托管或显式 TGOSKits checkout 构建 Orange Pi 5 Plus
BallPick 功能测试和 Linux/Zephyr IVSHMEM benchmark 客户机文件，也可只构建 benchmark
两端，生成带清单和校验和的客户机包。

`ivshmem-latency-artifacts.sh` 构建 Orange Pi 5 Plus IVSHMEM 客户机间延迟基准装到板端
rootfs 上的三份运行物：静态链接的 Linux 用户态程序 `ivshmem-linux-latency`，以及
Zephyr 的 `zephyr.bin`/`zephyr.dtb`。

`ivshmem-linux-module.sh` 从指定的 axvisor-tools 或 TGOSKits checkout 读取 IVSHMEM
Linux 驱动源码，为指定的匹配 Linux 内核构建一个本地内核模块。默认不联网获取源码。

`ivshmem-qemu-mix.sh` 从托管或显式 TGOSKits checkout 构建 AxVisor QEMU AArch64
四客机 IVSHMEM 测试所需的三个客户机 bundle，并增补到既有
`IMAGES/qemu-aarch64/ivshmem-mix/` 发布子树。

`zephyr-triple-guest-functional.sh` 构建 Orange Pi 5 Plus Linux + StarryOS + Zephyr
三客户机功能测试所用的 Zephyr 客户机镜像（应用源码位于本仓库
`apps/zephyr-triple-guest-functional/`），调用
`scripts/os/zephyr.sh orangepi-5-plus` 复用现有 board、patch、SDK 与 DTB 逻辑。

本目录脚本不复制业务源码，也不负责修改 TGOSKits、部署镜像、启动 AxVisor 或运行板端
程序。

---

## 1. 仓库职责和入口边界

`tgosimages`、`aka-rk3588` 和 `TGOSKits` 是彼此独立的 Git 仓库，不要求使用固定的父
目录名称或本地 checkout 布局。本文命令默认从 `tgosimages` 仓库根目录执行。

```text
aka-rk3588/                               # 独立的机器人业务仓库，保留
TGOSKits/                                 # IVSHMEM 应用、驱动源码和板端/QEMU 用例
tgosimages/                               # 系统构建环境和发布产物
├── scripts/os/zephyr.sh                  # 通用 Zephyr 构建器
├── scripts/apps/ivshmem-board-artifacts.sh # Orange Pi IVSHMEM 客户机包
├── scripts/apps/ivshmem-latency-artifacts.sh # Orange Pi IVSHMEM 延迟基准包
├── scripts/apps/ivshmem-linux-module.sh  # 独立 Linux IVSHMEM 模块入口
├── scripts/apps/ivshmem-qemu-mix.sh      # QEMU AArch64 mixed-guest 入口
├── scripts/apps/zephyr-triple-guest-functional.sh
├── patches/zephyr/                       # Zephyr 补丁
├── build/                                # 源码、SDK、构建缓存和工作区
└── IMAGES/                               # 最终镜像与平台载荷
```

TGOSImages 负责固定工具链与上游版本、准备隔离构建目录、调用各 OS/应用构建器，并把
产物发布到 `IMAGES/`。机器人业务和 AKA 感知源码仍由 AKA 仓库维护；IVSHMEM 用户态、
Zephyr module、Linux 驱动源码和 AxVisor 用例仍由 TGOSKits 维护。

Orange Pi 平台构建继续使用统一的 `build.sh platform orangepi-5-plus ...` 入口。
需要构建或部署机器人 `robot-dual` 包时，继续使用该包原有的板端流程；它不由本目录的
IVSHMEM wrapper 生成或改写。

---

## 2. 构建 Orange Pi 三客户机功能 Zephyr 镜像

板卡用例 `board-orangepi-5-plus-triple-guest-functional` 的第三台客户机是一个 Zephyr
Shell 镜像，用作 Orange Pi 5 Plus Linux + StarryOS + Zephyr 三客户机功能测试。构建
入口是：

```bash
./scripts/apps/zephyr-triple-guest-functional.sh
```

它调用 `scripts/os/zephyr.sh orangepi-5-plus`，把 `--app` 指向本仓库的
`apps/zephyr-triple-guest-functional/`，并把输出目录与镜像名固定为
`IMAGES/orangepi/zephyr` 和 `zephyr-triple-guest-functional`。
Zephyr 固定 ref、`patches/zephyr`、SDK、Python 环境和
`orangepi_5_plus_rk3588` board 都与默认 `orangepi-5-plus` 目标一致，默认
latency_measure 构建及其 `IMAGES/orangepi/zephyr/orangepi-5-plus*` 产物不受影响。

产物落在标准 Orange Pi Zephyr 镜像目录，三个文件同名前缀、同一次构建：

```text
IMAGES/orangepi/zephyr/zephyr-triple-guest-functional
IMAGES/orangepi/zephyr/zephyr-triple-guest-functional.elf
IMAGES/orangepi/zephyr/zephyr-triple-guest-functional.dtb
```

`clean` 必须作为唯一参数调用，只删除本 profile 自己的构建树（`BUILD_WORK_DIR` 下，
默认为 `build/objects/zephyr/orangepi-5-plus-zephyr-triple-guest-functional`）与上面
三个产物，不会清空共享的 `IMAGES/orangepi/zephyr` 目录。其它构建参数继续转发给
`scripts/os/zephyr.sh`；`--app`、`--images-dir` 和 `--image-name` 由本入口固定。

应用使用 Zephyr 自带的 shell、kernel shell、device shell 与 thread monitor，串口
提示符保持 `zephyr:~$ `，用于板卡检查的 `kernel version`、`kernel thread list`、
`device list` 命令。`apps/zephyr-triple-guest-functional/boards/orangepi_5_plus_rk3588.overlay`
把 `sram0` 钉到 Zephyr 虚拟机配置实际映射的 128 MiB 窗口，`&gic` 保持板卡固件地址
不变。

---

## 3. 构建 Linux 客户机 IVSHMEM 内核模块

该入口支持两个互斥的显式源码模式：UIO 模式构建 `uio_ivshmem.ko`，Write-Back 模式
构建 `ivshmem.ko`。两种模式都只读取用户指定的本地 checkout，不 clone、fetch、reset、
checkout 或 patch 源码，也不查找 SDK、使用网络或探测本机默认内核。
`--kernel-build-dir` 必须指向目标 Linux 客户机实际使用内核对应的已配置构建树或安装
头文件；`--output-dir` 只接收本次构建的一个本地模块。

### 3.1 UIO：固定 axvisor-tools 模块

`--driver-src-dir`（或 `AXVISOR_TOOLS_SRC_DIR`）使用固定的 axvisor-tools 源码：

```text
repository: https://github.com/arceos-hypervisor/axvisor-tools.git
commit:     f8233ca9fb5bc915d7d19976073d651b1d792bee
source:     uio_ivshmem/uio_ivshmem.c
header:     uio_ivshmem/axvisor_ivshmem.h
```

需要按 pin 获取源码时，先由使用者显式准备 checkout：

```bash
git clone https://github.com/arceos-hypervisor/axvisor-tools.git \
  <axvisor-tools-checkout>
git -C <axvisor-tools-checkout> fetch --depth=1 origin \
  f8233ca9fb5bc915d7d19976073d651b1d792bee
git -C <axvisor-tools-checkout> checkout --detach FETCH_HEAD
git -C <axvisor-tools-checkout> rev-parse HEAD
```

最后一条命令必须输出完整 pin。构建入口会校验两份源文件的 SHA-256；若 Git HEAD 可读，
也要求它等于该 pin。交叉构建示例：

```bash
ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- \
./scripts/apps/ivshmem-linux-module.sh \
  --driver-src-dir <axvisor-tools-checkout> \
  --kernel-build-dir /path/to/matching-linux-build \
  --output-dir <uio-module-output-directory>
```

脚本在隔离的 `mktemp` 目录中复制上述两份源码，生成只调用
`axvisor_ivshmem_register()`/`axvisor_ivshmem_unregister()` 的极薄
`module_init`/`module_exit` 包装和 Kbuild，并且只原子发布 `uio_ivshmem.ko`。目标
kernel 应启用：

```text
CONFIG_MODULES=y
CONFIG_PCI=y
CONFIG_PCI_MSI=y
CONFIG_UIO=y           # y 或 m 均可
```

`CONFIG_UIO=m` 时目标镜像还必须携带与该内核匹配的 `uio.ko`。AArch64 GICv3 ITS 中断
路径还需 `CONFIG_ARM_GIC_V3_ITS=y`。部署到客户机后先确认 IVSHMEM PCI ID
`1af4:1110` 只绑定目标驱动，再按模块依赖加载 `uio` 和 `uio_ivshmem`：

```bash
modinfo /path/on/target/uio_ivshmem.ko
modprobe uio
modprobe uio_ivshmem
# 或：insmod /path/on/target/uio.ko
#     insmod /path/on/target/uio_ivshmem.ko
lspci -nn -d 1af4:1110
```

### 3.2 Write-Back：TGOSKits AArch64 BAR2 模块

Write-Back 模式必须通过 `--tgoskits-src-dir` 显式给出本地 TGOSKits checkout。脚本只
读取并复制以下两个 reviewed 文件，不搜索同级或默认 checkout：

```text
apps/linux/ivshmem/bar2-wb/ivshmem.c
apps/linux/ivshmem/bar2-wb/Kbuild
```

两种模式共用 `--kernel-build-dir`、`--output-dir`、`ARCH`/`CROSS_COMPILE` 和隔离
Kbuild 流程。Write-Back 在未设置 `ARCH` 时强制传入 `arm64`；显式传入其它架构会在构建
前被拒绝，因为模块源码只支持 arm64：

```bash
CROSS_COMPILE=aarch64-linux-gnu- \
./scripts/apps/ivshmem-linux-module.sh \
  --tgoskits-src-dir <tgoskits-checkout> \
  --kernel-build-dir /path/to/matching-linux-build \
  --output-dir <ivshmem-module-output-directory>
```

可显式写 `ARCH=arm64` 或 `--arch arm64`，但非 `arm64` 值无效。脚本把上述 C 文件和
Kbuild 复制到临时目录，复用现有 hash、Kbuild 和原子发布步骤，只生成
`<ivshmem-module-output-directory>/ivshmem.ko`；不会改动 checkout，也不会发布 UIO
模块。TGOSKits checkout 若可读，脚本会记录其 Git HEAD；实际来源以打印出的
C/Kbuild SHA-256 为准。

镜像构建器必须把用目标内核 `KDIR` 构建出的 `ivshmem.ko` 安装进 Linux 客户机的模块
树，并保证它在任何 IVSHMEM 用户态进程或服务启动前完成加载。仅有 `.ko` 文件还不够；
应在客户机 rootfs 中执行与目标 release 匹配的 `depmod`，并通过
`/etc/modules-load.d/ivshmem.conf` 自动加载，或在启动 IVSHMEM 服务前显式 `insmod`：

```bash
# 以下路径和 release 必须对应目标 Linux 客户机，由镜像构建器安排
install -D -m 0644 <ivshmem-module-output-directory>/ivshmem.ko \
  /lib/modules/<guest-kernel-release>/extra/ivshmem.ko
depmod -a <guest-kernel-release>
printf '%s\n' ivshmem > \
  /etc/modules-load.d/ivshmem.conf

# 或不依赖 modules-load，在 IVSHMEM 用户态进程或服务启动前手工加载
insmod /lib/modules/<guest-kernel-release>/extra/ivshmem.ko
```

模块会匹配 Write-Back revision 的 `1af4:1110` PCI 设备并创建
`/dev/tgos-ivshmem-<pci>` 节点。IVSHMEM 用户态进程或服务必须在模块 probe 成功后启动；
使用 `modules-load` 时还需确保服务启动顺序晚于系统模块加载。模块的 vermagic 和符号
版本必须与目标客户机内核匹配，使用不匹配的 `.ko` 不应部署。

以上只是镜像构建器的集成约定；本脚本不写镜像、不安装模块、不运行
`depmod`/`insmod`，也不修改客户机启动配置。

---

## 4. 构建 Orange Pi IVSHMEM 客户机包

`ivshmem-board-artifacts.sh` 默认完成 BallPick functional 和 IVSHMEM benchmark
两组输入的构建、校验和打包。BallPick 生成 Linux、StarryOS 两份 initramfs；
benchmark 不生成或交付 initramfs，而是交付同一 Linux `KDIR` 构建的 `Image`、内核
模块和静态 Linux 程序，以及 Zephyr 回显端。正式 benchmark 固定使用 prepared 载荷、
CMake `prepared.conf` 和 100 轮迭代。

平台统一入口为：

```bash
./build.sh platform orangepi-5-plus ivshmem
```

可用 `--help` 查看当前参数，其它选项转发给 `ivshmem-board-artifacts.sh`。

未指定 `--tgoskits-src` 时，脚本保持托管模式：使用 `--tgoskits-repo-url` 与
`--tgoskits-ref` 在构建工作区内管理 TGOSKits 源码，并要求 checkout 干净。需要包含
尚未提交的 TGOSKits benchmark 源时，用 `--tgoskits-src` 指向本地磁盘 checkout；该
模式不 fetch、reset、checkout 或 patch，允许 dirty 工作树，但会记录初始状态并阻止
构建过程继续改动该 checkout。源码默认使用官方 `dev`，该分支已合入主线
`633cf1367`；也可显式指定该提交或其后的本地版本。

已验证的板端 Linux 输入是 Orange Pi 5 Plus vendor BSP Linux 6.1.99 `KDIR`，其
`arch/arm64/boot/Image` 应与原板实机启动并通过该 benchmark 的目标准备镜像一致。
构建前应比较两者 SHA-256，确认仍是同一已验证镜像。该 BSP `KDIR` 启用 PCI ECAM、
GICv3 ITS、SDHCI/MMC 和 EXT4；不能换成 QEMU 或仅版本号相同的通用内核。`KDIR` 必须
提供匹配的 `Module.symvers`、`include/config/kernel.release` 和
`arch/arm64/boot/Image`。

只构建 Linux/Zephyr benchmark 这一对镜像、不构建 StarryOS 或 BallPick 时使用：

```bash
./scripts/apps/ivshmem-board-artifacts.sh \
  --benchmark-only \
  --tgoskits-src /path/to/tgoskits-checkout \
  --linux-kdir /path/to/orangepi-5-plus-linux-6.1.99-kdir \
  --linux-cross-compile aarch64-linux-gnu- \
  --musl-cc /path/to/aarch64-linux-musl-gcc \
  --musl-ar /path/to/aarch64-linux-musl-ar
```

显式 checkout 若同时给出 `--tgoskits-ref`，其 HEAD 必须与该 ref 指向的 commit 相同。
benchmark-only 不需要 BusyBox、`clang`、`rust-lld` 或 StarryOS 输入；手工传入
`--busybox` 仍可兼容。若要同时打包默认两组，去掉 `--benchmark-only`，此时必须提供
BusyBox，并仍可使用同一个 `--tgoskits-src`。

若 BusyBox 是动态链接的可执行文件，还需要
`--musl-loader /path/to/ld-musl-aarch64.so.1`。需要复用已构建 StarryOS 镜像时，
`--starry-image` 必须同时提供 `--starry-source-commit`，且 commit 等于本次 TGOSKits
checkout 的 commit；默认仍由 `scripts/os/starry.sh` 从该 checkout 构建。该选项不适用
于 `--benchmark-only`。

默认完整客户机树发布到 `IMAGES/orangepi/ivshmem/`。独立 `.tar.gz` 默认放在构建
工作区，而不是 `IMAGES/orangepi/`，其归档根目录为 `ivshmem/`。可用 `--output-dir`
改变客户机树位置，或用 `--archive` 改变独立归档路径。benchmark-only 默认继续写入
构建工作区的临时验证树。

客户机树和独立归档内的相对布局一致：

```text
manifest.toml
SHA256SUMS
benchmark/linux/{Image,ivshmem-linux-bench,ivshmem.ko}
benchmark/zephyr/{zephyr.bin,zephyr.dtb}
ballpick/linux/{Image,initramfs.cpio.gz}
ballpick/starry/{orangepi-5-plus,initramfs.cpio.gz}
ballpick/zephyr/{zephyr.bin,zephyr.dtb}
```

`SHA256SUMS` 从包根目录执行，文件路径为 `benchmark/...`、`ballpick/...` 和
`manifest.toml`：

```bash
tar -xzf <build-workspace>/ivshmem.tar.gz
cd ivshmem
sha256sum -c SHA256SUMS
```

部署到板端或 SD 镜像时，客户机文件仍安装到 `/guest/ivshmem/...`，例如：

```text
/guest/ivshmem/benchmark/linux/Image
/guest/ivshmem/ballpick/zephyr/zephyr.dtb
```

`manifest.toml` 中的部署路径也保持 `/guest/ivshmem/...` 形式。将解出的
`ivshmem/` 内容放到 SD 镜像的 `/guest/ivshmem/` 后，相对路径与校验清单一致。

Orange Pi 平台目录中的 `ivshmem/` 是 `pack.sh` 的直接输入树：
`orangepi/ivshmem/benchmark/...`。普通打包会把该树原样放入
`orangepi.tar.xz` 的顶层 `ivshmem/`，不会在包内增加额外的 `guest/ivshmem` 中间层。
平台输出中原有的 `robot-dual` 包存在时仍按当前输入保留。

benchmark Linux 程序安装权限为 `0755`，`Image` 和 `ivshmem.ko` 为 `0644`。
BallPick functional 源码从 TGOSKits 的
`apps/axvisor/normal/board-ballpick-robot/ivshmem/functional` 读取，Linux 与 StarryOS
initramfs 都把 helper 安装为 `/usr/bin/ballpick-ivshmem-job`。benchmark 的 Linux
用户态由当前 `linux-ivshmem-subscriber` 静态 C 库链接，产物直接命名为
`ivshmem-linux-bench`。为对齐 Rust-Shyper 的 Linux testShmem Makefile 默认
`CFLAGS=-g`，benchmark 用户态使用 `-O0 -g`；BallPick 和 Linux 静态库的构建参数不变。
benchmark 的 `Image` 直接取同一 `KDIR` 的 `arch/arm64/boot/Image`，write-back
`ivshmem.ko` 也由该 `KDIR` 构建，三者必须整套部署。

包只包含客户机启动输入，不含 AxVisor VM 配置或 FIT。手动部署时，将所选用例的文件
复制到板端镜像流程现有的 `/guest/ivshmem/` 对应输入位置；benchmark 不从任何包中
提取 initramfs。不要把产物暂存回 TGOSKits 源码树。

`manifest.toml` 记录 `artifact_set=all|benchmark`、Linux release 与模块 SHA-256、
prepared 100 轮 benchmark、TGOSKits source mode/ref/commit/worktree、tgosimages
commit、benchmark workload 源输入及五个产物的 SHA-256，不写构建机绝对路径。Zephyr
BIN 会检查 ARM64 `B` 首指令、偏移 `0x38` 的 `ARMd` magic，以及 ELF 首个 `LOAD`
段位于 `0x40000000`；runtime DTB 会删除编译期 PCI host、虚拟 PL011 和对应
`zephyr,*` chosen 属性。脚本不会向 TGOSKits 工作树写入 VM 配置、cargo target、客户机
root 或最终产物。

产物打包后按 TGOSKits benchmark README 验收：

```bash
cargo xtask axvisor test board \
  --board orangepi-5-plus-ivshmem-benchmark \
  --board-type OrangePi-5-Plus
```

验收要求四档 256 KiB、512 KiB、1 MiB、10 MiB 各 100 轮，Linux 输出
`AXVISOR_IVSHMEM_BENCH_RESULT=PASS mode=roundtrip` 并正常退出，Zephyr 输出
`IVSHMEM Zephyr benchmark echo pass`，总发送与接收字节数均为 `1232076800`。

---

## 5. 构建 Orange Pi IVSHMEM 客户机间延迟镜像

`ivshmem-latency-artifacts.sh` 为 Orange Pi 5 Plus 构建 IVSHMEM 客户机间延迟基准所需
的三份运行物，它们装到板端 rootfs 的 `/guest/ivshmem/latency/` 下，与第 4 节的
benchmark 包同样由板端文件系统提供客户机镜像：Linux 侧是 musl 静态链接的普通用户态
程序 `ivshmem-linux-latency`，Zephyr 侧使用 TGOSKits 的
`apps/zephyr/ivshmem/samples/latency` 样本的 `zephyr.bin`/`zephyr.dtb`。与第 4 节
不同，该包不交付 Linux `Image` 与 `ivshmem.ko`：延迟用例沿用板端
`/guest/ivshmem/benchmark/linux/` 上的既有内核与模块，因此也不需要 Linux KDIR。

平台统一入口为：

```bash
./build.sh platform orangepi-5-plus ivshmem-latency
```

可用 `--help` 查看当前参数，其它选项转发给 `ivshmem-latency-artifacts.sh`。直接调用
脚本时，未指定 `--tgoskits-src` 会优先使用兄弟目录 `../tgoskits` 的本地 checkout；
只有兄弟目录不存在时才回到托管模式。显式 checkout 允许 dirty 工作树，脚本记录构建前
后的 Git 状态并阻止构建过程改动该 checkout。

脚本按以下步骤工作：

1. 在独立 cargo target 目录离线构建 `linux-ivshmem-subscriber` 静态库，再用
   `aarch64-linux-musl-gcc -O2 -static -no-pie` 编译
   `apps/linux/ivshmem/latency/main.c`，产物是 `ivshmem-linux-latency`；
2. 用 `scripts/os/zephyr.sh orangepi-5-plus` 构建 latency 样本，产出 `zephyr.bin`
   与 `zephyr.dtb`，并把 DTB 归一到运行时形态：删除编译期 PCI host、虚拟 PL011 和
   `zephyr,*` chosen 属性，保留 `/memory@40000000` 与 `/interrupt-controller@fe600000`；
3. 发布运行物目录，写 `manifest.toml` 与 `SHA256SUMS`。

产物目录默认为 `IMAGES/orangepi/ivshmem-latency/`：

```text
linux/ivshmem-linux-latency
zephyr/zephyr.bin
zephyr/zephyr.dtb
manifest.toml
SHA256SUMS
```

三份运行物的板端落点分别是 `/guest/ivshmem/latency/linux/ivshmem-linux-latency`
（`0755`）、`/guest/ivshmem/latency/zephyr/zephyr.bin` 与
`/guest/ivshmem/latency/zephyr/zephyr.dtb`（均 `0644`），文件和目录由 root 拥有；
完整的安装命令与 sudoers 授权行见 TGOSKits 的
`benchmarks/axvisor/board-orangepi-5-plus/ivshmem-latency/README.md`。

发布前脚本已自检：`ivshmem-linux-latency` 是 AArch64 非 PIE 静态 ELF；
`zephyr.bin` 以 ARM64 `B` 开头、偏移 `0x38` 为 `ARMd`、ELF 首个 `LOAD` 段为
`0x40000000`；运行时 DTB 可被 `dtc` 解析；暂存树里的 `sha256sum -c SHA256SUMS` 通过。
`manifest.toml` 记录产物用途、板端落点路径、相对路径、字节数、SHA-256、Zephyr 与
TGOSKits/tgosimages 的来源 commit，以及参与构建的 TGOSKits 源文件 SHA-256，不写构建机
绝对路径；`latency_linux_kernel` 与 `latency_linux_module` 两个字段写明本包不提供的
板端内核与模块位置。产物校验：

```bash
cd IMAGES/orangepi/ivshmem-latency
sha256sum -c SHA256SUMS
```

该目标不进入平台 `all`，与 `ivshmem` 的取舍一致：它和 benchmark 包一样要先安装到板端
rootfs，再跑板测。需要复用已缓存的 Zephyr 环境时，可传入
`--zephyr-src-dir`/`--zephyr-sdk-dir`/`--zephyr-pyenv`（或同名环境变量）：

```bash
ZEPHYR_SRC_DIR=<zephyr-checkout> \
ZEPHYR_SDK_DIR=<zephyr-sdk> \
ZEPHYR_PYENV=<zephyr-pyenv> \
./scripts/apps/ivshmem-latency-artifacts.sh \
  --tgoskits-src /path/to/tgoskits-checkout \
  --musl-cc /path/to/aarch64-linux-musl-gcc \
  --musl-ar /path/to/aarch64-linux-musl-ar
```

经 `build.sh platform` 调用时，平台图要求可变路径落在当前平台工作区内，因此指向
工作区外的 Zephyr 缓存应直接调用本脚本，而不是平台入口。普通打包会把
`IMAGES/orangepi` 整棵目录放入 `orangepi.tar.xz`，所以该产物存在时也会随之入包。

---

## 6. 构建 QEMU AArch64 IVSHMEM mixed-guest 镜像

`ivshmem-qemu-mix.sh` 把 TGOSKits 已通过四客机 QEMU 验证的
`test-suit/axvisor/qemu/aarch64/ivshmem-mix` 源码准备逻辑迁入 tgosimages。它不生成
AxVisor VM 配置；这些配置由 TGOSKits 固化，并从标准 registry 名称
`qemu-aarch64` 的 `ivshmem-mix` 子树获取本脚本生成的六个 guest payload。默认平台
调用还从同一 TGOSKits checkout 的
`test-suit/axvisor/qemu/aarch64/ivshmem-smoke/guest-build-{publisher,subscriber}.toml`
重建两份当前 ArceOS IVSHMEM 客户机镜像。

先使用平台已有构建命令准备基础 `qemu-aarch64` 镜像树。该命令产出的
`IMAGES/qemu-aarch64/{linux,zephyr,arceos,freertos}` 均保留；本入口增补
`IMAGES/qemu-aarch64/ivshmem-mix/`，默认还刷新
`IMAGES/qemu-aarch64/arceos/arceos-ivshmem-{publisher,subscriber}.bin`：

```bash
./build.sh platform qemu-aarch64 all
```

新版 ArceOS 两端必须与本次 `ivshmem-mix` 来自同一正式 TGOSKits checkout，不能搬运
`target/` 旧缓存。脚本直接对上游 `guest-build-{publisher,subscriber}.toml` 执行
`cargo xtask arceos build --config <toml>`；其 std 构建路径使用 smoke CI 的
`aarch64-unknown-linux-musl` PIE，并输出到同目录的
`release/arceos-ivshmem-*.bin`。

生产构建默认使用构建目录中的托管 TGOSKits checkout。可选的 `--tgoskits-ref` 选择要
发布的 branch、tag 或 commit；本地联调可用 `--tgoskits-src` 直接读取已有 checkout，
脚本不会 fetch、reset、checkout 或 patch 它。QEMU builder 使用以下
`AXVISOR_IVSHMEM_*` 公开环境变量。Linux `KDIR`、`Image`、release 和模块工具链必须
来自同一构建；Zephyr
输入应使用官方 `30bef2a126198f73ecc1f8a90590579e03379b18` 与 SDK 1.0.1 对应的
工具链：

```bash
AXBUILD_TARGET_DIR=<cargo-target-dir> \
AXVISOR_IVSHMEM_LINUX_KDIR=<prepared-linux-kdir> \
AXVISOR_IVSHMEM_LINUX_IMAGE=<matching-arm64-Image> \
AXVISOR_IVSHMEM_LINUX_RELEASE=<kernel.release> \
AXVISOR_IVSHMEM_LINUX_CROSS_COMPILE=<aarch64-linux-gnu-prefix> \
AXVISOR_IVSHMEM_BUSYBOX=<aarch64-busybox> \
AXVISOR_IVSHMEM_MUSL_CC=<aarch64-linux-musl-gcc> \
AXVISOR_IVSHMEM_MUSL_AR=<aarch64-linux-musl-ar> \
ZEPHYR_BASE=<zephyr-west-workspace>/zephyr \
AXVISOR_IVSHMEM_ZEPHYR_CROSS_COMPILE=<zephyr-sdk>/bin/aarch64-zephyr-elf- \
./build.sh platform qemu-aarch64 ivshmem-mix \
  --tgoskits-ref <mainline-commit>
```

顶层入口不会为 `ivshmem-mix` 追加通用默认 `--rootfs`。也可直接调用底层
`scripts/platform/qemu.sh aarch64 ivshmem-mix`。未设置非空 `OUTPUT_DIR` 且未传
`--output-dir` 时，同时发布 mixed-guest 子树和两份顶层 ArceOS 镜像。非空
`OUTPUT_DIR` 或显式 `--output-dir` 只写独立 `ivshmem-mix` 目录；如需同时刷新
ArceOS，再给出：

```bash
./build.sh platform qemu-aarch64 ivshmem-mix \
  --output-dir <ivshmem-mix-tree> \
  --arceos-output-dir IMAGES/qemu-aarch64/arceos
```

该选项可单独或与 `--output-dir` 组合使用，只替换上述两份镜像，保留 `arceos-qemu`
及其他文件。

BusyBox 为动态链接时再设置
`AXVISOR_IVSHMEM_MUSL_LOADER=<ld-musl-aarch64.so.1>`。TGOSKits 默认 `dev` 已合入本用例
的官方配置；需要复现到固定主线提交时使用 `--tgoskits-ref`，需要直接从已固定
checkout 构建时改用 `--tgoskits-src`。脚本会核对 `AXVISOR_IVSHMEM_LINUX_IMAGE` 与 KDIR
中 `arch/arm64/boot/Image` 完全一致，并检查 KDIR 的 release 与既有 profile 所需
配置。`ZEPHYR_BASE` 还必须是 clean Git worktree，且 HEAD 严格等于上述 Zephyr pin。

Linux workload 链接当前 TGOSKits `apps/linux/ivshmem/message-peer` 生成的
`liblinux_ivshmem.a`，initramfs 还包含由同一 KDIR 构建的 write-back `ivshmem.ko` 和
BusyBox。Starry workload 编译 `client/pairwise.c` 与当前
`apps/starry/ivshmem/src/starry_ivshmem.c`，两段编译单元都固定启用
`IVSHMEM_MIX_STARRY_PERMISSIONS=1`；运行成功后输出
`IVSHMEM_STARRY_PERMISSIONS_PASS peer=2`。Zephyr runtime DTB 保留原 PCI 节点删除、
`zephyr,*` chosen 属性清理和 PL011 `stdout-path` 处理。

Zephyr consumer 合同只从当前用例的 `configs/peer-1-zephyr.toml` 读取
`kernel_load_addr` 与 `entry_point`，不在生产脚本另存一组期望值。当前字段为
`load=0x40000000`、`entry=0x4000c51c`。脚本将配置与构建 ELF 的首个 `LOAD` 地址和
实际 entry 逐项比较；配置字段缺失或任一地址不符时立即失败，不在生产方放宽。暂存树
固定包含：

```text
IMAGES/qemu-aarch64/ivshmem-mix/linux/Image
IMAGES/qemu-aarch64/ivshmem-mix/linux/initramfs.cpio.gz
IMAGES/qemu-aarch64/ivshmem-mix/starry/starryos.bin
IMAGES/qemu-aarch64/ivshmem-mix/starry/initramfs.cpio.gz
IMAGES/qemu-aarch64/ivshmem-mix/zephyr/zephyr.bin
IMAGES/qemu-aarch64/ivshmem-mix/zephyr/zephyr-runtime.dtb
```

默认发布只替换该应用拥有的 `ivshmem-mix` 子树，以及顶层 `arceos` 中上述两个精确
文件；不改同级 `linux`、`zephyr`、`freertos`、`arceos-qemu` 或其他 ArceOS 文件。
两份 ArceOS 镜像先在目标 `arceos` 目录内的同一文件系统临时目录准备；全部校验后才
替换，失败时恢复旧文件或原来的缺失状态。`ivshmem-mix` 目标目录已存在时，脚本只在
其中不含文件，或其内容完整匹配上一版本应用子树布局时才替换。`--output-dir` 仍可
指向自定义 `ivshmem-mix` 子目录，用于 staging 或测试；其独立模式不会隐式改动顶层
`arceos`。

`metadata.toml` 不含构建机绝对路径，记录父镜像 `qemu-aarch64`、suite
`ivshmem-mix`、TGOSKits 源 commit SHA 与 worktree 状态、Starry 权限开关
`ivshmem_mix_starry_permissions=true`、Linux release、Zephyr commit、合同配置路径、
实际 entry 和 load。使用现有打包与 registry 脚本生成发布归档及条目：

```bash
./build.sh release pack
# 或：scripts/tools/pack.sh --in_dir IMAGE --out_dir release
scripts/tools/github.sh \
  --registry \
  --repo rcore-os/tgosimages \
  --tag <release-tag>
```

`pack.sh` 接受只包含平台目录的 `IMAGE`，也接受包含各平台目录的 `IMAGES`，并按输入
目录的顶层目录分组。它对当前输入做普通归档，不筛选看似历史的成员，也不改写归档
内容。发布构建应使用干净的 `IMAGES/` 输入和专用的空输出目录。

在干净的当前 `qemu-aarch64` 输入下，`release/qemu-aarch64.tar.xz` 包含平台原有的
`linux`、`zephyr`、`arceos`（含现行
`arceos-ivshmem-{publisher,subscriber}.bin` 和 `arceos-qemu`）、`freertos` 和新增的
`ivshmem-mix` 子树。`github.sh` 的既有规则可把本地归档识别为 `qemu-aarch64`
ImageEntry；registry 和 GitHub Release 的上传仍须通过显式发布命令执行。同一归档名
只描述当前本地构建，不表示持续覆盖或重新发布已有版本。本入口不发布、不修改远程
registry，也不在 TGOSKits CI 中添加准备脚本。

---

## 7. 打包与部署边界

普通打包只归档调用时输入目录中的内容：

- 不删除历史目录；
- 不改写 initramfs；
- 不检查 Starry/Zephyr 缓存标记；
- 不刷新模块依赖索引；

因此，发布构建应从全新的 `IMAGES/` 构建树和专门的空输出目录生成归档。需要保留的
`robot-dual` 和当前 `ivshmem` 文件都应作为当前输入的一部分存在，而不是由打包器
从历史目录中挑选或恢复。

---

## 8. 验证边界

以下检查分别验收不同输入，不能用局部检查替代完整板端验证：

- 客户机包：在解出的 `ivshmem/` 中执行 `sha256sum -c SHA256SUMS`；
- 延迟基准包：在 `IMAGES/orangepi/ivshmem-latency/` 中执行
  `sha256sum -c SHA256SUMS`，并确认三份运行物（`linux/ivshmem-linux-latency`、
  `zephyr/zephyr.bin`、`zephyr/zephyr.dtb`）与 `manifest.toml` 记录的落点路径一致；
- SD 镜像：确认 `/guest/ivshmem/benchmark/...` 与
  `/guest/ivshmem/ballpick/...` 的路径、哈希和来源一致；
- 板端 benchmark：Linux 与 Zephyr 端按 TGOSKits benchmark 要求输出成功标记；
- QEMU mixed-guest：核对六个 guest payload、两份 ArceOS 镜像和 `metadata.toml`；
- 发布归档：从干净输入打包后检查顶层布局和归档内容。

这些检查不证明 UART、设备直通、真实机械动作或长期稳定性已经满足要求；相关验收应由
对应板端流程单独完成。

---

## 9. 建议提交范围

TGOSImages 的系统构建改动应与 AKA 机器人业务、TGOSKits 的 IVSHMEM 实现和 AxVisor
VM 配置分开提交。

不应提交：

```text
build/
IMAGES/
release/
机器人控制业务源码
AKA 感知源码
TGOSKits 虚拟机配置
```

三个仓库可以记录兼容 commit，但不应混合代码所有权。
