use v5.32;
use warnings;
use FindBin;
use lib "$FindBin::Bin/../lib";
use BackendNotes::StatusCount ();
use Getopt::Long qw(GetOptions :config no_auto_abbrev no_ignore_case);

my $usage = "usage: perl bin/status-count.pl [--file PATH] [--class 1xx..5xx]\n";
my $group = '5xx';
my $path;
my $parsed = GetOptions('file=s' => \$path, 'class=s' => \$group);
if (!$parsed || @ARGV || $group !~ /\A[1-5]xx\z/) {
    print STDERR $usage;
    exit 2;
}

my $ok = eval {
    my $input = \*STDIN;
    if (defined $path) {
        open my $file, '<:raw', $path or die "open $path: $!\n";
        $input = $file;
    }
    my $counter = BackendNotes::StatusCount->from_handle($input);
    if (defined $path) {
        close $input or die "close $path: $!\n";
    }
    print STDOUT $counter->count_for($group), "\n" or die "write stdout: $!\n";
    close STDOUT or die "close stdout: $!\n";
    1;
};
if (!$ok) {
    print STDERR $@;
    exit 1;
}
