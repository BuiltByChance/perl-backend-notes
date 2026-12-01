use v5.32;
use warnings;
use FindBin;
use lib "$FindBin::Bin/../lib";
use IO::Handle ();
use JSON::PP qw(decode_json encode_json);
use Test::More;
use BackendNotes::Service::Availability ();

my $app = BackendNotes::Service::Availability::app();
my $valid = '{"state":"idle","paused":false}';

{
    package Local::ShortInput;
    sub read {
        my ($self, undef, $requested) = @_;
        my $limit = $requested < 4 ? $requested : 4;
        $_[1] = substr($self->{bytes}, 0, $limit, '');
        $self->{reads}++;
        return length($_[1]);
    }
}

sub request {
    my ($bytes, %overrides) = @_;
    open my $input, '<:raw', \$bytes or die "open scalar input: $!";
    return $app->({
        REQUEST_METHOD => 'POST',
        PATH_INFO      => '/availability',
        CONTENT_TYPE   => 'application/json',
        CONTENT_LENGTH => length($bytes),
        'psgi.input'   => $input,
        %overrides,
    });
}

sub status_and_error {
    my ($response) = @_;
    return [$response->[0], decode_json($response->[2][0])->{error}];
}

subtest '07.1 JSON bytes, null and booleans' => sub {
    my $bytes = encode_json({ tag => "\x{732b}", note => undef, paused => JSON::PP::false });
    ok(index($bytes, pack('H*', 'e78cab')) >= 0, 'wire bytes contain the UTF-8 sequence for U+732B');
    my $decoded = decode_json($bytes);
    is(length($decoded->{tag}), 1, 'decoded tag is one character');
    ok(exists($decoded->{note}) && !defined($decoded->{note}), 'null keeps the key');
    ok(!exists($decoded->{owner}), 'absent key stays absent');
    ok(JSON::PP::is_bool($decoded->{paused}) && !$decoded->{paused}, 'false remains a JSON boolean');
};

subtest '07.2 PSGI response and routing' => sub {
    my ($status, $headers, $body) = @{ request($valid) };
    is($status, 200, 'known route succeeds');
    my %header = @$headers;
    is($header{'Content-Type'}, 'application/json', 'response media type');
    is($header{'Content-Length'}, length($body->[0]), 'response size in bytes');
    my $available = decode_json($body->[0])->{available};
    ok(JSON::PP::is_bool($available) && $available, 'idle unpaused worker is available');
    is_deeply(status_and_error(request('', PATH_INFO => '/other')), [404, 'not_found'], 'unknown path');
    my $method = request('', REQUEST_METHOD => 'GET');
    is_deeply(status_and_error($method), [405, 'method'], 'known path with unsupported method');
    my %method_headers = @{ $method->[1] };
    is($method_headers{Allow}, 'POST', '405 advertises POST');
};

subtest '07.3 bounded request body' => sub {
    my $short_input = bless { bytes => $valid, reads => 0 }, 'Local::ShortInput';
    is(request($valid, 'psgi.input' => $short_input)->[0], 200, 'complete short reads form a valid body');
    cmp_ok($short_input->{reads}, '>', 1, 'stream delivered the request in multiple reads');
    is_deeply(status_and_error(request('', CONTENT_LENGTH => undef)), [411, 'length_required'], 'size required');
    is_deeply(status_and_error(request('', CONTENT_LENGTH => 'bad')), [400, 'invalid_length'], 'size must be decimal');
    is_deeply(status_and_error(request('', CONTENT_LENGTH => 4097)), [413, 'body_too_large'], 'over the limit');
    is_deeply(status_and_error(request($valid, CONTENT_LENGTH => length($valid) + 1)), [400, 'short_body'], 'premature EOF');
    my $padded = $valid . ' ' x (4096 - length($valid));
    is(request($padded)->[0], 200, 'exactly 4096 bytes accepted');
};

subtest '07.4 media type and JSON syntax' => sub {
    is_deeply(status_and_error(request($valid, CONTENT_TYPE => 'text/plain')), [415, 'media_type'], 'wrong media type');
    is(request($valid, CONTENT_TYPE => 'Application/JSON; charset=utf-8')->[0], 200, 'type with parameter');
    is_deeply(status_and_error(request('{"state":')), [400, 'invalid_json'], 'incomplete JSON');
};

subtest '07.5 validate object, enum and boolean' => sub {
    is_deeply(status_and_error(request('[]')), [422, 'expected_object'], 'array has wrong shape');
    is_deeply(status_and_error(request('{"state":"slow","paused":false}')), [422, 'invalid_state'], 'unknown state');
    is_deeply(status_and_error(request('{"state":"idle"}')), [422, 'invalid_paused'], 'missing flag');
    is_deeply(status_and_error(request('{"state":"idle","paused":0}')), [422, 'invalid_paused'], 'number differs from boolean');
    my $busy = request('{"state":"busy","paused":false}');
    is($busy->[0], 200, 'busy is a valid state');
    my $available = decode_json($busy->[2][0])->{available};
    ok(JSON::PP::is_bool($available) && !$available, 'busy worker is unavailable');
};

done_testing;
