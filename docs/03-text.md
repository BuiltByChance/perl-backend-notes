# 03 · 用正则解析路由与日志，处理 UTF-8 边界

订单编号、日志记录和 HTTP 正文都是文本处理的输入，但它们的边界不同。编号要求整串符合规则，日志要保留空字段，正文要先明确字符编码。

从仓库根目录运行本章。`03.1` 至 `03.5` 分别验证这几类输入，包括带换行的路径和截断的 UTF-8 数据。[完整示例](../examples/03-text.t)

```sh
perl examples/03-text.t
```

## 03.1 匹配完整路由并保留订单编号

`qr{...}` 把模式存入变量，`=~` 将模式应用于左侧字符串。`\A` 和 `\z` 分别锚定整个字符串的开始和绝对末尾。`[0-9]+` 限定至少一个 ASCII 数字。`(?<id>...)` 命名捕获组，匹配成功后立即从 `$+{id}` 取值，保留编号中的前导零。[perlre](https://perldoc.perl.org/5.32.1/perlre) · [perlop 的正则运算符](https://perldoc.perl.org/5.32.1/perlop#Regexp-Quote-Like-Operators)

```perl
my $route = qr{\A/orders/(?<id>[0-9]+)\z};
my $path = '/orders/007';
my $id = $path =~ $route ? $+{id} : undef;  # '007'
```

03.1 还检查三个反例。`/orders/7extra` 有多余后缀，`"/orders/7\n"` 有换行，`/orders/٧` 的末位是阿拉伯－印度数字 U+0667。三者都应匹配失败。如果协议需要限定 ASCII，像这里一样直接写明字符范围。

## 03.2 一次收集多次匹配，生成日志摘要

在列表上下文中，`/g` 继续向后查找。模式带捕获组时，返回各次捕获的内容。`s///g` 替换全部匹配，加入 `r` 会返回修改后的副本。用于同一行既要提取编号又要生成摘要的场景。[perlop 的正则运算符](https://perldoc.perl.org/5.32.1/perlop#Regexp-Quote-Like-Operators)

```perl
my $line = 'id=7 ms=12 id=9 id=70';
my @ids = ($line =~ /\bid=([0-9]+)\b/g);       # '7', '9', '70'
my $summary = $line =~ s/\bid=[0-9]+\b/id=*/gr; # id=* ms=12 id=* id=*
```

03.2 同时验证原始 `$line` 保留三个编号。这里的记录格式约定字段由空格分隔、值为数字。

## 03.3 保留尾部空列

一个简化的制表符日志依次存放请求编号、状态和备注，字段内部不能有制表符。行末恰好是分隔符，表示备注字段存在且为空。默认的 `split` 会丢掉尾部空字段，负数上限保留这些字段。`join` 在相邻字段间插入分隔符。[split](https://perldoc.perl.org/5.32.1/functions/split) · [join](https://perldoc.perl.org/5.32.1/functions/join)

```perl
my $row = "A\t200\t";
my @default = split /\t/, $row;       # 'A', '200'
my @fields  = split /\t/, $row, -1;   # 'A', '200', ''
my $summary = join '|', @fields;      # A|200|
```

## 03.4 选择长度的单位

当输入声明为 UTF-8，先把原始字节解码为字符，再按字符处理。要计算传输长度或写回原始字节出口时，把字符编码为 UTF-8 后计数。`length` 对解码后的字符串统计码点，对此处的字节串统计字节数。用户看到的一个字形还可能由多个码点组成。[Encode](https://perldoc.perl.org/5.32.1/Encode) · [length](https://perldoc.perl.org/5.32.1/functions/length) · [perlunicode](https://perldoc.perl.org/5.32.1/perlunicode)

```perl
use Encode qw(decode encode FB_CROAK LEAVE_SRC);
my $wire = pack('H*', 'e4b8ad41');  # 与终端编码无关的固定输入
my $check = FB_CROAK | LEAVE_SRC;
my $text = decode('UTF-8', $wire, $check);
my $out  = encode('UTF-8', $text, $check);
```

03.4 断言 `length($wire)` 为 4，`length($text)` 为 2。解码后的内容是「中A」，其第一个码点是「中」。`unpack('H*', $out)` 得到原来的 `e4b8ad41`。处理 HTTP 正文时，对最终输出字节串取长度，才能得到对应的字节数。

## 03.5 让损坏的 UTF-8 在入口处报错

UTF-8 的「中」占三个字节 `e4 b8 ad`。若只收到 `e4 b8` 就结束数据，`FB_CROAK` 会让解码器抛出异常。`eval { ...; 1 }` 只在解码成功时返回真。紧接着保存 `$@` 可读取失败信息。`LEAVE_SRC` 要求检查编码时保留原始输入。[Encode 的错误处理](https://perldoc.perl.org/5.32.1/Encode#Handling-Malformed-Data) · [Encode 的 LEAVE_SRC](https://perldoc.perl.org/5.32.1/Encode#LEAVE_SRC)

```perl
my $truncated = pack('H*', 'e4b8');
my $ok = eval { decode('UTF-8', $truncated, FB_CROAK | LEAVE_SRC); 1 };
my $error = $@;
```

03.5 断言解码失败、错误消息非空，且输入仍为 `e4b8`。此例将整个正文一次性交给解码器。真实流式读取时，一次读取也可能刚好结束在字符中间，需要等后续字节或流结束后再判定截断。

**合上笔记复述**　`"/orders/7\n"` 为什么失败？空备注如何在分隔后保留？「中A」的字符数和 UTF-8 字节数各是多少？对照 03.1、03.3、03.4 的断言作答。
