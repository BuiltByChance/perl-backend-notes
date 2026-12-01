# 01 · 从请求参数理清标量、作用域与上下文

假设调用方传入批量任务编号 `007`，并显式将重试次数设为 `0`。理解 Perl 如何比较、测试和接收一个值，才能同时保住编号的前导零和调用方的配置。

从仓库根目录运行本章。找到 `01.1` 至 `01.6` 六个具名测试，每组末尾的 `ok` 表示该组通过。[完整示例](../examples/01-language.t)

```sh
perl examples/01-language.t
```

## 01.1 用运算符表达字段语义

标量变量以 `$` 开头，可容纳字符串、数值或引用。编号应按文本比较，`eq` 和 `ne` 能保留前导零的区别。用 `==` 或 `+` 时，Perl 会按数值解释操作数。`.` 用于拼接。双引号会插入变量的值，单引号保留字面的美元符号。[perldata](https://perldoc.perl.org/5.32.1/perldata) · [perlop](https://perldoc.perl.org/5.32.1/perlop)

```perl
my $ticket = '007';
my $same_number = $ticket == 7;    # 真
my $same_id     = $ticket eq '7';  # 假
my $next        = $ticket + 1;     # 8
my $label       = "job-$ticket";   # job-007
my $template    = 'job-$ticket';   # job-$ticket
```

## 01.2 区分数值为零、空文本和缺省值

`defined` 判断标量是否有定义。未初始化的标量为 `undef`。布尔条件会把 `undef`、数值 `0`、字符串 `'0'` 和 `''` 判为假。`'00'` 是真，即使数值化以后等于零。参数默认值取决于接口约定，如果调用方可以传零或空字符串，使用 `//` 可以保留这两个值。[perldata](https://perldoc.perl.org/5.32.1/perldata) · [perlop 的 Logical Defined-Or](https://perldoc.perl.org/5.32.1/perlop#Logical-Defined-Or)

| `$limit` | `defined($limit)` | `$limit // 25` | `$limit \|\| 25` |
| --- | --- | --- | --- |
| `undef` | 假 | `25` | `25` |
| `'0'` | 真 | `'0'` | `25` |
| `''` | 真 | `''` | `25` |

测试 01.2 用 `'0'` 重现了一个接口缺陷。若用 `||` 提供默认值，调用方显式传入的零会变成 25。

## 01.3 用词法作用域隔离临时设置

`my` 声明的变量在所在的词法作用域内可见。内层代码块可以声明同名变量，把请求级超时限制在这一小段处理流程。退出块后，再次读取外层绑定。01.3 保存三次读取结果，依次为 `30, 5, 30`。[perlfunc 的 my](https://perldoc.perl.org/5.32.1/functions/my)

```perl
my $timeout = 30;
my @observed = ($timeout);
{
    my $timeout = 5;
    push @observed, $timeout;
}
push @observed, $timeout;
```

## 01.4 由接收方判断上下文

一次赋值左侧的写法会影响右侧表达式的求值。对数组，标量上下文得到元素数量，列表上下文展开元素。`my ($first)` 左侧是单元素列表，可用它取首项。不同操作也对上下文有各自的约定。例如，`grep` 在标量上下文返回命中数，在列表上下文返回命中项。[perldata 的 Context](https://perldoc.perl.org/5.32.1/perldata#Context) · [grep](https://perldoc.perl.org/5.32.1/functions/grep)

```perl
my @workers = qw(api queue batch);
my $count   = @workers;              # 3
my ($first) = @workers;              # api
my @pair    = @workers[1, 2];        # queue, batch
my $hits    = grep { /a/ } @workers; # 2
my @hits    = grep { /a/ } @workers; # api, batch
```

`qw(...)` 生成按空白分隔的字符串列表。`@workers[1, 2]` 是切片，按指定下标产生两个值。`$workers[1]` 取其中一个元素。[perlop](https://perldoc.perl.org/5.32.1/perlop) · [perldata 的 Slices](https://perldoc.perl.org/5.32.1/perldata#Slices)

## 01.5 按优先级处理一批状态码

一次批处理遇到 `204` 就跳过，遇到服务端错误就记录重试并结束本批。`for` 按输入顺序遍历，`next` 进入下一次迭代，`last` 离开当前循环。`if/elsif/else` 从上到下选择第一个成立的分支，因此先检查 `>= 500`，再检查 `>= 400`。[perlsyn 的 Loop Control](https://perldoc.perl.org/5.32.1/perlsyn#Loop-Control)

| 依次输入 | 本次动作 | 此时已记录 |
| --- | --- | --- |
| `204` | `next` | 空 |
| `404` | 记录拒绝 | `reject` |
| `503` | 记录重试，`last` | `reject, retry` |
| `200` | 循环已结束 | `reject, retry` |

## 01.6 读懂未声明与未初始化的诊断

脚本开头的 `use v5.32` 检查解释器版本，同时启用该版本的特性和词法范围内的 `strict`。如果把已声明的 `$limit` 错写成另一个未声明的变量名，编译时会报错。另一种情况是变量已经声明，但读取时仍是 `undef`。开启 `use warnings` 后，对它做加法会产生 `uninitialized` 警告，计算仍会继续。[use VERSION](https://perldoc.perl.org/5.32.1/functions/use) · [warnings](https://perldoc.perl.org/5.32.1/warnings)

```perl
use v5.32;
use warnings;
my $limit;
my $sum = $limit + 1;  # 得到 1，同时提示使用了未初始化的值
```

01.6 分别捕获了拼错变量名产生的编译错误、空值相加产生的警告，并断言后一种情况的结果为 `1`。第 04 章继续讨论怎样把无效输入作为异常交给调用者。

**合上笔记复述**　给定 `'007'`，比较订单编号与计算下一个序号应各用哪个运算符？将 `my ($first)` 改成 `my $first`，示例中的值会从什么变成什么？回到 01.1 和 01.4 核对。
