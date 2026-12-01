use v5.32;
use warnings;
use FindBin;
use lib "$FindBin::Bin/../lib";
use Test::More;
use BackendNotes::Service::Transaction qw(in_transaction);

BEGIN {
    eval { require DBI; require DBD::SQLite; 1 }
        or die "Install DBI and DBD::SQLite with: cpan DBI DBD::SQLite\n$@";
}

sub database {
    my $dbh = DBI->connect('dbi:SQLite:dbname=:memory:', '', '', {
        RaiseError => 1,
        PrintError => 0,
        AutoCommit => 1,
    });
    $dbh->do(q{
        CREATE TABLE jobs (
            id INTEGER PRIMARY KEY,
            name TEXT NOT NULL UNIQUE,
            priority INTEGER NOT NULL,
            note TEXT
        )
    });
    return $dbh;
}

sub names {
    my ($dbh) = @_;
    return $dbh->selectcol_arrayref('SELECT name FROM jobs ORDER BY id');
}

subtest '08.1 connect and isolate each memory database' => sub {
    my $first = database();
    my $second = database();
    $first->do('INSERT INTO jobs (name, priority) VALUES (?, ?)', undef, 'daily', 1);
    is_deeply(names($first), ['daily'], 'write is visible on this connection');
    is_deeply(names($second), [], 'independent connection starts empty');
    ok($first->{AutoCommit}, 'standalone statements are committed');
};

subtest '08.2 prepare once and bind each row' => sub {
    my $dbh = database();
    my $insert = $dbh->prepare('INSERT INTO jobs (name, priority, note) VALUES (?, ?, ?)');
    $insert->execute("owner's report", 2, undef);
    $insert->execute('retry', 1, '');
    my $rows = $dbh->selectall_arrayref('SELECT name, priority, note FROM jobs ORDER BY id');
    is_deeply($rows, [["owner's report", 2, undef], ['retry', 1, '']], 'apostrophe, NULL and empty string round trip');
};

subtest '08.3 ordered result rows and empty lookups' => sub {
    my $dbh = database();
    my $insert = $dbh->prepare('INSERT INTO jobs (name, priority) VALUES (?, ?)');
    $insert->execute('mail', 1);
    $insert->execute('sync', 2);
    $insert->execute('logs', 1);
    my $jobs = $dbh->selectall_arrayref(
        'SELECT name, priority FROM jobs ORDER BY priority DESC, id ASC', { Slice => {} }
    );
    is_deeply([map { $_->{name} } @$jobs], [qw(sync mail logs)], 'ordered by priority, then id');
    my $one = $dbh->selectrow_hashref('SELECT note FROM jobs WHERE name = ?', undef, 'sync');
    is_deeply($one, { note => undef }, 'existing row with NULL column');
    my $missing = $dbh->selectrow_hashref('SELECT note FROM jobs WHERE name = ?', undef, 'unknown');
    ok(!defined($missing), 'missing row returns undef');
};

subtest '08.4 commit a batch' => sub {
    my $dbh = database();
    in_transaction($dbh, sub {
        ok(!$dbh->{AutoCommit}, 'transaction is active');
        my $insert = $dbh->prepare('INSERT INTO jobs (name, priority) VALUES (?, ?)');
        $insert->execute('dispatch', 2);
        $insert->execute('notify', 1);
    });
    is_deeply(names($dbh), [qw(dispatch notify)], 'both writes committed');
    ok($dbh->{AutoCommit}, 'autocommit restored after commit');
};

subtest '08.5 roll back a partial batch' => sub {
    my $dbh = database();
    my $insert = $dbh->prepare('INSERT INTO jobs (name, priority) VALUES (?, ?)');
    $insert->execute('dispatch', 2);
    my $ok = eval {
        in_transaction($dbh, sub {
            $insert->execute('notify', 1);
            $insert->execute('dispatch', 2);
        });
        1;
    };
    my $error = $@;
    ok(!$ok, 'failed batch reaches caller');
    like($error, qr/UNIQUE constraint failed/i, 'caller receives the constraint failure');
    is_deeply(names($dbh), ['dispatch'], 'earlier commit survives, partial batch disappears');
    ok($dbh->{AutoCommit}, 'autocommit restored after rollback');
    in_transaction($dbh, sub { $insert->execute('notify', 1) });
    is_deeply(names($dbh), [qw(dispatch notify)], 'a new transaction succeeds');
};

done_testing;
