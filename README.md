# Haritori for macOS

macOS 原生的截图和贴图小工具，Swift + AppKit，无第三方依赖。
功能设计和快捷键参考 [MrTangLuyao/sniplite](https://github.com/MrTangLuyao/sniplite)（MIT，Windows），代码是独立重写的。

## 构建和运行

需要 macOS 14 以上和 Xcode Command Line Tools。

```bash
./build-app.sh
```

```bash
open /Applications/Haritori.app
```

首次运行要在 系统设置 → 隐私与安全性 → 屏幕录制 里打开 Haritori，然后重启它。
F1、F3 需要按住 fn，或者在 系统设置 → 键盘 里打开“将 F1、F2 等键用作标准功能键”。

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
| ⌘O / ⇧⌘C | 识别选区文字 / 复制选区文字（离线，中日英） |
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

全局快捷键、保存位置、登录时启动和上面这个开关可以在菜单栏图标 → 偏好设置 里改。

## 自检

```bash
swift run Haritori --selftest
```

界面测试：用模拟的鼠标键盘事件驱动真实界面，把画面和检查结果写到指定文件夹（屏幕上会闪过几个窗口）。

```bash
open -n -W /Applications/Haritori.app --args --uitest /tmp/haritori-uitest
```

## 许可证

[MIT](LICENSE)
