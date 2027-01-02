#!/usr/bin/perl

# Barcode Writer in Pure PostScript
# https://bwipp.terryburton.co.uk
#
# Copyright (c) 2027 Terry Burton
#
# Hold each encoder to one shape for the options that convert its data, utf8,
# assumeeci and eci, which parseinput applies:
#   - an encoder that declares utf8 calls global_encoder_defaults, which reads
#     default_utf8 and default_assumeeci, and is tested with utf8
#   - an encoder that declares assumeeci declares utf8
#   - an encoder that hands utf8 to parseinput declares it, and declares and
#     hands on assumeeci
#   - an encoder that tells parseinput that its symbology carries ECIs hands
#     it utf8 and eci
#   - an encoder that declares eci hands it to parseinput and is tested with it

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

    my $test = '';
    if (open(my $th, '<', "tests/ps_tests/$name.ps.test")) {
        $test = join('', <$th>);
        close($th);
    }

    my $decl_utf8 = $body =~ m{^\s*/utf8 false def$}m;
    my $decl_assumeeci = $body =~ m{^\s*/assumeeci \(unset\) def$}m;
    my $decl_eci = $body =~ m{^\s*/eci \(unset\) def$}m;
    my $pass_utf8 = $body =~ m{^\s*/utf8 utf8$}m;
    my $pass_assumeeci = $body =~ m{^\s*/assumeeci assumeeci$}m;
    my $pass_eci = $body =~ m{^\s*/eci eci$}m;
    my $ecicapable = $body =~ m{^\s*/ecicapable true$}m;

    if ($decl_utf8) {
        push @problems, "$name: declares utf8 but does not call global_encoder_defaults"
            unless $body =~ m{/global_encoder_defaults //render exec};
        push @problems, "$name: declares utf8 but its tests do not use it"
            unless $test =~ /\butf8\b/;
    }
    push @problems, "$name: declares assumeeci but not utf8"
        if $decl_assumeeci && !$decl_utf8;
    if ($pass_utf8) {
        push @problems, "$name: hands utf8 to parseinput but does not declare it"
            unless $decl_utf8;
        push @problems, "$name: hands utf8 to parseinput but does not declare assumeeci"
            unless $decl_assumeeci;
        push @problems, "$name: hands utf8 to parseinput but not assumeeci"
            unless $pass_assumeeci;
    }
    if ($ecicapable) {
        push @problems, "$name: carries ECIs but does not hand utf8 to parseinput"
            unless $pass_utf8;
        push @problems, "$name: carries ECIs but does not declare eci"
            unless $decl_eci;
    }
    if ($decl_eci) {
        push @problems, "$name: declares eci but does not hand it to parseinput"
            unless $pass_eci;
        push @problems, "$name: declares eci but its tests do not use it"
            unless $test =~ /\beci=/;
    }
}

print "$_\n" for @problems;
exit(@problems ? 1 : 0);
