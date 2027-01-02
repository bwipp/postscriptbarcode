#!/usr/bin/perl

# Barcode Writer in Pure PostScript
# https://bwipp.terryburton.co.uk
#
# Copyright (c) 2027 Terry Burton
#
# Hold each working dictionary to the rules of "Sizing working dictionaries":
#   - the names that it holds do not exceed its declared size
#   - when they exceed 7/8 of a power of two, its size is declared past that
#     power of two, and a comment gives the count
#   - a comment that gives the count gives no fewer names than it holds
#
# Reads the reports of track.ps, "BWIPPDICT test declared used name...", and
# finds the site of each, among the "N dict begin" of the sources (or "N dict"
# with begin on the next line) that declare that size, as the one whose code
# defines the most of the names reported.

use strict;
use warnings;

my $MIN78 = 16;  # The smallest power of two to which the 7/8 rule applies

my @sites;
for my $file (sort glob 'src/*.ps.src') {
    open(my $fh, '<', $file) || die "Unable to open $file";
    my @lines = <$fh>;
    close($fh);
    my @here;
    for my $i (0 .. $#lines) {
        my ($indent, $declared, $comment);
        if ($lines[$i] =~ /^(\s*)(\d+) dict begin\b(?:.*?%\s*(\d+) entries)?/) {
            ($indent, $declared, $comment) = ($1, $2, $3);
        } elsif ($lines[$i] =~ /^(\s*)(\d+) dict$/) {
            ($indent, $declared) = ($1, $2);
            next unless $i < $#lines && $lines[$i + 1] =~ /^\s*begin$/;
        } else {
            next;
        }
        push @here, { file => $file, line => $i + 1, indent => length($indent),
                      declared => $declared, comment => $comment, used => 0 };
    }
    for my $k (0 .. $#here) {
        my $s = $here[$k];
        my $end = $#lines;
        for my $n ($k + 1 .. $#here) {
            if ($here[$n]{indent} <= $s->{indent}) { $end = $here[$n]{line} - 2; last; }
        }
        my %defs;
        my $code = join('', @lines[$s->{line} - 1 .. $end]);
        $defs{$1} = 1 while $code =~ m{/([^\s/\[\]{}()<>%]+)}g;
        $s->{defs} = \%defs;
    }
    push @sites, @here;
}

my @problems;
while (my $line = <STDIN>) {
    chomp $line;
    my (undef, $test, $declared, $used, @names) = split ' ', $line;
    $test =~ s{.*/}{};
    my ($best, $score) = (undef, 0);
    for my $s (grep { $_->{declared} == $declared } @sites) {
        my $n = grep { $s->{defs}{$_} } @names;
        ($best, $score) = ($s, $n) if $n > $score;
    }
    if (!$best || $score < @names / 2) {
        next if test_opens($test, $declared);
        push @problems, "$test: no site found for a dictionary declared $declared that holds $used names: @names";
        next;
    }
    $best->{used} = $used if $used > $best->{used};
}

for my $s (@sites) {
    my ($where, $d, $u, $c) = ("$s->{file}:$s->{line}", $s->{declared}, $s->{used}, $s->{comment});
    next unless $u;
    push @problems, "$where: declares $d names but holds $u" if $u > $d;
    my $p = 1;
    $p *= 2 while $p < $u;
    if ($p >= $MIN78 && $u * 8 > $p * 7) {
        push @problems, "$where: holds $u names, beyond 7/8 of $p, so declare more than $p and give the count"
            if $d <= $p;
        push @problems, "$where: holds $u names, beyond 7/8 of $p, so give the count in a comment"
            if $d > $p && !defined $c;
    }
    push @problems, "$where: its comment gives $c entries but it holds $u" if defined $c && $u > $c;
}

print "$_\n" for @problems;

sub test_opens {  # A dictionary that a test opens itself
    my ($test, $declared) = @_;
    open(my $fh, '<', "tests/ps_tests/$test") || return 0;
    my $src = join('', <$fh>);
    close($fh);
    return $src =~ /\b$declared dict begin\b/;
}
exit(@problems ? 1 : 0);
