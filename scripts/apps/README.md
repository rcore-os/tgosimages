# 外部应用构建入口

本目录存放“业务应用属于其他仓库、系统构建环境属于 TGOSImages”场景的薄封装脚本。

当前包含六个外部应用入口：

```text
scripts/apps/aka-rk3588-zephyr.sh
scripts/apps/ivc-rk3588.sh
scripts/apps/ivshmem-board-artifacts.sh
scripts/apps/ivshmem-linux-module.sh
scripts/apps/ivshmem-qemu-mix.sh
scripts/apps/zephyr-triple-guest-functional.sh
```

`aka-rk3588-zephyr.sh` 查找 AKA 中的控制应用和同一份 TGOSKits 源码，然后调用
`scripts/os/zephyr.sh`，使用本仓库管理的 Zephyr 版本、补丁、交叉工具链和 Orange Pi 5 Plus
board 配置生成客户机镜像。

`ivc-rk3588.sh` 使用同一份 TGOSKits 源码构建 Starry 用户态程序、Zephyr IVC
demo/benchmark 客户机镜像和 StarryOS 客户机镜像，并把板端需要的文件收集到 Orange Pi
发布目录。

`ivshmem-board-artifacts.sh` 从托管或显式 TGOSKits checkout 构建 Orange Pi 5 Plus
BallPick 功能测试和 Linux/Zephyr IVSHMEM benchmark 客户机文件，也可只构建 benchmark
两端，生成带清单和校验和的可手动解包目录。

`ivshmem-linux-module.sh` 从指定的 axvisor-tools checkout 读取固定版本的 IVSHMEM
PCI/UIO 驱动源码，为指定的匹配 Linux 内核构建独立的 `uio_ivshmem.ko`。它不构建、链接
或发布 IVC 驱动和 `axvisor.ko`，默认也不联网获取源码。

`ivshmem-qemu-mix.sh` 从托管或显式 TGOSKits checkout 构建 AxVisor QEMU AArch64
四客机 IVSHMEM 测试所需的三个客户机 bundle，并增补到既有
`IMAGES/qemu-aarch64/ivshmem-mix/` 发布子树。

`zephyr-triple-guest-functional.sh` 构建 Orange Pi 5 Plus Linux + StarryOS + Zephyr
三客户机功能测试所用的 Zephyr 客户机镜像（应用源码位于本仓库 `apps/zephyr-triple-guest-functional/`），
调用 `scripts/os/zephyr.sh orangepi-5-plus` 复用现有 board、patch、SDK 与 DTB 逻辑。

本目录脚本不复制业务源码，也不负责修改 TGOSKits、部署镜像、启动 AxVisor 或运行板端
程序。

---

## 1. 仓库职责和结构

### 1.1 仓库关系

`tgosimages`、`aka-rk3588` 和 `TGOSKits` 是彼此独立的 Git 仓库，不要求使用固定的父目录
名称或本地 checkout 布局。本文命令默认从命令所属仓库的根目录执行。

```text
aka-rk3588/                               # 感知、公共协议和机器人控制应用
TGOSKits/                                 # Starry/Linux/Zephyr IVC 实现和公共应用
tgosimages/                               # 系统构建环境和发布产物
├── scripts/os/zephyr.sh                  # 通用 Zephyr 构建器
├── scripts/apps/aka-rk3588-zephyr.sh     # AKA Zephyr 入口
├── scripts/apps/ivc-rk3588.sh            # AXIVC demo/benchmark 入口
├── scripts/apps/ivshmem-board-artifacts.sh # RK3588 IVSHMEM 板端客户机包
├── scripts/apps/ivshmem-linux-module.sh  # 独立 IVSHMEM PCI/UIO 内核模块入口
├── patches/zephyr/                       # Zephyr 补丁
├── build/                                # Zephyr 源码、SDK、构建缓存
└── IMAGES/                               # 最终镜像
```

### 1.2 职责边界

AKA 负责机器人业务：

- 摄像头采集和 RKNN 推理；
- Starry→Zephyr 公共消息协议；
- IVC 发布端和订阅端适配；
- 底盘决策、机械臂状态机和看门狗；
- UART6/Feetech 业务使用方式；
- 机器人参数和控制单元测试。

TGOSImages 负责构建环境：

- 固定 Zephyr 源码版本并应用补丁；
- 准备 Python 环境和 AArch64 交叉工具链；
- 提供 Orange Pi 5 Plus Zephyr board；
- 调用 CMake/Ninja 构建 AKA application；
- 收集 BIN、ELF 和 DTB。

TGOSKits 负责 IVC 公共实现：

- Starry/Linux/Zephyr 的 AXIVC 传输、UAPI 和消息处理；
- `apps/starry/ivshmem` 用户态应用源码；
- `apps/zephyr/ivshmem` Zephyr module 和 demo/benchmark samples。

TGOSKits/AxVisor 负责板端系统集成：

- 创建 StarryOS 和 Zephyr 两台客户机；
- 分配 vCPU、内存和设备；
- 提供 IVC 共享区和通知；
- 把 UART6 直通给 Zephyr；
- 组装、上传和启动板端镜像。

### 1.3 为什么控制源码放在 AKA

如果 Starry 感知代码在 AKA、Zephyr 控制代码在 TGOSImages，会导致一项机器人功能需要
跨两个仓库修改，公共协议也容易被两边重复定义。

现在感知、协议和控制统一由 AKA 维护，但运行时仍分别位于 StarryOS 与 Zephyr 两台客户机。
TGOSImages 继续独立管理 Zephyr 系统环境，不引入具体机器人的状态机和动作参数。

---

## 2. TGOSImages 为此增加的能力

相关文件：

```text
.gitignore
README_CN.md
scripts/os/zephyr.sh
scripts/apps/README.md
scripts/apps/aka-rk3588-zephyr.sh
scripts/apps/ivshmem-linux-module.sh
```

机器人控制应用、公共协议及其测试属于 AKA，不应复制进 TGOSImages。

### 2.1 通用 Zephyr 构建器支持外部应用

`scripts/os/zephyr.sh` 新增：

```text
--app <path>
```

路径规则：

- 绝对路径直接作为 CMake application source；
- 相对路径仍相对于下载后的 `ZEPHYR_SRC_DIR`；
- 未提供 `--app` 时继续使用各平台原来的默认 application。

使用自定义应用时，构建目录会追加 application basename：

```text
build/objects/zephyr/orangepi-5-plus-orangepi_robot_control
```

这可以避免与默认 benchmark 共用构建目录。

脚本还会比较 `CMakeCache.txt` 中的 `CMAKE_HOME_DIRECTORY`。如果缓存来自应用迁移前的
另一个源码路径，只重建对应 application build directory，避免 CMake 继续链接旧源码。

该修改没有改变 Zephyr 固定 ref、补丁流程、SDK、Python 环境、Orange Pi board 和其他
平台的默认 application。

### 2.2 AKA 专用入口

`aka-rk3588-zephyr.sh` 只负责：

1. 查找或下载 AKA，并选择完成 TGOSKits 迁移的控制应用 ref；
2. 按 `ivc-rk3588.sh` 相同的路径语义解析 TGOSKits；
3. 检查 `zephyr/orangepi_robot_control/CMakeLists.txt`、该应用的
   `CONFIG_TGOS_IVC=y` 和 `apps/zephyr/ivshmem/zephyr/module.yml`；
4. 打印实际使用的路径、ref/commit 和工作区状态；
5. 把应用绝对路径和 TGOSKits module 一起交给通用 Zephyr 构建器。

最终调用关系：

```text
scripts/apps/aka-rk3588-zephyr.sh
    ↓ --app <AKA绝对路径>/zephyr/orangepi_robot_control
    ↓ --extra-module <TGOSKits绝对路径>/apps/zephyr/ivshmem
scripts/os/zephyr.sh orangepi-5-plus
    ↓
CMake + Ninja
```

### 2.3 生成目录忽略规则

仓库已忽略 `build/`、`IMAGES/`、`release/` 等生成目录，并补充：

```text
/twister-out*/
```

Twister 生成的 CMake cache、对象文件、ELF、XML/JSON 和日志都不应提交。

---

## 3. 基本使用方法

### 3.1 从 TGOSImages 构建

推荐命令：

```bash
# 在 tgosimages 仓库根目录执行
./scripts/apps/aka-rk3588-zephyr.sh
```

脚本按以下顺序查找 AKA：

1. `--aka-dir <路径>`；
2. 环境变量 `AKA_RK3588_DIR`；
3. `tgosimages` 同级的 `aka-rk3588` checkout；
4. 以上均不存在时，在 `tgosimages` 同级创建 `aka-rk3588` checkout。

新 clone 默认使用 AKA 的公开 `dual` ref，但 `dual` 的历史提交可能只包含旧 AXIVC
应用，尚不包含本地的 TGOSKits 端口。AKA 上游默认 `master` 甚至没有
`zephyr/orangepi_robot_control`；因此未修改的远端 `master` 或旧 `dual` checkout 都不能
写成“已迁移”。只有在所选 ref 已发布应用目录且 `prj.conf` 启用 `CONFIG_TGOS_IVC=y`
后，才能用于本构建入口；否则应通过 `--aka-ref` 或 `AKA_RK3588_REF` 指向已发布的迁移 ref。

TGOSKits 与 `ivc-rk3588.sh` 使用相同的 `--tgoskits-*` 参数和 `TGOSKITS_*` 环境变量。
`--tgoskits-src-dir`（或 `TGOSKITS_SRC_DIR`）直接使用显式 checkout，不 fetch、reset、
checkout 或 patch；未指定时在 `build/tgoskits-starry-ivc` 管理默认 `dev` checkout。
Zephyr 入口把 `${TGOSKITS_SRC_DIR}/apps/zephyr/ivshmem` 作为 `--extra-module`，不再解析或
下载独立的 `ivc-sdk`。

输出会包含：

```text
TGOSIMAGES_DIR=<tgosimages-checkout>
AKA_RK3588_SOURCE_MODE=local|managed
AKA_RK3588_DIR=<aka-rk3588-checkout>
AKA_RK3588_REF=<actual-branch-or-commit>
AKA_RK3588_COMMIT=<commit>
AKA_RK3588_WORKTREE=clean|dirty
TGOSKITS_SOURCE_MODE=local|managed
TGOSKITS_SRC_DIR=<tgoskits-checkout>
TGOSKITS_MODULE_DIR=<tgoskits-checkout>/apps/zephyr/ivshmem
TGOSKITS_COMMIT=<commit>
TGOSKITS_WORKTREE=clean|dirty
```

应先检查这些信息，确认没有选错同名仓库或遗漏未提交源码。

### 3.2 指定 AKA 路径

```bash
./scripts/apps/aka-rk3588-zephyr.sh \
  --aka-dir <aka-rk3588-checkout>
```

同时指定 TGOSKits checkout：

```bash
./scripts/apps/aka-rk3588-zephyr.sh \
  --aka-dir <aka-rk3588-checkout> \
  --tgoskits-src-dir <tgoskits-checkout>
```

或者：

```bash
AKA_RK3588_DIR=<aka-rk3588-checkout> \
./scripts/apps/aka-rk3588-zephyr.sh
```

### 3.3 下载地址和版本

AKA 不存在时可以覆盖 clone 地址：

```bash
./scripts/apps/aka-rk3588-zephyr.sh \
  --aka-repo-url https://example.com/aka-rk3588.git
```

新 clone 默认检出公开的 `dual` ref；但只有该 ref 已包含 TGOSKits 端口时才能构建。
需要改为已发布的迁移 branch、tag 或 commit 时可显式覆盖：

```bash
./scripts/apps/aka-rk3588-zephyr.sh \
  --aka-ref <migrated-ref>
```

已有 AKA 工作树按原样使用，不会被自动执行：

- pull；
- checkout 或切换分支；
- reset；
- clean；
- 覆盖本地修改。

若目录已经存在，`--aka-ref` 会被忽略并打印提示。需要更新时，应由使用者进入 AKA 仓库
显式处理版本和本地修改。若已有 checkout 报错找不到控制应用，应显式切换到包含
`zephyr/orangepi_robot_control` 的迁移 ref，而不是假定默认分支已经迁移。

### 3.4 从 AKA 侧构建

AKA 提供对称入口：

```bash
# 在 aka-rk3588 仓库根目录执行
./scripts/build_zephyr_control.sh
```

该脚本定位同级 TGOSImages 后，仍会调用本目录的专用入口。因此两个命令使用相同 AKA
源码和相同 TGOSImages 工具链，不存在两份控制实现。

非同级布局：

```bash
./scripts/build_zephyr_control.sh \
  --tgosimages-dir <tgosimages-checkout>
```

### 3.5 传递 Zephyr 参数

本入口不认识的参数会继续传给 `scripts/os/zephyr.sh`。

指定镜像名称：

```bash
./scripts/apps/aka-rk3588-zephyr.sh \
  --image-name orangepi-robot-control
```

指定输出目录：

```bash
./scripts/apps/aka-rk3588-zephyr.sh \
  --images-dir <output-directory>
```

查看通用参数：

```bash
./scripts/os/zephyr.sh --help
```

### 3.6 构建 AXIVC demo 和 benchmark

Orange Pi 5 Plus 上的 Zephyr-Starry IVC 测例使用：

```bash
# 在 tgosimages 仓库根目录执行
./build.sh platform orangepi-5-plus ivc
```

也可以直接调用薄封装脚本：

```bash
./scripts/apps/ivc-rk3588.sh
```

若希望构建 Orange Pi 5 Plus 平台相关的全部镜像和 IVC payload，可以省略子命令：

```bash
./build.sh platform orangepi-5-plus
```

默认行为：

- 默认在 `build/tgoskits-starry-ivc` 管理一份 TGOSKits checkout，ref 默认为 `dev`；
  用户态、Zephyr 和 StarryOS 都从这同一份 resolved commit 构建。
- `--tgoskits-src-dir` 可指定本地 TGOSKits checkout；脚本只读取该 checkout，不执行
  fetch、reset、checkout 或 patch，支持 linked worktree，允许构建 dirty 工作树并记录其状态。
- `--tgoskits-ref` 与显式本地 checkout 同时使用时，本地 `HEAD` 必须与 ref 一致。
- StarryOS 日志级别默认为 `Error`。
- Zephyr module root 为 `apps/zephyr/ivshmem`，demo/benchmark application 分别为
  `samples/ivc-demo` 和 `samples/ivc-starry-benchmark`；兼容旧的
  `samples/demo`、`samples/benchmark` 名称。
- Starry 用户态程序由 `apps/starry/ivshmem/Makefile` 构建，`CC` 固定传入所选 musl
  AArch64 交叉编译器，产物写入 `BUILD_DIR`。
- benchmark 迭代次数默认与 TGOSKits 应用一致为 `100`，并向 Starry 与 Zephyr 构建传入
  同一个 `AXIVC_BENCH_ITERATIONS`。
- 两个 Zephyr sample 使用独立 build subdirectory，并分别收集同一次构建的 BIN、ELF、
  DTB 和 MAP。
- StarryOS 使用 `apps/starry/ivshmem/board-orangepi-5-plus.toml`，该配置必须启用
  `starry-kernel/axivc-ivshmem`。脚本不修改 TGOSKits 的全局默认 Starry 配置。

常用覆盖参数：

```bash
./build.sh platform orangepi-5-plus ivc \
  --tgoskits-src-dir <tgoskits-checkout> \
  --tgoskits-ref <commit-or-ref> \
  --starry-log Error
```

发布目录会生成以下板端 payload：

```text
IMAGES/orangepi/ivc/guest/starry/orangepi-5-plus
IMAGES/orangepi/ivc/guest/zephyr/zephyr-ivc-demo.bin
IMAGES/orangepi/ivc/guest/zephyr/zephyr-ivc-demo.{elf,dtb,map}
IMAGES/orangepi/ivc/guest/zephyr/zephyr-ivc-benchmark.bin
IMAGES/orangepi/ivc/guest/zephyr/zephyr-ivc-benchmark.{elf,dtb,map}
IMAGES/orangepi/ivc/usr/bin/ivc-demo
IMAGES/orangepi/ivc/usr/bin/ivc-starry-bench
IMAGES/orangepi/ivc/artifact-manifest.toml
IMAGES/orangepi/ivc/SHA256SUMS
```

其中 `zephyr-ivc-*` BIN 是板端使用的 Zephyr IVC 镜像文件名，保持原有 release basename。
同名 ELF/DTB/MAP 用于校验同一次构建和入口信息。`artifact-manifest.toml` 记录每个产物的
SHA-256、TGOSKits/tgosimages provenance、benchmark 迭代次数，以及 Zephyr ELF entry/load
地址。Starry release manifest 会记录 TGOSKits ref、resolved commit、dirty 状态和 build
config。新应用静态链接，不再生成 `usr/lib/libaxivc.so` 或空 `usr/lib` 目录。

构建完成后可以生成发布包：

```bash
./build.sh release pack
```

默认 release 打包入口是 `IMAGES/`，因此 `release/orangepi.tar.xz` 会包含整个
`IMAGES/orangepi`，也就包含上面的 `ivc/guest` 和 `ivc/usr` 文件。部署由项目 CI 或板卡
管理环境负责；服务器地址、认证信息和临时解包目录不写入仓库文档。

### 3.7 构建 Orange Pi 三客户机功能 Zephyr 镜像

板卡用例 `board-orangepi-5-plus-triple-guest-functional` 的第三台客户机是一个 Zephyr Shell
镜像，用作 Orange Pi 5 Plus Linux + StarryOS + Zephyr 三客户机功能测试。构建入口是：

```bash
# 在 tgosimages 仓库根目录执行
./scripts/apps/zephyr-triple-guest-functional.sh
```

它调用 `scripts/os/zephyr.sh orangepi-5-plus`，把 `--app` 指向本仓库的
`apps/zephyr-triple-guest-functional/`，并把输出目录与镜像名固定为
`IMAGES/orangepi/zephyr` 和 `zephyr-triple-guest-functional`。
Zephyr 固定 ref、`patches/zephyr`、SDK、Python 环境和 `orangepi_5_plus_rk3588` board 都与
默认 `orangepi-5-plus` 目标一致，默认 latency_measure 构建及其
`IMAGES/orangepi/zephyr/orangepi-5-plus*` 产物不受影响。

产物落在标准 Orange Pi Zephyr 镜像目录，三个文件同名前缀、同一次构建：

```text
IMAGES/orangepi/zephyr/zephyr-triple-guest-functional
IMAGES/orangepi/zephyr/zephyr-triple-guest-functional.elf
IMAGES/orangepi/zephyr/zephyr-triple-guest-functional.dtb
```

`clean` 必须作为唯一参数调用，只删除本 profile 自己的构建树（`BUILD_WORK_DIR` 下，默认
为 `build/objects/zephyr/orangepi-5-plus-zephyr-triple-guest-functional`）与上面三个
产物，不会清空共享的 `IMAGES/orangepi/zephyr` 目录。其它构建参数继续转发给
`scripts/os/zephyr.sh`；`--app`、`--images-dir` 和 `--image-name` 由本入口固定。

应用使用 Zephyr 自带的 shell、kernel shell、device shell 与 thread monitor，串口提示符
保持 `zephyr:~$ `，用于板卡检查的 `kernel version`、`kernel thread list`、`device list`
命令。`apps/zephyr-triple-guest-functional/boards/orangepi_5_plus_rk3588.overlay` 把
`sram0` 钉到 Zephyr 虚拟机配置实际映射的 128 MiB 窗口，`&gic` 保持板卡固件地址不变。

### 3.8 构建 Linux 客户机 IVSHMEM 内核模块（NC legacy / Write-Back）

该入口支持两个互斥的显式源码模式：保留的 NC legacy 模式构建
`uio_ivshmem.ko`，Write-Back 模式构建 `ivshmem.ko`。两种模式都只读取用户指定
的本地 checkout，不 clone、fetch、reset、checkout 或 patch 源码，也不查找 SDK、使用
网络或探测本机默认内核。`--kernel-build-dir` 必须指向目标 Linux 客户机实际使用内核对应
的已配置构建树或安装头文件；`--output-dir` 只接收本次构建的一个本地模块。

#### 3.8.1 NC legacy：固定 axvisor-tools UIO 模块

`--driver-src-dir`（或 `AXVISOR_TOOLS_SRC_DIR`）继续使用原有固定来源和行为：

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
  --output-dir <nc-module-output-directory>
```

脚本在隔离的 `mktemp` 目录中复制上述两份源码，生成只调用
`axvisor_ivshmem_register()`/`axvisor_ivshmem_unregister()` 的极薄
`module_init`/`module_exit` 包装和 Kbuild，并且只原子发布 `uio_ivshmem.ko`。目标 kernel
应启用：

```text
CONFIG_MODULES=y
CONFIG_PCI=y
CONFIG_PCI_MSI=y
CONFIG_UIO=y           # y 或 m 均可
```

`CONFIG_UIO=m` 时目标镜像还必须携带与该内核匹配的 `uio.ko`。AArch64 GICv3 ITS 中断路径
还需 `CONFIG_ARM_GIC_V3_ITS=y`。部署到客户机后先确认没有旧 `axvisor.ko` 同时占用
IVSHMEM PCI ID `1af4:1110`，再按模块依赖加载 `uio` 和 `uio_ivshmem`：

```bash
modinfo /path/on/target/uio_ivshmem.ko
modprobe uio
modprobe uio_ivshmem
# 或：insmod /path/on/target/uio.ko
#     insmod /path/on/target/uio_ivshmem.ko
lspci -nn -d 1af4:1110
```

#### 3.8.2 Write-Back：TGOSKits AArch64 BAR2 模块

Write-Back 模式必须通过 `--tgoskits-src-dir` 显式给出本地 TGOSKits checkout。脚本只读取
并复制以下两个 reviewed 文件，不搜索同级或默认 checkout：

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
`<ivshmem-module-output-directory>/ivshmem.ko`；不会改动 checkout，也不会生成或发布
`uio_ivshmem.ko`、`ivc.ko` 或 `axvisor.ko`。TGOSKits checkout 若可读，脚本会记录其
Git HEAD；实际来源以打印出的 C/Kbuild SHA-256 为准。

镜像构建器必须把用目标内核 `KDIR` 构建出的 `ivshmem.ko` 安装进 Linux 客户机的
模块树，并保证它在任何进程调用 `ivc_open_peer` 前完成加载。仅有 `.ko` 文件还不够；应在
客户机 rootfs 中执行与目标 release 匹配的 `depmod`，并通过
`/etc/modules-load.d/ivshmem.conf` 自动加载，或在启动 IVC 服务前显式 `insmod`：

```bash
# 以下路径和 release 必须对应目标 Linux 客户机，由镜像构建器安排
install -D -m 0644 <ivshmem-module-output-directory>/ivshmem.ko \
  /lib/modules/<guest-kernel-release>/extra/ivshmem.ko
depmod -a <guest-kernel-release>
printf '%s\n' ivshmem > \
  /etc/modules-load.d/ivshmem.conf

# 或不依赖 modules-load，在 ivc_open_peer 所在程序启动前手工加载
insmod /lib/modules/<guest-kernel-release>/extra/ivshmem.ko
```

模块会匹配 Write-Back revision 的 `1af4:1110` PCI 设备并创建
`/dev/tgos-ivshmem-<pci>` 节点。`ivc_open_peer` 所在服务必须在模块 probe 成功后启动；
使用 `modules-load` 时还需确保服务启动顺序晚于系统模块加载。模块的 vermagic 和符号版本
必须与目标客户机内核匹配，使用不匹配的 `.ko` 不应部署。

以上只是镜像构建器的集成约定；本脚本不写镜像、不安装模块、不运行 `depmod`/`insmod`，也
不修改客户机启动配置。

### 3.9 构建 RK3588 IVSHMEM 板端客户机包

`ivshmem-board-artifacts.sh` 默认仍完成 BallPick functional 和 IVSHMEM benchmark
两组客户机输入的构建、清理、校验和打包。benchmark 使用当前 TGOSKits
`benchmarks/axvisor/board-orangepi-5-plus/ivshmem-benchmark/README.md` 规定的
Linux 发起端与 Zephyr 回显端，正式产物固定使用 prepared 载荷、CMake `prepared.conf`
和 100 轮迭代，不再读取或打包旧的 Starry benchmark。

未指定 `--tgoskits-src` 时，脚本保持托管模式：使用
`--tgoskits-repo-url` 与 `--tgoskits-ref` 在
`build/ivshmem-rk3588/tgoskits` 管理源码，并要求 checkout 干净。需要包含尚未提交的
TGOSKits benchmark 源时，传入显式 checkout；该模式与
`ivshmem-qemu-mix.sh --tgoskits-src` 一致，不 fetch、reset、checkout 或 patch，
允许 dirty 工作树，但会记录初始状态并阻止构建过程继续改动该 checkout。Linux `KDIR`、
BusyBox 和交叉工具链必须来自目标镜像的同一构建环境。

只构建 Linux/Zephyr benchmark 这一对镜像、不构建 StarryOS 或 BallPick 时使用：

```bash
./scripts/apps/ivshmem-board-artifacts.sh \
  --benchmark-only \
  --tgoskits-src /path/to/tgoskits-checkout \
  --linux-kdir /path/to/matching-linux-kdir \
  --busybox /path/to/aarch64-busybox \
  --linux-cross-compile aarch64-linux-gnu- \
  --musl-cc /path/to/aarch64-linux-musl-gcc \
  --musl-ar /path/to/aarch64-linux-musl-ar
```

显式 checkout 若同时给出 `--tgoskits-ref`，其 HEAD 必须与该 ref 指向的 commit 相同。
benchmark-only 不需要 `clang`、`rust-lld` 或 StarryOS 输入；若要同时打包默认两组，
去掉 `--benchmark-only`，并仍可使用同一个 `--tgoskits-src`。

若 BusyBox 是动态链接的可执行文件，还需要
`--musl-loader /path/to/ld-musl-aarch64.so.1`。Linux `Image` 直接取
`<linux-kdir>/arch/arm64/boot/Image`，不需要也不接受独立镜像路径。需要复用已构建
StarryOS 镜像时，
`--starry-image` 必须同时提供 `--starry-source-commit`，且 commit 等于本次 TGOSKits
checkout 的 commit；默认仍由 `scripts/os/starry.sh` 从该 checkout 构建。该选项不适用于
`--benchmark-only`。可用 `--output-dir` 改变 manifest tree，或用 `--archive` 改变默认的
同级 `.tar.gz` 路径。

默认两组输出树为 `IMAGES/orangepi/ivshmem-rk3588/`，同级
`IMAGES/orangepi/ivshmem-rk3588.tar.gz` 是可直接复制并手动解包的发布包。解包后先进入
`ivshmem-rk3588/` 并对 `SHA256SUMS` 执行 `sha256sum -c SHA256SUMS`。benchmark-only
默认使用独立目录 `IMAGES/orangepi/ivshmem-benchmark/` 和同名 `.tar.gz`，因此不会覆盖
默认两组包。若显式指定的目标已有另一 artifact set 的包，脚本会拒绝替换。包内可部署路径：

```text
guest/ivshmem/ballpick/linux/{Image,initramfs.cpio.gz}
guest/ivshmem/ballpick/starry/{orangepi-5-plus,initramfs.cpio.gz}
guest/ivshmem/ballpick/zephyr/{zephyr.bin,zephyr.dtb}
guest/ivshmem/benchmark/linux/{Image,initramfs.cpio.gz}
guest/ivshmem/benchmark/zephyr/{zephyr.bin,zephyr.dtb}
```

BallPick functional 源码从 TGOSKits 的
`apps/axvisor/normal/board-ballpick-robot/ivshmem/functional` 读取，Linux 与 StarryOS
initramfs 都把 helper 安装为 `/usr/bin/ballpick-ivshmem-job`。benchmark 的 Linux
用户态由当前 `linux-ivshmem-subscriber` 静态 C 库链接，安装为
`/usr/bin/ivshmem-linux-bench`。为对齐 Rust-Shyper 的 Linux testShmem Makefile 默认
`CFLAGS=-g`，benchmark 用户态使用 `-O0 -g`；BallPick 和 Linux 静态库的构建参数不变。
initramfs 的 `/init` 来自同一 TGOSKits benchmark 目录，核对
`/etc/ivshmem-linux-release` 后加载同一 KDIR 构建的
`/lib/modules/ivshmem.ko`。benchmark Linux initramfs 包含动态提示符所需的
BusyBox `ash`、`sh`、`mount`、`grep`、`cat`、`insmod`、`sleep` 等 applet。

包只包含客户机启动输入，不含 AxVisor VM 配置或 FIT。手动部署时，将所选用例的 Linux
`Image`/initramfs、StarryOS kernel/initramfs、Zephyr BIN/runtime DTB 分别复制到板端镜像
流程现有的对应输入位置；BallPick Linux initramfs 已包含与同一 KDIR 构建的 write-back
`ivshmem.ko`。两类 Linux initramfs 都不复用另一 case 的模块副本。不要把这些文件暂存回
TGOSKits 源码树。

`manifest.toml` 记录 `artifact_set=all|benchmark`、Linux release 与模块 SHA-256、
prepared 100 轮 benchmark、TGOSKits source mode/ref/commit/worktree、tgosimages commit、
全部 benchmark 源输入及产物的 SHA-256，不写构建机绝对路径。Zephyr BIN 会检查 ARM64 `B`
首指令、偏移 `0x38` 的 `ARMd` magic，以及 ELF 首个 `LOAD` 段位于 `0x40000000`；
runtime DTB 会删除编译期 PCI host、虚拟 PL011 和对应 `zephyr,*` chosen 属性。脚本不会向
TGOSKits 工作树写入 VM 配置、cargo target、客户机 root 或最终产物。

产物打包后按 TGOSKits benchmark README 验收：

```bash
cargo xtask axvisor test board \
  --board orangepi-5-plus-ivshmem-benchmark \
  --board-type OrangePi-5-Plus
```

验收要求四档 256 KiB、512 KiB、1 MiB、10 MiB 各 100 轮，Linux 输出
`AXVISOR_IVSHMEM_BENCH_RESULT=PASS mode=roundtrip` 并正常退出，Zephyr 输出
`IVSHMEM Zephyr benchmark echo pass`，总发送与接收字节数均为 `1232076800`。

### 3.10 构建 QEMU AArch64 IVSHMEM mixed-guest 镜像

`ivshmem-qemu-mix.sh` 把 TGOSKits 已通过四客机 QEMU 验证的
`test-suit/axvisor/qemu/aarch64/ivshmem-mix` 源码准备逻辑迁入 tgosimages。它不生成
AxVisor VM 配置；这些配置由 TGOSKits 固化，并从标准 registry 名称
`qemu-aarch64` 的 `ivshmem-mix` 子树获取本脚本生成的六个 guest payload。

先使用平台已有构建命令准备基础 `qemu-aarch64` 镜像树。该命令产出的
`IMAGES/qemu-aarch64/{linux,zephyr,arceos,freertos}` 均保留，本入口只增补
`IMAGES/qemu-aarch64/ivshmem-mix/`：

```bash
./build.sh platform qemu-aarch64 all
```

生产构建默认使用构建目录中的托管 TGOSKits checkout。
可选的 `--tgoskits-ref` 选择要发布的 branch、tag 或 commit；本地联调可用 `--tgoskits-src`
直接读取已有 checkout，脚本不会 fetch、reset、checkout 或 patch 它。宿主输入沿用
AxVisor 原有 producer 环境变量。Linux `KDIR`、`Image`、release 和模块工具链必须来自
同一构建；Zephyr 输入应使用官方
`30bef2a126198f73ecc1f8a90590579e03379b18` 与 SDK 1.0.1 对应的工具链：

```bash
AXBUILD_TARGET_DIR=<cargo-target-dir> \
AXVISOR_IVC_LINUX_KDIR=<prepared-linux-kdir> \
AXVISOR_IVC_LINUX_IMAGE=<matching-arm64-Image> \
AXVISOR_IVC_LINUX_RELEASE=<kernel.release> \
AXVISOR_IVC_LINUX_CROSS_COMPILE=<aarch64-linux-gnu-prefix> \
AXVISOR_IVC_BUSYBOX=<aarch64-busybox> \
AXVISOR_IVC_MUSL_CC=<aarch64-linux-musl-gcc> \
AXVISOR_IVC_MUSL_AR=<aarch64-linux-musl-ar> \
ZEPHYR_BASE=<zephyr-west-workspace>/zephyr \
AXVISOR_IVC_ZEPHYR_CROSS_COMPILE=<zephyr-sdk>/bin/aarch64-zephyr-elf- \
./scripts/apps/ivshmem-qemu-mix.sh \
  --tgoskits-ref <ref>
```

BusyBox 为动态链接时再设置 `AXVISOR_IVC_MUSL_LOADER=<ld-musl-aarch64.so.1>`。
脚本会核对 `AXVISOR_IVC_LINUX_IMAGE` 与 KDIR 中
`arch/arm64/boot/Image` 完全一致，并检查 KDIR 的 release 与既有 profile 所需配置。
`ZEPHYR_BASE` 还必须是 clean Git worktree，且 HEAD 严格等于上述 Zephyr pin。
Linux workload 链接当前 TGOSKits `apps/linux/ivshmem/message-peer` 生成的
`liblinux_ivshmem.a`，initramfs 还包含由同一 KDIR 构建的 write-back
`ivshmem.ko` 和 BusyBox。Starry workload 编译 `client/pairwise.c` 与当前
`apps/starry/ivshmem/src/starry_ivshmem.c`，两段编译单元都固定启用
`IVSHMEM_MIX_STARRY_PERMISSIONS=1`；运行成功后输出
`IVSHMEM_STARRY_PERMISSIONS_PASS peer=2`。Zephyr runtime DTB 保留原 PCI 节点删除、
`zephyr,*` chosen 属性清理和 PL011 `stdout-path` 处理。

Zephyr consumer 合同只从当前用例的 `configs/peer-1-zephyr.toml` 读取
`kernel_load_addr` 与 `entry_point`，不再在生产脚本另存一组期望值。当前字段为
`load=0x40000000`、`entry=0x4000c51c`。脚本将配置与构建 ELF 的首个 `LOAD`
地址和实际 entry 逐项比较；配置字段缺失或任一地址不符时立即失败，不在生产方放宽。
暂存树固定包含：

```text
IMAGES/qemu-aarch64/ivshmem-mix/linux/Image
IMAGES/qemu-aarch64/ivshmem-mix/linux/initramfs.cpio.gz
IMAGES/qemu-aarch64/ivshmem-mix/starry/starryos.bin
IMAGES/qemu-aarch64/ivshmem-mix/starry/initramfs.cpio.gz
IMAGES/qemu-aarch64/ivshmem-mix/zephyr/zephyr.bin
IMAGES/qemu-aarch64/ivshmem-mix/zephyr/zephyr-runtime.dtb
```

默认发布只替换该应用拥有的 `ivshmem-mix` 子树，不修改同级 `linux`、`zephyr`、`arceos`
或 `freertos`。若目标目录已存在，脚本只在其中不含文件，或其内容完整匹配上一版本应用
子树布局时才替换。`--output-dir` 仍可指向自定义的 `ivshmem-mix` 子目录，用于 staging
或测试。

`metadata.toml` 不含构建机绝对路径，记录父镜像 `qemu-aarch64`、suite
`ivshmem-mix`、TGOSKits 源 commit SHA 与 worktree 状态、Starry 权限开关
`ivshmem_mix_starry_permissions=true`、Linux release、Zephyr commit、合同配置路径、
实际 entry 和 load。使用现有打包与 registry 脚本生成发布归档及条目：

```bash
./build.sh release pack
# 或：scripts/tools/pack.sh --in_dir IMAGES --out_dir release
scripts/tools/github.sh \
  --registry \
  --repo rcore-os/tgosimages \
  --tag <release-tag>
```

`pack.sh` 按 `IMAGES/` 的顶层目录分组，本平台只生成
`release/qemu-aarch64.tar.xz`；归档根包含平台原有的 `linux`、`zephyr`、`arceos`、
`freertos` 和新增的 `ivshmem-mix` 子树。`github.sh` 的既有规则把归档识别为
`qemu-aarch64` ImageEntry，`arch = "aarch64"`，`sha256` 为归档哈希，`url` 指向相同 tag
的 GitHub Release 资产。新版本的默认 registry 因此更新同名 `qemu-aarch64` 条目。上传仍由
既有发布流程显式执行；本入口不发布、不修改远程 registry，也不在 TGOSKits CI 中添加准备
脚本。

---

## 4. 构建产物和验证

### 4.1 默认产物

```text
IMAGES/orangepi/zephyr/orangepi-5-plus
IMAGES/orangepi/zephyr/orangepi-5-plus.elf
IMAGES/orangepi/zephyr/orangepi-5-plus.dtb
```

| 文件 | 作用 |
| --- | --- |
| `orangepi-5-plus` | Zephyr 客户机 BIN，供 AxVisor 加载 |
| `orangepi-5-plus.elf` | 带符号 ELF，用于反汇编和调试 |
| `orangepi-5-plus.dtb` | Zephyr 构建生成的客户机设备树 |

若修改 `--image-name`，还要同步确认 TGOSKits 打包流程使用相同文件名，否则板端可能继续
加载旧镜像。

### 4.2 确认正式控制应用已链接

```bash
strings IMAGES/orangepi/zephyr/orangepi-5-plus.elf \
  | rg ZEPHYR_ROBOT_CONTROL_START
```

应找到：

```text
ZEPHYR_ROBOT_CONTROL_START protocol=2 source=axvisor-ivc uart=uart6
```

这只证明正式 application 被链接进 ELF，不证明 IVC、UART6 或机械设备已经在板端工作。

### 4.3 记录哈希

```bash
sha256sum \
  IMAGES/orangepi/zephyr/orangepi-5-plus \
  IMAGES/orangepi/zephyr/orangepi-5-plus.elf \
  IMAGES/orangepi/zephyr/orangepi-5-plus.dtb
```

部署时应将这里的 BIN/DTB 哈希与 TGOSKits 实际打包文件、最终 FIT 和板端加载文件逐级
对照。

### 4.4 Host 控制测试

测试源码位于 AKA，Zephyr 测试环境由 TGOSImages 提供：

```bash
# 在 tgosimages 仓库根目录执行，并显式提供外部仓库和 Python 环境
AKA_RK3588_DIR=<aka-rk3588-checkout>
ZEPHYR_PYTHON=<zephyr-python>
ZEPHYR_BASE="$PWD/build/zephyr" \
ZEPHYR_TOOLCHAIN_VARIANT=host \
"${ZEPHYR_PYTHON}" build/zephyr/scripts/twister \
  -T "${AKA_RK3588_DIR}/zephyr/orangepi_robot_control/tests" \
  -p native_sim/native/64
```

当前 4 项测试覆盖：

- 感知结果立即驱动底盘，不等待机械臂 50 ms 周期；
- 机械臂插值只在独立 tick 中推进；
- 输入看门狗可重置且单次触发；
- 超时停车后新输入恢复控制。

拆分后已有 4/4 通过记录。这些 host 测试不覆盖真实 IVC HVC、UART6、舵机供电和机械
动作。

---

## 5. 与部署和运行的关系

TGOSImages 构建结束后不会自动：

- 修改 TGOSKits 配置；
- 复制镜像到 TGOSKits 临时目录；
- 重建 AxVisor FIT；
- 上传或重启 Orange Pi；
- 启动 StarryOS 感知程序。

完整链路：

```text
AKA 机器人源码
    ↓
TGOSImages 构建 Zephyr BIN/ELF/DTB
    ↓
TGOSKits/AxVisor 组装双客户机镜像并部署
    ↓
Zephyr 启动后自动运行控制 application
    ↓
StarryOS 运行 AKA 的 run_dual_pick.sh
    ↓
Starry 感知结果经 IVC 驱动 Zephyr 控制
```

Zephyr 控制 application 静态链接进客户机镜像，不是在 Zephyr Shell 中从文件系统启动的
独立 ELF。客户机启动后 `main()` 自动执行；Shell 只用于观察和诊断。

感知、公共协议、控制状态机、UART6、看门狗和日志说明位于 AKA：

```text
AKA_RK3588_MODIFICATIONS.md
zephyr/orangepi_robot_control/README.md
```

---

## 6. 当前验证边界

拆分后已验证：

- 从 AKA 入口构建 Zephyr Orange Pi 镜像成功；
- 从 TGOSImages 入口构建同一应用成功；
- 两个入口的 BIN、ELF 和 DTB 哈希一致；
- ELF 包含正式控制入口，不含临时死锁复现入口；
- Zephyr host 控制测试 4/4 通过；
- shell 语法和 `git diff --check` 通过。

这些结果不能证明：

- 新产物已经被 TGOSKits 打包；
- 板端启动的一定是该哈希镜像；
- UART6 时钟、pinmux 和直通正确；
- Starry→Zephyr IVC 可以在当前板端长期稳定运行；
- 车轮方向、机械臂动作或真实捡球正确；
- 24 小时稳定性和严格实时性达标。

构建、板端启动、设备、架空动作、落地捡球和长期压力测试应分别验收。

---

## 7. 常见问题

### 7.1 找不到控制应用

```text
ERROR: Zephyr robot application not found
```

确认 `--aka-dir` 指向 AKA 根目录，并存在：

```text
zephyr/orangepi_robot_control/CMakeLists.txt
```

若使用的是 AKA 默认 `master` 或未包含 TGOSKits 端口的旧 `dual`，请改为其他已迁移 ref。
脚本不会 reset 或切换已有 checkout。迁移后的应用 `prj.conf` 必须启用
`CONFIG_TGOS_IVC=y`。另需确认 `--tgoskits-src-dir` 指向包含
`apps/zephyr/ivshmem/zephyr/module.yml` 的 TGOSKits checkout。

### 7.2 找不到 TGOSImages 专用入口

从 AKA 侧执行时如果提示：

```text
TGOSImages entry script is missing or not executable
```

说明选中的 TGOSImages 工作树尚未包含本脚本，或脚本没有执行权限。应检查仓库版本和文件
权限，不要通过删除构建缓存绕过。

### 7.3 AKA 版本不是预期

脚本不会更新已有仓库。检查输出中的 `AKA_RK3588_REF`、`AKA_RK3588_COMMIT`、
`AKA_RK3588_WORKTREE`、`TGOSKITS_COMMIT` 和 `TGOSKITS_WORKTREE`，然后由使用者在对应
仓库中显式 fetch/rebase/checkout。

### 7.4 首次构建下载失败

首次构建可能需要下载 Zephyr、Python requirements 和 SDK。网络失败与源码编译失败应
分别处理；已有完整 `build/` 缓存时会直接复用。

### 7.5 构建成功但板端仍是旧镜像

依次核对：

1. `IMAGES/` 产物哈希；
2. TGOSKits 实际使用的 BIN/DTB 哈希；
3. 最终 FIT 内容；
4. 本次板端上传命令；
5. 板端启动日志的新入口字符串。

不能只凭 TGOSImages 显示 `build succeeded` 推断板端已经更新。

---

## 8. 建议提交范围

TGOSImages 建议形成一个独立构建能力提交：

```text
.gitignore
README_CN.md
scripts/os/zephyr.sh
scripts/apps/README.md
scripts/apps/aka-rk3588-zephyr.sh
scripts/apps/ivshmem-board-artifacts.sh
scripts/apps/ivshmem-linux-module.sh
```

不应提交：

```text
build/
IMAGES/
twister-out*/
机器人控制业务源码
AKA 感知源码
TGOSKits 虚拟机配置
历史 QEMU 四架构 Starry 镜像改动
```

机器人业务应在 AKA 单独提交；AxVisor 双客户机配置和设备直通应在 TGOSKits 单独提交。
三个仓库可以记录兼容 commit，但不应混合代码所有权。
