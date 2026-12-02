# 素材、举报及个人页返回验收 / 2026-12-01–12-02

项目：`/Users/shangbao666/Desktop/pro/HiHey`。本轮只验收新增或修改路径；未重复既有聊天、销号、Apple购买验收。未提交、推送代码或向Apple送审。

## 个人页返回修复

build42复现：首页左上角头像推入本人资料页，导航栏隐藏，封面也没有返回按钮；再次点Home仍停在该导航栈。原代码错误地用`requestedUserID != nil`判断是否需要返回。动态用户页的返回还依赖异步资料封面，并随内容滚动。

build43将同款44pt返回控件移到个人页控制器上层，按实际导航栈判断是否显示。推入的个人页隐藏底部导航；独立Me根页面保留底部导航。返回不再依赖资料请求、封面重绘或滚动内容，首页头像也补上可访问性元素。

已实际观察：Home头像→本人资料→Home；本人资料→Settings→本人资料→Home；Dynamic→Noah资料→Dynamic；Me根页没有多余返回、能通过底栏切回Home。加载期间也已看到`profile.back`。弱网错误注入和滚动手势未单独验收，固定按钮层级已静态核对。

随后发现Home沿用SessionStore中的旧头像签名链接，连续使用后出现占位图。build44在首页刷新与分页重建时并行获取最新本人资料，使用当前账号/请求代际保护，不阻塞初始feed展示、不增加内容缓存。离开首页**81秒**（超过60秒链接有效期）再返回，实际截图确认头像和页面素材正常。此前已通过的返回/举报路径未再重复。[过期前缺陷](screenshots/home-avatar-expired-before.png)、[build44过期后返回结果](screenshots/home-final.png)、[原生观察记录](native-checks.json)。

- [修复前：从首页进入本人资料](screenshots/profile-from-home-before.png)
- [修复后：固定返回、本人资料](screenshots/profile-from-home-after.png)
- [从动态进入用户资料](screenshots/profile-from-community-after.png)
- [返回动态并保留内容](screenshots/returned-community-after.png)

## 同一动态下的多用户评论补充 / 2026-12-02

按用户补充要求，通过7个已有账号正常提交61条不同的主题评论，并由管理员逐条批准。当前21条动态，每条均有**3–5个不同用户**的评论，共84条公开评论；原23条评论的ID、正文和作者均保留。同一动态内没有重复作者，全部84条正文互不重复。

已通过App使用的公开接口逐条读回21个评论列表，feed评论数与实际条数一致；新增评论的作者名字和头像字段均存在。钱包行、26条点赞、26条收藏、19条钱包流水与本次开始一致。7个当前工作会话已按local范围退出，未退出模拟器已有会话。本轮只更新云端评论数据，没有构建或重复已通过的功能验收。

证据：[本轮前状态](comment-expansion-before.json)、[作者与正文安排](comment-expansion-plan.json)、[提交及批准ID](comment-expansion-result.json)、[逐条公开读回](comment-expansion-public-readback.json)、[最终库存及会话清理](comment-expansion-after.json)。

## 素材与评论（前一轮，2026-12-01）

- 8个账号头像更新为**2个原创卡通、6个不同人物照片**，8张独立封面。素材来自可商用Pexels和本轮原创插画，无未授权Instagram复制或第三方账号身份导入。
- 11个现有作品换素材：6张瑜伽/社交生活照片、2张原创插画、3段不同短视频。其余已独立的素材保留。既有21个作品ID和作者保持，修改20条作品文案。
- 16条原评论按各自作品重写；另通过正常账号接口提交7条不同主题评论，经过待审核→管理员批准→匿名读回，21个作品均有评论。最终23条公开评论，无重复正文；一条专用于删除验收的待审评论已由作者正常删除。
- 公开feed、8个资料页的**42个实际素材对象全部HTTP200，42个SHA256互不相同**，不只比较media ID。
- 26条点赞、26条收藏、19条钱包流水以及全部钱包行与本轮开始一致。未充值、补余额、扣发布费或改互动计数。

证据：[授权与出处](../../docs/content/diverse-media-manifest.json)、[变更映射](curated-content-plan.json)、[真实字节读回](visible-media-readback.json)、[最终库存](inventory-after.json)、[新增主题评论](new-context-comments.json)。人物照片用于账号素材，不证明模特身份、独立用户身份或代言关系。

## 举报与内容审核

- 课程详情增加Report class；未解锁课程也能举报，举报接口不返回付费媒体。评论/回复菜单按本人删除、他人举报处理，服务器按具体comment/course ID核对目标。
- 所有新图文和评论先待审核，作者与授权运营可见，普通其他用户不能提前看到；视频原有50钻发布与审核事务保持。历史已发布作品不重新下架。
- 管理端增加评论队列、批准/隐藏、课程下架和举报原文查看。举报可审阅、标记reviewed/dismissed；操作有审计，普通账号没有运营权限。实际人工审核与及时处理仍需运营持续执行。
- 云端17项新检查通过：7条评论的待审隔离与批准公开共14项，作者删除及deleted幂等重试1项，评论和未解锁课程的精确举报→管理员查看→关闭2项。两条验收举报已dismissed，课程/真实公开评论未被误下架。
- 新SQL套件先验证失败，再通过32个正向、37个拒绝断言；角色、可见性、幂等、费率、原视频扣费及回滚覆盖。已有通过结果按用户要求未重复执行，原记录见[SQL验证记录](sql-verification-record.md)。
- 原生实际打开课程与评论的举报类型面板并关闭，未在GUI提交新的举报；服务端提交、查看和关闭使用正常鉴权API验证。[课程面板](screenshots/course-report-types.png)、[评论面板](screenshots/comment-report-types.png)、[云端检查](live-checks.json)、[精确举报记录](live-report-checks.json)。

## 部署与构建

- Supabase公司账号HiHey：20份迁移，app-api12/admin6/privacy4 ACTIVE。13份可达部署源码与本地逐字相同。security/performance/health检查均complete，warning/critical findings为空。[读回](deployment-readback.json)
- Deno检查app-api、admin、privacy通过；本轮SQL、管理脚本语法及隐私测试已通过。更新的acceptance_live脚本在缺少独立运营批准阶段时明确返回incomplete，不将旧的即时发布假设继续计作成功。
- build42构建成功，用于修复前复现；build43再次构建成功并安装。102个HiHey源码/资源文件无漂移，完整.app的19个文件与安装包一致。[构建43](build43.log)、[包与源码身份](build43-identity.json)
- 最新build44也构建成功并安装，102个文件无源码漂移，完整.app19个文件匹配；相对43仅FeedViewControllers.swift发生头像链接修复，Profile/AppCoordinator源码相同。[构建44](build44.log)、[最终身份](build44-identity.json)。模拟器最终留在已登录Home。
- 仍有既有Swift6迁移相关警告，本轮保持Swift5/iOS16，没有升级项目。没有真机、Release Archive、所有设备尺寸或全量像素对齐验收。
- 隐私政策继续公开使用用户指定的`hihey@yhxy.com`，补充安全/举报跟进、运营审核及处理商说明。没有新增Support/Terms、系统推送或礼物功能；邮箱收信未经验证。

## Apple送审结论

**本轮已补齐可直接修复的举报/审核工程缺口，仍不能认定项目已达到直接正式送审条件。**

| 尚待完成 | 当前证据与所需结果 |
| --- | --- |
| 正式Apple应用、签名及IAP | 开发团队未配置，Bundle仍为临时标识；原7档在Apple的正式商品可用性、实付验单入账尚无通过证据。已拉起弹窗的历史验收保持，不重复沙盒登录。 |
| 通话展示的发布决策 | 语音/视频仍按用户要求仅展示并请求权限。实际呼叫不接通，需在正式发布前处理功能完整性与权限必要性问题；本轮未擅自改为真实通话。 |
| 对外可用服务 | 正式找回密码邮件、外部分享浏览器播放、联系邮箱可收信均未完成端到端证据。按用户要求保留指定联系地址。 |
| 发布材料与设备 | 真实设备/Release签名、完整原型视觉、App Store截图/年龄问卷/隐私标签/Support URL及审核账号资料需要最终准备。App内Support功能不是恢复要求。 |

核对依据：[Apple UGC要求1.2](https://developer.apple.com/app-store/review/guidelines/#user-generated-content)、[功能完整性2.1与准确展示2.3](https://developer.apple.com/app-store/review/guidelines/#performance)、[数字商品IAP 3.1.1](https://developer.apple.com/app-store/review/guidelines/#in-app-purchase)、[隐私与权限5.1.1](https://developer.apple.com/app-store/review/guidelines/#privacy)、[Support URL字段](https://developer.apple.com/help/app-store-connect/reference/app-information/platform-version-information)。仅邮箱密码登录不产生必须接Apple登录的要求，Apple快捷登录继续按原决定暂缓。[登录服务4.8](https://developer.apple.com/app-store/review/guidelines/#login-services)
