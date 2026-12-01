use v5.32;
use warnings;
use FindBin;
use lib "$FindBin::Bin/../lib";
use BackendNotes::StatusCount qw(group_for);
use Test::More;

sub next_attempt {
    my ($attempt) = @_;
    return ++$attempt;
}

sub bump_in_place {
    ++$_[0];
}

sub make_sequence {
    my ($last_id) = @_;
    return sub { return ++$last_id };
}

subtest '04.1 argument aliases and lexical copies' => sub {
    my $attempt = 2;
    is(next_attempt($attempt), 3, 'return a new value');
    is($attempt, 2, 'copy leaves caller variable intact');
    bump_in_place($attempt);
    is($attempt, 3, 'writing through an alias updates the caller');
};

subtest '04.2 closures retain independent lexical state' => sub {
    my $orders = make_sequence(40);
    my $jobs = make_sequence(90);
    is_deeply([$orders->(), $jobs->(), $orders->()], [41, 91, 42],
        'calls share state only inside their own sequence');
};

subtest '04.3 module loading and explicit exports' => sub {
    is(group_for(503), '5xx', 'imported function name');
    is(BackendNotes::StatusCount::group_for(204), '2xx', 'qualified name');
    ok(exists $INC{'BackendNotes/StatusCount.pm'}, 'module path recorded by require');
    ok(!__PACKAGE__->can('count_for'), 'object method is not exported');
};

subtest '04.4 methods dispatch on a blessed instance' => sub {
    my $first = BackendNotes::StatusCount->new;
    my $second = BackendNotes::StatusCount->new;
    isa_ok($first, 'BackendNotes::StatusCount');
    $first->add(500);
    $first->add(503);
    is($first->count_for('5xx'), 2, 'two events in the first instance');
    is($second->count_for('5xx'), 0, 'second instance has its own state');
};

subtest '04.5 distinguish exceptions from a valid zero' => sub {
    my $counter = BackendNotes::StatusCount->new;
    my $value;
    my $ok = eval { $value = $counter->count_for('5xx'); 1 };
    ok($ok, 'the call completed');
    is($value, 0, 'zero is a valid result');
    $ok = eval { $counter->add(700); 1 };
    my $error = $@;
    ok(!$ok, 'invalid code raises an exception');
    like($error, qr/100 to 599/, 'exception states the accepted range');
    is($counter->count_for('5xx'), 0, 'invalid input leaves the count unchanged');
};

done_testing;
