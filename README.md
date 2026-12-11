# cocos4-runtime

在 Linux 上无界面打包 COCOS 4 项目（web-mobile / web-desktop）的标准运行时镜像。
镜像里已经装好并编译完成：

| 组件 | 版本 |
| --- | --- |
| [cocos/cocos-cli](https://github.com/cocos/cocos-cli) | `0.2.0-beta.4`，commit `4755c867fe290ff0d95a627811981f56b8abcde9` |
| 引擎 [cocos/cocos4](https://github.com/cocos/cocos4) | tag `4.0.0-beta.4`，commit `0db2d2e9c2f9cb92efa5a24a429323b7b7c2c4c5`（已预编译） |
| Node.js | `22.17.0`（基于 `node:22.17.0-bookworm-slim`） |
| 其他 | git、Xvfb + xauth、Mesa 软件 GL（着色器编译器需要 X display） |

镜像：`ghcr.io/sfzhanglimin/cocos4-runtime`

| 标签 | 含义 |
| --- | --- |
| `4.0.0-beta.4-cli.4755c86` | 固定版本（引擎 tag + CLI 短 commit），**CI 里请用这个** |
| `latest` | main 分支最新构建 |
| `sha-<7位>` | 本仓库某次提交的构建 |

> 这不是 Cocos Creator 3.8.x。Creator 3.x 没有 Linux 版，这里用的是 COCOS 4 引擎和它的命令行工具。
> 引擎与 Creator 3.8.8 同源（4.0 是 3.8.8 之后的分支），实测 3.8.5 工程可以直接加载、构建和出包。

## 用法

`cocos4` 命令就是 `node /opt/cocos-cli/dist/cli.js`，没有 `DISPLAY` 时会自动用 `xvfb-run` 起一个虚拟显示（也提供 `cocos` 这个别名）。

- CLI 目录：`/opt/cocos-cli`（环境变量 `COCOS_CLI_DIR`）
- 版本信息：`/opt/cocos-cli/VERSIONS`、镜像 label `io.cocos.*`、环境变量 `COCOS_CLI_SHA` / `COCOS_ENGINE_TAG` 等
- `COCOS4_XVFB=0` 关闭自动 Xvfb；`COCOS4_XVFB_SCREEN` 修改屏幕参数（默认 `1280x1024x24`）
- 入口是 `tini`（`xvfb-run` 自己当 PID 1 时会卡死不退出）；GitHub `container:` job 会覆盖入口，不受影响

### 可用命令（0.2.0-beta.4）

```
build  create  doctor  help  make  publish  run  start-mcp-server  upload
```

> 注意：`preview` 和 `simulator` 已从 CLI 移除（迁到 PinK 的私有包里）。
> 需要预览时，用 `cocos4 build -p web-mobile` 出包后自行静态托管 `build/web-mobile` 即可。

### GitHub Actions（`container:`）

```yaml
jobs:
  build:
    runs-on: ubuntu-latest
    container: ghcr.io/sfzhanglimin/cocos4-runtime:4.0.0-beta.4-cli.4755c86
    steps:
      - uses: actions/checkout@v7
      - run: npm ci --ignore-scripts
      - name: Build web-mobile
        run: |
          set -euo pipefail
          cocos4 --no-interactive build -j "$GITHUB_WORKSPACE" -p web-mobile \
            -c "$GITHUB_WORKSPACE/path/to/build-config.json" 2>&1 | tee build.log
          # CLI 构建失败时也可能返回 0，所以再检查一下日志
          grep -q 'Build completed successfully' build.log
      - uses: actions/upload-artifact@v7
        with:
          name: web-mobile
          path: build/web-mobile
```

注意事项：

- container job 默认以 **root** 运行，`HOME=/github/home`，工作区 `/__w/<repo>/<repo>` 属于 runner 用户（uid 1001）。镜像里已设置 `git config --system safe.directory '*'`，所以 checkout 之后的 git 命令不会报 “dubious ownership”。
- 不需要 `actions/setup-node`，镜像自带 Node 22.17.0；也不需要 `sudo apt-get install xvfb`。
- 公共镜像不需要登录即可拉取。

### docker run

```bash
docker run --rm -v "$PWD:/workspace" -w /workspace \
  ghcr.io/sfzhanglimin/cocos4-runtime:4.0.0-beta.4-cli.4755c86 \
  cocos4 --no-interactive build -j /workspace -p web-mobile -c /workspace/build-config.json

# 用当前用户身份运行，避免产物属于 root（CLI 目录对所有用户可写）
docker run --rm -u "$(id -u):$(id -g)" -e HOME=/tmp -v "$PWD:/workspace" -w /workspace \
  ghcr.io/sfzhanglimin/cocos4-runtime:4.0.0-beta.4-cli.4755c86 cocos4 --help
```

### 用 MCP 服务（可选）

`cocos4 start-mcp-server -j /project -p 9527` 会起一个 Streamable HTTP MCP 服务（0.2.0-beta.4 实测 105 个工具）。

```bash
docker run --rm --network host \
  -e COCOS4_BIND=172.25.0.1 \
  -v "$PWD":/project \
  ghcr.io/sfzhanglimin/cocos4-runtime:latest \
  cocos4 start-mcp-server -j /project -p 9527
```

### 自定义端口与监听地址

| 想改什么 | 怎么改 |
| --- | --- |
| **端口** | 就是 `-p` / `--port` 参数（默认 9527），换一个即可 |
| **监听地址** | 环境变量 `COCOS4_BIND`（镜像入口脚本会在启动前改写编译产物里的默认值 `127.0.0.1`） |
| **Node 堆上限** | 环境变量 `NODE_OPTIONS`，镜像默认 `--max-old-space-size=8192` |

关于 `COCOS4_BIND`：

- CLI **没有 `--host` 参数**，HTTP 服务硬编码默认 `127.0.0.1`，并且会校验 `Host` 头（`src/server/utils/request-guard.ts`，防 DNS rebinding）。只接受 loopback、启动时配置的 host、以及**本机网卡上的地址**。
- 所以 `COCOS4_BIND` 要填**这个容器自己拥有的地址**：
  - `127.0.0.1`：只允许本机（配 SSH 隧道使用）
  - `172.25.0.1`：只允许某个 docker 网络里的其他容器（配合 `network_mode: host`）
  - `192.168.x.x`：局域网可访问（MCP 无鉴权，别随便绑 `0.0.0.0`）
- 用 bridge 网络 + `-p` 端口映射时，客户端发来的 `Host` 是宿主机 IP，不在容器网卡列表里，会被 403 拒绝；**推荐 `network_mode: host` + `COCOS4_BIND`**，见 [docker-compose.example.yml](docker-compose.example.yml)。
- **着色器编译器需要 X display**：`cocos4` 包装脚本会自动用 `xvfb-run` 起虚拟显示；也可以自己起 `Xvfb :99` 并 `export DISPLAY=:99`。

## 镜像里做了什么

见 [Dockerfile](Dockerfile)：

1. 按固定 commit 拉取 cocos-cli，`COCOS_SKIP_POSTINSTALL_PREPARE=true npm ci`；
2. `npm run fetch:engine` 拉取引擎（`repo.json` 固定的 `cocos4` + `cocos-engine-external`），断言引擎 commit 没变；
3. `npm run install:engine` 安装引擎依赖，`npm run setup:dev -- --minimal-tools` 编译引擎、构建 CLI、下载最小工具集；
4. cocos-engine-external 只保留 Web 需要的 `emscripten/`（wasm 物理/spine 等库）和 cmake 文件（约 2.4 GB → 15 MB），删除 `.git`、tests、e2e、docs；
5. 运行阶段只拷贝 `/opt/cocos-cli`，加上 git、Xvfb、Mesa。

CLI 是**原版**，没有打补丁。项目如果需要改 CLI 行为（例如不强制加入 `debug-renderer` 模块），在自己的 CI 里打补丁即可：CLI 目录对所有用户可写。

只支持 `linux/amd64`。原生平台（Android / iOS / Windows 等）打包不在范围内：原生预编译库已被裁掉。

## 升级 CLI

修改 Dockerfile 顶部的 `COCOS_CLI_SHA` / `COCOS_CLI_VERSION` / `COCOS_ENGINE_SHA` / `COCOS_ENGINE_TAG`，推到 main，[Publish image](.github/workflows/publish.yml) 会构建并推送新的固定版本标签和 `latest`。

引擎版本由 cocos-cli 的 `repo.json` 决定，`COCOS_ENGINE_SHA` / `COCOS_ENGINE_TAG` 只是用来断言，不要单独改。

---

## English

Runtime image for headless Linux builds (web-mobile / web-desktop) with the **COCOS 4 CLI**
(`cocos/cocos-cli` 0.2.0-beta.4 @ `4755c86`, engine `cocos/cocos4` 4.0.0-beta.4, prebuilt),
Node 22.17.0, git, Xvfb and Mesa. Not Cocos Creator 3.x (which has no Linux build).

```yaml
container: ghcr.io/sfzhanglimin/cocos4-runtime:4.0.0-beta.4-cli.4755c86
steps:
  - uses: actions/checkout@v7
  - run: cocos4 --no-interactive build -j "$GITHUB_WORKSPACE" -p web-mobile -c build-config.json
```

`cocos4` wraps `node /opt/cocos-cli/dist/cli.js` and starts Xvfb automatically when `DISPLAY` is unset.
Container jobs run as root with `HOME=/github/home`; `safe.directory '*'` is preset system-wide.
The entrypoint is `tini` because `xvfb-run` never exits when it is PID 1.
The CLI is unpatched upstream; `/opt/cocos-cli` is world-writable so projects can patch it in CI.
Native-platform builds are out of scope (native prebuilt libs are pruned). linux/amd64 only.
`preview` / `simulator` were removed from the CLI in 0.2.0-beta.4; build web-mobile and serve it statically instead.

License: the files in this repository (Dockerfile, scripts, workflow) are MIT. The image contains
cocos-cli, the cocos4 engine and their dependencies under their own licenses.
