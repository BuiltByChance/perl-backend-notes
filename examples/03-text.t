use v5.32;
use strict;
use warnings;
use Encode qw(decode encode FB_CROAK LEAVE_SRC);
use Test::More;

subtest '03.1 - whole-string validation and named captures' => sub {
    my $route = qr{\A/orders/(?<id>[0-9]+)\z};
    my $path = '/orders/007';
    my $id = $path =~ $route ? $+{id} : undef;
    is($id, '007', 'capture preserves the textual order identifier');
    unlike('/orders/7extra', $route, 'the suffix is rejected');
    unlike("/orders/7\n", $route, 'a trailing newline is rejected');
    unlike("/orders/\x{0667}", $route, 'the route only accepts ASCII digits');
};

subtest '03.2 - repeated matches and copy-on-substitution' => sub {
    my $line = 'id=7 ms=12 id=9 id=70';
    my @ids = ($line =~ /\bid=([0-9]+)\b/g);
    is_deeply(\@ids, [qw(7 9 70)], 'list-context global match collects the captures');
    my $summary = $line =~ s/\bid=[0-9]+\b/id=*/gr;
    is($summary, 'id=* ms=12 id=* id=*', 'all three numeric fields are replaced');
    is($line, 'id=7 ms=12 id=9 id=70', 'the original line is available for parsing');
};

subtest '03.3 - tab fields and empty trailers' => sub {
    my $row = "A\t200\t";
    my @default = split /\t/, $row;
    my @fields = split /\t/, $row, -1;
    is_deeply(\@default, ['A', '200'], 'default split discards trailing empty fields');
    is_deeply(\@fields, ['A', '200', ''], 'negative limit retains the empty note');
    is(join('|', @fields), 'A|200|', 'join emits a separator between each pair');
};

subtest '03.4 - decode at input and encode at output' => sub {
    my $wire = pack('H*', 'e4b8ad41');
    my $check = FB_CROAK | LEAVE_SRC;
    my $text = decode('UTF-8', $wire, $check);
    is($text, "\x{4E2D}A", 'decode yields the intended code points');
    is(length($wire), 4, 'the transport contains four octets');
    is(length($text), 2, 'decoded text contains two code points');
    is(substr($text, 0, 1), "\x{4E2D}", 'slice decoded text at the first code point');
    my $out = encode('UTF-8', $text, $check);
    is(unpack('H*', $out), 'e4b8ad41', 'outgoing octets round-trip exactly');
};

subtest '03.5 - reject malformed UTF-8' => sub {
    my $truncated = pack('H*', 'e4b8');
    my $ok = eval {
        decode('UTF-8', $truncated, FB_CROAK | LEAVE_SRC);
        1;
    };
    my $error = $@;
    ok(!$ok, 'the incomplete three-byte sequence fails decoding');
    ok(length($error), 'an exception is available to the caller');
    is(unpack('H*', $truncated), 'e4b8', 'the failed input remains available');
};

done_testing;
