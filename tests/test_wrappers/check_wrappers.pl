#!/usr/bin/perl

# Barcode Writer in Pure PostScript
# https://bwipp.terryburton.co.uk
#
# Copyright (c) 2026 Terry Burton
#
# Hold each wrapper encoder to the one way of calling an inner encoder,
# callencoder, and to the flags that state what the wrapper has done:
#   - an encoder calls another only through callencoder, written as
#     "data options << changes >> [flags] inner //callencoder exec", and sets
#     neither the markers nor the opt that callencoder sets
#   - /inputprocessed is given exactly when the data passed is not the user's
#     data or a part split from it
#   - /passspec or /specresolved, not both, is given exactly when the wrapper
#     resolves the spec itself, and /passspec where the wrapper returns the
#     structure of the inner encoder, which draws the whole symbol
#   - a wrapper that builds a structure of its own puts "/opt options" in it
#   - a wrapper that gives /passspec declares the spec options that its inner
#     encoder declares, with the same modunit, so that it resolves and checks
#     each of them and the inner encoder gets each one resolved, and declares
#     width and height as its inner encoder does, so that it refuses them
#     under strictspec as the inner encoder would; each with the inner
#     encoder's default, against which processoptions checks a value's type

use strict;
use warnings;
use lib 'build';
use BWIPP qw(parse_source);

my %flagnames = map { $_ => 1 } qw(inputprocessed specresolved passspec);

# Remove comments, leaving strings, which may hold a %
sub uncomment {
    my ($src) = @_;
    my $out = '';
    my $depth = 0;
    my $comment = 0;
    for (my $i = 0; $i < length $src; $i++) {
        my $c = substr($src, $i, 1);
        if ($comment) {
            if ($c eq "\n") { $comment = 0; $out .= $c; }
            next;
        }
        if ($depth && $c eq '\\') { $out .= substr($src, $i++, 2); next; }
        if ($c eq '(') { $depth++; }
        elsif ($c eq ')' && $depth) { $depth--; }
        elsif ($c eq '%' && !$depth) { $comment = 1; next; }
        $out .= $c;
    }
    return $out;
}

my %src;
for my $file (sort glob 'src/*.ps.src') {
    open(my $fh, '<', $file) || die "Unable to open $file";
    my $src = join('', <$fh>);
    close($fh);
    my $res = parse_source($src);
    $src{$res->{name}} = uncomment($res->{body}) if $res->{type} eq 'ENCODER';
}
my $encoders = join '|', map { quotemeta } keys %src;

# The spec options that an encoder declares, with their defaults
my @specnames = qw(strictspec loosespec propspec xdim xnom xmin xmax hdim hnom mag ast modunit);
sub specdecl {
    my ($body) = @_;
    my ($defaults) = $body =~ m{^(.*?)//processoptions\s+exec}s or return {};
    my %decl;
    for my $spec (@specnames) {
        $decl{$spec} = $1 if $defaults =~ m{/$spec\s+(\S+)\s+def\b};
    }
    for my $dim (qw(width height)) {
        $decl{$dim} = $1 if $defaults =~ m{/$dim\s+(\S+)\s+def\b};
    }
    return \%decl;
}

# Whether the code after the data's definition builds the named variable anew
sub rebuilds {
    my ($code, $var) = @_;
    return $code =~ m{/$var\b}                                          # Defined again
        || $code =~ m{(?<![\w/])$var\s+(?!(?:length|get|getinterval)\b)\S+\s+\S+\s+put(?:interval)?\b}  # Written into
        || $code =~ m{(?<![\w/])$var\s+copy\b};                         # Copied into
}

my @problems;
for my $name (sort keys %src) {
    my $body = $src{$name};

    while ($body =~ m{//($encoders)\s+exec\b|/($encoders)\s+/uk\.co\.terryburton\.bwipp\s+findresource}g) {
        my $enc = $1 // $2;
        push @problems, "$name: calls $enc other than through callencoder" unless $enc eq $name;
    }
    (my $reads = $body) =~ s{/uk\.co\.terryburton\.bwipp\._dontdraw dup where \{exch get\} \{pop false\} ifelse}{}g;
    push @problems, "$name: uses a marker that callencoder sets"
        if $reads =~ m{_(?:dontdraw|specresolved|nested)\b};
    push @problems, "$name: sets opt on the structure of its inner encoder, which callencoder sets"
        if $body =~ m{args\s+(?:\(opt\)|/opt)\s};
    push @problems, "$name: builds its own structure but does not put its options in it as opt"
        if $body !~ m{\n\s*args\s*\n} && $body !~ m{/opt\s+options\b};

    my $written = () = $body =~ m{//callencoder\s+exec}g;
    next unless $written;
    my @calls;
    while ($body =~ m{(?:^|[\s\{])([^\s\{\}]+)\s+(?:<<\s*>>|[^\s\{\}<>]+)\s+<<((?:(?!<<|>>).)*)>>\s*\[([^\]]*)\]\s+((?:(?!//callencoder)\S+\s+){1,4})//callencoder\s+exec(\s+/args\s+exch\s+def)?}gs) {
        my %call = (data => $1, flags => $3, inner => $4, args => defined $5);
        $call{inner} =~ s{\s+$}{};
        push @calls, \%call;
    }
    if (@calls != $written) {
        push @problems, "$name: calls callencoder other than as data options << changes >> [flags] inner //callencoder exec";
        next;
    }

    my $split = qr{barcode \(.\) search \{\s*/(\w+) exch def\s*pop\s*/(\w+) exch def};
    (my $after = $body) =~ s{^.*?/barcode exch def}{}s;
    my %part;
    while ($after =~ m{$split}g) {
        $part{$_} = 1 for grep { $_ ne 'barcode' } ($1, $2);
    }
    $after =~ s{$split}{}g;
    $after =~ s{\[/barcode[^\]]*\]\s*\{null def\}\s*forall}{}g;
    my $resolves = $body =~ m{/resolve_strictspec\s+//render\s+exec};

    for my $call (@calls) {
        my $data = $call->{data};
        my @flags = split ' ', $call->{flags};
        my @bad = grep { !m{^/(\w+)$} || !$flagnames{$1} } @flags;
        push @problems, "$name: gives callencoder flags it does not know: @bad" if @bad;
        my %flag = map { (m{^/(\w+)$} ? $1 : $_) => 1 } @flags;
        my $users = $part{$data} || ($data eq 'barcode' && !rebuilds($after, $data));
        push @problems, "$name: passes the user's data ($data) with /inputprocessed" if $users && $flag{inputprocessed};
        push @problems, "$name: passes data that it built ($data) without /inputprocessed" if !$users && !$flag{inputprocessed};
        my $spec = $flag{passspec} || $flag{specresolved};
        push @problems, "$name: gives both /passspec and /specresolved" if $flag{passspec} && $flag{specresolved};
        push @problems, "$name: resolves the spec but gives neither /passspec nor /specresolved" if $resolves && !$spec;
        push @problems, "$name: gives a spec flag but does not resolve the spec" if !$resolves && $spec;
        if ($flag{passspec} && $call->{inner} !~ m{^//($encoders)$}) {
            push @problems, "$name: gives /passspec to an inner encoder not named as //encoder ($call->{inner})";
        } elsif ($flag{passspec}) {
            my $inner = $1;
            my ($w, $i) = (specdecl($body), specdecl($src{$inner}));
            my @differ = grep { exists $w->{$_} != exists $i->{$_} } @specnames, qw(width height);
            push @problems, "$name: declares spec options other than those of $inner: @differ" if @differ;
            for my $opt (grep { exists $w->{$_} && exists $i->{$_} } @specnames, qw(width height)) {
                push @problems, "$name: declares $opt $w->{$opt}, but $inner declares $i->{$opt}"
                    if $w->{$opt} ne $i->{$opt};
            }
        }
        push @problems, "$name: returns the structure of an inner encoder given /specresolved, not /passspec"
            if $flag{specresolved} && $call->{args} && $body =~ m{\n\s*args\s*\n};
    }
}

if (@problems) {
    print "$_\n" for @problems;
    exit 1;
}
exit 0;
