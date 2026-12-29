#!/usr/bin/perl

# Barcode Writer in Pure PostScript
# https://bwipp.terryburton.co.uk
#
# Copyright (c) 2026 Terry Burton
#
# Hold each encoder to declaring a text offset only where the declared
# default is what is drawn. Text that an encoder aligns is placed by the
# renderer, which takes the offsets from the options and from the structure
# that the encoder returns, never from the positions in its txt entries. So
# an encoder that aligns the text of a group and declares an offset of that
# group passes the offset on, in its structure or its options.

use strict;
use warnings;
use lib 'build';
use BWIPP qw(parse_source);

my @problems;
for my $file (sort glob 'src/*.ps.src') {
    open(my $fh, '<', $file) || die "Unable to open $file";
    my $src = join('', <$fh>);
    close($fh);
    my $res = parse_source($src);
    next unless $res->{type} eq 'ENCODER';
    my ($name, $body) = ($res->{name}, $res->{body});
    $body =~ s/%[^\n]*//g;
    while ($body =~ m{^\s*/(text\d)([xy]offset) \S+ def\b}mg) {
        my ($grp, $opt) = ($1, "$1$2");
        next unless $body =~ m{[(/]${grp}xalign\)? \(};
        push @problems, "$name: declares $opt and aligns its text, but does not pass $opt on"
            unless $body =~ m{[(/]$opt\)? $opt\b};
    }
}

print "$_\n" for @problems;
exit(@problems ? 1 : 0);
