# Folotter

<p align="center">
  <img src="./assets/aaa.png" alt="Folotter Logo" width="100" height="100">
</p>

<h3 align="center">Folotter</h3>

<p align="center">
  基于 Folo 官方 API 的 Flutter RSS 阅读器<br>
  本地缓存、离线阅读，已读与星标同步到 Folo 云端<br>
  <a href="https://github.com/4evergr8/FlutterFolotter/issues/new">反馈问题</a>
  ·
  <a href="https://github.com/4evergr8/FlutterFolotter/issues/new">功能建议</a>
</p>

## 目录

- [功能特性](#功能特性)
- [使用方式](#使用方式)
- [数据与同步](#数据与同步)
- [构建与开发](#构建与开发)
- [项目结构](#项目结构)
- [相关链接](#相关链接)

## 功能特性

- **Folo 账号登录**：通过邮箱密码调用 Folo 官方 API，session token 保存在本机，支持一键刷新 session。
- **三种阅读视图**：未读 / 所有 / 星标；订阅按 Folo 中的分组归类，分组可展开与收起。
- **下拉更新**：先同步订阅列表与未读数，再按最久未更新优先逐个刷新订阅；单个订阅失败不影响其余订阅。
- **本地缓存**：订阅与文章缓存在 SQLite（Drift）中，界面只读取本地库，已缓存内容可离线阅读。
- **状态同步**：已读、未读、星标操作在云端成功之后才写入本地，避免两端状态错位。
- **批量操作**：文章列表支持全选，以及批量标记已读 / 未读、加星标 / 取消星标。
- **阅读体验**：HTML 正文渲染、阅读进度条、上一篇 / 下一篇切换、在浏览器中打开原文；打开文章不会自动标记已读。
- **界面**：跟随系统的浅色 / 深色主题；设置页显示账号信息、订阅数与未读数，并可清除本机凭据。

订阅的新增、修改与删除需要在 Folo 官方客户端完成；本应用只负责阅读与状态同步。

## 使用方式

1. 首次打开后进入右上角「设置」，填写 Folo 账号邮箱与密码并点击「保存」。
2. 回到首页下拉刷新：同步订阅列表后，逐个更新各订阅的最新文章（每个订阅单次最多 100 条）。
3. 在「未读 / 所有 / 星标」之间切换，点击分组或订阅进入文章列表，点击文章进入阅读页。

## 数据与同步

- 账号密码与 session token 以明文保存在本机，仅用于换取与维持会话，不会上传到其他服务。
- 页面只从本地库渲染，因此打开列表不需要等待网络；只有主动下拉刷新时才会向云端拉取。
- 已读与星标变更先调用云端，成功后才更新本地；中途失败时只提交云端已生效的部分。
- 清除凭据后，已缓存的文章仍可阅读，但无法继续刷新或重新登录。

## 构建与开发

- 环境：Flutter 3.44.1、Dart SDK ^3.11.1；Android 构建使用 JDK 17。
- 获取依赖：`flutter pub get`。
- 本地开发运行：`flutter run`。
- 发布 APK：通过 GitHub Actions 工作流 `.github/workflows/Folotter.yml` 手动触发构建，产物为 `app-arm64-v8a-release.apk`，在对应运行记录的 Artifacts 中下载。

## 项目结构

| 路径 | 说明 |
| --- | --- |
| `lib/folo/` | Folo API 客户端、数据模型与本地缓存同步层 |
| `lib/view/` | 订阅列表、文章列表、阅读页与设置页 |
| `lib/database.dart` | Drift / SQLite 数据表定义 |
| `lib/theme/` | 主题与字体配置 |
| `assets/` | 应用图标资源 |
| `.github/workflows/` | APK 云端构建工作流 |

## 相关链接

- 项目仓库：<https://github.com/4evergr8/FlutterFolotter>
- 问题反馈：<https://github.com/4evergr8/FlutterFolotter/issues>
