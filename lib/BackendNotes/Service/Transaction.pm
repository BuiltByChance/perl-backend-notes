package BackendNotes::Service::Transaction;

use v5.32;
use warnings;
use Exporter 'import';

our @EXPORT_OK = qw(in_transaction);

sub in_transaction {
    my ($dbh, $write) = @_;
    die "in_transaction requires RaiseError\n" unless $dbh->{RaiseError};

    $dbh->begin_work;
    my $committed = eval {
        $write->();
        $dbh->commit;
        1;
    };
    unless ($committed) {
        my $cause = $@;
        my $rolled_back = eval { $dbh->rollback; 1 };
        die "Transaction failed: $cause\nRollback failed: $@" unless $rolled_back;
        die $cause;
    }
    return;
}

1;
