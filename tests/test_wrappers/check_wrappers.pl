#!/usr/bin/perl

# Barcode Writer in Pure PostScript
# https://bwipp.terryburton.co.uk
#
# Copyright (c) 2026 Terry Burton
#
# Hold each wrapper encoder to the one way that options pass through it. A
# wrapper encoder calls an inner encoder and returns a structure whose opt is
# the wrapper's own options, which the renderer reads:
#   - one that returns the structure of its inner encoder sets
#     "args (opt) options put" after its last call to an inner encoder
#   - one that builds a structure of its own puts "/opt options" in it

use strict;
use warnings;
use lib 'build';
use BWIPP qw(parse_source);

my %src;
for my $file (sort glob 'src/*.ps.src') {
    open(my $fh, '<', $file) || die "Unable to open $file";
    my $src = join('', <$fh>);
    close($fh);
    my $res = parse_source($src);
    $src{$res->{name}} = $res if $res->{type} eq 'ENCODER';
}
my $encoders = join '|', map { quotemeta } keys %src;

my @problems;
for my $name (sort keys %src) {
    my $body = $src{$name}{body};
    my @calls;
    while ($body =~ m{//($encoders) exec(\s+/args exch def)?}g) {
        next if $1 eq $name;
        push @calls, { pos => pos($body), returns => defined $2 };
    }
    next unless @calls;
    next if $body =~ m{/opt options\b};  # Builds a structure of its own
    my @returning = grep { $_->{returns} } @calls;
    if (!@returning) {
        push @problems, "$name: builds its own structure but does not put its options in it as opt";
    } elsif (substr($body, $returning[-1]{pos}) !~ /\n\s*args \(opt\) options put\n/) {
        push @problems, "$name: returns the structure of its inner encoder but does not set its opt to its own options after the last call";
    }
}

if (@problems) {
    print "$_\n" for @problems;
    exit 1;
}
exit 0;
