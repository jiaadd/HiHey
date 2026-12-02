# 服务配置历史与当前范围

**2026-12-01 当前范围取代下文旧要求：** 用户已要求删除系统推送、客服/协议托管和礼物打赏；APNs 注册/投递不再是本版本任务。邮箱密码 Continue 自动登录或注册，Supabase Confirm email 已关闭，注册不再依赖收信验证。忘记密码仍依赖真实邮件服务，完整生产 SMTP / 找回流程未验收。以下保留旧服务配置记录，不能据此恢复已删除功能。

适用 HiHey / Supabase `izhhhoaxcbgzvtrdzbhw`，2026-11-30。

## 邮件

目前邮箱注册、验证、登录接口及英文确认/恢复模板已部署。两个验收邮箱实际收信并点击确认。完整找回密码仍未验收：此前真实请求遭内置发信服务限流。Supabase 内置发信服务不用于正式生产发信。

需要以下资料配置到 Supabase Authentication → SMTP Settings：

- 支持 SMTP 的邮件服务账号，例如 Resend、SES 或 Postmark。
- SMTP host、port、用户名、SMTP 密码或服务授权码。
- 验证过的发件地址、发件人名称，以及发件域名 DNS 的 SPF / DKIM / DMARC 配置。
- 配置后以真实邮箱验收：注册收信、验证链接回 App、找回链接、新密码提交、旧密码失效、新密码登录。

本轮授权的本机查找没有找到可用于 HiHey 的完整 SMTP 配置。不要拿内购后台登录密码作为 SMTP 密码。资料配置在服务端，不能随客户端分发。

来源：[Supabase 自定义 SMTP](https://supabase.com/docs/guides/auth/auth-smtp)。

## iOS 系统推送

目前消息队列、设备注册/注销与推送 worker 代码存在；真实 APNs 投递未启用。聊天在 App 打开时使用 Realtime 和补拉，已实际收发。App 退出或在后台时的系统通知需要 APNs。

需要：

- HiHey 所属 Apple 开发者团队，确认正式 Bundle ID，并为该 App ID 开启 Push Notifications。
- 对应团队和环境的 APNs `.p8` 私钥、Key ID、Team ID；topic 必须与正式 Bundle ID 匹配。
- 正确推送 entitlement 与签名的 App，以及设备向 APNs 注册得到的有效 device token。
- 服务端配置 `APNS_KEY_ID`、`APNS_TEAM_ID`、`APNS_PRIVATE_KEY`、`APNS_BUNDLE_ID` 后启用投递和调度。
- 实际设备验收：前后台/退出、通知点击打开会话、关闭通知、拉黑、已读取消和退出账号后不再投递给该账号。

本机发现过其他应用的 `.p8` 文件，但没有可确认属于 HiHey 的完整团队/topic 资料，因此未直接套用。Apple 登录仍按用户最新要求暂缓，不影响后续单独配置 APNs。

来源：[Apple 推送服务端](https://developer.apple.com/documentation/usernotifications/setting-up-a-remote-notification-server)、[APNs token 认证](https://developer.apple.com/documentation/usernotifications/establishing-a-token-based-connection-to-apns)、[App 注册 APNs](https://developer.apple.com/documentation/usernotifications/registering-your-app-with-apns)。
