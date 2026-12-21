<div align="center">

# Myosa App

**在你的手机上交由服务器直接工作的 AI 助手。**

Myosa App（Android）官方 APK 发布页。由 FastAPI 后端驱动，具备智能体循环、文件控制、终端与设备通道。

[![Rilis terbaru](https://img.shields.io/github/v/release/reinhald90/Myosa-Rilis?label=版本&style=flat-square)](https://github.com/reinhald90/Myosa-Rilis/releases/latest)
[![Unduhan](https://img.shields.io/github/downloads/reinhald90/Myosa-Rilis/total?label=下载量&style=flat-square)](https://github.com/reinhald90/Myosa-Rilis/releases)
[![Platform](https://img.shields.io/badge/Android%205.0%2B-3DDC84?style=flat-square&logo=android&logoColor=white)](#requirements)
[![Lisensi](https://img.shields.io/badge/MIT-7C6CF0?style=flat-square)](#license)

[**⬇ 下载最新 APK**](https://github.com/reinhald90/Myosa-Rilis/releases/latest) · [All releases](https://github.com/reinhald90/Myosa-Rilis/releases) · [Issues](https://github.com/reinhald90/Myosa-Rilis/issues)

**Bahasa / Languages:** [Indonesia](README.md) · [English](README_ENGLISH.md) · [Español](README_ES.md) · [日本語](README_JA.md) · [中文](README_ZH.md)

</div>

---

## 应用截图

<div align="center">

  <img src="screenshots/01-chat.png" width="190" alt="Chat">
  <img src="screenshots/02-agent.png" width="190" alt="Agent">
  <img src="screenshots/03-files.png" width="190" alt="Files">
  <img src="screenshots/04-terminal.png" width="190" alt="Terminal">

  <img src="screenshots/05-vps.png" width="190" alt="VPS">
  <img src="screenshots/06-settings.png" width="190" alt="Settings">
  <img src="screenshots/07-about.png" width="190" alt="About">
  <img src="screenshots/08-phone.png" width="190" alt="Phone">

<sub>截取自 1.5.1 构建（图标导航栏），连接真实服务器。</sub>

</div>

---

## 简介

Myosa App 是 **Myosa Agent** 的 Android 客户端——它不只是回答问题，而是真正执行：读写文件、运行服务器命令、监控服务，甚至控制 Android 设备。

所有会改变系统的操作都会以权限请求的形式呈现，绝不会静默执行。

## 功能

| 能力 | 说明 |
|---|---|
| **流式对话** | 通过 WebSocket 实时输出，代码块带复制按钮 |
| **服务器控制** | 读写文件、终端、服务监控、日志、系统状态 |
| **设备控制** | 电池、存储、网络、传感器、相机、定位、短信、语音合成 |
| **对话历史** | 持久保存在服务器，可搜索并重新打开 |
| **多模态** | 附加图片，直接内联发送给模型 |
| **工作模式** | dev、eng、ops、cyber、data、research |
| **权限等级** | L0 只读 到 L3 完全控制 |
| **导航栏** | Chat、Agent、Files、Terminal、Phone 一键直达 |

## 下载与安装

1. 打开 [Releases](https://github.com/reinhald90/Myosa-Rilis/releases/latest) 页面。
2. 下载最新的 `myosa-agent-<版本>.apk`。
3. 在设备上打开该文件，如提示请允许 **“安装未知来源应用”**。
4. 启动应用，在 Server 标签填入 **后端 URL** 与 **令牌**。

> 所有 APK 使用同一发布密钥签名，因此可直接覆盖升级而不会清除数据。

## 版本历史

| 版本 | 构建 | 亮点 | 文件 |
|---|---|---|---|
| **1.8.1** | 13 | Claude 风格命令卡片（`⏺ Tool(args)` + `⎿`） | `myosa-agent-1.8.1.apk` |
| **1.5.1** | 9 | 图标导航栏，修复行内代码渲染 | `myosa-agent-1.5.1.apk` |
| 1.4.0 | 8 | UI/UX 打磨：设计令牌、新组件、全新头部与输入框 | `myosa-agent-1.4.0.apk` |
| 1.0.0 | 1 | 图片内联发送给模型 | `myosa-agent-multimodal.apk` |
| 1.0.0 | 1 | 初始版本：流式对话、服务器与设备控制 | `myosa-agent-v1.3.apk` |

每次发布都附带更新说明、文件大小与 `sha256` 校验值。

## 校验下载

```bash
sha256sum myosa-agent-1.5.1.apk
# 876d4557572b07386cf2fa2c7b0cce29765b0c8f6118dc32a28c313340abcf44
```

```powershell
Get-FileHash myosa-agent-1.5.1.apk -Algorithm SHA256
```

## 系统要求 <a id="requirements"></a>

- **Android 5.0（API 21）** 或更高版本
- 运行 **Myosa Backend**（FastAPI）且设备可访问的服务器
  （HTTPS、SSH 隧道或 WireGuard）
- 在应用中填写的 AI 服务商 API 密钥（兼容 OpenAI）

## 架构

```
Android App (Flutter)
   ├── WS  /ws/chat    → chat + agent loop (streaming)
   ├── WS  /ws/phone   → device channel (native + Termux:API)
   └── REST /api/*     → files, settings, history, doctor, team
            ↓
FastAPI Backend 2.0.0 (uvloop + httptools + orjson + gzip)
            ↓
Myosa Agent engine → AI provider (OpenAI-compatible)
```

## 安全

- 所有改变系统的操作都需要在应用中明确批准。
- 权限无法绕过的硬性规则：删除 root/home、格式化磁盘、关闭服务器、
  关闭 SSH/防火墙、删除账户、删除日志。
- 所有接口与 WebSocket 通道都要求认证令牌。
- API 密钥与令牌保存在服务器，绝不打包进 APK。

## 支持

- **问题与建议:** [Issues](https://github.com/reinhald90/Myosa-Rilis/issues)
- **发布说明:** [Releases](https://github.com/reinhald90/Myosa-Rilis/releases)

## 许可证 <a id="license"></a>

以 **MIT 许可证** 发布。保留署名即可自由使用、修改与再分发。

---

<div align="center">

**开发与维护： [Azure Tech](https://github.com/reinhald90) · [@reinhald90](https://github.com/reinhald90)**

<sub>Myosa App —— 真正动手做事，而不只是回答。</sub>

</div>
