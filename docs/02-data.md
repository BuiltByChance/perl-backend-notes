# 02 · 用数组、哈希与引用整理任务队列

一条任务有编号、耗时和状态。接收批量任务时，数组保存输入顺序，哈希表达一条记录的具名字段，引用让记录、标签和队列逐层嵌套。

从仓库根目录运行本章。输出包含 `02.1` 至 `02.5`，全部通过时最后一行为 `1..5`。[完整示例](../examples/02-data.t)

```sh
perl examples/02-data.t
```

## 02.1 用数组表达顺序

`@queue` 表示整个数组。下标从零开始，取单个元素时写 `$queue[0]`，`$queue[-1]` 指向末项。用 `push` 从尾部入队，用 `shift` 取走首项，就能表达先进先出的本地队列。[perldata](https://perldoc.perl.org/5.32.1/perldata) · [push](https://perldoc.perl.org/5.32.1/functions/push) · [shift](https://perldoc.perl.org/5.32.1/functions/shift)

```perl
my @queue = qw(job-A job-B);
push @queue, 'job-C';
my $newest = $queue[-1];   # job-C
my $next = shift @queue;   # job-A。队列余下 job-B、job-C
```

## 02.2 用哈希表示可选字段

`%limits` 表示整个哈希，`$limits{api}` 表示一个键对应的值。用 `exists` 区分缺失字段与显式传入 `undef` 的字段，随后用 `defined` 判断值。需要稳定展示键名时，显式使用 `sort keys %limits`。`delete` 移除键后，`exists` 返回假。[exists](https://perldoc.perl.org/5.32.1/functions/exists) · [keys](https://perldoc.perl.org/5.32.1/functions/keys) · [delete](https://perldoc.perl.org/5.32.1/functions/delete)

给定 `my %limits = (api => 0, batch => undef)`，02.2 核对三种常见输入。

| 键 | `exists` | `defined` | 对接口的含义 |
| --- | --- | --- | --- |
| `api` | 真 | 真 | 显式指定零 |
| `batch` | 真 | 假 | 显式提供空值 |
| `web` | 假 | 假 | 省略字段 |

## 02.3 识别浅拷贝中的共享数据

`\@jobs` 返回数组引用。`[]` 和 `{}` 分别创建匿名数组和匿名哈希的引用。`$jobs_ref->[0]{id}` 先沿引用取第一条记录，再取编号。赋值 `my %copy = %{ $jobs[0] }` 会复制第一层键值。若某个值是引用，两个键仍指向同一份嵌套数据。[perlref 的 Making References](https://perldoc.perl.org/5.32.1/perlref#Making-References) · [perlref 的 Using References](https://perldoc.perl.org/5.32.1/perlref#Using-References)

```perl
my @jobs = ({ id => 'A', tags => ['slow'] });
my $jobs_ref = \@jobs;
$jobs_ref->[0]{id} = 'B';                # 原记录 id 变为 B
my %copy = %{ $jobs[0] };
$copy{id} = 'C';                         # 原记录 id 仍为 B
push @{ $copy{tags} }, 'red';            # 两边都能看到 slow、red
$copy{tags} = [ @{ $copy{tags} } ];      # 复制这组字符串
push @{ $copy{tags} }, 'solo';           # 只有副本能看到 solo
```

为响应视图添加标签时，应先确定嵌套数组的所有者。本例的标签都是普通字符串，所以复制这一层就足够。如果标签本身还有子结构，就要继续考虑其引用关系。

## 02.4 筛选、排序，再取字段

`grep` 的块读取当前元素 `$_`，条件为真时保留该元素。`sort` 把待比较项放到 `$a` 和 `$b`，耗时用 `<=>` 按数值比较。相同耗时得到零，再以 `cmp` 按文本编号排序。`map` 将排好的记录转换成调用方需要的编号列表。[grep](https://perldoc.perl.org/5.32.1/functions/grep) · [sort](https://perldoc.perl.org/5.32.1/functions/sort) · [map](https://perldoc.perl.org/5.32.1/functions/map)

```perl
my @ready = grep { $_->{status} eq 'ready' } @jobs;
my @by_cost = sort { $a->{ms} <=> $b->{ms} || $a->{id} cmp $b->{id} } @ready;
my @ids = map { $_->{id} } @by_cost;
```

02.4 的输入顺序为 A（10 毫秒）、B（2 毫秒）、C（1 毫秒，已完成）、D（2 毫秒）。预期编号为 `B, D, A`。试把 `<=>` 改成 `cmp`，观察排序断言如何指出 `10` 和 `2` 的次序变化。

## 02.5 按服务累加指标

把服务名当作哈希键。首次见到服务时，`//=` 为该服务创建新的计数记录，后续事件取回同一条记录。`$bucket` 持有这条记录的引用，因此修改计数和累计耗时都会反映在 `%totals` 中。[perlop 的 Assignment Operators](https://perldoc.perl.org/5.32.1/perlop#Assignment-Operators) · [perlref](https://perldoc.perl.org/5.32.1/perlref)

```perl
my %totals;
for my $event (@events) {
    my $service = $event->{service};
    my $bucket = ($totals{$service} //= { count => 0, ms => 0 });
    $bucket->{count}++;
    $bucket->{ms} += $event->{ms};
}
```

给定 `api/5`、`queue/8`、`api/7` 三条事件，02.5 检查 `api` 共 2 次、12 毫秒，`queue` 共 1 次、8 毫秒。把相同的哈希引用提前放在循环外并赋给两个服务，会让它们共享计数。

**合上笔记复述**　请求中一个字段可能缺失、可能显式为空、也可能为零，哪两种判断可以还原这三种状态？浅拷贝任务后，为什么给副本追加标签有时也会改到原任务？用 02.2 和 02.3 的输入走一遍。
