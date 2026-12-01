# 05 · 文件、标准流与命令行

运维脚本收到一份每行一个 HTTP 状态码的日志，要把某一类状态码的条数交给下一个程序。它需要读文件或标准输入、接收筛选参数，并在数据有误时指出具体行号。本章的[命令行程序](../bin/status-count.pl)复用上一章的计数器，[配套测试](../examples/05-io-cli.t)会实际启动该程序。

在仓库根目录运行以下命令。输出中应有 `05.1` 至 `05.4` 四个通过的子测试，结尾为 `1..4`。

```sh
perl examples/05-io-cli.t
```

## 05.1 三参数 open、文件句柄与关闭

`open my $fh, '<:raw', $path` 将句柄、打开模式、文件名分开传入。这里的路径可以包含空格。`my` 将句柄限制在当前作用域，`:raw` 保留原始字节。测试用 `File::Temp` 创建临时目录，再用 `File::Spec->catfile` 拼出当前系统的路径。[perlopentut](https://perldoc.perl.org/perlopentut) · [File::Temp](https://perldoc.perl.org/File::Temp) · [File::Spec](https://perldoc.perl.org/File::Spec)

```perl
open my $fh, '>:raw', $path or die "open $path: $!";
print {$fh} "200\r\n503\n500" or die "write $path: $!";
close $fh or die "close $path: $!";
```

`>` 会截断已有文件，因此示例只写入新建的临时目录。缓冲写入的错误可能在关闭时才报告，检查 `print` 和 `close` 的返回值可以定位失败阶段。重新以 `<:raw` 读取后应得到完全相同的 12 个字节。测试中的 `local $/` 只在读取这份小样本的块内生效。[open](https://perldoc.perl.org/functions/open) · [close](https://perldoc.perl.org/functions/close) · [perlvar](https://perldoc.perl.org/perlvar)

## 05.2 流式读取、行结束符与文件末尾

默认的 `readline $fh` 在标量上下文中取一条记录，到达文件末尾时返回 `undef`。对上面 12 字节的样本，第一次读到 `"200\r\n"`，第二次读到 `"503\n"`，第三次仍会读到 `"500"`。用 `defined` 检查是否读到记录，能保留内容为 `"0"` 的末行，让校验器报告它是非法状态码。[readline](https://perldoc.perl.org/functions/readline)

```perl
while (defined(my $line = readline $fh)) {
    $line =~ s/\r?\n\z//;
    $counter->add($line);
}
die "read input: $!\n" if $fh->error;
```

正则只去除末尾的 LF 或 CRLF，额外空格和空行会进入校验逻辑。循环后检查句柄的错误标志，以便报告底层读取失败。样本得到 `2xx = 1`、`5xx = 2`，空文件得到 `5xx = 0`。处理大文件时，内存主要取决于最长的一行和分组计数的大小。[IO::Handle](https://perldoc.perl.org/IO::Handle)

## 05.3 从选项和标准输入接收数据

`GetOptions('file=s' => \$path, 'class=s' => \$group)` 从 `@ARGV` 解析需要字符串值的选项。程序默认查询 `5xx`，还会检查未消费的实参和分组范围。省略 `--file` 时使用 `STDIN`。指定路径时打开该文件，两种输入都交给 `from_handle`。[Getopt::Long](https://perldoc.perl.org/Getopt::Long)

以下管道可在 PowerShell 和 POSIX shell 中运行。第一行写出三个状态码，经管道传给计数器，最终输出 `2`。第二行把筛选条件换成 `2xx`，输出 `1`。

```sh
perl -e "print qq(200\n503\n500\n)" | perl bin/status-count.pl
perl -e "print qq(200\n503\n500\n)" | perl bin/status-count.pl --class 2xx
```

测试还会把同样三条记录放到文件名含空格的路径中，按独立参数传入 `--file`、路径、`--class`、`2xx`，断言子进程退出码为 `0`，标准输出只有一行 `1`。

## 05.4 为调用方定义退出码和错误输出

标准输出承载可消费的结果，标准错误承载诊断。程序读完整个输入后才打印计数，因此中途遇错也不会发出部分结果。测试捕获两个流和退出码，验证这份 CLI 约定。[perlrun](https://perldoc.perl.org/perlrun) · [exit](https://perldoc.perl.org/functions/exit)

| 输入或调用 | 标准输出 | 标准错误的特征 | 退出码 |
| --- | --- | --- | ---: |
| 标准输入为 `404\nbad\n` | 空 | 包含 `line 2: expected a status code` | 1 |
| 参数为 `--class 9xx` | 空 | 包含 `usage:` | 2 |
| `--file` 指定缺失文件 | 空 | 包含 `open` 和文件名 | 1 |

用下面的命令复现第一行。结束后在 PowerShell 查看 `$LASTEXITCODE`，在 POSIX shell 中运行 `echo $?`，都应得到 `1`。

```sh
perl -e "print qq(404\nbad\n)" | perl bin/status-count.pl
```
