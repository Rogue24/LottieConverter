# Lottie Converter

`Lottie Converter` is a macOS project that adds Finder context menu actions for converting between:

- a standard Lottie asset folder
- a `.lottie` archive file

![example](https://github.com/Rogue24/JPCover/raw/master/LottieConverter/example.gif)

The project is implemented in Swift and uses a Finder Sync extension. The host app is a small setup window: it walks you through enabling the extension and picking which folders the extension is allowed to work in. After that it never needs to be opened again — the context menu keeps working without the app running.

## What It Does

Inside the folders you have added, the extension adds context menu actions for supported items:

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
- English and Simplified Chinese, following the system language (menu titles are localized too)
- a one-click sample Lottie folder from the setup window, so you can verify the menu without preparing assets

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

The app is named `Lottie Converter`; the project itself still uses `LottieConverter`.

The app and the extension share folder access through an App Group. Before the first signed build, make sure the App Group `group.com.zhoujianping.LottieConverter` exists for your team and that both targets have the App Groups capability enabled in Xcode.

1. Open LottieConverter.xcodeproj in Xcode.
2. Select the `LottieConverter` scheme.
3. Build and run the app once. A setup window appears.
4. Step 1 in that window: open System Settings and turn on the Finder extension.
5. Step 2 in that window: add the folders you want to convert in.
6. Step 3 in that window, optional: create a sample Lottie folder and verify the context menu on it.
7. Close the window. The context menu stays available and the app does not need to keep running.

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

The app and the extension both run fully sandboxed, with no sandbox temporary exceptions. File access works like this:

- The host app asks you to pick folders through the standard open panel.
- Each pick is stored as a security-scoped bookmark in the shared App Group container.
- The Finder extension resolves those bookmarks and holds the access for as long as it runs.

What follows from that:

- Context menu actions only appear inside the folders you added, and their subfolders.
- Adding or removing a folder takes effect immediately; there is no need to restart Finder.
- If an authorized folder is moved or renamed, open the host app once so the bookmark can be refreshed.
- Right-clicking a `.lottie` file outside every authorized folder shows a single item that opens the host app, so you can add that location.

---

# Lottie Converter

`Lottie Converter` 是一个 macOS 工程，用来在 Finder 右键菜单中提供以下双向转换能力：

- 标准 Lottie 资源文件夹
- `.lottie` 归档文件

![example](https://github.com/Rogue24/JPCover/raw/master/LottieConverter/example.gif)

项目使用 Swift 实现，基于 Finder Sync Extension。宿主 App 是一个设置窗口，负责引导启用扩展、管理扩展可以操作的文件夹；设置好之后就不需要再打开它，右键菜单不依赖它运行。

## 功能简介

在已添加的文件夹里，扩展会根据所选项目动态显示右键菜单：

- 文件夹转 `.lottie`
  - 如果选中的文件夹包含顶层 `.json` 文件，会显示「转换为 .lottie」（英文系统下为 `Convert to .lottie`）
  - 转换后会在同目录生成一个 `.lottie` 文件
- `.lottie` 转文件夹
  - 如果选中的文件是 `.lottie`，会显示「解包为 lottie 文件夹」（英文系统下为 `Extract to lottie folder`）
  - 转换后会在同目录生成一个解包文件夹

同时支持：

- Finder 多选批量处理
- 文件名冲突时自动追加 `_1`、`_2` 等后缀
- 转换完成后在 Finder 中定位并选中生成结果
- 界面与右键菜单跟随系统语言，提供简体中文和英文两套文案
- 设置窗口里可一键生成示例 Lottie 文件夹，不用自己准备素材就能验证菜单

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

App 名为 `Lottie Converter`，工程本身仍沿用 `LottieConverter`。

宿主 App 与扩展通过 App Group 共享文件夹访问权限。首次正式签名构建前，需要确认开发者账号下已存在 App Group `group.com.zhoujianping.LottieConverter`，并且两个 target 都在 Xcode 里开启了 App Groups 能力。

1. 用 Xcode 打开 LottieConverter.xcodeproj。
2. 选择 `LottieConverter` scheme。
3. 先运行一次宿主 App，会出现设置窗口。
4. 窗口里的第 1 步：打开系统设置，启用 Finder 扩展。
5. 窗口里的第 2 步：添加需要做转换的文件夹。
6. 窗口里的第 3 步（可选）：生成示例 Lottie 文件夹，右键它验证菜单是否正常。
7. 关掉窗口。右键菜单会一直可用，不需要宿主 App 保持运行。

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

宿主 App 和扩展都完整运行在 App Sandbox 中，不使用任何沙盒临时例外。文件访问的方式是：

- 宿主 App 通过系统标准的选择面板让用户挑选文件夹。
- 每次选择都会存成一份 security-scoped bookmark，写入共享的 App Group 容器。
- Finder 扩展解析这些 bookmark，并在自身运行期间持续持有访问权。

由此带来的几点行为：

- 只有已添加的文件夹（以及它们的子文件夹）里才会出现转换菜单。
- 增删文件夹立即生效，不需要重启 Finder。
- 已授权的文件夹被移动或重命名后，打开宿主 App 一次即可刷新 bookmark。
- 在所有已授权范围之外右键 `.lottie` 文件时，只会出现一个用于打开宿主 App 的菜单项，方便把该位置加进来。
