#!/usr/bin/perl

# Barcode Writer in Pure PostScript
# https://bwipp.terryburton.co.uk
#
# Copyright (c) 2026 Terry Burton
#
# Hold each encoder to the hook points through which a caller times or
# inspects it: it defines its before and after hooks with setuphooks, and
# calls each of them.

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
    push @problems, "$name: does not define its hooks with setuphooks"
        unless $body =~ m{^/\Q$name\E \[/before /after\] //setuphooks exec$}m;
    for my $hook (qw(before after)) {
        push @problems, "$name: does not call its $hook hook"
            unless $body =~ m{//\Q$name\E\.$hook exec};
    }
}

print "$_\n" for @problems;
exit(@problems ? 1 : 0);
