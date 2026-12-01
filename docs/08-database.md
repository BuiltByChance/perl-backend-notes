# 08 · 用 DBI 和 SQLite 管理作业

一次派单要同时写入两项作业。假设第二项违反了唯一约束，第一项应该留在队列里吗？本章用两条提交路径回答这个问题，也练习从 Perl 绑定参数、读取结果和区分空值。

DBI 提供数据库接口，DBD::SQLite 提供 SQLite 驱动。首次使用可运行 `cpan DBI DBD::SQLite` 安装这两个模块。随后在仓库根目录运行以下命令。示例连接真实的内存数据库，每次执行都会重建表，五个子测试与下文编号一致。[可执行示例](../examples/08-database.t) · [事务函数](../lib/BackendNotes/Service/Transaction.pm)

```sh
prove -v examples/08-database.t
```

## 08.1 连接、内存库与错误策略

`DBI->connect` 返回数据库句柄 `$dbh`。数据源 `dbi:SQLite:dbname=:memory:` 为这次连接创建私有数据库，关闭连接时释放。`AutoCommit => 1` 让独立写操作自动提交，`RaiseError => 1` 让数据库错误抛出异常，`PrintError => 0` 关闭 DBI 在抛出前的重复警告。[DBI 连接选项](https://metacpan.org/pod/DBI#connect) · [DBD::SQLite 数据源](https://metacpan.org/pod/DBD::SQLite#DESCRIPTION)

```perl
my $dbh = DBI->connect('dbi:SQLite:dbname=:memory:', '', '', {
    AutoCommit => 1, RaiseError => 1, PrintError => 0,
});
```

`08.1` 对同一个数据源建立两个连接，分别创建 `jobs` 表。第一个连接写入 `daily` 后，两次查询分别得到 `['daily']` 和 `[]`。写集成测试时，建表、写入与读取应传递同一个内存库句柄。

## 08.2 准备一次 SQL，逐行绑定参数

`prepare` 得到语句句柄 `$sth`，`execute` 按位置把值绑定到 `?`。占位符用于完整的数据值，SQL 中不加引号。把数据留给驱动处理，作业名可以拥有自己的撇号。绑定 `undef` 写入 SQL `NULL`，绑定 `''` 写入空字符串。[DBI 占位符与绑定](https://metacpan.org/pod/DBI#Placeholders-and-Bind-Values)

```perl
my $sth = $dbh->prepare('INSERT INTO jobs (name, priority, note) VALUES (?, ?, ?)');
$sth->execute("owner's report", 2, undef);
$sth->execute('retry', 1, '');
```

运行 `08.2`，按主键顺序读回两行。第一行的名字完整保留为 `owner's report`，备注为 `undef`。第二行备注为 `''`。这也解释了为什么“尚未填写备注”和“已提交空备注”可以在数据库里分别表示。

## 08.3 查询结果有形状，也有顺序

`selectall_arrayref` 配合 `{ Slice => {} }` 返回哈希引用组成的数组引用，可以用列名访问每行。排序写进 SQL，优先级相同的作业再按唯一的主键排序。`selectrow_hashref` 取第一行，在启用 `RaiseError` 时，无匹配行返回 `undef`，执行错误会抛出异常。[DBI 查询方法](https://metacpan.org/pod/DBI#selectall_arrayref) · [SQLite 排序规则](https://www.sqlite.org/lang_select.html#orderby)

```perl
my $rows = $dbh->selectall_arrayref(
    'SELECT name, priority FROM jobs ORDER BY priority DESC, id ASC', { Slice => {} }
);
my @names = map { $_->{name} } @$rows;
```

`08.3` 依次写入 `mail(1)`、`sync(2)`、`logs(1)`，预期顺序为 `sync, mail, logs`。单行查询中，查 `sync` 的备注得到 `{ note => undef }`，查 `unknown` 得到 `undef`。前者有行，后者没有匹配的作业。

## 08.4 把一批写操作放进事务

`begin_work` 在自动提交开启时进入事务，`commit` 确认整批写入并恢复自动提交。示例函数 `in_transaction($dbh, sub { ... })` 将建立事务、执行回调和提交写在一起。调用者传入开启 `RaiseError` 和 `AutoCommit` 的句柄，在回调里执行 SQL。[DBI 事务方法](https://metacpan.org/pod/DBI#begin_work) · [DBD::SQLite 事务行为](https://metacpan.org/pod/DBD::SQLite#Transactions)

```perl
in_transaction($dbh, sub {
    $sth->execute('dispatch', 2, undef);
    $sth->execute('notify',   1, undef);
});
```

`08.4` 在回调中观察到 `AutoCommit` 为假。回调返回且提交成功后，能依次读到 `dispatch` 和 `notify`，`AutoCommit` 恢复为真。

## 08.5 用失败路径验证原子性

`jobs.name` 上的 `UNIQUE` 约束负责拒绝重复作业。事务函数将业务回调和 `commit` 放在同一个 `eval` 中，并立即保存 `$@`。失败时调用 `rollback`，然后将原始错误传给调用者。若回滚本身也失败，函数同时报告两次错误。事务的开始位于该 `eval` 之前，这样一次未能开始的新事务不会回滚别人的操作。[SQLite 唯一约束](https://www.sqlite.org/lang_createtable.html#uniqueconst) · [DBI 回滚](https://metacpan.org/pod/DBI#rollback)

| `08.5` 的步骤 | 预期状态 |
| --- | --- |
| 单独写入 `dispatch` | 已自动提交 |
| 在事务中写入 `notify`，再写第二个 `dispatch` | 后一次写入产生唯一约束错误 |
| 函数回滚，调用者捕获异常后查询 | 仅有原先的 `dispatch` |
| 开启下一次事务，仅写入 `notify` | 成功，得到 `dispatch, notify` |

试着预测去掉事务包装的结果。若让这两次写入都自动提交，重复作业报错后队列里会有哪些作业？`08.1` 的自动提交行为和 `08.5` 回滚后的查询结果给出了判断依据。
