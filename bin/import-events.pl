use v5.32;
use warnings;
use FindBin;
use lib "$FindBin::Bin/../lib";
use BackendNotes::Service::Transaction qw(in_transaction);
use DBI 1.643;
use DBD::SQLite 1.66 ();
use JSON::PP;

@ARGV == 2 or die "Usage: perl bin/import-events.pl INPUT.ndjson DATABASE.sqlite\n";
my ($input_path, $database_path) = @ARGV;
open my $input, '<:raw', $input_path or die "open $input_path: $!\n";

my $dbh = DBI->connect("dbi:SQLite:dbname=$database_path", '', '', {
    RaiseError => 1, PrintError => 0, AutoCommit => 1,
});
$dbh->do(q{
    CREATE TABLE IF NOT EXISTS access_event (
        id TEXT NOT NULL PRIMARY KEY,
        status INTEGER NOT NULL CHECK (status BETWEEN 100 AND 599)
    )
});
my $insert = $dbh->prepare(q{
    INSERT INTO access_event (id, status) VALUES (?, ?)
    ON CONFLICT(id) DO NOTHING
});
my $inserted = 0;
my $line_number = 0;
in_transaction($dbh, sub {
    while (1) {
        local $! = 0;
        my $line = <$input>;
        die "read $input_path: $!\n" if !defined($line) && $!;
        last unless defined $line;
        ++$line_number;
        my $event = eval { decode_json($line) };
        die "line $line_number: invalid JSON\n" if $@;
        die "line $line_number: expected an object\n" unless ref($event) eq 'HASH';
        my ($id, $status) = @{$event}{qw(id status)};
        die "line $line_number: invalid id\n"
            unless defined($id) && !ref($id) && $id =~ /\Areq-[A-Za-z0-9_-]+\z/;
        die "line $line_number: invalid status\n"
            unless defined($status) && !ref($status) && $status =~ /\A[1-5][0-9]{2}\z/;
        $inserted += $insert->execute($id, 0 + $status);
    }
    close $input or die "close $input_path: $!\n";
});

my $counts = $dbh->selectall_arrayref(q{
    SELECT status, COUNT(*) FROM access_event GROUP BY status
});
my %by_status = map { $_->[0] => 0 + $_->[1] } @$counts;
$dbh->disconnect;
say JSON::PP->new->canonical->encode({ inserted => $inserted, by_status => \%by_status });
