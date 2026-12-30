# 发布 MicDeck

## 本地核对

使用原生 Apple Silicon macOS、Xcode Command Line Tools、Rust 1.96.0 和干净的 Git 检出。核对 Cargo.toml 版本、README 校验示例、变更说明及第三方许可。新分发文件须逐项审核并同步更新 `scripts/release.sh` 中的清单。

```sh
bash scripts/release.sh v1.0.0
cd dist/release
shasum -a 256 -c SHA256SUMS
hdiutil verify MicDeck-v1.0.0-arm64.dmg
```

脚本从当前提交打包 `MicDeck-v1.0.0-source.tar.gz`，解压后在同一份源码上运行锁定测试并构建应用。输出目录已存在时请先移走旧产物。源码归档自身可按 README 独立构建；生成带提交标识的发布归档需要 Git 检出。

## GitHub 草稿

1. 为 `v*` 建立启用状态的标签规则集，限制创建、更新和删除，仅授予指定发布者创建权限。保护 `main`，审查工作流和构建脚本，确认 CI 通过。禁止对未经审查的提交打标签。
2. 由发布者在审核后的 `main` 提交上创建形如 `v1.0.0` 的标签。只推送这一条标签。版本必须与 Cargo.toml 相符。普通分支、PR、未保护标签及强制改标签不能产生草稿。
3. 在 Actions 查看 Draft release。构建任务只读源码，使用 macOS 15 arm64；草稿任务只下载本次构建的工件，核对内容和校验值后创建草稿。已有同标签的草稿或正式版本时任务停止，上传失败时人工检查残留草稿。
4. 在 GitHub 草稿中下载 DMG、带版本号的源码包和 SHA256SUMS，执行上方校验。使用源码附件核对 `gzip -dc MicDeck-v1.0.0-source.tar.gz > source.tar` 后的 `git get-tar-commit-id < source.tar` 与标签提交。GitHub 自动生成的压缩包可能使用不同的封装和散列值。
5. 在 Mac 上只读挂载镜像，确认卷根只有 MicDeck.app 和指向 /Applications 的链接。运行 `codesign --verify --deep --strict /Volumes/MicDeck/MicDeck.app` 和 `lipo -archs /Volumes/MicDeck/MicDeck.app/Contents/MacOS/MicDeck`，应通过且仅有 arm64。推出镜像。云端只做镜像校验，实际挂载由维护者完成。
6. 补齐发布说明、兼容边界和签名状态，人工确认后再发布。工作流始终停在草稿。ad hoc 签名不具备 Developer ID 身份验证或 Apple 公证。
