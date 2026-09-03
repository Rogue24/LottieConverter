//
//  SampleAssetBuilder.swift
//  LottieConverter
//
//  Created by aa on 2026/03/30.
//

import Foundation

enum SampleAssetBuilder {
    static let folderName = "Lottie Converter Sample"

    /// 在指定目录里生成一个示例 lottie 资源文件夹，返回生成结果。
    /// 有了它，第一次使用的人（以及 App Review）不必自己准备素材就能验证右键菜单。
    static func createSampleFolder(in parentDirectoryURL: URL) throws -> URL {
        let preferredURL = parentDirectoryURL.appendingPathComponent(folderName, isDirectory: true)
        let folderURL = FileHelper.uniqueSiblingURL(for: preferredURL, isDirectory: true)

        try FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: true)
        try Data(sampleAnimationJSON.utf8).write(
            to: folderURL.appendingPathComponent("sample.json", isDirectory: false),
            options: .atomic
        )

        return folderURL
    }

    /// 一个最小但完整合法的 Lottie 动画：200x200、2 秒、一个旋转的圆角方块。
    /// 内联成字符串而不是打包成资源文件，是为了不引入额外的资源拷贝步骤。
    private static let sampleAnimationJSON = """
    {
      "v": "5.9.0",
      "fr": 30,
      "ip": 0,
      "op": 60,
      "w": 200,
      "h": 200,
      "nm": "Lottie Converter Sample",
      "ddd": 0,
      "assets": [],
      "layers": [
        {
          "ddd": 0,
          "ind": 1,
          "ty": 4,
          "nm": "Square",
          "sr": 1,
          "ks": {
            "o": { "a": 0, "k": 100, "ix": 11 },
            "r": {
              "a": 1,
              "k": [
                {
                  "i": { "x": [0.4], "y": [1] },
                  "o": { "x": [0.6], "y": [0] },
                  "t": 0,
                  "s": [0]
                },
                { "t": 60, "s": [360] }
              ],
              "ix": 10
            },
            "p": { "a": 0, "k": [100, 100, 0], "ix": 2 },
            "a": { "a": 0, "k": [0, 0, 0], "ix": 1 },
            "s": { "a": 0, "k": [100, 100, 100], "ix": 6 }
          },
          "ao": 0,
          "shapes": [
            {
              "ty": "gr",
              "it": [
                {
                  "ty": "rc",
                  "d": 1,
                  "s": { "a": 0, "k": [96, 96], "ix": 2 },
                  "p": { "a": 0, "k": [0, 0], "ix": 3 },
                  "r": { "a": 0, "k": 20, "ix": 4 },
                  "nm": "Rectangle Path"
                },
                {
                  "ty": "fl",
                  "c": { "a": 0, "k": [0.16, 0.5, 0.96, 1], "ix": 4 },
                  "o": { "a": 0, "k": 100, "ix": 5 },
                  "r": 1,
                  "nm": "Fill"
                },
                {
                  "ty": "tr",
                  "p": { "a": 0, "k": [0, 0], "ix": 2 },
                  "a": { "a": 0, "k": [0, 0], "ix": 1 },
                  "s": { "a": 0, "k": [100, 100], "ix": 3 },
                  "r": { "a": 0, "k": 0, "ix": 6 },
                  "o": { "a": 0, "k": 100, "ix": 7 },
                  "nm": "Transform"
                }
              ],
              "nm": "Square Group"
            }
          ],
          "ip": 0,
          "op": 60,
          "st": 0,
          "bm": 0
        }
      ],
      "markers": []
    }
    """
}
