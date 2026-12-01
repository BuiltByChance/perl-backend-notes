# 后端开发者的 Perl 复习笔记

当配置值是字符串 `"0"`，默认值会不会覆盖它？当一个请求重试两次，数据库里应该有几行？这套笔记从这类后端问题出发。全书共 9 章，43 个知识点各自对应一组同编号的测试。先预测结果，再运行 Perl 程序，对照断言和官方文档检查自己的理解。

## 五分钟跑通第一个例子

需要 **Perl 5.32 或更高版本**。用 `perl -v` 检查版本。Windows 可使用 Strawberry Perl。Linux 或 macOS 可使用提供 `perl`、`perldoc`、`prove` 的完整 Perl 环境。[Perl 下载入口](https://www.perl.org/get.html) · [Strawberry Perl](https://strawberryperl.com/)

```sh
git clone https://github.com/BuiltByChance/perl-backend-notes.git
cd perl-backend-notes
perl -v
prove -lv examples/01-language.t
```

看到 `Result: PASS` 即为通过。`-v` 展开各条断言，`-l` 将仓库的 `lib` 加入模块搜索路径。也可以直接运行 `perl -Ilib examples/01-language.t` 阅读原始测试输出。第 01–07 章只使用 Perl 核心模块。[prove 手册](https://perldoc.perl.org/prove)

## 复习地图

| 章 | 读完能回答的问题 | 可运行示例 |
| --- | --- | --- |
| [01 · 标量、作用域与上下文](docs/01-language.md) | 为什么 `"0"` 会进入假分支，而 `//` 仍会保留它？ | [01-language.t](examples/01-language.t) |
| [02 · 数组、哈希与引用](docs/02-data.md) | 怎样区分缺失字段和空值？修改嵌套结构会影响谁？ | [02-data.t](examples/02-data.t) |
| [03 · 正则与 UTF-8](docs/03-text.md) | 如何匹配完整字段，又该在哪一步把字节解码成字符？ | [03-text.t](examples/03-text.t) |
| [04 · 子程序、模块与对象](docs/04-subs-modules.md) | 怎样封装行为、传递参数，并让调用者识别异常？ | [04-subs-modules.t](examples/04-subs-modules.t) |
| [05 · 文件与命令行](docs/05-io-cli.md) | 如何让脚本读写文件，并把失败反馈给调用进程？ | [05-io-cli.t](examples/05-io-cli.t) |
| [06 · 测试、依赖与调试](docs/06-testing.md) | 如何把一次故障变成可重复执行的回归检查？ | [06-testing.t](examples/06-testing.t) |
| [07 · JSON 与 HTTP 接口](docs/07-json-http.md) | 怎样检验请求体并在本地验证响应状态、头和正文？ | [07-json-http.t](examples/07-json-http.t) |
| [08 · DBI 与 SQLite](docs/08-database.md) | 如何绑定参数、读取查询结果，并在出错时回滚？ | [08-database.t](examples/08-database.t) |
| [09 · 访问事件导入实战](docs/09-import.md) | 重复投递和批次中途失败时，如何保持报表正确？ | [09-import.t](examples/09-import.t) |

**按任务选读。** 维护已有 Perl 服务时，从 01、02、04 入手，先弄清表达式的上下文和共享引用。写日志工具时，从 03、05 转到 09。维护接口时，把 06、07、08 连起来读，再用 09 验证批次的失败路径。每次复习可以先遮住预期结果，说出输入、返回值和副作用，再运行本章测试。

## 安装数据库依赖并运行全套

第 08、09 章在本地使用 SQLite。`DBI` 提供数据库接口，`DBD::SQLite` 提供驱动。下面的检查成功时没有输出，可以直接运行全套。若缺少模块或版本太低，用已有的 `cpanm` 按 [cpanfile](cpanfile) 安装依赖，或用 Perl 自带的 `cpan` 安装两项模块。[DBI](https://metacpan.org/pod/DBI) · [DBD::SQLite](https://metacpan.org/pod/DBD::SQLite) · [cpanfile](https://metacpan.org/pod/cpanfile)

```sh
perl -e "use DBI 1.643 (); use DBD::SQLite 1.66 ()"
```

```sh
cpanm --installdeps .
```

使用 `cpan` 时，对应命令为 `cpan DBI DBD::SQLite`。安装完成后，从仓库根目录运行全部示例。

```sh
prove -lr examples
```

依赖就绪后，所有示例都可以离线运行。HTTP 测试直接调用 PSGI 应用，数据库测试使用内存库或临时文件。仓库也在 Linux 上使用 Perl 5.32 和 5.42 自动运行同一套测试。[查看持续集成结果](https://github.com/BuiltByChance/perl-backend-notes/actions/workflows/examples.yml)

第 09 章另外提供一个可手动反复运行的命令，会在指定位置创建或复用数据库。

```sh
perl bin/import-events.pl fixtures/access.ndjson demo.sqlite
```

使用新的数据库文件第一次导入会新增 **3** 条记录，其中 **2** 条状态为 200、**1** 条为 503。原样再跑一次，新增变成 **0**，累计计数不变。

## 查阅原文

语言语义以各章标出的 Perl 官方手册为准，CPAN 模块引用其维护者发布的 POD，HTTP 与 SQLite 引用相应规范和项目手册。对照本机版本时，可以运行 `perldoc perldata`、`perldoc -f open` 或 `perldoc DBI`。在线也可以选定 Perl 版本。[Perl 文档目录](https://perldoc.perl.org/perl) · [Perl 5.32.1 入门手册](https://perldoc.perl.org/5.32.1/perlintro)
