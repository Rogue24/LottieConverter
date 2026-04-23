# LottieConverter

`LottieConverter` is a macOS project that adds Finder context menu actions for converting between:

- a standard Lottie asset folder
- a `.lottie` archive file

![example](https://github.com/Rogue24/JPCover/raw/master/LottieConverter/example.gif)

The project is implemented in Swift and uses a Finder Sync extension. The host app now launches with a visible main window for setup, folder authorization, and review guidance.

## What It Does

In Finder, the extension adds context menu actions for supported items:

- Folder to `.lottie`
  - If a selected folder contains top-level `.json` files, Finder shows `Convert to .lottie`
  - The extension creates a `.lottie` file in the same directory
- `.lottie` to folder
  - If a selected file ends with `.lottie`, Finder shows `Extract to lottie folder`
  - The extension extracts the archive into a folder in the same directory

It also supports:

- batch conversion for multi-selection
- automatic name conflict handling with `_1`, `_2`, and so on
- revealing generated output in Finder after conversion

## Behavior Notes

- The conversion logic is aligned with the reference `build_dotlottie.py` script.
- The generated manifest always uses `version = 1`.
- When creating a `.lottie` file, the project writes:
  - `manifest.json`
  - `animations/`
  - `images/` if the source folder contains an `images` directory
- When extracting a `.lottie` file, the project keeps compatibility with archives that use:
  - `animations` / `images`
  - `a` / `i` for newer manifest versions

## Requirements

- macOS with Finder Sync extension support
- Xcode with Swift support

## Build and Run

1. Open LottieConverter.xcodeproj in Xcode.
2. Select the `LottieConverter` scheme.
3. Build and run the app once.
4. In the main window, authorize one or more folders for Finder integration.
5. Enable the Finder extension in System Settings.
   Usually this is under the Extensions section for Finder extensions.
6. Test the Finder menu inside one of the authorized folders.

If Finder does not show the menu immediately, disable and re-enable the extension, or restart Finder.

## How to Use

### Convert a folder to `.lottie`

1. In Finder, open one of the folders you previously authorized in the host app.
2. Right-click a folder that contains top-level `.json` files.
3. Choose `Convert to .lottie`.
4. A new `.lottie` file will be created next to the folder.

### Extract a `.lottie` file

1. In Finder, open one of the folders you previously authorized in the host app.
2. Right-click a `.lottie` file.
3. Choose `Extract to lottie folder`.
4. A new folder will be created next to the archive.

### Batch conversion

1. Open one of the folders you previously authorized in the host app.
2. Select multiple folders and/or `.lottie` files.
3. Right-click the selection.
4. Choose the conversion menu item.
5. Unsupported items are skipped automatically.

## Permissions

This project runs inside the macOS app sandbox and the Finder extension sandbox. The Finder menu only appears inside folders that the user explicitly authorizes from the host app window.

If you see a permission-related error, check the following:

- the host app still lists the folder as authorized
- the Finder extension is enabled in System Settings
- you are testing inside an authorized folder or one of its subfolders

---

# LottieConverter

`LottieConverter` 是一个 macOS 工程，用来在 Finder 右键菜单中提供以下双向转换能力：

- 标准 Lottie 资源文件夹
- `.lottie` 归档文件

![example](https://github.com/Rogue24/JPCover/raw/master/LottieConverter/example.gif)

项目使用 Swift 实现，基于 Finder Sync Extension。宿主 App 现在会显示一个主窗口，用来授权目录、展示使用步骤，并引导用户启用扩展。

## 功能简介

在 Finder 中，扩展会根据所选项目动态显示右键菜单：

- 文件夹转 `.lottie`
  - 如果选中的文件夹包含顶层 `.json` 文件，会显示 `Convert to .lottie`
  - 转换后会在同目录生成一个 `.lottie` 文件
- `.lottie` 转文件夹
  - 如果选中的文件是 `.lottie`，会显示 `Extract to lottie folder`
  - 转换后会在同目录生成一个解包文件夹

同时支持：

- Finder 多选批量处理
- 文件名冲突时自动追加 `_1`、`_2` 等后缀
- 转换完成后在 Finder 中定位并选中生成结果

## 行为说明

- 转换逻辑与参考脚本 `build_dotlottie.py` 保持一致。
- 生成的 `manifest.json` 中 `version` 固定为 `1`。
- 打包为 `.lottie` 时，会生成如下结构：
  - `manifest.json`
  - `animations/`
  - 如果源目录存在 `images`，则同时生成 `images/`
- 解包 `.lottie` 时，除了支持 `animations/images`，也兼容 `a/i` 目录命名。

## 运行要求

- 支持 Finder Sync Extension 的 macOS
- 已安装 Xcode 和 Swift 开发环境

## 构建与运行

1. 用 Xcode 打开 LottieConverter.xcodeproj。
2. 选择 `LottieConverter` scheme。
3. 先运行一次宿主 App。
4. 在主窗口里授权一个或多个要启用 Finder 右键菜单的目录。
5. 在系统设置中启用 Finder 扩展。
   一般可以在扩展相关设置里找到 Finder 扩展开关。
6. 回到 Finder，在已授权目录内测试右键菜单。

如果右键菜单没有马上出现，可以先关闭再重新启用扩展，或者重启 Finder。

## 使用方式

### 文件夹转 `.lottie`

1. 在 Finder 中进入一个已经在宿主 App 中授权过的目录。
2. 右键一个包含顶层 `.json` 文件的文件夹。
3. 选择 `Convert to .lottie`。
4. 程序会在同目录生成对应的 `.lottie` 文件。

### `.lottie` 转文件夹

1. 在 Finder 中进入一个已经在宿主 App 中授权过的目录。
2. 右键一个 `.lottie` 文件。
3. 选择 `Extract to lottie folder`。
4. 程序会在同目录生成对应的解包文件夹。

### 批量转换

1. 在 Finder 中进入一个已经在宿主 App 中授权过的目录。
2. 多选多个文件夹和/或 `.lottie` 文件。
3. 右键打开菜单。
4. 选择转换菜单项。
5. 不符合条件的项目会自动跳过。

## 权限说明

由于项目运行在 macOS App Sandbox 和 Finder 扩展沙盒中，Finder 右键菜单只会出现在用户显式授权过的目录及其子目录中。

如果遇到权限错误，请检查：

- 宿主 App 的授权列表里是否仍然包含对应目录
- Finder 扩展是否已启用
- 当前操作的位置是否位于已授权目录中
