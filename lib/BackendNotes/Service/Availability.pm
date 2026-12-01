package BackendNotes::Service::Availability;

use v5.32;
use warnings;
use JSON::PP qw(decode_json encode_json);

sub response {
    my ($status, $document, @extra_headers) = @_;
    my $bytes = encode_json($document);
    return [
        $status,
        ['Content-Type' => 'application/json', 'Content-Length' => length($bytes), @extra_headers],
        [$bytes],
    ];
}

sub app {
    return sub {
        my ($env) = @_;
        return response(404, { error => 'not_found' })
            unless $env->{PATH_INFO} eq '/availability';
        return response(405, { error => 'method' }, Allow => 'POST')
            unless $env->{REQUEST_METHOD} eq 'POST';

        my ($media_type) = split /;/, ($env->{CONTENT_TYPE} // ''), 2;
        return response(415, { error => 'media_type' })
            unless ($media_type // '') =~ /\A\s*application\/json\s*\z/i;

        my $length = $env->{CONTENT_LENGTH};
        return response(411, { error => 'length_required' }) unless defined $length;
        return response(400, { error => 'invalid_length' }) unless $length =~ /\A[0-9]+\z/;
        return response(413, { error => 'body_too_large' }) if $length > 4096;

        my $bytes = '';
        while (length($bytes) < $length) {
            my $read = $env->{'psgi.input'}->read(my $chunk, $length - length($bytes));
            die "Cannot read PSGI input: $!" unless defined $read;
            return response(400, { error => 'short_body' }) if $read == 0;
            $bytes .= $chunk;
        }

        my $input;
        my $parsed = eval { $input = decode_json($bytes); 1 };
        return response(400, { error => 'invalid_json' }) unless $parsed;
        return response(422, { error => 'expected_object' }) unless ref($input) eq 'HASH';

        my $state = $input->{state} // '';
        return response(422, { error => 'invalid_state' })
            unless !ref($state) && ($state eq 'idle' || $state eq 'busy');
        return response(422, { error => 'invalid_paused' })
            unless JSON::PP::is_bool($input->{paused});

        my $available = $state eq 'idle' && !$input->{paused};
        return response(200, { available => $available ? JSON::PP::true : JSON::PP::false });
    };
}

1;
