# JAR Decompiler

Windows 一键反编译工具（GUI）。

## 需要
- Windows 10/11 x64
- 本机已安装 **JDK 17+**（`java` 在 PATH 中）

## 用法
1. 解压本包到任意英文路径（推荐）
2. 运行 `JarDecompiler.exe`
3. 拖入 / 添加 `.jar`，点「开始反编译」
4. 源码在 `output\`，可点「导出 ZIP」

## 引擎
- 主：CFR 0.152
- 回退：Vineflower
- 自动处理 jar-in-jar，跳过无 class 的原生包

## 目录
- `drop/` 输入 jar
- `output/` 反编译源码
- `export/` 导出 zip
- `tools/` 反编译器
- `scripts/` PowerShell 引擎
