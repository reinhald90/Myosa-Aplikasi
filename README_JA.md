<div align="center">

# Myosa App

**スマートフォンから、サーバー上で直接働く AI アシスタント。**

Myosa App（Android）公式 APK 配布ページ。FastAPI バックエンド、エージェントループ、ファイル操作、ターミナル、デバイス連携を備えています。

[![Rilis terbaru](https://img.shields.io/github/v/release/reinhald90/Myosa-Rilis?label=版&style=flat-square)](https://github.com/reinhald90/Myosa-Rilis/releases/latest)
[![Unduhan](https://img.shields.io/github/downloads/reinhald90/Myosa-Rilis/total?label=DL数&style=flat-square)](https://github.com/reinhald90/Myosa-Rilis/releases)
[![Platform](https://img.shields.io/badge/Android%205.0%2B-3DDC84?style=flat-square&logo=android&logoColor=white)](#requirements)
[![Lisensi](https://img.shields.io/badge/MIT-7C6CF0?style=flat-square)](#license)

[**⬇ 最新 APK をダウンロード**](https://github.com/reinhald90/Myosa-Rilis/releases/latest) · [All releases](https://github.com/reinhald90/Myosa-Rilis/releases) · [Issues](https://github.com/reinhald90/Myosa-Rilis/issues)

**Bahasa / Languages:** [Indonesia](README.md) · [English](README_ENGLISH.md) · [Español](README_ES.md) · [日本語](README_JA.md) · [中文](README_ZH.md)

</div>

---

## スクリーンショット

<div align="center">

  <img src="screenshots/01-chat.png" width="190" alt="Chat">
  <img src="screenshots/02-agent.png" width="190" alt="Agent">
  <img src="screenshots/03-files.png" width="190" alt="Files">
  <img src="screenshots/04-terminal.png" width="190" alt="Terminal">

  <img src="screenshots/05-vps.png" width="190" alt="VPS">
  <img src="screenshots/06-settings.png" width="190" alt="Settings">
  <img src="screenshots/07-about.png" width="190" alt="About">
  <img src="screenshots/08-phone.png" width="190" alt="Phone">

<sub>ビルド 1.5.1（ナビゲーションレール）を実際のサーバーで撮影しました。</sub>

</div>

---

## 概要

Myosa App は **Myosa Agent** の Android クライアントです。回答するだけでなく、実際に実行します — ファイルの読み書き、サーバーコマンドの実行、サービスの監視、Android 端末の操作まで。

システムを変える操作はすべて権限リクエストとして表示されます。無断で実行されることはありません。

## 機能

| 機能 | 説明 |
|---|---|
| **ストリーミングチャット** | WebSocket でリアルタイム応答、コードブロックはコピー可能 |
| **サーバー操作** | ファイル読み書き、ターミナル、サービス監視、ログ、システム状態 |
| **デバイス操作** | バッテリー、ストレージ、ネットワーク、センサー、カメラ、位置情報、SMS、TTS |
| **会話履歴** | サーバーに保存され、検索と再表示が可能 |
| **マルチモーダル** | 画像を添付するとモデルへ直接送信 |
| **作業モード** | dev、eng、ops、cyber、data、research |
| **権限レベル** | L0 読み取り専用 〜 L3 完全制御 |
| **ナビゲーションレール** | Chat・Agent・Files・Terminal・Phone へワンタップ |

## ダウンロードとインストール

1. [Releases](https://github.com/reinhald90/Myosa-Rilis/releases/latest) ページを開きます。
2. 最新の `myosa-agent-<バージョン>.apk` をダウンロードします。
3. 端末でファイルを開き、求められたら **「提供元不明アプリのインストール」** を許可します。
4. アプリを起動し、Server タブで **バックエンド URL** と **トークン** を入力します。

> APK は同じリリース鍵で署名されているため、データを消さずに上書き更新できます。

## バージョン履歴

| バージョン | ビルド | 主な変更 | ファイル |
|---|---|---|---|
| **1.8.1** | 13 | Claude 風コマンドカード（`⏺ Tool(args)` + `⎿`） | `myosa-agent-1.8.1.apk` |
| **1.5.1** | 9 | アイコン式ナビゲーションレール、インラインコード表示の修正 | `myosa-agent-1.5.1.apk` |
| 1.4.0 | 8 | UI/UX 改善：デザイントークン、新コンポーネント、ヘッダーと入力欄の刷新 | `myosa-agent-1.4.0.apk` |
| 1.0.0 | 1 | 画像をインラインでモデルへ送信 | `myosa-agent-multimodal.apk` |
| 1.0.0 | 1 | 初期ビルド：ストリーミングチャット、サーバーとデバイスの操作 | `myosa-agent-v1.3.apk` |

各リリースには変更履歴、ファイルサイズ、`sha256` を記載しています。

## ダウンロードの検証

```bash
sha256sum myosa-agent-1.5.1.apk
# 876d4557572b07386cf2fa2c7b0cce29765b0c8f6118dc32a28c313340abcf44
```

```powershell
Get-FileHash myosa-agent-1.5.1.apk -Algorithm SHA256
```

## 動作要件 <a id="requirements"></a>

- **Android 5.0（API 21）** 以上
- 端末から到達可能な **Myosa Backend**（FastAPI）サーバー
  （HTTPS、SSH トンネル、WireGuard など）
- アプリで入力する AI プロバイダーの API キー（OpenAI 互換）

## アーキテクチャ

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

## セキュリティ

- システムを変える操作はすべてアプリで明示的な承認を求めます。
- 権限でも解除できない厳格な禁止事項：root/home の削除、ディスクの初期化、
  サーバーの停止、SSH/ファイアウォールの無効化、アカウント削除、ログ削除。
- すべてのエンドポイントと WebSocket に認証トークンが必要です。
- API キーとトークンはサーバー側に保存され、APK には含まれません。

## サポート

- **不具合・提案:** [Issues](https://github.com/reinhald90/Myosa-Rilis/issues)
- **リリースノート:** [Releases](https://github.com/reinhald90/Myosa-Rilis/releases)

## ライセンス <a id="license"></a>

**MIT ライセンス** の下で公開されています。クレジットを明記のうえ、自由に使用・改変・再配布できます。

---

<div align="center">

**開発・メンテナンス： [Azure Tech](https://github.com/reinhald90) · [@reinhald90](https://github.com/reinhald90)**

<sub>Myosa App — 答えるだけでなく、実際に働くアシスタント。</sub>

</div>
