# 04 · 子程序、模块与异常

假设要给日志分析器写一个计数器。调用方交给它一个 HTTP 状态码，它把 `503` 归到 `5xx`，每个分析任务持有自己的计数。先看函数如何接收输入，再看模块怎样公开接口，最后为失败路径写断言。

在仓库根目录运行下面的命令。输出中 `04.1` 至 `04.5` 都应为 `ok`，最后一行为 `1..5`。可对照[本章测试](../examples/04-subs-modules.t)和[计数器模块](../lib/BackendNotes/StatusCount.pm)阅读。

```sh
perl examples/04-subs-modules.t
```

## 04.1 参数别名与局部副本

普通子程序从 `@_` 取得参数。下面两个函数都计算下一次尝试的序号。先令 `my $attempt = 2`，猜猜它们返回后，调用方分别会读到几。[perlsub 的参数传递规则](https://perldoc.perl.org/perlsub)

```perl
sub next_attempt {
    my ($attempt) = @_;
    return ++$attempt;
}

sub bump_in_place {
    ++$_[0];
}
```

`next_attempt($attempt)` 返回 `3`，调用方仍读到 `2`。列表赋值复制了标量值。`bump_in_place($attempt)` 给 `@_` 中的别名赋值，调用方随即读到 `3`。如果参数本身是引用，赋值会复制引用，两处仍可访问同一份数据。[perlref](https://perldoc.perl.org/perlref)

## 04.2 用闭包保存多次调用之间的状态

生成序号时，可以让工厂函数返回一个匿名子程序。返回后，匿名子程序仍能访问创建它的那次调用里的 `my $last_id`。[perlsub 的闭包说明](https://perldoc.perl.org/perlsub#Persistent-Private-Variables)

```perl
sub make_sequence {
    my ($last_id) = @_;
    return sub { return ++$last_id };
}
my $orders = make_sequence(40);
my $jobs   = make_sequence(90);
my @ids = ($orders->(), $jobs->(), $orders->());   # 41, 91, 42
```

两次工厂调用各有自己的计数。第三次取号回到订单序列，因此从 `41` 增至 `42`。这里的序号只在持有该闭包的进程中有效。

## 04.3 模块路径、命名空间与显式导入

模块把 `group_for` 放进 `BackendNotes::StatusCount` 命名空间。用 `use BackendNotes::StatusCount qw(group_for)` 时，Perl 在编译期沿 `@INC` 查找 `BackendNotes/StatusCount.pm`，加载模块并调用其导入逻辑。示例用 `FindBin` 找到测试脚本旁的 `../lib`。模块通过 `Exporter` 的 `@EXPORT_OK` 指定调用方可以按名导入的函数，末尾的 `1;` 给 Perl 5.32 的加载器返回真值。[perlmod](https://perldoc.perl.org/perlmod) · [Exporter](https://perldoc.perl.org/Exporter) · [FindBin](https://perldoc.perl.org/FindBin)

```perl
use BackendNotes::StatusCount qw(group_for);
my $error   = group_for(503);                          # 5xx
my $success = BackendNotes::StatusCount::group_for(204); # 2xx
```

测试同时检查已加载模块表 `%INC` 中的路径，并确认只供对象调用的 `count_for` 没有进入调用方的命名空间。[perlvar 中的 %INC](https://perldoc.perl.org/perlvar#%25INC)

## 04.4 对象把每个任务的状态放在哪里

`BackendNotes::StatusCount->new` 的第一个实参是类名。构造函数用 `bless { counts => {} }, $class` 将新建的哈希关联到这个类，返回其引用。接下来每次调用 `$counter->add(...)`，方法的第一个实参都是该对象。方法内惯用 `my ($self, $status) = @_` 接收它。[perlobj](https://perldoc.perl.org/perlobj)

```perl
my $first  = BackendNotes::StatusCount->new;
my $second = BackendNotes::StatusCount->new;
$first->add(500);
$first->add(503);
my $a = $first->count_for('5xx');   # 2
my $b = $second->count_for('5xx');  # 0
```

两个构造调用各分配一个内部哈希。对外只使用 `add` 和 `count_for`，调用方无需知道哈希中的字段名。

## 04.5 区分正常的零值和异常

刚创建的计数器返回 `0`。如果用这个返回值判断调用成功与否，会把“还没有错误请求”当成失败。将业务结果单独保存，并让 `eval BLOCK` 的最后一个表达式为 `1`。抛出异常时，控制流跳过这个成功标记，错误保存在 `$@`。进入其他可能执行 `eval` 的函数前，应先保存错误。[eval](https://perldoc.perl.org/functions/eval) · [die](https://perldoc.perl.org/functions/die)

```perl
my $counter = BackendNotes::StatusCount->new;
my $count;
my $ok = eval { $count = $counter->count_for('5xx'); 1 }; # $ok = 1, $count = 0
$ok = eval { $counter->add(700); 1 };
my $error = $@;   # expected a status code from 100 to 599
```

`700` 使第二次调用失败。模块先校验输入再变更计数，测试确认发生异常后 `5xx` 仍为 `0`。复习时可把输入改成 `599`，预期 `add` 成功且 `5xx` 增至 `1`。
