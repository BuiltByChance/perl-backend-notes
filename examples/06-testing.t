use v5.32;
use warnings;
use FindBin;
use lib "$FindBin::Bin/../lib";
use BackendNotes::StatusCount qw(group_for);
use Data::Dumper ();
use File::Temp qw(tempfile);
use IPC::Open3;
use Module::CoreList ();
use Test::More;

subtest '06.1 table-driven boundaries and structured assertions' => sub {
    my @cases = ([100, '1xx'], [199, '1xx'], [200, '2xx'], [599, '5xx']);
    for my $case (@cases) {
        my ($status, $expected) = @$case;
        is(group_for($status), $expected, "group $status");
    }
    for my $invalid (99, 600, '', undef) {
        my $ok = eval { group_for($invalid); 1 };
        ok(!$ok, 'reject ' . (defined $invalid ? "'$invalid'" : 'undef'));
    }
    my $counter = BackendNotes::StatusCount->new;
    $counter->add($_) for 200, 503, 201;
    my %counts = map { $_ => $counter->count_for($_) } qw(2xx 5xx);
    is_deeply(\%counts, {'2xx' => 2, '5xx' => 1}, 'compare counts by group');
};

subtest '06.2 independent input fixtures' => sub {
    for my $sample (["404\n", 1], ["200\n", 0], ['', 0]) {
        my ($input, $expected) = @$sample;
        open my $fh, '<', \$input or die "open scalar: $!";
        my $counter = BackendNotes::StatusCount->from_handle($fh);
        is($counter->count_for('4xx'), $expected, 'fresh stream and counter');
    }
};

subtest '06.3 check core dependencies for the target runtime' => sub {
    for my $module (qw(Test::More Getopt::Long File::Temp)) {
        ok(Module::CoreList::is_core($module, undef, 5.032000),
            "$module shipped with Perl 5.32.0");
    }
    ok(!Module::CoreList::is_core('DBI', undef, 5.032000), 'DBI is a separate dependency');
};

subtest '06.4 syntax checks have a compile phase' => sub {
    my ($fh, $script) = tempfile(SUFFIX => '.pl', UNLINK => 1);
    print {$fh} 'BEGIN { warn "compile phase\n" }', "\n", 'die "runtime reached\n";', "\n"
        or die "write probe: $!";
    close $fh or die "close probe: $!";
    my $pid = open3(my $input, my $log, undef, $^X, '-c', $script);
    close $input or die "close child stdin: $!";
    my $messages = do { local $/; scalar <$log> };
    waitpid($pid, 0) == $pid or die "waitpid: $!";
    is($?, 0, 'syntax check succeeds');
    like($messages, qr/compile phase/, 'BEGIN executed');
    unlike($messages, qr/runtime reached/, 'ordinary statement did not execute');
};

subtest '06.5 inspect a nested value while debugging' => sub {
    my $event = { request => { status => 503 }, attempt => 2 };
    my $dump = Data::Dumper->new([$event])->Terse(1)->Sortkeys(1)->Dump;
    like($dump, qr/'attempt' => 2/, 'attempt is at the top level');
    like($dump, qr/'request' => \{\s*'status' => 503/s, 'status is nested in request');
    is(group_for($event->{request}{status}), '5xx', 'use the observed key path');
};

done_testing;
