# ADR-0010：PWA 不缓存私人数据

- 状态：已接受（Muxi 2026-12-20 确认 Service Worker 推迟到 M2）
- 日期：2026-12-20

## 背景
App 以 PWA 形式安装到手机主屏幕。Service Worker 可能把页面和图片缓存在设备上，退出登录后仍可离线看到。

## 决定
- M0 只添加 Web App Manifest，不加 Service Worker。
- M2 部署时再加 Service Worker，只缓存构建产物（JS、CSS、字体、图标）和背景移除模型文件；不缓存 API 响应、页面 HTML、Supabase 请求和签名图片链接。
- 私人数据响应使用 `Cache-Control: private, no-store`。
- 退出登录时清除 Cache Storage、IndexedDB 和应用的 localStorage。

### M2 设计离线缓存时必须满足

- **私人照片**：任何形式的私人照片（原图、抠图、缩略图、签名链接）都不进入 Cache Storage 或 IndexedDB。
- **退出登录**：清除本应用的全部 Cache Storage、IndexedDB 和 localStorage；Service Worker 收到退出消息后也清除自己的缓存。
- **账号隔离**：即使将来有多个账号，缓存也不能在账号之间共享。
- **验证**：真机离线测试（见 [security.md §6](../security.md)）作为 M2 验收项。

## 后果
- 不支持离线浏览衣橱（个人版可接受）。
- 需要在真机上测试退出后的缓存行为。

## 考虑过的备选方案
- 离线优先（缓存全部数据）：体验更好，但隐私风险和复杂度都更高，推迟。
