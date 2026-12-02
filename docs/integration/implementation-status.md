# Current scope — content variety, reporting and profile navigation (2026-12-01)

This section supersedes the counts and versions below; previous evidence remains historical.

- Eight owned profiles now use2original cartoon avatars,6different licensed human portraits and8unique covers. Eleven existing posts have distinct replacement images/illustrations/videos;21post IDs and all finances/engagement remain.23public comments have different relevant text and every post has a comment.42visible media objects were downloaded successfully and all42SHA256 differ.
- All new posts/comments await review; author/private visibility is enforced before publication. Comment/course reports resolve exact targets, support staff inspection/handling and audit, and locked-course reporting does not grant paid media. Native author deletion and terminal replay UI are implemented; admin comment moderation and course hide are available.17changed-path hosted checks passed, with test reports dismissed and temporary comment deleted.
- Home→own profile lost Back because the requested account ID was used as navigation role. Build43 fixes this with a fixed44pt control using actual stack position, also available before asynchronous data. Home/profile/settings/Home and Dynamic/user/Dynamic were observed; the independent Me root retains its tabs. Build44 additionally renews the short-lived Home avatar link when refreshing or appending the feed.
- Hosted20migrations; app-api12/admin6/privacy4 ACTIVE, all13reachable files match local. Security/performance/health checkscomplete with no warning/critical findings. Deno passed; isolatedUGC SQL69assertions passed, and previously passed checks were not repeated. build43/44succeeded;43has102sourcefiles without drift and19installed artifact files matching. Final44avatar check is recorded in the current report.
- Privacy retains user-selectedhihey@yhxy.com, with moderation/safety follow-up and processor obligations explained. Delivery remains unverified;7temporary local work sessions were revoked, native login preserved. No push/gifts/Support/Terms restored. Real Apple purchases, signing, production recovery mail, share playback, complete visual fidelity and Release readiness remain bounded as in the [current report](../../verification/content-review/README.md).

---

# Prior scope — explicit registration, paid courses, content and privacy (2026-12-01)

This section supersedes the prior implicit signup and privacy-removal scope; prior evidence remains historical.

- Unknown-email password login now returns registration_required without creating a user. Explicit registration has password confirmation and no email verification, then required basic profile. Existing wrong passwords do not create or modify accounts.
- Courses support permanent diamond unlocks. Existing class remains free; original Three-Minute Breathing Reset is180seconds and30diamonds. Server enforces protected media/progress and atomic ledger/receipt; three concurrent hosted unlocks charged30/0/0, replay0. Two owned accounts legitimately unlocked for30 each; native playback saved32seconds.
- Four new owned community accounts plus four earlier profiles are completed, with licensed still-life/scenic avatars/covers and invented English names. Eleven additional posts include three videos. Engagement uses actual business actions, with no counter DML or unrelated Instagram identities. License/provenance and original course renderer are in docs/content.
- Supabase privacy v3 serves a public read-only English policy. Login, registration and Settings link to it. Latest user-supplied contact hihey@yhxy.com replaces the initial placeholder; draft/example copy is removed. No invented phone or publication of a private test email; mailbox delivery was not tested.
- Hosted19migrations; app-api11/admin5/privacy3 ACTIVE, reachable source files match local. Targeted auth29+privacy3 checks, integrated paid-course/registration SQL suites and Deno checks passed. Simulator build41 succeeded with19 installed artifact files matching; existing Swift6 migration warnings remain.
- Only new/changed flows were checked. Apple purchase/credit, production password recovery, external-share browser playback and full prototype/Release readiness retain earlier limits. System push and gifting remain removed.
- Evidence: [Phase14 report](../../verification/registration-courses-content/README.md).

---

# 当前补充：删除旧功能、免验证统一入口与私密练习（2026-12-01）

本补充取代后文有关“注册仍需验证”“礼物/背包仍可用”“推送待配置”和旧部署版本的当前状态；旧证据保留。

- 按用户最新决定关闭 Supabase Confirm email，普通邮箱密码 Continue 自动登录或注册，新成员必须填写基本资料。错误密码不会覆盖已有密码；弱密码和限流有独立错误文案。真实新账号已在模拟器完成无收信注册和资料保存。Apple 仍暂缓，忘记密码仍依赖邮件。
- 删除推送注册/权限/entitlement/APNs 发送、客服/协议入口及配置、送礼/收礼/背包/礼物商店。旧 APIs410拒绝；历史钱包/流水/凭据保留，已取消旧推送任务并清空设备token。前台聊天及 Realtime、50钻发布、七档充值/签到保留。
- 新增 Me → Practice plans / Practice journal：私密真实增改删，周计划、日期/时长/心情/备注、可选关联计划、周/累计统计和分页；同账号重试不重复、跨账号不可读写、删计划保留日记、删账号清理私密记录。无本地素材缓存或推送提醒。
- 当前部署17迁移；app-api10、delivery-worker3、admin4，public-share3未改。新函数返回源码与本地一致。安全/性能/健康检查均complete，未返回warning/critical问题。
- 最新 Auth26/26、变更路由5/5、两组集成本地SQL、Deno检查及build40 Simulator构建通过；安装全部19文件与构建一致。原生计划→日记→周次数1→编辑20为25分钟，UI/数据库一致。原两个账号的真实隔离/CRUD/退休接口检查通过，测试练习记录已清理。
- 真实Apple支付/入账、正式SMTP找回、外部分享播放、逐像素原型和真机/Release仍按各自旧记录界定；本轮不重复已通过测试，也不宣称整项目达到上架标准。
- [本轮完整证据和限制](../../.planning/2026-11-30-yoga-app-planning/verification/wellness-cleanup/README.md)。包括生成账号的原生输入重放未通过记录与独立API新注册重登证据，无凭据落盘。

---

# 当前补充：统一邮箱入口与视觉继续还原（2026-12-01）

本补充取代后文的“独立注册页”“通话常驻预览说明”和旧构建/版本描述。

- 统一邮箱密码 Continue；新邮箱按正常 Supabase signup 自动注册并要求邮箱验证，已有账号正常登录。密码显隐、忘记密码保留，无独立注册切换；错误密码与新注册共用隐私保护提示。
- 新账号填写昵称（必填）、头像/封面/简介（可选），数据库保存 profile_completed；重新登录/重启仍未完成会回到引导。既有账号保留使用状态。
- 原生验收：真实退出→新入口登录→资料引导→重启仍展示→用户确认保留 Flow Notes 原资料→原生保存返回 Home→普通 API 回读 profile_completed=true，余额0不变。此验收借用已有测试账号临时未完成状态，并非新邮箱邮件全链路验收。
- 通话展示移除 Preview/未完成说明，授权成功不常驻显示状态；拒绝/受限时保留简短权限恢复入口。没有 RTC、采集或虚假接通计时。
- 个人名字/ID同行、Edit不对称角、聊天头像/昵称/Profile入口与电话按钮、平切气泡/渐变输入按钮、浅黄白举报面板和可折叠补充详情继续还原。仍不能声称全页逐像素一致。
- 最终build26成功构建安装（原生登录/资料保存验收在build25，build26仅修举报渐变尺寸）；61 Node测试、8 SQL套件、严格TS通过；app-api9、14迁移。Apple配置检查 provider=false，正式HiHey Apple身份尚未确认，保持关闭。
- 本轮证据：[统一登录及视觉验收](../../.planning/2026-11-30-yoga-app-planning/verification/unified-login-visual/README.md)。原有真实IAP、正式SMTP、APNs和外部分享等发布待办保持原记录。

---

# 当前补充：19项逐页验收（2026-12-01）

**此补充取代后文的旧构建、课程为空、未有运营账号和库存只有消耗的描述；历史原样保留供追溯。**

- 主账号2350398216@qq.com按用户批准成为管理员，普通账号管理访问被拒绝。app-api8/admin3、13迁移；正式公网运营托管仍待域名。本机预览4178已实登录并读课程编辑，随后退出。
- build22已成功构建安装；87源码零漂移，完整.app15文件与安装相同，含业务debug.dylib和资源。逐页截图来自各自标明的17/18/20/21/22构建，不能全部归属22。
- 19项均完成映射及检查。主流程真数据闭环已测，视觉仍存在明确差异；报告不把UI/正常API分别检查冒称每个最终GUI按钮都提交过。
- 新真实库存购买/幂等/价格上限/指定来源，库存耗尽不改扣钻；正常购买50、原生发布50后第二账号余额0，主30，未充值/造余额。Rose送出一次对方收礼可见。
- 原生新视频真实提交→成功笔记本→对应pending详情→管理员审核→published/公开feed，发布仅扣一次。修正未发布详情的评论误报及互动权限呈现。
- 课程已正常上传合法18分钟归档英文媒体，草稿发布/下架/重发与账号进度隔离通过。原生播放/续播、离开最后进度54写回通过。不是完整正式专业课库。
- 92条分层记录（87 API、5原生观察）、Node55/55、SQL7套和严格TS；原生弱网草稿/导航错误恢复修复未注入故障运行，真机/Release/并发/所有尺寸未验收。
- **仍未全闭环**：iap_ready=false/真实Apple receipt0；正式SMTP及完整找回、APNs真机送达、分享站403、正式托管；原型排版仍有差异。Apple/一键/协议客服按用户要求暂缓。
- [完整19项验收报告](../../.planning/2026-11-30-yoga-app-planning/verification/page-by-page/acceptance-report.md) / [视觉差异](../../.planning/2026-11-30-yoga-app-planning/verification/page-by-page/remaining-visual-differences.md)。

---

# 当前补充：Apple直验与通话权限（2026-12-01）

**以下最新说明取代旧记录中的“hnopen验单”及“展示页不请求权限”。** 用户已两次明确平台仅提供商品 ID；StoreKit 1 消耗型购买改为 Supabase 直接向 Apple 核验、现有 Supabase 唯一钱包入钻。旧 hnopen H5/PAY 契约不再是依赖。原 7 档保持；29.99 美元 / 17,000 钻石迁移已部署，SKU 仍空且未启用，等待平台真实 ID；此前自拟 `vqnmxodrpshtkce` 不用于购买。

- 语音展示请求麦克风，视频展示请求相机和麦克风；英文逐项显示状态，拒绝可打开设置，受限有设备控制提示。前后台/关闭/换账号回调有守卫，不采集、不录音、不接通。Info.plist 用途文案同步。
- build16 已成功构建安装，真实 voice 麦克风、video 相机→麦克风弹窗、拒绝/允许状态、Settings返回和最终聊天均已验收；具体结果以[本轮证据](../../.planning/2026-11-30-yoga-app-planning/verification/apple-iap-permissions/README.md)为准。
- app-api v7 ACTIVE，返回的10份可达源码与本地一致；51 Node/3官方SDK离线/严格TS/SQL检查通过。Apple 直验要求真实 Apple IAP key/issuer/Bundle/environment，生产还需 Apple numeric app ID；这些不同于平台 AppID。未找到可确认 HiHey 归属的凭据，未读取/复制其他项目私钥，不把缺配置状态或单元测试当实付通过。[当前验单分工](iap-verification-contract.md)。
- 正式 Apple 商品/配置与 Sandbox 实付、后续退款闭环仍需验收。SMTP/APNs、公开网页当前网络403、课程内容与完整视觉/真机/Release等既有缺口仍存在。Apple/一键登录、协议/客服按要求暂缓。

---

## 以下保留上一阶段记录，架构取代以上述补充为准

# 实施状态 / 2026-12-01（StoreKit1、分享权限与视觉更新）

项目：`/Users/shangbao666/Desktop/pro/HiHey`。以下本日记录取代后文历史的当前版本、未部署、公开分享未托管和旧29.99/16800占位描述。App仓库仍无提交/推送；公开分享站点仅在独立目录同步了网站源码。

## 当前交付与验证

- **已部署**：Supabase HiHey `izhhhoaxcbgzvtrdzbhw`，11份迁移；app-api v6、public-share v3，原delivery-worker/admin保持现有部署。新增好友/黑名单列表、视频allow_sharing/旧链接与聊天卡片撤销、个人封面Storage归属及并发清理保护、原型8件真实礼物目录、钱包与验单配置一致性门禁。
- **后端检查**：53个Node测试全过、0失败/跳过；13个TS严格noEmit通过；PGlite10业务迁移/6组事务不变量通过，host-only扩展本地明确跳过。云端6组回滚不变量通过、测试身份无残留；advisor无WARN/ERROR、32条预期私表INFO。实测两真实账号：双向关注Friends、拉黑拒绝聊天、解除不恢复关注、禁止分享的公开接口/授权接口/新转发拒绝、旧卡片不可用和已有client_id重试保持原消息、正常社区仍可看、真实封面上传/跨账号读取及拒绝别人的封面。开关、关系、原null封面均恢复；未伪造充值。
- **原生实现**：唯一SK1监听、真实Apple商品/本地化价格查询、receipt提交与未到账恢复、账号归属、成功入账后finish；真正验单仍由hnopen承担。UIKit按39张原型逐页映射，补首页照片/课程浮卡、黑底Tab、原型装饰、个人封面、钱包三列、黑白聊天、发布/空态、八礼物资源。保持英文与真实数据，无持久内容缓存。
- **实际运行**：build14编译成功并实际检查Home/Profile/Edit/Wallet/Chat/通话/Publish/Community；build15修复离页取消请求误报及旧请求回写，构建安装成功。build15实际验证本人展示头像、通话返回聊天无取消错误、Friends/黑名单空态、设置/退出、注册模式密码显隐、邮箱重新登录、短视频播放、作者分享菜单。密码显隐使用无关Demo字符串；没有提交新注册、重置或购买。自动输入首次丢一个字符造成登录拒绝，改用安全字段setValue后正常邮箱登录成功；没有放宽认证。
- **身份绑定**：build15冻结85个源码/资源文件，0漂移；构建与安装App全部13个文件相同，包含业务debug.dylib、Assets.car和签名。不是Release Archive/真机证明。[截图和逐构建范围](../../.planning/2026-11-30-yoga-app-planning/verification/storekit-sharing-visual/README.md)、[39张原型映射与剩余差异](../../.planning/2026-11-30-yoga-app-planning/verification/storekit-sharing-visual/prototype-mapping.md)。

## 尚未完成的外部链路

1. **真实内购未接通/未验收**：原七SKU已接入且保持。用户新增档定为29.99美元/17000钻石/`vqnmxodrpshtkce`，仅交接资料，平台与Apple均未创建；当前控制台只有旧ID编辑，没有新增/价格/钻石编辑入口，不能替改现有档。hnopen PAY仍要求H5订单callbackResult，独立原生订单及可信验单输出契约未提供；`iap_ready=false`，UI购买禁用、无实付或新发钻。平台负责验单、Supabase唯一钱包的分工沿用用户已确认答复，没有切回Supabase直连Apple验单。[平台管理员交接](hnopen-native-iap-handoff.md)。Apple商品、正式Bundle、沙盒恢复/重复/换账号及退款撤销仍需真实验证。
2. **公开网页未通过播放验收**：HTTPS Site已公开部署，原生分享链接/CORS/API权限通过；当前网络HTTP和浏览器均Cloudflare403，不能说站外播放可用。网站URL、版本和来源见[网页部署记录](../../web/README.md)。关闭分享会拒绝后续公开读取、网页每15秒/前台重验并清空失败播放器；已缓冲数据无法收回。未绕过访问限制。
3. **邮件/APNs/课程**：真实注册邮件和既有双账号聊天已通过；正式SMTP资料仍缺，原生找回密码完整链路未验收（此前实际429）。APNs无可确认HiHey归属的凭据/topic及真机验收；真实课程内容为空。现有operations/cleanup定时任务已部署运行，不能把它们列作未调度。
4. **按用户要求暂缓**：Apple/一键登录、协议及客服内容/托管。直播和语音房改为短视频，语音/视频电话只展示。字体近似、部分原生菜单与原型仍有差异；尚未进行所有页面/尺寸、真机、Release与上架验收。**目前不能宣称完整上线标准已满足，购买域名也不会自动补齐上述链路。**

---

## 以下为2026-11-30历史记录（保留证据，不代表当前版本）

项目：`/Users/shangbao666/Desktop/pro/HiHey`，分支`codex/yoga-app`。没有提交或推送。此记录取代早先“平台负责身份和钱包”的实现状态。

## 已实现及部署

- 原平台仅保留Apple内购验单。Apple登录及原型的一键登录最新均由用户明确暂缓，原生Apple登录/关联入口关闭，未启用云端provider；现有邮箱登录与Keychain会话自动恢复保留。邮箱Auth、唯一钻石账本、注册100一次、UTC签到10..80、视频发布50/审核退款、礼物/背包及社区/聊天全部改为Supabase。
- 按用户明确选择，在公司账号Thingtill Org新建 **HiHey**：`izhhhoaxcbgzvtrdzbhw`，新加坡ap-southeast-1，ACTIVE_HEALTHY。
- [Supabase项目](https://supabase.com/dashboard/project/izhhhoaxcbgzvtrdzbhw)。8份迁移、4个Edge函数(app-api/delivery-worker/public-share/admin)已部署；app-api当前为v4。前6份部署映射见supabase-deployment.json；第7份`20261130094434_enable_worker_extensions.sql`启用pg_cron/pg_net，第8份`20261130101718_conversation_remarks.sql`加入成员私有备注。本地第8份文件已对齐云端实际版本号，内容SHA保持一致。
- 首次gift_projection的DDL成功后，MCP自动版本号碰撞导致历史登记失败；核对实际表/函数/RLS/grants后补记该版本，没有重复建表或删除数据。后续部署避免同秒版本和显式事务提前提交。
- iOS工程和web/config.js已接入本项目公开URL/publishable key；没有将service-role或其他服务密钥写入客户端。
- 私有表RLS和service-only RPC，正常Supabase Auth会话验证远端用户+auth.sessions；Realtime使用普通Auth token与非公开schema中的成员权限函数，不需外部身份桥接或导入签名私钥。
- UIKit原生工程：英文导航、受保护页/深链、登录恢复、社区/短视频/真实聊天/课程/资料/钱包。语音/视频通话展示入口按用户本轮要求对所有构建配置开放，打开预览页面；不接RTC、不请求摄像头或麦克风，不存在真实通话或直播。视频预览含自己的展示小窗。无本地持久内容/媒体缓存。

## 当前实际验收结果

- 两个专用邮箱账号均经正常`auth.register`、真实收件和点击确认，再通过`auth.login`/`session.get`。`mailer_autoconfirm=false`，没有绕过邮箱确认；首次100钻奖励已真实生成。当前已有保留的账号、帖子、消息及钱包流水，早期回滚检查后的“0用户/0消息/0流水”不再代表当前数据库。
- 6张Pexels照片及2条短视频已通过真实Storage上传和发布链路；两条视频各扣50钻，并经人工使用canonical后台审核动作处理。签到后owner余额10钻，peer余额100钻。这些是Supabase钻石账本行为，没有发生Apple实付充值。
- 双账号聊天/文字社区验收：首轮有效连续前缀与第三轮合计覆盖执行器的21个唯一检查名称，包含请求/接受、消息读写与幂等、未读/已读、private Realtime、重连、取消订阅、block/unblock和社区互动。第三轮为20通过、0失败、1跳过，summary为`incomplete`；初始request/accept由首轮明确通过记录补足，不能表述为单轮21项全绿。第二轮的传输UUID断言失败及后续验收器修正保留在[证据审核报告](../../.planning/2026-11-30-yoga-app-planning/verification/live-chat-summary.md)。
- 聊天附件另行验收，不计入上述21项：image消息16、内部video_share消息17、video消息18、audio消息19均通过普通API落库并由收方GET返回200；image/video/audio实际媒体Range请求返回206及64字节。内部视频卡片成功不代表外部公开分享已接通。
- 最新44个后端Auth/IAP/API/媒体测试全部通过，0失败/0跳过；后端13个TS严格noEmit检查通过。新增备注权限/隐私和头像版本回归检查；PGlite0.3.14实际执行7份业务迁移、4组事务不变量，测试身份回滚无残留。仅host可用的pg_cron/pg_net迁移明确跳过，不以本地执行替代托管扩展验收。此前真实GoTrue numeric `code=400`覆盖`error_code`的问题已用失败测试复现、修复并部署v2；当前v4保留该修复。
- 托管Auth的英文confirmation/recovery模板均已通过Safari保存，重新加载后与本地模板逐字核对；链接分别为`yoga-community://auth/verify?token_hash=…`和`yoga-community://auth/reset?token_hash=…`。一次真实`auth.forgot`返回429限流，尚未完成原生找回密码的收信、深链、改密及重新登录验收。
- Worker已实际部署调度：Edge `WORKER_SECRET`与Vault配置完成，operations每分钟、cleanup每5分钟；09:50 UTC两任务均出现真实tick，Cron succeeded且worker HTTP200，当时无待处理项。这证明定时调用与worker鉴权执行，不等于已验证实际删除失败恢复或孤儿文件清理。push未启用。
- 本轮已有实际Swift修改和build10 Simulator Debug构建，安装包全13文件哈希与构建产物一致。原生登录/注册模式、密码显隐、两账号退出/切换/重登、重启后Keychain恢复、消息列表及空请求页均已实际检查并截图；资料选择照片/名字保存、私有备注及通话展示页也有本轮证据。未以API结果替代原生运行，未重复注册既有邮箱。后台app-api v4与build10各自绑定本轮快照，逐项构建范围见[本轮验收记录](../../.planning/2026-11-30-yoga-app-planning/verification/auth-chat-ui/README.md)。

## 早期隔离检查与历史边界

- 前6份迁移曾在本地PGlite0.3.14和云端分别执行3组SQL invariants，通过权限/会话撤销/身份、重复充值、50发布原子扣费、审核退款一次、签到、双向赠礼与库存、缺余额全回滚。云端当时事务回滚后无残留；这不是最新真实账号数据的清理结果，也不把该次检查扩大到新增第7份迁移。
- 早期HTTP检查覆盖app.config200、空视频列表200、游客发私信401、伪造Bearer读钱包401；当前已有真实发布内容，空列表仅为当时状态。
- 第8份备注迁移后重新运行安全advisor：0WARN/ERROR、32条INFO是私有业务表RLS开启但无客户端policy的预期拒绝策略。[说明](https://supabase.com/docs/guides/database/database-linter?lint=0008_rls_enabled_no_policy)。原公开SECURITY DEFINER告警已通过第6迁移移至非公开授权schema消除。
- Swift20文件语法解析、plist/entitlements/privacy/pbxproj和web3个JS语法检查曾通过；语法检查本身不等于类型检查/编译/运行。其后的实际Simulator构建记录见下方。
- 独立源码复核未发现阻止当时分工迁移部署的问题；礼物双方按UUID顺序取锁，但没有进行多连接并发压力测试。

## 尚待接入及真实验收

1. 正式SMTP与原生邮箱恢复验收。两个真实邮箱收信确认已成功，托管英文模板已应用；当前仍没有可用于接入的正式SMTP资料，本机授权范围只读查找未发现可用SMTP凭据。一次auth.forgot真实429说明恢复流程仍受限流，不能标记端到端恢复通过。公开Auth设置email=true、确认邮件开启、anonymous=false、Apple=false；Apple登录与原型一键登录继续按用户最新要求暂缓。
2. 内购固定「福禄2组 → FL-HiHey（16491464）」，原七个SKU/价格/数量保留。用户授权直接填写后，已在实际openV3控制台保存版本1：`/hihey/iap/confirm`、10个必填字段别名和平台原有4事件模板；校验通过并重新加载确认。该接口响应体code503明确停用，不是已接通的真实验单服务，也未接入Supabase验单URL。应用列表显示“待购买”，但域名详情显示域名及证书/CDN已完成、等待分发；不能认定未购买。实际无支付HEAD/空JSON POST均返回CloudFront403，正文明确为访问地区限制，不证明全球不可用或Apple验单失败。公开PAY指南声明会执行Apple验单；原生无H5订单支持、实际成功/失败响应、可信交易归属和后续退款事件尚待核对。当前iap.ts是本地提出的严格适配契约，尚未证明符合平台真实响应。完整应用配置已由用户提供，无需重复索取。新增29.99/16800档仍待真实SKU。
3. APNs仍缺可确认归属HiHey的凭据、Apple注册topic/签名及真实设备验证；本机授权范围查找未发现可确认属于HiHey的APNs资料，push未启用。operations/cleanup已定时运行，无需再列为未调度。
4. 正式网页HTTPS托管/CORS、协议/支持地址、运营资料与真实课程内容仍待补齐。云端`iap`及`public`配置为空，外部公开share返回503；内部聊天video_share成功不能替代公开分享。默认Supabase函数域可把HTML改为text/plain，网页未发布到另一个宿主；平台域名后续由用户处理。
5. Apple登录、一键登录及Apple删除时关联授权撤销整体暂缓；正式隐私/账务留存、最终视觉资源/签名资料、第三个已登录非成员的private-channel权限、已订阅channel在block后的即时撤权、实际删除恢复、沙盒购买及APNs真机验收仍未完成。原生两账号切换、双账号普通API聊天与Realtime重连已实际验证，不再整体列为待验收。当前build10及前次Simulator Debug构建均不代表真机签名或发布验证。

目前已有真实注册邮件、双账号聊天、媒体上传/发布、视频发布钻石扣费及签到数据；没有进行Apple实付充值或真实APNs推送。原七档SKU/价格/数量保留，新增29.99/16800档无SKU且未启用。上述通过项不代表完整可上线App。

## 早前客户端补齐记录

- 发布页按真实上传字节显示百分比，单条缓冲并递增更新；区分准备/上传/校验/提交。校验失败重用已传media ID，页面关闭/换号取消并拒绝旧回调，无持久缓存。
- 当时5个修改Swift文件语法解析通过，尚未类型检查/构建/运行；当时41个后端测试重新执行通过。该条仅记录早前快照，后续实际构建、44项测试及第8份迁移以当前章节为准。
- 英文邮件模板与Cron/Vault材料最初只有本地静态/隔离验证；现已完成托管模板应用和operations/cleanup真实定时调用，当前状态见上文。
- 中途直接Apple验单方案因用户平台纠正而停止，未替换运行适配器或创建迁移；Apple授权草稿和通知测试草稿隔离在当前计划目录，未部署。

## 前次实际构建与游客UI预览 / 2026-11-30

- 用户明确授权本轮构建HiHey、运行iOS模拟器和截图，取代此前这一范围内的默认不构建。平台域名等待用户购买，未执行购买或平台配置变更。
- 修复实际编译阻塞：补齐由现有BrandLogo生成的1024×1024无透明AppIcon及AccentColor；四个Swift文件的嵌套异步闭包显式self/异步seek。seek返回后重新检查页面代次和播放器身份。
- 第4次构建成功：HiHey scheme、Debug、iPhone17Pro Simulator（iOS26.0，UDID BD60EEAC-9AD4-4E40-B5B3-EDF4DB996891）、CODE_SIGNING_ALLOWED=NO。安装并启动com.hihey.yogacommunity，实际查看游客首页/社区/消息/个人页及邮箱登录页。该次游客预览未执行注册、邮件、消息、购买或扣费；之后的真实API验收见上文。
- 真实截图位于当前计划的verification/ui-preview/。首页和社区返回空内容状态，消息/个人页要求登录；登录页无Apple入口。截图不是原型稿或填充演示数据，不能据此宣称已验收登录后的聊天、钱包、发布或支付。
- UI尚未按原型高保真还原：首页照片封面/悬浮课程卡、个人背景/插画入口、钱包三列套餐及Continue、聊天黑白气泡等有明确差异；实际iOS26底栏呈浅色悬浮样式，也与原型黑底不同。当前只完成部分结构、功能和配色方向，视觉不能标为完成。
- 构建仍有三类Swift并发警告（录音delegate隔离、exporter的Sendable捕获、播放器deinit隔离），以及无AppIntents依赖的metadata提示。没有升级Swift版本或通过关闭警告掩盖问题。
- 该次记录仅为Simulator Debug构建与游客页面查看，没有Release Archive、真机、多设备或支付/APNs验收。后续API、邮件和worker结果各自绑定实际执行证据，未以UI运行代替后端或支付测试；最新原生登录/聊天验收见下方。**尚未达到上线标准，域名完成也不会自动使所有功能可用。**

## 前次：原生登录与真实聊天修复验收（build5/6）

- 原unsignedSimulator包真实登录后遇Keychain-34018。build5改为正常本地模拟器签名并重新安装，普通邮箱表单登录成功；build6重装重启后无需重新输密码，Keychain会话恢复。未修改会话存储实现，没有明文或内存降级；模拟器生成的标识不等于已确认正式Apple团队。
- 实际发现accepted聊天空banner占满stack，UITableView被挤到不可见。隐藏空banner并让table扩展，build6成功，消息/附件正常显示；深链同步对方名称。原生composer发送20，第二账号API读取并回复21，21真实显示在原生UI。
- 复核期间两个验收账号发生一次真实UI拉黑，服务端按规则拒绝会话；说明后通过正常接口解除，17条既有消息恢复，随后新增20/21。未改数据库绕过拉黑。
- Hosted Auth已启用泄露密码保护，保存后重开确认开启；最新security advisor为0WARN/ERROR、32条预期private-table无policy INFO。
- 实际截图/构建/安装文件校验：[原生验收记录](../../.planning/2026-11-30-yoga-app-planning/verification/live-ui/README.md)。build6运行源码与安装.app全13文件比对一致。App保持登录在Home。尚未完成正式内购、SMTP恢复邮件、APNs、公开网页/协议托管和完整视觉验收。

## 最新：登录、个人资料与聊天展示补齐（build10 / app-api v4）

- 登录/注册页改为统一品牌标题与表单卡片，区分邮箱、密码、确认密码、校验说明与提交状态；保留真实邮箱注册、验证邮件重发、忘记密码及协议入口。密码及确认密码均支持点击显示/隐藏，提交、离开页面和App进入后台时恢复隐藏。busy时禁用重复提交、模式切换和编辑，取消后通过任务与账号代次检查拒绝旧结果。
- 个人主页可由头像或Edit profile进入资料编辑，支持选择照片、编辑名字及简介、字数提示和保存中状态。头像通过真实media.prepare/Storage上传/media.complete，再与名字一起profile.update落库；保存更新当前会话的资料白名单并通知社区和聊天刷新，不更改认证身份。编辑页重新获取头像签名URL，保留用户已选照片和未提交的表单内容。
- 聊天列表及会话顶部显示对方头像和名字；私有备注优先用于自己的会话标题/列表，原公开名字仍保留。备注最长40个Unicode码点、空白清除，仅修改自己的成员记录；不向对方通知，不改变消息/未读或共享排序。已部署后通过5项真实线上备注检查；本地SQL同时覆盖双方独立、清除、超长/类型、游客/外人、停用/拉黑和账号删除清理。备注不会公开到对方资料页。
- API保留稳定avatar_media_id用于判断真正换头像，并为读取签发新URL；列表/聊天头像首次失败后可使用新URL重试，复用时清除旧图片请求，旧账号响应不会写回新账号界面。只在当前页面内显示网络获取的图片，不增加持久媒体缓存。
- 已接受的会话可打开语音/视频通话展示页面，包含对方资料、通话按钮和视频的自己展示小窗；所有配置均保留入口。用户明确只要求展示，未实现拨号、连接、实时摄像或录音，也不为这些展示页申请摄像头/麦克风权限。自身头像通过最新profile.self获取，避免复用过期URL。
- App图标进入后衔接静态LaunchScreen与实际会话恢复的启动态；恢复失败提供重试。消息页补齐未登录、加载、空会话、空请求及网络失败状态；社区缺省页统一图示和操作入口。Apple登录与原型的一键登录按用户本轮明确要求延后，不能把Keychain自动恢复称作新的一键登录能力。
- 修复退出的并发问题：SessionStore单次退出门闩、固定原始token撤销、await后账号代次检查；Settings退出期间禁用交互，仅在预期退出状态下导航。已完成独立复查；build10实际从主账号退出到游客、登录第二账号、退出再登录主账号，并重启验证主账号会话恢复。新注册模式和密码显隐有实际截图，显隐截图仅使用无账号关联的临时文本，不暴露真实密码；并发退出的全部时间交错未进行压力注入。
- 最新验证：44/44 Node边界测试、13个TS严格检查、7份业务迁移及4组本地SQL事务不变量通过；build10 Simulator Debug构建成功，安装包13文件哈希比对一致。未执行Release Archive或正式真机签名，未完成正式SMTP、APNs、IAP验单桥接、协议/支持/公开分享托管及完整原型视觉验收，**不代表整项目完成或达到上线标准**。
