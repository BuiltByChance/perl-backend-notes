# 09 · 把重复投递的访问事件写进 SQLite

网关交给你一个按行分隔的 JSON 文件。它可能重复投递同一个请求，也可能在批次中间写出一行坏数据。运营要看各 HTTP 状态码的请求数。如果四行里有两个相同的请求 ID，连续导入两遍，报表里应该有多少条？

本章把第 03 章的字节边界、第 05 章的文件读取、第 07 章的 JSON 和第 08 章的事务组合成一个可运行的命令。读代码时可以同时打开[导入脚本](../bin/import-events.pl)、[四行输入](../fixtures/access.ndjson)和[三个端到端测试](../examples/09-import.t)。

## 09.1 从四行输入得到三条请求

在仓库根目录运行。首次练习请选择尚未使用的数据库文件名，第二次练习保留同一个文件。

```sh
perl bin/import-events.pl fixtures/access.ndjson demo.sqlite
```

```json
{"by_status":{"200":2,"503":1},"inserted":3}
```

`req-a` 出现两次，`req-b` 和 `req-c` 各出现一次。`inserted` 统计本次新写入的行，`by_status` 统计数据库里所有已提交的请求。样例逐行读取原始字节，交给 `decode_json` 做 UTF-8 解码和 JSON 解析。每行都应是一个对象。`id` 以 `req-` 开头，`status` 接受值在 100 至 599 之间且字符串化后为三位数字的标量。协议允许 `200` 和 `"200"`，入库前统一转成整数。[JSON::PP 的 decode_json](https://perldoc.perl.org/JSON::PP#decode_json)

报表用 `GROUP BY status` 配合 `COUNT(*)`。测试解码输出后比较状态码与计数，显示时再用 `canonical` 稳定 JSON 键序。对应测试 `09.1`。[SQLite 聚合函数](https://sqlite.org/lang_aggfunc.html)

## 09.2 让重试得到相同的业务结果

再执行一次同样的命令。数据库里还有三条请求，本次新增为零。

```json
{"by_status":{"200":2,"503":1},"inserted":0}
```

去重以数据库主键 `id` 为准。执行同一条带绑定参数的语句，SQLite 在主键冲突时跳过本次插入。即使两次投递对 `req-a` 报出不同的状态码，也保留第一次成功提交的值。测试 `09.2` 分别重放整个文件、再单独投递一个状态码为 404 的 `req-a`，两次都验证了上述报表。[SQLite UPSERT](https://www.sqlite.org/lang_upsert.html)

```sql
INSERT INTO access_event (id, status) VALUES (?, ?)
ON CONFLICT(id) DO NOTHING
```

## 09.3 坏数据只回滚本批

先保留前两步的数据库。把以下两行保存成 UTF-8 无 BOM 的 `bad.ndjson`，然后运行 `perl bin/import-events.pl bad.ndjson demo.sqlite`。

```text
{"id":"req-new","status":404}
{"id":"req-x","status":true}
```

预期进程以非零状态退出，在标准错误中指出 `line 2: invalid status`。第一行虽然已经执行过 `INSERT`，也随着这一批回滚。再次导入原来的四行样本，报表仍是 `{"by_status":{"200":2,"503":1},"inserted":0}`。测试 `09.3` 还会让第二行分别触发 JSON 语法、顶层类型和 ID 校验错误，最后用空批次读取累计结果。[DBI 的 begin_work](https://metacpan.org/pod/DBI#begin_work)

```sh
prove -lv examples/09-import.t
```

**回忆题**　为什么不能用输入行数作为成功写入数？在这个输入里，第 3 行与第 1 行共用主键。只有三次插入对表产生了实际影响。若第 4 行导致批次回滚，则本批对表的最终影响为零。
