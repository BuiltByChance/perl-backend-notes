package BackendNotes::StatusCount;

use v5.32;
use warnings;
use Exporter 'import';
use IO::Handle ();

our @EXPORT_OK = qw(group_for);

sub group_for {
    my ($status) = @_;
    die "expected a status code from 100 to 599\n"
        unless defined($status) && $status =~ /\A([1-5])[0-9]{2}\z/;
    return $1 . 'xx';
}

sub new {
    my ($class) = @_;
    return bless { counts => {} }, $class;
}

sub add {
    my ($self, $status) = @_;
    my $group = group_for($status);
    return ++$self->{counts}{$group};
}

sub count_for {
    my ($self, $group) = @_;
    return $self->{counts}{$group} // 0;
}

sub from_handle {
    my ($class, $fh) = @_;
    my $counter = $class->new;
    my $line_number = 0;
    while (defined(my $line = readline $fh)) {
        ++$line_number;
        $line =~ s/\r?\n\z//;
        eval { $counter->add($line); 1 } or die "line $line_number: $@";
    }
    die "read input: $!\n" if $fh->error;
    return $counter;
}

1;
