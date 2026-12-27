# texture-tools

Linux x64 纹理压缩工具，镜像构建时复制到
`/opt/cocos-cli/static/tools/texture-compress`。

| 文件 | 版本 | 来源 |
| --- | --- | --- |
| `linux-x64/cwebp` | 1.6.0 | `webp-converter@3.0.1` / Google WebP |
| `linux-x64/oxipng` | 8.0.0 | `oxipng-bin@1.0.0` / oxipng |
| `linux-x64/jpegtran` | libjpeg-turbo 1.4.0 | `jpegtran-bin@7.0.0` |
| `linux-x64/EtcTool` | etc2comp v1.0.0 | `@gpu-tex-enc/etc@1.0.3` |
| `etc2-rgba.mjs` | 本仓库脚本 | 只接受 PNG 输入，EtcTool 输出 KTX 后重封装为 PKM |
| `test_etc2_pkm.mjs` | 本仓库测试 | wrapper 单元测试，镜像冒烟测试会执行 |

项目在 `settings/cocos.config.json` 的 `builder.textureCompressConfig.customConfigs`
中通过绝对路径引用，例如：

```json
{
  "id": "webp_linux",
  "name": "WebP (cwebp Linux)",
  "path": "/opt/cocos-cli/static/tools/texture-compress/linux-x64/cwebp",
  "command": "${src} -o ${dest} -q ${quality} -quiet -exact",
  "format": "webp",
  "overwrite": true
}
```

ETC2 只处理透明 PNG，使用 `-format RGBA8`，不提供 `etc2_rgb`。不透明 JPG 保持 JPG，
不会转换成 PNG 再进 ETC2。

上游项目：

- WebP: https://developers.google.com/speed/webp
- oxipng: https://github.com/shssoichiro/oxipng
- libjpeg-turbo: https://github.com/libjpeg-turbo/libjpeg-turbo
- etc2comp: https://github.com/google/etc2comp

二进制保留各自上游许可证；`licenses/` 下附带 npm 包提供的许可证文本。
