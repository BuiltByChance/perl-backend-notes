use v5.32;
use warnings;
use FindBin;
use lib "$FindBin::Bin/../lib";
use BackendNotes::StatusCount ();
use File::Spec;
use File::Temp qw(tempdir);
use IPC::Open3;
use Test::More;

my $directory = tempdir(CLEANUP => 1);
my $path = File::Spec->catfile($directory, 'sample statuses.txt');
my $fixture = "200\r\n503\n500";
open my $file, '>:raw', $path or die "open $path: $!";
print {$file} $fixture or die "write $path: $!";
close $file or die "close $path: $!";

sub run_cli {
    my ($stdin, @args) = @_;
    my $script = "$FindBin::Bin/../bin/status-count.pl";
    local (*CHILD_IN, *CHILD_OUT, *CHILD_ERR);
    for my $pair ([\*CHILD_IN, 'input'], [\*CHILD_OUT, 'output'], [\*CHILD_ERR, 'errors']) {
        my ($handle, $name) = @$pair;
        my $path = File::Spec->catfile($directory, $name);
        open $handle, '+>:raw', $path or die "open $path: $!";
    }
    print CHILD_IN $stdin or die "write fixture: $!";
    seek CHILD_IN, 0, 0 or die "rewind fixture: $!";
    my $pid = open3('<&CHILD_IN', '>&CHILD_OUT', '>&CHILD_ERR', $^X, $script, @args);
    waitpid($pid, 0) == $pid or die "waitpid: $!";
    my $exit_code = $? >> 8;
    for my $handle (\*CHILD_OUT, \*CHILD_ERR) {
        seek $handle, 0, 0 or die "rewind output: $!";
        binmode $handle, ':raw:crlf' or die "set text layer: $!";
    }
    local $/;
    return ($exit_code, scalar(<CHILD_OUT>) // '', scalar(<CHILD_ERR>) // '');
}

subtest '05.1 three-argument open and exact bytes' => sub {
    open my $input, '<:raw', $path or die "open $path: $!";
    my $bytes = do { local $/; scalar <$input> };
    close $input or die "close $path: $!";
    is($bytes, $fixture, 'raw layer preserves CRLF, LF and last byte');
    is(length($bytes), 12, 'twelve ASCII bytes on disk');
};

subtest '05.2 stream records and handle the last line' => sub {
    open my $fh, '<', \$fixture or die "open scalar: $!";
    my $counter = BackendNotes::StatusCount->from_handle($fh);
    is($counter->count_for('2xx'), 1, 'count the CRLF record');
    is($counter->count_for('5xx'), 2, 'count LF and the unterminated final record');
    my $empty = '';
    open my $blank, '<', \$empty or die "open scalar: $!";
    is(BackendNotes::StatusCount->from_handle($blank)->count_for('5xx'), 0,
        'empty input contains no records');
};

subtest '05.3 command-line options and standard input' => sub {
    is_deeply([run_cli('', '--file', $path, '--class', '2xx')], [0, "1\n", ''],
        'a path with spaces is one argument');
    is_deeply([run_cli("200\n503\n500\n")], [0, "2\n", ''],
        'the default counts 5xx from standard input');
};

subtest '05.4 exit codes and diagnostics' => sub {
    my ($code, $out, $err) = run_cli("404\nbad\n");
    is($code, 1, 'malformed input exits 1');
    is($out, '', 'no partial count on stdout');
    like($err, qr/line 2: expected a status code/, 'diagnostic identifies the record');
    ($code, $out, $err) = run_cli('', '--class', '9xx');
    is($code, 2, 'invalid option value exits 2');
    like($err, qr/usage:/, 'usage goes to stderr');
    my $missing = File::Spec->catfile($directory, 'missing.log');
    ($code, $out, $err) = run_cli('', '--file', $missing);
    is($code, 1, 'missing file exits 1');
    like($err, qr/open .*missing\.log/, 'diagnostic names the file');
};

done_testing;
