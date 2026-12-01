use v5.32;
use strict;
use warnings;
use Test::More;

subtest '01.1 - scalar operators and interpolation' => sub {
    my $ticket = '007';
    ok($ticket == 7, 'numeric comparison reads the number');
    ok($ticket ne '7', 'string comparison keeps the leading zeros');
    is($ticket + 1, 8, 'addition uses numeric context');
    is('job-' . $ticket, 'job-007', 'concatenation keeps the identifier');
    is("job-$ticket", 'job-007', 'double quotes interpolate');
    is('job-$ticket', 'job-$' . 'ticket', 'single quotes keep the dollar sign');
};

subtest '01.2 - truth, definedness and defaults' => sub {
    my $limit = '0';
    ok(defined($limit), 'the client supplied zero');
    ok(!$limit, 'the string zero is false');
    is($limit // 25, '0', 'defined-or keeps a zero limit');
    is($limit || 25, 25, 'or selects the fallback on false');
    my $missing;
    is($missing // 25, 25, 'an undefined value gets the default');
    my $empty = '';
    ok(defined($empty) && !$empty, 'the empty string is defined and false');
    is($empty // 25, '', 'defined-or preserves an explicitly empty field');
    is($empty || 25, 25, 'or replaces an empty field');
    ok('00', 'two zero characters form a true string');
};

subtest '01.3 - lexical scope and shadowing' => sub {
    my $timeout = 30;
    my @observed = ($timeout);
    {
        my $timeout = 5;
        push @observed, $timeout;
    }
    push @observed, $timeout;
    is_deeply(\@observed, [30, 5, 30], 'the inner declaration has its own storage');
};

subtest '01.4 - scalar and list context' => sub {
    my @workers = qw(api queue batch);
    my $count = @workers;
    my ($first) = @workers;
    my ($second, $third) = @workers[1, 2];
    is($count, 3, 'an array in scalar context gives its length');
    is($first, 'api', 'a one-element list assignment selects the first item');
    is_deeply([$second, $third], [qw(queue batch)], 'a slice supplies multiple values');
    my $matches = grep { /a/ } @workers;
    my @matches = grep { /a/ } @workers;
    is($matches, 2, 'scalar grep counts matches');
    is_deeply(\@matches, [qw(api batch)], 'list grep returns matching items');
};

subtest '01.5 - branch and loop control' => sub {
    my @outcomes;
    for my $status (204, 404, 503, 200) {
        next if $status == 204;
        if ($status >= 500) {
            push @outcomes, 'retry';
            last;
        } elsif ($status >= 400) {
            push @outcomes, 'reject';
        } else {
            push @outcomes, 'accept';
        }
    }
    is_deeply(\@outcomes, [qw(reject retry)], 'skip 204 and stop after 503');
};

subtest '01.6 - strict variables and uninitialized warnings' => sub {
    my $compiled = eval 'my $limit = 1; $limti + 1';
    my $compile_error = $@;
    ok(!defined $compiled, 'undeclared variable blocks compilation');
    like($compile_error, qr/\$limti/, 'diagnostic names the misspelled variable');

    my ($limit, @warnings);
    local $SIG{__WARN__} = sub { push @warnings, @_ };
    my $sum = $limit + 1;
    is($sum, 1, 'addition uses zero for undef');
    like($warnings[0], qr/uninitialized/, 'using undef in arithmetic emits a warning');
};

done_testing;
