# LottieConverter

`LottieConverter` is a macOS project that adds Finder context menu actions for converting between:

- a standard Lottie asset folder
- a `.lottie` archive file

![example](https://github.com/Rogue24/JPCover/raw/master/LottieConverter/example.gif)

The project is implemented in Swift and uses a Finder Sync extension. The host app has no main UI and only exists to contain and launch the extension.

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
4. Enable the Finder extension in System Settings.
   Usually this is under the Extensions section for Finder extensions.
5. If macOS asks for file access permissions, allow access to the folders you want to convert.

If Finder does not show the menu immediately, disable and re-enable the extension, or restart Finder.

## How to Use

### Convert a folder to `.lottie`

1. In Finder, right-click a folder that contains top-level `.json` files.
2. Choose `Convert to .lottie`.
3. A new `.lottie` file will be created next to the folder.

### Extract a `.lottie` file

1. In Finder, right-click a `.lottie` file.
2. Choose `Extract to lottie folder`.
3. A new folder will be created next to the archive.

### Batch conversion

1. Select multiple folders and/or `.lottie` files.
2. Right-click the selection.
3. Choose the conversion menu item.
4. Unsupported items are skipped automatically.

## Permissions

This project runs inside the macOS app sandbox and the Finder extension sandbox. Depending on where your files are located, macOS may ask for permission to access:

- Desktop
- Documents
- Downloads
- removable volumes
- network volumes

If you see a permission-related error, make sure the app and extension have been enabled and granted access in System Settings.

---

# LottieConverter

`LottieConverter` 是一个 macOS 工程，用来在 Finder 右键菜单中提供以下双向转换能力：

- 标准 Lottie 资源文件夹
- `.lottie` 归档文件

![example](https://github.com/Rogue24/JPCover/raw/master/LottieConverter/example.gif)

项目使用 Swift 实现，基于 Finder Sync Extension。宿主 App 本身没有主界面，只用于承载和启动扩展。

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
4. 在系统设置中启用 Finder 扩展。
   一般可以在扩展相关设置里找到 Finder 扩展开关。
5. 如果系统弹出文件访问权限请求，请允许访问你要转换的目录。

如果右键菜单没有马上出现，可以先关闭再重新启用扩展，或者重启 Finder。

## 使用方式

### 文件夹转 `.lottie`

1. 在 Finder 中右键一个包含顶层 `.json` 文件的文件夹。
2. 选择 `Convert to .lottie`。
3. 程序会在同目录生成对应的 `.lottie` 文件。

### `.lottie` 转文件夹

1. 在 Finder 中右键一个 `.lottie` 文件。
2. 选择 `Extract to lottie folder`。
3. 程序会在同目录生成对应的解包文件夹。

### 批量转换

1. 在 Finder 中多选多个文件夹和/或 `.lottie` 文件。
2. 右键打开菜单。
3. 选择转换菜单项。
4. 不符合条件的项目会自动跳过。

## 权限说明

由于项目运行在 macOS App Sandbox 和 Finder 扩展沙盒中，macOS 可能会要求访问以下位置：

- 桌面
- 文稿
- 下载
- 外接磁盘
- 网络磁盘

如果遇到权限错误，请检查：

- 宿主 App 是否已运行过
- Finder 扩展是否已启用
- 系统设置中是否已经授予对应目录访问权限
