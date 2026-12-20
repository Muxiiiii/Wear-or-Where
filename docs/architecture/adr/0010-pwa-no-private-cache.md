# ADR-0010：PWA 不缓存私人数据

- 状态：提议
- 日期：2026-12-20

## 背景
App 以 PWA 形式安装到手机主屏幕。Service Worker 可能把页面和图片缓存在设备上，退出登录后仍可离线看到。

## 决定
- M0 只添加 Web App Manifest，不加 Service Worker。
- M2 部署时再加 Service Worker，只缓存构建产物（JS、CSS、字体、图标）和背景移除模型文件；不缓存 API 响应、页面 HTML、Supabase 请求和签名图片链接。
- 私人数据响应使用 `Cache-Control: private, no-store`。
- 退出登录时清除 Cache Storage、IndexedDB 和应用的 localStorage。

## 后果
- 不支持离线浏览衣橱（个人版可接受）。
- 需要在真机上测试退出后的缓存行为。

## 考虑过的备选方案
- 离线优先（缓存全部数据）：体验更好，但隐私风险和复杂度都更高，推迟。
