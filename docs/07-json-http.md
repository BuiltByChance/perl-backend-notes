# 07 · JSON 与 HTTP

一个调度器要问工作进程能否接单。约定 `POST /availability` 接收 `{"state":"idle","paused":false}`，返回 `200` 和 `{"available":true}`。沿着这个请求，可以逐层检查网络字节、Perl 数据结构、业务规则和 HTTP 响应。

从仓库根目录运行以下命令。五个子测试与下文编号一致。测试把内存文件句柄传给 PSGI 应用，直接检查应用产生的响应，没有端口或外部服务依赖。[可执行示例](../examples/07-json-http.t) · [应用实现](../lib/BackendNotes/Service/Availability.pm)

```sh
prove -v examples/07-json-http.t
```

## 07.1 先确定拿到的是字节还是字符

`encode_json` 把 Perl 数据结构转换成 UTF-8 字节。`decode_json` 接收这些字节并还原数据结构。业务层可以按字符处理名字，HTTP 层按编码后的字节计算长度。JSON 对象中的 `null` 变成 `undef`，键依然存在。缺失的键要用 `exists` 判断。JSON 布尔值可用 `JSON::PP::is_bool` 检查。[JSON::PP 数据转换](https://perldoc.perl.org/JSON::PP#MAPPING)

```perl
use JSON::PP qw(encode_json decode_json);
my $bytes = encode_json({ tag => "\x{732b}", note => undef, paused => JSON::PP::false });
my $data = decode_json($bytes);
```

在 `07.1` 中，「猫」在线上表示为 `E7 8C AB` 三个字节，`length($data->{tag})` 为 `1`。`note` 的键存在且值为 `undef`，`owner` 的键缺失，`paused` 保留 JSON 布尔类型与假值。

## 07.2 从 PSGI 环境得到响应

PSGI 应用是代码引用，收到包含 `REQUEST_METHOD`、`PATH_INFO` 和输入流的环境哈希引用。本例同步返回 `[$status, \@headers, \@body]`。头字段数组中名称和值交替出现，允许同名字段重复。正文数组存放字节串。示例中的 `response` 先调用 `encode_json`，再用 `length` 写入 `Content-Length`。[PSGI 请求与响应约定](https://metacpan.org/pod/PSGI#The-Response)

在 `07.2` 中，`POST /availability` 返回 `200`、`Content-Type: application/json` 和布尔值 `true`，响应头给出的字节数等于实际正文长度。`/other` 得到 `404`。对已有路径发 `GET` 则得到 `405`，并附 `Allow: POST`。这个字段告诉调用者可以用哪个方法重试。[RFC 9110 §15.5.6](https://www.rfc-editor.org/rfc/rfc9110.html#section-15.5.6)

## 07.3 一个请求的正文可能要读多次

应用通过 `$env->{'psgi.input'}->read($chunk, $remaining)` 读取原始字节，每读一段就扣掉已收到的长度。读取返回 `0` 表示流结束，`undef` 表示读取出错。本例接口要求发送 `Content-Length`，只接收最多 4096 字节，以便在读取前给出明确反馈。PSGI 测试夹具还可以模拟提前结束的流。[PSGI 输入流](https://metacpan.org/pod/PSGI#The-Input-Stream) · [RFC 9110 长度要求](https://www.rfc-editor.org/rfc/rfc9110.html#section-15.5.12)

| `07.3` 的输入 | 预期 |
| --- | --- |
| 有效请求在每次调用时最多返回 4 字节 | 读取多次，组成完整 JSON 并返回 `200` |
| 缺少长度 | `411 length_required` |
| 长度字段为 `bad` | `400 invalid_length` |
| 声明 4097 字节 | `413 body_too_large` |
| 声明长度比实际多 1 字节 | `400 short_body` |
| 有效 JSON 后补空格至 4096 字节 | `200` |

## 07.4 把媒体类型和解码错误反馈给客户端

先检查请求的 `CONTENT_TYPE`。本例接受 `application/json`，支持媒体类型大小写差异，并读取分号前的类型。进入解析阶段后，`decode_json` 遇到损坏的 JSON 会抛出异常。`eval` 最后返回常数 `1`，让“成功解析”独立于解析结果的真假。[JSON::PP 解码函数](https://perldoc.perl.org/JSON::PP#decode_json) · [RFC 9110 §15.5.16](https://www.rfc-editor.org/rfc/rfc9110.html#section-15.5.16)

```perl
my $input;
my $parsed = eval { $input = decode_json($bytes); 1 };
return response(400, { error => 'invalid_json' }) unless $parsed;
```

在 `07.4` 中，同一份合法数据使用 `text/plain` 发送得到 `415 media_type`，使用 `Application/JSON; charset=utf-8` 发送得到 `200`。截断的 `{"state":` 使用 JSON 媒体类型发送，得到 `400 invalid_json`。

## 07.5 解码成功后验证业务字段

本例要求顶层是对象，`state` 只能是 `idle` 或 `busy`，`paused` 必须是 JSON 布尔值。验证顺序决定错误信息的精度。例如，空数组具有合法的 JSON 语法，业务层仍然可以返回 `422`，说明内容与接口约定不匹配。[RFC 9110 §15.5.21](https://www.rfc-editor.org/rfc/rfc9110.html#section-15.5.21) · [JSON::PP 布尔检查](https://perldoc.perl.org/JSON::PP#JSON::PP::is_bool)

| `07.5` 的正文 | 预期结果 |
| --- | --- |
| `[]` | `422 expected_object` |
| `{"state":"slow","paused":false}` | `422 invalid_state` |
| `{"state":"idle"}` | `422 invalid_paused` |
| `{"state":"idle","paused":0}` | `422 invalid_paused` |
| `{"state":"busy","paused":false}` | `200`，正文为 `{"available":false}` |

假设你正在排查接口错误。发出 `{"state":"idle","paused":false}` 的客户端，如果收到了 `415`，该先查请求的哪个字段？如果收到了 `422 invalid_paused`，又该在序列化后的正文里辨认哪两种不同的值？用 `07.4` 和 `07.5` 对照答案。
