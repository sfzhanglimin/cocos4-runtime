# cocos4-runtime

在 Linux 上无界面使用 COCOS 4 CLI 打包项目（web-mobile / web-desktop）的 **CLI 内核**运行时镜像。
镜像 **不包含引擎**；引擎以独立的 Engine SDK 形式，在运行时挂载/指定。

| 组件 | 版本 |
| --- | --- |
| [cocos/cocos-cli](https://github.com/cocos/cocos-cli) | `0.2.0-beta.4`，main commit `1ad5d116ac3fea7857b9ba9f9f36d562ac3f962a` |
| Node.js | `22.17.0`（基于 `node:22.17.0-bookworm-slim`） |
| 引擎（Engine SDK） | **不在镜像内**，运行时挂载；版本需满足镜像内 `/opt/cocos-cli/engine-compatibility.json` |
| 其他 | git、Xvfb + xauth、Mesa 软件 GL（着色器编译器需要 X display） |

镜像：`ghcr.io/sfzhanglimin/cocos4-runtime`

| 标签 | 含义 |
| --- | --- |
| `cli-0.2.0-beta.4-1ad5d11` | 固定版本（CLI 版本 + 短 commit），**CI 里请用这个** |
| `latest` | main 分支最新构建 |
| `sha-<7位>` | 本仓库某次提交的构建 |

> 这不是 Cocos Creator 3.8.x。Creator 3.x 没有 Linux 版，这里用的是 COCOS 4 引擎和它的命令行工具。
> 引擎与 Creator 3.8.8 同源（4.0 是 3.8.8 之后的分支），实测 3.8.5 工程可以直接加载、构建和出包。

## 引擎怎么准备、怎么挂

本仓库只负责 CLI 内核；引擎需要另行提供一份**已准备好的 Engine SDK**（带编译产物，不是裸源码）：
至少包含 `cc.config.json`、`bin/.cache/dev-cli/editor/loader.js`、`bin/.cache/dev-cli/web/loader.js`、
`bin/.editor/*`、`bin/.declarations/*` 等文件。可以用 cocos-cli 的 `npm run pack:engine-sdk` 打包，
或者使用已有的、已编译好的引擎目录（例如上一版自建镜像里的引擎目录）。版本兼容范围以
`/opt/cocos-cli/engine-compatibility.json` 为准；不要为了“更新引擎”而随手塞一个更高版本的目录，
超出范围时 CLI 会直接报错，需要升级 CLI 内核。

三种指定方式，优先级从高到低：

1. 命令行 `--engine-path <dir>`；本镜像的 `cocos4` 包装脚本会把环境变量 `COCOS_ENGINE_PATH`
   转成同样的 `--engine-path`（命令行里已经写了 `--engine-path` 时不再追加）；
2. 项目的 `settings/cocos.config.json` 里的 `engineSdk.path`；
3. CLI 根目录 `config.local.json` 的 `enginePath`；都没有时回落到 `/opt/cocos-cli/packages/engine`。

所以挂载可以直接挂到 CLI 的默认路径，也可以用 `COCOS_ENGINE_PATH` 指定任意容器内路径：

```bash
# 方式一：挂到独立目录，用环境变量指定
docker run --rm \
  -v /path/to/engine-sdk:/opt/engines/4.0.0-beta.4 \
  -e COCOS_ENGINE_PATH=/opt/engines/4.0.0-beta.4 \
  -v "$PWD":/workspace -w /workspace \
  ghcr.io/sfzhanglimin/cocos4-runtime:cli-0.2.0-beta.4-1ad5d11 \
  cocos4 --no-interactive build -j /workspace -p web-mobile -c /workspace/build-config.json

# 方式二：挂到 CLI 默认引擎路径，不需要额外参数
docker run --rm \
  -v /path/to/engine-sdk:/opt/cocos-cli/packages/engine \
  -v "$PWD":/workspace -w /workspace \
  ghcr.io/sfzhanglimin/cocos4-runtime:cli-0.2.0-beta.4-1ad5d11 \
  cocos4 --no-interactive build -j /workspace -p web-mobile
```

以非 root 身份运行、避免产物属于 root 时，注意引擎目录也要对目标 UID 可读（需要写缓存时还要可写）：

```bash
docker run --rm -u "$(id -u):$(id -g)" -e HOME=/tmp \
  -v /path/to/engine-sdk:/opt/engines/4.0.0-beta.4 \
  -e COCOS_ENGINE_PATH=/opt/engines/4.0.0-beta.4 \
  -v "$PWD":/workspace -w /workspace \
  ghcr.io/sfzhanglimin/cocos4-runtime:cli-0.2.0-beta.4-1ad5d11 \
  cocos4 --help
```

`COCOS_ENGINE_PATH` 等价于在命令行写 `--engine-path`，并不是额外的自动下载机制；
环境里不配置下载源时，镜像不会在容器里获取引擎。

## 用法

`cocos4` 命令就是 `node /opt/cocos-cli/dist/cli.js`，没有 `DISPLAY` 时会自动用 `xvfb-run`
起一个虚拟显示（也提供 `cocos` 这个别名）。

- CLI 目录：`/opt/cocos-cli`（环境变量 `COCOS_CLI_DIR`）
- 版本信息：`/opt/cocos-cli/VERSIONS`、CLI SDK 清单 `/opt/cocos-cli/cli-sdk.json`、镜像 label
  `io.cocos.cli.*`、环境变量 `COCOS_CLI_SHA` / `COCOS_CLI_VERSION`
- `COCOS4_XVFB=0` 关闭自动 Xvfb；`COCOS4_XVFB_SCREEN` 修改屏幕参数（默认 `1280x1024x24`）
- `COCOS_ENGINE_PATH` 指定运行时 Engine SDK 路径（见上）
- 入口是 `tini`（`xvfb-run` 自己当 PID 1 时会卡死不退出）；GitHub `container:` job 会覆盖入口，不受影响

常用命令：

```bash
cocos4 --no-interactive build -j /workspace -p web-mobile
cocos4 start-mcp-server -j /workspace -p 9527
cocos4 doctor -j /workspace
cocos4 --help
```

> 注意：`preview` 和 `simulator` 已从较新的 CLI 移除（迁到 PinK 的私有包里）。
> 需要预览时，用 `cocos4 build -p web-mobile` 出包后自行静态托管 `build/web-mobile` 即可。

### 用 MCP 服务（可选）

`cocos4 start-mcp-server -j /project -p 9527` 会起一个 Streamable HTTP MCP 服务。

```bash
docker run --rm --network host \
  -e COCOS4_BIND=172.x.0.1 \
  -e COCOS_ENGINE_PATH=/opt/engines/4.0.0-beta.4 \
  -v /path/to/engine-sdk:/opt/engines/4.0.0-beta.4 \
  -v "$PWD":/project \
  ghcr.io/sfzhanglimin/cocos4-runtime:cli-0.2.0-beta.4-1ad5d11 \
  cocos4 start-mcp-server -j /project -p 9527
```

### 自定义端口与监听地址

| 想改什么 | 怎么改 |
| --- | --- |
| **端口** | 就是 `-p` / `--port` 参数（默认 9527），换一个即可 |
| **监听地址** | 环境变量 `COCOS4_BIND`（镜像入口脚本会在启动前改写编译产物里的默认值 `127.0.0.1`） |
| **Node 堆上限** | 环境变量 `NODE_OPTIONS`，镜像默认 `--max-old-space-size=8192` |
| **默认引擎位置** | 环境变量 `COCOS_ENGINE_PATH`，或挂载到 `/opt/cocos-cli/packages/engine` |

关于 `COCOS4_BIND`：

- CLI **没有 `--host` 参数**，HTTP 服务硬编码默认 `127.0.0.1`，并且会校验 `Host` 头（`src/server/utils/request-guard.ts`，防 DNS rebinding）。只接受 loopback、启动时配置的 host、以及**本机网卡上的地址**。
- 所以 `COCOS4_BIND` 要填**这个容器自己拥有的地址**：
  - `127.0.0.1`：只允许本机（配 SSH 隧道使用）
  - `172.x.0.1`：只允许某个 docker 网络里的其他容器（配合 `network_mode: host`）
  - `192.168.x.x`：局域网可访问（MCP 无鉴权，别随便绑 `0.0.0.0`）
- 用 bridge 网络 + `-p` 端口映射时，客户端发来的 `Host` 是宿主机 IP，不在容器网卡列表里，会被 403 拒绝；**推荐 `network_mode: host` + `COCOS4_BIND`**，见 [docker-compose.example.yml](docker-compose.example.yml)。
- **着色器编译器需要 X display**：`cocos4` 包装脚本会自动用 `xvfb-run` 起虚拟显示；也可以自己起 `Xvfb :99` 并 `export DISPLAY=:99`。

### GitHub Actions（`container:`）

镜像不含引擎，运行前需要先把兼容的 Engine SDK 放到容器内的可读路径。下面假设你们的构建/缓存步骤
已经把 SDK 放到工作区 `.cocos/engine`（来源由你们自己的引擎构建流程提供）：

```yaml
jobs:
  build:
    runs-on: ubuntu-latest
    container: ghcr.io/sfzhanglimin/cocos4-runtime:cli-0.2.0-beta.4-1ad5d11
    steps:
      - uses: actions/checkout@v7
      - name: Check Engine SDK
        run: |
          set -euo pipefail
          test -f "$GITHUB_WORKSPACE/.cocos/engine/cc.config.json"
      - name: Build web-mobile
        run: |
          set -euo pipefail
          cocos4 --engine-path "$GITHUB_WORKSPACE/.cocos/engine" \
            --no-interactive build -j "$GITHUB_WORKSPACE" -p web-mobile \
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

## 镜像里做了什么

见 [Dockerfile](Dockerfile)：

1. 按固定 commit 拉取 cocos-cli，`COCOS_SKIP_POSTINSTALL_PREPARE=true npm ci`；
2. 为**构建 CLI**，按 CLI 自己的 `repo.json` 拉取并编译引擎（`fetch:engine`、`install:engine`、`setup:dev --minimal-tools`）。这一步只是构建依赖，**引擎不会进入运行时镜像**；
3. 用 `npm run pack:cli-sdk` 打出独立的 CLI 运行时快照（含 CLI 的 dist、运行依赖、engine-compiler、CLI 类型等，不含 `packages/engine`）；
4. 运行阶段只拷贝 CLI SDK，加上 git、Xvfb、Mesa、`cocos4` 包装脚本和
   `texture-tools/`（Linux x64 纹理压缩工具，落到 `/opt/cocos-cli/static/tools/texture-compress`）；
   镜像里没有引擎。

CLI 是**原版**，没有打补丁。CLI SDK 目录对所有用户可写，项目如果需要改 CLI 行为，可在自己的 CI 里打补丁。

镜像额外内置的纹理压缩工具（cwebp、EtcTool/ETC2 RGBA、oxipng、jpegtran）可供项目的自定义纹理压缩配置通过
绝对路径引用，例如 `/opt/cocos-cli/static/tools/texture-compress/linux-x64/cwebp`；
工具版本、打包脚本和许可证说明见 `texture-tools/README.md`。

只支持 `linux/amd64`。原生平台（Android / iOS / Windows 等）打包不在本镜像的支持范围内。

## 升级

**升级 CLI 内核**：修改 Dockerfile 顶部的 `COCOS_CLI_SHA` / `COCOS_CLI_VERSION`，推到 main，
[Publish image](.github/workflows/publish.yml) 会构建并推送新的固定版本标签（`cli-<CLI 版本>-<短 SHA>`）和 `latest`。
构建阶段会自动取得该 CLI 的 `repo.json` 所指定引擎来编译 CLI，但不会把它放进镜像。

**升级引擎**：不需要改 Dockerfile，也不需要重建镜像。把兼容的新 Engine SDK 放到宿主挂载目录，
重启/重建挂载了它的容器即可（项目也可以通过 `engineSdk.path` 切到新目录）。
如果新引擎超出 CLI 的兼容范围，则需要升级 CLI 内核。

---

## English

Runtime image for the headless **COCOS 4 CLI** (`cocos/cocos-cli` 0.2.0-beta.4 @ `1ad5d11`) on Linux:
Node 22.17.0, git, Xvfb and Mesa. **The engine is not bundled.** Mount a prepared, version-compatible
Engine SDK into the container and select it with `--engine-path` or `COCOS_ENGINE_PATH`
(the wrapper turns the env var into `--engine-path` unless the command line already specifies one).
Alternatively mount it at `/opt/cocos-cli/packages/engine`, the CLI default.

```yaml
container: ghcr.io/sfzhanglimin/cocos4-runtime:cli-0.2.0-beta.4-1ad5d11
steps:
  - uses: actions/checkout@v7
  - run: cocos4 --engine-path "$GITHUB_WORKSPACE/.cocos/engine" --no-interactive build -j "$GITHUB_WORKSPACE" -p web-mobile
```

The engine must be a prepared SDK (compiled outputs such as `bin/.cache/dev-cli/*` and
`bin/.declarations/*`), for example produced by `npm run pack:engine-sdk` in the cocos-cli repository.
Check `/opt/cocos-cli/engine-compatibility.json` for the accepted version range. The builder fetches
and compiles the engine pinned by the CLI's `repo.json` only to build the CLI; that engine is a
build-time dependency and is **not copied into the runtime image**.

`cocos4` runs `node /opt/cocos-cli/dist/cli.js` and starts a throwaway Xvfb display when `DISPLAY`
is unset. `COCOS4_XVFB=0` disables it. `COCOS4_BIND` selects the HTTP bind address (used by MCP);
use an address owned by the container (host network is recommended). `COCOS_ENGINE_PATH` selects
the Engine SDK path unless `--engine-path` is already on the command line. Container jobs run as
root with `HOME=/github/home`; `safe.directory '*'` is preset system-wide. The entrypoint is `tini`
because `xvfb-run` never exits when it is PID 1. The CLI is unpatched upstream; `/opt/cocos-cli`
is world-writable so projects can patch it in CI. `preview` / `simulator` were removed from the
CLI; build web-mobile and serve it statically instead. Native-platform builds are out of scope.
linux/amd64 only.

The runtime image also bundles Linux x64 texture compression tools under
`/opt/cocos-cli/static/tools/texture-compress` (cwebp, EtcTool for ETC2 RGBA, oxipng, jpegtran)
for projects that reference them from custom texture compression configs. See
`texture-tools/README.md` for versions and licenses.

Version info lives in `/opt/cocos-cli/VERSIONS` and `/opt/cocos-cli/cli-sdk.json`; image labels
`io.cocos.cli.*` carry the CLI commit and version.

License: the files in this repository (Dockerfile, scripts, workflow) are MIT. The bundled
`texture-tools/` binaries retain their upstream licenses (see `texture-tools/licenses/` and
`texture-tools/README.md`). The image contains cocos-cli and its dependencies under their own
licenses; any mounted Engine SDK is covered by its own license.
