# 本轮已完成的隔离SQL验证记录

独立实施代理执行，工具输出chunk_id `ad369c`，exit_code0。原日志只有工具输出，未在当时另存文件；此文是证据摘要，不是重新执行的日志。根任务按用户要求未重复运行已通过套件。

```sh
PGLITE_MODULE=/private/tmp/hihey-pglite/package/dist/index.js \
SQL_TEST_FILES=ugc_moderation_invariants.sql \
/Applications/ChatGPT.app/Contents/Resources/cua_node/bin/node scripts/verify_sql.mjs
```

关键实际输出：

```text
Migration applied locally: 20261201094030_ugc_moderation_and_reports.sql
Passed targeted SQL suite: ugc_moderation_invariants.sql
Verified no test identities remained. Host Storage/Realtime/APNs integrations were not exercised.
```

断言统计来源：`supabase/tests/ugc_moderation_invariants.sql`内32处`perform pg_temp.ugc_check(...)`和37处`perform pg_temp.ugc_denied(...)`。完整迁移链使用真实业务SQL，service_role调用，全部回滚。Host-only扩展明确未在PGlite模拟。云端新接口的独立实际验证见`live-checks.json`。
