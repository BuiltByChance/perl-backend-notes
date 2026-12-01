# 06 · 测试、依赖与调试

计数器通过了一次手动运行，还需要确定边界输入、状态隔离和部署环境。打开[本章测试](../examples/06-testing.t)，先预测每组断言，再用以下命令查看每个用例。五个编号子测试应全部通过，`prove` 的汇总应为 `Result: PASS`。

```sh
perl examples/06-testing.t
prove -v examples/06-testing.t
```

## 06.1 用表驱动测试描述输入边界

`is` 比较标量，`is_deeply` 递归比较嵌套结构，`like` 匹配诊断文本。给每个断言写上业务含义，出错时能直接看出哪个输入偏离了预期。一个 `subtest` 把多条断言作为一个有名字的测试向外报告，`done_testing` 在结束时报告计划数量。直接执行脚本可看到 TAP 的 `ok` 和 `1..N`，`prove` 会解析并汇总结果。[Test::More](https://perldoc.perl.org/Test::More) · [prove](https://perldoc.perl.org/prove)

```perl
for my $case ([100, '1xx'], [199, '1xx'], [200, '2xx'], [599, '5xx']) {
    my ($input, $expected) = @$case;
    is(group_for($input), $expected, "group $input");
}
```

这里覆盖下限、跨组前后的两个值、上限。再用 `99`、`600`、空字符串和 `undef` 检查错误路径。记录 `200, 503, 201` 后，把两个分组读回成哈希，预期为 `{'2xx' => 2, '5xx' => 1}`。`is_deeply` 可以直接检查它，哈希遍历顺序不会影响断言。

## 06.2 用内存句柄隔离输入与状态

当业务逻辑依赖文件句柄时，可用一个标量充当输入流。相同的读取函数既能处理真实日志，又能在测试中读取两三行字符串。每个用例重新创建句柄和计数器，前一个用例读到文件末尾、累积了多少事件，都不会影响下一个。[open 的内存文件说明](https://perldoc.perl.org/functions/open)

```perl
my $input = "404\n";
open my $fh, '<', \$input or die "open scalar: $!";
my $counter = BackendNotes::StatusCount->from_handle($fh);
is($counter->count_for('4xx'), 1, 'one client error');
```

测试依次读取 `"404\n"`、`"200\n"`、空字符串，得到 `4xx` 计数 `1, 0, 0`。命令行的文件路径、标准流和退出码则由[第 05 章的进程测试](../examples/05-io-cli.t)覆盖。

## 06.3 区分 Perl 随附模块与项目依赖

移植服务时，先查模块是否随目标 Perl 版本发布，再检查当前解释器能否实际加载它。`Module::CoreList` 给出第一个答案。下面用 `undef` 表示对模块版本无最低要求，用 `5.032000` 指定 Perl 5.32.0，查询不会受到本机额外安装模块的影响。[Module::CoreList](https://perldoc.perl.org/Module::CoreList)

```perl
use Module::CoreList ();
my $ships_tests = Module::CoreList::is_core('Test::More', undef, 5.032000); # 真
my $ships_dbi   = Module::CoreList::is_core('DBI',        undef, 5.032000); # 假
```

测试还验证 `Getopt::Long` 与 `File::Temp` 随该版本发布。第二个问题可用部署时实际调用的解释器现场验证。下行会尝试加载 `Test::More`，成功时打印 `loaded`，加载失败时会在编译阶段报告缺少的文件及搜索目录。[perlrun 的 -M 选项](https://perldoc.perl.org/perlrun)

```sh
perl -MTest::More -e "print qq(loaded\n)"
```

## 06.4 用 perl -c 区分编译和运行阶段

`perl -c bin/status-count.pl` 执行语法检查，成功时报告 `syntax OK`。检查会加载 `use` 指定的模块，并执行编译期代码，例如 `BEGIN`，因此加载依赖失败也能在这一步发现。[perlrun 的 -c 选项](https://perldoc.perl.org/perlrun#-c)

```perl
BEGIN { warn "compile phase\n" }
die "runtime reached\n";
```

子测试将这两行写入临时脚本，通过正在运行测试的同一个 Perl（`$^X`）启动 `-c`。诊断中应出现 `compile phase`，退出码应为 `0`。常规语句中的 `die` 留到运行期，诊断中不会出现 `runtime reached`。

## 06.5 展开嵌套记录，验证访问路径

假设状态码分类器收到 `undef`。断点处先检查整个事件再定位字段。对于 `{ request => { status => 503 }, attempt => 2 }`，状态码在 `$event->{request}{status}`。`Data::Dumper` 可以展开结构，`Sortkeys(1)` 让哈希按键输出，方便比较两次观察值。本章断言展开结果包含 `attempt` 和 `request` 内的 `status`，再用访问路径取出 `503`，分类结果应为 `5xx`。[Data::Dumper](https://perldoc.perl.org/Data::Dumper)

```perl
my $event = { request => { status => 503 }, attempt => 2 };
my $dump = Data::Dumper->new([$event])->Terse(1)->Sortkeys(1)->Dump;
my $group = group_for($event->{request}{status});   # 5xx
```

要确认函数实际收到的值，可从仓库根目录单步检查一次调用。[perldebtut](https://perldoc.perl.org/perldebtut)

```sh
perl -Ilib -d -MBackendNotes::StatusCount=group_for -e "print group_for(503), qq(\n)"
```

在调试提示符依次输入以下指令。第一次 `c` 会停在分类函数入口。`x $_[0]` 会显示第一个参数 `503`。再次继续，让脚本打印 `5xx`，然后退出调试器。

```text
b BackendNotes::StatusCount::group_for
c
x $_[0]
c
q
```
