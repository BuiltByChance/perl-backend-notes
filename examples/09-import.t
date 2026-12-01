use v5.32;
use warnings;
use File::Spec;
use File::Temp qw(tempdir);
use FindBin;
use IPC::Open3;
use JSON::PP qw(decode_json);
use Symbol qw(gensym);
use Test::More;

my $root = "$FindBin::Bin/..";
my $work = tempdir(CLEANUP => 1);
my $fixture = "$root/fixtures/access.ndjson";

sub run_import {
    my ($input, $database) = @_;
    my $errors = gensym;
    my $pid = open3(my $stdin, my $stdout, $errors, $^X,
        "$root/bin/import-events.pl", $input, $database);
    close $stdin;
    local $/;
    my $output = <$stdout> // '';
    my $error = <$errors> // '';
    waitpid $pid, 0;
    return ($? >> 8, $output, $error);
}

sub write_input {
    my ($name, @lines) = @_;
    my $path = File::Spec->catfile($work, $name);
    open my $fh, '>:raw', $path or die "open $path: $!";
    print {$fh} "$_\n" for @lines;
    close $fh or die "close $path: $!";
    return $path;
}

subtest '09.1 import an event stream and count stored requests' => sub {
    my $db = File::Spec->catfile($work, 'counts.sqlite');
    my ($exit, $report, $error) = run_import($fixture, $db);
    is $exit, 0, 'CLI succeeds' or diag $error;
    is_deeply decode_json($report), {
        inserted => 3, by_status => {200 => 2, 503 => 1},
    }, 'four input lines yield three unique requests';
};

subtest '09.2 retry a batch and preserve the first event for an id' => sub {
    my $db = File::Spec->catfile($work, 'retry.sqlite');
    my ($first, undef, $error) = run_import($fixture, $db);
    is $first, 0, 'initial batch succeeds' or diag $error;
    my $conflict = write_input('duplicate.ndjson', '{"id":"req-a","status":404}');
    for my $input ($fixture, $conflict) {
        my ($exit, $report, $err) = run_import($input, $db);
        is $exit, 0, 'replay succeeds' or diag $err;
        is_deeply decode_json($report), {
            inserted => 0, by_status => {200 => 2, 503 => 1},
        }, 'replay adds no rows and keeps the original status';
    }
};

subtest '09.3 locate bad input and roll back only the failed batch' => sub {
    my $db = File::Spec->catfile($work, 'rollback.sqlite');
    my ($seed, undef, $error) = run_import($fixture, $db);
    is $seed, 0, 'seed batch committed' or diag $error;
    for my $case (
        ['{', 'invalid JSON'],
        ['[]', 'expected an object'],
        ['{"id":"unknown","status":200}', 'invalid id'],
        ['{"id":"req-x","status":true}', 'invalid status'],
    ) {
        my $bad = write_input('bad.ndjson', '{"id":"req-new","status":404}', $case->[0]);
        my ($exit, $report, $err) = run_import($bad, $db);
        isnt $exit, 0, 'invalid batch fails';
        like $err, qr/line 2: \Q$case->[1]\E/, 'stderr identifies the line and reason';
        is $report, '', 'failure emits no success report';
    }
    my $empty = write_input('empty.ndjson');
    my ($exit, $report, $err) = run_import($empty, $db);
    is $exit, 0, 'empty batch returns stored counts' or diag $err;
    is_deeply decode_json($report), {
        inserted => 0, by_status => {200 => 2, 503 => 1},
    }, 'earlier committed rows survive and req-new was rolled back';
};

done_testing;
