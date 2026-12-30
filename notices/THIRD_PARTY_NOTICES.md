# MicDeck 第三方组件与许可

MicDeck 整体采用 GPL-3.0-or-later（见根目录 LICENSE）。以下是当前分发源码与应用实际使用或技术参考的第三方项目。

## Lavdeck

- https://github.com/piedol/lavdeck/tree/b7b22ff3a311cca5388a509eb937d67868011aab
- Copyright 2026 piedol；GPL-3.0-or-later。USB、状态、控制器、DUML 与命令及相关测试改编自该项目，修改标记见对应 Rust 文件。GPL 许可全文见根目录 LICENSE。

## Mic Series Mobile Receiver Control

- https://github.com/GM350234/mic-series-mobile-receiver-control/tree/1c59b5772188c3667ed4bc05664b2b96ce018575
- Copyright (c) 2026 DJI Mic PC Control contributors；MIT License。控制台产品 HTML、布局样式及交互逻辑改编自该项目。完整 MIT 许可见本目录 `LICENSE`。
- MicDeck 保留该项目的 MIT 产品层布局与交互。基础控件样式与应用图标由 MicDeck 独立实现。

## DJIMicTray 与 dji-mic-mo

- https://github.com/qqqqqf-q/DJIMicTray/tree/474f3f59c6543c9c427dcab4ccc02d6508e27c16
- 参考 USB 参数协议和原生菜单栏呈现；上游 dji-mic-mo 的 BSD-2-Clause 许可及 Copyright (c) 2026 usokawa_ 见 `LICENSE-dji-mic-mo.md`。

## 字体

- Saira，Copyright 2020 The Saira Project Authors，https://github.com/Omnibus-Type/Saira；SIL Open Font License 1.1，完整许可见 `Saira-OFL.txt`。

## Rust 依赖

目标平台锁定依赖及其许可与署名见 `RUST-DEPENDENCIES.md` 和 `LICENSE-objc2.md`。

## 商标与声明

DJI、DJI Mic 等名称仅用于识别兼容设备。MicDeck 是非官方独立兼容工具，与 DJI 无关联或背书。应用图标使用基础几何声波，不采用 DJI 官方图标。
