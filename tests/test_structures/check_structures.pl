#!/usr/bin/perl
# Barcode Writer in Pure PostScript
# https://bwipp.terryburton.co.uk
#
# Copyright (c) 2026 Terry Burton
#
# Hold the structure that each encoder returns to what its renderer reads:
# every name in it is read by the renderer, either in its own code or in the
# render procedures that it calls, which read from its dictionary, or is an
# option of a text group, such as text1font, which the renderer collects.
# A wrapper that adds names to the structure of its inner encoder, with
# "args (name) value put", is held to the same rule, against the renderer of
# that structure.
# An encoder that resolves the spec gives its renderer each of the resolved
# values that the renderer reads, so that it checks the X-dimension and fits
# the symbol to it.
# A name that no renderer reads is carried by every structure returned and
# shown to every caller that takes the structure, but does nothing.

use strict;
use warnings;
use lib 'build';
use BWIPP qw(parse_source);

sub uncomment {
    my ($src) = @_;
    $src =~ s{\((?:[^()\\]|\\.)*\)|%[^\n]*}{ substr($&, 0, 1) eq '%' ? '' : $& }ge;
    return $src;
}

my (%enc, %ren, $render);
for my $file (sort glob 'src/*.ps.src') {
    open(my $fh, '<', $file) || die "Unable to open $file";
    my $src = join('', <$fh>);
    close($fh);
    my $res = parse_source($src);
    my $body = uncomment($res->{body});
    $enc{$res->{name}} = $body if $res->{type} eq 'ENCODER';
    $ren{$res->{name}} = $body if $res->{name} =~ /^ren(?:linear|matrix|maximatrix)$/;
    $render = $body if $res->{name} eq 'render';
}
die 'No render resource' unless $render;

# The render procedures, each with the words that it reads and the render
# procedures that it calls
my %proc;
my @parts = split m{^(?=/render\.\w+\s)}m, $render;
for my $part (@parts) {
    my ($name) = $part =~ m{^/render\.(\w+)\s} or next;
    $proc{$name} = $part;
}
sub calls {
    my ($code) = @_;
    my %called = map { $_ => 1 } ($code =~ m{//render\.(\w+)}g, $code =~ m{/(\w+)\s+//render\s+exec}g);
    return grep { $proc{$_} } keys %called;
}

# The names that each renderer reads
my %reads;
for my $r (keys %ren) {
    my %seen;
    my @todo = calls($ren{$r});
    while (my $p = shift @todo) {
        next if $seen{$p}++;
        push @todo, calls($proc{$p});
    }
    $reads{$r}{$_} = 1 for map { m{(?<![\w/])(\w+)}g } $ren{$r}, map { $proc{$_} } keys %seen;
}

# The options of the text groups
my ($prefix, $groups, $fields) = $render =~ m{^/render\.textoptions\s+\((\w+)\)\s+(\d+)\s+<<(.*?)>>}ms
    or die 'No render.textoptions';
my @fields = $fields =~ m{^\s*\((\w*)\)}mg;
my %textopt = map { my $n = $_; map { ("$prefix$n$_" => 1) } @fields } 1 .. $groups;

# The values of a resolved spec that a renderer checks and fits the symbol to
my @spec = qw(strictspec loosespec xdim xmin xmax modunit);

# The renderers that draw the structure an encoder returns: those it names,
# or else those of the encoders that it calls
my $encoders = join '|', map { quotemeta } keys %enc;
my %renderers;
sub renderers {
    my ($name) = @_;
    return $renderers{$name} if $renderers{$name};
    my %r = map { $_ => 1 } grep { $ren{$_} } $enc{$name} =~ m{/ren\s+/{1,2}(ren\w+)\b}g;
    $renderers{$name} = \%r;
    unless (%r) {
        %r = (%r, %{renderers($_)}) for $enc{$name} =~ m{//($encoders)\s+//callencoder\s+exec}g;
    }
    return $renderers{$name} = \%r;
}

my @problems;
for my $name (sort keys %enc) {
    my @added = $enc{$name} =~ m{^[ \t]*args[ \t]+\((\w+)\)[ \t]}mg;
    for my $inner ($enc{$name} =~ m{//($encoders)\s+//callencoder\s+exec\s+/args\s+exch\s+def}g) {
        my @rs = sort keys %{renderers($inner)};
        for my $key (@added) {
            next if $textopt{$key};
            push @problems, "$name: adds $key to the structure of $inner, which @rs does not read"
                unless grep { $reads{$_}{$key} } @rs;
        }
    }
    my $resolves = $enc{$name} =~ m{/resolve_strictspec\s+//render\s+exec};
    my %put = map { $_ => 1 } $enc{$name} =~ m{\bdup\s+/(\w+)\s+\w+\s+put\b}g;
    while ($enc{$name} =~ m{<<\s*/ren\s+/{1,2}(ren\w+)\b((?:(?!<<|>>).|(<<(?:(?!<<|>>).|(?3))*>>))*)>>}gs) {
        my ($r, $struct) = ($1, $2);
        next unless $ren{$r};
        $struct =~ s{<<(?:(?!<<|>>).|(?R))*>>}{}gs;  # Values that are dictionaries
        my @keys = $struct =~ m{(?:^|\s)/(\w+)\s}g;
        for my $key (@keys) {
            next if $key eq 'opt' || $reads{$r}{$key} || $textopt{$key};
            push @problems, "$name: returns $key, which $r does not read";
        }
        next unless $resolves;
        my %has = (%put, map { $_ => 1 } @keys);
        for my $key (grep { !$has{$_} && $reads{$r}{$_} } @spec) {
            push @problems, "$name: resolves the spec but does not give $r its $key";
        }
    }
}

if (@problems) {
    my %seen;
    print "$_\n" for grep { !$seen{$_}++ } @problems;
    exit 1;
}
