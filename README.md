# Haritori

**English** · [日本語](#日本語) · [中文](#中文)

A small native macOS tool for screenshots and pinned images. Swift + AppKit, no third-party dependencies.
The feature set and shortcuts follow [MrTangLuyao/sniplite](https://github.com/MrTangLuyao/sniplite) (MIT, Windows); the code is an independent rewrite.

![Annotating a selection](docs/en/annotate.png)

| Pinned on screen | Recognized text |
| --- | --- |
| ![A pinned capture](docs/en/pin.png) | ![The text recognition panel](docs/en/ocr.png) |

- Capture a region or a window, with a magnifier and a colour picker
- Annotate: rectangle, ellipse, arrow, pen, text, numbered markers, mosaic, with undo and redo
- Pin a capture or the clipboard on top of everything
- Offline text recognition (English, Japanese, Chinese)
- Long screenshots, stitched while you scroll
- Global shortcuts you can rebind, released automatically while a full-screen app such as a game is in front

## Install

Requires macOS 14 or later, Apple silicon or Intel.

1. Download `Haritori-x.y.z.dmg` from [Releases](https://github.com/EternalSeer/Haritori/releases/latest).
2. Open it and drag **Haritori** onto **Applications**.
3. Haritori is not notarized by Apple, so the first launch is blocked. Open it once, then go to System Settings → Privacy & Security, scroll down and click **Open Anyway**. Or run this instead:

   ```bash
   xattr -dr com.apple.quarantine /Applications/Haritori.app
   ```

4. Turn Haritori on in System Settings → Privacy & Security → Screen Recording, then start it again.

Haritori lives in the menu bar (scissors icon) and has no Dock icon.
F1, F3 and F4 need the fn key held, unless "Use F1, F2, etc. keys as standard function keys" is on in System Settings → Keyboard.

## Shortcuts

| Key | Action |
| --- | --- |
| F1 | Capture |
| ⇧F1 | Quick capture: save the screen under the pointer as a PNG |
| Drag / click | Select a region / select the window under the pointer |
| Scroll (before selecting) | Step to a larger or smaller window, up to the whole screen |
| Enter | Copy the selection |
| ⌘S | Save as PNG |
| F4 / ⇧F4 | Capture and recognize text / capture and copy the text |
| ⌘O / ⇧⌘C | Recognize text in the selection / copy it |
| ⌘L | Long screenshot: scroll the page down yourself, it is stitched as you go |
| ⌘T, middle click | Pin the selection to the screen |
| C (before selecting) | Copy the colour under the pointer |
| Arrow keys, W A S D | Move the pointer or the selection by 1 point, 10 with Shift |
| Toolbar | Rectangle, ellipse, arrow, pen, text, number, mosaic; colour and width appear once a tool is chosen |
| ⌘Z / ⇧⌘Z | Undo / redo an annotation |
| Click an annotation with no tool chosen | Select it: drag to move, Delete to remove |
| ⇧Return in the text tool | New line (Return confirms, Esc discards) |
| Right click | Clear the selection; once more leaves the capture |
| Esc | Leave the capture |
| F3 | Pin the image or text on the clipboard |
| ⇧F3 | Hide / show all pins |
| On a pin: drag / scroll / double click / right click | Move / zoom (pinch works too) / close / menu |

While another app fills the whole screen (a game, for example), the global shortcuts are released so the keys reach that app. They come back when it leaves full screen or the front.

The global shortcuts, the save folder, launch at login, the full-screen switch and the interface language (English, Chinese or Japanese; follows the system language until you pick one) are in the menu bar icon → Preferences.

## Build from source

Needs the Xcode Command Line Tools.

```bash
./build-app.sh
```

This builds and installs `/Applications/Haritori.app`. Without the author's signing certificate it is signed ad hoc, and macOS then asks for the Screen Recording permission again after every build.

`./release.sh` builds the universal DMG into `dist/`.

Self-check:

```bash
swift run Haritori --selftest
```

UI test: drives the real interface with synthetic mouse and keyboard events and writes pictures and a report to the folder (a few windows flash on screen).

```bash
open -n -W /Applications/Haritori.app --args --uitest /tmp/haritori-uitest
```

## License

[MIT](LICENSE)

---

# 日本語

macOS ネイティブの小さなスクリーンショット・ピン留めツールです。Swift + AppKit 製で、サードパーティの依存はありません。
機能とショートカットは [MrTangLuyao/sniplite](https://github.com/MrTangLuyao/sniplite)（MIT、Windows）を参考にしており、コードは独自に書き直したものです。

![選択範囲に注釈を付ける](docs/ja/annotate.png)

| 画面にピン留め | 認識した文字 |
| --- | --- |
| ![ピン留めした画像](docs/ja/pin.png) | ![文字認識パネル](docs/ja/ocr.png) |

- 範囲またはウインドウを撮影（拡大鏡とカラーピッカー付き）
- 注釈：四角形、楕円、矢印、ペン、テキスト、番号、モザイク。取り消しとやり直しに対応
- 撮影した画像やクリップボードの内容を最前面にピン留め
- オフラインの文字認識（英語・日本語・中国語）
- スクロールしながらつなぎ合わせる長いスクリーンショット
- 変更可能なグローバルショートカット。ゲームなどフルスクリーンのアプリが前面にある間は自動的に無効になります

## インストール

macOS 14 以降が必要です。Apple シリコンと Intel の両方に対応しています。

1. [Releases](https://github.com/EternalSeer/Haritori/releases/latest) から `Haritori-x.y.z.dmg` をダウンロードします。
2. 開いて **Haritori** を **Applications** にドラッグします。
3. Apple の公証を受けていないため、初回起動はブロックされます。一度開いたあと、システム設定 → プライバシーとセキュリティ を下にスクロールして **このまま開く** をクリックしてください。または次のコマンドを実行します。

   ```bash
   xattr -dr com.apple.quarantine /Applications/Haritori.app
   ```

4. システム設定 → プライバシーとセキュリティ → 画面収録 で Haritori をオンにして、もう一度起動します。

Haritori はメニューバー（はさみのアイコン）に常駐し、Dock には表示されません。
F1・F3・F4 は fn キーを押しながら使います。システム設定 → キーボード で「F1、F2 などのキーを標準のファンクションキーとして使用」をオンにすれば fn は不要です。

## ショートカット

| キー | 動作 |
| --- | --- |
| F1 | 撮影 |
| ⇧F1 | クイック撮影：ポインタのある画面をそのまま PNG で保存 |
| ドラッグ / クリック | 範囲を選択 / ポインタの下のウインドウを選択 |
| スクロール（選択前） | より大きい、または小さいウインドウに切り替え（最大で画面全体） |
| Enter | 選択範囲をコピー |
| ⌘S | PNG で保存 |
| F4 / ⇧F4 | 撮影して文字を認識 / 撮影して文字をコピー |
| ⌘O / ⇧⌘C | 選択範囲の文字を認識 / コピー |
| ⌘L | 長いスクリーンショット：ページを自分で下へスクロールすると順につなぎ合わされます |
| ⌘T、中クリック | 選択範囲を画面にピン留め |
| C（選択前） | ポインタの下の色をコピー |
| 矢印キー、W A S D | ポインタまたは選択範囲を 1 ポイント移動（Shift で 10） |
| ツールバー | 四角形、楕円、矢印、ペン、テキスト、番号、モザイク。ツールを選ぶと色と太さが表示されます |
| ⌘Z / ⇧⌘Z | 注釈の取り消し / やり直し |
| ツール未選択で注釈をクリック | 選択：ドラッグで移動、Delete で削除 |
| テキストツールで ⇧Return | 改行（Return で確定、Esc で破棄） |
| 右クリック | 選択を解除。もう一度で撮影を終了 |
| Esc | 撮影を終了 |
| F3 | クリップボードの画像またはテキストをピン留め |
| ⇧F3 | すべてのピンを隠す / 表示 |
| ピンの上で：ドラッグ / スクロール / ダブルクリック / 右クリック | 移動 / 拡大縮小（ピンチも可） / 閉じる / メニュー |

ほかのアプリが画面全体を占めている間（ゲームなど）は、グローバルショートカットを手放してキーをそのアプリに渡します。フルスクリーンをやめるか、ほかのアプリに切り替えると元に戻ります。

グローバルショートカット、保存先、ログイン時に起動、上記のフルスクリーン設定、表示言語（英語・中国語・日本語。選ぶまではシステムの言語に従います）は、メニューバーのアイコン → Preferences（設定）で変更できます。

## ソースからビルド

Xcode Command Line Tools が必要です。

```bash
./build-app.sh
```

ビルドして `/Applications/Haritori.app` にインストールします。作者の署名証明書がない環境ではアドホック署名になり、ビルドのたびに画面収録の許可を求められます。

`./release.sh` はユニバーサル版の DMG を `dist/` に作成します。

セルフチェック：

```bash
swift run Haritori --selftest
```

UI テスト：合成したマウス・キーボードイベントで実際の画面を操作し、画像とレポートを指定フォルダに書き出します（画面にウインドウがいくつか一瞬表示されます）。

```bash
open -n -W /Applications/Haritori.app --args --uitest /tmp/haritori-uitest
```

## ライセンス

[MIT](LICENSE)

---

# 中文

macOS 原生的截图和贴图小工具，Swift + AppKit，无第三方依赖。
功能设计和快捷键参考 [MrTangLuyao/sniplite](https://github.com/MrTangLuyao/sniplite)（MIT，Windows），代码是独立重写的。

![给选区加标注](docs/zh/annotate.png)

| 贴在屏幕上 | 识别出的文字 |
| --- | --- |
| ![一张贴图](docs/zh/pin.png) | ![文字识别面板](docs/zh/ocr.png) |

- 截取区域或窗口，带放大镜和取色
- 标注：矩形、椭圆、箭头、画笔、文字、序号、马赛克，支持撤销和重做
- 把截图或剪贴板内容贴在屏幕最上层
- 离线文字识别（中日英）
- 长截图，边滚动边拼接
- 可以改键的全局快捷键；游戏等全屏程序在前台时自动让出

## 安装

需要 macOS 14 以上，Apple 芯片和 Intel 都支持。

1. 从 [Releases](https://github.com/EternalSeer/Haritori/releases/latest) 下载 `Haritori-x.y.z.dmg`。
2. 打开它，把 **Haritori** 拖到 **Applications**。
3. Haritori 没有经过 Apple 公证，第一次打开会被拦住。先打开一次，然后到 系统设置 → 隐私与安全性，拉到下面点 **仍要打开**。或者直接运行：

   ```bash
   xattr -dr com.apple.quarantine /Applications/Haritori.app
   ```

4. 在 系统设置 → 隐私与安全性 → 屏幕录制 里打开 Haritori，然后重新启动它。

Haritori 常驻菜单栏（剪刀图标），不在程序坞里显示。
F1、F3、F4 需要按住 fn，或者在 系统设置 → 键盘 里打开“将 F1、F2 等键用作标准功能键”。

## 快捷键

| 按键 | 作用 |
| --- | --- |
| F1 | 截图 |
| ⇧F1 | 快速截图：鼠标所在屏幕直接存成 PNG |
| 拖动 / 单击 | 自选区域 / 选中鼠标下的窗口 |
| 滚轮（未选区时） | 切换到更大或更小的窗口，直到整个屏幕 |
| Enter | 复制选区 |
| ⌘S | 保存为 PNG |
| F4 / ⇧F4 | 截图后直接识别文字 / 直接复制文字 |
| ⌘O / ⇧⌘C | 识别选区文字 / 复制选区文字 |
| ⌘L | 长截图：自己向下滚动页面，边滚边拼接 |
| ⌘T、鼠标中键 | 把选区贴到屏幕上 |
| C（未选区时） | 复制鼠标下的颜色 |
| 方向键、W A S D | 移动指针或选区 1 像素点，加 Shift 为 10 |
| 工具栏 | 矩形、椭圆、箭头、画笔、文字、序号、马赛克；选中工具后可选颜色和粗细 |
| ⌘Z / ⇧⌘Z | 撤销 / 重做标注 |
| 不选工具时点标注 | 选中它：拖动可移动，Delete 删除 |
| 文字工具里 ⇧Return | 换行（Return 确认，Esc 放弃） |
| 右键 | 取消选区，再按一次退出截图 |
| Esc | 退出截图 |
| F3 | 把剪贴板里的图片或文字贴到屏幕上 |
| ⇧F3 | 隐藏 / 显示全部贴图 |
| 贴图上：拖动 / 滚轮 / 双击 / 右键 | 移动 / 缩放（触控板也可以双指捏合） / 关闭 / 菜单 |

全屏程序（比如游戏）在前台时，全局快捷键会自动让出，按键交给那个程序；退出全屏或切走后恢复。

全局快捷键、保存位置、登录时启动、上面这个开关和界面语言（英文、中文或日文，默认跟随系统语言）可以在菜单栏图标 → Preferences（偏好设置）里改。

## 从源码构建

需要 Xcode Command Line Tools。

```bash
./build-app.sh
```

构建并安装到 `/Applications/Haritori.app`。没有作者的签名证书时会用临时签名，每次重新构建后 macOS 都会重新要求屏幕录制权限。

`./release.sh` 在 `dist/` 里生成通用版 DMG。

自检：

```bash
swift run Haritori --selftest
```

界面测试：用模拟的鼠标键盘事件驱动真实界面，把画面和检查结果写到指定文件夹（屏幕上会闪过几个窗口）。

```bash
open -n -W /Applications/Haritori.app --args --uitest /tmp/haritori-uitest
```

## 许可证

[MIT](LICENSE)
