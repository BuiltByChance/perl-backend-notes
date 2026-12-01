use v5.32;
use strict;
use warnings;
use Test::More;

subtest '02.1 - ordered arrays and queue operations' => sub {
    my @queue = qw(job-A job-B);
    push @queue, 'job-C';
    is($queue[0], 'job-A', 'read the oldest job');
    is($queue[-1], 'job-C', 'read the newest job');
    is(shift @queue, 'job-A', 'remove the oldest job');
    is_deeply(\@queue, [qw(job-B job-C)], 'remaining jobs keep insertion order');
};

subtest '02.2 - hash membership and deterministic keys' => sub {
    my %limits = (api => 0, batch => undef);
    ok(exists $limits{batch}, 'batch has an entry');
    ok(!defined $limits{batch}, 'batch entry has no assigned limit');
    ok(!exists $limits{web}, 'web has no entry');
    is($limits{api} // 10, 0, 'api keeps an explicit zero');
    is_deeply([sort keys %limits], [qw(api batch)], 'keys can be ordered for display');
    delete $limits{api};
    ok(!exists $limits{api}, 'delete removes the key');
};

subtest '02.3 - references, nested data and copying' => sub {
    my @jobs = ({ id => 'A', tags => ['slow'] });
    my $same_jobs = \@jobs;
    $same_jobs->[0]{id} = 'B';
    is($jobs[0]{id}, 'B', 'the array reference points at the original');
    my %copy = %{ $jobs[0] };
    $copy{id} = 'C';
    is($jobs[0]{id}, 'B', 'a copied scalar field can be replaced independently');
    push @{ $copy{tags} }, 'red';
    is_deeply($jobs[0]{tags}, [qw(slow red)], 'a shallow copy shares the nested array');
    $copy{tags} = [ @{ $copy{tags} } ];
    push @{ $copy{tags} }, 'solo';
    is_deeply($jobs[0]{tags}, [qw(slow red)], 'copy a list of strings for independent edits');
    is_deeply($copy{tags}, [qw(slow red solo)], 'only the detached list gets the new tag');
};

subtest '02.4 - filter sort and project' => sub {
    my @jobs = (
        { id => 'A', ms => 10, status => 'ready' },
        { id => 'B', ms => 2,  status => 'ready' },
        { id => 'C', ms => 1,  status => 'done'  },
        { id => 'D', ms => 2,  status => 'ready' },
    );
    my @ready = grep { $_->{status} eq 'ready' } @jobs;
    my @by_cost = sort { $a->{ms} <=> $b->{ms} || $a->{id} cmp $b->{id} } @ready;
    my @ids = map { $_->{id} } @by_cost;
    is_deeply(\@ids, [qw(B D A)], 'ready jobs by runtime and then identifier');
    is_deeply([map { $_->{id} } @jobs], [qw(A B C D)], 'the input order is intact');
};

subtest '02.5 - aggregate records by service' => sub {
    my @events = (
        { service => 'api',   ms => 5 },
        { service => 'queue', ms => 8 },
        { service => 'api',   ms => 7 },
    );
    my %totals;
    for my $event (@events) {
        my $service = $event->{service};
        my $bucket = ($totals{$service} //= { count => 0, ms => 0 });
        $bucket->{count}++;
        $bucket->{ms} += $event->{ms};
    }
    is_deeply(\%totals, {
        api   => { count => 2, ms => 12 },
        queue => { count => 1, ms => 8  },
    }, 'each service owns an independent counter pair');
};

done_testing;
