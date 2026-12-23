# Cabin AUR 打包仓库

为 [OliverWalker1122/Cabin](https://github.com/OliverWalker1122/Cabin) 提供两个 AUR 安装选项，并通过 GitHub Actions 每周自动检测上游 Release、更新包文件并同步到 AUR：

| 包名 | 说明 | 安装方式 |
| --- | --- | --- |
| `cabin-browser-bin` | 使用上游发布的 Linux `.deb` 预编译包，解包到 `/opt/cabin-browser`，无需本地编译（推荐） | `yay -S cabin-browser-bin` |
| `cabin-browser` | 从上游 Release 源码构建，使用 Arch 仓库的系统 Electron 运行，安装到 `/usr/lib/cabin-browser` | `yay -S cabin-browser` |

两个包互斥（`cabin-browser-bin` 提供并冲突 `cabin-browser`），安装后启动命令均为 **`cabin-browser`**。

> 之所以命名为 `cabin-browser*` 而不是 `cabin`，是因为 AUR 中已有同名的 C++ 构建工具 `cabin`。本仓库同时避免使用 `/usr/bin/cabin`、`/usr/share/applications/cabin.desktop` 等路径，以免产生文件冲突。

## 目录结构

```text
cabin-browser/          # 源码包 PKGBUILD 与 .SRCINFO
cabin-browser-bin/      # 二进制包 PKGBUILD 与 .SRCINFO
scripts/
  update-pkgbuilds.sh   # 检测上游新版本，更新 PKGBUILD 校验和与 .SRCINFO
  generate-srcinfo.sh   # 从 PKGBUILD 生成 .SRCINFO（不依赖 makepkg）
  publish-aur.sh        # 将包目录镜像推送到 AUR
  install-local.sh      # 本地 makepkg -si 手动安装
.github/workflows/update-aur.yml
```

## 自动同步到 AUR

工作流 `.github/workflows/update-aur.yml` 会在以下时机运行：

- **每周一 02:00 UTC（北京时间 10:00）** 自动检测上游最新 Release；
- 手动在 Actions 页面点击 **Run workflow**，可填写指定版本（如 `0.19.3`）或勾选 `force` 强制刷新校验和并重新同步；
- 推送到 `main` 且修改了包目录、脚本或工作流时。

每次运行会：

1. 调用 GitHub API 获取上游最新 Release（或指定版本），确认存在 `cabin_<version>_amd64.deb`；
2. 计算源码归档 SHA-256，并读取 `.deb` 的 SHA-256（优先使用 Release API 的 `digest`，缺失时下载计算）；
3. 从上游 `package.json` 检测 Electron 主版本号，更新 `cabin-browser` 的 `_electron_major` 依赖与启动脚本；
4. 更新两个 `PKGBUILD` 的 `pkgver`、`pkgrel`、校验和并重新生成 `.SRCINFO`；
5. 将更新提交回本仓库（使用 `GITHUB_TOKEN`，不会循环触发工作流）；
6. 克隆 `https://aur.archlinux.org/<包名>.git`，镜像包目录内容，有差异时提交并推送到 `aur@aur.archlinux.org`。

### 首次配置（必须）

1. 生成用于 AUR 的 SSH 密钥：

   ```bash
   ssh-keygen -t ed25519 -f ~/.ssh/aur -C "your@email"
   ```

2. 将公钥 `~/.ssh/aur.pub` 添加到 AUR 账号的 **SSH Public Key**：
   <https://aur.archlinux.org/account>

3. 在本 GitHub 仓库的 **Settings → Secrets and variables → Actions** 添加 Repository secret：

   - `AUR_SSH_PRIVATE_KEY`：私钥 `~/.ssh/aur` 的完整内容

4. 手动运行一次工作流：**Actions → Sync AUR packages → Run workflow**。  
   如果 AUR 上还没有对应包，首次推送会在空仓库上创建 `cabin-browser` 和 `cabin-browser-bin`（需要 AUR 账号已配置 SSH 公钥）。

> 工作流从 Repository variables 读取 AUR 提交作者：`AUR_GIT_NAME` / `AUR_GIT_EMAIL`（默认 `Papa Gaye <papagaye744@gmail.com>`；本仓库已预先设置）。

> 若仓库启用了 `main` 分支保护，请允许 GitHub Actions 推送提交，或删除工作流中的 “Commit updated package files” 步骤。

## 手动安装

### 从 AUR 安装（发布后）

```bash
yay -S cabin-browser-bin   # 或 paru -S cabin-browser-bin
yay -S cabin-browser       # 源码构建版本
```

### 从本仓库手动构建安装

```bash
git clone https://github.com/papagaye744/cabin-browser-aur.git
cd cabin-browser-aur

# 二进制包（推荐）
./scripts/install-local.sh cabin-browser-bin

# 源码包（需要联网执行 npm ci，并依赖系统 electronNN）
./scripts/install-local.sh cabin-browser
```

也可以直接进入包目录执行：

```bash
cd cabin-browser-bin && makepkg -si
```

## 手动使用脚本

升级到上游最新版本并生成 `.SRCINFO`（不推送 AUR）：

```bash
./scripts/update-pkgbuilds.sh

# 指定版本 / 强制刷新校验和
./scripts/update-pkgbuilds.sh 0.19.3 --force
```

推送包到 AUR（需本机已配置好 `aur@aur.archlinux.org` 的 SSH 访问）：

```bash
./scripts/publish-aur.sh --dry-run   # 预览变更
./scripts/publish-aur.sh             # 推送 cabin-browser 与 cabin-browser-bin
```

## 说明

- `cabin-browser-bin` 使用上游 `.deb` 中的预编译 Electron，安装后应用位于 `/opt/cabin-browser`，可执行文件通过 `/usr/bin/cabin-browser` 链接。
- `cabin-browser` 在构建时执行 `npm ci`（跳过 Electron 二进制下载）与 `npm run build`，运行时依赖系统 `electron<主版本>`（当前为 `electron44`）。工作流会根据上游 `package.json` 自动更新主版本号；若 Arch 仓库尚未提供该主版本，`makepkg` 会提示缺少依赖，等待 Arch 打包后再构建即可。
- 两个包都不内置 `sing-box` 与 `fingerprint-chromium`，按上游设计在应用内 **Settings → Components** 中下载并做 SHA-256 校验。
- 上游许可证为 `AGPL-3.0-only`（另有商业许可）；本仓库仅包含打包脚本。
